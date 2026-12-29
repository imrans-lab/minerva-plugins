package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"mime"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/html"
)

const wikiSearch = "https://en.wikipedia.org/w/rest.php/v1/search/page"
const onetOccupation = "https://www.onetonline.org/link/summary/"
const wageAPI = "https://api.bls.gov/publicAPI/v1/timeseries/data/"
const maxPageBytes = 2 << 20
const partSize = 6000

var errSourceLimit = errors.New("the public source’s request limit is used up")

type research struct {
	client *http.Client
	wages  map[string]wageRecord
}

type addressRule func(*url.URL) bool

func newResearch() *research {
	dialer := net.Dialer{Timeout: 5 * time.Second}
	sharedAddresses := netip.MustParsePrefix("100.64.0.0/10")
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.Proxy = nil
	transport.DialContext = func(ctx context.Context, network, address string) (net.Conn, error) {
		host, port, err := net.SplitHostPort(address)
		if err != nil {
			return nil, err
		}
		ips, err := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		if err != nil {
			return nil, err
		}
		failure := errors.New("source did not resolve to a public address")
		for _, ip := range ips {
			ip = ip.Unmap()
			if !ip.IsGlobalUnicast() || ip.IsPrivate() || sharedAddresses.Contains(ip) {
				continue
			}
			conn, err := dialer.DialContext(ctx, network, net.JoinHostPort(ip.String(), port))
			if err == nil {
				return conn, nil
			}
			failure = err
		}
		return nil, failure
	}
	return &research{client: &http.Client{Transport: transport, Timeout: 10 * time.Second},
		wages: make(map[string]wageRecord)}
}

func namedHost(name string) addressRule {
	return func(target *url.URL) bool { return strings.EqualFold(target.Hostname(), name) }
}

func publicReaderHost(target *url.URL) bool {
	host := strings.ToLower(target.Hostname())
	return strings.HasSuffix(host, ".gov") || strings.HasSuffix(host, ".edu") ||
		host == "wikipedia.org" || strings.HasSuffix(host, ".wikipedia.org")
}

func allowedAddress(target *url.URL, allowed addressRule) bool {
	return target.Scheme == "https" && target.User == nil && target.Hostname() != "" &&
		(target.Port() == "" || target.Port() == "443") && allowed(target)
}

func (service *research) get(ctx context.Context, address string, allowed addressRule) ([]byte, string, string, error) {
	return service.fetch(ctx, http.MethodGet, address, allowed, nil)
}

func (service *research) fetch(ctx context.Context, method, address string, allowed addressRule, body io.Reader) ([]byte, string, string, error) {
	request, err := http.NewRequestWithContext(ctx, method, address, body)
	if err != nil || !allowedAddress(request.URL, allowed) {
		return nil, "", "", errors.New("source is outside the allowed public HTTPS hosts")
	}
	request.Header.Set("User-Agent", "Pathfinder/0.1")
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	client := *service.client
	client.CheckRedirect = func(next *http.Request, via []*http.Request) error {
		if method == http.MethodPost || len(via) >= 5 || !allowedAddress(next.URL, allowed) {
			return errors.New("source redirected outside the allowed public HTTPS hosts or too many times")
		}
		next.Header.Del("Referer")
		return nil
	}
	result, err := client.Do(request)
	if err != nil {
		return nil, "", "", fmt.Errorf("request public source: %w", err)
	}
	defer result.Body.Close()
	if result.StatusCode == http.StatusTooManyRequests {
		return nil, "", "", errSourceLimit
	}
	if result.StatusCode != http.StatusOK {
		return nil, "", "", fmt.Errorf("public source returned HTTP %d", result.StatusCode)
	}
	payload, err := io.ReadAll(io.LimitReader(result.Body, maxPageBytes+1))
	if err != nil {
		return nil, "", "", fmt.Errorf("read response: %w", err)
	}
	if len(payload) > maxPageBytes {
		return nil, "", "", errors.New("source is too large to read")
	}
	return payload, result.Request.URL.String(), result.Header.Get("Content-Type"), nil
}

type searchPage struct {
	Title   string `json:"title"`
	URL     string `json:"url"`
	Summary string `json:"summary"`
}

func (service *research) search(ctx context.Context, query string) ([]searchPage, error) {
	query = strings.TrimSpace(query)
	if query == "" || len(query) > 250 {
		return nil, errors.New("search needs a short job, education or place query")
	}
	values := url.Values{"q": {query}, "limit": {"5"}}
	body, _, _, err := service.get(ctx, wikiSearch+"?"+values.Encode(), namedHost("en.wikipedia.org"))
	if err != nil {
		return nil, err
	}
	var result struct {
		Pages []struct{ Title, Key, Excerpt string } `json:"pages"`
	}
	if err := json.Unmarshal(body, &result); err != nil {
		return nil, fmt.Errorf("decode Wikipedia search: %w", err)
	}
	pages := make([]searchPage, 0, len(result.Pages))
	for _, page := range result.Pages {
		if page.Title != "" && page.Key != "" {
			pages = append(pages, searchPage{page.Title, "https://en.wikipedia.org/wiki/" + url.PathEscape(page.Key), visibleText(page.Excerpt)})
		}
	}
	return pages, nil
}

func visibleText(markup string) string {
	tokenizer := html.NewTokenizer(strings.NewReader(markup))
	var text strings.Builder
	var skipped string
	for {
		switch tokenizer.Next() {
		case html.ErrorToken:
			return strings.Join(strings.Fields(text.String()), " ")
		case html.StartTagToken:
			name, _ := tokenizer.TagName()
			if skipped == "" {
				switch string(name) {
				case "head", "script", "style", "svg", "noscript", "template":
					skipped = string(name)
				}
			}
		case html.EndTagToken:
			name, _ := tokenizer.TagName()
			if string(name) == skipped {
				skipped = ""
			}
		case html.TextToken:
			if skipped == "" {
				text.Write(tokenizer.Text())
				text.WriteByte(' ')
			}
		}
	}
}

type pagePart struct {
	Source string `json:"source"`
	Part   int    `json:"part"`
	Total  int    `json:"total_parts"`
	Text   string `json:"text"`
}

func (service *research) read(ctx context.Context, address, around string, part int) (pagePart, error) {
	body, source, contentType, err := service.get(ctx, address, publicReaderHost)
	if err != nil {
		return pagePart{}, err
	}
	format, _, err := mime.ParseMediaType(contentType)
	if err != nil {
		return pagePart{}, errors.New("the source did not return a readable content type")
	}
	var text string
	switch format {
	case "text/html", "application/xhtml+xml":
		text = visibleText(string(body))
	case "text/plain":
		text = strings.TrimSpace(string(body))
	default:
		return pagePart{}, errors.New("the source did not return an HTML or text page")
	}
	runes := []rune(text)
	total := (len(runes) + partSize - 1) / partSize
	if part == 0 {
		part = 1
		if word := strings.ToLower(strings.TrimSpace(around)); word != "" {
			for start := 0; start < len(runes); start += partSize {
				if strings.Contains(strings.ToLower(string(runes[start:min(start+partSize, len(runes))])), word) {
					part = start/partSize + 1
					break
				}
			}
		}
	}
	if part < 1 || part > total {
		return pagePart{}, fmt.Errorf("page has %d readable parts; part %d is unavailable", total, part)
	}
	start := (part - 1) * partSize
	return pagePart{source, part, total, string(runes[start:min(start+partSize, len(runes))])}, nil
}

type wageBand struct {
	Percentile     int    `json:"percentile"`
	Meaning        string `json:"meaning"`
	DollarsPerYear int    `json:"dollars_per_year"`
	Source         string `json:"source"`
}

type wageRecord struct {
	Occupation     string      `json:"occupation"`
	OccupationCode string      `json:"occupation_code"`
	Place          string      `json:"place"`
	Year           int         `json:"year"`
	AnnualWages    [3]wageBand `json:"annual_wages"`
}

var occupationCode = regexp.MustCompile(`^\d\d-\d{4}$`)

func (service *research) wage(ctx context.Context, code string) (wageRecord, error) {
	if !occupationCode.MatchString(code) {
		return wageRecord{}, errors.New("use a BLS occupation code in 00-0000 format")
	}
	if cached, ok := service.wages[code]; ok {
		return cached, nil
	}
	ctx, cancel := context.WithTimeout(ctx, 12*time.Second)
	defer cancel()
	title, err := service.occupationTitle(ctx, code)
	if err != nil {
		return wageRecord{}, err
	}
	seriesIDs := [3]string{}
	record := wageRecord{Occupation: title, OccupationCode: code, Place: "US national"}
	for index, kind := range [3]string{"12", "13", "14"} {
		seriesIDs[index] = "OEUN" + strings.Repeat("0", 13) + strings.ReplaceAll(code, "-", "") + kind
	}
	values, err := service.annualWages(ctx, seriesIDs)
	if err != nil {
		return wageRecord{}, err
	}
	for year := range values[0] {
		if year > record.Year && values[1][year] > 0 && values[2][year] > 0 {
			record.Year = year
		}
	}
	low, middle, high := values[0][record.Year], values[1][record.Year], values[2][record.Year]
	if record.Year == 0 || low > middle || middle > high {
		return wageRecord{}, errors.New("there are no complete national annual wage percentiles for this occupation")
	}
	record.AnnualWages = [3]wageBand{
		{25, "A quarter earn less than", low, wageAPI + seriesIDs[0]},
		{50, "Half earn less than", middle, wageAPI + seriesIDs[1]},
		{75, "Three quarters earn less than", high, wageAPI + seriesIDs[2]},
	}
	service.wages[code] = record
	return record, nil
}

func (service *research) occupationTitle(ctx context.Context, code string) (string, error) {
	body, _, _, err := service.get(ctx, onetOccupation+code+".00", namedHost("www.onetonline.org"))
	if err != nil {
		return "", fmt.Errorf("occupation title not found: %w", err)
	}
	tokenizer := html.NewTokenizer(bytes.NewReader(body))
	for kind := tokenizer.Next(); kind != html.ErrorToken; kind = tokenizer.Next() {
		if kind != html.StartTagToken {
			continue
		}
		name, _ := tokenizer.TagName()
		if string(name) == "title" && tokenizer.Next() == html.TextToken {
			title, matches := strings.CutPrefix(strings.TrimSpace(string(tokenizer.Text())), code+".00 - ")
			if matches && strings.TrimSpace(title) != "" {
				return strings.TrimSpace(title), nil
			}
			break
		}
	}
	return "", errors.New("occupation title not found")
}

func (service *research) annualWages(ctx context.Context, ids [3]string) ([3]map[int]int, error) {
	var values [3]map[int]int
	request, err := json.Marshal(map[string][3]string{"seriesid": ids})
	if err != nil {
		return values, fmt.Errorf("encode BLS series IDs: %w", err)
	}
	body, _, _, err := service.fetch(ctx, http.MethodPost, wageAPI, namedHost("api.bls.gov"), bytes.NewReader(request))
	if errors.Is(err, errSourceLimit) {
		return values, errors.New("the BLS daily limit is used up")
	}
	if err != nil {
		return values, err
	}
	var reply struct {
		Status  string
		Message []string
		Results struct {
			Series []struct {
				SeriesID string
				Data     []struct{ Year, Period, Value string }
			}
		}
	}
	if err := json.Unmarshal(body, &reply); err != nil {
		return values, fmt.Errorf("decode BLS wage response: %w", err)
	}
	message := strings.ToLower(strings.Join(reply.Message, " "))
	if strings.Contains(message, "threshold") || strings.Contains(message, "limit") || strings.Contains(message, "too many requests") {
		return values, errors.New("the BLS daily limit is used up")
	}
	if reply.Status != "REQUEST_SUCCEEDED" {
		return values, errors.New("BLS did not return the requested wage series")
	}
	for _, series := range reply.Results.Series {
		index := slices.Index(ids[:], series.SeriesID)
		if index < 0 || values[index] != nil {
			return values, errors.New("BLS returned an unexpected or duplicate wage series")
		}
		values[index] = make(map[int]int)
		for _, row := range series.Data {
			year, yearErr := strconv.Atoi(row.Year)
			wage, wageErr := strconv.Atoi(row.Value)
			if row.Period == "A01" && yearErr == nil && wageErr == nil && year > 0 && wage > 0 {
				values[index][year] = wage
			}
		}
	}
	return values, nil
}

func (service *research) call(ctx context.Context, params json.RawMessage) (any, error) {
	var input struct {
		Name      string
		Arguments struct {
			Query          string
			URL            string
			Around         string
			Part           int
			OccupationCode string `json:"occupation_code"`
		}
	}
	if err := json.Unmarshal(params, &input); err != nil {
		return nil, fmt.Errorf("invalid research arguments: %w", err)
	}
	switch input.Name {
	case "search":
		return service.search(ctx, input.Arguments.Query)
	case "read_page":
		return service.read(ctx, input.Arguments.URL, input.Arguments.Around, input.Arguments.Part)
	case "wage":
		return service.wage(ctx, input.Arguments.OccupationCode)
	default:
		return nil, errors.New("unknown Pathfinder research tool")
	}
}

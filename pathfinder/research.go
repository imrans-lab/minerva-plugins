package main

import (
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
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/html"
)

const wikiSearch = "https://en.wikipedia.org/w/rest.php/v1/search/page"
const wageAPI = "https://api.bls.gov/publicAPI/v1/timeseries/data/"
const maxPageBytes = 2 << 20
const partSize = 6000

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
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, address, nil)
	if err != nil || !allowedAddress(request.URL, allowed) {
		return nil, "", "", errors.New("source is outside the allowed public HTTPS hosts")
	}
	request.Header.Set("User-Agent", "Pathfinder/0.1")
	client := *service.client
	client.CheckRedirect = func(next *http.Request, via []*http.Request) error {
		if len(via) >= 5 || !allowedAddress(next.URL, allowed) {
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
		return nil, "", "", errors.New("the public source's request limit is used up")
	}
	if result.StatusCode != http.StatusOK {
		return nil, "", "", fmt.Errorf("public source returned HTTP %d", result.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(result.Body, maxPageBytes+1))
	if err != nil {
		return nil, "", "", fmt.Errorf("read response: %w", err)
	}
	if len(body) > maxPageBytes {
		return nil, "", "", errors.New("source is too large to read")
	}
	return body, result.Request.URL.String(), result.Header.Get("Content-Type"), nil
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

type wageRecord struct {
	OccupationCode string    `json:"occupation_code"`
	Place          string    `json:"place"`
	Year           int       `json:"year"`
	Low            int       `json:"low"`
	Middle         int       `json:"middle"`
	High           int       `json:"high"`
	Sources        [3]string `json:"sources"`
}

var occupationCode = regexp.MustCompile(`^\d\d-\d{4}$`)

func (service *research) wage(ctx context.Context, code string) (wageRecord, error) {
	if !occupationCode.MatchString(code) {
		return wageRecord{}, errors.New("use a BLS occupation code in 00-0000 format")
	}
	if cached, ok := service.wages[code]; ok {
		return cached, nil
	}
	values := [3]map[int]int{}
	record := wageRecord{OccupationCode: code, Place: "US national"}
	for index, kind := range [3]string{"12", "13", "14"} {
		seriesID := "OEUN" + strings.Repeat("0", 13) + strings.ReplaceAll(code, "-", "") + kind
		record.Sources[index] = wageAPI + seriesID
		var err error
		if values[index], err = service.annualWages(ctx, record.Sources[index], seriesID); err != nil {
			return wageRecord{}, err
		}
	}
	for year := range values[0] {
		if year > record.Year && values[1][year] > 0 && values[2][year] > 0 {
			record.Year = year
		}
	}
	record.Low, record.Middle, record.High = values[0][record.Year], values[1][record.Year], values[2][record.Year]
	if record.Year == 0 || record.Low > record.Middle || record.Middle > record.High {
		return wageRecord{}, errors.New("there are no complete national annual wage percentiles for this occupation")
	}
	service.wages[code] = record
	return record, nil
}

func (service *research) annualWages(ctx context.Context, address, seriesID string) (map[int]int, error) {
	body, _, _, err := service.get(ctx, address, namedHost("api.bls.gov"))
	if err != nil {
		return nil, err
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
		return nil, fmt.Errorf("decode BLS wage response: %w", err)
	}
	message := strings.ToLower(strings.Join(reply.Message, " "))
	if strings.Contains(message, "threshold") || strings.Contains(message, "limit") {
		return nil, errors.New("the BLS daily limit is used up")
	}
	if reply.Status != "REQUEST_SUCCEEDED" || len(reply.Results.Series) != 1 || reply.Results.Series[0].SeriesID != seriesID {
		return nil, errors.New("BLS did not return the requested wage series")
	}
	values := make(map[int]int)
	for _, row := range reply.Results.Series[0].Data {
		year, yearErr := strconv.Atoi(row.Year)
		wage, wageErr := strconv.Atoi(row.Value)
		if row.Period == "A01" && yearErr == nil && wageErr == nil && year > 0 && wage > 0 {
			values[year] = wage
		}
	}
	if len(values) == 0 {
		return nil, errors.New("BLS has no national annual wage figures for this occupation")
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

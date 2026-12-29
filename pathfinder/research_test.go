package main

import (
	"encoding/json"
	"io"
	"net/http"
	"reflect"
	"strings"
	"testing"
)

type replyTransport func(*http.Request) (*http.Response, error)

func (send replyTransport) RoundTrip(request *http.Request) (*http.Response, error) {
	return send(request)
}

func TestResearchFromSavedReplies(t *testing.T) {
	const searchURL = "https://en.wikipedia.org/w/rest.php/v1/search/page?limit=5&q=electrical+apprenticeship"
	const guideURL = "https://training.example.edu/guide"
	const syllabusURL = "https://training.example.edu/syllabus"
	const redirectURL = "https://training.example.edu/redirect"
	const refusedURL = "https://training.example.com/guide"
	const occupationURL = "https://www.onetonline.org/link/summary/47-2111.00"
	const wageURL = "https://api.bls.gov/publicAPI/v1/timeseries/data/"
	series := [3]string{"OEUN000000000000047211112", "OEUN000000000000047211113", "OEUN000000000000047211114"}
	const wages = `{"status":"REQUEST_SUCCEEDED","message":[],"Results":{"series":[
	  {"seriesID":"OEUN000000000000047211112","data":[
	    {"year":"2026","period":"A01","value":"50100"},{"year":"2025","period":"A01","value":"49430"}]},
	  {"seriesID":"OEUN000000000000047211114","data":[
	    {"year":"2026","period":"M01","value":"84000"},{"year":"2025","period":"A01","value":"83940"}]},
	  {"seriesID":"OEUN000000000000047211113","data":[
	    {"year":"2026","period":"A01","value":"63200"},{"year":"2025","period":"A01","value":"63190"}]}
	]}}`

	type savedReply struct {
		status   int
		format   string
		body     string
		location string
	}
	replies := map[string]savedReply{
		"GET " + searchURL: {200, "application/json", `{"pages":[{"title":"Electrical apprenticeship",
			"key":"Electrical_apprenticeship","excerpt":"Practice <b>in a simulator.</b>"}]}`, ""},
		"GET " + guideURL:      {302, "", "", syllabusURL},
		"GET " + syllabusURL:   {200, "text/html; charset=utf-8", "<head><title>Hidden title</title></head><body><p>Work &amp; study</p><script>hidden()</script><p>Practice safely.</p></body>", ""},
		"GET " + redirectURL:   {302, "", "", refusedURL},
		"GET " + occupationURL: {200, "text/html", "<title>47-2111.00 - Electricians</title>", ""},
		"POST " + wageURL:      {200, "application/json", wages, ""},
	}
	var requests []string
	client := &http.Client{Transport: replyTransport(func(request *http.Request) (*http.Response, error) {
		key := request.Method + " " + request.URL.String()
		requests = append(requests, key)
		saved, ok := replies[key]
		if !ok {
			t.Fatalf("request escaped the saved replies: %s", key)
		}
		if request.Method == http.MethodPost {
			var body struct {
				Series [3]string `json:"seriesid"`
			}
			if err := json.NewDecoder(request.Body).Decode(&body); err != nil || body.Series != series {
				t.Fatalf("requested BLS series = %v, decode error = %v", body.Series, err)
			}
		}
		headers := make(http.Header)
		headers.Set("Content-Type", saved.format)
		if saved.location != "" {
			headers.Set("Location", saved.location)
		}
		return &http.Response{StatusCode: saved.status, Header: headers,
			Body: io.NopCloser(strings.NewReader(saved.body)), Request: request}, nil
	})}
	newService := func() *research { return &research{client: client, wages: make(map[string]wageRecord)} }
	ctx := t.Context()
	service := newService()

	results, err := service.search(ctx, "electrical apprenticeship")
	expected := []searchPage{{Title: "Electrical apprenticeship",
		URL: "https://en.wikipedia.org/wiki/Electrical_apprenticeship", Summary: "Practice in a simulator."}}
	if err != nil || !reflect.DeepEqual(results, expected) {
		t.Fatalf("search = %#v, err = %v", results, err)
	}

	page, err := service.read(ctx, guideURL, "study", 0)
	if want := (pagePart{Source: syllabusURL, Part: 1, Total: 1, Text: "Work & study Practice safely."}); err != nil || page != want {
		t.Fatalf("page = %#v, err = %v, want %#v", page, err, want)
	}
	before := len(requests)
	_, err = service.read(ctx, refusedURL, "", 1)
	if err == nil || len(requests) != before {
		t.Fatalf("direct refusal = %v, subsequent requests = %v", err, requests[before:])
	}
	_, err = service.read(ctx, redirectURL, "", 1)
	if err == nil || !reflect.DeepEqual(requests[before:], []string{"GET " + redirectURL}) {
		t.Fatalf("redirect refusal = %v, subsequent requests = %v", err, requests[before:])
	}

	record, err := service.wage(ctx, "47-2111")
	if err != nil || record.Occupation != "Electricians" || record.OccupationCode != "47-2111" ||
		record.Place != "US national" || record.Year != 2025 {
		t.Fatalf("wage record = %#v, err = %v", record, err)
	}
	for index, band := range record.AnnualWages {
		if band.Percentile != [3]int{25, 50, 75}[index] || band.DollarsPerYear != [3]int{49430, 63190, 83940}[index] ||
			band.Source != wageURL+series[index] {
			t.Errorf("wage band %d = %#v", index, band)
		}
	}

	for _, failure := range []struct {
		reply savedReply
		want  string
	}{
		{savedReply{status: 200, format: "application/json", body: `{"status":"REQUEST_SUCCEEDED","Results":{"series":[
			{"seriesID":"OEUN000000000000047211113","data":[{"year":"2025","period":"A01","value":"63190"}]}
		]}}`}, ""},
		{savedReply{status: 403}, ""},
		{savedReply{status: 429}, "limit is used up"},
		{savedReply{status: 200, format: "application/json", body: `{"status":"REQUEST_NOT_PROCESSED","message":["Daily threshold reached"]}`}, "limit is used up"},
	} {
		replies["POST "+wageURL] = failure.reply
		record, err := newService().wage(ctx, "47-2111")
		if err == nil || !strings.Contains(err.Error(), failure.want) || record != (wageRecord{}) {
			t.Errorf("saved reply %#v yielded wage %#v and error %v, want error containing %q", failure.reply, record, err, failure.want)
		}
	}
}

package core

import (
	"encoding/json"
	"reflect"
	"testing"
	"time"
)

func TestParseDnsResolveLog(t *testing.T) {
	now := time.Date(2026, 12, 19, 8, 0, 0, 0, time.UTC)
	query, ok := parseDnsLog("[DNS] resolve www.example.com A from tls://1.1.1.1:853", now)
	if !ok {
		t.Fatal("resolve log was not parsed")
	}
	if query.Domain != "www.example.com" || query.Type != "A" || query.Upstream != "tls://1.1.1.1:853" || query.Initiator != "" {
		t.Fatalf("query = %+v", query)
	}
	if !query.Time.Equal(now) || len(query.Answers) != 0 {
		t.Fatalf("time/answers = %v/%v", query.Time, query.Answers)
	}
}

func TestParseDnsResultLog(t *testing.T) {
	query, ok := parseDnsLog("[DNS] www.example.com --> 93.184.216.34, edge.example.net. from https://dns.google/dns-query", time.Now())
	if !ok {
		t.Fatal("result log was not parsed")
	}
	if query.Domain != "www.example.com" || query.Upstream != "https://dns.google/dns-query" || query.Initiator != "" {
		t.Fatalf("query = %+v", query)
	}
	want := []string{"93.184.216.34", "edge.example.net"}
	if !reflect.DeepEqual(query.Answers, want) {
		t.Fatalf("answers = %q, want %q", query.Answers, want)
	}
}

func TestParseDnsCacheAndErrorLogs(t *testing.T) {
	resolved, ok := parseDnsLog("[DNS] example.com --> 1.2.3.4", time.Now())
	if !ok || resolved.Domain != "example.com" || !reflect.DeepEqual(resolved.Answers, []string{"1.2.3.4"}) {
		t.Fatalf("resolved = %+v, parsed = %v", resolved, ok)
	}
	resolveFailure, ok := parseDnsLog("[DNS] resolve missing.test error: i/o timeout", time.Now())
	if !ok || resolveFailure.Error != "i/o timeout" || resolveFailure.Domain != "missing.test" {
		t.Fatalf("resolve failure = %+v, parsed = %v", resolveFailure, ok)
	}
	cached, ok := parseDnsLog("[DNS] cache hit example.com. --> 1.2.3.4, expire at 2026-12-19T08:00:00Z", time.Now())
	if !ok || !cached.Cached || cached.Domain != "example.com" || !reflect.DeepEqual(cached.Answers, []string{"1.2.3.4"}) {
		t.Fatalf("cached = %+v, parsed = %v", cached, ok)
	}
	failure, ok := parseDnsLog("[DNS Server] Exchange ;example.com.\tIN\t AAAA failed: i/o timeout", time.Now())
	if !ok || failure.Error != "i/o timeout" || failure.Domain != "example.com" || failure.Type != "AAAA" {
		t.Fatalf("failure = %+v, parsed = %v", failure, ok)
	}
	data, err := json.Marshal(failure)
	if err != nil {
		t.Fatal(err)
	}
	if len(data) == 0 {
		t.Fatal("failure did not marshal")
	}
}

func TestParseDnsLogIgnoresOtherLogs(t *testing.T) {
	if _, ok := parseDnsLog("[TCP] accepted connection", time.Now()); ok {
		t.Fatal("non-DNS log was parsed")
	}
	if _, ok := parseDnsLog("[DNS] unrecognized payload", time.Now()); ok {
		t.Fatal("unrecognized DNS log was parsed")
	}
	if _, ok := parseDnsLog("[DNS] cache hit example.com --> 1.2.3.4", time.Now()); ok {
		t.Fatal("malformed cache hit log without expire clause was parsed")
	}
	if !hasLoopLogMessage("REJECT Loopback Connection to: 127.0.0.1:7890") {
		t.Fatal("case-insensitive loop message was not detected")
	}
	if hasLoopLogMessage("[TCP] accepted connection") {
		t.Fatal("ordinary log falsely matched loop detection")
	}
}

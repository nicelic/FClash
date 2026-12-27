package core

import (
	"net/netip"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

func newTestEndpointTracker(t *testing.T, osName string, statePath string, now *time.Time) *processEndpointsTracker {
	t.Helper()
	tracker := newProcessEndpointsTracker()
	tracker.osName = osName
	tracker.now = func() time.Time { return *now }
	tracker.pathFn = func() string { return statePath }
	tracker.flushDelay = 10 * time.Second
	tracker.backupDelay = 5 * time.Minute
	tracker.iterate = nil
	return tracker
}

func makeEndpointSample(id string, meta *constant.Metadata, chains ...string) processTrafficSample {
	return processTrafficSample{
		id: id,
		info: &statistic.TrackerInfo{
			Metadata: meta,
			Chain:    chains,
		},
	}
}

func TestProcessEndpointsRecordsAsIsNormalizesAndDeduplicates(t *testing.T) {
	dir := t.TempDir()
	now := time.Unix(1_700_000_000, 0)
	tracker := newTestEndpointTracker(t, "windows", filepath.Join(dir, processEndpointsFileName), &now)
	defer tracker.resetMemory()

	mappedV4 := netip.MustParseAddr("::ffff:1.1.1.1")
	fakeIP := netip.MustParseAddr("198.18.0.15")
	privateIP := netip.MustParseAddr("192.168.1.1")

	samples := []processTrafficSample{
		makeEndpointSample("c1", &constant.Metadata{
			Process:     "Edge.exe",
			ProcessPath: `C:\Edge\msedge.exe`,
			Host:        "Example.COM.",
			DstIP:       mappedV4,
		}, "REJECT"),
		makeEndpointSample("c2", &constant.Metadata{
			Process:     "Edge.exe",
			ProcessPath: `C:\EDGE\msedge.exe`,
			SniffHost:   "sniff.example.org",
			DstIP:       fakeIP,
		}, "DIRECT"),
		makeEndpointSample("c3", &constant.Metadata{
			Process:     "Edge.exe",
			ProcessPath: `C:\Edge\msedge.exe`,
			Host:        "10.0.0.5",
			RemoteDst:   "[2001:db8::1]:443",
		}, "DIRECT"),
		makeEndpointSample("c4", &constant.Metadata{
			Process:     "Edge.exe",
			ProcessPath: `C:\Edge\msedge.exe`,
			Host:        "10.0.0.5",
		}, "DIRECT"),
		makeEndpointSample("c5", &constant.Metadata{
			Process:     "Edge.exe",
			ProcessPath: `C:\Edge\msedge.exe`,
			DstIP:       privateIP,
		}, "DIRECT"),
		makeEndpointSample("inner", &constant.Metadata{
			Type:    constant.INNER,
			Process: "FlClash.exe",
			Host:    "ignored.internal",
			DstIP:   netip.MustParseAddr("8.8.8.8"),
		}, "DIRECT"),
	}

	tracker.poll(samples)
	// Same active connection IDs polled again must not double-count.
	tracker.poll(samples)

	// New connection populates SniffHost later for an already-seen ID that lacked a domain.
	lateDomainSample := makeEndpointSample("c5", &constant.Metadata{
		Process:     "Edge.exe",
		ProcessPath: `C:\Edge\msedge.exe`,
		DstIP:       privateIP,
		SniffHost:   "late.example.net",
	}, "DIRECT")
	tracker.poll([]processTrafficSample{lateDomainSample})

	snap := tracker.snapshot(ProcessEndpointsRequest{
		Key:       `C:\Edge\msedge.exe`,
		IsWindows: true,
		Layout: EndpointLayoutMetrics{
			MaxCharsPerLine:      40,
			FirstLineHeight:      16,
			LineAdvance:          16,
			BubbleVerticalChrome: 10,
			ItemGap:              6,
			BodyHeight:           400,
		},
	})
	if snap.IPTotal != 5 {
		t.Fatalf("IPTotal = %d, want 5; got %+v", snap.IPTotal, snap.IPs)
	}
	if snap.DomainTotal != 3 {
		t.Fatalf("DomainTotal = %d, want 3; got %+v", snap.DomainTotal, snap.Domains)
	}
	if !snap.HasAnyData {
		t.Fatal("expected HasAnyData = true")
	}

	// Verify sinceRev short-circuits unchanged reads.
	unchanged := tracker.snapshot(ProcessEndpointsRequest{
		Key:       `C:\Edge\msedge.exe`,
		IsWindows: true,
		SinceRev:  snap.Rev,
		Layout:    EndpointLayoutMetrics{MaxCharsPerLine: 40, BodyHeight: 400},
	})
	if !unchanged.Unchanged || unchanged.Rev != snap.Rev {
		t.Fatalf("expected unchanged snapshot, got %+v", unchanged)
	}
}

func TestProcessEndpointsProcessNameAggregationAndSortOrders(t *testing.T) {
	dir := t.TempDir()
	now := time.Unix(1_700_000_000, 0)
	tracker := newTestEndpointTracker(t, "windows", filepath.Join(dir, processEndpointsFileName), &now)
	defer tracker.resetMemory()

	tracker.poll([]processTrafficSample{
		makeEndpointSample("a1", &constant.Metadata{
			Process:     "app.exe",
			ProcessPath: `C:\DirA\app.exe`,
			Host:        "alpha.test",
		}),
	})
	now = now.Add(10 * time.Second)
	tracker.poll([]processTrafficSample{
		makeEndpointSample("b1", &constant.Metadata{
			Process:     "app.exe",
			ProcessPath: `C:\DirB\app.exe`,
			Host:        "alpha.test",
		}),
		makeEndpointSample("b2", &constant.Metadata{
			Process:     "app.exe",
			ProcessPath: `C:\DirB\app.exe`,
			Host:        "zeta.test",
		}),
	})
	now = now.Add(10 * time.Second)
	tracker.poll([]processTrafficSample{
		makeEndpointSample("b3", &constant.Metadata{
			Process:     "app.exe",
			ProcessPath: `C:\DirB\app.exe`,
			Host:        "beta.test",
		}),
	})

	baseReq := ProcessEndpointsRequest{
		Key:       "APP.EXE",
		MatchType: endpointMatchProcessName,
		IsWindows: true,
		Layout: EndpointLayoutMetrics{
			MaxCharsPerLine:      40,
			FirstLineHeight:      16,
			LineAdvance:          16,
			BubbleVerticalChrome: 10,
			ItemGap:              6,
			BodyHeight:           300,
		},
	}

	checkOrder := func(sortOrder string, want []string) {
		t.Helper()
		req := baseReq
		req.Sort = sortOrder
		snap := tracker.snapshot(req)
		if len(snap.Domains) != len(want) {
			t.Fatalf("sort %s len = %d, want %d", sortOrder, len(snap.Domains), len(want))
		}
		for i, w := range want {
			if snap.Domains[i].Value != w {
				t.Fatalf("sort %s [%d] = %q, want %q", sortOrder, i, snap.Domains[i].Value, w)
			}
		}
	}

	checkOrder(endpointSortCountDesc, []string{"alpha.test", "beta.test", "zeta.test"})
	checkOrder(endpointSortCountAsc, []string{"beta.test", "zeta.test", "alpha.test"})
	checkOrder(endpointSortRecentDesc, []string{"beta.test", "alpha.test", "zeta.test"})
	checkOrder(endpointSortRecentAsc, []string{"alpha.test", "zeta.test", "beta.test"})
	checkOrder(endpointSortNameAsc, []string{"alpha.test", "beta.test", "zeta.test"})
	checkOrder(endpointSortNameDesc, []string{"zeta.test", "beta.test", "alpha.test"})

	snap := tracker.snapshot(baseReq)
	if snap.Domains[0].Count != 2 {
		t.Fatalf("aggregated alpha.test count = %d, want 2", snap.Domains[0].Count)
	}

	// Search preserves HasAnyData even when zero results match, and truncates UTF-8 safely.
	searchReq := baseReq
	searchReq.Query = "no-match-xyz"
	emptySearch := tracker.snapshot(searchReq)
	if emptySearch.DomainTotal != 0 || !emptySearch.HasAnyData {
		t.Fatalf("unexpected empty search snapshot: %+v", emptySearch)
	}
	longUTF8 := truncateUTF8Bytes("测试", 4)
	if longUTF8 != "测" {
		t.Fatalf("truncateUTF8Bytes cut mid-rune: got %q", longUTF8)
	}
}

func TestProcessEndpointsEvictsColdestAndFlagsLimitReached(t *testing.T) {
	dir := t.TempDir()
	now := time.Unix(1_700_000_000, 0)
	tracker := newTestEndpointTracker(t, "android", filepath.Join(dir, processEndpointsFileName), &now)
	tracker.maxPerKind = 3
	defer tracker.resetMemory()

	// Record d1 (count 2, old), d2 (count 1, oldest -> should be evicted), d3 (count 1, newer).
	tracker.poll([]processTrafficSample{
		makeEndpointSample("1", &constant.Metadata{Process: "com.test", Host: "d1.test"}),
		makeEndpointSample("2", &constant.Metadata{Process: "com.test", Host: "d2.test"}),
	})
	now = now.Add(time.Second)
	tracker.poll([]processTrafficSample{
		makeEndpointSample("3", &constant.Metadata{Process: "com.test", Host: "d1.test"}),
		makeEndpointSample("4", &constant.Metadata{Process: "com.test", Host: "d3.test"}),
	})
	now = now.Add(time.Second)
	tracker.poll([]processTrafficSample{
		makeEndpointSample("5", &constant.Metadata{Process: "com.test", Host: "d4.test"}),
	})

	snap := tracker.snapshot(ProcessEndpointsRequest{
		Key:    "com.test",
		Sort:   endpointSortNameAsc,
		Layout: EndpointLayoutMetrics{MaxCharsPerLine: 40, FirstLineHeight: 16, LineAdvance: 16, BubbleVerticalChrome: 10, ItemGap: 6, BodyHeight: 300},
	})
	if !snap.DomainLimitReached || snap.IPLimitReached {
		t.Fatalf("limit flags = (ip:%v, domain:%v), want (false, true)", snap.IPLimitReached, snap.DomainLimitReached)
	}
	want := []string{"d1.test", "d3.test", "d4.test"}
	if len(snap.Domains) != len(want) {
		t.Fatalf("domains len = %d, want %d (%+v)", len(snap.Domains), len(want), snap.Domains)
	}
	for i, w := range want {
		if snap.Domains[i].Value != w {
			t.Fatalf("domain[%d] = %q, want %q", i, snap.Domains[i].Value, w)
		}
	}
}

func TestProcessEndpointsAtomicWrapAndZeroScrollPaging(t *testing.T) {
	lines, onNewLine := layoutEndpointLines("abc.example.com", 999, 18)
	if !onNewLine || len(lines) != 1 || lines[0] != "abc.example.com" {
		t.Fatalf("expected X999 pushed to new line at width 18: lines=%v onNewLine=%v", lines, onNewLine)
	}
	lines, onNewLine = layoutEndpointLines("abc.example.com", 999, 19)
	if onNewLine || len(lines) != 1 || lines[0] != "abc.example.com" {
		t.Fatalf("expected X999 inline at width 19: lines=%v onNewLine=%v", lines, onNewLine)
	}

	dir := t.TempDir()
	now := time.Unix(1_700_000_000, 0)
	tracker := newTestEndpointTracker(t, "linux", filepath.Join(dir, processEndpointsFileName), &now)
	defer tracker.resetMemory()

	tracker.poll([]processTrafficSample{
		makeEndpointSample("1", &constant.Metadata{
			ProcessPath: "/usr/bin/curl",
			DstIP:       netip.MustParseAddr("1.1.1.1"),
			Host:        "short.a",
		}),
		makeEndpointSample("2", &constant.Metadata{
			ProcessPath: "/usr/bin/curl",
			Host:        "very-long-domain-name.example.org",
		}),
		makeEndpointSample("3", &constant.Metadata{
			ProcessPath: "/usr/bin/curl",
			Host:        "third.b",
		}),
	})

	// Wide: each bubble is 1 line (26px high), gap 6px; 3 bubbles = 26*3 + 6*2 = 90px -> 1 page.
	wide := tracker.snapshot(ProcessEndpointsRequest{
		Key:  "/usr/bin/curl",
		Sort: endpointSortNameAsc,
		Layout: EndpointLayoutMetrics{
			MaxCharsPerLine:      45,
			FirstLineHeight:      16,
			LineAdvance:          16,
			BubbleVerticalChrome: 10,
			ItemGap:              6,
			BodyHeight:           90,
		},
	})
	if wide.TotalPages != 1 || len(wide.Domains) != 3 {
		t.Fatalf("wide snapshot pages=%d domains=%d, want 1 and 3", wide.TotalPages, len(wide.Domains))
	}

	// Narrow: long domain wraps to 3 lines (58px high), moving to page 2 without splitting.
	narrowPage1 := tracker.snapshot(ProcessEndpointsRequest{
		Key:  "/usr/bin/curl",
		Sort: endpointSortNameAsc,
		Page: 1,
		Layout: EndpointLayoutMetrics{
			MaxCharsPerLine:      14,
			FirstLineHeight:      16,
			LineAdvance:          16,
			BubbleVerticalChrome: 10,
			ItemGap:              6,
			BodyHeight:           60,
		},
	})
	if narrowPage1.TotalPages != 2 || len(narrowPage1.Domains) != 2 || len(narrowPage1.IPs) != 1 {
		t.Fatalf("narrow page 1 unexpected: %+v", narrowPage1)
	}

	narrowPage2 := tracker.snapshot(ProcessEndpointsRequest{
		Key:  "/usr/bin/curl",
		Sort: endpointSortNameAsc,
		Page: 99,
		Layout: EndpointLayoutMetrics{
			MaxCharsPerLine:      14,
			FirstLineHeight:      16,
			LineAdvance:          16,
			BubbleVerticalChrome: 10,
			ItemGap:              6,
			BodyHeight:           60,
		},
	})
	if narrowPage2.Page != 2 || len(narrowPage2.IPs) != 0 || len(narrowPage2.Domains) != 1 {
		t.Fatalf("narrow page 2 unexpected: %+v", narrowPage2)
	}
	if narrowPage2.Domains[0].Value != "very-long-domain-name.example.org" || len(narrowPage2.Domains[0].Lines) < 2 {
		t.Fatalf("expected atomic wrapped long domain on page 2, got %+v", narrowPage2.Domains[0])
	}
}

func TestProcessEndpointsPersistsRecoversBackupAndResets(t *testing.T) {
	dir := t.TempDir()
	statePath := filepath.Join(dir, processEndpointsFileName)
	now := time.Unix(1_700_000_000, 0)
	tracker := newTestEndpointTracker(t, "linux", statePath, &now)
	defer tracker.resetMemory()

	tracker.poll([]processTrafficSample{
		makeEndpointSample("k1", &constant.Metadata{ProcessPath: "/bin/a", Host: "a.test"}),
		makeEndpointSample("k2", &constant.Metadata{ProcessPath: "/bin/b", Host: "b.test"}),
	})
	tracker.flushSync()

	// Write a second update so the first valid file is rotated to .bak.
	now = now.Add(6 * time.Minute)
	tracker.poll([]processTrafficSample{
		makeEndpointSample("k3", &constant.Metadata{ProcessPath: "/bin/a", Host: "a2.test"}),
	})
	tracker.flushSync()
	tracker.resetMemory()

	if err := os.WriteFile(endpointDBPath(statePath), []byte("{corrupted"), 0o644); err != nil {
		t.Fatal(err)
	}

	recovered := newTestEndpointTracker(t, "linux", statePath, &now)
	defer recovered.resetMemory()
	snapA := recovered.snapshot(ProcessEndpointsRequest{
		Key:    "/bin/a",
		Layout: EndpointLayoutMetrics{MaxCharsPerLine: 40, FirstLineHeight: 16, LineAdvance: 16, BubbleVerticalChrome: 10, ItemGap: 6, BodyHeight: 300},
	})
	if snapA.DomainTotal != 1 || snapA.Domains[0].Value != "a.test" {
		t.Fatalf("backup recovery failed: %+v", snapA)
	}

	// Single-process reset leaves /bin/b untouched and re-baselines live /bin/a trackers.
	recovered.iterate = func(fn func(statistic.Tracker) bool) {
		fn(&fakeLiveTracker{
			id:   "live-a",
			info: &statistic.TrackerInfo{Metadata: &constant.Metadata{ProcessPath: "/bin/a", Host: "live.test"}},
		})
	}
	recovered.reset(ResetProcessEndpointsParams{Key: "/bin/a"})
	recovered.poll([]processTrafficSample{
		makeEndpointSample("live-a", &constant.Metadata{ProcessPath: "/bin/a", Host: "live.test"}),
	})
	afterSingle := recovered.snapshot(ProcessEndpointsRequest{
		Key:    "/bin/a",
		Layout: EndpointLayoutMetrics{MaxCharsPerLine: 40, FirstLineHeight: 16, LineAdvance: 16, BubbleVerticalChrome: 10, ItemGap: 6, BodyHeight: 300},
	})
	if afterSingle.DomainTotal != 0 || afterSingle.HasAnyData || afterSingle.Rev == snapA.Rev {
		t.Fatalf("single reset unexpected: %+v (prev rev %d)", afterSingle, snapA.Rev)
	}
	stillB := recovered.snapshot(ProcessEndpointsRequest{
		Key:    "/bin/b",
		Layout: EndpointLayoutMetrics{MaxCharsPerLine: 40, FirstLineHeight: 16, LineAdvance: 16, BubbleVerticalChrome: 10, ItemGap: 6, BodyHeight: 300},
	})
	if stillB.DomainTotal != 1 {
		t.Fatalf("expected /bin/b intact, got %+v", stillB)
	}

	recovered.reset(ResetProcessEndpointsParams{All: true})
	afterAll := recovered.snapshot(ProcessEndpointsRequest{
		Key:    "/bin/b",
		Layout: EndpointLayoutMetrics{MaxCharsPerLine: 40, FirstLineHeight: 16, LineAdvance: 16, BubbleVerticalChrome: 10, ItemGap: 6, BodyHeight: 300},
	})
	if afterAll.DomainTotal != 0 || afterAll.HasAnyData {
		t.Fatalf("global reset unexpected: %+v", afterAll)
	}
}

func TestProcessEndpointsMigratesLegacyJSONAndFlushesDirtyBatch(t *testing.T) {
	dir := t.TempDir()
	statePath := filepath.Join(dir, processEndpointsFileName)
	legacy := `{"v":1,"p":{"/bin/legacy":{"i":[["1.1.1.1",3,1700000000000]],"d":[["legacy.test",2,1700000001000]],"il":false,"dl":false}}}`
	if err := os.WriteFile(statePath, []byte(legacy), 0o600); err != nil {
		t.Fatal(err)
	}

	now := time.Unix(1_700_000_002, 0)
	tracker := newTestEndpointTracker(t, "linux", statePath, &now)
	defer tracker.resetMemory()

	snap := tracker.snapshot(ProcessEndpointsRequest{
		Key:    "/bin/legacy",
		Layout: EndpointLayoutMetrics{MaxCharsPerLine: 40, FirstLineHeight: 16, LineAdvance: 16, BubbleVerticalChrome: 10, ItemGap: 6, BodyHeight: 300},
	})
	if snap.IPTotal != 1 || snap.DomainTotal != 1 || snap.Domains[0].Value != "legacy.test" || snap.IPs[0].Count != 3 {
		t.Fatalf("legacy migration failed: %+v", snap)
	}
	if _, err := os.Stat(statePath + ".migrated"); err != nil {
		t.Fatalf("expected legacy json renamed to .migrated: %v", err)
	}

	tracker.dirtyLimit = 4
	samples := []processTrafficSample{
		makeEndpointSample("d1", &constant.Metadata{ProcessPath: "/bin/burst", Host: "h1.test", DstIP: netip.MustParseAddr("1.0.0.1")}),
		makeEndpointSample("d2", &constant.Metadata{ProcessPath: "/bin/burst", Host: "h2.test", DstIP: netip.MustParseAddr("1.0.0.2")}),
	}
	tracker.poll(samples)
	tracker.mu.Lock()
	remaining := len(tracker.dirtyBatch)
	tracker.mu.Unlock()
	if remaining != 0 {
		t.Fatalf("expected dirtyBatch flushed at limit, remaining = %d", remaining)
	}
}

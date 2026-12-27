package core

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/metacubex/mihomo/common/atomic"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

func newTestTrafficInfo(
	meta *constant.Metadata,
	chains []string,
	upload, download int64,
) *statistic.TrackerInfo {
	return &statistic.TrackerInfo{
		Metadata:      meta,
		Chain:         chains,
		UploadTotal:   atomic.NewInt64(upload),
		DownloadTotal: atomic.NewInt64(download),
	}
}

func TestProcessTrafficSplitsDirectAndProxyAndIgnoresIdle(t *testing.T) {
	dir := t.TempDir()
	statePath := filepath.Join(dir, processTrafficFileName)
	now := time.Unix(1_700_000_000, 0)
	tracker := newProcessTrafficTracker()
	tracker.osName = "windows"
	tracker.now = func() time.Time { return now }
	tracker.pathFn = func() string { return statePath }
	tracker.flushDelay = 10 * time.Second
	tracker.lookupType = func(name string) (constant.AdapterType, bool) {
		switch name {
		case "MyDirect":
			return constant.Direct, true
		case "Blocked":
			return constant.Reject, true
		default:
			return constant.Vless, true
		}
	}

	stamp, ts := tracker.beginPoll()
	tracker.observe("idle", newTestTrafficInfo(&constant.Metadata{
		Process:     "Idle.exe",
		ProcessPath: `C:\Apps\Idle.exe`,
	}, []string{"DIRECT"}, 0, 0), stamp, ts)
	tracker.observe("reject", newTestTrafficInfo(&constant.Metadata{
		Process:     "Ad.exe",
		ProcessPath: `C:\Apps\Ad.exe`,
	}, []string{"Blocked"}, 100, 200), stamp, ts)
	tracker.observe("inner", newTestTrafficInfo(&constant.Metadata{
		Type:    constant.INNER,
		Process: "FlClash.exe",
	}, []string{"DIRECT"}, 500, 500), stamp, ts)
	tracker.observe("d1", newTestTrafficInfo(&constant.Metadata{
		Process:     "Edge.exe",
		ProcessPath: `C:\Edge\msedge.exe`,
	}, []string{"MyDirect"}, 1000, 2000), stamp, ts)
	tracker.observe("p1", newTestTrafficInfo(&constant.Metadata{
		Process:     "Edge.exe",
		ProcessPath: `C:\EDGE\msedge.exe`,
	}, []string{"HK-01", "Proxy"}, 300, 4000), stamp, ts)
	tracker.endPoll(stamp)

	snap := tracker.snapshot(ProcessTrafficRequest{})
	if len(snap.Items) != 1 {
		t.Fatalf("items = %+v, want only msedge.exe", snap.Items)
	}
	got := snap.Items[0]
	if got.Key != `c:\edge\msedge.exe` ||
		got.DirectUp != 1000 || got.DirectDown != 2000 ||
		got.ProxyUp != 300 || got.ProxyDown != 4000 {
		t.Fatalf("unexpected totals: %+v", got)
	}

	unchanged := tracker.snapshot(ProcessTrafficRequest{SinceRev: snap.Rev})
	if !unchanged.Unchanged || len(unchanged.Items) != 0 {
		t.Fatalf("expected unchanged response, got %+v", unchanged)
	}

	stamp, ts = tracker.beginPoll()
	tracker.observe("d1", newTestTrafficInfo(&constant.Metadata{
		Process:     "Edge.exe",
		ProcessPath: `C:\Edge\msedge.exe`,
	}, []string{"MyDirect"}, 1500, 2600), stamp, ts)
	tracker.endPoll(stamp)

	updated := tracker.snapshot(ProcessTrafficRequest{SinceRev: snap.Rev})
	if updated.Unchanged || len(updated.Items) != 1 {
		t.Fatalf("expected updated response, got %+v", updated)
	}
	if updated.Items[0].DirectUp != 1500 || updated.Items[0].DirectDown != 2600 {
		t.Fatalf("unexpected delta totals: %+v", updated.Items[0])
	}
	tracker.resetMemory()
}

func TestProcessTrafficPersistsRecoversBackupAndResetsCycle(t *testing.T) {
	dir := t.TempDir()
	statePath := filepath.Join(dir, processTrafficFileName)
	now := time.Unix(1_700_000_000, 0)

	tracker := newProcessTrafficTracker()
	tracker.osName = "android"
	tracker.now = func() time.Time { return now }
	tracker.pathFn = func() string { return statePath }
	tracker.flushDelay = 10 * time.Second
	tracker.lookupType = nil

	tracker.setConfig(ProcessTrafficConfigParams{ResetDays: 2})
	stamp, ts := tracker.beginPoll()
	tracker.observe("a1", newTestTrafficInfo(&constant.Metadata{
		Process: "com.example.app",
	}, []string{"Node-A"}, 2048, 4096), stamp, ts)
	tracker.endPoll(stamp)
	tracker.flushSync()

	// Write a second update so the first valid file becomes .bak.
	stamp, ts = tracker.beginPoll()
	tracker.observe("a1", newTestTrafficInfo(&constant.Metadata{
		Process: "com.example.app",
	}, []string{"Node-A"}, 3072, 6144), stamp, ts)
	tracker.endPoll(stamp)
	tracker.flushSync()

	if err := os.WriteFile(statePath, []byte("{broken"), 0o644); err != nil {
		t.Fatal(err)
	}

	recovered := newProcessTrafficTracker()
	recovered.osName = "android"
	recovered.now = func() time.Time { return now }
	recovered.pathFn = func() string { return statePath }
	recovered.flushDelay = 10 * time.Second

	snap := recovered.snapshot(ProcessTrafficRequest{})
	if snap.ResetDays != 2 || len(snap.Items) != 1 {
		t.Fatalf("failed to recover backup: %+v", snap)
	}
	if snap.Items[0].ProxyUp != 2048 || snap.Items[0].ProxyDown != 4096 {
		t.Fatalf("unexpected backup values: %+v", snap.Items[0])
	}

	now = now.Add(49 * time.Hour)
	expired := recovered.snapshot(ProcessTrafficRequest{})
	if len(expired.Items) != 0 {
		t.Fatalf("expected cycle reset to clear items, got %+v", expired.Items)
	}
	if expired.CycleStartMillis != now.UnixMilli() {
		t.Fatalf("cycleStartMillis = %d, want %d", expired.CycleStartMillis, now.UnixMilli())
	}
	recovered.resetMemory()
}

func TestProcessTrafficResetRebaselinesLiveConnections(t *testing.T) {
	dir := t.TempDir()
	statePath := filepath.Join(dir, processTrafficFileName)
	now := time.Unix(1_700_000_000, 0)
	liveInfo := newTestTrafficInfo(&constant.Metadata{
		Process: "curl",
	}, []string{"DIRECT"}, 500, 900)
	liveTracker := &fakeLiveTracker{id: "c1", info: liveInfo}

	tracker := newProcessTrafficTracker()
	tracker.osName = "linux"
	tracker.now = func() time.Time { return now }
	tracker.pathFn = func() string { return statePath }
	tracker.flushDelay = 10 * time.Second
	tracker.iterate = func(fn func(statistic.Tracker) bool) { fn(liveTracker) }

	stamp, ts := tracker.beginPoll()
	tracker.observe("c1", liveInfo, stamp, ts)
	tracker.endPoll(stamp)

	afterReset := tracker.reset()
	if len(afterReset.Items) != 0 {
		t.Fatalf("expected empty after reset, got %+v", afterReset.Items)
	}

	liveInfo.UploadTotal.Add(120)
	liveInfo.DownloadTotal.Add(80)
	stamp, ts = tracker.beginPoll()
	tracker.observe("c1", liveInfo, stamp, ts)
	tracker.endPoll(stamp)

	snap := tracker.snapshot(ProcessTrafficRequest{})
	if len(snap.Items) != 1 || snap.Items[0].DirectUp != 120 || snap.Items[0].DirectDown != 80 {
		t.Fatalf("reset did not rebaseline live connection: %+v", snap.Items)
	}
	tracker.resetMemory()
}

func TestProcessTrafficObservePollBatchesUpdates(t *testing.T) {
	dir := t.TempDir()
	statePath := filepath.Join(dir, processTrafficFileName)
	now := time.Unix(1_700_000_000, 0)
	tracker := newProcessTrafficTracker()
	tracker.osName = "linux"
	tracker.now = func() time.Time { return now }
	tracker.pathFn = func() string { return statePath }
	tracker.flushDelay = 10 * time.Second
	lookups := 0
	tracker.lookupType = func(name string) (constant.AdapterType, bool) {
		lookups++
		return constant.Vless, true
	}

	c1 := newTestTrafficInfo(&constant.Metadata{Process: "firefox"}, nil, 100, 200)
	c2 := newTestTrafficInfo(&constant.Metadata{Process: "curl"}, []string{"HK-01"}, 50, 150)
	inner := newTestTrafficInfo(&constant.Metadata{Type: constant.INNER, Process: "core"}, []string{"DIRECT"}, 999, 999)
	empty := newTestTrafficInfo(&constant.Metadata{}, []string{"DIRECT"}, 10, 20)
	classifyCache := make(map[string]trafficKind, 4)

	stamp, ts := tracker.beginPoll()
	tracker.observePoll([]processTrafficSample{
		{id: "c1", info: c1},
		{id: "c2", info: c2},
		{id: "inner", info: inner},
		{id: "empty", info: empty},
	}, stamp, ts, classifyCache)
	tracker.endPoll(stamp)
	if lookups != 1 {
		t.Fatalf("lookups = %d, want 1", lookups)
	}

	c1.Chain = []string{"HK-01"}
	c1.UploadTotal.Add(40)
	c2.DownloadTotal.Add(60)
	stamp, ts = tracker.beginPoll()
	tracker.observePoll([]processTrafficSample{
		{id: "c1", info: c1},
		{id: "c2", info: c2},
	}, stamp, ts, classifyCache)
	tracker.endPoll(stamp)
	if lookups != 1 {
		t.Fatalf("expected classifyCache hit, got lookups=%d", lookups)
	}

	snap := tracker.snapshot(ProcessTrafficRequest{})
	if len(snap.Items) != 2 {
		t.Fatalf("items = %+v, want 2", snap.Items)
	}
	if snap.Items[0].Key != "curl" || snap.Items[0].ProxyUp != 50 || snap.Items[0].ProxyDown != 210 {
		t.Fatalf("unexpected curl item: %+v", snap.Items[0])
	}
	if snap.Items[1].Key != "firefox" || snap.Items[1].ProxyUp != 40 || snap.Items[1].ProxyDown != 0 {
		t.Fatalf("unexpected firefox item: %+v", snap.Items[1])
	}
	tracker.resetMemory()
}

func TestProcessTrafficPollUnifiedPath(t *testing.T) {
	dir := t.TempDir()
	statePath := filepath.Join(dir, processTrafficFileName)
	now := time.Unix(1_700_000_000, 0)
	tracker := newProcessTrafficTracker()
	tracker.osName = "linux"
	tracker.now = func() time.Time { return now }
	tracker.pathFn = func() string { return statePath }
	tracker.flushDelay = 10 * time.Second
	tracker.lookupType = func(string) (constant.AdapterType, bool) {
		return constant.Direct, true
	}

	classifyCache := make(map[string]trafficKind, 4)
	info := newTestTrafficInfo(&constant.Metadata{Process: "wget"}, []string{"DIRECT"}, 100, 250)
	tracker.poll([]processTrafficSample{{id: "p1", info: info}}, classifyCache)
	if !tracker.hasCursors.Load() {
		t.Fatal("expected hasCursors to be true after active sample")
	}

	info.UploadTotal.Add(25)
	tracker.poll([]processTrafficSample{{id: "p1", info: info}}, classifyCache)

	tracker.poll(nil, classifyCache)
	if tracker.hasCursors.Load() {
		t.Fatal("expected hasCursors to be false after empty poll prunes stale cursors")
	}

	snap := tracker.snapshot(ProcessTrafficRequest{})
	if len(snap.Items) != 1 ||
		snap.Items[0].Key != "wget" ||
		snap.Items[0].DirectUp != 125 ||
		snap.Items[0].DirectDown != 250 {
		t.Fatalf("unexpected snapshot items: %+v", snap.Items)
	}
	tracker.resetMemory()
}

type fakeLiveTracker struct {
	statistic.Tracker
	id   string
	info *statistic.TrackerInfo
}

func (f *fakeLiveTracker) ID() string                   { return f.id }
func (f *fakeLiveTracker) Info() *statistic.TrackerInfo { return f.info }

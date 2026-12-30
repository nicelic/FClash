package core

import (
	"encoding/json"
	"net/netip"
	"testing"
	"time"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

func TestProcessStatsCollectorEmitsDeltasAndDeduplicatesEndpoints(t *testing.T) {
	var frames [][]byte
	collector := newProcessStatsCollector()
	collector.osName = "windows"
	now := time.UnixMilli(1_000_000)
	collector.now = func() time.Time { return now }
	collector.lookupType = func(name string) (constant.AdapterType, bool) {
		if name == "CustomDirect" {
			return constant.Direct, true
		}
		return constant.Shadowsocks, true
	}
	collector.emit = func(frame []byte) {
		copied := make([]byte, len(frame))
		copy(copied, frame)
		frames = append(frames, copied)
	}

	info := &statistic.TrackerInfo{
		Metadata: &constant.Metadata{
			ProcessPath: `C:\Apps\Browser.EXE`,
			Host:        "Example.COM.",
			DstIP:       netip.MustParseAddr("::ffff:1.1.1.1"),
		},
		Chain: []string{"CustomDirect"},
	}
	info.UploadTotal.Store(100)
	info.DownloadTotal.Store(250)
	samples := []processTrafficSample{{id: "conn-1", info: info}}
	cache := make(map[string]trafficKind)

	collector.poll(samples, cache)
	if len(frames) != 1 {
		t.Fatalf("expected 1 frame, got %d", len(frames))
	}
	if !isBinaryFrame(frames[0]) || frames[0][2] != binKindStatsDelta {
		t.Fatalf("unexpected frame header: %v", frames[0][:min(8, len(frames[0]))])
	}
	var payload statsDeltaPayload
	if err := json.Unmarshal(frames[0][binFrameHeaderSize:], &payload); err != nil {
		t.Fatalf("unmarshal payload: %v", err)
	}
	if !payload.WindowsCI || len(payload.Traffic) != 1 || len(payload.Endpoints) != 2 {
		t.Fatalf("unexpected payload: %+v", payload)
	}
	if payload.Traffic[0].ProcessKey != `c:\apps\browser.exe` ||
		payload.Traffic[0].DirectUp != 100 ||
		payload.Traffic[0].DirectDown != 250 {
		t.Fatalf("unexpected traffic delta: %+v", payload.Traffic[0])
	}

	// Unchanged poll emits nothing.
	collector.poll(samples, cache)
	if len(frames) != 1 {
		t.Fatalf("expected no duplicate frame, got %d", len(frames))
	}

	// Subsequent traffic increment emits only delta bytes and no duplicate endpoints.
	info.UploadTotal.Store(140)
	info.DownloadTotal.Store(300)
	collector.poll(samples, cache)
	if len(frames) != 2 {
		t.Fatalf("expected 2 frames, got %d", len(frames))
	}
	payload = statsDeltaPayload{}
	if err := json.Unmarshal(frames[1][binFrameHeaderSize:], &payload); err != nil {
		t.Fatalf("unmarshal second payload: %v", err)
	}
	if len(payload.Endpoints) != 0 {
		t.Fatalf("expected no duplicate endpoints, got %+v", payload.Endpoints)
	}
	if payload.Traffic[0].DirectUp != 40 || payload.Traffic[0].DirectDown != 50 {
		t.Fatalf("unexpected incremental traffic: %+v", payload.Traffic[0])
	}

	// Empty poll prunes closed cursors.
	collector.poll(nil, cache)
	collector.mu.Lock()
	remaining := len(collector.cursors)
	collector.mu.Unlock()
	if remaining != 0 {
		t.Fatalf("expected cursors pruned, got %d", remaining)
	}
}

func TestClassifyTrafficChainAndExtractEndpoints(t *testing.T) {
	if got := classifyTrafficChain([]string{"DIRECT"}, nil); got != trafficKindDirect {
		t.Fatalf("DIRECT expected direct, got %v", got)
	}
	if got := classifyTrafficChain([]string{"REJECT-DROP"}, nil); got != trafficKindIgnore {
		t.Fatalf("REJECT-DROP expected ignore, got %v", got)
	}
	if got := classifyTrafficChain([]string{"NodeA"}, nil); got != trafficKindProxy {
		t.Fatalf("NodeA expected proxy, got %v", got)
	}
	ip, domain := extractMetadataEndpoints(&constant.Metadata{
		Host:      "[2001:db8::1]",
		RemoteDst: "8.8.8.8:443",
	})
	if ip != "8.8.8.8" || domain != "" {
		t.Fatalf("expected ip=8.8.8.8 domain='', got ip=%q domain=%q", ip, domain)
	}
}

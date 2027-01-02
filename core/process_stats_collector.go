package core

import (
	"encoding/json"
	"net/netip"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

const (
	endpointKindIP     uint8 = 1
	endpointKindDomain uint8 = 2
)

type trafficKind uint8

const (
	trafficKindIgnore trafficKind = iota
	trafficKindDirect
	trafficKindProxy
)

type processTrafficSample struct {
	id   string
	info *statistic.TrackerInfo
}

type statsTrafficDelta struct {
	ProcessKey string `json:"processKey"`
	DirectUp   uint64 `json:"directUp,omitempty"`
	DirectDown uint64 `json:"directDown,omitempty"`
	ProxyUp    uint64 `json:"proxyUp,omitempty"`
	ProxyDown  uint64 `json:"proxyDown,omitempty"`
}

type statsEndpointDelta struct {
	ProcessKey     string `json:"processKey"`
	Kind           uint8  `json:"kind"`
	Value          string `json:"value"`
	CountDelta     uint64 `json:"countDelta"`
	LastSeenMillis int64  `json:"lastSeenMillis"`
}

type statsDeltaPayload struct {
	NowMillis int64                `json:"nowMillis"`
	WindowsCI bool                 `json:"windowsCi,omitempty"`
	Traffic   []statsTrafficDelta  `json:"traffic,omitempty"`
	Endpoints []statsEndpointDelta `json:"endpoints,omitempty"`
}

type statsCursor struct {
	key        string
	upload     uint64
	download   uint64
	stamp      uint64
	kind       trafficKind
	classified bool
	hasIP      bool
	hasDomain  bool
}

var statsFrameSink atomic.Pointer[func([]byte)]

// SetStatsFrameSink installs the in-process Go-to-Rust callback used on Android.
func SetStatsFrameSink(fn func([]byte)) {
	if fn == nil {
		statsFrameSink.Store(nil)
		return
	}
	copied := fn
	statsFrameSink.Store(&copied)
}

func emitStatsFrame(frame []byte) {
	if sink := statsFrameSink.Load(); sink != nil {
		(*sink)(frame)
		return
	}
	if runtime.GOOS != "android" {
		deliverFramedEventWithClass(frame, false)
	}
}

type processStatsCollector struct {
	mu          sync.Mutex
	cursors     map[string]statsCursor
	peakCursors int
	pollStamp   uint64
	osName      string
	now         func() time.Time
	lookupType  func(name string) (constant.AdapterType, bool)
	emit        func(frame []byte)
}

const statsCursorShrinkMinLen = 256

func newProcessStatsCollector() *processStatsCollector {
	return &processStatsCollector{
		cursors: make(map[string]statsCursor),
		osName:  runtime.GOOS,
		now:     time.Now,
		lookupType: func(name string) (constant.AdapterType, bool) {
			if proxy := lookupProxy(name); proxy != nil {
				return proxy.Type(), true
			}
			return 0, false
		},
		emit: emitStatsFrame,
	}
}

var defaultProcessStats = newProcessStatsCollector()

func clampUint64(v int64) uint64 {
	if v <= 0 {
		return 0
	}
	return uint64(v)
}

func processTrafficKey(meta *constant.Metadata, osName string) string {
	if meta == nil || meta.Type == constant.INNER {
		return ""
	}
	var raw string
	if osName == "android" {
		raw = strings.TrimSpace(meta.Process)
	} else {
		raw = strings.TrimSpace(meta.ProcessPath)
		if raw == "" {
			raw = strings.TrimSpace(meta.Process)
		}
	}
	if raw == "" {
		return ""
	}
	if osName == "windows" {
		return strings.ToLower(raw)
	}
	return raw
}

func classifyTrafficChain(
	chains []string,
	lookup func(name string) (constant.AdapterType, bool),
) trafficKind {
	if len(chains) == 0 {
		return trafficKindIgnore
	}
	exitName := chains[0]
	switch exitName {
	case "DIRECT":
		return trafficKindDirect
	case "REJECT", "REJECT-DROP":
		return trafficKindIgnore
	}
	if lookup != nil {
		if adapterType, ok := lookup(exitName); ok {
			switch adapterType {
			case constant.Direct, constant.Compatible:
				return trafficKindDirect
			case constant.Reject, constant.RejectDrop:
				return trafficKindIgnore
			}
		}
	}
	return trafficKindProxy
}

func parseIPLiteral(raw string) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", false
	}
	unbracketed := trimmed
	if strings.HasPrefix(trimmed, "[") && strings.HasSuffix(trimmed, "]") {
		unbracketed = trimmed[1 : len(trimmed)-1]
	}
	if addr, err := netip.ParseAddr(unbracketed); err == nil {
		if !addr.IsValid() || addr.IsUnspecified() {
			return "", false
		}
		return addr.Unmap().String(), true
	}
	if addrPort, err := netip.ParseAddrPort(trimmed); err == nil {
		addr := addrPort.Addr()
		if !addr.IsValid() || addr.IsUnspecified() {
			return "", false
		}
		return addr.Unmap().String(), true
	}
	return "", false
}

func extractMetadataEndpoints(meta *constant.Metadata) (ip string, domain string) {
	if meta == nil || meta.Type == constant.INNER {
		return "", ""
	}
	if meta.DstIP.IsValid() && !meta.DstIP.IsUnspecified() {
		ip = meta.DstIP.Unmap().String()
	} else if parsed, ok := parseIPLiteral(meta.RemoteDst); ok {
		ip = parsed
	}
	rawHost := strings.TrimSpace(meta.Host)
	if rawHost == "" {
		rawHost = strings.TrimSpace(meta.SniffHost)
	}
	if rawHost != "" {
		if parsed, ok := parseIPLiteral(rawHost); ok {
			if ip == "" {
				ip = parsed
			}
		} else {
			normalized := strings.ToLower(strings.TrimSuffix(rawHost, "."))
			if normalized != "" {
				domain = normalized
			}
		}
	}
	return ip, domain
}

func (c *processStatsCollector) poll(
	samples []processTrafficSample,
	classifyCache map[string]trafficKind,
) {
	c.mu.Lock()
	if len(samples) == 0 && len(c.cursors) == 0 {
		c.mu.Unlock()
		return
	}
	nowMillis := c.now().UnixMilli()
	c.pollStamp++
	stamp := c.pollStamp
	trafficAgg := make(map[string][4]uint64)
	var endpoints []statsEndpointDelta

	for i := range samples {
		sample := samples[i]
		info := sample.info
		if sample.id == "" || info == nil || info.Metadata == nil || info.Metadata.Type == constant.INNER {
			continue
		}
		cur, exists := c.cursors[sample.id]
		if !exists || cur.key == "" {
			cur.key = processTrafficKey(info.Metadata, c.osName)
			if cur.key == "" {
				continue
			}
		}
		if !cur.classified && len(info.Chain) > 0 {
			exitName := info.Chain[0]
			var kind trafficKind
			if classifyCache != nil {
				if cached, ok := classifyCache[exitName]; ok {
					kind = cached
				} else {
					kind = classifyTrafficChain(info.Chain, c.lookupType)
					classifyCache[exitName] = kind
				}
			} else {
				kind = classifyTrafficChain(info.Chain, c.lookupType)
			}
			cur.kind = kind
			cur.classified = true
		}

		up := clampUint64(info.UploadTotal.Load())
		down := clampUint64(info.DownloadTotal.Load())
		var du, dd uint64
		if up > cur.upload {
			du = up - cur.upload
			cur.upload = up
		}
		if down > cur.download {
			dd = down - cur.download
			cur.download = down
		}
		if (du > 0 || dd > 0) && cur.kind != trafficKindIgnore {
			vals := trafficAgg[cur.key]
			if cur.kind == trafficKindDirect {
				vals[0] += du
				vals[1] += dd
			} else {
				vals[2] += du
				vals[3] += dd
			}
			trafficAgg[cur.key] = vals
		}

		if !cur.hasIP || !cur.hasDomain {
			ip, domain := extractMetadataEndpoints(info.Metadata)
			if !cur.hasIP && ip != "" {
				cur.hasIP = true
				endpoints = append(endpoints, statsEndpointDelta{
					ProcessKey:     cur.key,
					Kind:           endpointKindIP,
					Value:          ip,
					CountDelta:     1,
					LastSeenMillis: nowMillis,
				})
			}
			if !cur.hasDomain && domain != "" {
				cur.hasDomain = true
				endpoints = append(endpoints, statsEndpointDelta{
					ProcessKey:     cur.key,
					Kind:           endpointKindDomain,
					Value:          domain,
					CountDelta:     1,
					LastSeenMillis: nowMillis,
				})
			}
		}

		cur.stamp = stamp
		c.cursors[sample.id] = cur
	}

	for id, cur := range c.cursors {
		if cur.stamp != stamp {
			delete(c.cursors, id)
		}
	}
	// Go map deletes keep bucket memory until reallocated; compact after spikes.
	n := len(c.cursors)
	if n > c.peakCursors {
		c.peakCursors = n
	} else if c.peakCursors >= statsCursorShrinkMinLen && n*4 <= c.peakCursors {
		compacted := make(map[string]statsCursor, n)
		for id, cur := range c.cursors {
			compacted[id] = cur
		}
		c.cursors = compacted
		c.peakCursors = n
	}
	windowsCI := c.osName == "windows"
	emitFn := c.emit
	c.mu.Unlock()

	if len(trafficAgg) == 0 && len(endpoints) == 0 {
		return
	}
	traffic := make([]statsTrafficDelta, 0, len(trafficAgg))
	for key, vals := range trafficAgg {
		traffic = append(traffic, statsTrafficDelta{
			ProcessKey: key,
			DirectUp:   vals[0],
			DirectDown: vals[1],
			ProxyUp:    vals[2],
			ProxyDown:  vals[3],
		})
	}
	raw, err := json.Marshal(statsDeltaPayload{
		NowMillis: nowMillis,
		WindowsCI: windowsCI,
		Traffic:   traffic,
		Endpoints: endpoints,
	})
	if err != nil || emitFn == nil {
		return
	}
	emitFn(encodeBinaryStatsDelta(raw))
}

func (c *processStatsCollector) flushSync() {
	var samples []processTrafficSample
	statistic.DefaultManager.Range(func(tracker statistic.Tracker) bool {
		info := tracker.Info()
		if info == nil {
			return true
		}
		samples = append(samples, processTrafficSample{id: tracker.ID(), info: info})
		return true
	})
	if len(samples) > 0 {
		c.poll(samples, make(map[string]trafficKind, 16))
	}
}

func (c *processStatsCollector) resetMemory() {
	c.mu.Lock()
	c.cursors = make(map[string]statsCursor)
	c.peakCursors = 0
	c.mu.Unlock()
}

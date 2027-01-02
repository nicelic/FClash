package core

import (
	"context"
	"sync"
	"sync/atomic"
	"time"

	"github.com/metacubex/mihomo/tunnel/statistic"
)

const (
	requestPollInterval     = 500 * time.Millisecond
	requestPollIdleInterval = 2 * time.Second
)

var (
	hostActive            atomic.Bool
	requestsStreamEnabled atomic.Bool
	totalSeenRequests     atomic.Uint64
	requestPollWakeCh     = make(chan struct{}, 1)
)

func init() {
	hostActive.Store(true)
	requestsStreamEnabled.Store(true)
}

func handleSetRequestsStreamEnabled(enabled bool) bool {
	requestsStreamEnabled.Store(enabled)
	return enabled
}

func handleGetRequestCount() uint64 {
	return totalSeenRequests.Load()
}

func isHostActive() bool {
	return hostActive.Load()
}

func currentRequestPollInterval() time.Duration {
	if !hostActive.Load() || !hasEventListener() {
		return requestPollIdleInterval
	}
	return requestPollInterval
}

func handleSetHostActive(active bool) bool {
	previous := hostActive.Swap(active)
	setEventThrottle(!active)
	if previous != active {
		select {
		case requestPollWakeCh <- struct{}{}:
		default:
		}
	}
	return active
}

var requestPoller struct {
	mu     sync.Mutex
	cancel context.CancelFunc
}

func startRequestPoller() {
	stopRequestPoller()
	ctx, cancel := context.WithCancel(context.Background())
	requestPoller.mu.Lock()
	requestPoller.cancel = cancel
	requestPoller.mu.Unlock()
	safeGo("request poller", func() {
		interval := currentRequestPollInterval()
		ticker := time.NewTicker(interval)
		defer ticker.Stop()
		seen := make(map[[16]byte]string)
		current := make(map[[16]byte]string)
		classifyCache := make(map[string]trafficKind, 16)
		var samples []processTrafficSample
		peakConns := 0
		for {
			select {
			case <-ctx.Done():
				return
			case <-requestPollWakeCh:
				next := currentRequestPollInterval()
				if next != interval {
					interval = next
					ticker.Reset(interval)
				}
				if hostActive.Load() && hasEventListener() {
					seen, current, samples, peakConns = pollRequestsWithUUIDBuffers(seen, current, classifyCache, samples, peakConns)
				}
			case <-ticker.C:
				next := currentRequestPollInterval()
				if next != interval {
					interval = next
					ticker.Reset(interval)
				}
				seen, current, samples, peakConns = pollRequestsWithUUIDBuffers(seen, current, classifyCache, samples, peakConns)
			}
		}
	})
}

func stopRequestPoller() {
	requestPoller.mu.Lock()
	defer requestPoller.mu.Unlock()
	if requestPoller.cancel != nil {
		requestPoller.cancel()
		requestPoller.cancel = nil
	}
}

func pollRequests(seen map[string]struct{}) map[string]struct{} {
	return pollRequestsInto(seen, make(map[string]struct{}, len(seen)))
}

func pollRequestsInto(seen, current map[string]struct{}) map[string]struct{} {
	return pollRequestsWithCache(seen, current, make(map[string]trafficKind, 16))
}

func pollRequestsWithCache(
	seen, current map[string]struct{},
	classifyCache map[string]trafficKind,
) map[string]struct{} {
	next, _ := pollRequestsWithBuffers(seen, current, classifyCache, nil)
	return next
}

func pollRequestsWithBuffers(
	seen, current map[string]struct{},
	classifyCache map[string]trafficKind,
	samples []processTrafficSample,
) (map[string]struct{}, []processTrafficSample) {
	clear(current)
	clear(classifyCache)
	samples = samples[:0]
	hasListener := hasEventListener()
	statistic.DefaultManager.Range(func(tracker statistic.Tracker) bool {
		info := tracker.Info()
		if info == nil {
			return true
		}
		id := tracker.ID()
		current[id] = struct{}{}
		samples = append(samples, processTrafficSample{id: id, info: info})
		if _, existed := seen[id]; !existed {
			totalSeenRequests.Add(1)
			notifyProbeRoute(tracker)
			// Gating RequestMessage leaves stats collection below running.
			if hasListener && requestsStreamEnabled.Load() {
				sendMessage(RequestMessage, CompactTrackerInfo{TrackerInfo: info})
			}
		}
		return true
	})
	defaultProcessStats.poll(samples, classifyCache)
	clear(samples)
	return current, samples[:0]
}

const requestPollShrinkMinLen = 256

func pollRequestsWithUUIDBuffers(
	seen, current map[[16]byte]string,
	classifyCache map[string]trafficKind,
	samples []processTrafficSample,
	peakConns int,
) (map[[16]byte]string, map[[16]byte]string, []processTrafficSample, int) {
	clear(current)
	clear(classifyCache)
	samples = samples[:0]
	hasListener := hasEventListener()
	statistic.DefaultManager.Range(func(tracker statistic.Tracker) bool {
		info := tracker.Info()
		if info == nil {
			return true
		}
		key := info.UUID
		id, existed := seen[key]
		if !existed {
			id = key.String()
		}
		current[key] = id
		samples = append(samples, processTrafficSample{id: id, info: info})
		if !existed {
			totalSeenRequests.Add(1)
			notifyProbeRoute(tracker)
			if hasListener && requestsStreamEnabled.Load() {
				sendMessage(RequestMessage, CompactTrackerInfo{TrackerInfo: info})
			}
		}
		return true
	})
	defaultProcessStats.poll(samples, classifyCache)
	n := len(current)
	clear(samples)
	samples = samples[:0]
	if n > peakConns {
		peakConns = n
	} else if peakConns >= requestPollShrinkMinLen && n*4 <= peakConns {
		compacted := make(map[[16]byte]string, n)
		for k, v := range current {
			compacted[k] = v
		}
		current = compacted
		seen = make(map[[16]byte]string, n)
		samples = make([]processTrafficSample, 0, n)
		peakConns = n
	}
	return current, seen, samples, peakConns
}

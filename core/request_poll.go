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
	hostActive        atomic.Bool
	requestPollWakeCh = make(chan struct{}, 1)
)

func init() {
	hostActive.Store(true)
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
		seen := make(map[string]struct{})
		current := make(map[string]struct{})
		classifyCache := make(map[string]trafficKind, 16)
		var samples []processTrafficSample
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
					nextSeen, nextSamples := pollRequestsWithBuffers(seen, current, classifyCache, samples)
					seen, current, samples = nextSeen, seen, nextSamples
				}
			case <-ticker.C:
				next := currentRequestPollInterval()
				if next != interval {
					interval = next
					ticker.Reset(interval)
				}
				nextSeen, nextSamples := pollRequestsWithBuffers(seen, current, classifyCache, samples)
				seen, current, samples = nextSeen, seen, nextSamples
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
	stamp, nowMillis := defaultProcessTraffic.beginPoll()
	statistic.DefaultManager.Range(func(tracker statistic.Tracker) bool {
		info := tracker.Info()
		if info == nil {
			return true
		}
		id := tracker.ID()
		current[id] = struct{}{}
		samples = append(samples, processTrafficSample{id: id, info: info})
		if _, existed := seen[id]; !existed {
			notifyProbeRoute(tracker)
			if hasListener {
				sendMessage(RequestMessage, CompactTrackerInfo{TrackerInfo: info})
			}
		}
		return true
	})
	defaultProcessTraffic.observePoll(samples, stamp, nowMillis, classifyCache)
	clear(samples)
	defaultProcessTraffic.endPoll(stamp)
	return current, samples[:0]
}

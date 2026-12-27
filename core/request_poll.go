package core

import (
	"context"
	"sync"
	"time"

	"github.com/metacubex/mihomo/tunnel/statistic"
)

const requestPollInterval = 500 * time.Millisecond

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
		ticker := time.NewTicker(requestPollInterval)
		defer ticker.Stop()
		seen := make(map[string]struct{})
		current := make(map[string]struct{})
		classifyCache := make(map[string]trafficKind, 16)
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				seen, current = pollRequestsWithCache(seen, current, classifyCache), seen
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
	clear(current)
	clear(classifyCache)
	stamp, nowMillis := defaultProcessTraffic.beginPoll()
	statistic.DefaultManager.Range(func(tracker statistic.Tracker) bool {
		id := tracker.ID()
		current[id] = struct{}{}
		info := tracker.Info()
		defaultProcessTraffic.observeCached(id, info, stamp, nowMillis, classifyCache)
		if _, existed := seen[id]; !existed {
			notifyProbeRoute(tracker)
			sendMessage(RequestMessage, CompactTrackerInfo{TrackerInfo: info})
		}
		return true
	})
	defaultProcessTraffic.endPoll(stamp)
	return current
}

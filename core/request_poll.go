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
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				seen, current = pollRequestsInto(seen, current), seen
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
	clear(current)
	statistic.DefaultManager.Range(func(tracker statistic.Tracker) bool {
		id := tracker.ID()
		current[id] = struct{}{}
		if _, existed := seen[id]; !existed {
			notifyProbeRoute(tracker)
			sendMessage(RequestMessage, tracker.Info())
		}
		return true
	})
	return current
}

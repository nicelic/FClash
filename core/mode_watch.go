package core

import (
	"context"
	"sync"
	"time"

	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/tunnel"
)

// mihomo exposes no callback when PATCH /configs changes tunnel.Mode().
const externalModePollInterval = 250 * time.Millisecond

var (
	modeWatchMu   sync.Mutex
	modeWatchStop context.CancelFunc
	lastModeValid bool
	lastMode      tunnel.TunnelMode
)

func hasExternalController(cfg *config.Config) bool {
	if cfg == nil || cfg.Controller == nil {
		return false
	}
	controller := cfg.Controller
	return controller.ExternalController != "" ||
		controller.ExternalControllerTLS != "" ||
		controller.ExternalControllerUnix != "" ||
		controller.ExternalControllerPipe != ""
}

func recordObservedMode(mode tunnel.TunnelMode) {
	modeWatchMu.Lock()
	lastMode = mode
	lastModeValid = true
	modeWatchMu.Unlock()
}

func checkExternalModeChange() bool {
	current := tunnel.Mode()
	modeWatchMu.Lock()
	if !lastModeValid {
		lastMode = current
		lastModeValid = true
		modeWatchMu.Unlock()
		return false
	}
	if current == lastMode {
		modeWatchMu.Unlock()
		return false
	}
	lastMode = current
	modeWatchMu.Unlock()
	resetNetworkOnModeChange()
	bumpRouteEpoch()
	return true
}

func syncModeWatcher(cfg *config.Config) {
	if !isRunning.Load() || !hasExternalController(cfg) {
		stopModeWatcher()
		return
	}
	modeWatchMu.Lock()
	if modeWatchStop != nil {
		modeWatchMu.Unlock()
		return
	}
	lastMode = tunnel.Mode()
	lastModeValid = true
	ctx, cancel := context.WithCancel(context.Background())
	modeWatchStop = cancel
	modeWatchMu.Unlock()
	safeGo("external mode watcher", func() {
		pollExternalMode(ctx)
	})
}

func stopModeWatcher() {
	modeWatchMu.Lock()
	cancel := modeWatchStop
	modeWatchStop = nil
	modeWatchMu.Unlock()
	if cancel != nil {
		cancel()
	}
}

func pollExternalMode(ctx context.Context) {
	ticker := time.NewTicker(externalModePollInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if !isRunning.Load() {
				continue
			}
			checkExternalModeChange()
		}
	}
}

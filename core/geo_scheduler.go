package core

import (
	"context"
	"slices"
	"sync"
	"time"

	"github.com/metacubex/mihomo/component/updater"
)

var (
	geoScheduler struct {
		mu     sync.Mutex
		cancel context.CancelFunc
	}
	startGeoSchedulerFunc = startGeoScheduler
	stopGeoSchedulerFunc  = stopGeoScheduler
)

func startGeoScheduler() {
	stopGeoScheduler()
	interval := time.Duration(updater.GeoUpdateInterval()) * time.Hour
	if interval <= 0 {
		interval = 24 * time.Hour
	}
	ctx, cancel := context.WithCancel(context.Background())
	geoScheduler.mu.Lock()
	geoScheduler.cancel = cancel
	geoScheduler.mu.Unlock()
	safeGo("geo scheduler", func() {
		ticker := time.NewTicker(interval)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				updateGeoResources()
			}
		}
	})
}

func stopGeoScheduler() {
	geoScheduler.mu.Lock()
	defer geoScheduler.mu.Unlock()
	if geoScheduler.cancel != nil {
		geoScheduler.cancel()
		geoScheduler.cancel = nil
	}
}

func updateGeoResources() {
	types := make([]string, 0, len(geoResources))
	for geoType := range geoResources {
		types = append(types, geoType)
	}
	slices.Sort(types)
	for _, geoType := range types {
		updateGeoResource(geoType)
	}
}

func updateGeoResource(geoType string) {
	resource, ok := geoResources[geoType]
	if !ok || !claimGeoUpdate(geoType) {
		return
	}
	status := GeoUpdateStatus{Type: geoType, Updating: true}
	sendMessage(GeoUpdateMessage, status)
	var err error
	func() {
		defer releaseGeoUpdate(geoType)
		err = resource.update()
	}()
	scheduleReclaimOwnership()
	status.Updating = false
	if err != nil {
		status.Error = err.Error()
	} else {
		bumpRouteEpoch()
		scheduleLoadMemoryRelease()
	}
	sendMessage(GeoUpdateMessage, status)
}

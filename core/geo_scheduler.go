package core

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"time"

	"github.com/metacubex/mihomo/component/updater"
	"github.com/metacubex/mihomo/constant"
)

const (
	geoStateFileName      = "geo_update_state.json"
	geoUpdateMaxSleep     = 30 * time.Minute
	geoClockSkewTolerance = 5 * time.Minute
	geoBusyRetryDelay     = 10 * time.Second
)

var (
	geoRetryBackoff = []time.Duration{
		2 * time.Minute,
		10 * time.Minute,
		30 * time.Minute,
		time.Hour,
	}

	geoScheduler struct {
		mu             sync.Mutex
		active         bool
		activeInterval time.Duration
		cancel         context.CancelFunc
		wakeCh         chan struct{}
	}

	geoState struct {
		mu      sync.Mutex
		loaded  bool
		path    string
		entries map[string]geoUpdateEntry
	}

	startGeoSchedulerFunc  = startGeoScheduler
	stopGeoSchedulerFunc   = stopGeoScheduler
	geoNowFunc             = time.Now
	geoStatePathFunc       = defaultGeoStatePath
	geoFilePathFunc        = defaultGeoFilePath
	updateGeoResourceFunc  = updateGeoResource
	geoUpdateIntervalHours = updater.GeoUpdateInterval
)

type geoUpdateEntry struct {
	LastCheckedAt int64 `json:"lastCheckedAt,omitempty"`
	NextRetryAt   int64 `json:"nextRetryAt,omitempty"`
	FailCount     int   `json:"failCount,omitempty"`
}

func defaultGeoStatePath() string {
	home := constant.Path.HomeDir()
	if home == "" {
		return ""
	}
	return filepath.Join(home, geoStateFileName)
}

func defaultGeoFilePath(geoType string) string {
	switch geoType {
	case "MMDB":
		return constant.Path.MMDB()
	case "ASN":
		return constant.Path.ASN()
	case "GEOIP":
		return constant.Path.GeoIP()
	case "GEOSITE":
		return constant.Path.GeoSite()
	default:
		return ""
	}
}

func geoRetryDelay(failCount int) time.Duration {
	if failCount <= 0 {
		return geoRetryBackoff[0]
	}
	index := failCount - 1
	if index >= len(geoRetryBackoff) {
		index = len(geoRetryBackoff) - 1
	}
	return geoRetryBackoff[index]
}

func loadGeoUpdateStateLocked(statePath string) {
	if geoState.loaded && geoState.path == statePath {
		return
	}
	geoState.path = statePath
	geoState.loaded = true
	geoState.entries = make(map[string]geoUpdateEntry)
	if statePath == "" {
		return
	}
	raw, err := os.ReadFile(statePath)
	if err != nil {
		return
	}
	var parsed map[string]geoUpdateEntry
	if err := json.Unmarshal(raw, &parsed); err != nil {
		return
	}
	for geoType, entry := range parsed {
		if defaultGeoFilePath(geoType) == "" {
			continue
		}
		if entry.FailCount < 0 {
			entry.FailCount = 0
		}
		if entry.LastCheckedAt > 0 || entry.NextRetryAt > 0 || entry.FailCount > 0 {
			geoState.entries[geoType] = entry
		}
	}
}

func saveGeoUpdateStateLocked(statePath string) bool {
	if statePath == "" {
		return false
	}
	payload, err := json.Marshal(geoState.entries)
	if err != nil {
		return false
	}
	if err := writeRuleSetFile(statePath, payload); err != nil {
		logError("save geo update state failed: %v", err)
		return false
	}
	return true
}

func resetGeoUpdateState() {
	geoState.mu.Lock()
	defer geoState.mu.Unlock()
	geoState.loaded = false
	geoState.path = ""
	geoState.entries = nil
}

func recordGeoUpdateSuccess(geoType string, now time.Time) {
	statePath := geoStatePathFunc()
	geoState.mu.Lock()
	loadGeoUpdateStateLocked(statePath)
	geoState.entries[geoType] = geoUpdateEntry{
		LastCheckedAt: now.UTC().Unix(),
	}
	saved := saveGeoUpdateStateLocked(statePath)
	geoState.mu.Unlock()
	if saved {
		scheduleReclaimOwnership()
	}
}

func recordGeoUpdateFailure(geoType string, now time.Time) {
	statePath := geoStatePathFunc()
	geoState.mu.Lock()
	loadGeoUpdateStateLocked(statePath)
	prev := geoState.entries[geoType]
	nextCount := prev.FailCount + 1
	retryAt := now.UTC().Add(geoRetryDelay(nextCount))
	geoState.entries[geoType] = geoUpdateEntry{
		LastCheckedAt: prev.LastCheckedAt,
		NextRetryAt:   retryAt.Unix(),
		FailCount:     nextCount,
	}
	saved := saveGeoUpdateStateLocked(statePath)
	geoState.mu.Unlock()
	if saved {
		scheduleReclaimOwnership()
	}
}

func computeGeoNextDelay(
	now time.Time,
	modTime time.Time,
	fileExists bool,
	entry geoUpdateEntry,
	interval time.Duration,
) time.Duration {
	if interval <= 0 {
		interval = 24 * time.Hour
	}
	nowUTC := now.UTC()
	var base time.Time
	if fileExists {
		if !modTime.IsZero() {
			base = modTime.UTC()
		}
		if entry.LastCheckedAt > 0 {
			checked := time.Unix(entry.LastCheckedAt, 0).UTC()
			if base.IsZero() || checked.After(base) {
				base = checked
			}
		}
	}

	var dueAt time.Time
	if base.IsZero() {
		dueAt = nowUTC
	} else if base.After(nowUTC.Add(geoClockSkewTolerance)) {
		dueAt = nowUTC.Add(interval)
	} else {
		dueAt = base.Add(interval)
	}

	if entry.NextRetryAt > 0 {
		retryAt := time.Unix(entry.NextRetryAt, 0).UTC()
		if retryAt.After(dueAt) {
			dueAt = retryAt
		}
	}

	remaining := dueAt.Sub(nowUTC)
	if remaining <= 0 {
		return 0
	}
	return remaining
}

func geoDueAndNextDelay(
	types []string,
	interval time.Duration,
	now time.Time,
) ([]string, time.Duration) {
	statePath := geoStatePathFunc()
	geoState.mu.Lock()
	loadGeoUpdateStateLocked(statePath)
	snapshot := make(map[string]geoUpdateEntry, len(geoState.entries))
	for key, val := range geoState.entries {
		snapshot[key] = val
	}
	geoState.mu.Unlock()

	var due []string
	minDelay := geoUpdateMaxSleep
	for _, geoType := range types {
		path := geoFilePathFunc(geoType)
		var modTime time.Time
		fileExists := false
		if path != "" {
			if info, err := os.Stat(path); err == nil {
				fileExists = true
				modTime = info.ModTime()
			}
		}
		delay := computeGeoNextDelay(now, modTime, fileExists, snapshot[geoType], interval)
		if delay == 0 {
			due = append(due, geoType)
			continue
		}
		if delay < minDelay {
			minDelay = delay
		}
	}
	return due, minDelay
}

func sortedGeoResourceTypes() []string {
	types := make([]string, 0, len(geoResources))
	for geoType := range geoResources {
		types = append(types, geoType)
	}
	slices.Sort(types)
	return types
}

func wakeGeoScheduler() {
	geoScheduler.mu.Lock()
	wakeCh := geoScheduler.wakeCh
	geoScheduler.mu.Unlock()
	if wakeCh == nil {
		return
	}
	select {
	case wakeCh <- struct{}{}:
	default:
	}
}

func startGeoScheduler() {
	interval := time.Duration(geoUpdateIntervalHours()) * time.Hour
	if interval <= 0 {
		interval = 24 * time.Hour
	}

	geoScheduler.mu.Lock()
	// Keep the running timer across config reloads when the setting is unchanged.
	if geoScheduler.active && geoScheduler.activeInterval == interval && geoScheduler.cancel != nil {
		geoScheduler.mu.Unlock()
		return
	}
	prevCancel := geoScheduler.cancel
	ctx, cancel := context.WithCancel(context.Background())
	wakeCh := make(chan struct{}, 1)
	geoScheduler.active = true
	geoScheduler.activeInterval = interval
	geoScheduler.cancel = cancel
	geoScheduler.wakeCh = wakeCh
	geoScheduler.mu.Unlock()

	if prevCancel != nil {
		prevCancel()
	}
	safeGo("geo scheduler", func() {
		runGeoScheduler(ctx, interval, wakeCh)
	})
}

func stopGeoScheduler() {
	geoScheduler.mu.Lock()
	cancel := geoScheduler.cancel
	geoScheduler.active = false
	geoScheduler.activeInterval = 0
	geoScheduler.cancel = nil
	geoScheduler.wakeCh = nil
	geoScheduler.mu.Unlock()
	if cancel != nil {
		cancel()
	}
}

func runGeoScheduler(ctx context.Context, interval time.Duration, wakeCh <-chan struct{}) {
	types := sortedGeoResourceTypes()
	for {
		if ctx.Err() != nil {
			return
		}
		due, nextDelay := geoDueAndNextDelay(types, interval, geoNowFunc())
		if len(due) > 0 {
			ranAny := false
			for _, geoType := range due {
				if ctx.Err() != nil {
					return
				}
				if updateGeoResourceFunc(geoType) {
					ranAny = true
				}
			}
			if ranAny {
				continue
			}
			if nextDelay > geoBusyRetryDelay {
				nextDelay = geoBusyRetryDelay
			}
		}
		if nextDelay > geoUpdateMaxSleep {
			nextDelay = geoUpdateMaxSleep
		}
		if nextDelay < time.Second {
			nextDelay = time.Second
		}
		timer := time.NewTimer(nextDelay)
		select {
		case <-ctx.Done():
			if !timer.Stop() {
				select {
				case <-timer.C:
				default:
				}
			}
			return
		case <-wakeCh:
			if !timer.Stop() {
				select {
				case <-timer.C:
				default:
				}
			}
		case <-timer.C:
		}
	}
}

func updateGeoResources() {
	for _, geoType := range sortedGeoResourceTypes() {
		updateGeoResourceFunc(geoType)
	}
}

func updateGeoResource(geoType string) bool {
	resource, ok := geoResources[geoType]
	if !ok || !claimGeoUpdate(geoType) {
		return false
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
		recordGeoUpdateFailure(geoType, geoNowFunc())
	} else {
		recordGeoUpdateSuccess(geoType, geoNowFunc())
		bumpRouteEpoch()
		scheduleLoadMemoryRelease()
	}
	sendMessage(GeoUpdateMessage, status)
	return true
}

package core

import (
	"context"
	"maps"
	"slices"
	"sync"
	"time"
)

// mihomo has no hook for a health check moving a URLTest or Fallback pick, so
// the picks are re-read on this timer while the host watches.
const routePollInterval = time.Second

type routeTracker struct {
	mu               sync.Mutex
	epoch            uint64
	picksVersion     uint64
	picks            map[string]string
	providerVersions map[string]uint32
	ruleSets         map[string]any
	watched          bool
	watchSeq         uint64
	stopPoll         context.CancelFunc
}

var (
	currentRoute routeTracker

	publishRoute = func(state RouteState) {
		sendMessage(RouteChangedMessage, state)
	}
)

func publishLoadedProviders(names []string) {
	for _, name := range names {
		scheduleReclaimOwnership()
		scheduleLoadMemoryRelease()
		sendMessage(LoadedMessage, name)
	}
}

const providerPollInterval = time.Second

var providerPoller struct {
	mu     sync.Mutex
	cancel context.CancelFunc
}

func startProviderPoller() {
	stopProviderPoller()
	ctx, cancel := context.WithCancel(context.Background())
	providerPoller.mu.Lock()
	providerPoller.cancel = cancel
	providerPoller.mu.Unlock()
	safeGo("provider poller", func() {
		ticker := time.NewTicker(providerPollInterval)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				pollProviderVersions()
			}
		}
	})
}

func stopProviderPoller() {
	providerPoller.mu.Lock()
	defer providerPoller.mu.Unlock()
	if providerPoller.cancel != nil {
		providerPoller.cancel()
		providerPoller.cancel = nil
	}
}

func pollProviderVersions() {
	if !isRunning.Load() {
		return
	}
	selectMu.Lock()
	versions := readProviderVersions()
	currentRoute.mu.Lock()
	previous := currentRoute.providerVersions
	if previous == nil {
		currentRoute.providerVersions = versions
		currentRoute.mu.Unlock()
		selectMu.Unlock()
		return
	}
	changed := make([]string, 0)
	for name, version := range versions {
		if old, ok := previous[name]; !ok || old != version {
			changed = append(changed, name)
		}
	}
	for name := range previous {
		if _, ok := versions[name]; !ok {
			changed = append(changed, name)
		}
	}
	slices.Sort(changed)
	currentRoute.providerVersions = versions
	currentRoute.mu.Unlock()
	selectMu.Unlock()
	if len(changed) > 0 {
		publishLoadedProviders(changed)
	}
}

func routeStateLocked() RouteState {
	picks := currentRoute.picks
	if picks == nil {
		picks = map[string]string{}
	}
	return RouteState{
		CoreEpoch:    currentRoute.epoch,
		PicksVersion: currentRoute.picksVersion,
		Picks:        maps.Clone(picks),
	}
}

func routeState() RouteState {
	currentRoute.mu.Lock()
	defer currentRoute.mu.Unlock()
	return routeStateLocked()
}

func routeStamp() (epoch, picksVersion uint64) {
	currentRoute.mu.Lock()
	defer currentRoute.mu.Unlock()
	return currentRoute.epoch, currentRoute.picksVersion
}

func readProviderVersions() map[string]uint32 {
	providers := proxyProviders()
	ruleProvidersMap := ruleProviders()
	versions := make(map[string]uint32, len(providers)+len(ruleProvidersMap))
	for name, p := range providers {
		versions[name] = providerVersion(p)
	}
	for name, p := range ruleProvidersMap {
		versions[name] = providerVersion(p)
	}
	return versions
}

func providerVersion(provider any) uint32 {
	if versioned, ok := provider.(interface{ Version() uint32 }); ok {
		return versioned.Version()
	}
	if counted, ok := provider.(interface{ Count() int }); ok {
		return uint32(counted.Count())
	}
	return 0
}

func readPicks() (map[string]string, map[string]uint32) {
	picks := map[string]string{}
	for name, proxy := range allProxies() {
		if group, ok := adapterAs[pickableGroup](proxy); ok {
			picks[name] = group.Now()
		}
	}
	return picks, readProviderVersions()
}

// mihomo swaps in a new strategy each time a rule set, manually or on its
// interval, loads new content.
func readRuleSets() map[string]any {
	providers := ruleProviders()
	ruleSets := make(map[string]any, len(providers))
	for name, p := range providers {
		ruleSets[name] = p.Strategy()
	}
	return ruleSets
}

// A provider that swapped its list is a structural change: the names may
// survive while the servers behind them do not. The caller holds selectMu.
func refreshRouteLocked(structural bool) {
	picks, versions := readPicks()
	ruleSets := readRuleSets()

	currentRoute.mu.Lock()
	previousVersions := currentRoute.providerVersions
	changedProviders := make([]string, 0)
	if previousVersions != nil {
		for name, version := range versions {
			if previous, ok := previousVersions[name]; !ok || previous != version {
				changedProviders = append(changedProviders, name)
			}
		}
		for name := range previousVersions {
			if _, ok := versions[name]; !ok {
				changedProviders = append(changedProviders, name)
			}
		}
		slices.Sort(changedProviders)
	}
	if previousVersions != nil && !maps.Equal(versions, previousVersions) {
		structural = true
	}
	if currentRoute.ruleSets != nil && !maps.Equal(ruleSets, currentRoute.ruleSets) {
		structural = true
	}
	currentRoute.providerVersions = versions
	currentRoute.ruleSets = ruleSets
	if structural {
		currentRoute.epoch++
	}
	changed := structural
	if !maps.Equal(picks, currentRoute.picks) {
		currentRoute.picks = picks
		currentRoute.picksVersion++
		changed = true
	}
	publishProviders := len(changedProviders) > 0
	if !changed {
		currentRoute.mu.Unlock()
		if publishProviders {
			publishLoadedProviders(changedProviders)
		}
		return
	}
	state := routeStateLocked()
	watched := currentRoute.watched
	currentRoute.mu.Unlock()
	if publishProviders {
		publishLoadedProviders(changedProviders)
	}
	if watched {
		publishRoute(state)
	}
}

func refreshRoute() {
	selectMu.Lock()
	defer selectMu.Unlock()
	refreshRouteLocked(false)
}

func bumpRouteEpoch() {
	selectMu.Lock()
	defer selectMu.Unlock()
	refreshRouteLocked(true)
}

func handleWatchRoute(watch bool, seq uint64) RouteState {
	refreshRoute()

	currentRoute.mu.Lock()
	defer currentRoute.mu.Unlock()
	if seq < currentRoute.watchSeq {
		return routeStateLocked()
	}
	currentRoute.watchSeq = seq
	currentRoute.watched = watch
	if watch && currentRoute.stopPoll == nil {
		ctx, cancel := context.WithCancel(context.Background())
		currentRoute.stopPoll = cancel
		go pollRoute(ctx)
	}
	if !watch {
		stopRoutePollLocked()
	}
	return routeStateLocked()
}

// The stop takes its own place in the call order: a watch dispatched before
// it, the newest one included, may still be waiting to run.
func stopRouteWatch() {
	currentRoute.mu.Lock()
	defer currentRoute.mu.Unlock()
	currentRoute.watchSeq = max(currentRoute.watchSeq, methodCallSeq.Add(1))
	currentRoute.watched = false
	stopRoutePollLocked()
}

func stopRoutePollLocked() {
	if currentRoute.stopPoll != nil {
		currentRoute.stopPoll()
		currentRoute.stopPoll = nil
	}
}

// With the listeners down the host pins every probe to DIRECT, so the picks
// do not matter until they come back.
func pollRoute(ctx context.Context) {
	ticker := time.NewTicker(routePollInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if isRunning.Load() {
				refreshRoute()
			}
		}
	}
}

package core

import (
	"context"
	"io"
	"maps"
	"slices"
	"sync"
	"time"

	cp "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/tunnel"
)

type providerKey struct {
	kind string
	name string
}

// mihomo has no hook for a health check moving a URLTest or Fallback pick, so
// the picks are re-read on this timer while the host watches.
const routePollInterval = time.Second

type routeTracker struct {
	mu               sync.Mutex
	epoch            uint64
	picksVersion     uint64
	picks            map[string]string
	providerVersions map[providerKey]uint32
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
	mu      sync.Mutex
	cancel  context.CancelFunc
	ruleSub io.Closer
}

func startProviderPoller() {
	stopProviderPoller()
	ctx, cancel := context.WithCancel(context.Background())
	sub := tunnel.Tunnel.RuleUpdateCallback().Register(func(updated cp.RuleProvider) {
		if !isRunning.Load() || updated == nil || updated.VehicleType() == cp.Compatible {
			return
		}
		safeGo("rule provider update", refreshRoute)
	})
	providerPoller.mu.Lock()
	providerPoller.cancel = cancel
	providerPoller.ruleSub = sub
	providerPoller.mu.Unlock()
	safeGo("provider poller", func() {
		ticker := time.NewTicker(providerPollInterval)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				if !hasEventListener() || !isHostActive() {
					continue
				}
				pollProviderVersions()
			}
		}
	})
}

func stopProviderPoller() {
	providerPoller.mu.Lock()
	cancel := providerPoller.cancel
	sub := providerPoller.ruleSub
	providerPoller.cancel = nil
	providerPoller.ruleSub = nil
	providerPoller.mu.Unlock()
	if cancel != nil {
		cancel()
	}
	if sub != nil {
		_ = sub.Close()
	}
}

func diffProviderNames(
	previousVersions, versions map[providerKey]uint32,
	previousRuleSets, ruleSets map[string]any,
) []string {
	var changedSet map[string]struct{}
	mark := func(name string) {
		if changedSet == nil {
			changedSet = make(map[string]struct{})
		}
		changedSet[name] = struct{}{}
	}
	if previousVersions != nil {
		for key, version := range versions {
			if previous, ok := previousVersions[key]; !ok || previous != version {
				mark(key.name)
			}
		}
		for key := range previousVersions {
			if _, ok := versions[key]; !ok {
				mark(key.name)
			}
		}
	}
	if previousRuleSets != nil {
		for name, strategy := range ruleSets {
			if previous, ok := previousRuleSets[name]; !ok || previous != strategy {
				mark(name)
			}
		}
		for name := range previousRuleSets {
			if _, ok := ruleSets[name]; !ok {
				mark(name)
			}
		}
	}
	if len(changedSet) == 0 {
		return nil
	}
	changed := make([]string, 0, len(changedSet))
	for name := range changedSet {
		changed = append(changed, name)
	}
	slices.Sort(changed)
	return changed
}

func pollProviderVersions() {
	if !isRunning.Load() {
		return
	}
	// pollRoute already refreshes provider versions every second while watched.
	currentRoute.mu.Lock()
	watched := currentRoute.watched
	currentRoute.mu.Unlock()
	if watched {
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
	changed := diffProviderNames(previous, versions, nil, nil)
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

func readProviderVersions() map[providerKey]uint32 {
	return readProviderVersionsWith(proxyProviders(), ruleProviders())
}

func readProviderVersionsWith(
	providers map[string]cp.ProxyProvider,
	ruleProvidersMap map[string]cp.RuleProvider,
) map[providerKey]uint32 {
	versions := make(map[providerKey]uint32, len(providers)+len(ruleProvidersMap))
	for name, p := range providers {
		versions[providerKey{kind: "proxy", name: name}] = providerVersion(p)
	}
	for name, p := range ruleProvidersMap {
		versions[providerKey{kind: "rule", name: name}] = providerVersion(p)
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

func readPicks() (map[string]string, map[providerKey]uint32) {
	return readPicksWith(ruleProviders())
}

func readPicksWith(ruleProvidersMap map[string]cp.RuleProvider) (map[string]string, map[providerKey]uint32) {
	proxies := tunnel.Proxies()
	picks := make(map[string]string, len(proxies))
	for name, proxy := range proxies {
		if group, ok := adapterAs[pickableGroup](proxy); ok {
			picks[name] = group.Now()
		}
	}
	return picks, readProviderVersionsWith(proxyProviders(), ruleProvidersMap)
}

// mihomo swaps in a new strategy each time a rule set, manually or on its
// interval, loads new content.
func readRuleSetsWith(providers map[string]cp.RuleProvider) map[string]any {
	ruleSets := make(map[string]any, len(providers))
	for name, p := range providers {
		ruleSets[name] = p.Strategy()
	}
	return ruleSets
}

// A provider that swapped its list is a structural change: the names may
// survive while the servers behind them do not. The caller holds selectMu.
func refreshRouteLocked(structural bool) {
	ruleMap := ruleProviders()
	picks, versions := readPicksWith(ruleMap)
	ruleSets := readRuleSetsWith(ruleMap)

	currentRoute.mu.Lock()
	previousVersions := currentRoute.providerVersions
	changedProviders := diffProviderNames(
		previousVersions,
		versions,
		currentRoute.ruleSets,
		ruleSets,
	)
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
		safeGo("route poller", func() { pollRoute(ctx) })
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

func resetRouteState() {
	currentRoute.mu.Lock()
	defer currentRoute.mu.Unlock()
	currentRoute.providerVersions = nil
	currentRoute.ruleSets = nil
	currentRoute.picks = nil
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
			if isRunning.Load() && hasEventListener() && isHostActive() {
				refreshRoute()
			}
		}
	}
}

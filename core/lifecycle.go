package core

import (
	"errors"
	"net/netip"
	"runtime"
	"runtime/debug"
	"runtime/metrics"
	"sync"
	"sync/atomic"
	"time"

	"github.com/metacubex/mihomo/adapter/inbound"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/listener"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

var (
	isInit     atomic.Bool
	isRunning  atomic.Bool
	sdkVersion atomic.Int32
)

func handleInitClash(params *InitParams) bool {
	configMu.Lock()
	defer configMu.Unlock()
	sdkVersion.Store(int32(params.Version))
	constant.SetHomeDir(params.HomeDir)
	initOwnership(params.HomeDir)
	isInit.Store(true)
	return true
}

func handleGetIsInit() bool {
	return isInit.Load()
}

func handleStartListener() bool {
	configMu.Lock()
	isRunning.Store(true)
	tunActivated := updateListeners(currentConfig)
	applyRouteServer(currentConfig)
	syncModeWatcher(currentConfig)
	resolver.ResetConnection()
	refreshRoute()
	startRequestPoller()
	startProviderPoller()
	var tunExcluded []netip.Prefix
	if tunActivated && currentConfig != nil {
		tunExcluded = collectTunExcludedPrefixes(currentConfig.General.Tun)
	}
	configMu.Unlock()
	if tunActivated {
		closeExternalConnections(tunExcluded)
	}
	return true
}

func handleStopListener() bool {
	configMu.Lock()
	defer configMu.Unlock()
	isRunning.Store(false)
	stopModeWatcher()
	stopRequestPoller()
	defaultProcessTraffic.flushSync()
	defaultProcessEndpoints.flushSync()
	stopProviderPoller()
	stopListeners()
	resolver.ResetConnection()
	return true
}

func applyPortAndAuthListeners(cfg *config.Config) {
	general := cfg.General
	listener.SetAllowLan(general.AllowLan)
	inbound.SetSkipAuthPrefixes(general.SkipAuthPrefixes)
	inbound.SetAllowedIPs(general.LanAllowedIPs)
	inbound.SetDisAllowedIPs(general.LanDisAllowedIPs)

	listener.SetBindAddress(general.BindAddress)
	listener.ReCreateHTTP(general.Port, tunnel.Tunnel)
	listener.ReCreateSocks(general.SocksPort, tunnel.Tunnel)
	listener.ReCreateRedir(general.RedirPort, tunnel.Tunnel)
	listener.ReCreateTProxy(general.TProxyPort, tunnel.Tunnel)
	listener.ReCreateMixed(general.MixedPort, tunnel.Tunnel)
	listener.ReCreateShadowSocks(general.ShadowSocksConfig, tunnel.Tunnel)
	listener.ReCreateVmess(general.VmessConfig, tunnel.Tunnel)
	listener.ReCreateTuic(general.TuicServer, tunnel.Tunnel)
}

var errTunStartFailed = errors.New("tun listener failed to start; check privileges, driver, or kernel redirect support")

var (
	reCreateTun     = listener.ReCreateTun
	checkTunStarted = func(expected bool) bool {
		return !expected || listener.LastTunConf.Enable
	}
)

func updateListeners(cfg *config.Config) bool {
	tunActivated, err := updateListenersErr(cfg)
	if err != nil {
		log.Errorln("%s", err.Error())
	}
	return tunActivated
}

func updateListenersErr(cfg *config.Config) (bool, error) {
	if cfg == nil || !isRunning.Load() {
		return false, nil
	}
	listener.PatchInboundListeners(cfg.Listeners, tunnel.Tunnel, true)
	listener.PatchTunnel(cfg.Tunnels, tunnel.Tunnel)
	applyPortAndAuthListeners(cfg)
	tunActivated := false
	if runtime.GOOS != "android" {
		wasTunActive := listener.LastTunConf.Enable
		reCreateTun(cfg.General.Tun, tunnel.Tunnel)
		if !checkTunStarted(cfg.General.Tun.Enable) {
			return false, errTunStartFailed
		}
		tunActivated = !wasTunActive && listener.LastTunConf.Enable
	}
	return tunActivated, nil
}

func handleShutdown() bool {
	handleStopLog()
	stopModeWatcher()
	stopRequestPoller()
	defaultProcessTraffic.flushSync()
	defaultProcessTraffic.resetMemory()
	defaultProcessEndpoints.flushSync()
	defaultProcessEndpoints.resetMemory()
	stopProviderPoller()
	stopRouteWatch()
	cancelLoadMemoryRelease()
	resetRouteState()
	clearPendingProbeRoutes()
	clearDialerLoopCache()

	configMu.Lock()
	isRunning.Store(false)
	stopListeners()
	stopGeoScheduler()
	resetGeoUpdateState()
	executor.Shutdown()
	currentConfig = nil
	savedSkipAuthPrefixes = nil
	isInit.Store(false)
	configMu.Unlock()

	handleForceGC()
	return true
}

func handleForceGC() {
	debug.FreeOSMemory()
}

// mihomo loads providers without waiting for them, so its own GC misses their decode buffers.
var (
	loadReleaseDelay  = 2 * time.Second
	releaseLoadMemory = debug.FreeOSMemory

	loadReleaseMu    sync.Mutex
	loadReleaseTimer *time.Timer
)

func scheduleLoadMemoryRelease() {
	loadReleaseMu.Lock()
	defer loadReleaseMu.Unlock()
	if loadReleaseTimer == nil {
		loadReleaseTimer = time.AfterFunc(loadReleaseDelay, func() { releaseLoadMemory() })
		return
	}
	loadReleaseTimer.Reset(loadReleaseDelay)
}

func cancelLoadMemoryRelease() {
	loadReleaseMu.Lock()
	defer loadReleaseMu.Unlock()
	if loadReleaseTimer != nil {
		loadReleaseTimer.Stop()
		loadReleaseTimer = nil
	}
}

var memoryMetricSamples = [...]metrics.Sample{
	{Name: "/memory/classes/heap/objects:bytes"},
	{Name: "/memory/classes/heap/unused:bytes"},
	{Name: "/memory/classes/heap/free:bytes"},
	{Name: "/memory/classes/heap/stacks:bytes"},
	{Name: "/memory/classes/metadata/mspan/inuse:bytes"},
	{Name: "/memory/classes/metadata/mcache/inuse:bytes"},
	{Name: "/memory/classes/profiling/buckets:bytes"},
	{Name: "/memory/classes/metadata/other:bytes"},
	{Name: "/memory/classes/other:bytes"},
}

// Read via runtime/metrics to avoid ReadMemStats' stop-the-world pause.
func handleGetMemoryStats() MemoryStats {
	samples := memoryMetricSamples
	metrics.Read(samples[:])
	value := func(index int) uint64 {
		if samples[index].Value.Kind() != metrics.KindUint64 {
			return 0
		}
		return samples[index].Value.Uint64()
	}
	return MemoryStats{
		Rss:          statistic.DefaultManager.Memory(),
		HeapInuse:    value(0) + value(1),
		HeapIdle:     value(2),
		StackInuse:   value(3),
		RuntimeOther: value(4) + value(5) + value(6) + value(7) + value(8),
	}
}

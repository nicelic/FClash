//go:build android

package core

import (
	"core/platform"
	t "core/tun"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"runtime/debug"
	"strings"
	"sync"
	"sync/atomic"
	"syscall"
	"time"

	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/process"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/dns"
	"github.com/metacubex/mihomo/listener/sing_tun"
	"github.com/metacubex/mihomo/log"
)

type TunCallbacks interface {
	Protect(fd int) bool
	ResolveUid(protocol int, source, target string) int
	ResolvePackage(uid int) string
}

type RawUidResolver interface {
	ResolveUidRaw(protocol int, source, target net.Addr) int
}

const (
	maxUIDPackageCacheEntries = 1024
	maxUIDMissingCacheEntries = 256
	uidMissingCacheTTL        = int64(30 * time.Second)
)

var (
	eventListenerPtr   atomic.Pointer[func([]byte)]
	uidPackageCacheMu  sync.RWMutex
	uidPackageCacheMap = make(map[int]string, 64)
	uidMissingCacheMap = make(map[int]int64, 32)
)

func InvalidatePackageCache() {
	uidPackageCacheMu.Lock()
	clear(uidPackageCacheMap)
	clear(uidMissingCacheMap)
	uidPackageCacheMu.Unlock()
}

func lookupCachedPackage(uid int) (string, bool) {
	uidPackageCacheMu.RLock()
	if pkg, ok := uidPackageCacheMap[uid]; ok {
		uidPackageCacheMu.RUnlock()
		return pkg, true
	}
	expiresAt, hasMissing := uidMissingCacheMap[uid]
	uidPackageCacheMu.RUnlock()
	if hasMissing && time.Now().UnixNano() < expiresAt {
		return "", true
	}
	return "", false
}

func storeCachedPackage(uid int, pkg string) {
	if uid < 0 {
		return
	}
	uidPackageCacheMu.Lock()
	if pkg == "" {
		if len(uidMissingCacheMap) >= maxUIDMissingCacheEntries {
			clear(uidMissingCacheMap)
		}
		uidMissingCacheMap[uid] = time.Now().UnixNano() + uidMissingCacheTTL
		uidPackageCacheMu.Unlock()
		return
	}
	delete(uidMissingCacheMap, uid)
	if len(uidPackageCacheMap) >= maxUIDPackageCacheEntries {
		clear(uidPackageCacheMap)
	}
	uidPackageCacheMap[uid] = pkg
	uidPackageCacheMu.Unlock()
}

type TunHandler struct {
	listener  *sing_tun.Listener
	callbacks TunCallbacks

	mu sync.RWMutex
}

func (th *TunHandler) start(fd int, stack, address, dns, options string) bool {
	configMu.Lock()
	defer configMu.Unlock()

	th.mu.Lock()
	th.initHook()
	th.mu.Unlock()

	// t.Start runs outside th.mu on purpose. The hook is live from initHook
	// onwards, and a socket opened anywhere inside Start reaches handleProtect
	// on this very goroutine — an RLock taken while this one holds the write
	// lock deadlocks the start outright. Nothing is lost by dropping it: both
	// hooks return early until th.listener is set, which is below.
	tunListener := t.Start(fd, stack, address, dns, options)

	th.mu.Lock()
	defer th.mu.Unlock()
	if tunListener != nil {
		log.Infoln("TUN address: %v", tunListener.Address())
		th.listener = tunListener
		return true
	}
	th.clear()
	return false
}

func (th *TunHandler) close() {
	th.mu.Lock()
	defer th.mu.Unlock()
	th.clear()
}

func (th *TunHandler) clear() {
	th.removeHook()
	if th.listener != nil {
		_ = th.listener.Close()
	}
	th.callbacks = nil
	th.listener = nil
}

// A refused protect never fails the dial: mihomo's tunnel retries a failed
// dial ten times, and Android refuses only after the VPN was revoked, when the
// routes are gone and an unprotected socket takes the default network.
func (th *TunHandler) handleProtect(fd int) {
	th.mu.RLock()
	if th.listener == nil || th.callbacks == nil {
		th.mu.RUnlock()
		return
	}
	cb := th.callbacks
	th.mu.RUnlock()
	cb.Protect(fd)
}

func (th *TunHandler) handleResolveProcess(source, target net.Addr) (int, string) {
	th.mu.RLock()
	if th.listener == nil || th.callbacks == nil {
		th.mu.RUnlock()
		return -1, ""
	}
	cb := th.callbacks
	th.mu.RUnlock()
	var protocol int
	switch source.Network() {
	case "udp", "udp4", "udp6":
		protocol = syscall.IPPROTO_UDP
	case "tcp", "tcp4", "tcp6":
		protocol = syscall.IPPROTO_TCP
	}
	var uid int
	if sdkVersion.Load() < 29 {
		uid = platform.QuerySocketUidFromProcFs(source, target)
	} else if raw, ok := cb.(RawUidResolver); ok {
		uid = raw.ResolveUidRaw(protocol, source, target)
	} else {
		uid = cb.ResolveUid(protocol, source.String(), target.String())
	}
	if uid < 0 {
		warnProcessResolvef("resolveUid", "invalid uid for %s -> %s", source.String(), target.String())
		return -1, ""
	}
	if cached, ok := lookupCachedPackage(uid); ok {
		return uid, cached
	}
	packageName := cb.ResolvePackage(uid)
	if packageName == "" {
		storeCachedPackage(uid, "")
		warnProcessResolvef("resolvePackage", "empty package for uid %d", uid)
	} else {
		storeCachedPackage(uid, packageName)
	}
	return uid, packageName
}

var (
	installHooksOnce       sync.Once
	activeTunHandler       atomic.Pointer[TunHandler]
	lastProcessResolveWarn atomic.Int64
)

const processResolveWarnInterval = int64(30 * time.Second)

// WarnProcessResolve rate-limits Android attribution failures so they surface in logs without packet spam.
func WarnProcessResolve(stage string, err error) {
	if allowProcessResolveWarn() {
		log.Warnln("[Process] %s failed: %v", stage, err)
	}
}

func allowProcessResolveWarn() bool {
	now := time.Now().UnixNano()
	last := lastProcessResolveWarn.Load()
	if last != 0 && now-last < processResolveWarnInterval {
		return false
	}
	return lastProcessResolveWarn.CompareAndSwap(last, now)
}

func warnProcessResolvef(stage, format string, args ...any) {
	if allowProcessResolveWarn() {
		log.Warnln("[Process] %s failed: %s", stage, fmt.Sprintf(format, args...))
	}
}

func installHooks() {
	installHooksOnce.Do(func() {
		dialer.DefaultSocketHook = func(network, address string, conn syscall.RawConn) error {
			if platform.ShouldBlockConnection() {
				return errBlocked
			}
			th := activeTunHandler.Load()
			if th == nil {
				return nil
			}
			return conn.Control(func(fd uintptr) {
				th.handleProtect(int(fd))
			})
		}
		process.DefaultPackageNameResolver = func(metadata *constant.Metadata) (string, error) {
			th := activeTunHandler.Load()
			if th == nil {
				return "", process.ErrInvalidNetwork
			}
			src, dst := metadata.RawSrcAddr, metadata.RawDstAddr
			if src == nil || dst == nil {
				return "", process.ErrInvalidNetwork
			}
			// Everywhere else mihomo fills Uid from its own procfs lookup, the one Android took away.
			uid, packageName := th.handleResolveProcess(src, dst)
			if uid >= 0 {
				metadata.Uid = uint32(uid)
			}
			if packageName == "" {
				return "", process.ErrNotFound
			}
			return packageName, nil
		}
	})
}

func (th *TunHandler) initHook() {
	installHooks()
	activeTunHandler.Store(th)
}

// Swap the handler, never the hook: mihomo nil-checks DefaultSocketHook once and
// dereferences it again when the socket is created, so clearing it mid-dial
// calls a nil func value.
func (th *TunHandler) removeHook() {
	activeTunHandler.CompareAndSwap(th, nil)
}

var (
	tunLock    sync.Mutex
	errBlocked = errors.New("blocked: the process is out of file descriptors")
	tunHandler *TunHandler
)

func handleStopTun() {
	tunLock.Lock()
	defer tunLock.Unlock()
	stopTunLocked()
	defaultProcessTraffic.flushSync()
	defaultProcessEndpoints.flushSync()
}

func stopTunLocked() {
	if tunHandler == nil {
		return
	}
	tunHandler.close()
	tunHandler = nil
	InvalidatePackageCache()
}

func handleStartTun(callbacks TunCallbacks, fd int, stack, address, dns, options string) bool {
	tunLock.Lock()
	defer tunLock.Unlock()
	stopTunLocked()
	if fd <= 0 {
		logError("startTun was handed no tun descriptor")
		return false
	}
	tunHandler = &TunHandler{
		callbacks: callbacks,
	}
	if tunHandler.start(fd, stack, address, dns, options) {
		return true
	}
	// start() already cleared the handler, so nothing protects sockets from
	// here on. Android has the routes up regardless, so the caller has to tear
	// the VPN down rather than leave the device pointed at a black hole.
	tunHandler = nil
	return false
}

var (
	dnsUpdateMu  sync.Mutex
	dnsUpdateSeq atomic.Uint64
)

func handleUpdateDns(value string) {
	// mihomo turns the [""] that Split returns for no servers into a "udp://:"
	// nameserver, which keeps the system resolver off its default fallback.
	var addr []string
	if value != "" {
		addr = strings.Split(value, ",")
	}
	seq := dnsUpdateSeq.Add(1)
	safeGo("updateDns", func() {
		dnsUpdateMu.Lock()
		defer dnsUpdateMu.Unlock()
		if seq != dnsUpdateSeq.Load() {
			return
		}
		log.Infoln("[DNS] updateDns %s", value)
		dns.UpdateSystemDNS(addr)
		dns.FlushCacheWithDefaultResolver()
	})
}

func init() {
	registerMethod(updateDnsMethod, withArguments(func(value string) bool {
		handleUpdateDns(value)
		return true
	}))
}

// gobind runs an export on the caller's thread and turns no panic into a Java
// exception, so a panic that leaves one ends the whole application.
func recoverExport(name string) {
	if r := recover(); r != nil {
		logError("panic in %s: %v\n%s", name, r, stackTrace())
	}
}

func InvokeMethod(data string, reply func([]byte)) {
	InvokeMethodBytes([]byte(data), reply)
}

var eventListenerBinary atomic.Bool

func SetEventListener(listener func([]byte)) {
	SetEventListenerBinary(false, listener)
}

func SetEventListenerBinary(binary bool, listener func([]byte)) {
	defer recoverExport("setEventListener")
	eventListenerBinary.Store(binary && listener != nil)
	if listener == nil {
		eventListenerPtr.Store(nil)
		stopRouteWatch()
		return
	}
	fn := listener
	eventListenerPtr.Store(&fn)
}

func SetHostActive(active bool) {
	defer recoverExport("setHostActive")
	handleSetHostActive(active)
}

func InvokeMethodBytes(data []byte, reply func([]byte)) {
	InvokeMethodBytesMode(data, false, reply)
}

func InvokeMethodBytesMode(data []byte, binaryMode bool, reply func([]byte)) {
	var replied atomic.Bool
	sendReply := func(resp []byte) {
		if replied.CompareAndSwap(false, true) {
			reply(resp)
		}
	}
	defer func() {
		if r := recover(); r != nil {
			logError("panic in invokeMethod: %v\n%s", r, stackTrace())
			sendReply(encodeResponse(MethodResponse{Error: &MethodError{
				Code:    "internal_error",
				Message: fmt.Sprintf("internal panic: %v", r),
			}}))
		}
	}()
	call := &MethodCall{}
	if err := json.Unmarshal(data, call); err != nil {
		sendReply(encodeResponse(MethodResponse{Error: &MethodError{
			Code:    "invalid_method_call",
			Message: err.Error(),
		}}))
		return
	}
	dispatchMethodCallMode(call, binaryMode, sendReply)
}

func StartTun(callbacks TunCallbacks, fd int, stack, address, dns, options string) bool {
	defer recoverExport("startTun")
	started := handleStartTun(callbacks, fd, stack, address, dns, options)
	if !started {
		return false
	}
	if !isRunning.Load() {
		handleStartListener()
	} else {
		handleResetConnections()
	}
	return true
}

func QuickSetup(initParamsString, setupParamsString string, answer func(string)) {
	go func() {
		defer func() {
			if r := recover(); r != nil {
				logError("panic in quickSetup: %v\n%s", r, stackTrace())
				answer(fmt.Sprintf("internal panic: %v", r))
			}
		}()
		initParams := InitParams{}
		if err := json.Unmarshal([]byte(initParamsString), &initParams); err != nil {
			answer("init failed")
			return
		}
		handleInitClash(&initParams)
		setupParams := &SetupParams{}
		if err := json.Unmarshal([]byte(setupParamsString), setupParams); err != nil {
			answer(err.Error())
			return
		}
		if err := handleSetupConfig(setupParams); err != nil {
			answer(err.Error())
			return
		}
		handleStartListener()
		answer("")
	}()
}

func hasEventListener() bool {
	return eventListenerPtr.Load() != nil
}

func GetTotalTrafficPair() (int64, int64) {
	defer recoverExport("getTotalTrafficPair")
	traffic := handleGetTotalTraffic()
	return traffic.Up, traffic.Down
}

func GetTrafficPair() (int64, int64) {
	defer recoverExport("getTrafficPair")
	traffic := handleGetTraffic()
	return traffic.Up, traffic.Down
}

func SetMemoryBudget(limitBytes int64) {
	defer recoverExport("setMemoryBudget")
	debug.SetGCPercent(75)
	if limitBytes > 0 {
		debug.SetMemoryLimit(limitBytes)
	}
}

func GetTotalTraffic() string {
	defer recoverExport("getTotalTraffic")
	return marshalResult(handleGetTotalTraffic())
}

func GetTraffic() string {
	defer recoverExport("getTraffic")
	return marshalResult(handleGetTraffic())
}

func marshalResult(value any) string {
	data, err := json.Marshal(value)
	if err != nil {
		logError("Result marshal error: %v", err)
		return ""
	}
	return string(data)
}

func deliverEvent(data []byte) {
	deliverEventWithClass(data, false)
}

func eventBatchUsesBinary() bool {
	return eventListenerBinary.Load()
}

func deliverEventWithClass(data []byte, isState bool) {
	fn := eventListenerPtr.Load()
	if fn == nil {
		return
	}
	if eventListenerBinary.Load() {
		data = encodeBinaryEventBatch(data, isState)
	}
	(*fn)(data)
}

func deliverFramedEventWithClass(data []byte, isState bool) {
	fn := eventListenerPtr.Load()
	if fn == nil {
		return
	}
	(*fn)(data)
}

func StopTun() {
	defer recoverExport("stopTun")
	handleStopTun()
	if isRunning.Load() {
		handleStopListener()
	}
}

func StartListener() {
	defer recoverExport("startListener")
	if !isRunning.Load() {
		handleStartListener()
	}
}

func StopListener() {
	defer recoverExport("stopListener")
	if isRunning.Load() {
		handleStopListener()
	}
}

func ForceGC() {
	defer recoverExport("forceGC")
	handleForceGC()
}

func UpdateDns(value string) {
	defer recoverExport("updateDns")
	handleUpdateDns(value)
}

func ResetNetwork() {
	defer recoverExport("resetNetwork")
	safeGo("resetNetwork", handleResetNetwork)
}

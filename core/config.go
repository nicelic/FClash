package core

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/netip"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/inbound"
	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/age"
	"github.com/metacubex/mihomo/component/auth"
	"github.com/metacubex/mihomo/component/dialer"
	"github.com/metacubex/mihomo/component/iface"
	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/hub/executor"
	"github.com/metacubex/mihomo/hub/route"
	"github.com/metacubex/mihomo/listener"
	authStore "github.com/metacubex/mihomo/listener/auth"
	LC "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/log"
	"github.com/metacubex/mihomo/tunnel"
	"go.yaml.in/yaml/v3"
)

var (
	configMu              sync.Mutex
	currentConfig         *config.Config
	savedSkipAuthPrefixes *[]netip.Prefix

	// mihomo exposes runtime proxies through maps; keep the raw profile order for UI enumeration.
	configuredProxyGroupNames []string

	errConfigNotApplied = errors.New("config is not applied")
	errNotInitialized   = errors.New("not initialized")
)

func defaultSetupParams() *SetupParams {
	return &SetupParams{
		TestURL:     defaultTestURL,
		SelectedMap: map[string]string{},
	}
}

// A missing test-url means the built-in probe, while an empty one keeps the
// URL already in force, so the defaults have to be in place before the decode.
func (params *SetupParams) UnmarshalJSON(data []byte) error {
	type wire SetupParams
	decoded := wire(*defaultSetupParams())
	if err := json.Unmarshal(data, &decoded); err != nil {
		return err
	}
	*params = SetupParams(decoded)
	return nil
}

var setupConfig = applyConfig

func handleSetupConfig(params *SetupParams) error {
	if !isInit.Load() {
		return errNotInitialized
	}
	return setupConfig(params)
}

func handleGetConfig(path string) (*config.RawConfig, error) {
	buf, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return unmarshalRawConfig(buf)
}

func handleValidateConfig(path string) error {
	rawCfg, err := handleGetConfig(path)
	if err != nil {
		return err
	}
	return validateProviderOverrideExprs(rawCfg)
}

func lookupNormalizedMapValue(m map[string]any, canonical string) (any, bool) {
	for k, v := range m {
		if strings.ReplaceAll(strings.ToLower(strings.TrimSpace(k)), "_", "-") == canonical {
			return v, true
		}
	}
	return nil, false
}

func validateProviderOverrideExprs(rawCfg *config.RawConfig) error {
	for name, mapping := range rawCfg.ProxyProvider {
		rawOverrideValue, ok := lookupNormalizedMapValue(mapping, "override")
		if !ok {
			continue
		}
		rawOverride, ok := rawOverrideValue.(map[string]any)
		if !ok {
			continue
		}
		rawExprsValue, ok := lookupNormalizedMapValue(rawOverride, "override-expr")
		if !ok {
			continue
		}
		switch exprs := rawExprsValue.(type) {
		case []any:
			for i, rawExpr := range exprs {
				expr, ok := rawExpr.(string)
				if !ok {
					continue
				}
				if _, err := provider.NewOverrideExpr(expr); err != nil {
					return fmt.Errorf("proxy-providers[%s].override.override-expr[%d]: %w", name, i, err)
				}
			}
		case string:
			if strings.TrimSpace(exprs) != "" {
				if _, err := provider.NewOverrideExpr(exprs); err != nil {
					return fmt.Errorf("proxy-providers[%s].override.override-expr: %w", name, err)
				}
			}
		}
	}
	return nil
}

func handleDecryptConfig(params DecryptConfigParams) (string, error) {
	buf, err := os.ReadFile(params.Path)
	if err != nil {
		return "", err
	}
	buf, err = age.DecryptBytes(buf, params.AgeSecretKey)
	if err != nil {
		return "", err
	}
	return string(buf), nil
}

// mihomo writes the NTP time with settimeofday, which Android's app seccomp
// policy answers by killing the process rather than with EPERM.
var systemTimeWritable = runtime.GOOS != "android"

func loadConfig(path string) (*config.Config, error) {
	cfg, _, err := loadConfigWithOrder(path)
	return cfg, err
}

type proxyGroupOrderDoc struct {
	ProxyGroups []struct {
		Name string `yaml:"name"`
	} `yaml:"proxy-groups"`
}

func proxyGroupNamesFromBytes(buf []byte) ([]string, error) {
	var doc proxyGroupOrderDoc
	if err := yaml.Unmarshal(buf, &doc); err != nil {
		return nil, err
	}
	names := make([]string, 0, len(doc.ProxyGroups))
	seen := make(map[string]struct{}, len(doc.ProxyGroups))
	for _, group := range doc.ProxyGroups {
		if group.Name == "" {
			continue
		}
		if _, exists := seen[group.Name]; exists {
			continue
		}
		seen[group.Name] = struct{}{}
		names = append(names, group.Name)
	}
	return names, nil
}

func snapshotRuntimeConfig(cfg *config.Config) *config.Config {
	if cfg == nil {
		return nil
	}
	return &config.Config{
		General:    cfg.General,
		Controller: cfg.Controller,
		TLS:        cfg.TLS,
		Users:      cfg.Users,
		Listeners:  cfg.Listeners,
		Tunnels:    cfg.Tunnels,
	}
}

func loadConfigWithOrder(path string) (*config.Config, []string, error) {
	start := time.Now()
	buf, err := os.ReadFile(path)
	if err != nil {
		return nil, nil, err
	}
	names, orderErr := proxyGroupNamesFromBytes(buf)
	if orderErr != nil {
		rawCfg, rawErr := unmarshalRawConfig(buf)
		if rawErr != nil {
			return nil, nil, rawErr
		}
		names = proxyGroupNamesFromRawConfig(rawCfg)
	}
	orderDone := time.Now()
	cfg, err := executor.ParseWithBytes(buf)
	if err != nil {
		return nil, nil, err
	}
	if cfg.NTP.WriteToSystem && !systemTimeWritable {
		log.Warnln("ntp write-to-system ignored: Android does not let apps set the system time")
		cfg.NTP.WriteToSystem = false
	}
	log.Debugln(
		"config loaded: bytes=%d order=%s parse=%s",
		len(buf),
		orderDone.Sub(start),
		time.Since(orderDone),
	)
	return cfg, names, nil
}

func proxyGroupNamesFromRawConfig(rawCfg *config.RawConfig) []string {
	names := make([]string, 0, len(rawCfg.ProxyGroup))
	seen := make(map[string]struct{}, len(rawCfg.ProxyGroup))
	for _, mapping := range rawCfg.ProxyGroup {
		name, ok := mapping["name"].(string)
		if !ok || name == "" {
			continue
		}
		if _, exists := seen[name]; exists {
			continue
		}
		seen[name] = struct{}{}
		names = append(names, name)
	}
	return names
}

func configuredProxyGroupOrder() []string {
	configMu.Lock()
	defer configMu.Unlock()
	return append([]string(nil), configuredProxyGroupNames...)
}

func applyConfig(params *SetupParams) error {
	start := time.Now()
	configMu.Lock()
	locked := true
	defer func() {
		if locked {
			configMu.Unlock()
		}
	}()

	setTestURL(params.TestURL)
	cfg, groupNames, err := loadConfigWithOrder(
		filepath.Join(constant.Path.HomeDir(), "config.yaml"),
	)
	loadDone := time.Now()
	if err != nil {
		// The fallback is what keeps the listeners serving while the host
		// reports the error, but it applies a config with no proxies in it.
		// From the UI that is indistinguishable from a subscription that went
		// dead: the profile still lists every node, every delay test answers
		// Timeout, and nothing routes. Name the real cause in the log.
		logError(
			"config apply failed, falling back to the built-in default - no proxies will be available: %v",
			err,
		)
		fallback, fallbackErr := config.ParseRawConfig(config.DefaultRawConfig())
		if fallbackErr != nil {
			return err
		}
		cfg = fallback
	}

	savedSkipAuthPrefixes = nil
	configuredProxyGroupNames = groupNames
	currentConfig = snapshotRuntimeConfig(cfg)
	running := isRunning.Load()
	wasTunActive := listener.LastTunConf.Enable
	if cfg.General != nil {
		recordObservedMode(cfg.General.Mode)
	}
	applyEffectiveConfig(cfg, running)
	recordObservedMode(tunnel.Mode())
	applyDone := time.Now()
	patchSelectGroup(params.SelectedMap)
	bumpRouteEpoch()
	reconcileGeoUpdater()
	scheduleLoadMemoryRelease()
	log.Debugln(
		"config applied: load=%s apply=%s total=%s",
		loadDone.Sub(start),
		applyDone.Sub(loadDone),
		time.Since(start),
	)
	tunActivated := running && runtime.GOOS != "android" && cfg.General != nil && !wasTunActive && listener.LastTunConf.Enable && checkTunStarted(cfg.General.Tun.Enable)
	var tunExcluded []netip.Prefix
	if tunActivated {
		tunExcluded = collectTunExcludedPrefixes(cfg.General.Tun)
	}
	locked = false
	configMu.Unlock()
	if tunActivated {
		closeExternalConnections(tunExcluded)
	}
	return err
}

func canApplyIPTables(cfg *config.Config, tunEnabled bool) bool {
	if runtime.GOOS != "linux" || cfg.IPTables == nil || !cfg.IPTables.Enable || tunEnabled || os.Geteuid() != 0 {
		return false
	}
	if cfg.General.TProxyPort <= 0 {
		return false
	}
	if cfg.IPTables.DnsRedirect {
		if cfg.DNS == nil || !cfg.DNS.Enable {
			return false
		}
		if _, err := netip.ParseAddrPort(cfg.DNS.Listen); err != nil {
			return false
		}
	}
	return true
}

func applyRouteServer(cfg *config.Config) {
	if cfg == nil || cfg.Controller == nil {
		return
	}
	if cfg.Controller.ExternalUI != "" {
		route.SetUIPath(cfg.Controller.ExternalUI)
	}
	route.ReCreateServer(routeConfig(cfg))
	syncModeWatcher(cfg)
}

func applyEffectiveConfig(cfg *config.Config, running bool) {
	effectiveCfg := *cfg
	effectiveGeneral := *cfg.General
	effectiveCfg.General = &effectiveGeneral
	if runtime.GOOS == "android" || !running {
		effectiveGeneral.Tun.Enable = false
	}
	if !running {
		effectiveCfg.Listeners = nil
		effectiveCfg.Tunnels = nil
		if effectiveCfg.Controller != nil {
			controller := *effectiveCfg.Controller
			controller.ExternalUIURL = ""
			effectiveCfg.Controller = &controller
		}
	}
	if effectiveCfg.IPTables != nil && effectiveCfg.IPTables.Enable && !canApplyIPTables(&effectiveCfg, effectiveGeneral.Tun.Enable) {
		log.Warnln("iptables ignored: prerequisites not met for safe core execution")
		iptables := *effectiveCfg.IPTables
		iptables.Enable = false
		effectiveCfg.IPTables = &iptables
	}
	executor.ApplyConfig(&effectiveCfg, false)
	if running {
		applyPortAndAuthListeners(cfg)
		applyRouteServer(cfg)
	}
}

func updateConfig(params *UpdateParams) error {
	configMu.Lock()
	if currentConfig == nil {
		configMu.Unlock()
		return errConfigNotApplied
	}

	general := currentConfig.General
	if params.MixedPort != nil {
		general.MixedPort = *params.MixedPort
	}
	if params.AllowLan != nil {
		general.AllowLan = *params.AllowLan
	}
	if params.FindProcessMode != nil {
		general.FindProcessMode = *params.FindProcessMode
		tunnel.SetFindProcessMode(general.FindProcessMode)
	}
	if params.TCPConcurrent != nil {
		general.TCPConcurrent = *params.TCPConcurrent
		dialer.SetTcpConcurrent(general.TCPConcurrent)
	}
	if params.UnifiedDelay != nil {
		general.UnifiedDelay = *params.UnifiedDelay
		adapter.UnifiedDelay.Store(general.UnifiedDelay)
	}
	// IPv6 belongs with mode: turning it on moves a direct dial to another exit address.
	routeChanged := false
	modeChanged := false
	if params.Mode != nil {
		modeChanged = general.Mode != *params.Mode || tunnel.Mode() != *params.Mode
		routeChanged = routeChanged || modeChanged
		general.Mode = *params.Mode
		recordObservedMode(general.Mode)
		tunnel.SetMode(general.Mode)
	}
	if params.LogLevel != nil {
		general.LogLevel = *params.LogLevel
		log.SetLevel(general.LogLevel)
	}
	if params.IPv6 != nil {
		routeChanged = routeChanged || general.IPv6 != *params.IPv6
		general.IPv6 = *params.IPv6
		resolver.DisableIPv6 = !general.IPv6
	}
	if params.Tun != nil {
		patchTun(&general.Tun, params.Tun)
	}
	interfaceChanged := false
	if params.InterfaceName != nil {
		interfaceChanged = general.Interface != *params.InterfaceName
		dialer.DefaultInterface.Store(*params.InterfaceName)
		general.Interface = *params.InterfaceName
	}
	patchController(params)
	syncModeWatcher(currentConfig)
	if params.Authentication != nil {
		applyAuthentication(currentConfig, *params.Authentication)
	}
	// Official mihomo has no global certificate-skip setter. Per-proxy, provider,
	// and DNS server skip-cert-verify fields remain part of the profile itself.
	tunActivated, err := updateListenersErr(currentConfig)
	if err != nil {
		configMu.Unlock()
		if modeChanged {
			resetNetworkOnModeChange()
		}
		return err
	}
	if interfaceChanged {
		iface.FlushCache()
		resolver.ResetConnection()
	}
	for geoType, link := range params.GeoXUrl {
		setGeoResourceUrl(geoType, link)
	}
	syncGeoUpdater(params.GeoAutoUpdate, params.GeoUpdateInterval)
	if routeChanged {
		bumpRouteEpoch()
	}
	var tunExcluded []netip.Prefix
	if tunActivated {
		tunExcluded = collectTunExcludedPrefixes(currentConfig.General.Tun)
	}
	configMu.Unlock()
	if modeChanged {
		resetNetworkOnModeChange()
	}
	if tunActivated {
		closeExternalConnections(tunExcluded)
	}
	return nil
}

func patchTun(target *LC.Tun, params *tunSchema) {
	target.Enable = params.Enable
	if params.AutoRoute != nil {
		target.AutoRoute = *params.AutoRoute
	}
	if params.AutoDetectInterface != nil {
		target.AutoDetectInterface = *params.AutoDetectInterface
	}
	if params.AutoRedirect != nil {
		target.AutoRedirect = *params.AutoRedirect
	}
	if params.Device != nil {
		target.Device = *params.Device
	}
	if params.RouteAddress != nil {
		target.RouteAddress = *params.RouteAddress
	}
	if params.DNSMode != nil {
		target.DNSMode = *params.DNSMode
	}
	if params.DNSHijack != nil {
		target.DNSHijack = *params.DNSHijack
	}
	if params.DisableIcmpForwarding != nil {
		target.DisableICMPForwarding = *params.DisableIcmpForwarding
	}
	if params.Stack != nil {
		target.Stack = *params.Stack
	}
	if params.MTU != nil {
		target.MTU = *params.MTU
	}
	if params.CongestionController != nil {
		target.CongestionController = *params.CongestionController
	}
	if params.StrictRoute != nil {
		target.StrictRoute = *params.StrictRoute
	}
	if params.RouteExcludeAddress != nil {
		target.RouteExcludeAddress = *params.RouteExcludeAddress
	}
}

func routeConfig(cfg *config.Config) *route.Config {
	controller := cfg.Controller
	routeCfg := &route.Config{
		Addr:        controller.ExternalController,
		TLSAddr:     controller.ExternalControllerTLS,
		UnixAddr:    controller.ExternalControllerUnix,
		PipeAddr:    controller.ExternalControllerPipe,
		RoutingMark: controller.ExternalControllerRoutingMark,
		Secret:      controller.Secret,
		DohServer:   controller.ExternalDohServer,
		IsDebug:     cfg.General.LogLevel == log.DEBUG,
		Cors: route.Cors{
			AllowOrigins:        controller.Cors.AllowOrigins,
			AllowPrivateNetwork: controller.Cors.AllowPrivateNetwork,
		},
	}
	if cfg.TLS != nil {
		routeCfg.Certificate = cfg.TLS.Certificate
		routeCfg.PrivateKey = cfg.TLS.PrivateKey
		routeCfg.ClientAuthType = cfg.TLS.ClientAuthType
		routeCfg.ClientAuthCert = cfg.TLS.ClientAuthCert
		routeCfg.EchKey = cfg.TLS.EchKey
	}
	return routeCfg
}

func patchController(params *UpdateParams) {
	controller := currentConfig.Controller
	address, secret := controller.ExternalController, controller.Secret
	if params.ExternalController != nil {
		address = *params.ExternalController
	}
	if params.Secret != nil {
		secret = *params.Secret
	}
	if address == controller.ExternalController && secret == controller.Secret {
		return
	}
	controller.ExternalController, controller.Secret = address, secret
	route.ReCreateServer(routeConfig(currentConfig))
}

func applyAuthentication(cfg *config.Config, authentication []string) {
	users := make([]auth.AuthUser, 0, len(authentication))
	for _, line := range authentication {
		if user, pass, found := strings.Cut(line, ":"); found {
			users = append(users, auth.AuthUser{User: user, Pass: pass})
		}
	}
	cfg.General.Authentication = authentication
	cfg.Users = users
	authStore.Default.SetAuthenticator(auth.NewAuthenticator(users))
	if len(users) > 0 {
		if savedSkipAuthPrefixes == nil {
			copied := append([]netip.Prefix(nil), cfg.General.SkipAuthPrefixes...)
			savedSkipAuthPrefixes = &copied
		}
		cfg.General.SkipAuthPrefixes = nil
		inbound.SetSkipAuthPrefixes(nil)
		return
	}
	if savedSkipAuthPrefixes != nil {
		restored := append([]netip.Prefix(nil), (*savedSkipAuthPrefixes)...)
		cfg.General.SkipAuthPrefixes = restored
		inbound.SetSkipAuthPrefixes(restored)
		savedSkipAuthPrefixes = nil
	}
}

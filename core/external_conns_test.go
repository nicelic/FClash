package core

import (
	"errors"
	"net/netip"
	"runtime"
	"testing"

	"github.com/metacubex/mihomo/config"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/listener"
	LC "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/tunnel"
)

func TestUpdateConfigResetsConnectionsOnlyWhenModeChanges(t *testing.T) {
	prevReset := resetNetworkOnModeChange
	resetCalls := 0
	resetNetworkOnModeChange = func() { resetCalls++ }
	t.Cleanup(func() { resetNetworkOnModeChange = prevReset })

	prevMode := tunnel.Mode()
	t.Cleanup(func() {
		tunnel.SetMode(prevMode)
		recordObservedMode(prevMode)
	})
	tunnel.SetMode(tunnel.Rule)
	recordObservedMode(tunnel.Rule)

	general := &config.General{}
	general.Mode = tunnel.Rule
	withCurrentConfig(t, &config.Config{General: general, Controller: &config.Controller{}})

	global := tunnel.Global
	if err := updateConfig(&UpdateParams{Mode: &global}); err != nil {
		t.Fatalf("updateConfig(global): %v", err)
	}
	if resetCalls != 1 {
		t.Fatalf("resetCalls after mode change = %d, want 1", resetCalls)
	}
	if tunnel.Mode() != tunnel.Global {
		t.Fatalf("tunnel.Mode() = %v, want global", tunnel.Mode())
	}

	if err := updateConfig(&UpdateParams{Mode: &global}); err != nil {
		t.Fatalf("updateConfig(global again): %v", err)
	}
	if resetCalls != 1 {
		t.Fatalf("resetCalls after unchanged mode = %d, want 1", resetCalls)
	}

	tunnel.SetMode(tunnel.Direct)
	if err := updateConfig(&UpdateParams{Mode: &global}); err != nil {
		t.Fatalf("updateConfig(global after external drift): %v", err)
	}
	if resetCalls != 2 {
		t.Fatalf("resetCalls after drift recovery = %d, want 2", resetCalls)
	}
}

func TestCheckExternalModeChangeResetsConnectionsAndBumpsEpoch(t *testing.T) {
	recordRoutes(t)
	prevReset := resetNetworkOnModeChange
	resetCalls := 0
	resetNetworkOnModeChange = func() { resetCalls++ }
	t.Cleanup(func() { resetNetworkOnModeChange = prevReset })

	prevMode := tunnel.Mode()
	t.Cleanup(func() {
		tunnel.SetMode(prevMode)
		recordObservedMode(prevMode)
	})

	tunnel.SetMode(tunnel.Rule)
	recordObservedMode(tunnel.Rule)
	beforeEpoch := routeState().CoreEpoch

	if checkExternalModeChange() {
		t.Fatal("checkExternalModeChange reported a change when mode was unchanged")
	}
	if resetCalls != 0 {
		t.Fatalf("resetCalls = %d, want 0", resetCalls)
	}

	tunnel.SetMode(tunnel.Direct)
	if !checkExternalModeChange() {
		t.Fatal("checkExternalModeChange missed an external mode change")
	}
	if resetCalls != 1 {
		t.Fatalf("resetCalls = %d, want 1", resetCalls)
	}
	if got := routeState().CoreEpoch; got != beforeEpoch+1 {
		t.Fatalf("epoch = %d, want %d", got, beforeEpoch+1)
	}
	if checkExternalModeChange() {
		t.Fatal("checkExternalModeChange fired twice for the same mode")
	}
}

func TestShouldSkipExternalRemoteAndExcludedPrefixes(t *testing.T) {
	excluded := collectTunExcludedPrefixes(LC.Tun{
		RouteExcludeAddress: []netip.Prefix{netip.MustParsePrefix("203.0.113.0/24")},
		Inet4Address:        []netip.Prefix{netip.MustParsePrefix("198.18.0.0/16")},
	})

	cases := []struct {
		addr string
		want bool
	}{
		{"127.0.0.1", true},
		{"::1", true},
		{"0.0.0.0", true},
		{"10.0.0.1", true},
		{"172.16.5.4", true},
		{"192.168.1.11", true},
		{"169.254.1.2", true},
		{"224.0.0.251", true},
		{"fc00::1", true},
		{"fe80::1", true},
		{"ff02::1", true},
		{"203.0.113.9", true},
		{"198.18.0.2", true},
		{"::ffff:192.168.1.1", true},
		{"::ffff:203.0.113.5", true},
		{"1.1.1.1", false},
		{"::ffff:1.1.1.1", false},
		{"2606:4700:4700::1111", false},
	}
	for _, tc := range cases {
		if got := shouldSkipExternalRemote(netip.MustParseAddr(tc.addr), excluded); got != tc.want {
			t.Errorf("shouldSkipExternalRemote(%s) = %v, want %v", tc.addr, got, tc.want)
		}
	}
}

func TestUpdateConfigClosesExternalConnectionsOnlyOnTunActivation(t *testing.T) {
	if runtime.GOOS == "android" {
		t.Skip("TUN lifecycle hook is desktop-only")
	}

	prevClose := closeExternalConnections
	var captured []netip.Prefix
	closeCalls := 0
	closeExternalConnections = func(excluded []netip.Prefix) {
		closeCalls++
		captured = append([]netip.Prefix(nil), excluded...)
	}
	t.Cleanup(func() { closeExternalConnections = prevClose })

	prevLastTun := listener.LastTunConf
	listener.LastTunConf = LC.Tun{Enable: false}
	t.Cleanup(func() { listener.LastTunConf = prevLastTun })

	prevReCreateTun := reCreateTun
	reCreateTun = func(tunConf LC.Tun, _ constant.Tunnel) {
		listener.LastTunConf = tunConf
	}
	t.Cleanup(func() { reCreateTun = prevReCreateTun })

	prevCheck := checkTunStarted
	checkTunStarted = func(bool) bool { return true }
	t.Cleanup(func() { checkTunStarted = prevCheck })

	wasRunning := isRunning.Swap(true)
	t.Cleanup(func() { isRunning.Store(wasRunning) })

	customExclude := netip.MustParsePrefix("203.0.113.0/24")
	withCurrentConfig(t, &config.Config{
		General: &config.General{
			Tun: LC.Tun{
				Enable:              false,
				RouteExcludeAddress: []netip.Prefix{customExclude},
			},
		},
		Controller: &config.Controller{},
	})

	if err := updateConfig(&UpdateParams{Tun: &tunSchema{Enable: false}}); err != nil {
		t.Fatalf("updateConfig(disable): %v", err)
	}
	if closeCalls != 0 {
		t.Fatalf("closeCalls when TUN stays disabled = %d, want 0", closeCalls)
	}

	if err := updateConfig(&UpdateParams{Tun: &tunSchema{Enable: true}}); err != nil {
		t.Fatalf("updateConfig(enable): %v", err)
	}
	if closeCalls != 1 {
		t.Fatalf("closeCalls on TUN activation = %d, want 1", closeCalls)
	}
	found := false
	for _, prefix := range captured {
		if prefix == customExclude {
			found = true
			break
		}
	}
	if !found {
		t.Errorf("captured excluded prefixes missing %s: %v", customExclude, captured)
	}

	if err := updateConfig(&UpdateParams{Tun: &tunSchema{Enable: true}}); err != nil {
		t.Fatalf("updateConfig(keep enabled): %v", err)
	}
	if closeCalls != 1 {
		t.Fatalf("closeCalls when TUN stays enabled = %d, want 1", closeCalls)
	}

	if err := updateConfig(&UpdateParams{Tun: &tunSchema{Enable: false}}); err != nil {
		t.Fatalf("updateConfig(disable after enable): %v", err)
	}
	if closeCalls != 1 {
		t.Fatalf("closeCalls when disabling TUN = %d, want 1", closeCalls)
	}

	checkTunStarted = func(bool) bool { return false }
	err := updateConfig(&UpdateParams{Tun: &tunSchema{Enable: true}})
	if !errors.Is(err, errTunStartFailed) {
		t.Fatalf("updateConfig(failed enable) error = %v, want %v", err, errTunStartFailed)
	}
	if closeCalls != 1 {
		t.Fatalf("closeCalls when TUN start fails = %d, want 1", closeCalls)
	}

	checkTunStarted = func(bool) bool { return true }
	listener.LastTunConf = LC.Tun{Enable: false}
	handleStartListener()
	t.Cleanup(func() { _ = handleStopListener() })
	if closeCalls != 2 {
		t.Fatalf("closeCalls on handleStartListener TUN activation = %d, want 2", closeCalls)
	}
}

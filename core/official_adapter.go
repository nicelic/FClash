package core

import (
	"cmp"
	"slices"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/profile/cachefile"
	"github.com/metacubex/mihomo/constant"
	cp "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/listener"
	listenerConfig "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/tunnel"
)

// allProxies builds the FlClash view from mihomo's public tables. Provider
// proxies are added only when their name is not already owned by the config
// table, matching mihomo's name resolution order.
func allProxies() map[string]constant.Proxy {
	proxies := make(map[string]constant.Proxy, len(tunnel.Proxies()))
	for name, proxy := range tunnel.Proxies() {
		if proxy != nil {
			proxies[name] = proxy
		}
	}
	for _, proxyProvider := range tunnel.Providers() {
		for _, proxy := range proxyProvider.Proxies() {
			if proxy == nil {
				continue
			}
			if _, exists := proxies[proxy.Name()]; !exists {
				proxies[proxy.Name()] = proxy
			}
		}
	}
	return proxies
}

func sortedProxyNames(proxies map[string]constant.Proxy) []string {
	names := make([]string, 0, len(proxies))
	for name := range proxies {
		names = append(names, name)
	}
	slices.SortFunc(names, cmp.Compare)
	return names
}

func proxyGroupNameList(proxies map[string]constant.Proxy) []string {
	names := proxyGroupNames(sortedProxyNames(proxies), func(name string) (constant.AdapterType, bool) {
		proxy, ok := proxies[name]
		if !ok || proxy == nil {
			return 0, false
		}
		return proxy.Type(), true
	})
	return names
}

func proxyProviders() map[string]cp.ProxyProvider {
	providers := make(map[string]cp.ProxyProvider, len(tunnel.Providers()))
	for name, proxyProvider := range tunnel.Providers() {
		providers[name] = proxyProvider
	}
	return providers
}

func ruleProviders() map[string]cp.RuleProvider {
	providers := make(map[string]cp.RuleProvider, len(tunnel.RuleProviders()))
	for name, ruleProvider := range tunnel.RuleProviders() {
		providers[name] = ruleProvider
	}
	return providers
}

func subscriptionInfo(name string) *provider.SubscriptionInfo {
	userinfo := cachefile.Cache().GetSubscriptionInfo(name)
	if userinfo == "" {
		return nil
	}
	return provider.NewSubscriptionInfo(userinfo)
}

func stopListeners() {
	listener.PatchInboundListeners(nil, tunnel.Tunnel, true)
	listener.ReCreateHTTP(0, tunnel.Tunnel)
	listener.ReCreateSocks(0, tunnel.Tunnel)
	listener.ReCreateRedir(0, tunnel.Tunnel)
	listener.ReCreateTProxy(0, tunnel.Tunnel)
	listener.ReCreateMixed(0, tunnel.Tunnel)
	listener.ReCreateShadowSocks("", tunnel.Tunnel)
	listener.ReCreateVmess("", tunnel.Tunnel)
	listener.ReCreateTuic(listenerConfig.TuicServer{}, tunnel.Tunnel)
	listener.ReCreateTun(listenerConfig.Tun{}, tunnel.Tunnel)
}

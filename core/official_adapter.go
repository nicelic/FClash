package core

import (
	"slices"

	"github.com/metacubex/mihomo/adapter/provider"
	"github.com/metacubex/mihomo/component/profile/cachefile"
	"github.com/metacubex/mihomo/constant"
	cp "github.com/metacubex/mihomo/constant/provider"
	"github.com/metacubex/mihomo/hub/route"
	"github.com/metacubex/mihomo/listener"
	listenerConfig "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/tunnel"
)

// allProxies builds the FlClash view from mihomo's public tables. Provider
// proxies are added only when their name is not already owned by the config
// table, matching mihomo's name resolution order.
func allProxies() map[string]constant.Proxy {
	baseProxies := tunnel.Proxies()
	providers := tunnel.Providers()
	providerLists := make([][]constant.Proxy, 0, len(providers))
	capacity := len(baseProxies)
	for _, proxyProvider := range providers {
		list := proxyProvider.Proxies()
		providerLists = append(providerLists, list)
		capacity += len(list)
	}
	proxies := make(map[string]constant.Proxy, capacity)
	for name, proxy := range baseProxies {
		if proxy != nil {
			proxies[name] = proxy
		}
	}
	for _, list := range providerLists {
		for _, proxy := range list {
			if proxy != nil {
				if _, exists := proxies[proxy.Name()]; !exists {
					proxies[proxy.Name()] = proxy
				}
			}
		}
	}
	return proxies
}

func proxyGroupNameList(
	proxies map[string]constant.Proxy,
	configuredNames []string,
) []string {
	names := proxyGroupNames(configuredNames, func(name string) (constant.AdapterType, bool) {
		proxy, ok := proxies[name]
		if !ok || proxy == nil {
			return 0, false
		}
		return proxy.Type(), true
	})
	seen := make(map[string]struct{}, len(names))
	for _, name := range names {
		seen[name] = struct{}{}
	}
	var extras []string
	for name, proxy := range proxies {
		if proxy == nil || !isProxyGroupType(proxy.Type()) {
			continue
		}
		if _, exists := seen[name]; exists {
			continue
		}
		extras = append(extras, name)
	}
	slices.Sort(extras)
	return append(names, extras...)
}

func proxyProviders() map[string]cp.ProxyProvider {
	source := tunnel.Providers()
	providers := make(map[string]cp.ProxyProvider, len(source))
	for name, proxyProvider := range source {
		providers[name] = proxyProvider
	}
	return providers
}

func ruleProviders() map[string]cp.RuleProvider {
	source := tunnel.RuleProviders()
	providers := make(map[string]cp.RuleProvider, len(source))
	for name, ruleProvider := range source {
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
	listener.PatchTunnel(nil, tunnel.Tunnel)
	listener.ReCreateHTTP(0, tunnel.Tunnel)
	listener.ReCreateSocks(0, tunnel.Tunnel)
	listener.ReCreateRedir(0, tunnel.Tunnel)
	listener.ReCreateTProxy(0, tunnel.Tunnel)
	listener.ReCreateMixed(0, tunnel.Tunnel)
	listener.ReCreateShadowSocks("", tunnel.Tunnel)
	listener.ReCreateVmess("", tunnel.Tunnel)
	listener.ReCreateTuic(listenerConfig.TuicServer{}, tunnel.Tunnel)
	listener.ReCreateTun(listenerConfig.Tun{}, tunnel.Tunnel)
	route.ReCreateServer(&route.Config{})
}

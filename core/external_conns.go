package core

import (
	"net/netip"

	LC "github.com/metacubex/mihomo/listener/config"
)

// Mirrors privateRouteAddress in lib/models/clash_config.dart plus ::1/128.
var defaultExcludedPrefixes = parsePrefixes([]string{
	"0.0.0.0/8",
	"10.0.0.0/8",
	"127.0.0.0/8",
	"169.254.0.0/16",
	"172.16.0.0/12",
	"192.168.0.0/16",
	"224.0.0.0/4",
	"255.255.255.255/32",
	"::1/128",
	"fc00::/7",
	"fe80::/10",
	"ff00::/8",
})

var closeExternalConnections = closeOSExternalConnections

func parsePrefixes(values []string) []netip.Prefix {
	prefixes := make([]netip.Prefix, 0, len(values))
	for _, value := range values {
		prefix, err := netip.ParsePrefix(value)
		if err == nil {
			prefixes = append(prefixes, prefix)
		}
	}
	return prefixes
}

func collectTunExcludedPrefixes(tun LC.Tun) []netip.Prefix {
	total := len(defaultExcludedPrefixes) + len(tun.RouteExcludeAddress) + len(tun.Inet4Address) + len(tun.Inet6Address)
	prefixes := make([]netip.Prefix, 0, total)
	prefixes = append(prefixes, defaultExcludedPrefixes...)
	prefixes = append(prefixes, tun.RouteExcludeAddress...)
	prefixes = append(prefixes, tun.Inet4Address...)
	prefixes = append(prefixes, tun.Inet6Address...)
	return prefixes
}

func shouldSkipExternalRemote(remote netip.Addr, excluded []netip.Prefix) bool {
	if !remote.IsValid() {
		return true
	}
	remote = remote.Unmap()
	if remote.IsUnspecified() ||
		remote.IsLoopback() ||
		remote.IsMulticast() ||
		remote.IsLinkLocalUnicast() ||
		remote.IsLinkLocalMulticast() ||
		remote.IsPrivate() {
		return true
	}
	for _, prefix := range excluded {
		if prefix.Contains(remote) {
			return true
		}
	}
	return false
}

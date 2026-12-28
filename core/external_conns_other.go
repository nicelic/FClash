//go:build !windows && !(linux && !android)

package core

import "net/netip"

func closeOSExternalConnections(excluded []netip.Prefix) {}

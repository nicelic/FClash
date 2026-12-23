package core

import (
	"io"
	"net"
	"testing"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

func TestTrafficUsesOfficialTotals(t *testing.T) {
	direct := outbound.NewDirectWithOption(outbound.DirectOption{Name: "直连"})
	reject := outbound.NewRejectWithOption(outbound.RejectOption{Name: "HK"})
	tunnel.UpdateProxies(map[string]constant.Proxy{
		"直连": adapter.NewProxy(direct),
		"HK": adapter.NewProxy(reject),
	}, nil)
	t.Cleanup(func() { tunnel.UpdateProxies(nil, nil) })

	for _, outboundProxy := range []constant.ProxyAdapter{direct, reject} {
		statistic.DefaultManager.ResetStatistic()
		local, remote := net.Pipe()
		go func() { _, _ = io.Copy(io.Discard, remote) }()
		tracker := statistic.NewTCPTracker(
			outbound.NewConn(local, outboundProxy),
			statistic.DefaultManager,
			&constant.Metadata{},
			nil,
			0,
			0,
			true,
		)
		if _, err := tracker.Write([]byte("hello")); err != nil {
			t.Fatalf("write through %s: %v", outboundProxy.Name(), err)
		}
		_ = tracker.Close()
		_ = remote.Close()

		up, down := statistic.DefaultManager.Total()
		if up+down != 5 {
			t.Errorf("%s: total %d; want 5", outboundProxy.Name(), up+down)
		}
	}
	statistic.DefaultManager.ResetStatistic()
}

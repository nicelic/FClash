package core

import (
	"encoding/json"
	"io"
	"net"
	"strings"
	"testing"
	"time"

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

type testTracker interface {
	statistic.Tracker
	io.Writer
}

func newTestTracker(t *testing.T, proxy constant.ProxyAdapter) (testTracker, net.Conn) {
	t.Helper()
	local, remote := net.Pipe()
	go func() { _, _ = io.Copy(io.Discard, remote) }()
	tracker := statistic.NewTCPTracker(
		outbound.NewConn(local, proxy),
		statistic.DefaultManager,
		&constant.Metadata{},
		nil,
		0,
		0,
		true,
	)
	t.Cleanup(func() {
		_ = tracker.Close()
		_ = remote.Close()
	})
	return tracker, remote
}

func TestConnectionDeltaHubLifecycle(t *testing.T) {
	direct := adapter.NewProxy(outbound.NewDirectWithOption(outbound.DirectOption{Name: "DIRECT"}))
	first, _ := newTestTracker(t, direct)
	first.Info().ProviderChain = constant.Chain{"p1"}
	second, _ := newTestTracker(t, direct)
	active := []statistic.Tracker{first, second}
	now := time.Unix(1000, 0)

	hub := newConnectionDeltaHub()
	hub.now = func() time.Time { return now }
	hub.iterate = func(fn func(statistic.Tracker) bool) {
		for _, tracker := range active {
			if !fn(tracker) {
				return
			}
		}
	}

	full := hub.snapshot(ConnectionsDeltaParams{SessionID: "s1", Full: true})
	if !full.Full || full.Epoch == 0 || full.Total != 2 || len(full.Added) != 2 {
		t.Fatalf("unexpected full snapshot: %+v", full)
	}
	rawFull, err := json.Marshal(full)
	if err != nil {
		t.Fatalf("marshal full snapshot: %v", err)
	}
	if strings.Contains(string(rawFull), "providerChains") {
		t.Fatalf("expected providerChains to be omitted, got %s", rawFull)
	}

	idle := hub.snapshot(ConnectionsDeltaParams{SessionID: "s1", Epoch: full.Epoch})
	if idle.Full || idle.Total != 2 || len(idle.Added) != 0 || len(idle.Updates) != 0 || len(idle.Closed) != 0 {
		t.Fatalf("unexpected idle delta: %+v", idle)
	}

	if _, err := first.Write([]byte("hello")); err != nil {
		t.Fatalf("write failed: %v", err)
	}
	third, _ := newTestTracker(t, direct)
	active = []statistic.Tracker{first, third}
	now = now.Add(1500 * time.Millisecond)

	diff := hub.snapshot(ConnectionsDeltaParams{SessionID: "s1", Epoch: full.Epoch})
	if diff.Full || diff.Total != 2 || len(diff.Added) != 1 || len(diff.Updates) != 1 || len(diff.Closed) != 1 {
		t.Fatalf("unexpected diff delta: %+v", diff)
	}
	if diff.ElapsedUs != 1500000 {
		t.Fatalf("elapsedUs = %d, want 1500000", diff.ElapsedUs)
	}
	if diff.Added[0].UUID.String() != third.ID() {
		t.Fatalf("added = %s, want %s", diff.Added[0].UUID.String(), third.ID())
	}
	if diff.Updates[0].ID != first.ID() || diff.Updates[0].Upload != 5 {
		t.Fatalf("unexpected counter update: %+v", diff.Updates[0])
	}
	if diff.Closed[0] != second.ID() {
		t.Fatalf("closed = %s, want %s", diff.Closed[0], second.ID())
	}

	stale := hub.snapshot(ConnectionsDeltaParams{SessionID: "s1", Epoch: full.Epoch + 99})
	if !stale.Full || stale.Epoch == full.Epoch || len(stale.Added) != 2 {
		t.Fatalf("expected full resync on stale epoch: %+v", stale)
	}

	hub.snapshot(ConnectionsDeltaParams{SessionID: "s1", Release: true})
	if len(hub.sessions) != 0 {
		t.Fatalf("expected session release, got %d sessions", len(hub.sessions))
	}

	for i := 0; i < maxConnectionDeltaSessions+2; i++ {
		now = now.Add(time.Second)
		hub.snapshot(ConnectionsDeltaParams{
			SessionID: string(rune('a' + i)),
			Full:      true,
		})
	}
	if len(hub.sessions) != maxConnectionDeltaSessions {
		t.Fatalf("sessions = %d, want %d", len(hub.sessions), maxConnectionDeltaSessions)
	}
	if _, ok := hub.sessions["a"]; ok {
		t.Fatal("expected oldest session to be evicted")
	}

	stateless := hub.snapshot(ConnectionsDeltaParams{})
	if !stateless.Full || stateless.Epoch != 0 || len(stateless.Added) != 2 {
		t.Fatalf("unexpected stateless snapshot: %+v", stateless)
	}
}

func TestConnectionDeltaHubExpiresIdleSessionsAndCompactsKnownMap(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	hub := newConnectionDeltaHub()
	hub.now = func() time.Time { return now }
	hub.iterate = func(func(statistic.Tracker) bool) {}

	hub.snapshot(ConnectionsDeltaParams{SessionID: "stale", Full: true})
	now = now.Add(connectionDeltaSessionTTL + time.Second)
	hub.snapshot(ConnectionsDeltaParams{SessionID: "fresh", Full: true})
	if _, ok := hub.sessions["stale"]; ok {
		t.Fatal("expected idle session past TTL to be evicted")
	}

	session := hub.sessions["fresh"]
	for i := 0; i < connectionDeltaShrinkMinLen; i++ {
		var key [16]byte
		key[0] = byte(i + 1)
		key[1] = byte((i + 1) >> 8)
		session.known[key] = connectionDeltaEntry{}
	}
	session.maybeShrinkKnown()
	clear(session.known)
	session.maybeShrinkKnown()
	if session.peakKnown != 0 {
		t.Fatalf("peakKnown = %d, want 0 after compaction", session.peakKnown)
	}
}

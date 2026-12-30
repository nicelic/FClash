package core

import (
	"sync"
	"time"

	"github.com/metacubex/mihomo/component/resolver"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

func handleGetTraffic() Traffic {
	up, down := statistic.DefaultManager.Now()
	return Traffic{Up: up, Down: down}
}

func handleGetTotalTraffic() Traffic {
	up, down := statistic.DefaultManager.Total()
	return Traffic{Up: up, Down: down}
}

func handleResetTraffic() {
	statistic.DefaultManager.ResetStatistic()
}

const (
	maxConnectionDeltaSessions  = 4
	connectionDeltaSessionTTL   = 60 * time.Second
	connectionDeltaShrinkMinLen = 256
)

type connectionDeltaEntry struct {
	id       string
	upload   int64
	download int64
	stamp    uint64
}

type connectionDeltaSession struct {
	epoch     uint64
	stamp     uint64
	peakKnown int
	lastUsed  time.Time
	known     map[[16]byte]connectionDeltaEntry
}

type connectionDeltaHub struct {
	mu         sync.Mutex
	nextEpoch  uint64
	sessionTTL time.Duration
	sessions   map[string]*connectionDeltaSession
	now        func() time.Time
	iterate    func(func(statistic.Tracker) bool)
}

func newConnectionDeltaHub() *connectionDeltaHub {
	seed := uint64(time.Now().UnixNano())
	if seed == 0 {
		seed = 1
	}
	return &connectionDeltaHub{
		nextEpoch:  seed,
		sessionTTL: connectionDeltaSessionTTL,
		sessions:   make(map[string]*connectionDeltaSession),
		now:        time.Now,
		iterate: func(fn func(statistic.Tracker) bool) {
			statistic.DefaultManager.Range(fn)
		},
	}
}

var defaultConnectionDeltaHub = newConnectionDeltaHub()

func (h *connectionDeltaHub) evictExpiredLocked(now time.Time, keepID string) {
	if h.sessionTTL <= 0 {
		return
	}
	for id, session := range h.sessions {
		if id != keepID && now.Sub(session.lastUsed) > h.sessionTTL {
			delete(h.sessions, id)
		}
	}
}

func (s *connectionDeltaSession) maybeShrinkKnown() {
	n := len(s.known)
	if n > s.peakKnown {
		s.peakKnown = n
		return
	}
	if s.peakKnown >= connectionDeltaShrinkMinLen && n*4 <= s.peakKnown {
		compacted := make(map[[16]byte]connectionDeltaEntry, n)
		for key, entry := range s.known {
			compacted[key] = entry
		}
		s.known = compacted
		s.peakKnown = n
	}
}

func (h *connectionDeltaHub) evictIfFullLocked(keepID string) {
	if _, exists := h.sessions[keepID]; exists || len(h.sessions) < maxConnectionDeltaSessions {
		return
	}
	var oldestID string
	var oldestTime time.Time
	for id, session := range h.sessions {
		if oldestID == "" || session.lastUsed.Before(oldestTime) {
			oldestID = id
			oldestTime = session.lastUsed
		}
	}
	if oldestID != "" {
		delete(h.sessions, oldestID)
	}
}

func (h *connectionDeltaHub) snapshot(params ConnectionsDeltaParams) *ConnectionsDelta {
	if params.Release {
		if params.SessionID != "" {
			h.mu.Lock()
			delete(h.sessions, params.SessionID)
			h.mu.Unlock()
		}
		return &ConnectionsDelta{}
	}
	if params.SessionID == "" {
		added := make([]CompactTrackerInfo, 0)
		h.iterate(func(tracker statistic.Tracker) bool {
			if info := tracker.Info(); info != nil {
				added = append(added, CompactTrackerInfo{TrackerInfo: info})
			}
			return true
		})
		return &ConnectionsDelta{
			Full:  true,
			Total: len(added),
			Added: added,
		}
	}

	now := h.now()
	h.mu.Lock()
	defer h.mu.Unlock()
	h.evictExpiredLocked(now, params.SessionID)

	session, exists := h.sessions[params.SessionID]
	full := !exists || params.Full || params.Epoch == 0 || params.Epoch != session.epoch
	if full {
		h.evictIfFullLocked(params.SessionID)
		h.nextEpoch++
		if h.nextEpoch == 0 {
			h.nextEpoch = 1
		}
		session = &connectionDeltaSession{
			epoch:    h.nextEpoch,
			lastUsed: now,
			known:    make(map[[16]byte]connectionDeltaEntry),
		}
		h.sessions[params.SessionID] = session
		added := make([]CompactTrackerInfo, 0)
		session.stamp++
		stamp := session.stamp
		total := 0
		h.iterate(func(tracker statistic.Tracker) bool {
			info := tracker.Info()
			if info == nil {
				return true
			}
			key := info.UUID
			id := key.String()
			up := info.UploadTotal.Load()
			down := info.DownloadTotal.Load()
			session.known[key] = connectionDeltaEntry{
				id:       id,
				upload:   up,
				download: down,
				stamp:    stamp,
			}
			added = append(added, CompactTrackerInfo{TrackerInfo: info})
			total++
			return true
		})
		return &ConnectionsDelta{
			Epoch: session.epoch,
			Full:  true,
			Total: total,
			Added: added,
		}
	}

	elapsedUs := now.Sub(session.lastUsed).Microseconds()
	if elapsedUs < 0 {
		elapsedUs = 0
	}
	session.lastUsed = now
	session.stamp++
	stamp := session.stamp
	total := 0
	var added []CompactTrackerInfo
	var updates []ConnectionCounterDelta
	h.iterate(func(tracker statistic.Tracker) bool {
		info := tracker.Info()
		if info == nil {
			return true
		}
		key := info.UUID
		up := info.UploadTotal.Load()
		down := info.DownloadTotal.Load()
		total++
		entry, known := session.known[key]
		if !known {
			session.known[key] = connectionDeltaEntry{
				id:       key.String(),
				upload:   up,
				download: down,
				stamp:    stamp,
			}
			added = append(added, CompactTrackerInfo{TrackerInfo: info})
			return true
		}
		entry.stamp = stamp
		if up != entry.upload || down != entry.download {
			entry.upload = up
			entry.download = down
			updates = append(updates, ConnectionCounterDelta{
				ID:       entry.id,
				Upload:   up,
				Download: down,
			})
		}
		session.known[key] = entry
		return true
	})
	var closed []string
	for key, entry := range session.known {
		if entry.stamp != stamp {
			closed = append(closed, entry.id)
			delete(session.known, key)
		}
	}
	session.maybeShrinkKnown()
	return &ConnectionsDelta{
		Epoch:     session.epoch,
		Full:      false,
		Total:     total,
		ElapsedUs: elapsedUs,
		Added:     added,
		Updates:   updates,
		Closed:    closed,
	}
}

func handleGetConnections() *statistic.Snapshot {
	return statistic.DefaultManager.Snapshot()
}

func handleGetConnectionsDelta(params ConnectionsDeltaParams) *ConnectionsDelta {
	return defaultConnectionDeltaHub.snapshot(params)
}

func handleGetConnectionCount() int {
	count := 0
	statistic.DefaultManager.Range(func(statistic.Tracker) bool {
		count++
		return true
	})
	return count
}

func handleCloseConnections() bool {
	statistic.DefaultManager.Range(func(c statistic.Tracker) bool {
		_ = c.Close()
		return true
	})
	return true
}

func handleResetConnections() bool {
	resolver.ResetConnection()
	return true
}

var resetNetworkOnModeChange = handleResetNetwork

// A connection that went out over a network the device has left hangs until
// TCP gives up on it, and so do the DNS clients' pooled connections.
func handleResetNetwork() {
	handleCloseConnections()
	resolver.ResetConnection()
}

func handleCloseConnection(connectionId string) bool {
	c := statistic.DefaultManager.Get(connectionId)
	if c == nil {
		return false
	}
	_ = c.Close()
	return true
}

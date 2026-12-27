package core

import (
	"fmt"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/metacubex/mihomo/common/observable"
	"github.com/metacubex/mihomo/log"
)

var debugStderr = os.Getenv("FLCLASH_CORE_DEBUG") != ""

func logError(format string, args ...any) {
	log.Errorln(format, args...)
	if debugStderr {
		fmt.Fprintf(os.Stderr, "[ERROR] "+format+"\n", args...)
	}
}

// mihomo emits to a subscriber under its own lock and blocks once the buffer
// is full, so the pump reads until the subscription is closed; one that stopped
// early would wedge every logger, the unsubscribe included.
type logPump struct {
	subscription observable.Subscription[log.Event]
	stopped      atomic.Bool
}

const (
	dialerLoopCooldown   = 3 * time.Second
	maxDialerLoopEntries = 64
)

var (
	dialerLoopMu   sync.Mutex
	dialerLoopLast = map[string]time.Time{}
)

func (pump *logPump) run() {
	for event := range pump.subscription {
		if pump.stopped.Load() || !hasEventListener() {
			continue
		}
		if isDnsLogCandidate(event.Payload) {
			if query, ok := parseDnsLog(event.Payload, time.Now()); ok {
				sendMessage(DnsMessage, query)
			}
		}
		emitDialerLoopFallback(event.Payload)
		if event.LogLevel < log.Level() {
			continue
		}
		sendMessage(LogMessage, event)
	}
}

func isLoopLogMessage(lower string) bool {
	return strings.Contains(lower, "reject loopback connection") ||
		strings.Contains(lower, "dialer loop") ||
		strings.Contains(lower, "proxy loop")
}

func hasLoopLogMessage(payload string) bool {
	if len(payload) < len("proxy loop") || !containsFoldASCII(payload, "loop") {
		return false
	}
	return containsFoldASCII(payload, "reject loopback connection") ||
		containsFoldASCII(payload, "dialer loop") ||
		containsFoldASCII(payload, "proxy loop")
}

func containsFoldASCII(s, lowerSubstr string) bool {
	n := len(lowerSubstr)
	if n == 0 {
		return true
	}
	if len(s) < n {
		return false
	}
	for i := 0; i <= len(s)-n; i++ {
		matched := true
		for j := 0; j < n; j++ {
			ch := s[i+j]
			if ch >= 'A' && ch <= 'Z' {
				ch += 'a' - 'A'
			}
			if ch != lowerSubstr[j] {
				matched = false
				break
			}
		}
		if matched {
			return true
		}
	}
	return false
}

func clearDialerLoopCache() {
	dialerLoopMu.Lock()
	clear(dialerLoopLast)
	dialerLoopMu.Unlock()
}

func emitDialerLoopFallback(payload string) {
	if !hasLoopLogMessage(payload) {
		return
	}
	trimmed := strings.TrimSpace(payload)
	now := time.Now()
	dialerLoopMu.Lock()
	for key, last := range dialerLoopLast {
		if now.Sub(last) >= dialerLoopCooldown {
			delete(dialerLoopLast, key)
		}
	}
	if last, exists := dialerLoopLast[trimmed]; exists && now.Sub(last) < dialerLoopCooldown {
		dialerLoopMu.Unlock()
		return
	}
	if len(dialerLoopLast) >= maxDialerLoopEntries {
		clear(dialerLoopLast)
	}
	dialerLoopLast[trimmed] = now
	dialerLoopMu.Unlock()
	sendMessage(DialerLoopMessage, trimmed)
}

func (pump *logPump) stop() {
	pump.stopped.Store(true)
	log.UnSubscribe(pump.subscription)
}

var (
	logMu     sync.Mutex
	activeLog *logPump
)

func handleStartLog() {
	logMu.Lock()
	defer logMu.Unlock()
	if activeLog != nil {
		activeLog.stop()
	}
	activeLog = &logPump{subscription: log.Subscribe()}
	go activeLog.run()
}

func handleStopLog() {
	logMu.Lock()
	defer logMu.Unlock()
	if activeLog != nil {
		activeLog.stop()
		activeLog = nil
	}
}

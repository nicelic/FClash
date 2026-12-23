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

var dialerLoopLast sync.Map

func (pump *logPump) run() {
	for event := range pump.subscription {
		if pump.stopped.Load() {
			continue
		}
		if query, ok := parseDnsLog(event.Payload, time.Now()); ok {
			sendMessage(DnsMessage, query)
		}
		emitDialerLoopFallback(event.Payload)
		if event.LogLevel < log.Level() {
			continue
		}
		sendMessage(LogMessage, event)
	}
}

func emitDialerLoopFallback(payload string) {
	trimmed := strings.TrimSpace(payload)
	lower := strings.ToLower(trimmed)
	if !strings.Contains(lower, "dialer loop") && !strings.Contains(lower, "proxy loop") {
		return
	}
	now := time.Now()
	if previous, loaded := dialerLoopLast.Load(trimmed); loaded && now.Sub(previous.(time.Time)) < 3*time.Second {
		return
	}
	dialerLoopLast.Store(trimmed, now)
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

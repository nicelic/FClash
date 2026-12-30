package core

import (
	"cmp"
	"encoding/json"
	"hash/fnv"
	"net/netip"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode/utf8"

	bolt "github.com/metacubex/bbolt"
	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

const (
	processEndpointsFileName    = "process_endpoints.json"
	processEndpointsSchemaVer   = 1
	processEndpointsFlushDelay  = 3 * time.Second
	processEndpointsBackupDelay = 5 * time.Minute
	processEndpointsDirtyLimit  = 512
	processEndpointsActiveMin   = 256
	// Each process/app retains up to 65535 IPs and 65535 domains (65535 * 2 total).
	processEndpointsMaxPerBucket = 65535
	processEndpointsMaxProcesses = 65535
	processEndpointsMaxPageChars = 512
	processEndpointsMaxQueryLen  = 256

	endpointSortCountDesc  = "countDesc"
	endpointSortCountAsc   = "countAsc"
	endpointSortRecentDesc = "recentDesc"
	endpointSortRecentAsc  = "recentAsc"
	endpointSortNameAsc    = "nameAsc"
	endpointSortNameDesc   = "nameDesc"

	endpointMatchProcessName = "processName"
)

type endpointCursor struct {
	key       string
	stamp     uint64
	hasIP     bool
	hasDomain bool
}

type endpointLiveSample struct {
	id  string
	key string
}

type endpointDiskTuple struct {
	Value    string
	Count    uint64
	LastSeen int64
}

func (e endpointDiskTuple) MarshalJSON() ([]byte, error) {
	return json.Marshal([3]any{e.Value, e.Count, e.LastSeen})
}

func (e *endpointDiskTuple) UnmarshalJSON(data []byte) error {
	var raw []json.RawMessage
	if err := json.Unmarshal(data, &raw); err != nil {
		return err
	}
	if len(raw) < 2 {
		return nil
	}
	if err := json.Unmarshal(raw[0], &e.Value); err != nil {
		return err
	}
	if err := json.Unmarshal(raw[1], &e.Count); err != nil {
		return err
	}
	if len(raw) >= 3 {
		if err := json.Unmarshal(raw[2], &e.LastSeen); err != nil {
			return err
		}
	}
	return nil
}

type processEndpointBucketDisk struct {
	IPs                []endpointDiskTuple `json:"i,omitempty"`
	Domains            []endpointDiskTuple `json:"d,omitempty"`
	IPLimitReached     bool                `json:"il,omitempty"`
	DomainLimitReached bool                `json:"dl,omitempty"`
}

type processEndpointsDisk struct {
	Version int                                  `json:"v"`
	Data    map[string]processEndpointBucketDisk `json:"p"`
}

type processEndpointsTracker struct {
	mu      sync.Mutex
	writeMu sync.Mutex

	loaded           bool
	path             string
	dbPath           string
	db               *bolt.DB
	hasCommittedData bool
	dirtyBatch       map[endpointDirtyKey]endpointDirtyDelta
	activeIDs        map[string]endpointCursor
	peakActiveIDs    int
	pollStamp        uint64
	epoch            uint64
	dirty            bool
	hasActive        atomic.Bool
	flushTimer       *time.Timer
	lastBackupPath   string
	lastBackupAt     time.Time

	osName      string
	maxPerKind  int
	maxProcess  int
	dirtyLimit  int
	flushDelay  time.Duration
	backupDelay time.Duration
	now         func() time.Time
	pathFn      func() string
	iterate     func(func(statistic.Tracker) bool)
}

func defaultProcessEndpointsPath() string {
	home := constant.Path.HomeDir()
	if home == "" {
		return ""
	}
	return filepath.Join(home, processEndpointsFileName)
}

func newProcessEndpointsTracker() *processEndpointsTracker {
	return &processEndpointsTracker{
		dirtyBatch:  make(map[endpointDirtyKey]endpointDirtyDelta),
		activeIDs:   make(map[string]endpointCursor),
		osName:      runtime.GOOS,
		maxPerKind:  processEndpointsMaxPerBucket,
		maxProcess:  processEndpointsMaxProcesses,
		dirtyLimit:  processEndpointsDirtyLimit,
		flushDelay:  processEndpointsFlushDelay,
		backupDelay: processEndpointsBackupDelay,
		now:         time.Now,
		pathFn:      defaultProcessEndpointsPath,
		iterate: func(fn func(statistic.Tracker) bool) {
			statistic.DefaultManager.Range(fn)
		},
	}
}

var defaultProcessEndpoints = newProcessEndpointsTracker()

func handleGetProcessEndpoints(params ProcessEndpointsRequest) ProcessEndpointsSnapshot {
	return defaultProcessEndpoints.snapshot(params)
}

func handleResetProcessEndpoints(params ResetProcessEndpointsParams) bool {
	defaultProcessEndpoints.reset(params)
	return true
}

func parseIPLiteral(raw string) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", false
	}
	unbracketed := trimmed
	if strings.HasPrefix(trimmed, "[") && strings.HasSuffix(trimmed, "]") {
		unbracketed = trimmed[1 : len(trimmed)-1]
	}
	if addr, err := netip.ParseAddr(unbracketed); err == nil {
		if !addr.IsValid() || addr.IsUnspecified() {
			return "", false
		}
		return addr.Unmap().String(), true
	}
	if addrPort, err := netip.ParseAddrPort(trimmed); err == nil {
		addr := addrPort.Addr()
		if !addr.IsValid() || addr.IsUnspecified() {
			return "", false
		}
		return addr.Unmap().String(), true
	}
	return "", false
}

func extractMetadataEndpoints(meta *constant.Metadata) (ip string, domain string) {
	if meta == nil || meta.Type == constant.INNER {
		return "", ""
	}
	if meta.DstIP.IsValid() && !meta.DstIP.IsUnspecified() {
		ip = meta.DstIP.Unmap().String()
	} else if parsed, ok := parseIPLiteral(meta.RemoteDst); ok {
		ip = parsed
	}

	rawHost := strings.TrimSpace(meta.Host)
	if rawHost == "" {
		rawHost = strings.TrimSpace(meta.SniffHost)
	}
	if rawHost != "" {
		if parsed, ok := parseIPLiteral(rawHost); ok {
			if ip == "" {
				ip = parsed
			}
		} else {
			normalized := strings.ToLower(strings.TrimSuffix(rawHost, "."))
			if normalized != "" {
				domain = normalized
			}
		}
	}
	return ip, domain
}

func endpointBasename(path string) string {
	normalized := strings.ReplaceAll(path, "\\", "/")
	idx := strings.LastIndexByte(normalized, '/')
	if idx == -1 || idx == len(normalized)-1 {
		return path
	}
	return normalized[idx+1:]
}

func normalizeEndpointTargetKey(key string, matchType string, isWindows bool) string {
	trimmed := strings.TrimSpace(key)
	if trimmed == "" {
		return ""
	}
	if matchType == endpointMatchProcessName {
		trimmed = endpointBasename(trimmed)
	}
	if isWindows {
		return strings.ToLower(trimmed)
	}
	return trimmed
}

func matchesEndpointProcessKey(
	candidateKey string,
	targetKey string,
	matchType string,
	isWindows bool,
) bool {
	if candidateKey == "" || targetKey == "" {
		return false
	}
	if matchType == endpointMatchProcessName {
		base := endpointBasename(candidateKey)
		if isWindows {
			base = strings.ToLower(base)
		}
		return base == targetKey
	}
	if isWindows {
		return strings.ToLower(candidateKey) == targetKey
	}
	return candidateKey == targetKey
}

func decodeProcessEndpointsDisk(raw []byte) (processEndpointsDisk, bool) {
	var disk processEndpointsDisk
	if err := json.Unmarshal(raw, &disk); err != nil {
		return disk, false
	}
	if disk.Version != processEndpointsSchemaVer {
		return disk, false
	}
	if disk.Data == nil {
		disk.Data = make(map[string]processEndpointBucketDisk)
	}
	return disk, true
}

func loadProcessEndpointsDiskFile(path string) (processEndpointsDisk, bool, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return processEndpointsDisk{}, false, err
	}
	disk, ok := decodeProcessEndpointsDisk(raw)
	return disk, ok, nil
}

func (t *processEndpointsTracker) nextRevSeed(nowMillis int64) uint64 {
	seed := uint64(nowMillis)
	if seed == 0 {
		seed = 1
	}
	return seed
}

func (t *processEndpointsTracker) effectiveLimit() int {
	if t.maxPerKind <= 0 {
		return processEndpointsMaxPerBucket
	}
	return t.maxPerKind
}

func (t *processEndpointsTracker) effectiveMaxProcesses() int {
	if t.maxProcess <= 0 {
		return processEndpointsMaxProcesses
	}
	return t.maxProcess
}

func (t *processEndpointsTracker) effectiveDirtyLimit() int {
	if t.dirtyLimit <= 0 {
		return processEndpointsDirtyLimit
	}
	return t.dirtyLimit
}

func (t *processEndpointsTracker) closeDBLocked() {
	if t.db != nil {
		_ = t.db.Close()
		t.db = nil
	}
	t.hasCommittedData = false
}

func (t *processEndpointsTracker) loadLocked(nowMillis int64) {
	statePath := t.pathFn()
	if t.loaded && t.path == statePath {
		return
	}
	t.closeDBLocked()
	t.loaded = true
	t.path = statePath
	t.dbPath = endpointDBPath(statePath)
	t.epoch = t.nextRevSeed(nowMillis)
	if t.dbPath == "" {
		return
	}
	_ = os.Remove(statePath + ".tmp")
	_ = os.Remove(statePath + ".bak.tmp")
	_ = os.Remove(t.dbPath + ".bak.tmp")

	db, existed, err := openEndpointDBWithRecovery(t.dbPath)
	if err != nil {
		logError("open process endpoints db failed: %v", err)
		return
	}
	t.db = db

	migrated := false
	_ = db.Update(func(tx *bolt.Tx) error {
		if savedEpoch := readEpochTx(tx); savedEpoch != 0 {
			t.epoch = savedEpoch
		} else {
			_ = setEpochTx(tx, t.epoch)
		}
		hasData := tx.Bucket(bucketProcMeta).Stats().KeyN > 0
		if !existed && !hasData {
			migrated = migrateLegacyJSONTx(tx, statePath, t.effectiveLimit(), t.effectiveMaxProcesses())
			hasData = tx.Bucket(bucketProcMeta).Stats().KeyN > 0
		}
		t.hasCommittedData = hasData
		return nil
	})
	if migrated {
		_ = os.Rename(statePath, statePath+".migrated")
	}
}

func (t *processEndpointsTracker) enqueueDirtyDeltaLocked(key string, kind byte, value string, nowMillis int64) {
	if value == "" {
		return
	}
	dk := endpointDirtyKey{processKey: key, kind: kind, value: value}
	entry := t.dirtyBatch[dk]
	entry.count++
	if nowMillis > entry.lastSeen {
		entry.lastSeen = nowMillis
	}
	t.dirtyBatch[dk] = entry
}

func (t *processEndpointsTracker) recordLocked(key string, ip string, domain string, nowMillis int64) {
	t.enqueueDirtyDeltaLocked(key, endpointKindIP, ip, nowMillis)
	t.enqueueDirtyDeltaLocked(key, endpointKindDomain, domain, nowMillis)
	t.markDirtyLocked()
}

func (t *processEndpointsTracker) cancelFlushTimerLocked() {
	if t.flushTimer != nil {
		t.flushTimer.Stop()
		t.flushTimer = nil
	}
}

// Fixed-window throttle so continuous traffic batches into one disk transaction.
func (t *processEndpointsTracker) markDirtyLocked() {
	if t.dirty {
		return
	}
	t.dirty = true
	t.flushTimer = time.AfterFunc(t.flushDelay, t.flushIfDirty)
}

func (t *processEndpointsTracker) maybeBackupLocked(now time.Time) {
	if t.db == nil || t.dbPath == "" || !t.hasCommittedData {
		return
	}
	if t.lastBackupPath == t.dbPath && !t.lastBackupAt.IsZero() && now.Sub(t.lastBackupAt) < t.backupDelay {
		return
	}
	bakPath := t.dbPath + ".bak"
	bakTmp := bakPath + ".tmp"
	err := t.db.View(func(tx *bolt.Tx) error {
		return tx.CopyFile(bakTmp, 0o600)
	})
	if err != nil {
		_ = os.Remove(bakTmp)
		logError("backup process endpoints db failed: %v", err)
		return
	}
	if err := os.Rename(bakTmp, bakPath); err != nil {
		_ = os.Remove(bakTmp)
		logError("rotate process endpoints backup failed: %v", err)
		return
	}
	t.lastBackupPath = t.dbPath
	t.lastBackupAt = now
}

func (t *processEndpointsTracker) flushBatchLocked(now time.Time) bool {
	if len(t.dirtyBatch) == 0 {
		t.dirty = false
		return true
	}
	if t.db == nil {
		t.loadLocked(now.UnixMilli())
		if t.db == nil {
			return false
		}
	}

	batch := t.dirtyBatch
	t.dirtyBatch = make(map[endpointDirtyKey]endpointDirtyDelta)
	t.dirty = false

	t.writeMu.Lock()
	defer t.writeMu.Unlock()

	t.maybeBackupLocked(now)

	type groupedUpdates struct {
		key     string
		updates []struct {
			kind  byte
			value string
			delta endpointDirtyDelta
		}
	}
	grouped := make(map[string]*groupedUpdates)
	for dk, delta := range batch {
		g := grouped[dk.processKey]
		if g == nil {
			g = &groupedUpdates{key: dk.processKey}
			grouped[dk.processKey] = g
		}
		g.updates = append(g.updates, struct {
			kind  byte
			value string
			delta endpointDirtyDelta
		}{kind: dk.kind, value: dk.value, delta: delta})
	}
	procKeys := make([]string, 0, len(grouped))
	for k := range grouped {
		procKeys = append(procKeys, k)
	}
	slices.Sort(procKeys)

	limit := t.effectiveLimit()
	maxProc := t.effectiveMaxProcesses()
	err := t.db.Update(func(tx *bolt.Tx) error {
		metaBucket := tx.Bucket(bucketProcMeta)
		for _, procKey := range procKeys {
			meta, err := getOrCreateProcMetaTx(tx, procKey, maxProc)
			if err != nil {
				return err
			}
			updates := grouped[procKey].updates
			slices.SortFunc(updates, func(a, b struct {
				kind  byte
				value string
				delta endpointDirtyDelta
			}) int {
				if c := cmp.Compare(a.delta.lastSeen, b.delta.lastSeen); c != 0 {
					return c
				}
				if c := cmp.Compare(b.delta.count, a.delta.count); c != 0 {
					return c
				}
				if c := cmp.Compare(a.kind, b.kind); c != 0 {
					return c
				}
				return cmp.Compare(a.value, b.value)
			})
			for _, u := range updates {
				if err := upsertEntryTx(tx, &meta, u.kind, u.value, u.delta.count, u.delta.lastSeen, limit); err != nil {
					return err
				}
				if u.delta.lastSeen > meta.lastSeenMillis {
					meta.lastSeenMillis = u.delta.lastSeen
				}
			}
			meta.rev++
			if err := metaBucket.Put(encodeUint64BE(meta.procID), encodeProcMeta(meta)); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		logError("flush process endpoints failed: %v", err)
		for dk, delta := range batch {
			existing := t.dirtyBatch[dk]
			existing.count += delta.count
			if delta.lastSeen > existing.lastSeen {
				existing.lastSeen = delta.lastSeen
			}
			t.dirtyBatch[dk] = existing
		}
		t.markDirtyLocked()
		return false
	}
	if !t.hasCommittedData {
		t.hasCommittedData = true
		t.lastBackupPath = t.dbPath
		t.lastBackupAt = now
	}
	scheduleReclaimOwnership()
	return true
}

func (t *processEndpointsTracker) pruneActiveLocked(stamp uint64) {
	for id, cur := range t.activeIDs {
		if cur.stamp != stamp {
			delete(t.activeIDs, id)
		}
	}
	n := len(t.activeIDs)
	if n > t.peakActiveIDs {
		t.peakActiveIDs = n
	} else if t.peakActiveIDs >= processEndpointsActiveMin && n*4 <= t.peakActiveIDs {
		compacted := make(map[string]endpointCursor, n)
		for id, cur := range t.activeIDs {
			compacted[id] = cur
		}
		t.activeIDs = compacted
		t.peakActiveIDs = n
	}
	t.hasActive.Store(n > 0)
}

func (t *processEndpointsTracker) poll(samples []processTrafficSample) {
	if len(samples) == 0 && !t.hasActive.Load() {
		return
	}
	now := t.now()
	nowMillis := now.UnixMilli()
	t.mu.Lock()
	t.loadLocked(nowMillis)
	t.pollStamp++
	stamp := t.pollStamp
	for i := range samples {
		sample := samples[i]
		info := sample.info
		if sample.id == "" || info == nil || info.Metadata == nil || info.Metadata.Type == constant.INNER {
			continue
		}
		cur, exists := t.activeIDs[sample.id]
		if exists && cur.hasIP && cur.hasDomain {
			cur.stamp = stamp
			t.activeIDs[sample.id] = cur
			continue
		}
		key := cur.key
		if key == "" {
			key = processTrafficKey(info.Metadata, t.osName)
			if key == "" {
				continue
			}
		}
		ip, domain := extractMetadataEndpoints(info.Metadata)
		recordIP := ""
		recordDomain := ""
		if !cur.hasIP && ip != "" {
			recordIP = ip
			cur.hasIP = true
		}
		if !cur.hasDomain && domain != "" {
			recordDomain = domain
			cur.hasDomain = true
		}
		cur.key = key
		cur.stamp = stamp
		t.activeIDs[sample.id] = cur
		t.hasActive.Store(true)
		if recordIP != "" || recordDomain != "" {
			t.recordLocked(key, recordIP, recordDomain, nowMillis)
		}
	}
	t.pruneActiveLocked(stamp)
	if len(t.dirtyBatch) >= t.effectiveDirtyLimit() {
		t.cancelFlushTimerLocked()
		t.flushBatchLocked(now)
	}
	t.mu.Unlock()
}

type endpointRecord struct {
	value    string
	count    uint64
	lastSeen int64
}

func normalizeEndpointSort(sort string) string {
	switch sort {
	case endpointSortCountAsc, endpointSortRecentDesc, endpointSortRecentAsc, endpointSortNameAsc, endpointSortNameDesc:
		return sort
	default:
		return endpointSortCountDesc
	}
}

func compareEndpointRecords(a, b endpointRecord, sortOrder string) int {
	switch sortOrder {
	case endpointSortCountAsc:
		if c := cmp.Compare(a.count, b.count); c != 0 {
			return c
		}
		if c := cmp.Compare(b.lastSeen, a.lastSeen); c != 0 {
			return c
		}
		return cmp.Compare(a.value, b.value)
	case endpointSortRecentDesc:
		if c := cmp.Compare(b.lastSeen, a.lastSeen); c != 0 {
			return c
		}
		if c := cmp.Compare(b.count, a.count); c != 0 {
			return c
		}
		return cmp.Compare(a.value, b.value)
	case endpointSortRecentAsc:
		if c := cmp.Compare(a.lastSeen, b.lastSeen); c != 0 {
			return c
		}
		if c := cmp.Compare(b.count, a.count); c != 0 {
			return c
		}
		return cmp.Compare(a.value, b.value)
	case endpointSortNameAsc:
		if c := cmp.Compare(a.value, b.value); c != 0 {
			return c
		}
		if c := cmp.Compare(b.count, a.count); c != 0 {
			return c
		}
		return cmp.Compare(b.lastSeen, a.lastSeen)
	case endpointSortNameDesc:
		if c := cmp.Compare(a.value, b.value); c != 0 {
			return c
		}
		if c := cmp.Compare(b.count, a.count); c != 0 {
			return c
		}
		return cmp.Compare(b.lastSeen, a.lastSeen)
	default:
		if c := cmp.Compare(b.count, a.count); c != 0 {
			return c
		}
		if c := cmp.Compare(b.lastSeen, a.lastSeen); c != 0 {
			return c
		}
		return cmp.Compare(a.value, b.value)
	}
}

func endpointRuneCells(r rune) int {
	if r >= 0x20 && r <= 0x7E {
		return 1
	}
	return 2
}

func clampLayoutMetrics(layout EndpointLayoutMetrics) EndpointLayoutMetrics {
	if layout.MaxCharsPerLine < 1 {
		layout.MaxCharsPerLine = 1
	} else if layout.MaxCharsPerLine > processEndpointsMaxPageChars {
		layout.MaxCharsPerLine = processEndpointsMaxPageChars
	}
	if layout.FirstLineHeight <= 0 {
		layout.FirstLineHeight = 16
	}
	if layout.LineAdvance <= 0 {
		layout.LineAdvance = layout.FirstLineHeight
	}
	if layout.BubbleVerticalChrome < 0 {
		layout.BubbleVerticalChrome = 0
	}
	if layout.ItemGap < 0 {
		layout.ItemGap = 0
	}
	if layout.BodyHeight <= 0 {
		layout.BodyHeight = layout.FirstLineHeight + layout.BubbleVerticalChrome
	}
	return layout
}

func countEndpointLines(value string, count uint64, maxChars int) int {
	if maxChars < 1 {
		maxChars = 1
	}
	suffixLen := 1 + len(strconv.FormatUint(count, 10))
	lines := 1
	cur := 0
	hasRune := false
	for _, r := range value {
		hasRune = true
		w := endpointRuneCells(r)
		if cur > 0 && cur+w > maxChars {
			lines++
			cur = w
		} else {
			cur += w
		}
	}
	if !hasRune {
		return 1
	}
	if cur+suffixLen > maxChars {
		lines++
	}
	return lines
}

// layoutEndpointLines splits value strictly by JetBrains Mono visual cell width
// and keeps the X<count> suffix intact as an unbreakable unit.
func layoutEndpointLines(value string, count uint64, maxChars int) ([]string, bool) {
	if maxChars < 1 {
		maxChars = 1
	}
	suffixLen := 1 + len(strconv.FormatUint(count, 10))
	var lines []string
	var buf strings.Builder
	cur := 0
	for _, r := range value {
		w := endpointRuneCells(r)
		if cur > 0 && cur+w > maxChars {
			lines = append(lines, buf.String())
			buf.Reset()
			cur = 0
		}
		buf.WriteRune(r)
		cur += w
	}
	if buf.Len() > 0 {
		lines = append(lines, buf.String())
	}
	if len(lines) == 0 {
		return []string{""}, true
	}
	return lines, cur+suffixLen > maxChars
}

func computeMatchedMetaRev(epoch uint64, procs []endpointProcMeta) uint64 {
	hasher := fnv.New64a()
	var buf [8]byte
	putUint64 := func(v uint64) {
		buf[0] = byte(v)
		buf[1] = byte(v >> 8)
		buf[2] = byte(v >> 16)
		buf[3] = byte(v >> 24)
		buf[4] = byte(v >> 32)
		buf[5] = byte(v >> 40)
		buf[6] = byte(v >> 48)
		buf[7] = byte(v >> 56)
		_, _ = hasher.Write(buf[:])
	}
	putUint64(epoch)
	for _, proc := range procs {
		_, _ = hasher.Write([]byte(proc.key))
		_, _ = hasher.Write([]byte{0})
		putUint64(proc.rev)
	}
	sum := hasher.Sum64()
	if sum == 0 {
		return 1
	}
	return sum
}

func truncateUTF8Bytes(value string, maxBytes int) string {
	if len(value) <= maxBytes {
		return value
	}
	cut := maxBytes
	for cut > 0 && !utf8.RuneStart(value[cut]) {
		cut--
	}
	return value[:cut]
}

func (t *processEndpointsTracker) snapshot(params ProcessEndpointsRequest) ProcessEndpointsSnapshot {
	targetKey := normalizeEndpointTargetKey(params.Key, params.MatchType, params.IsWindows)
	if targetKey == "" {
		return ProcessEndpointsSnapshot{
			Rev:        1,
			Page:       1,
			TotalPages: 1,
		}
	}
	query := truncateUTF8Bytes(strings.ToLower(strings.TrimSpace(params.Query)), processEndpointsMaxQueryLen)
	sortOrder := normalizeEndpointSort(params.Sort)
	layout := clampLayoutMetrics(params.Layout)
	requestedPage := params.Page
	if requestedPage < 1 {
		requestedPage = 1
	}

	now := t.now()
	t.mu.Lock()
	defer t.mu.Unlock()
	t.loadLocked(now.UnixMilli())
	if len(t.dirtyBatch) > 0 {
		t.cancelFlushTimerLocked()
		t.flushBatchLocked(now)
	}
	if t.db == nil {
		return ProcessEndpointsSnapshot{
			Rev:        max(uint64(1), t.epoch),
			Page:       1,
			TotalPages: 1,
		}
	}

	var result ProcessEndpointsSnapshot
	err := t.db.View(func(tx *bolt.Tx) error {
		metaBucket := tx.Bucket(bucketProcMeta)
		var matchedProcs []endpointProcMeta
		_ = metaBucket.ForEach(func(k, v []byte) error {
			m, ok := decodeProcMeta(k, v)
			if !ok {
				return nil
			}
			if matchesEndpointProcessKey(m.key, targetKey, params.MatchType, params.IsWindows) {
				matchedProcs = append(matchedProcs, m)
			}
			return nil
		})
		slices.SortFunc(matchedProcs, func(a, b endpointProcMeta) int {
			return cmp.Compare(a.key, b.key)
		})
		rev := computeMatchedMetaRev(t.epoch, matchedProcs)
		if params.SinceRev != 0 && params.SinceRev == rev {
			result = ProcessEndpointsSnapshot{
				Rev:       rev,
				Unchanged: true,
			}
			return nil
		}

		ipLimitReached := false
		domainLimitReached := false
		hasAnyData := false
		for _, proc := range matchedProcs {
			if proc.ipLimitReached {
				ipLimitReached = true
			}
			if proc.domainLimitReached {
				domainLimitReached = true
			}
			if proc.ipCount > 0 || proc.domainCount > 0 {
				hasAnyData = true
			}
		}

		ipRecords, ipPages, ipTotal := queryEndpointKindPageTx(tx, matchedProcs, endpointKindIP, sortOrder, query, layout, requestedPage)
		domRecords, domPages, domTotal := queryEndpointKindPageTx(tx, matchedProcs, endpointKindDomain, sortOrder, query, layout, requestedPage)

		totalPages := max(1, max(ipPages, domPages))
		page := requestedPage
		if page > totalPages {
			page = totalPages
			if ipPages < totalPages {
				ipRecords = nil
			}
			if domPages < totalPages {
				domRecords = nil
			}
		}

		result = ProcessEndpointsSnapshot{
			Rev:                rev,
			Page:               page,
			TotalPages:         totalPages,
			IPTotal:            ipTotal,
			DomainTotal:        domTotal,
			HasAnyData:         hasAnyData,
			IPLimitReached:     ipLimitReached,
			DomainLimitReached: domainLimitReached,
			IPs:                materializePageItems(ipRecords, layout.MaxCharsPerLine),
			Domains:            materializePageItems(domRecords, layout.MaxCharsPerLine),
		}
		return nil
	})
	if err != nil {
		logError("query process endpoints failed: %v", err)
		return ProcessEndpointsSnapshot{
			Rev:        max(uint64(1), t.epoch),
			Page:       1,
			TotalPages: 1,
		}
	}
	return result
}

func (t *processEndpointsTracker) flushIfDirty() {
	now := t.now()
	t.mu.Lock()
	t.flushTimer = nil
	if !t.dirty && len(t.dirtyBatch) == 0 {
		t.mu.Unlock()
		return
	}
	t.flushBatchLocked(now)
	t.mu.Unlock()
}

func (t *processEndpointsTracker) flushSync() {
	now := t.now()
	t.mu.Lock()
	t.cancelFlushTimerLocked()
	if !t.dirty && len(t.dirtyBatch) == 0 {
		t.mu.Unlock()
		return
	}
	t.flushBatchLocked(now)
	t.mu.Unlock()
}

func (t *processEndpointsTracker) reset(params ResetProcessEndpointsParams) {
	resetAll := params.All || strings.TrimSpace(params.Key) == ""
	targetKey := ""
	if !resetAll {
		targetKey = normalizeEndpointTargetKey(params.Key, params.MatchType, params.IsWindows)
	}
	var live []endpointLiveSample
	if t.iterate != nil {
		t.iterate(func(tracker statistic.Tracker) bool {
			info := tracker.Info()
			if info == nil || info.Metadata == nil || info.Metadata.Type == constant.INNER {
				return true
			}
			key := processTrafficKey(info.Metadata, t.osName)
			if key == "" {
				return true
			}
			if !resetAll && !matchesEndpointProcessKey(key, targetKey, params.MatchType, params.IsWindows) {
				return true
			}
			live = append(live, endpointLiveSample{id: tracker.ID(), key: key})
			return true
		})
	}
	now := t.now()
	t.mu.Lock()
	defer t.mu.Unlock()
	t.loadLocked(now.UnixMilli())
	t.cancelFlushTimerLocked()
	t.dirty = false

	if resetAll {
		t.dirtyBatch = make(map[endpointDirtyKey]endpointDirtyDelta)
		clear(t.activeIDs)
	} else {
		for dk := range t.dirtyBatch {
			if matchesEndpointProcessKey(dk.processKey, targetKey, params.MatchType, params.IsWindows) {
				delete(t.dirtyBatch, dk)
			}
		}
		for id, cur := range t.activeIDs {
			if matchesEndpointProcessKey(cur.key, targetKey, params.MatchType, params.IsWindows) {
				delete(t.activeIDs, id)
			}
		}
	}
	for _, item := range live {
		t.activeIDs[item.id] = endpointCursor{
			key:       item.key,
			stamp:     t.pollStamp,
			hasIP:     true,
			hasDomain: true,
		}
	}
	t.peakActiveIDs = len(t.activeIDs)
	t.hasActive.Store(len(t.activeIDs) > 0)
	t.epoch++
	if t.epoch == 0 {
		t.epoch = 1
	}

	if t.db == nil {
		return
	}
	t.writeMu.Lock()
	defer t.writeMu.Unlock()
	err := t.db.Update(func(tx *bolt.Tx) error {
		if resetAll {
			for _, name := range [][]byte{
				bucketProcByKey,
				bucketProcMeta,
				bucketEntries,
				bucketIdxCountDesc,
				bucketIdxCountAsc,
				bucketIdxRecentDesc,
				bucketIdxRecentAsc,
			} {
				if err := tx.DeleteBucket(name); err != nil && err != bolt.ErrBucketNotFound {
					return err
				}
				if _, err := tx.CreateBucket(name); err != nil {
					return err
				}
			}
		} else {
			metaBucket := tx.Bucket(bucketProcMeta)
			var victims []endpointProcMeta
			_ = metaBucket.ForEach(func(k, v []byte) error {
				m, ok := decodeProcMeta(k, v)
				if !ok {
					return nil
				}
				if matchesEndpointProcessKey(m.key, targetKey, params.MatchType, params.IsWindows) {
					victims = append(victims, m)
				}
				return nil
			})
			for _, victim := range victims {
				if err := deleteProcessTx(tx, victim); err != nil {
					return err
				}
			}
		}
		t.hasCommittedData = tx.Bucket(bucketProcMeta).Stats().KeyN > 0
		return setEpochTx(tx, t.epoch)
	})
	if err != nil {
		logError("reset process endpoints failed: %v", err)
	}
}

func (t *processEndpointsTracker) resetMemory() {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.cancelFlushTimerLocked()
	t.closeDBLocked()
	t.dirty = false
	t.loaded = false
	t.path = ""
	t.dbPath = ""
	t.epoch = 0
	t.pollStamp = 0
	t.peakActiveIDs = 0
	t.lastBackupPath = ""
	t.lastBackupAt = time.Time{}
	t.dirtyBatch = make(map[endpointDirtyKey]endpointDirtyDelta)
	t.activeIDs = make(map[string]endpointCursor)
	t.hasActive.Store(false)
}

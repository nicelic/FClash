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

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

const (
	processEndpointsFileName    = "process_endpoints.json"
	processEndpointsSchemaVer   = 1
	processEndpointsFlushDelay  = 30 * time.Second
	processEndpointsBackupDelay = 5 * time.Minute
	// Each process/app retains up to 65535 IPs and 65535 domains (65535 * 2 total).
	processEndpointsMaxPerBucket = 65535
	processEndpointsMaxProcesses = 2000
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

type endpointEntry struct {
	count    uint64
	lastSeen int64
}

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

type processEndpointBucket struct {
	ips                map[string]endpointEntry
	domains            map[string]endpointEntry
	ipLimitReached     bool
	domainLimitReached bool
	lastSeenMillis     int64
	rev                uint64
}

func newProcessEndpointBucket() *processEndpointBucket {
	return &processEndpointBucket{
		ips:     make(map[string]endpointEntry),
		domains: make(map[string]endpointEntry),
	}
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

	loaded         bool
	path           string
	byProcess      map[string]*processEndpointBucket
	activeIDs      map[string]endpointCursor
	pollStamp      uint64
	epoch          uint64
	dirty          bool
	hasActive      atomic.Bool
	flushTimer     *time.Timer
	lastBackupPath string
	lastBackupAt   time.Time

	osName      string
	maxPerKind  int
	maxProcess  int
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
		byProcess:   make(map[string]*processEndpointBucket),
		activeIDs:   make(map[string]endpointCursor),
		osName:      runtime.GOOS,
		maxPerKind:  processEndpointsMaxPerBucket,
		maxProcess:  processEndpointsMaxProcesses,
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

func hasProcessEndpointsDiskData(raw []byte) (bool, bool) {
	disk, ok := decodeProcessEndpointsDisk(raw)
	if !ok {
		return false, false
	}
	return true, len(disk.Data) > 0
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

func (t *processEndpointsTracker) loadLocked(nowMillis int64) {
	statePath := t.pathFn()
	if t.loaded && t.path == statePath {
		return
	}
	t.loaded = true
	t.path = statePath
	t.byProcess = make(map[string]*processEndpointBucket)
	t.epoch = t.nextRevSeed(nowMillis)
	if statePath == "" {
		return
	}
	_ = os.Remove(statePath + ".tmp")
	_ = os.Remove(statePath + ".bak.tmp")

	disk, ok, err := loadProcessEndpointsDiskFile(statePath)
	if err != nil || !ok {
		if err == nil && !ok {
			logError("process endpoints state corrupted; trying backup: %s", statePath)
		}
		bakDisk, bakOK, bakErr := loadProcessEndpointsDiskFile(statePath + ".bak")
		if bakErr == nil && bakOK {
			disk = bakDisk
			ok = true
		} else {
			return
		}
	}

	limit := t.effectiveLimit()
	for key, saved := range disk.Data {
		if key == "" {
			continue
		}
		bucket := newProcessEndpointBucket()
		bucket.ipLimitReached = saved.IPLimitReached
		bucket.domainLimitReached = saved.DomainLimitReached
		bucket.rev = 1
		for _, item := range saved.IPs {
			if item.Value == "" || item.Count == 0 {
				continue
			}
			t.upsertEntryLocked(bucket.ips, &bucket.ipLimitReached, item.Value, item.Count, item.LastSeen, limit)
			if item.LastSeen > bucket.lastSeenMillis {
				bucket.lastSeenMillis = item.LastSeen
			}
		}
		for _, item := range saved.Domains {
			if item.Value == "" || item.Count == 0 {
				continue
			}
			t.upsertEntryLocked(bucket.domains, &bucket.domainLimitReached, item.Value, item.Count, item.LastSeen, limit)
			if item.LastSeen > bucket.lastSeenMillis {
				bucket.lastSeenMillis = item.LastSeen
			}
		}
		if len(bucket.ips) >= limit {
			bucket.ipLimitReached = true
		}
		if len(bucket.domains) >= limit {
			bucket.domainLimitReached = true
		}
		if len(bucket.ips) == 0 && len(bucket.domains) == 0 && !bucket.ipLimitReached && !bucket.domainLimitReached {
			continue
		}
		t.byProcess[key] = bucket
	}
	t.evictOldestProcessesIfFullLocked(0)
}

func evictColdestEndpoint(bucket map[string]endpointEntry) {
	var victim string
	var victimEntry endpointEntry
	first := true
	for value, entry := range bucket {
		if first ||
			entry.count < victimEntry.count ||
			(entry.count == victimEntry.count && entry.lastSeen < victimEntry.lastSeen) ||
			(entry.count == victimEntry.count && entry.lastSeen == victimEntry.lastSeen && value < victim) {
			first = false
			victim = value
			victimEntry = entry
		}
	}
	if victim != "" {
		delete(bucket, victim)
	}
}

func (t *processEndpointsTracker) upsertEntryLocked(
	bucket map[string]endpointEntry,
	limitReached *bool,
	value string,
	count uint64,
	lastSeen int64,
	limit int,
) {
	if existing, ok := bucket[value]; ok {
		existing.count += count
		if lastSeen > existing.lastSeen {
			existing.lastSeen = lastSeen
		}
		bucket[value] = existing
		return
	}
	for len(bucket) >= limit {
		*limitReached = true
		evictColdestEndpoint(bucket)
	}
	bucket[value] = endpointEntry{count: count, lastSeen: lastSeen}
	if len(bucket) >= limit {
		*limitReached = true
	}
}

func (t *processEndpointsTracker) evictOldestProcessesIfFullLocked(reserve int) {
	maxProc := t.effectiveMaxProcesses()
	for len(t.byProcess)+reserve > maxProc {
		var victim string
		var oldest int64
		first := true
		for key, bucket := range t.byProcess {
			if first || bucket.lastSeenMillis < oldest || (bucket.lastSeenMillis == oldest && key < victim) {
				first = false
				victim = key
				oldest = bucket.lastSeenMillis
			}
		}
		if victim == "" {
			return
		}
		delete(t.byProcess, victim)
	}
}

func (t *processEndpointsTracker) recordLocked(key string, ip string, domain string, nowMillis int64) {
	bucket := t.byProcess[key]
	if bucket == nil {
		t.evictOldestProcessesIfFullLocked(1)
		bucket = newProcessEndpointBucket()
		t.byProcess[key] = bucket
	}
	limit := t.effectiveLimit()
	if ip != "" {
		t.upsertEntryLocked(bucket.ips, &bucket.ipLimitReached, ip, 1, nowMillis, limit)
	}
	if domain != "" {
		t.upsertEntryLocked(bucket.domains, &bucket.domainLimitReached, domain, 1, nowMillis, limit)
	}
	if nowMillis > bucket.lastSeenMillis {
		bucket.lastSeenMillis = nowMillis
	}
	bucket.rev++
	t.markDirtyLocked()
}

func (t *processEndpointsTracker) cancelFlushTimerLocked() {
	if t.flushTimer != nil {
		t.flushTimer.Stop()
		t.flushTimer = nil
	}
}

func (t *processEndpointsTracker) shouldSkipBackup(path string) bool {
	t.mu.Lock()
	elapsed := t.now().Sub(t.lastBackupAt)
	skip := t.lastBackupPath == path &&
		!t.lastBackupAt.IsZero() &&
		elapsed >= 0 &&
		elapsed < t.backupDelay
	t.mu.Unlock()
	return skip
}

func (t *processEndpointsTracker) recordBackupVerified(path string) {
	t.mu.Lock()
	t.lastBackupPath = path
	t.lastBackupAt = t.now()
	t.mu.Unlock()
}

// Fixed-window throttle so continuous traffic still flushes every 30s.
func (t *processEndpointsTracker) markDirtyLocked() {
	if t.dirty {
		return
	}
	t.dirty = true
	t.flushTimer = time.AfterFunc(t.flushDelay, t.flushIfDirty)
}

func (t *processEndpointsTracker) requeueDirty() {
	t.mu.Lock()
	t.markDirtyLocked()
	t.mu.Unlock()
}

func (t *processEndpointsTracker) pruneActiveLocked(stamp uint64) {
	for id, cur := range t.activeIDs {
		if cur.stamp != stamp {
			delete(t.activeIDs, id)
		}
	}
	t.hasActive.Store(len(t.activeIDs) > 0)
}

func (t *processEndpointsTracker) poll(samples []processTrafficSample) {
	if len(samples) == 0 && !t.hasActive.Load() {
		return
	}
	nowMillis := t.now().UnixMilli()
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
		if c := cmp.Compare(b.value, a.value); c != 0 {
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

func packEndpointPages(records []endpointRecord, layout EndpointLayoutMetrics) [][2]int {
	if len(records) == 0 {
		return nil
	}
	ranges := make([][2]int, 0, max(1, len(records)/12))
	start := 0
	used := 0.0
	for i := range records {
		rec := records[i]
		lineCount := countEndpointLines(rec.value, rec.count, layout.MaxCharsPerLine)
		h := layout.BubbleVerticalChrome + layout.FirstLineHeight + float64(lineCount-1)*layout.LineAdvance
		if i > start && used+layout.ItemGap+h > layout.BodyHeight {
			ranges = append(ranges, [2]int{start, i})
			start = i
			used = h
		} else {
			if i > start {
				used += layout.ItemGap
			}
			used += h
		}
	}
	ranges = append(ranges, [2]int{start, len(records)})
	return ranges
}

func buildEndpointPageItems(
	records []endpointRecord,
	ranges [][2]int,
	page int,
	maxChars int,
) []ProcessEndpointItem {
	idx := page - 1
	if idx < 0 || idx >= len(ranges) {
		return nil
	}
	span := ranges[idx]
	out := make([]ProcessEndpointItem, 0, span[1]-span[0])
	for _, rec := range records[span[0]:span[1]] {
		lines, suffixOnNewLine := layoutEndpointLines(rec.value, rec.count, maxChars)
		out = append(out, ProcessEndpointItem{
			Value:           rec.value,
			Count:           rec.count,
			LastSeenMillis:  rec.lastSeen,
			Lines:           lines,
			SuffixOnNewLine: suffixOnNewLine,
		})
	}
	return out
}

func (t *processEndpointsTracker) computeMatchedRevLocked(matchedKeys []string) uint64 {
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
	putUint64(t.epoch)
	for _, key := range matchedKeys {
		_, _ = hasher.Write([]byte(key))
		_, _ = hasher.Write([]byte{0})
		putUint64(t.byProcess[key].rev)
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

	nowMillis := t.now().UnixMilli()
	t.mu.Lock()
	t.loadLocked(nowMillis)
	var matchedKeys []string
	for key := range t.byProcess {
		if matchesEndpointProcessKey(key, targetKey, params.MatchType, params.IsWindows) {
			matchedKeys = append(matchedKeys, key)
		}
	}
	slices.Sort(matchedKeys)
	rev := t.computeMatchedRevLocked(matchedKeys)
	if params.SinceRev != 0 && params.SinceRev == rev {
		t.mu.Unlock()
		return ProcessEndpointsSnapshot{
			Rev:       rev,
			Unchanged: true,
		}
	}

	var ipMap map[string]endpointEntry
	var domainMap map[string]endpointEntry
	ipLimitReached := false
	domainLimitReached := false
	hasAnyData := false

	mergeMap := func(dst *map[string]endpointEntry, src map[string]endpointEntry) {
		if len(src) == 0 {
			return
		}
		if *dst == nil {
			*dst = make(map[string]endpointEntry, len(src))
		}
		for value, entry := range src {
			if existing, ok := (*dst)[value]; ok {
				existing.count += entry.count
				if entry.lastSeen > existing.lastSeen {
					existing.lastSeen = entry.lastSeen
				}
				(*dst)[value] = existing
			} else {
				(*dst)[value] = entry
			}
		}
	}

	for _, key := range matchedKeys {
		bucket := t.byProcess[key]
		if bucket.ipLimitReached {
			ipLimitReached = true
		}
		if bucket.domainLimitReached {
			domainLimitReached = true
		}
		if len(bucket.ips) > 0 || len(bucket.domains) > 0 {
			hasAnyData = true
		}
		mergeMap(&ipMap, bucket.ips)
		mergeMap(&domainMap, bucket.domains)
	}
	t.mu.Unlock()

	filterAndSort := func(src map[string]endpointEntry) []endpointRecord {
		if len(src) == 0 {
			return nil
		}
		out := make([]endpointRecord, 0, len(src))
		for value, entry := range src {
			if query != "" && !strings.Contains(value, query) {
				continue
			}
			out = append(out, endpointRecord{
				value:    value,
				count:    entry.count,
				lastSeen: entry.lastSeen,
			})
		}
		slices.SortFunc(out, func(a, b endpointRecord) int {
			return compareEndpointRecords(a, b, sortOrder)
		})
		return out
	}

	ips := filterAndSort(ipMap)
	domains := filterAndSort(domainMap)
	ipRanges := packEndpointPages(ips, layout)
	domainRanges := packEndpointPages(domains, layout)

	totalPages := max(1, max(len(ipRanges), len(domainRanges)))
	page := params.Page
	if page < 1 {
		page = 1
	} else if page > totalPages {
		page = totalPages
	}

	return ProcessEndpointsSnapshot{
		Rev:                rev,
		Page:               page,
		TotalPages:         totalPages,
		IPTotal:            len(ips),
		DomainTotal:        len(domains),
		HasAnyData:         hasAnyData,
		IPLimitReached:     ipLimitReached,
		DomainLimitReached: domainLimitReached,
		IPs:                buildEndpointPageItems(ips, ipRanges, page, layout.MaxCharsPerLine),
		Domains:            buildEndpointPageItems(domains, domainRanges, page, layout.MaxCharsPerLine),
	}
}

func (t *processEndpointsTracker) marshalLocked() (string, []byte) {
	if t.path == "" {
		return "", nil
	}
	data := make(map[string]processEndpointBucketDisk, len(t.byProcess))
	for key, bucket := range t.byProcess {
		if len(bucket.ips) == 0 && len(bucket.domains) == 0 && !bucket.ipLimitReached && !bucket.domainLimitReached {
			continue
		}
		diskBucket := processEndpointBucketDisk{
			IPLimitReached:     bucket.ipLimitReached,
			DomainLimitReached: bucket.domainLimitReached,
		}
		if len(bucket.ips) > 0 {
			diskBucket.IPs = make([]endpointDiskTuple, 0, len(bucket.ips))
			for value, entry := range bucket.ips {
				diskBucket.IPs = append(diskBucket.IPs, endpointDiskTuple{
					Value:    value,
					Count:    entry.count,
					LastSeen: entry.lastSeen,
				})
			}
		}
		if len(bucket.domains) > 0 {
			diskBucket.Domains = make([]endpointDiskTuple, 0, len(bucket.domains))
			for value, entry := range bucket.domains {
				diskBucket.Domains = append(diskBucket.Domains, endpointDiskTuple{
					Value:    value,
					Count:    entry.count,
					LastSeen: entry.lastSeen,
				})
			}
		}
		data[key] = diskBucket
	}
	payload, err := json.Marshal(processEndpointsDisk{
		Version: processEndpointsSchemaVer,
		Data:    data,
	})
	if err != nil {
		logError("encode process endpoints failed: %v", err)
		return "", nil
	}
	return t.path, payload
}

func (t *processEndpointsTracker) writeSnapshot(statePath string, data []byte) bool {
	if statePath == "" || len(data) == 0 {
		return true
	}
	t.writeMu.Lock()
	skipBackup := t.shouldSkipBackup(statePath)
	var err error
	if skipBackup {
		_, err = writeFileAtomicMode(statePath, data, false, t.backupDelay, hasProcessEndpointsDiskData)
	} else {
		var backupVerified bool
		backupVerified, err = writeFileAtomicMode(statePath, data, true, t.backupDelay, hasProcessEndpointsDiskData)
		if err == nil && backupVerified {
			t.recordBackupVerified(statePath)
		}
	}
	t.writeMu.Unlock()
	if err != nil {
		logError("save process endpoints failed: %v", err)
		return false
	}
	scheduleReclaimOwnership()
	return true
}

func (t *processEndpointsTracker) flushIfDirty() {
	t.mu.Lock()
	if !t.dirty {
		t.flushTimer = nil
		t.mu.Unlock()
		return
	}
	t.dirty = false
	t.flushTimer = nil
	statePath, data := t.marshalLocked()
	t.mu.Unlock()
	if !t.writeSnapshot(statePath, data) {
		t.requeueDirty()
	}
}

func (t *processEndpointsTracker) flushSync() {
	t.mu.Lock()
	t.cancelFlushTimerLocked()
	if !t.dirty {
		t.mu.Unlock()
		return
	}
	t.dirty = false
	statePath, data := t.marshalLocked()
	t.mu.Unlock()
	if !t.writeSnapshot(statePath, data) {
		t.requeueDirty()
	}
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
	nowMillis := t.now().UnixMilli()
	t.mu.Lock()
	t.loadLocked(nowMillis)
	t.cancelFlushTimerLocked()
	t.dirty = false
	if resetAll {
		clear(t.byProcess)
		clear(t.activeIDs)
	} else {
		for key := range t.byProcess {
			if matchesEndpointProcessKey(key, targetKey, params.MatchType, params.IsWindows) {
				delete(t.byProcess, key)
			}
		}
		for id, cur := range t.activeIDs {
			if matchesEndpointProcessKey(cur.key, targetKey, params.MatchType, params.IsWindows) {
				delete(t.activeIDs, id)
			}
		}
	}
	// Re-baseline live connections so the next poll counts only new connections after reset.
	for _, item := range live {
		t.activeIDs[item.id] = endpointCursor{
			key:       item.key,
			stamp:     t.pollStamp,
			hasIP:     true,
			hasDomain: true,
		}
	}
	t.hasActive.Store(len(t.activeIDs) > 0)
	t.epoch++
	if t.epoch == 0 {
		t.epoch = 1
	}
	statePath, data := t.marshalLocked()
	t.mu.Unlock()
	if !t.writeSnapshot(statePath, data) {
		t.requeueDirty()
	}
}

func (t *processEndpointsTracker) resetMemory() {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.cancelFlushTimerLocked()
	t.dirty = false
	t.loaded = false
	t.path = ""
	t.epoch = 0
	t.pollStamp = 0
	t.lastBackupPath = ""
	t.lastBackupAt = time.Time{}
	clear(t.byProcess)
	clear(t.activeIDs)
	t.hasActive.Store(false)
}

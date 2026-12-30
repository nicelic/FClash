package core

import (
	"bytes"
	"cmp"
	"container/heap"
	"encoding/binary"
	"errors"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	bolt "github.com/metacubex/bbolt"
)

const (
	endpointKindIP     byte = 1
	endpointKindDomain byte = 2

	endpointMetaHeaderSize = 33
	endpointMetaFlagIPLim  = 1 << 0
	endpointMetaFlagDomLim = 1 << 1
	endpointEntryValSize   = 16
	endpointDBSchemaVer    = uint32(1)
)

var (
	bucketSystem        = []byte("system")
	bucketProcByKey     = []byte("proc_by_key")
	bucketProcMeta      = []byte("proc_meta")
	bucketEntries       = []byte("entries")
	bucketIdxCountDesc  = []byte("idx_count_desc")
	bucketIdxCountAsc   = []byte("idx_count_asc")
	bucketIdxRecentDesc = []byte("idx_recent_desc")
	bucketIdxRecentAsc  = []byte("idx_recent_asc")

	allEndpointBuckets = [][]byte{
		bucketSystem,
		bucketProcByKey,
		bucketProcMeta,
		bucketEntries,
		bucketIdxCountDesc,
		bucketIdxCountAsc,
		bucketIdxRecentDesc,
		bucketIdxRecentAsc,
	}

	sysKeyVersion    = []byte("version")
	sysKeyEpoch      = []byte("epoch")
	sysKeyNextProcID = []byte("nextProcID")
)

type endpointProcMeta struct {
	procID             uint64
	key                string
	ipCount            uint32
	domainCount        uint32
	ipLimitReached     bool
	domainLimitReached bool
	lastSeenMillis     int64
	rev                uint64
}

type endpointDirtyKey struct {
	processKey string
	kind       byte
	value      string
}

type endpointDirtyDelta struct {
	count    uint64
	lastSeen int64
}

func endpointDBPath(statePath string) string {
	if statePath == "" {
		return ""
	}
	if strings.HasSuffix(strings.ToLower(statePath), ".json") {
		return statePath[:len(statePath)-len(".json")] + ".bolt"
	}
	return statePath + ".bolt"
}

func encodeUint64BE(v uint64) []byte {
	var b [8]byte
	binary.BigEndian.PutUint64(b[:], v)
	return b[:]
}

func encodeEndpointPrefix(procID uint64, kind byte) [9]byte {
	var p [9]byte
	binary.BigEndian.PutUint64(p[:8], procID)
	p[8] = kind
	return p
}

func encodeEntryKey(procID uint64, kind byte, value string) []byte {
	key := make([]byte, 9+len(value))
	binary.BigEndian.PutUint64(key[:8], procID)
	key[8] = kind
	copy(key[9:], value)
	return key
}

func encodeScoreIndexKey(procID uint64, kind byte, primary uint64, secondary uint64, value string) []byte {
	key := make([]byte, 25+len(value))
	binary.BigEndian.PutUint64(key[:8], procID)
	key[8] = kind
	binary.BigEndian.PutUint64(key[9:17], primary)
	binary.BigEndian.PutUint64(key[17:25], secondary)
	copy(key[25:], value)
	return key
}

func encodeEntryValue(count uint64, lastSeen int64) [endpointEntryValSize]byte {
	var v [endpointEntryValSize]byte
	binary.BigEndian.PutUint64(v[:8], count)
	binary.BigEndian.PutUint64(v[8:16], clampNonNegative(lastSeen))
	return v
}

func decodeEntryValue(raw []byte) (uint64, int64, bool) {
	if len(raw) != endpointEntryValSize {
		return 0, 0, false
	}
	return binary.BigEndian.Uint64(raw[:8]), int64(binary.BigEndian.Uint64(raw[8:16])), true
}

func clampNonNegative(v int64) uint64 {
	if v < 0 {
		return 0
	}
	return uint64(v)
}

func encodeProcMeta(meta endpointProcMeta) []byte {
	buf := make([]byte, endpointMetaHeaderSize+len(meta.key))
	binary.BigEndian.PutUint32(buf[0:4], meta.ipCount)
	binary.BigEndian.PutUint32(buf[4:8], meta.domainCount)
	var flags byte
	if meta.ipLimitReached {
		flags |= endpointMetaFlagIPLim
	}
	if meta.domainLimitReached {
		flags |= endpointMetaFlagDomLim
	}
	buf[8] = flags
	binary.BigEndian.PutUint64(buf[9:17], clampNonNegative(meta.lastSeenMillis))
	binary.BigEndian.PutUint64(buf[17:25], meta.rev)
	binary.BigEndian.PutUint32(buf[25:29], uint32(len(meta.key)))
	binary.BigEndian.PutUint32(buf[29:33], endpointDBSchemaVer)
	copy(buf[endpointMetaHeaderSize:], meta.key)
	return buf
}

func decodeProcMeta(idKey []byte, raw []byte) (endpointProcMeta, bool) {
	if len(idKey) != 8 || len(raw) < endpointMetaHeaderSize {
		return endpointProcMeta{}, false
	}
	keyLen := int(binary.BigEndian.Uint32(raw[25:29]))
	if endpointMetaHeaderSize+keyLen > len(raw) {
		return endpointProcMeta{}, false
	}
	flags := raw[8]
	return endpointProcMeta{
		procID:             binary.BigEndian.Uint64(idKey),
		key:                string(raw[endpointMetaHeaderSize : endpointMetaHeaderSize+keyLen]),
		ipCount:            binary.BigEndian.Uint32(raw[0:4]),
		domainCount:        binary.BigEndian.Uint32(raw[4:8]),
		ipLimitReached:     flags&endpointMetaFlagIPLim != 0,
		domainLimitReached: flags&endpointMetaFlagDomLim != 0,
		lastSeenMillis:     int64(binary.BigEndian.Uint64(raw[9:17])),
		rev:                binary.BigEndian.Uint64(raw[17:25]),
	}, true
}

func (m *endpointProcMeta) countPtr(kind byte) *uint32 {
	if kind == endpointKindIP {
		return &m.ipCount
	}
	return &m.domainCount
}

func (m *endpointProcMeta) limitPtr(kind byte) *bool {
	if kind == endpointKindIP {
		return &m.ipLimitReached
	}
	return &m.domainLimitReached
}

func boltOpenOptions() *bolt.Options {
	return &bolt.Options{
		Timeout:      time.Second,
		FreelistType: bolt.FreelistMapType,
		NoStatistics: true,
		NoGrowSync:   true,
	}
}

func openVerifiedEndpointDB(dbPath string) (*bolt.DB, error) {
	if err := os.MkdirAll(filepath.Dir(dbPath), 0o700); err != nil {
		return nil, err
	}
	db, err := bolt.Open(dbPath, 0o600, boltOpenOptions())
	if err != nil {
		return nil, err
	}
	err = db.Update(func(tx *bolt.Tx) error {
		for _, name := range allEndpointBuckets {
			if _, bErr := tx.CreateBucketIfNotExists(name); bErr != nil {
				return bErr
			}
		}
		sys := tx.Bucket(bucketSystem)
		if ver := sys.Get(sysKeyVersion); len(ver) == 4 {
			if binary.BigEndian.Uint32(ver) != endpointDBSchemaVer {
				return errors.New("unsupported process endpoints db schema version")
			}
		} else {
			var vb [4]byte
			binary.BigEndian.PutUint32(vb[:], endpointDBSchemaVer)
			if pErr := sys.Put(sysKeyVersion, vb[:]); pErr != nil {
				return pErr
			}
		}
		return nil
	})
	if err != nil {
		_ = db.Close()
		return nil, err
	}
	return db, nil
}

func copyFileAtomic(src string, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	tmp := dst + ".recover.tmp"
	out, err := os.OpenFile(tmp, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		_ = out.Close()
		_ = os.Remove(tmp)
		return err
	}
	if err := out.Close(); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	if err := os.Rename(tmp, dst); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func openEndpointDBWithRecovery(dbPath string) (*bolt.DB, bool, error) {
	_, statErr := os.Stat(dbPath)
	existed := statErr == nil
	db, err := openVerifiedEndpointDB(dbPath)
	if err == nil {
		return db, existed, nil
	}
	bakPath := dbPath + ".bak"
	if _, bakErr := os.Stat(bakPath); bakErr != nil {
		return nil, false, err
	}
	logError("process endpoints db corrupted; recovering backup: %s (%v)", dbPath, err)
	if copyErr := copyFileAtomic(bakPath, dbPath); copyErr != nil {
		return nil, false, copyErr
	}
	db, err = openVerifiedEndpointDB(dbPath)
	if err != nil {
		return nil, false, err
	}
	return db, true, nil
}

func writeEntryIndexesTx(tx *bolt.Tx, procID uint64, kind byte, value string, count uint64, lastSeen int64) error {
	ls := clampNonNegative(lastSeen)
	invCount := ^count
	invLS := ^ls
	if err := tx.Bucket(bucketIdxCountDesc).Put(encodeScoreIndexKey(procID, kind, invCount, invLS, value), nil); err != nil {
		return err
	}
	if err := tx.Bucket(bucketIdxCountAsc).Put(encodeScoreIndexKey(procID, kind, count, invLS, value), nil); err != nil {
		return err
	}
	if err := tx.Bucket(bucketIdxRecentDesc).Put(encodeScoreIndexKey(procID, kind, invLS, invCount, value), nil); err != nil {
		return err
	}
	return tx.Bucket(bucketIdxRecentAsc).Put(encodeScoreIndexKey(procID, kind, ls, invCount, value), nil)
}

func deleteEntryIndexesTx(tx *bolt.Tx, procID uint64, kind byte, value string, count uint64, lastSeen int64) error {
	ls := clampNonNegative(lastSeen)
	invCount := ^count
	invLS := ^ls
	if err := tx.Bucket(bucketIdxCountDesc).Delete(encodeScoreIndexKey(procID, kind, invCount, invLS, value)); err != nil {
		return err
	}
	if err := tx.Bucket(bucketIdxCountAsc).Delete(encodeScoreIndexKey(procID, kind, count, invLS, value)); err != nil {
		return err
	}
	if err := tx.Bucket(bucketIdxRecentDesc).Delete(encodeScoreIndexKey(procID, kind, invLS, invCount, value)); err != nil {
		return err
	}
	return tx.Bucket(bucketIdxRecentAsc).Delete(encodeScoreIndexKey(procID, kind, ls, invCount, value))
}

func deletePrefixTx(b *bolt.Bucket, prefix []byte) error {
	c := b.Cursor()
	for k, _ := c.Seek(prefix); k != nil && bytes.HasPrefix(k, prefix); k, _ = c.Next() {
		if err := c.Delete(); err != nil {
			return err
		}
	}
	return nil
}

func deleteProcessTx(tx *bolt.Tx, meta endpointProcMeta) error {
	for _, kind := range []byte{endpointKindIP, endpointKindDomain} {
		prefix := encodeEndpointPrefix(meta.procID, kind)
		for _, b := range [][]byte{
			bucketEntries,
			bucketIdxCountDesc,
			bucketIdxCountAsc,
			bucketIdxRecentDesc,
			bucketIdxRecentAsc,
		} {
			if err := deletePrefixTx(tx.Bucket(b), prefix[:]); err != nil {
				return err
			}
		}
	}
	if err := tx.Bucket(bucketProcMeta).Delete(encodeUint64BE(meta.procID)); err != nil {
		return err
	}
	return tx.Bucket(bucketProcByKey).Delete([]byte(meta.key))
}

func evictOldestProcessesTx(tx *bolt.Tx, maxProcesses int, reserve int) error {
	metaBucket := tx.Bucket(bucketProcMeta)
	total := metaBucket.Stats().KeyN
	for total+reserve > maxProcesses {
		var victim endpointProcMeta
		found := false
		err := metaBucket.ForEach(func(k, v []byte) error {
			m, ok := decodeProcMeta(k, v)
			if !ok {
				return nil
			}
			if !found || m.lastSeenMillis < victim.lastSeenMillis || (m.lastSeenMillis == victim.lastSeenMillis && m.key < victim.key) {
				found = true
				victim = m
			}
			return nil
		})
		if err != nil {
			return err
		}
		if !found {
			return nil
		}
		if err := deleteProcessTx(tx, victim); err != nil {
			return err
		}
		total--
	}
	return nil
}

func evictColdestEntryTx(tx *bolt.Tx, procID uint64, kind byte) error {
	prefix := encodeEndpointPrefix(procID, kind)
	idx := tx.Bucket(bucketIdxCountAsc)
	c := idx.Cursor()
	k, _ := c.Seek(prefix[:])
	if k == nil || !bytes.HasPrefix(k, prefix[:]) || len(k) < 25 {
		return nil
	}
	minCount := binary.BigEndian.Uint64(k[9:17])

	var upper [17]byte
	copy(upper[:9], prefix[:])
	hasUpper := minCount < ^uint64(0)
	if hasUpper {
		binary.BigEndian.PutUint64(upper[9:17], minCount+1)
		k, _ = c.Seek(upper[:])
		if k == nil {
			k, _ = c.Last()
		} else {
			k, _ = c.Prev()
		}
	} else {
		k, _ = c.Last()
	}

	// idx_count_asc sorts equal-count ties by ^lastSeen, so the last key of the
	// minCount run holds the oldest lastSeen; walk backward only across ties.
	var victimVal string
	var victimLS uint64
	found := false
	for k != nil && bytes.HasPrefix(k, prefix[:]) && len(k) >= 25 {
		count := binary.BigEndian.Uint64(k[9:17])
		if count != minCount {
			break
		}
		ls := ^binary.BigEndian.Uint64(k[17:25])
		val := string(k[25:])
		if found && ls > victimLS {
			break
		}
		if !found || ls < victimLS || val < victimVal {
			found = true
			victimLS = ls
			victimVal = val
		}
		k, _ = c.Prev()
	}
	if !found {
		return nil
	}
	if err := tx.Bucket(bucketEntries).Delete(encodeEntryKey(procID, kind, victimVal)); err != nil {
		return err
	}
	return deleteEntryIndexesTx(tx, procID, kind, victimVal, minCount, int64(victimLS))
}

func upsertEntryTx(
	tx *bolt.Tx,
	meta *endpointProcMeta,
	kind byte,
	value string,
	deltaCount uint64,
	lastSeen int64,
	limit int,
) error {
	if value == "" || deltaCount == 0 {
		return nil
	}
	entries := tx.Bucket(bucketEntries)
	entryKey := encodeEntryKey(meta.procID, kind, value)
	if raw := entries.Get(entryKey); raw != nil {
		if oldCount, oldLS, ok := decodeEntryValue(raw); ok {
			if err := deleteEntryIndexesTx(tx, meta.procID, kind, value, oldCount, oldLS); err != nil {
				return err
			}
			newCount := oldCount + deltaCount
			newLS := oldLS
			if lastSeen > newLS {
				newLS = lastSeen
			}
			valBytes := encodeEntryValue(newCount, newLS)
			if err := entries.Put(entryKey, valBytes[:]); err != nil {
				return err
			}
			return writeEntryIndexesTx(tx, meta.procID, kind, value, newCount, newLS)
		}
	}

	countPtr := meta.countPtr(kind)
	limitPtr := meta.limitPtr(kind)
	for int(*countPtr) >= limit {
		*limitPtr = true
		if err := evictColdestEntryTx(tx, meta.procID, kind); err != nil {
			return err
		}
		if *countPtr > 0 {
			*countPtr--
		}
	}
	valBytes := encodeEntryValue(deltaCount, lastSeen)
	if err := entries.Put(entryKey, valBytes[:]); err != nil {
		return err
	}
	if err := writeEntryIndexesTx(tx, meta.procID, kind, value, deltaCount, lastSeen); err != nil {
		return err
	}
	*countPtr++
	if int(*countPtr) >= limit {
		*limitPtr = true
	}
	return nil
}

func nextProcIDTx(tx *bolt.Tx) (uint64, error) {
	sys := tx.Bucket(bucketSystem)
	var id uint64
	if raw := sys.Get(sysKeyNextProcID); len(raw) == 8 {
		id = binary.BigEndian.Uint64(raw)
	}
	id++
	if err := sys.Put(sysKeyNextProcID, encodeUint64BE(id)); err != nil {
		return 0, err
	}
	return id, nil
}

func getOrCreateProcMetaTx(tx *bolt.Tx, key string, maxProcesses int) (endpointProcMeta, error) {
	byKey := tx.Bucket(bucketProcByKey)
	metaBucket := tx.Bucket(bucketProcMeta)
	if idRaw := byKey.Get([]byte(key)); len(idRaw) == 8 {
		if metaRaw := metaBucket.Get(idRaw); metaRaw != nil {
			if m, ok := decodeProcMeta(idRaw, metaRaw); ok {
				return m, nil
			}
		}
	}
	if err := evictOldestProcessesTx(tx, maxProcesses, 1); err != nil {
		return endpointProcMeta{}, err
	}
	procID, err := nextProcIDTx(tx)
	if err != nil {
		return endpointProcMeta{}, err
	}
	meta := endpointProcMeta{procID: procID, key: key}
	idBytes := encodeUint64BE(procID)
	if err := byKey.Put([]byte(key), idBytes); err != nil {
		return endpointProcMeta{}, err
	}
	if err := metaBucket.Put(idBytes, encodeProcMeta(meta)); err != nil {
		return endpointProcMeta{}, err
	}
	return meta, nil
}

func setEpochTx(tx *bolt.Tx, epoch uint64) error {
	return tx.Bucket(bucketSystem).Put(sysKeyEpoch, encodeUint64BE(epoch))
}

func readEpochTx(tx *bolt.Tx) uint64 {
	if raw := tx.Bucket(bucketSystem).Get(sysKeyEpoch); len(raw) == 8 {
		return binary.BigEndian.Uint64(raw)
	}
	return 0
}

func sortIndexBucket(tx *bolt.Tx, sortOrder string) (*bolt.Bucket, bool, bool) {
	switch sortOrder {
	case endpointSortCountAsc:
		return tx.Bucket(bucketIdxCountAsc), false, true
	case endpointSortRecentDesc:
		return tx.Bucket(bucketIdxRecentDesc), false, true
	case endpointSortRecentAsc:
		return tx.Bucket(bucketIdxRecentAsc), false, true
	case endpointSortNameAsc:
		return tx.Bucket(bucketEntries), false, false
	case endpointSortNameDesc:
		return tx.Bucket(bucketEntries), true, false
	default:
		return tx.Bucket(bucketIdxCountDesc), false, true
	}
}

func decodeCursorRecord(k, v []byte, sortOrder string, isScoreIndex bool) (endpointRecord, bool) {
	if !isScoreIndex {
		if len(k) < 9 {
			return endpointRecord{}, false
		}
		count, lastSeen, ok := decodeEntryValue(v)
		if !ok {
			return endpointRecord{}, false
		}
		return endpointRecord{value: string(k[9:]), count: count, lastSeen: lastSeen}, true
	}
	if len(k) < 25 {
		return endpointRecord{}, false
	}
	p1 := binary.BigEndian.Uint64(k[9:17])
	p2 := binary.BigEndian.Uint64(k[17:25])
	var count uint64
	var lastSeen int64
	switch sortOrder {
	case endpointSortCountAsc:
		count, lastSeen = p1, int64(^p2)
	case endpointSortRecentDesc:
		lastSeen, count = int64(^p1), ^p2
	case endpointSortRecentAsc:
		lastSeen, count = int64(p1), ^p2
	default:
		count, lastSeen = ^p1, int64(^p2)
	}
	return endpointRecord{value: string(k[25:]), count: count, lastSeen: lastSeen}, true
}

type endpointCursorIter struct {
	prefix       [9]byte
	cursor       *bolt.Cursor
	sortOrder    string
	reverse      bool
	isScoreIndex bool
	started      bool
}

func newEndpointCursorIter(tx *bolt.Tx, procID uint64, kind byte, sortOrder string) *endpointCursorIter {
	b, reverse, isScore := sortIndexBucket(tx, sortOrder)
	return &endpointCursorIter{
		prefix:       encodeEndpointPrefix(procID, kind),
		cursor:       b.Cursor(),
		sortOrder:    sortOrder,
		reverse:      reverse,
		isScoreIndex: isScore,
	}
}

func (it *endpointCursorIter) next() (endpointRecord, bool) {
	var k, v []byte
	if !it.started {
		it.started = true
		if !it.reverse {
			k, v = it.cursor.Seek(it.prefix[:])
		} else {
			var upper [9]byte
			copy(upper[:], it.prefix[:])
			if upper[8] < 0xFF {
				upper[8]++
				k, v = it.cursor.Seek(upper[:])
				if k == nil {
					k, v = it.cursor.Last()
				} else {
					k, v = it.cursor.Prev()
				}
			} else {
				k, v = it.cursor.Last()
			}
		}
	} else if !it.reverse {
		k, v = it.cursor.Next()
	} else {
		k, v = it.cursor.Prev()
	}
	if k == nil || !bytes.HasPrefix(k, it.prefix[:]) {
		return endpointRecord{}, false
	}
	return decodeCursorRecord(k, v, it.sortOrder, it.isScoreIndex)
}

type mergeCursorItem struct {
	rec  endpointRecord
	iter *endpointCursorIter
}

type mergeCursorHeap struct {
	items []mergeCursorItem
	desc  bool
}

func (h mergeCursorHeap) Len() int { return len(h.items) }
func (h mergeCursorHeap) Less(i, j int) bool {
	if h.desc {
		return h.items[i].rec.value > h.items[j].rec.value
	}
	return h.items[i].rec.value < h.items[j].rec.value
}
func (h mergeCursorHeap) Swap(i, j int) { h.items[i], h.items[j] = h.items[j], h.items[i] }
func (h *mergeCursorHeap) Push(x any)   { h.items = append(h.items, x.(mergeCursorItem)) }
func (h *mergeCursorHeap) Pop() any {
	last := len(h.items) - 1
	item := h.items[last]
	h.items = h.items[:last]
	return item
}

type endpointPageAccumulator struct {
	layout      EndpointLayoutMetrics
	targetPage  int
	curPage     int
	used        float64
	total       int
	curItems    []endpointRecord
	targetItems []endpointRecord
}

func newEndpointPageAccumulator(layout EndpointLayoutMetrics, targetPage int) *endpointPageAccumulator {
	if targetPage < 1 {
		targetPage = 1
	}
	return &endpointPageAccumulator{
		layout:     layout,
		targetPage: targetPage,
		curPage:    1,
	}
}

func (a *endpointPageAccumulator) push(rec endpointRecord) {
	lineCount := countEndpointLines(rec.value, rec.count, a.layout.MaxCharsPerLine)
	h := a.layout.BubbleVerticalChrome + a.layout.FirstLineHeight + float64(lineCount-1)*a.layout.LineAdvance
	if len(a.curItems) > 0 && a.used+a.layout.ItemGap+h > a.layout.BodyHeight {
		if a.curPage == a.targetPage {
			a.targetItems = slices.Clone(a.curItems)
		}
		a.curItems = a.curItems[:0]
		a.curPage++
		a.used = h
	} else {
		if len(a.curItems) > 0 {
			a.used += a.layout.ItemGap
		}
		a.used += h
	}
	a.curItems = append(a.curItems, rec)
	a.total++
}

func (a *endpointPageAccumulator) finish() (items []endpointRecord, pageCount int, total int) {
	if a.total == 0 {
		return nil, 0, 0
	}
	pageCount = a.curPage
	if a.targetPage >= pageCount {
		return a.curItems, pageCount, a.total
	}
	return a.targetItems, pageCount, a.total
}

func materializePageItems(records []endpointRecord, maxChars int) []ProcessEndpointItem {
	if len(records) == 0 {
		return nil
	}
	out := make([]ProcessEndpointItem, 0, len(records))
	for _, rec := range records {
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

func streamMergedByName(
	tx *bolt.Tx,
	procs []endpointProcMeta,
	kind byte,
	desc bool,
	query string,
	emit func(endpointRecord),
) {
	sortOrder := endpointSortNameAsc
	if desc {
		sortOrder = endpointSortNameDesc
	}
	h := &mergeCursorHeap{desc: desc}
	for _, proc := range procs {
		it := newEndpointCursorIter(tx, proc.procID, kind, sortOrder)
		if rec, ok := it.next(); ok {
			h.items = append(h.items, mergeCursorItem{rec: rec, iter: it})
		}
	}
	heap.Init(h)
	for h.Len() > 0 {
		top := heap.Pop(h).(mergeCursorItem)
		merged := top.rec
		if next, ok := top.iter.next(); ok {
			heap.Push(h, mergeCursorItem{rec: next, iter: top.iter})
		}
		for h.Len() > 0 && h.items[0].rec.value == merged.value {
			dup := heap.Pop(h).(mergeCursorItem)
			merged.count += dup.rec.count
			if dup.rec.lastSeen > merged.lastSeen {
				merged.lastSeen = dup.rec.lastSeen
			}
			if next, ok := dup.iter.next(); ok {
				heap.Push(h, mergeCursorItem{rec: next, iter: dup.iter})
			}
		}
		if query != "" && !strings.Contains(merged.value, query) {
			continue
		}
		emit(merged)
	}
}

func queryEndpointKindPageTx(
	tx *bolt.Tx,
	procs []endpointProcMeta,
	kind byte,
	sortOrder string,
	query string,
	layout EndpointLayoutMetrics,
	requestedPage int,
) (items []endpointRecord, pageCount int, total int) {
	if len(procs) == 0 {
		return nil, 0, 0
	}
	acc := newEndpointPageAccumulator(layout, requestedPage)
	if len(procs) == 1 {
		it := newEndpointCursorIter(tx, procs[0].procID, kind, sortOrder)
		for {
			rec, ok := it.next()
			if !ok {
				break
			}
			if query != "" && !strings.Contains(rec.value, query) {
				continue
			}
			acc.push(rec)
		}
		return acc.finish()
	}
	if sortOrder == endpointSortNameAsc || sortOrder == endpointSortNameDesc {
		streamMergedByName(tx, procs, kind, sortOrder == endpointSortNameDesc, query, acc.push)
		return acc.finish()
	}
	var merged []endpointRecord
	streamMergedByName(tx, procs, kind, false, query, func(rec endpointRecord) {
		merged = append(merged, rec)
	})
	slices.SortFunc(merged, func(a, b endpointRecord) int {
		return compareEndpointRecords(a, b, sortOrder)
	})
	for _, rec := range merged {
		acc.push(rec)
	}
	return acc.finish()
}

func migrateLegacyJSONTx(tx *bolt.Tx, statePath string, maxPerKind int, maxProcesses int) bool {
	disk, ok, err := loadProcessEndpointsDiskFile(statePath)
	if err != nil || !ok {
		disk, ok, err = loadProcessEndpointsDiskFile(statePath + ".bak")
		if err != nil || !ok {
			return false
		}
	}
	if len(disk.Data) == 0 {
		return false
	}
	keys := make([]string, 0, len(disk.Data))
	for k := range disk.Data {
		if k != "" {
			keys = append(keys, k)
		}
	}
	slices.Sort(keys)
	for _, key := range keys {
		saved := disk.Data[key]
		meta, err := getOrCreateProcMetaTx(tx, key, maxProcesses)
		if err != nil {
			continue
		}
		if saved.IPLimitReached {
			meta.ipLimitReached = true
		}
		if saved.DomainLimitReached {
			meta.domainLimitReached = true
		}
		for _, item := range saved.IPs {
			if item.Value == "" || item.Count == 0 {
				continue
			}
			_ = upsertEntryTx(tx, &meta, endpointKindIP, item.Value, item.Count, item.LastSeen, maxPerKind)
			if item.LastSeen > meta.lastSeenMillis {
				meta.lastSeenMillis = item.LastSeen
			}
		}
		for _, item := range saved.Domains {
			if item.Value == "" || item.Count == 0 {
				continue
			}
			_ = upsertEntryTx(tx, &meta, endpointKindDomain, item.Value, item.Count, item.LastSeen, maxPerKind)
			if item.LastSeen > meta.lastSeenMillis {
				meta.lastSeenMillis = item.LastSeen
			}
		}
		meta.rev = cmp.Or(meta.rev, uint64(1))
		_ = tx.Bucket(bucketProcMeta).Put(encodeUint64BE(meta.procID), encodeProcMeta(meta))
	}
	return true
}

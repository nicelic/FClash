package core

import (
	"cmp"
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

const (
	processTrafficFileName      = "process_traffic.json"
	processTrafficSchemaVersion = 1
	processTrafficFlushDelay    = 30 * time.Second
	processTrafficBackupDelay   = 5 * time.Minute
	processTrafficMaxEntries    = 65535
	processTrafficMaxResetDays  = 3650
	millisPerDay                = int64(24 * time.Hour / time.Millisecond)
)

type trafficKind uint8

const (
	trafficKindIgnore trafficKind = iota
	trafficKindDirect
	trafficKindProxy
)

type processTrafficCursor struct {
	key        string
	upload     uint64
	download   uint64
	stamp      uint64
	kind       trafficKind
	classified bool
}

type processTrafficDisk struct {
	Version          int                  `json:"v"`
	CycleStartMillis int64                `json:"s"`
	ResetDays        int                  `json:"r"`
	Data             map[string][4]uint64 `json:"d"`
}

type processTrafficLiveCounter struct {
	id       string
	upload   uint64
	download uint64
}

type processTrafficTracker struct {
	mu      sync.Mutex
	writeMu sync.Mutex

	loaded           bool
	path             string
	totals           map[string][4]uint64
	cursors          map[string]processTrafficCursor
	pollStamp        uint64
	rev              uint64
	resetDays        int
	cycleStartMillis int64
	dirty            bool
	hasCursors       atomic.Bool
	flushTimer       *time.Timer
	lastBackupPath   string
	lastBackupAt     time.Time

	osName     string
	flushDelay time.Duration
	now        func() time.Time
	pathFn     func() string
	lookupType func(name string) (constant.AdapterType, bool)
	iterate    func(func(statistic.Tracker) bool)
}

func defaultProcessTrafficPath() string {
	home := constant.Path.HomeDir()
	if home == "" {
		return ""
	}
	return filepath.Join(home, processTrafficFileName)
}

func defaultLookupAdapterType(name string) (constant.AdapterType, bool) {
	if proxy := lookupProxy(name); proxy != nil {
		return proxy.Type(), true
	}
	return 0, false
}

func newProcessTrafficTracker() *processTrafficTracker {
	return &processTrafficTracker{
		totals:     make(map[string][4]uint64),
		cursors:    make(map[string]processTrafficCursor),
		osName:     runtime.GOOS,
		flushDelay: processTrafficFlushDelay,
		now:        time.Now,
		pathFn:     defaultProcessTrafficPath,
		lookupType: defaultLookupAdapterType,
		iterate: func(fn func(statistic.Tracker) bool) {
			statistic.DefaultManager.Range(fn)
		},
	}
}

var defaultProcessTraffic = newProcessTrafficTracker()

func handleGetProcessTraffic(params ProcessTrafficRequest) ProcessTrafficSnapshot {
	return defaultProcessTraffic.snapshot(params)
}

func handleResetProcessTraffic() ProcessTrafficSnapshot {
	return defaultProcessTraffic.reset()
}

func handleSetProcessTrafficConfig(params ProcessTrafficConfigParams) ProcessTrafficSnapshot {
	return defaultProcessTraffic.setConfig(params)
}

func clampUint64(value int64) uint64 {
	if value <= 0 {
		return 0
	}
	return uint64(value)
}

func clampResetDays(days int) int {
	if days <= 0 {
		return 0
	}
	if days > processTrafficMaxResetDays {
		return processTrafficMaxResetDays
	}
	return days
}

func processTrafficKey(meta *constant.Metadata, osName string) string {
	if meta == nil || meta.Type == constant.INNER {
		return ""
	}
	var raw string
	if osName == "android" {
		raw = strings.TrimSpace(meta.Process)
	} else {
		raw = strings.TrimSpace(meta.ProcessPath)
		if raw == "" {
			raw = strings.TrimSpace(meta.Process)
		}
	}
	if raw == "" {
		return ""
	}
	if osName == "windows" {
		return strings.ToLower(raw)
	}
	return raw
}

func classifyTrafficChain(
	chains []string,
	lookup func(name string) (constant.AdapterType, bool),
) trafficKind {
	if len(chains) == 0 {
		return trafficKindIgnore
	}
	exitName := chains[0]
	switch exitName {
	case "DIRECT":
		return trafficKindDirect
	case "REJECT", "REJECT-DROP":
		return trafficKindIgnore
	}
	if lookup != nil {
		if adapterType, ok := lookup(exitName); ok {
			switch adapterType {
			case constant.Direct, constant.Compatible:
				return trafficKindDirect
			case constant.Reject, constant.RejectDrop:
				return trafficKindIgnore
			}
		}
	}
	return trafficKindProxy
}

func decodeProcessTrafficDisk(raw []byte) (processTrafficDisk, bool) {
	var disk processTrafficDisk
	if err := json.Unmarshal(raw, &disk); err != nil {
		return disk, false
	}
	if disk.Version != processTrafficSchemaVersion {
		return disk, false
	}
	if disk.CycleStartMillis < 0 {
		disk.CycleStartMillis = 0
	}
	disk.ResetDays = clampResetDays(disk.ResetDays)
	return disk, true
}

func writeSyncedTemp(tempPath string, data []byte) error {
	_ = os.Remove(tempPath)
	file, err := os.OpenFile(tempPath, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o644)
	if err != nil {
		return err
	}
	_, err = file.Write(data)
	if err == nil {
		err = file.Sync()
	}
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		_ = os.Remove(tempPath)
		return err
	}
	return nil
}

func hasProcessTrafficDiskData(raw []byte) (valid bool, hasData bool) {
	disk, ok := decodeProcessTrafficDisk(raw)
	if !ok {
		return false, false
	}
	return true, len(disk.Data) > 0
}

func backupValidFile(path string, backupDelay time.Duration, inspect func([]byte) (bool, bool)) bool {
	bakPath := path + ".bak"
	if info, err := os.Stat(bakPath); err == nil && time.Since(info.ModTime()) < backupDelay {
		if bakBytes, readErr := os.ReadFile(bakPath); readErr == nil {
			if valid, hasData := inspect(bakBytes); valid && hasData {
				return true
			}
		}
	}
	existing, err := os.ReadFile(path)
	if err != nil || len(existing) == 0 {
		return false
	}
	valid, hasData := inspect(existing)
	if !valid {
		return false
	}
	bakTmp := path + ".bak.tmp"
	if err := writeSyncedTemp(bakTmp, existing); err != nil {
		return false
	}
	if err := os.Rename(bakTmp, path+".bak"); err != nil {
		_ = os.Remove(bakTmp)
		return false
	}
	return hasData
}

func writeFileAtomicMode(
	path string,
	data []byte,
	allowBackup bool,
	backupDelay time.Duration,
	inspect func([]byte) (bool, bool),
) (bool, error) {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return false, err
	}
	tempPath := path + ".tmp"
	if err := writeSyncedTemp(tempPath, data); err != nil {
		return false, err
	}
	backupVerified := false
	if allowBackup && inspect != nil {
		backupVerified = backupValidFile(path, backupDelay, inspect)
	}
	if err := os.Rename(tempPath, path); err != nil {
		_ = os.Remove(tempPath)
		return false, err
	}
	if runtime.GOOS != "windows" {
		if dirFile, err := os.Open(dir); err == nil {
			_ = dirFile.Sync()
			_ = dirFile.Close()
		}
	}
	return backupVerified, nil
}

func backupValidProcessTraffic(path string) bool {
	return backupValidFile(path, processTrafficBackupDelay, hasProcessTrafficDiskData)
}

func writeProcessTrafficFileAtomic(path string, data []byte) error {
	_, err := writeProcessTrafficFileAtomicMode(path, data, true)
	return err
}

func writeProcessTrafficFileAtomicNoBackup(path string, data []byte) error {
	_, err := writeProcessTrafficFileAtomicMode(path, data, false)
	return err
}

func writeProcessTrafficFileAtomicMode(path string, data []byte, allowBackup bool) (bool, error) {
	return writeFileAtomicMode(path, data, allowBackup, processTrafficBackupDelay, hasProcessTrafficDiskData)
}

func loadProcessTrafficDiskFile(path string) (processTrafficDisk, bool, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return processTrafficDisk{}, false, err
	}
	disk, ok := decodeProcessTrafficDisk(raw)
	return disk, ok, nil
}

func (t *processTrafficTracker) nextRevSeed(nowMillis int64) uint64 {
	seed := uint64(t.now().UnixNano())
	if seed == 0 {
		seed = uint64(nowMillis)
	}
	if seed == 0 {
		seed = 1
	}
	return seed
}

func (t *processTrafficTracker) loadLocked(nowMillis int64) {
	statePath := t.pathFn()
	if t.loaded && t.path == statePath {
		return
	}
	t.loaded = true
	t.path = statePath
	t.totals = make(map[string][4]uint64)
	t.rev = t.nextRevSeed(nowMillis)
	if statePath == "" {
		return
	}
	_ = os.Remove(statePath + ".tmp")
	_ = os.Remove(statePath + ".bak.tmp")

	disk, ok, err := loadProcessTrafficDiskFile(statePath)
	if err != nil || !ok {
		if err == nil && !ok {
			logError("process traffic state corrupted; trying backup: %s", statePath)
		}
		bakDisk, bakOK, bakErr := loadProcessTrafficDiskFile(statePath + ".bak")
		if bakErr == nil && bakOK {
			disk = bakDisk
			ok = true
		} else {
			return
		}
	}
	t.resetDays = disk.ResetDays
	t.cycleStartMillis = disk.CycleStartMillis
	for key, values := range disk.Data {
		if key == "" || (values[0] == 0 && values[1] == 0 && values[2] == 0 && values[3] == 0) {
			continue
		}
		t.totals[key] = values
	}
}

func (t *processTrafficTracker) ensureCycleLocked(nowMillis int64) bool {
	if t.cycleStartMillis == 0 {
		t.cycleStartMillis = nowMillis
		return false
	}
	if t.resetDays <= 0 || nowMillis < t.cycleStartMillis {
		return false
	}
	if nowMillis-t.cycleStartMillis < int64(t.resetDays)*millisPerDay {
		return false
	}
	clear(t.totals)
	t.cycleStartMillis = nowMillis
	t.rev++
	return true
}

func (t *processTrafficTracker) evictSmallestIfFullLocked() {
	if len(t.totals) < processTrafficMaxEntries {
		return
	}
	var victim string
	var smallest uint64
	first := true
	for key, values := range t.totals {
		total := values[0] + values[1] + values[2] + values[3]
		if first || total < smallest {
			first = false
			smallest = total
			victim = key
		}
	}
	if victim != "" {
		delete(t.totals, victim)
	}
}

func (t *processTrafficTracker) addDeltaLocked(key string, kind trafficKind, du, dd uint64) {
	entry, exists := t.totals[key]
	if !exists {
		t.evictSmallestIfFullLocked()
	}
	if kind == trafficKindDirect {
		entry[0] += du
		entry[1] += dd
	} else {
		entry[2] += du
		entry[3] += dd
	}
	t.totals[key] = entry
}

func (t *processTrafficTracker) cancelFlushTimerLocked() {
	if t.flushTimer != nil {
		t.flushTimer.Stop()
		t.flushTimer = nil
	}
}

func (t *processTrafficTracker) shouldSkipBackup(path string) bool {
	t.mu.Lock()
	elapsed := t.now().Sub(t.lastBackupAt)
	skip := t.lastBackupPath == path &&
		!t.lastBackupAt.IsZero() &&
		elapsed >= 0 &&
		elapsed < processTrafficBackupDelay
	t.mu.Unlock()
	return skip
}

func (t *processTrafficTracker) recordBackupVerified(path string) {
	t.mu.Lock()
	t.lastBackupPath = path
	t.lastBackupAt = t.now()
	t.mu.Unlock()
}

// Fixed-window throttle instead of debounce so continuous downloads still flush every 30s.
func (t *processTrafficTracker) markDirtyLocked() {
	if t.dirty {
		return
	}
	t.dirty = true
	t.flushTimer = time.AfterFunc(t.flushDelay, t.flushIfDirty)
}

func (t *processTrafficTracker) requeueDirty() {
	t.mu.Lock()
	t.markDirtyLocked()
	t.mu.Unlock()
}

func (t *processTrafficTracker) beginPoll() (uint64, int64) {
	nowMillis := t.now().UnixMilli()
	t.mu.Lock()
	defer t.mu.Unlock()
	t.loadLocked(nowMillis)
	t.pollStamp++
	return t.pollStamp, nowMillis
}

type processTrafficSample struct {
	id   string
	info *statistic.TrackerInfo
}

type unresolvedTrafficSample struct {
	id   string
	up   uint64
	down uint64
	key  string
	kind trafficKind
	info *statistic.TrackerInfo
}

func (t *processTrafficTracker) applySampleLocked(
	id string,
	info *statistic.TrackerInfo,
	up, down uint64,
	key string,
	kind trafficKind,
	stamp uint64,
	nowMillis int64,
) {
	cur, exists := t.cursors[id]
	if !exists {
		cur = processTrafficCursor{
			key:        key,
			kind:       kind,
			classified: len(info.Chain) > 0,
			stamp:      stamp,
		}
	} else {
		cur.key = key
		cur.stamp = stamp
		if !cur.classified && len(info.Chain) > 0 {
			cur.kind = kind
			cur.classified = true
		}
	}
	var du, dd uint64
	if up > cur.upload {
		du = up - cur.upload
		cur.upload = up
	}
	if down > cur.download {
		dd = down - cur.download
		cur.download = down
	}
	t.cursors[id] = cur
	t.hasCursors.Store(true)
	if (du == 0 && dd == 0) || cur.kind == trafficKindIgnore {
		return
	}
	t.ensureCycleLocked(nowMillis)
	t.addDeltaLocked(key, cur.kind, du, dd)
	t.rev++
	t.markDirtyLocked()
}

func (t *processTrafficTracker) observePoll(
	samples []processTrafficSample,
	stamp uint64,
	nowMillis int64,
	classifyCache map[string]trafficKind,
) {
	if len(samples) == 0 {
		return
	}
	var unresolved []unresolvedTrafficSample
	t.mu.Lock()
	t.loadLocked(nowMillis)
	for i := range samples {
		sample := samples[i]
		info := sample.info
		if sample.id == "" || info == nil || info.Metadata == nil || info.Metadata.Type == constant.INNER {
			continue
		}
		up := clampUint64(info.UploadTotal.Load())
		down := clampUint64(info.DownloadTotal.Load())
		cur, exists := t.cursors[sample.id]
		if !exists || cur.key == "" {
			unresolved = append(unresolved, unresolvedTrafficSample{
				id:   sample.id,
				up:   up,
				down: down,
				key:  cur.key,
				kind: cur.kind,
				info: info,
			})
			continue
		}
		kind := cur.kind
		if !cur.classified && len(info.Chain) > 0 {
			exitName := info.Chain[0]
			if classifyCache != nil {
				if cached, ok := classifyCache[exitName]; ok {
					kind = cached
				} else {
					unresolved = append(unresolved, unresolvedTrafficSample{
						id:   sample.id,
						up:   up,
						down: down,
						key:  cur.key,
						info: info,
					})
					continue
				}
			} else {
				unresolved = append(unresolved, unresolvedTrafficSample{
					id:   sample.id,
					up:   up,
					down: down,
					key:  cur.key,
					info: info,
				})
				continue
			}
		}
		t.applySampleLocked(sample.id, info, up, down, cur.key, kind, stamp, nowMillis)
	}
	t.mu.Unlock()
	if len(unresolved) == 0 {
		return
	}
	kept := unresolved[:0]
	for i := range unresolved {
		item := unresolved[i]
		if item.key == "" {
			item.key = processTrafficKey(item.info.Metadata, t.osName)
			if item.key == "" {
				continue
			}
		}
		if len(item.info.Chain) > 0 {
			exitName := item.info.Chain[0]
			if classifyCache != nil {
				if cached, ok := classifyCache[exitName]; ok {
					item.kind = cached
				} else {
					item.kind = classifyTrafficChain(item.info.Chain, t.lookupType)
					classifyCache[exitName] = item.kind
				}
			} else {
				item.kind = classifyTrafficChain(item.info.Chain, t.lookupType)
			}
		}
		kept = append(kept, item)
	}
	if len(kept) == 0 {
		return
	}
	t.mu.Lock()
	t.loadLocked(nowMillis)
	for i := range kept {
		item := kept[i]
		t.applySampleLocked(item.id, item.info, item.up, item.down, item.key, item.kind, stamp, nowMillis)
	}
	t.mu.Unlock()
}

func (t *processTrafficTracker) observe(id string, info *statistic.TrackerInfo, stamp uint64, nowMillis int64) {
	t.observeCached(id, info, stamp, nowMillis, nil)
}

func (t *processTrafficTracker) observeCached(
	id string,
	info *statistic.TrackerInfo,
	stamp uint64,
	nowMillis int64,
	classifyCache map[string]trafficKind,
) {
	if id == "" || info == nil || info.Metadata == nil || info.Metadata.Type == constant.INNER {
		return
	}
	up := clampUint64(info.UploadTotal.Load())
	down := clampUint64(info.DownloadTotal.Load())

	t.mu.Lock()
	t.loadLocked(nowMillis)
	cur, exists := t.cursors[id]
	key := cur.key
	if !exists || key == "" {
		t.mu.Unlock()
		key = processTrafficKey(info.Metadata, t.osName)
		if key == "" {
			return
		}
		t.mu.Lock()
		t.loadLocked(nowMillis)
		cur, exists = t.cursors[id]
	}
	var kind trafficKind
	needsClassify := !exists || !cur.classified
	if needsClassify && len(info.Chain) > 0 {
		exitName := info.Chain[0]
		if classifyCache != nil {
			if cached, ok := classifyCache[exitName]; ok {
				kind = cached
				needsClassify = false
			}
		}
		if needsClassify {
			t.mu.Unlock()
			kind = classifyTrafficChain(info.Chain, t.lookupType)
			if classifyCache != nil {
				classifyCache[exitName] = kind
			}
			t.mu.Lock()
			t.loadLocked(nowMillis)
			cur, exists = t.cursors[id]
		}
	}
	defer t.mu.Unlock()
	if !exists {
		cur = processTrafficCursor{
			key:        key,
			kind:       kind,
			classified: len(info.Chain) > 0,
			stamp:      stamp,
		}
	} else {
		cur.key = key
		cur.stamp = stamp
		if !cur.classified && len(info.Chain) > 0 {
			cur.kind = kind
			cur.classified = true
		}
	}
	var du, dd uint64
	if up > cur.upload {
		du = up - cur.upload
		cur.upload = up
	}
	if down > cur.download {
		dd = down - cur.download
		cur.download = down
	}
	t.cursors[id] = cur
	t.hasCursors.Store(true)
	if (du == 0 && dd == 0) || cur.kind == trafficKindIgnore {
		return
	}
	t.ensureCycleLocked(nowMillis)
	t.addDeltaLocked(key, cur.kind, du, dd)
	t.rev++
	t.markDirtyLocked()
}

func (t *processTrafficTracker) pruneCursorsLocked(stamp uint64) {
	for id, cur := range t.cursors {
		if cur.stamp != stamp {
			delete(t.cursors, id)
		}
	}
	t.hasCursors.Store(len(t.cursors) > 0)
}

func (t *processTrafficTracker) endPoll(stamp uint64) {
	t.mu.Lock()
	t.pruneCursorsLocked(stamp)
	t.mu.Unlock()
}

func (t *processTrafficTracker) poll(
	samples []processTrafficSample,
	classifyCache map[string]trafficKind,
) {
	if len(samples) == 0 && !t.hasCursors.Load() {
		return
	}
	nowMillis := t.now().UnixMilli()
	var unresolved []unresolvedTrafficSample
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
		up := clampUint64(info.UploadTotal.Load())
		down := clampUint64(info.DownloadTotal.Load())
		cur, exists := t.cursors[sample.id]
		if !exists || cur.key == "" {
			unresolved = append(unresolved, unresolvedTrafficSample{
				id:   sample.id,
				up:   up,
				down: down,
				key:  cur.key,
				kind: cur.kind,
				info: info,
			})
			continue
		}
		kind := cur.kind
		if !cur.classified && len(info.Chain) > 0 {
			exitName := info.Chain[0]
			if classifyCache != nil {
				if cached, ok := classifyCache[exitName]; ok {
					kind = cached
				} else {
					unresolved = append(unresolved, unresolvedTrafficSample{
						id:   sample.id,
						up:   up,
						down: down,
						key:  cur.key,
						info: info,
					})
					continue
				}
			} else {
				unresolved = append(unresolved, unresolvedTrafficSample{
					id:   sample.id,
					up:   up,
					down: down,
					key:  cur.key,
					info: info,
				})
				continue
			}
		}
		t.applySampleLocked(sample.id, info, up, down, cur.key, kind, stamp, nowMillis)
	}
	if len(unresolved) == 0 {
		t.pruneCursorsLocked(stamp)
		t.mu.Unlock()
		return
	}
	t.mu.Unlock()
	kept := t.resolveTrafficSamples(unresolved, classifyCache)
	t.mu.Lock()
	t.loadLocked(nowMillis)
	for i := range kept {
		item := kept[i]
		t.applySampleLocked(item.id, item.info, item.up, item.down, item.key, item.kind, stamp, nowMillis)
	}
	t.pruneCursorsLocked(stamp)
	t.mu.Unlock()
}

func (t *processTrafficTracker) resolveTrafficSamples(
	unresolved []unresolvedTrafficSample,
	classifyCache map[string]trafficKind,
) []unresolvedTrafficSample {
	kept := unresolved[:0]
	for i := range unresolved {
		item := unresolved[i]
		if item.key == "" {
			item.key = processTrafficKey(item.info.Metadata, t.osName)
			if item.key == "" {
				continue
			}
		}
		if len(item.info.Chain) > 0 {
			exitName := item.info.Chain[0]
			if classifyCache != nil {
				if cached, ok := classifyCache[exitName]; ok {
					item.kind = cached
				} else {
					item.kind = classifyTrafficChain(item.info.Chain, t.lookupType)
					classifyCache[exitName] = item.kind
				}
			} else {
				item.kind = classifyTrafficChain(item.info.Chain, t.lookupType)
			}
		}
		kept = append(kept, item)
	}
	return kept
}

func (t *processTrafficTracker) marshalLocked() (string, []byte) {
	if t.path == "" {
		return "", nil
	}
	disk := processTrafficDisk{
		Version:          processTrafficSchemaVersion,
		CycleStartMillis: t.cycleStartMillis,
		ResetDays:        t.resetDays,
		Data:             t.totals,
	}
	payload, err := json.Marshal(disk)
	if err != nil {
		logError("encode process traffic failed: %v", err)
		return "", nil
	}
	return t.path, payload
}

func (t *processTrafficTracker) buildSnapshotLocked(sinceRev uint64) ProcessTrafficSnapshot {
	if sinceRev != 0 && sinceRev == t.rev {
		return ProcessTrafficSnapshot{
			Rev:              t.rev,
			Unchanged:        true,
			ResetDays:        t.resetDays,
			CycleStartMillis: t.cycleStartMillis,
		}
	}
	items := make([]ProcessTrafficItem, 0, len(t.totals))
	for key, values := range t.totals {
		items = append(items, ProcessTrafficItem{
			Key:        key,
			DirectUp:   values[0],
			DirectDown: values[1],
			ProxyUp:    values[2],
			ProxyDown:  values[3],
		})
	}
	slices.SortFunc(items, func(a, b ProcessTrafficItem) int {
		return cmp.Compare(a.Key, b.Key)
	})
	return ProcessTrafficSnapshot{
		Rev:              t.rev,
		ResetDays:        t.resetDays,
		CycleStartMillis: t.cycleStartMillis,
		Items:            items,
	}
}

func (t *processTrafficTracker) writeSnapshot(statePath string, data []byte) bool {
	if statePath == "" || len(data) == 0 {
		return true
	}
	t.writeMu.Lock()
	skipBackup := t.shouldSkipBackup(statePath)
	var err error
	if skipBackup {
		err = writeProcessTrafficFileAtomicNoBackup(statePath, data)
	} else {
		var backupVerified bool
		backupVerified, err = writeProcessTrafficFileAtomicMode(statePath, data, true)
		if err == nil && backupVerified {
			t.recordBackupVerified(statePath)
		}
	}
	t.writeMu.Unlock()
	if err != nil {
		logError("save process traffic failed: %v", err)
		return false
	}
	scheduleReclaimOwnership()
	return true
}

func (t *processTrafficTracker) flushIfDirty() {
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

func (t *processTrafficTracker) flushSync() {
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

func (t *processTrafficTracker) snapshot(params ProcessTrafficRequest) ProcessTrafficSnapshot {
	nowMillis := t.now().UnixMilli()
	t.mu.Lock()
	t.loadLocked(nowMillis)
	rolled := t.ensureCycleLocked(nowMillis)
	var statePath string
	var data []byte
	if rolled {
		t.cancelFlushTimerLocked()
		t.dirty = false
		statePath, data = t.marshalLocked()
	}
	snap := t.buildSnapshotLocked(params.SinceRev)
	t.mu.Unlock()
	if rolled && !t.writeSnapshot(statePath, data) {
		t.requeueDirty()
	}
	return snap
}

func (t *processTrafficTracker) reset() ProcessTrafficSnapshot {
	var live []processTrafficLiveCounter
	if t.iterate != nil {
		t.iterate(func(tracker statistic.Tracker) bool {
			info := tracker.Info()
			if info == nil {
				return true
			}
			live = append(live, processTrafficLiveCounter{
				id:       tracker.ID(),
				upload:   clampUint64(info.UploadTotal.Load()),
				download: clampUint64(info.DownloadTotal.Load()),
			})
			return true
		})
	}
	nowMillis := t.now().UnixMilli()
	t.mu.Lock()
	t.loadLocked(nowMillis)
	t.cancelFlushTimerLocked()
	t.dirty = false
	clear(t.totals)
	clear(t.cursors)
	t.hasCursors.Store(false)
	// Re-baseline live connections at their current counters so the next poll counts only new bytes.
	for _, item := range live {
		t.cursors[item.id] = processTrafficCursor{
			upload:   item.upload,
			download: item.download,
			stamp:    t.pollStamp,
		}
	}
	if len(live) > 0 {
		t.hasCursors.Store(true)
	}
	t.cycleStartMillis = nowMillis
	t.rev++
	statePath, data := t.marshalLocked()
	snap := t.buildSnapshotLocked(0)
	t.mu.Unlock()
	if !t.writeSnapshot(statePath, data) {
		t.requeueDirty()
	}
	return snap
}

func (t *processTrafficTracker) setConfig(params ProcessTrafficConfigParams) ProcessTrafficSnapshot {
	resetDays := clampResetDays(params.ResetDays)
	nowMillis := t.now().UnixMilli()
	t.mu.Lock()
	t.loadLocked(nowMillis)
	changed := t.resetDays != resetDays
	t.resetDays = resetDays
	rolled := t.ensureCycleLocked(nowMillis)
	var statePath string
	var data []byte
	if changed || rolled {
		if !rolled {
			t.rev++
		}
		t.cancelFlushTimerLocked()
		t.dirty = false
		statePath, data = t.marshalLocked()
	}
	snap := t.buildSnapshotLocked(0)
	t.mu.Unlock()
	if (changed || rolled) && !t.writeSnapshot(statePath, data) {
		t.requeueDirty()
	}
	return snap
}

func (t *processTrafficTracker) resetMemory() {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.cancelFlushTimerLocked()
	t.dirty = false
	t.loaded = false
	t.path = ""
	t.rev = 0
	t.resetDays = 0
	t.cycleStartMillis = 0
	t.pollStamp = 0
	t.lastBackupPath = ""
	t.lastBackupAt = time.Time{}
	clear(t.totals)
	clear(t.cursors)
	t.hasCursors.Store(false)
}

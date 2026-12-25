package core

import (
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"
)

func withTempGeoSchedulerEnv(t *testing.T, now time.Time) (string, map[string]string) {
	t.Helper()
	dir := t.TempDir()
	statePath := filepath.Join(dir, geoStateFileName)
	files := map[string]string{
		"MMDB":    filepath.Join(dir, "geoip.metadb"),
		"ASN":     filepath.Join(dir, "ASN.mmdb"),
		"GEOIP":   filepath.Join(dir, "geoip.dat"),
		"GEOSITE": filepath.Join(dir, "geosite.dat"),
	}

	prevNow := geoNowFunc
	prevStatePath := geoStatePathFunc
	prevFilePath := geoFilePathFunc
	prevUpdate := updateGeoResourceFunc
	prevInterval := geoUpdateIntervalHours

	geoNowFunc = func() time.Time { return now }
	geoStatePathFunc = func() string { return statePath }
	geoFilePathFunc = func(geoType string) string { return files[geoType] }
	resetGeoUpdateState()

	t.Cleanup(func() {
		stopGeoScheduler()
		resetGeoUpdateState()
		geoNowFunc = prevNow
		geoStatePathFunc = prevStatePath
		geoFilePathFunc = prevFilePath
		updateGeoResourceFunc = prevUpdate
		geoUpdateIntervalHours = prevInterval
	})
	return statePath, files
}

func TestComputeGeoNextDelay(t *testing.T) {
	now := time.Date(2026, 12, 26, 12, 0, 0, 0, time.UTC)

	if got := computeGeoNextDelay(now, now.Add(-3*time.Hour), false, geoUpdateEntry{}, 24*time.Hour); got != 0 {
		t.Fatalf("missing file delay = %v, want 0", got)
	}

	if got := computeGeoNextDelay(now, now.Add(-4*time.Hour), true, geoUpdateEntry{}, 24*time.Hour); got != 20*time.Hour {
		t.Fatalf("fresh file delay = %v, want 20h", got)
	}

	if got := computeGeoNextDelay(now, now.Add(-72*time.Hour), true, geoUpdateEntry{}, 24*time.Hour); got != 0 {
		t.Fatalf("overdue file delay = %v, want 0", got)
	}

	checked := now.Add(-2 * time.Hour).Unix()
	if got := computeGeoNextDelay(now, now.Add(-72*time.Hour), true, geoUpdateEntry{LastCheckedAt: checked}, 24*time.Hour); got != 22*time.Hour {
		t.Fatalf("unchanged-hash checked delay = %v, want 22h", got)
	}

	retry := now.Add(10 * time.Minute).Unix()
	if got := computeGeoNextDelay(now, time.Time{}, false, geoUpdateEntry{NextRetryAt: retry, FailCount: 2}, 24*time.Hour); got != 10*time.Minute {
		t.Fatalf("backoff delay = %v, want 10m", got)
	}

	if got := computeGeoNextDelay(now, now.Add(48*time.Hour), true, geoUpdateEntry{}, 6*time.Hour); got != 6*time.Hour {
		t.Fatalf("clock skew delay = %v, want 6h", got)
	}
}

func TestGeoUpdateStatePersistsAcrossResetAndIgnoresCorruptJSON(t *testing.T) {
	now := time.Date(2026, 12, 26, 12, 0, 0, 0, time.UTC)
	statePath, files := withTempGeoSchedulerEnv(t, now)

	for _, path := range files {
		if err := os.WriteFile(path, []byte("ok"), 0o644); err != nil {
			t.Fatalf("write geo fixture: %v", err)
		}
		oldTime := now.Add(-72 * time.Hour)
		if err := os.Chtimes(path, oldTime, oldTime); err != nil {
			t.Fatalf("chtimes fixture: %v", err)
		}
	}

	recordGeoUpdateSuccess("MMDB", now.Add(-1*time.Hour))
	recordGeoUpdateFailure("ASN", now)
	resetGeoUpdateState()

	due, nextDelay := geoDueAndNextDelay([]string{"ASN", "GEOIP", "GEOSITE", "MMDB"}, 24*time.Hour, now)
	if len(due) != 2 || due[0] != "GEOIP" || due[1] != "GEOSITE" {
		t.Fatalf("due = %v, want [GEOIP GEOSITE]", due)
	}
	if nextDelay != 2*time.Minute {
		t.Fatalf("nextDelay = %v, want 2m backoff for ASN", nextDelay)
	}

	if err := os.WriteFile(statePath, []byte("{corrupt"), 0o644); err != nil {
		t.Fatalf("write corrupt state: %v", err)
	}
	resetGeoUpdateState()

	due, _ = geoDueAndNextDelay([]string{"MMDB"}, 24*time.Hour, now)
	if len(due) != 1 || due[0] != "MMDB" {
		t.Fatalf("corrupt fallback due = %v, want [MMDB]", due)
	}
}

func TestStartGeoSchedulerKeepsTimerAcrossUnchangedIntervalAndRunsOverdue(t *testing.T) {
	now := time.Date(2026, 12, 26, 12, 0, 0, 0, time.UTC)
	_, files := withTempGeoSchedulerEnv(t, now)

	for _, path := range files {
		if err := os.WriteFile(path, []byte("ok"), 0o644); err != nil {
			t.Fatalf("write geo fixture: %v", err)
		}
		oldTime := now.Add(-48 * time.Hour)
		if err := os.Chtimes(path, oldTime, oldTime); err != nil {
			t.Fatalf("chtimes fixture: %v", err)
		}
	}
	recordGeoUpdateSuccess("ASN", now)
	recordGeoUpdateSuccess("GEOIP", now)
	recordGeoUpdateSuccess("GEOSITE", now)

	var mmdbCalls atomic.Int32
	done := make(chan struct{}, 1)
	updateGeoResourceFunc = func(geoType string) bool {
		if geoType == "MMDB" {
			mmdbCalls.Add(1)
			recordGeoUpdateSuccess(geoType, now)
			select {
			case done <- struct{}{}:
			default:
			}
			return true
		}
		return false
	}

	geoUpdateIntervalHours = func() int { return 24 }
	startGeoScheduler()
	geoScheduler.mu.Lock()
	firstWake := geoScheduler.wakeCh
	geoScheduler.mu.Unlock()

	startGeoScheduler()
	geoScheduler.mu.Lock()
	secondWake := geoScheduler.wakeCh
	geoScheduler.mu.Unlock()
	if firstWake != secondWake {
		t.Fatal("startGeoScheduler restarted the running loop despite an unchanged interval")
	}

	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("overdue MMDB was not updated immediately on scheduler start")
	}
	if got := mmdbCalls.Load(); got != 1 {
		t.Fatalf("MMDB update calls = %d, want 1", got)
	}
}

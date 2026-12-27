package core

import (
	"encoding/binary"
	"encoding/json"
	"testing"
)

func TestBinaryTrafficPairEncoding(t *testing.T) {
	frame := encodeBinaryTraffic(42, 1234, 56789)
	if !isBinaryFrame(frame) {
		t.Fatal("expected binary frame header")
	}
	if frame[2] != binKindTrafficPair || frame[3] != 0 {
		t.Fatalf("unexpected header: kind=%d flags=%d", frame[2], frame[3])
	}
	if got := binary.LittleEndian.Uint32(frame[4:8]); got != 42 {
		t.Fatalf("reqID = %d, want 42", got)
	}
	if got := int64(binary.LittleEndian.Uint64(frame[8:16])); got != 1234 {
		t.Fatalf("up = %d, want 1234", got)
	}
	if got := int64(binary.LittleEndian.Uint64(frame[16:24])); got != 56789 {
		t.Fatalf("down = %d, want 56789", got)
	}
}

func TestBinaryConnectionsDeltaEncoding(t *testing.T) {
	delta := &ConnectionsDelta{
		Epoch:     9,
		Full:      false,
		Total:     3,
		ElapsedUs: 980000,
		Updates: []ConnectionCounterDelta{
			{ID: "c1", Upload: 10, Download: 20},
		},
		Closed: []string{"c2"},
	}
	frame, err := encodeBinaryConnectionsDelta(7, delta)
	if err != nil {
		t.Fatalf("encodeBinaryConnectionsDelta error: %v", err)
	}
	if !isBinaryFrame(frame) || frame[2] != binKindConnDelta {
		t.Fatalf("unexpected frame header: %v", frame[:8])
	}
	if got := binary.LittleEndian.Uint32(frame[4:8]); got != 7 {
		t.Fatalf("reqID = %d, want 7", got)
	}
	if got := binary.LittleEndian.Uint64(frame[8:16]); got != 9 {
		t.Fatalf("epoch = %d, want 9", got)
	}
	if frame[16] != 0 {
		t.Fatalf("flags = %d, want 0", frame[16])
	}
	if got := binary.LittleEndian.Uint32(frame[17:21]); got != 3 {
		t.Fatalf("total = %d, want 3", got)
	}
	if got := int64(binary.LittleEndian.Uint64(frame[21:29])); got != 980000 {
		t.Fatalf("elapsedUs = %d, want 980000", got)
	}
}

func TestSpliceProxyGroupFields(t *testing.T) {
	raw := []byte(`{"type":"Selector","now":"DIRECT","all":["DIRECT"]}`)
	spliced, ok := spliceProxyGroupFields(raw, "GLOBAL", true)
	if !ok {
		t.Fatal("expected splice to succeed")
	}
	var parsed map[string]any
	if err := json.Unmarshal(spliced, &parsed); err != nil {
		t.Fatalf("unmarshal spliced json: %v", err)
	}
	if parsed["name"] != "GLOBAL" || parsed["hidden"] != true {
		t.Fatalf("unexpected fields: %+v", parsed)
	}
	empty, ok := spliceProxyGroupFields([]byte(`{}`), "Empty", false)
	if !ok {
		t.Fatal("expected empty object splice to succeed")
	}
	if string(empty) != `{"name":"Empty"}` {
		t.Fatalf("got %s", empty)
	}
	if _, ok := spliceProxyGroupFields([]byte(`{"type":"Selector","hidden":false}`), "GLOBAL", true); ok {
		t.Fatal("expected splice to fall back when hidden key already exists")
	}
	if _, ok := spliceProxyGroupFields([]byte(`{"name":"Old","type":"Selector"}`), "New", false); ok {
		t.Fatal("expected splice to fall back when name key already exists")
	}
}

func TestEncodeBinaryJSONWithHeader(t *testing.T) {
	payload := map[string]any{"ok": true, "msg": "a<b>&c"}
	frame, err := encodeBinaryJSONWithHeader(
		binKindEventBatchJSON,
		binFlagStateEvent,
		11,
		payload,
	)
	if err != nil {
		t.Fatalf("encodeBinaryJSONWithHeader error: %v", err)
	}
	if !isBinaryFrame(frame) || frame[2] != binKindEventBatchJSON || frame[3] != binFlagStateEvent {
		t.Fatalf("unexpected header: %v", frame[:binFrameHeaderSize])
	}
	if got := binary.LittleEndian.Uint32(frame[4:8]); got != 11 {
		t.Fatalf("reqID = %d, want 11", got)
	}
	want, err := json.Marshal(payload)
	if err != nil {
		t.Fatalf("json.Marshal error: %v", err)
	}
	if string(frame[binFrameHeaderSize:]) != string(want) {
		t.Fatalf("body = %q, want %q", frame[binFrameHeaderSize:], want)
	}
}

//go:build !android

package core

import (
	"bytes"
	"encoding/binary"
	"sync/atomic"
	"testing"
)

func newTestShmProducer(capacity int) *shmProducer {
	buf := make([]byte, shmHeaderSize+capacity)
	binary.LittleEndian.PutUint32(buf[0:4], shmMagic)
	binary.LittleEndian.PutUint32(buf[4:8], shmVersion)
	binary.LittleEndian.PutUint32(buf[8:12], uint32(capacity))
	return &shmProducer{
		buf:      buf,
		capacity: uint64(capacity),
		mask:     uint64(capacity - 1),
	}
}

func TestShmProducerWriteWrapAndDoorbell(t *testing.T) {
	p := newTestShmProducer(shmMinCapacity)
	atomic.StoreUint32(p.waitingPtr(), 1)

	msg := bytes.Repeat([]byte("a"), 12*1024)
	ring, ok := p.tryWrite(msg)
	if !ok || !ring {
		t.Fatalf("first write: ring=%v ok=%v, want true, true", ring, ok)
	}
	ring, ok = p.tryWrite(msg)
	if !ok || ring {
		t.Fatalf("second write: ring=%v ok=%v, want false, true", ring, ok)
	}
	// Oversized record (> cap/4) falls back cleanly.
	if _, ok := p.tryWrite(bytes.Repeat([]byte("b"), 20*1024)); ok {
		t.Fatal("expected oversized payload to fall back")
	}
	rp := atomic.LoadUint64(p.readPosPtr())
	wp := atomic.LoadUint64(p.writePosPtr())
	if wp <= rp {
		t.Fatalf("expected wp > rp, got wp=%d rp=%d", wp, rp)
	}
	rec1Len := binary.LittleEndian.Uint32(p.buf[shmHeaderSize : shmHeaderSize+4])
	if int(rec1Len) != len(msg) {
		t.Fatalf("rec1Len = %d, want %d", rec1Len, len(msg))
	}
	atomic.StoreUint64(p.readPosPtr(), wp)
	nearTail := uint64(shmMinCapacity - 24)
	atomic.StoreUint64(p.writePosPtr(), nearTail)
	atomic.StoreUint64(p.readPosPtr(), nearTail)
	if _, ok := p.tryWrite([]byte("wrapped-payload-1234567890")); !ok {
		t.Fatal("expected wrapped write to succeed")
	}
	marker := binary.LittleEndian.Uint32(p.buf[shmHeaderSize+nearTail : shmHeaderSize+nearTail+4])
	if marker != shmWrapMarker {
		t.Fatalf("wrap marker = 0x%x, want 0x%x", marker, shmWrapMarker)
	}
	if err := p.close(); err != nil {
		t.Fatalf("close error: %v", err)
	}
	if _, ok := p.tryWrite([]byte("after-close")); ok {
		t.Fatal("expected write after close to fail")
	}
	p.armDoorbell()
	if got := atomic.LoadUint32(p.waitingPtr()); got != 0 {
		t.Fatalf("armDoorbell after close set waiting=%d, want 0", got)
	}
}

func TestShmArmDoorbellAndControlFrameBypass(t *testing.T) {
	p := newTestShmProducer(shmMinCapacity)
	if ring, ok := p.tryWrite([]byte("first")); !ok || ring {
		t.Fatalf("first write: ring=%v ok=%v, want false, true", ring, ok)
	}
	p.armDoorbell()
	if ring, ok := p.tryWrite([]byte("second")); !ok || !ring {
		t.Fatalf("second write after armDoorbell: ring=%v ok=%v, want true, true", ring, ok)
	}
	if !isBinaryControlFrame(encodeBinaryControl(binCtrlShmReady, 0, nil)) {
		t.Fatal("expected binCtrlShmReady to be recognized as control frame")
	}
	if isBinaryControlFrame(encodeBinaryTraffic(1, 2, 3)) {
		t.Fatal("did not expect traffic frame to be classified as control frame")
	}
	_ = p.close()
}

func TestAttachShmRejectsInvalidPath(t *testing.T) {
	if _, err := attachShm("/etc/passwd"); err != errInvalidShmPath {
		t.Fatalf("err = %v, want %v", err, errInvalidShmPath)
	}
}

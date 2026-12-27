//go:build !android

package core

import (
	"encoding/binary"
	"errors"
	"path/filepath"
	"strings"
	"sync/atomic"
	"unsafe"
)

const (
	shmMagic          uint32 = 0x46435348
	shmVersion        uint32 = 1
	shmHeaderSize            = 256
	shmFlagsOffset           = 12
	shmWritePosOffset        = 64
	shmReadPosOffset         = 128
	shmWaitingOffset         = 192
	shmFlagClosed     uint32 = 1
	shmWrapMarker     uint32 = 0xFFFFFFFF
	shmFilePrefix            = "flclash-shm-"
	shmMinCapacity           = 64 * 1024
	shmMaxCapacity           = 16 * 1024 * 1024
)

var (
	errInvalidShmPath   = errors.New("invalid shm path")
	errInvalidShmHeader = errors.New("invalid shm header")
	binDoorbellFrame    = encodeBinaryControl(binCtrlDoorbell, 0, nil)
)

type shmProducer struct {
	buf      []byte
	capacity uint64
	mask     uint64
	unmap    func() error
	closed   atomic.Bool
}

func attachShm(path string) (*shmProducer, error) {
	if path == "" || !strings.HasPrefix(filepath.Base(path), shmFilePrefix) {
		return nil, errInvalidShmPath
	}
	buf, unmap, err := mapShmFile(path)
	if err != nil {
		return nil, err
	}
	if len(buf) < shmHeaderSize+shmMinCapacity {
		_ = unmap()
		return nil, errInvalidShmHeader
	}
	magic := binary.LittleEndian.Uint32(buf[0:4])
	version := binary.LittleEndian.Uint32(buf[4:8])
	capacity := uint64(binary.LittleEndian.Uint32(buf[8:12]))
	if magic != shmMagic ||
		version != shmVersion ||
		capacity < shmMinCapacity ||
		capacity > shmMaxCapacity ||
		capacity&(capacity-1) != 0 ||
		uint64(len(buf)) != uint64(shmHeaderSize)+capacity {
		_ = unmap()
		return nil, errInvalidShmHeader
	}
	removeShmFileAfterAttach(path)
	return &shmProducer{
		buf:      buf,
		capacity: capacity,
		mask:     capacity - 1,
		unmap:    unmap,
	}, nil
}

func (p *shmProducer) flagsPtr() *uint32 {
	return (*uint32)(unsafe.Pointer(&p.buf[shmFlagsOffset]))
}

func (p *shmProducer) writePosPtr() *uint64 {
	return (*uint64)(unsafe.Pointer(&p.buf[shmWritePosOffset]))
}

func (p *shmProducer) readPosPtr() *uint64 {
	return (*uint64)(unsafe.Pointer(&p.buf[shmReadPosOffset]))
}

func (p *shmProducer) waitingPtr() *uint32 {
	return (*uint32)(unsafe.Pointer(&p.buf[shmWaitingOffset]))
}

func (p *shmProducer) tryWrite(payload []byte) (shouldRing bool, ok bool) {
	if p == nil || len(payload) == 0 || p.closed.Load() {
		return false, false
	}
	if atomic.LoadUint32(p.flagsPtr())&shmFlagClosed != 0 {
		return false, false
	}
	recSize := (4 + uint64(len(payload)) + 7) &^ 7
	if recSize > p.capacity/4 {
		return false, false
	}
	wp := atomic.LoadUint64(p.writePosPtr())
	rp := atomic.LoadUint64(p.readPosPtr())
	if wp < rp || wp-rp > p.capacity {
		return false, false
	}
	free := p.capacity - (wp - rp)
	offset := wp & p.mask
	var pad uint64
	dataOff := offset
	if offset+recSize > p.capacity {
		pad = p.capacity - offset
		dataOff = 0
	}
	if pad+recSize > free {
		return false, false
	}
	data := p.buf[shmHeaderSize:]
	if pad > 0 {
		binary.LittleEndian.PutUint32(data[offset:offset+4], shmWrapMarker)
	}
	binary.LittleEndian.PutUint32(data[dataOff:dataOff+4], uint32(len(payload)))
	copy(data[dataOff+4:dataOff+4+uint64(len(payload))], payload)
	atomic.StoreUint64(p.writePosPtr(), wp+pad+recSize)
	// CAS guarantees at most one doorbell frame is emitted per consumer sleep cycle.
	if atomic.LoadUint32(p.waitingPtr()) == 1 && atomic.CompareAndSwapUint32(p.waitingPtr(), 1, 0) {
		return true, true
	}
	return false, true
}

func (p *shmProducer) armDoorbell() {
	if p == nil || p.closed.Load() {
		return
	}
	if atomic.LoadUint32(p.flagsPtr())&shmFlagClosed != 0 {
		return
	}
	atomic.StoreUint32(p.waitingPtr(), 1)
}

func (p *shmProducer) close() error {
	if p == nil || !p.closed.CompareAndSwap(false, true) {
		return nil
	}
	if len(p.buf) >= shmFlagsOffset+4 {
		atomic.StoreUint32(p.flagsPtr(), shmFlagClosed)
	}
	if p.unmap != nil {
		return p.unmap()
	}
	return nil
}

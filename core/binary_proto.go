package core

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"strconv"
	"sync"
)

const (
	binFrameMagic         byte = 0xF1
	binFrameVersion       byte = 1
	binFrameHeaderSize         = 8
	binKindResponseJSON   byte = 1
	binKindEventBatchJSON byte = 2
	binKindTrafficPair    byte = 3
	binKindConnDelta      byte = 4
	binKindControl        byte = 5
	binKindStatsDelta     byte = 6

	binFlagStateEvent byte = 1 << 0
	binFlagDeltaFull  byte = 1 << 0

	binCtrlShmAttach    byte = 1
	binCtrlShmReady     byte = 2
	binCtrlDoorbell     byte = 3
	binCtrlEnableBinary byte = 4
)

func parseUint32ID(id string) (uint32, bool) {
	if id == "" {
		return 0, false
	}
	v, err := strconv.ParseUint(id, 10, 32)
	if err != nil {
		return 0, false
	}
	return uint32(v), true
}

func isBinaryFrame(data []byte) bool {
	return len(data) >= binFrameHeaderSize && data[0] == binFrameMagic && data[1] == binFrameVersion
}

func isBinaryControlFrame(data []byte) bool {
	return isBinaryFrame(data) && data[2] == binKindControl
}

func encodeBinaryHeader(dst []byte, kind, flags byte, reqID uint32) {
	dst[0] = binFrameMagic
	dst[1] = binFrameVersion
	dst[2] = kind
	dst[3] = flags
	binary.LittleEndian.PutUint32(dst[4:8], reqID)
}

func encodeBinaryControl(flags byte, reqID uint32, payload []byte) []byte {
	out := make([]byte, binFrameHeaderSize+len(payload))
	encodeBinaryHeader(out[:binFrameHeaderSize], binKindControl, flags, reqID)
	copy(out[binFrameHeaderSize:], payload)
	return out
}

func encodeBinaryTraffic(reqID uint32, up, down int64) []byte {
	out := make([]byte, binFrameHeaderSize+16)
	encodeBinaryHeader(out[:binFrameHeaderSize], binKindTrafficPair, 0, reqID)
	binary.LittleEndian.PutUint64(out[8:16], uint64(up))
	binary.LittleEndian.PutUint64(out[16:24], uint64(down))
	return out
}

func encodeBinaryEventBatch(data []byte, isState bool) []byte {
	var flags byte
	if isState {
		flags = binFlagStateEvent
	}
	out := make([]byte, binFrameHeaderSize+len(data))
	encodeBinaryHeader(out[:binFrameHeaderSize], binKindEventBatchJSON, flags, 0)
	copy(out[binFrameHeaderSize:], data)
	return out
}

func encodeBinaryJSONResponse(reqID uint32, responseJSON []byte) []byte {
	out := make([]byte, binFrameHeaderSize+len(responseJSON))
	encodeBinaryHeader(out[:binFrameHeaderSize], binKindResponseJSON, 0, reqID)
	copy(out[binFrameHeaderSize:], responseJSON)
	return out
}

func encodeBinaryStatsDelta(payload []byte) []byte {
	out := make([]byte, binFrameHeaderSize+len(payload))
	encodeBinaryHeader(out[:binFrameHeaderSize], binKindStatsDelta, 0, 0)
	copy(out[binFrameHeaderSize:], payload)
	return out
}

const maxPooledJSONBufferCap = 256 * 1024

var binaryJSONBufferPool = sync.Pool{
	New: func() any {
		return new(bytes.Buffer)
	},
}

func encodeBinaryJSONWithHeader(kind, flags byte, reqID uint32, value any) ([]byte, error) {
	buf := binaryJSONBufferPool.Get().(*bytes.Buffer)
	buf.Reset()
	defer func() {
		if buf.Cap() <= maxPooledJSONBufferCap {
			buf.Reset()
			binaryJSONBufferPool.Put(buf)
		}
	}()
	var header [binFrameHeaderSize]byte
	encodeBinaryHeader(header[:], kind, flags, reqID)
	buf.Write(header[:])
	if err := json.NewEncoder(buf).Encode(value); err != nil {
		return nil, err
	}
	raw := buf.Bytes()
	if len(raw) > binFrameHeaderSize && raw[len(raw)-1] == '\n' {
		raw = raw[:len(raw)-1]
	}
	out := make([]byte, len(raw))
	copy(out, raw)
	return out, nil
}

func encodeBinaryConnectionsDelta(reqID uint32, delta *ConnectionsDelta) ([]byte, error) {
	if delta == nil {
		return nil, nil
	}
	var addedJSON []byte
	if len(delta.Added) > 0 {
		encoded, err := json.Marshal(delta.Added)
		if err != nil {
			return nil, err
		}
		addedJSON = encoded
	}
	size := binFrameHeaderSize + 8 + 1 + 4 + 8 + 4 + len(addedJSON) + 4 + 4
	for i := range delta.Updates {
		size += 2 + len(delta.Updates[i].ID) + 16
	}
	for i := range delta.Closed {
		size += 2 + len(delta.Closed[i])
	}
	out := make([]byte, size)
	encodeBinaryHeader(out[:binFrameHeaderSize], binKindConnDelta, 0, reqID)
	pos := binFrameHeaderSize
	binary.LittleEndian.PutUint64(out[pos:pos+8], delta.Epoch)
	pos += 8
	if delta.Full {
		out[pos] = binFlagDeltaFull
	}
	pos++
	binary.LittleEndian.PutUint32(out[pos:pos+4], uint32(delta.Total))
	pos += 4
	binary.LittleEndian.PutUint64(out[pos:pos+8], uint64(delta.ElapsedUs))
	pos += 8
	binary.LittleEndian.PutUint32(out[pos:pos+4], uint32(len(addedJSON)))
	pos += 4
	pos += copy(out[pos:], addedJSON)
	binary.LittleEndian.PutUint32(out[pos:pos+4], uint32(len(delta.Updates)))
	pos += 4
	for i := range delta.Updates {
		u := &delta.Updates[i]
		idLen := len(u.ID)
		if idLen > 0xFFFF {
			return nil, errBinaryIDTooLong
		}
		binary.LittleEndian.PutUint16(out[pos:pos+2], uint16(idLen))
		pos += 2
		pos += copy(out[pos:], u.ID)
		binary.LittleEndian.PutUint64(out[pos:pos+8], uint64(u.Upload))
		pos += 8
		binary.LittleEndian.PutUint64(out[pos:pos+8], uint64(u.Download))
		pos += 8
	}
	binary.LittleEndian.PutUint32(out[pos:pos+4], uint32(len(delta.Closed)))
	pos += 4
	for i := range delta.Closed {
		id := delta.Closed[i]
		idLen := len(id)
		if idLen > 0xFFFF {
			return nil, errBinaryIDTooLong
		}
		binary.LittleEndian.PutUint16(out[pos:pos+2], uint16(idLen))
		pos += 2
		pos += copy(out[pos:], id)
	}
	return out[:pos], nil
}

type binaryErr string

func (e binaryErr) Error() string { return string(e) }

const errBinaryIDTooLong binaryErr = "connection ID exceeds uint16 length"

func encodeBinaryResult(call *MethodCall, result any) ([]byte, bool) {
	reqID, ok := parseUint32ID(call.ID)
	if !ok {
		return nil, false
	}
	switch call.Method {
	case getTrafficMethod, getTotalTrafficMethod:
		if traffic, ok := result.(Traffic); ok {
			return encodeBinaryTraffic(reqID, traffic.Up, traffic.Down), true
		}
	case getConnectionsDeltaMethod:
		if delta, ok := result.(*ConnectionsDelta); ok && delta != nil {
			if encoded, err := encodeBinaryConnectionsDelta(reqID, delta); err == nil && encoded != nil {
				return encoded, true
			}
		}
	}
	return nil, false
}

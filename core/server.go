//go:build !android

package core

import (
	"bufio"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"sync"
	"sync/atomic"
	"time"
)

type ipcConn interface {
	io.ReadWriteCloser
	SetWriteDeadline(t time.Time) error
}

var (
	conn          ipcConn
	connMu        sync.Mutex
	writeMu       sync.Mutex
	writeBuf      []byte
	activeWriter  atomic.Pointer[ipcWriter]
	activeShm     atomic.Pointer[shmProducer]
	ipcBinaryMode atomic.Bool
)

const (
	maxIPCFrameSize      = 64 * 1024 * 1024
	maxCombinedFrameSize = 256 * 1024
	ipcReadBufferSize    = 16 * 1024
	ipcWriteTimeout      = 10 * time.Second
	ipcWriterQueueSize   = 64
	ipcReplyBurst        = 8
)

var deliveryFailureReported atomic.Bool

// logDeliveryError must not reach the mihomo logger: a log event is published
// to the log subscriber, batched, and handed back to send, so reporting a send
// failure through it feeds the failure straight back into itself.
func logDeliveryError(format string, args ...any) {
	if deliveryFailureReported.Swap(true) {
		return
	}
	fmt.Fprintf(os.Stderr, "[ERROR] "+format+"\n", args...)
}

func deliverEvent(data []byte) {
	deliverEventWithClass(data, false)
}

func eventBatchUsesBinary() bool {
	return ipcBinaryMode.Load()
}

func deliverEventWithClass(data []byte, isState bool) {
	if ipcBinaryMode.Load() {
		data = encodeBinaryEventBatch(data, isState)
	}
	deliverFramedEventWithClass(data, isState)
}

func deliverFramedEventWithClass(data []byte, isState bool) {
	if writer := activeWriter.Load(); writer != nil {
		if isState {
			writer.enqueueStateEvent(data)
		} else {
			writer.enqueueEvent(data)
		}
		return
	}
	send(data)
}

// The desktop core exits with its host connection, so it is always heard.
func hasEventListener() bool {
	return true
}

func writeFrame(w io.Writer, data []byte) (int, error) {
	return writeFrameWithBuffer(w, data, nil)
}

func writeFrameWithBuffer(w io.Writer, data []byte, scratch *[]byte) (int, error) {
	if len(data) > maxIPCFrameSize {
		return 0, fmt.Errorf("IPC frame exceeds %d bytes", maxIPCFrameSize)
	}
	if len(data) <= maxCombinedFrameSize {
		need := 4 + len(data)
		var buf []byte
		if scratch != nil {
			if cap(*scratch) < need {
				*scratch = make([]byte, need)
			}
			buf = (*scratch)[:need]
		} else {
			buf = make([]byte, need)
		}
		binary.LittleEndian.PutUint32(buf[:4], uint32(len(data)))
		copy(buf[4:], data)
		return writeAll(w, buf)
	}
	lenBuf := [4]byte{}
	binary.LittleEndian.PutUint32(lenBuf[:], uint32(len(data)))
	written, err := writeAll(w, lenBuf[:])
	if err != nil {
		return written, err
	}
	n, err := writeAll(w, data)
	return written + n, err
}

type resumingWriter struct {
	conn    ipcConn
	written int
}

func (writer *resumingWriter) Write(data []byte) (int, error) {
	accepted := 0
	for {
		n, err := writer.conn.Write(data[accepted:])
		accepted += n
		writer.written += n
		if err == nil {
			return accepted, nil
		}
		if accepted >= len(data) || !writer.resume(err) {
			return accepted, err
		}
	}
}

// A half-written frame is only in sync while this process keeps writing it,
// and a host the OS has suspended (Windows Modern Standby freezes the app but
// not a service's child) drains again whenever it wakes, so a stall is waited
// out for as long as it lasts. A dead host surfaces as a hard error instead.
func (writer *resumingWriter) resume(err error) bool {
	if writer.written == 0 || !isWriteTimeout(err) {
		return false
	}
	return writer.conn.SetWriteDeadline(time.Now().Add(ipcWriteTimeout)) == nil
}

// go-winio reports an expired deadline as its own ErrTimeout, which does not
// match os.ErrDeadlineExceeded; Timeout() is the contract every pipe shares.
func isWriteTimeout(err error) bool {
	var timeout interface{ Timeout() bool }
	return errors.As(err, &timeout) && timeout.Timeout()
}

func writeAll(w io.Writer, data []byte) (int, error) {
	written := 0
	for len(data) > 0 {
		n, err := w.Write(data)
		written += n
		if err != nil {
			return written, err
		}
		if n == 0 {
			return written, io.ErrShortWrite
		}
		data = data[n:]
	}
	return written, nil
}

func readFrame(r io.Reader) ([]byte, error) {
	lenBuf := [4]byte{}
	if _, err := io.ReadFull(r, lenBuf[:]); err != nil {
		return nil, err
	}
	length := binary.LittleEndian.Uint32(lenBuf[:])
	if length > maxIPCFrameSize {
		return nil, fmt.Errorf("IPC frame exceeds %d bytes", maxIPCFrameSize)
	}
	data := make([]byte, int(length))
	if _, err := io.ReadFull(r, data); err != nil {
		return nil, err
	}
	return data, nil
}

func send(data []byte) {
	writeMu.Lock()
	defer writeMu.Unlock()

	connMu.Lock()
	c := conn
	connMu.Unlock()

	if c == nil {
		logDeliveryError("send conn nil")
		return
	}
	var doorbellProducer *shmProducer
	if !isBinaryControlFrame(data) {
		if p := activeShm.Load(); p != nil {
			if shouldRing, ok := p.tryWrite(data); ok {
				if deliveryFailureReported.Load() {
					deliveryFailureReported.Store(false)
				}
				if !shouldRing {
					return
				}
				doorbellProducer = p
				data = binDoorbellFrame
			}
		}
	}
	if err := c.SetWriteDeadline(time.Now().Add(ipcWriteTimeout)); err != nil {
		logDeliveryError("server write deadline error: %v", err)
	}
	written, err := writeFrameWithBuffer(&resumingWriter{conn: c}, data, &writeBuf)
	if err == nil {
		if deliveryFailureReported.Load() {
			deliveryFailureReported.Store(false)
		}
		return
	}
	if written == 0 {
		if doorbellProducer != nil {
			doorbellProducer.armDoorbell()
		}
		logDeliveryError("server write error, dropped one frame: %v", err)
		return
	}
	logDeliveryError("server write error after %d bytes: %v", written, err)
	connMu.Lock()
	if conn == c {
		conn = nil
	}
	connMu.Unlock()
	_ = c.Close()
}

// Serializes writes on a single pipe while draining RPC replies before event batches.
type ipcWriter struct {
	replyCh      chan []byte
	stateEventCh chan []byte
	eventCh      chan []byte
	stopCh       chan struct{}
	doneCh       chan struct{}
	stopOnce     sync.Once
	write        func([]byte)
}

func newIPCWriter(write func([]byte)) *ipcWriter {
	w := &ipcWriter{
		replyCh:      make(chan []byte, ipcWriterQueueSize),
		stateEventCh: make(chan []byte, ipcWriterQueueSize),
		eventCh:      make(chan []byte, ipcWriterQueueSize),
		stopCh:       make(chan struct{}),
		doneCh:       make(chan struct{}),
		write:        write,
	}
	go w.run()
	return w
}

func (w *ipcWriter) enqueueReply(data []byte) {
	w.enqueue(w.replyCh, data)
}

func (w *ipcWriter) enqueueStateEvent(data []byte) {
	w.enqueue(w.stateEventCh, data)
}

func (w *ipcWriter) enqueueEvent(data []byte) {
	for attempt := 0; attempt < 4; attempt++ {
		select {
		case w.eventCh <- data:
			return
		case <-w.stopCh:
			return
		default:
		}
		select {
		case <-w.eventCh:
		default:
		}
	}
}

func (w *ipcWriter) enqueue(ch chan []byte, data []byte) {
	select {
	case ch <- data:
	case <-w.stopCh:
	}
}

func (w *ipcWriter) run() {
	defer close(w.doneCh)
	replyBurst := 0
	for {
		select {
		case <-w.stopCh:
			return
		default:
		}
		if replyBurst >= ipcReplyBurst {
			replyBurst = 0
			select {
			case frame := <-w.stateEventCh:
				w.write(frame)
				continue
			case frame := <-w.eventCh:
				w.write(frame)
				continue
			default:
			}
		}
		select {
		case frame := <-w.replyCh:
			replyBurst++
			w.write(frame)
			continue
		default:
		}
		select {
		case frame := <-w.stateEventCh:
			replyBurst = 0
			w.write(frame)
			continue
		default:
		}
		select {
		case <-w.stopCh:
			return
		case frame := <-w.replyCh:
			replyBurst++
			w.write(frame)
		case frame := <-w.stateEventCh:
			replyBurst = 0
			w.write(frame)
		case frame := <-w.eventCh:
			replyBurst = 0
			w.write(frame)
		}
	}
}

func (w *ipcWriter) close() {
	w.stopOnce.Do(func() { close(w.stopCh) })
	<-w.doneCh
}

func StartServer(arg string) {
	dialed, err := dial(arg)
	if err != nil {
		panic(err.Error())
	}
	serve(dialed)
}

func setActiveShm(next *shmProducer) {
	writeMu.Lock()
	prev := activeShm.Swap(next)
	writeMu.Unlock()
	if prev != nil {
		_ = prev.close()
	}
}

func serve(dialed ipcConn) {
	defer releaseOnExit()
	writer := newIPCWriter(send)
	ipcBinaryMode.Store(false)
	setActiveShm(nil)
	connMu.Lock()
	conn = dialed
	deliveryFailureReported.Store(false)
	connMu.Unlock()
	activeWriter.Store(writer)
	defer func() {
		ipcBinaryMode.Store(false)
		activeWriter.CompareAndSwap(writer, nil)
		connMu.Lock()
		c := conn
		conn = nil
		connMu.Unlock()
		if c != nil {
			_ = c.Close()
		}
		writer.close()
		setActiveShm(nil)
	}()

	reader := bufio.NewReaderSize(dialed, ipcReadBufferSize)
	for {
		data, err := readFrame(reader)
		if err != nil {
			if err != io.EOF {
				logError("server read error: %v", err)
			}
			return
		}
		if isBinaryFrame(data) {
			if data[2] == binKindControl {
				switch data[3] {
				case binCtrlEnableBinary:
					ipcBinaryMode.Store(true)
				case binCtrlShmAttach:
					if ipcBinaryMode.Load() {
						if p, err := attachShm(string(data[binFrameHeaderSize:])); err == nil {
							setActiveShm(p)
							writer.enqueueReply(encodeBinaryControl(binCtrlShmReady, 0, nil))
						} else {
							logError("attach shm failed: %v", err)
						}
					}
				}
			}
			continue
		}

		call := &MethodCall{}
		if err := json.Unmarshal(data, call); err != nil {
			logError("server unmarshal error: %v (data: %q)", err, data)
			continue
		}

		dispatchMethodCallMode(call, ipcBinaryMode.Load(), writer.enqueueReply)
	}
}

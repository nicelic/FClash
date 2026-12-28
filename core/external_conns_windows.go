//go:build windows

package core

import (
	"encoding/binary"
	"net/netip"
	"os"
	"syscall"
	"unsafe"

	"github.com/metacubex/mihomo/log"
)

const (
	winAFInet                   = 2
	winTCPTableOwnerPIDConns    = 4
	winErrInsufficientBuffer    = 122
	winErrAccessDenied          = 5
	winErrNotSupported          = 50
	winErrInvalidParameter      = 87
	winErrMRMidNotFound         = 317
	winErrNotFound              = 1168
	winMIBTCPStateSynSent       = 3
	winMIBTCPStateLastAck       = 10
	winMIBTCPStateDeleteTCB     = 12
	winMIBTCPRowOwnerPIDSize    = 24
	winMaxTCPTableQueryAttempts = 5
)

type winMIBTCPRowOwnerPID struct {
	state      uint32
	localAddr  uint32
	localPort  uint32
	remoteAddr uint32
	remotePort uint32
	owningPID  uint32
	localIP    netip.Addr
	remoteIP   netip.Addr
}

type winMIBTCPRow struct {
	state      uint32
	localAddr  uint32
	localPort  uint32
	remoteAddr uint32
	remotePort uint32
}

var (
	winIPHelpAPI           = syscall.NewLazyDLL("iphlpapi.dll")
	winGetExtendedTCPTable = winIPHelpAPI.NewProc("GetExtendedTcpTable")
	winSetTCPEntry         = winIPHelpAPI.NewProc("SetTcpEntry")
)

func closeOSExternalConnections(excluded []netip.Prefix) {
	if err := winGetExtendedTCPTable.Find(); err != nil {
		log.Debugln("skip closing external IPv4 TCP connections: %v", err)
		return
	}
	if err := winSetTCPEntry.Find(); err != nil {
		log.Debugln("skip closing external IPv4 TCP connections: %v", err)
		return
	}

	buf, err := queryWindowsIPv4TCPTable()
	if err != nil {
		log.Debugln("query IPv4 TCP table failed: %v", err)
		return
	}
	rows := parseWindowsTCPTable(buf)
	targets := selectWindowsTCPTargets(rows, uint32(os.Getpid()), excluded)
	if len(targets) == 0 {
		return
	}

	closed := 0
	failed := 0
	for i := range targets {
		killRow := targets[i]
		r1, _, _ := winSetTCPEntry.Call(uintptr(unsafe.Pointer(&killRow)))
		switch r1 {
		case 0:
			closed++
		case winErrAccessDenied, winErrNotSupported:
			log.Warnln("stop closing external IPv4 TCP connections: SetTcpEntry returned %d", r1)
			return
		case winErrInvalidParameter, winErrMRMidNotFound, winErrNotFound:
		default:
			failed++
		}
	}
	if closed > 0 || failed > 0 {
		log.Debugln("closed %d external IPv4 TCP connection(s) after TUN start (%d failed)", closed, failed)
	}
}

func queryWindowsIPv4TCPTable() ([]byte, error) {
	var size uint32
	var buf []byte
	for attempt := 0; attempt < winMaxTCPTableQueryAttempts; attempt++ {
		var ptr uintptr
		if len(buf) > 0 {
			ptr = uintptr(unsafe.Pointer(&buf[0]))
		}
		r1, _, _ := winGetExtendedTCPTable.Call(
			ptr,
			uintptr(unsafe.Pointer(&size)),
			0,
			winAFInet,
			winTCPTableOwnerPIDConns,
			0,
		)
		if r1 == 0 {
			if int(size) < len(buf) {
				return buf[:size], nil
			}
			return buf, nil
		}
		if r1 != winErrInsufficientBuffer || size == 0 {
			return nil, syscall.Errno(r1)
		}
		buf = make([]byte, size)
	}
	return nil, syscall.Errno(winErrInsufficientBuffer)
}

func parseWindowsTCPTable(buf []byte) []winMIBTCPRowOwnerPID {
	if len(buf) < 4 {
		return nil
	}
	count := binary.NativeEndian.Uint32(buf[:4])
	maxCount := uint32((len(buf) - 4) / winMIBTCPRowOwnerPIDSize)
	if count > maxCount {
		count = maxCount
	}
	rows := make([]winMIBTCPRowOwnerPID, 0, count)
	for i := uint32(0); i < count; i++ {
		off := 4 + int(i)*winMIBTCPRowOwnerPIDSize
		entry := buf[off : off+winMIBTCPRowOwnerPIDSize]
		rows = append(rows, winMIBTCPRowOwnerPID{
			state:      binary.NativeEndian.Uint32(entry[0:4]),
			localAddr:  binary.NativeEndian.Uint32(entry[4:8]),
			localPort:  binary.NativeEndian.Uint32(entry[8:12]),
			remoteAddr: binary.NativeEndian.Uint32(entry[12:16]),
			remotePort: binary.NativeEndian.Uint32(entry[16:20]),
			owningPID:  binary.NativeEndian.Uint32(entry[20:24]),
			localIP:    netip.AddrFrom4([4]byte(entry[4:8])),
			remoteIP:   netip.AddrFrom4([4]byte(entry[12:16])),
		})
	}
	return rows
}

func selectWindowsTCPTargets(rows []winMIBTCPRowOwnerPID, selfPID uint32, excluded []netip.Prefix) []winMIBTCPRow {
	targets := make([]winMIBTCPRow, 0)
	for _, row := range rows {
		if row.owningPID == selfPID {
			continue
		}
		if row.state < winMIBTCPStateSynSent || row.state > winMIBTCPStateLastAck {
			continue
		}
		if row.localIP.IsLoopback() || shouldSkipExternalRemote(row.remoteIP, excluded) {
			continue
		}
		targets = append(targets, winMIBTCPRow{
			state:      winMIBTCPStateDeleteTCB,
			localAddr:  row.localAddr,
			localPort:  row.localPort,
			remoteAddr: row.remoteAddr,
			remotePort: row.remotePort,
		})
	}
	return targets
}

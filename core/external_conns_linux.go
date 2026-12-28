//go:build linux && !android

package core

import (
	"encoding/binary"
	"errors"
	"net/netip"
	"os"
	"strconv"
	"strings"
	"syscall"

	"github.com/metacubex/mihomo/log"
)

const (
	linuxNetlinkSockDiag  = 4
	linuxSockDiagByFamily = 20
	linuxSockDestroy      = 21
	linuxNlmFRequest      = 0x1
	linuxNlmFAck          = 0x4
	linuxNlmFDump         = 0x300
	linuxNlmsgNoop        = 1
	linuxNlmsgError       = 2
	linuxNlmsgDone        = 3
	linuxNlmsgOverrun     = 4
	linuxNlmsgHdrLen      = 16
	linuxInetDiagReqV2Len = 56
	linuxInetDiagMsgLen   = 72
	linuxTCPTimeWait      = 6
	linuxTCPClose         = 7
	linuxTCPListen        = 10
	linuxTCPEstablished   = 1
	linuxActiveTCPMask    = (1 << 1) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 5) | (1 << 8) | (1 << 9) | (1 << 11)
	linuxConnectedUDPMask = 1 << linuxTCPEstablished
	linuxNetlinkBufSize   = 64 * 1024
)

type linuxDiagTarget struct {
	family   uint8
	protocol uint8
	state    uint8
	dport    uint16
	src      netip.Addr
	dst      netip.Addr
	inode    uint64
	sockID   [48]byte
}

func closeOSExternalConnections(excluded []netip.Prefix) {
	fd, err := syscall.Socket(syscall.AF_NETLINK, syscall.SOCK_DGRAM|syscall.SOCK_CLOEXEC, linuxNetlinkSockDiag)
	if err != nil {
		log.Debugln("skip closing external sockets via SOCK_DIAG: %v", err)
		return
	}
	defer func() { _ = syscall.Close(fd) }()

	_ = syscall.SetsockoptTimeval(fd, syscall.SOL_SOCKET, syscall.SO_RCVTIMEO, &syscall.Timeval{Sec: 1})
	if err := syscall.Bind(fd, &syscall.SockaddrNetlink{Family: syscall.AF_NETLINK}); err != nil {
		log.Debugln("bind NETLINK_SOCK_DIAG failed: %v", err)
		return
	}

	buf := make([]byte, linuxNetlinkBufSize)
	selfInodes := collectSelfSocketInodes()
	queries := []struct {
		family   uint8
		protocol uint8
		states   uint32
	}{
		{syscall.AF_INET, syscall.IPPROTO_TCP, linuxActiveTCPMask},
		{syscall.AF_INET6, syscall.IPPROTO_TCP, linuxActiveTCPMask},
		{syscall.AF_INET, syscall.IPPROTO_UDP, linuxConnectedUDPMask},
		{syscall.AF_INET6, syscall.IPPROTO_UDP, linuxConnectedUDPMask},
	}

	var seq uint32
	var allTargets []linuxDiagTarget
	for _, query := range queries {
		seq++
		dumped, dumpErr := dumpLinuxDiagSockets(fd, buf, seq, query.family, query.protocol, query.states)
		if dumpErr != nil && !shouldIgnoreNetlinkErr(dumpErr) {
			log.Debugln("SOCK_DIAG dump failed (family=%d proto=%d): %v", query.family, query.protocol, dumpErr)
			continue
		}
		allTargets = append(allTargets, dumped...)
	}

	targets := selectLinuxDiagTargets(allTargets, selfInodes, excluded)
	if len(targets) == 0 {
		return
	}

	closed := 0
	failed := 0
	unsupported := make(map[uint8]bool)
	for _, target := range targets {
		if unsupported[target.protocol] {
			continue
		}
		seq++
		err := destroyLinuxDiagSocket(fd, buf, seq, target)
		if err == nil {
			closed++
			continue
		}
		if isUnsupportedNetlinkErr(err) {
			unsupported[target.protocol] = true
			continue
		}
		if isGoneNetlinkErr(err) {
			continue
		}
		failed++
	}
	if closed > 0 || failed > 0 {
		log.Debugln("closed %d external socket(s) after TUN start (%d failed)", closed, failed)
	}
}

func dumpLinuxDiagSockets(fd int, buf []byte, seq uint32, family, protocol uint8, states uint32) ([]linuxDiagTarget, error) {
	var sockID [48]byte
	for i := 40; i < 48; i++ {
		sockID[i] = 0xff
	}
	req := buildInetDiagReqV2(linuxSockDiagByFamily, linuxNlmFRequest|linuxNlmFDump, seq, family, protocol, states, sockID)
	dest := &syscall.SockaddrNetlink{Family: syscall.AF_NETLINK}
	if err := syscall.Sendto(fd, req, 0, dest); err != nil {
		return nil, err
	}

	var targets []linuxDiagTarget
	for {
		n, _, err := syscall.Recvfrom(fd, buf, 0)
		if errors.Is(err, syscall.EINTR) {
			continue
		}
		if err != nil {
			return targets, err
		}
		batch, done, parseErr := parseInetDiagMessages(buf[:n], seq, protocol)
		targets = append(targets, batch...)
		if parseErr != nil {
			return targets, parseErr
		}
		if done {
			return targets, nil
		}
	}
}

func destroyLinuxDiagSocket(fd int, buf []byte, seq uint32, target linuxDiagTarget) error {
	req := buildInetDiagReqV2(
		linuxSockDestroy,
		linuxNlmFRequest|linuxNlmFAck,
		seq,
		target.family,
		target.protocol,
		1<<target.state,
		target.sockID,
	)
	dest := &syscall.SockaddrNetlink{Family: syscall.AF_NETLINK}
	if err := syscall.Sendto(fd, req, 0, dest); err != nil {
		return err
	}

	for {
		n, _, err := syscall.Recvfrom(fd, buf, 0)
		if errors.Is(err, syscall.EINTR) {
			continue
		}
		if err != nil {
			return err
		}
		if ackErr, matched := matchNetlinkAck(buf[:n], seq); matched {
			return ackErr
		}
	}
}

func buildInetDiagReqV2(msgType, flags uint16, seq uint32, family, protocol uint8, states uint32, sockID [48]byte) []byte {
	req := make([]byte, linuxNlmsgHdrLen+linuxInetDiagReqV2Len)
	binary.NativeEndian.PutUint32(req[0:4], uint32(len(req)))
	binary.NativeEndian.PutUint16(req[4:6], msgType)
	binary.NativeEndian.PutUint16(req[6:8], flags)
	binary.NativeEndian.PutUint32(req[8:12], seq)
	req[16] = family
	req[17] = protocol
	binary.NativeEndian.PutUint32(req[20:24], states)
	copy(req[24:72], sockID[:])
	return req
}

func parseInetDiagMessages(buf []byte, seq uint32, protocol uint8) ([]linuxDiagTarget, bool, error) {
	var targets []linuxDiagTarget
	for offset := 0; offset+linuxNlmsgHdrLen <= len(buf); {
		msgLen := int(binary.NativeEndian.Uint32(buf[offset : offset+4]))
		msgType := binary.NativeEndian.Uint16(buf[offset+4 : offset+6])
		msgSeq := binary.NativeEndian.Uint32(buf[offset+8 : offset+12])
		if msgLen < linuxNlmsgHdrLen || offset+msgLen > len(buf) {
			break
		}
		step := nlmsgAlign(msgLen)
		if msgSeq != seq {
			if step <= 0 || offset+step > len(buf) {
				break
			}
			offset += step
			continue
		}
		payload := buf[offset+linuxNlmsgHdrLen : offset+msgLen]
		switch msgType {
		case linuxNlmsgNoop:
		case linuxNlmsgDone, linuxNlmsgOverrun:
			return targets, true, nil
		case linuxNlmsgError:
			if len(payload) >= 4 {
				code := int32(binary.NativeEndian.Uint32(payload[0:4]))
				if code != 0 {
					return targets, true, syscall.Errno(-code)
				}
			}
			return targets, true, nil
		case linuxSockDiagByFamily:
			if len(payload) < linuxInetDiagMsgLen {
				break
			}
			family := payload[0]
			var src, dst netip.Addr
			switch family {
			case syscall.AF_INET:
				src = netip.AddrFrom4([4]byte(payload[8:12]))
				dst = netip.AddrFrom4([4]byte(payload[24:28]))
			case syscall.AF_INET6:
				src = netip.AddrFrom16([16]byte(payload[8:24]))
				dst = netip.AddrFrom16([16]byte(payload[24:40]))
			default:
				break
			}
			if !src.IsValid() || !dst.IsValid() {
				break
			}
			var sockID [48]byte
			copy(sockID[:], payload[4:52])
			targets = append(targets, linuxDiagTarget{
				family:   family,
				protocol: protocol,
				state:    payload[1],
				dport:    binary.BigEndian.Uint16(payload[6:8]),
				src:      src,
				dst:      dst,
				inode:    uint64(binary.NativeEndian.Uint32(payload[68:72])),
				sockID:   sockID,
			})
		}
		if step <= 0 || offset+step > len(buf) {
			break
		}
		offset += step
	}
	return targets, false, nil
}

func matchNetlinkAck(buf []byte, seq uint32) (error, bool) {
	for offset := 0; offset+linuxNlmsgHdrLen <= len(buf); {
		msgLen := int(binary.NativeEndian.Uint32(buf[offset : offset+4]))
		msgType := binary.NativeEndian.Uint16(buf[offset+4 : offset+6])
		msgSeq := binary.NativeEndian.Uint32(buf[offset+8 : offset+12])
		if msgLen < linuxNlmsgHdrLen || offset+msgLen > len(buf) {
			break
		}
		if msgType == linuxNlmsgError && msgSeq == seq {
			payload := buf[offset+linuxNlmsgHdrLen : offset+msgLen]
			if len(payload) >= 4 {
				code := int32(binary.NativeEndian.Uint32(payload[0:4]))
				if code != 0 {
					return syscall.Errno(-code), true
				}
			}
			return nil, true
		}
		step := nlmsgAlign(msgLen)
		if step <= 0 || offset+step > len(buf) {
			break
		}
		offset += step
	}
	return nil, false
}

func selectLinuxDiagTargets(targets []linuxDiagTarget, selfInodes map[uint64]struct{}, excluded []netip.Prefix) []linuxDiagTarget {
	selected := make([]linuxDiagTarget, 0)
	for _, target := range targets {
		if _, owned := selfInodes[target.inode]; owned {
			continue
		}
		if target.dport == 0 {
			continue
		}
		if target.protocol == syscall.IPPROTO_TCP {
			if target.state == linuxTCPTimeWait || target.state == linuxTCPClose || target.state == linuxTCPListen {
				continue
			}
		} else if target.protocol == syscall.IPPROTO_UDP {
			if target.state != linuxTCPEstablished {
				continue
			}
		}
		if target.src.Unmap().IsLoopback() || shouldSkipExternalRemote(target.dst, excluded) {
			continue
		}
		selected = append(selected, target)
	}
	return selected
}

func collectSelfSocketInodes() map[uint64]struct{} {
	entries, err := os.ReadDir("/proc/self/fd")
	if err != nil {
		return nil
	}
	inodes := make(map[uint64]struct{}, len(entries))
	for _, entry := range entries {
		link, err := os.Readlink("/proc/self/fd/" + entry.Name())
		if err != nil {
			continue
		}
		if inode, ok := parseSocketInode(link); ok {
			inodes[inode] = struct{}{}
		}
	}
	return inodes
}

func parseSocketInode(link string) (uint64, bool) {
	if !strings.HasPrefix(link, "socket:[") || !strings.HasSuffix(link, "]") {
		return 0, false
	}
	raw := link[len("socket:[") : len(link)-1]
	inode, err := strconv.ParseUint(raw, 10, 64)
	if err != nil {
		return 0, false
	}
	return inode, true
}

func nlmsgAlign(n int) int {
	return (n + 3) &^ 3
}

func isUnsupportedNetlinkErr(err error) bool {
	return errors.Is(err, syscall.EOPNOTSUPP) ||
		errors.Is(err, syscall.EPERM) ||
		errors.Is(err, syscall.EACCES) ||
		errors.Is(err, syscall.EAFNOSUPPORT) ||
		errors.Is(err, syscall.EPROTONOSUPPORT)
}

func isGoneNetlinkErr(err error) bool {
	return errors.Is(err, syscall.ENOENT) || errors.Is(err, syscall.ESRCH)
}

func shouldIgnoreNetlinkErr(err error) bool {
	return isUnsupportedNetlinkErr(err) ||
		isGoneNetlinkErr(err) ||
		errors.Is(err, syscall.EAGAIN) ||
		errors.Is(err, syscall.EWOULDBLOCK)
}

//go:build linux && !android

package core

import (
	"encoding/binary"
	"net/netip"
	"syscall"
	"testing"
)

func buildTestDiagMsg(seq uint32, family, state uint8, dport uint16, src, dst netip.Addr, inode uint32) []byte {
	msg := make([]byte, linuxNlmsgHdrLen+linuxInetDiagMsgLen)
	binary.NativeEndian.PutUint32(msg[0:4], uint32(len(msg)))
	binary.NativeEndian.PutUint16(msg[4:6], linuxSockDiagByFamily)
	binary.NativeEndian.PutUint32(msg[8:12], seq)
	payload := msg[linuxNlmsgHdrLen:]
	payload[0] = family
	payload[1] = state
	binary.BigEndian.PutUint16(payload[6:8], dport)
	if family == syscall.AF_INET {
		s := src.As4()
		d := dst.As4()
		copy(payload[8:12], s[:])
		copy(payload[24:28], d[:])
	} else {
		s := src.As16()
		d := dst.As16()
		copy(payload[8:24], s[:])
		copy(payload[24:40], d[:])
	}
	binary.NativeEndian.PutUint32(payload[68:72], inode)
	return msg
}

func TestParseAndSelectLinuxDiagTargets(t *testing.T) {
	const seq = uint32(3)
	var raw []byte
	raw = append(raw, buildTestDiagMsg(
		seq-1, syscall.AF_INET, linuxTCPEstablished, 443,
		netip.MustParseAddr("192.168.1.11"), netip.MustParseAddr("9.9.9.9"), 999,
	)...)
	raw = append(raw, buildTestDiagMsg(
		seq, syscall.AF_INET, linuxTCPEstablished, 443,
		netip.MustParseAddr("192.168.1.11"), netip.MustParseAddr("1.1.1.1"), 101,
	)...)
	raw = append(raw, buildTestDiagMsg(
		seq, syscall.AF_INET, linuxTCPEstablished, 443,
		netip.MustParseAddr("192.168.1.11"), netip.MustParseAddr("8.8.8.8"), 202,
	)...)
	raw = append(raw, buildTestDiagMsg(
		seq, syscall.AF_INET6, linuxTCPEstablished, 443,
		netip.MustParseAddr("2001:db8::1"), netip.MustParseAddr("2606:4700:4700::1111"), 303,
	)...)
	raw = append(raw, buildTestDiagMsg(
		seq, syscall.AF_INET, linuxTCPListen, 8080,
		netip.MustParseAddr("0.0.0.0"), netip.MustParseAddr("0.0.0.0"), 404,
	)...)
	raw = append(raw, buildTestDiagMsg(
		seq, syscall.AF_INET, linuxTCPEstablished, 443,
		netip.MustParseAddr("192.168.1.11"), netip.MustParseAddr("192.168.1.1"), 505,
	)...)
	done := make([]byte, linuxNlmsgHdrLen)
	binary.NativeEndian.PutUint32(done[0:4], uint32(len(done)))
	binary.NativeEndian.PutUint16(done[4:6], linuxNlmsgDone)
	binary.NativeEndian.PutUint32(done[8:12], seq)
	raw = append(raw, done...)

	targets, isDone, err := parseInetDiagMessages(raw, seq, syscall.IPPROTO_TCP)
	if err != nil || !isDone {
		t.Fatalf("parseInetDiagMessages = (done=%v, err=%v), want (true, nil)", isDone, err)
	}
	if len(targets) != 5 {
		t.Fatalf("len(targets) = %d, want 5", len(targets))
	}

	selfInodes := map[uint64]struct{}{202: {}}
	selected := selectLinuxDiagTargets(targets, selfInodes, defaultExcludedPrefixes)
	if len(selected) != 2 {
		t.Fatalf("len(selected) = %d, want 2: %+v", len(selected), selected)
	}
	if selected[0].inode != 101 || selected[1].inode != 303 {
		t.Errorf("selected inodes = [%d, %d], want [101, 303]", selected[0].inode, selected[1].inode)
	}
}

func TestSelectLinuxDiagUDPOnlyKeepsConnectedExternal(t *testing.T) {
	targets := []linuxDiagTarget{
		{
			family: syscall.AF_INET, protocol: syscall.IPPROTO_UDP,
			state: linuxTCPEstablished, dport: 443,
			src: netip.MustParseAddr("192.168.1.11"), dst: netip.MustParseAddr("1.1.1.1"), inode: 1,
		},
		{
			family: syscall.AF_INET, protocol: syscall.IPPROTO_UDP,
			state: linuxTCPClose, dport: 443,
			src: netip.MustParseAddr("192.168.1.11"), dst: netip.MustParseAddr("1.1.1.1"), inode: 2,
		},
		{
			family: syscall.AF_INET, protocol: syscall.IPPROTO_UDP,
			state: linuxTCPEstablished, dport: 0,
			src: netip.MustParseAddr("192.168.1.11"), dst: netip.MustParseAddr("1.1.1.1"), inode: 3,
		},
	}
	selected := selectLinuxDiagTargets(targets, nil, defaultExcludedPrefixes)
	if len(selected) != 1 || selected[0].inode != 1 {
		t.Fatalf("selected = %+v, want only inode 1", selected)
	}
}

func TestParseSocketInode(t *testing.T) {
	if inode, ok := parseSocketInode("socket:[12345]"); !ok || inode != 12345 {
		t.Fatalf("parseSocketInode = (%d, %v), want (12345, true)", inode, ok)
	}
	if _, ok := parseSocketInode("/dev/null"); ok {
		t.Fatal("parseSocketInode unexpectedly matched /dev/null")
	}
}

func TestBuildInetDiagReqV2Layout(t *testing.T) {
	var sockID [48]byte
	sockID[40] = 0xff
	req := buildInetDiagReqV2(linuxSockDestroy, linuxNlmFRequest|linuxNlmFAck, 7, syscall.AF_INET6, syscall.IPPROTO_UDP, 1<<linuxTCPEstablished, sockID)
	if len(req) != 72 {
		t.Fatalf("len(req) = %d, want 72", len(req))
	}
	if req[16] != syscall.AF_INET6 || req[17] != syscall.IPPROTO_UDP {
		t.Fatalf("family/protocol = (%d, %d), want (%d, %d)", req[16], req[17], syscall.AF_INET6, syscall.IPPROTO_UDP)
	}
	if req[64] != 0xff {
		t.Fatalf("cookie byte = %x, want ff", req[64])
	}
}

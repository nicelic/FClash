//go:build android && cgo

package main

/*
#include "jni_bridge.h"
*/
import "C"

import (
	"core"
	"encoding/binary"
	"net"
	"unsafe"
)

type rawTunCallbacks struct{}

func packAddrRaw(addr net.Addr) (hi, lo int64, ipLen, port int32) {
	var ip net.IP
	switch typed := addr.(type) {
	case *net.TCPAddr:
		ip = typed.IP
		port = int32(typed.Port)
	case *net.UDPAddr:
		ip = typed.IP
		port = int32(typed.Port)
	default:
		return 0, 0, 0, 0
	}
	if v4 := ip.To4(); v4 != nil {
		return 0, int64(binary.BigEndian.Uint32(v4)), 4, port
	}
	if v16 := ip.To16(); v16 != nil {
		return int64(binary.BigEndian.Uint64(v16[:8])), int64(binary.BigEndian.Uint64(v16[8:16])), 16, port
	}
	return 0, 0, 0, port
}

func (rawTunCallbacks) Protect(fd int) bool {
	return C.clash_jni_protect(C.int32_t(fd)) != 0
}

func (rawTunCallbacks) ResolveUid(int, string, string) int {
	return -1
}

func (rawTunCallbacks) ResolveUidRaw(protocol int, source, target net.Addr) int {
	sHi, sLo, sLen, sPort := packAddrRaw(source)
	dHi, dLo, dLen, dPort := packAddrRaw(target)
	if sLen == 0 || dLen == 0 {
		return -1
	}
	return int(C.clash_jni_resolve_uid_raw(
		C.int32_t(protocol),
		C.int64_t(sHi),
		C.int64_t(sLo),
		C.int32_t(sLen),
		C.int32_t(sPort),
		C.int64_t(dHi),
		C.int64_t(dLo),
		C.int32_t(dLen),
		C.int32_t(dPort),
	))
}

func (rawTunCallbacks) ResolvePackage(uid int) string {
	var buf [256]byte
	n := C.clash_jni_resolve_package(
		C.int32_t(uid),
		(*C.char)(unsafe.Pointer(&buf[0])),
		C.int32_t(len(buf)),
	)
	if n <= 0 {
		return ""
	}
	return string(buf[:n])
}

//export clash_invoke_method
func clash_invoke_method(
	reqID C.uint64_t,
	data *C.uint8_t,
	dataLen C.int32_t,
	binaryMode C.uint8_t,
	cb C.uintptr_t,
	ctx C.int64_t,
) {
	var req []byte
	if data != nil && dataLen > 0 {
		req = C.GoBytes(unsafe.Pointer(data), dataLen)
	}
	core.InvokeMethodBytesMode(req, binaryMode != 0, func(resp []byte) {
		if len(resp) == 0 {
			C.clash_call_reply(cb, ctx, reqID, nil, 0)
			return
		}
		ptr := (*C.uint8_t)(C.CBytes(resp))
		C.clash_call_reply(cb, ctx, reqID, ptr, C.int32_t(len(resp)))
	})
}

//export clash_set_event_listener
func clash_set_event_listener(cb C.uintptr_t, ctx C.int64_t) {
	if cb == 0 {
		core.SetEventListenerBinary(false, nil)
		return
	}
	core.SetEventListenerBinary(true, func(data []byte) {
		if len(data) == 0 {
			return
		}
		ptr := (*C.uint8_t)(C.CBytes(data))
		C.clash_call_event(cb, ctx, ptr, C.int32_t(len(data)))
	})
}

//export clash_set_stats_listener
func clash_set_stats_listener(cb C.uintptr_t) {
	if cb == 0 {
		core.SetStatsFrameSink(nil)
		return
	}
	core.SetStatsFrameSink(func(data []byte) {
		if len(data) == 0 {
			return
		}
		C.clash_call_stats(cb, (*C.uint8_t)(unsafe.Pointer(&data[0])), C.size_t(len(data)))
	})
}

//export clash_free
func clash_free(ptr unsafe.Pointer) {
	if ptr != nil {
		C.free(ptr)
	}
}

//export clash_set_host_active
func clash_set_host_active(active C.int32_t) {
	core.SetHostActive(active != 0)
}

//export clash_get_traffic_pair
func clash_get_traffic_pair(outUp *C.int64_t, outDown *C.int64_t) {
	up, down := core.GetTrafficPair()
	if outUp != nil {
		*outUp = C.int64_t(up)
	}
	if outDown != nil {
		*outDown = C.int64_t(down)
	}
}

//export clash_get_total_traffic_pair
func clash_get_total_traffic_pair(outUp *C.int64_t, outDown *C.int64_t) {
	up, down := core.GetTotalTrafficPair()
	if outUp != nil {
		*outUp = C.int64_t(up)
	}
	if outDown != nil {
		*outDown = C.int64_t(down)
	}
}

//export goStartTun
func goStartTun(fd C.int32_t, stack, address, dns, options *C.char) C.int32_t {
	if core.StartTun(
		rawTunCallbacks{},
		int(fd),
		C.GoString(stack),
		C.GoString(address),
		C.GoString(dns),
		C.GoString(options),
	) {
		return 1
	}
	return 0
}

//export goStopTun
func goStopTun() {
	core.StopTun()
}

//export goStartListener
func goStartListener() {
	core.StartListener()
}

//export goStopListener
func goStopListener() {
	core.StopListener()
}

//export goSetEventListener
func goSetEventListener() {
	core.SetEventListener(func(data []byte) {
		if len(data) == 0 {
			return
		}
		C.clash_jni_on_event((*C.uint8_t)(unsafe.Pointer(&data[0])), C.int32_t(len(data)))
	})
}

//export goClearEventListener
func goClearEventListener() {
	core.SetEventListenerBinary(false, nil)
}

//export goForceGC
func goForceGC() {
	core.ForceGC()
}

//export goUpdateDns
func goUpdateDns(value *C.char) {
	core.UpdateDns(C.GoString(value))
}

//export goResetNetwork
func goResetNetwork() {
	core.ResetNetwork()
}

//export goInvalidatePackageCache
func goInvalidatePackageCache() {
	core.InvalidatePackageCache()
}

//export goSetMemoryBudget
func goSetMemoryBudget(limitBytes C.int64_t) {
	core.SetMemoryBudget(int64(limitBytes))
}

//export goGetTotalTrafficPair
func goGetTotalTrafficPair(outUp *C.int64_t, outDown *C.int64_t) {
	clash_get_total_traffic_pair(outUp, outDown)
}

//export goGetTrafficPair
func goGetTrafficPair(outUp *C.int64_t, outDown *C.int64_t) {
	clash_get_traffic_pair(outUp, outDown)
}

//export goGetTrafficJSON
func goGetTrafficJSON() *C.char {
	return C.CString(core.GetTraffic())
}

//export goGetTotalTrafficJSON
func goGetTotalTrafficJSON() *C.char {
	return C.CString(core.GetTotalTraffic())
}

//export goQuickSetup
func goQuickSetup(reqID C.int64_t, initParams, setupParams *C.char) {
	initStr := C.GoString(initParams)
	setupStr := C.GoString(setupParams)
	core.QuickSetup(initStr, setupStr, func(msg string) {
		if msg == "" {
			C.clash_jni_on_quick_setup_result(reqID, nil, 0)
			return
		}
		raw := []byte(msg)
		C.clash_jni_on_quick_setup_result(reqID, (*C.uint8_t)(unsafe.Pointer(&raw[0])), C.int32_t(len(raw)))
	})
}

//export goInvokeMethodBytes
func goInvokeMethodBytes(reqID C.int64_t, data *C.uint8_t, dataLen C.int32_t) {
	var req []byte
	if data != nil && dataLen > 0 {
		req = C.GoBytes(unsafe.Pointer(data), dataLen)
	}
	core.InvokeMethodBytes(req, func(resp []byte) {
		if len(resp) == 0 {
			C.clash_jni_on_invoke_result(reqID, nil, 0)
			return
		}
		C.clash_jni_on_invoke_result(reqID, (*C.uint8_t)(unsafe.Pointer(&resp[0])), C.int32_t(len(resp)))
	})
}

func main() {}

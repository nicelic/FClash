//go:build windows

package core

import (
	"os"
	"syscall"
	"unsafe"
)

func mapShmFile(path string) ([]byte, func() error, error) {
	info, err := os.Lstat(path)
	if err != nil {
		return nil, nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, nil, errInvalidShmPath
	}
	size := info.Size()
	if size < shmHeaderSize+shmMinCapacity || size > shmHeaderSize+shmMaxCapacity {
		return nil, nil, errInvalidShmHeader
	}
	f, err := os.OpenFile(path, os.O_RDWR, 0)
	if err != nil {
		return nil, nil, err
	}
	defer func() { _ = f.Close() }()
	openedInfo, err := f.Stat()
	if err != nil || !os.SameFile(info, openedInfo) || !openedInfo.Mode().IsRegular() {
		return nil, nil, errInvalidShmPath
	}
	handle, err := syscall.CreateFileMapping(
		syscall.Handle(f.Fd()),
		nil,
		syscall.PAGE_READWRITE,
		uint32(uint64(size)>>32),
		uint32(size),
		nil,
	)
	if err != nil {
		return nil, nil, err
	}
	addr, err := syscall.MapViewOfFile(
		handle,
		syscall.FILE_MAP_READ|syscall.FILE_MAP_WRITE,
		0,
		0,
		uintptr(size),
	)
	if err != nil {
		_ = syscall.CloseHandle(handle)
		return nil, nil, err
	}
	buf := unsafe.Slice((*byte)(*(*unsafe.Pointer)(unsafe.Pointer(&addr))), int(size))
	return buf, func() error {
		unmapErr := syscall.UnmapViewOfFile(addr)
		closeErr := syscall.CloseHandle(handle)
		_ = os.Remove(path)
		if unmapErr != nil {
			return unmapErr
		}
		return closeErr
	}, nil
}

func removeShmFileAfterAttach(string) {}

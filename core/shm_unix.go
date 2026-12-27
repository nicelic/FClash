//go:build !android && !windows

package core

import (
	"os"
	"syscall"
)

func mapShmFile(path string) ([]byte, func() error, error) {
	f, err := os.OpenFile(path, os.O_RDWR|syscall.O_NOFOLLOW, 0)
	if err != nil {
		return nil, nil, err
	}
	defer func() { _ = f.Close() }()
	info, err := f.Stat()
	if err != nil {
		return nil, nil, err
	}
	if !info.Mode().IsRegular() || info.Mode().Perm()&0o077 != 0 {
		return nil, nil, errInvalidShmPath
	}
	size := info.Size()
	if size < shmHeaderSize+shmMinCapacity || size > shmHeaderSize+shmMaxCapacity {
		return nil, nil, errInvalidShmHeader
	}
	buf, err := syscall.Mmap(
		int(f.Fd()),
		0,
		int(size),
		syscall.PROT_READ|syscall.PROT_WRITE,
		syscall.MAP_SHARED,
	)
	if err != nil {
		return nil, nil, err
	}
	return buf, func() error { return syscall.Munmap(buf) }, nil
}

func removeShmFileAfterAttach(path string) {
	_ = os.Remove(path)
}

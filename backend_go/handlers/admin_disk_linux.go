//go:build linux

package handlers

import "syscall"

func getDiskSpaceMB(path string) (totalMB, freeMB, usedMB float64) {
	var stat syscall.Statfs_t
	if err := syscall.Statfs(path, &stat); err != nil {
		return 0, 0, 0
	}
	total := float64(stat.Blocks) * float64(stat.Bsize) / (1024 * 1024)
	free := float64(stat.Bavail) * float64(stat.Bsize) / (1024 * 1024)
	used := total - free
	if used < 0 {
		used = 0
	}
	return total, free, used
}

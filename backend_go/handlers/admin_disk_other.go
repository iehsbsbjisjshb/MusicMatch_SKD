//go:build !linux

package handlers

func getDiskSpaceMB(path string) (totalMB, freeMB, usedMB float64) {
	return 0, 0, 0
}

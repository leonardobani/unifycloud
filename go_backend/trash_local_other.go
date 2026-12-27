//go:build !linux || android

package main

import "fmt"

func isLinuxLocalTrashSupported() bool {
	return false
}

func isInsideLinuxTrashDir(_ string) bool {
	return false
}

func moveLocalPathToOSTrash(_ string) error {
	return fmt.Errorf("OS Trash is not supported on this platform")
}

func listLocalOSTrashItems(_ *MemoryStorage, _ string) (TrashListResponse, error) {
	return TrashListResponse{Items: []TrashItem{}}, nil
}

func restoreLocalOSTrashItem(_ string) error {
	return fmt.Errorf("OS Trash is not supported on this platform")
}

func deleteLocalOSTrashItem(_ string) error {
	return fmt.Errorf("OS Trash is not supported on this platform")
}

func emptyLocalOSTrash() error {
	return fmt.Errorf("OS Trash is not supported on this platform")
}

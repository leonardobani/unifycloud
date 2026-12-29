//go:build !linux || android

package main

import (
	"fmt"
	"os"
)

func isDirOwnedByCurrentUser(_ os.FileInfo) bool {
	return true
}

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

func restoreLocalOSTrashItem(_ *MemoryStorage, _, _, _ string) error {
	return fmt.Errorf("OS Trash is not supported on this platform")
}

func deleteLocalOSTrashItem(_ *MemoryStorage, _, _ string) error {
	return fmt.Errorf("OS Trash is not supported on this platform")
}

func emptyLocalOSTrash(_ *MemoryStorage, _ string) error {
	return fmt.Errorf("OS Trash is not supported on this platform")
}

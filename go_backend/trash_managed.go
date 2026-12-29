package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"path"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/rclone/rclone/fs"
	"github.com/rclone/rclone/fs/operations"
	rclonesync "github.com/rclone/rclone/fs/sync"
)

const (
	managedTrashDir         = ".unifycloud_trash"
	managedTrashItemsSubdir = ".unifycloud_trash/items"
	managedTrashMetaSubdir  = ".unifycloud_trash/meta"
)

type managedTrashMeta struct {
	ID           string `json:"id"`
	Name         string `json:"name"`
	OriginalPath string `json:"original_path"`
	IsDir        bool   `json:"is_dir"`
	Size         int64  `json:"size"`
	TrashedTime  string `json:"trashed_time"`
}

func shouldUseManagedTrash(mem *MemoryStorage, remoteName, remoteType string) bool {
	if !managedTrashEnabled.Load() {
		return false
	}
	if isNativeTrashRemoteType(mem, remoteName, remoteType) {
		return false
	}
	return isManagedTrashEligibleType(remoteType)
}

func isManagedTrashPath(relPath string) bool {
	clean := strings.Trim(strings.ReplaceAll(relPath, `\`, "/"), "/")
	return clean == managedTrashDir || strings.HasPrefix(clean, managedTrashDir+"/")
}

func newManagedTrashID() string {
	var b [6]byte
	_, _ = rand.Read(b[:])
	return fmt.Sprintf("%d_%s", time.Now().UnixMilli(), hex.EncodeToString(b[:]))
}

func moveToManagedTrash(ctx context.Context, fRoot fs.Fs, remote, relPath string) Response {
	cleanRel := strings.Trim(strings.ReplaceAll(relPath, `\`, "/"), "/")
	if cleanRel == "" || isManagedTrashPath(cleanRel) {
		return ResponseError(fmt.Errorf("invalid path %q for managed trash", relPath))
	}
	id := newManagedTrashID()
	itemName := path.Base(cleanRel)
	isDir := false
	var size int64

	obj, objErr := fRoot.NewObject(ctx, cleanRel)
	if objErr == nil {
		size = obj.Size()
	} else if errors.Is(objErr, fs.ErrorIsDir) || errors.Is(objErr, fs.ErrorObjectNotFound) || errors.Is(objErr, fs.ErrorNotAFile) {
		if _, listErr := fRoot.List(ctx, cleanRel); listErr != nil {
			return ResponseError(fmt.Errorf("item not found %q: %w", cleanRel, objErr))
		}
		isDir = true
	} else {
		return ResponseError(fmt.Errorf("failed to inspect %q: %w", cleanRel, objErr))
	}

	// Write metadata BEFORE moving the item so a transient Rcat failure never
	// hides an unrecoverable orphaned file inside .unifycloud_trash/items/.
	meta := managedTrashMeta{
		ID:           id,
		Name:         itemName,
		OriginalPath: cleanRel,
		IsDir:        isDir,
		Size:         size,
		TrashedTime:  time.Now().UTC().Format(time.RFC3339),
	}
	metaBytes, err := json.Marshal(meta)
	if err != nil {
		return ResponseError(err)
	}
	metaRelPath := path.Join(managedTrashMetaSubdir, id+".json")
	if _, err := operations.Rcat(ctx, fRoot, metaRelPath, io.NopCloser(bytes.NewReader(metaBytes)), time.Now(), nil); err != nil {
		return ResponseError(fmt.Errorf("failed to write managed trash metadata: %w", err))
	}

	cleanupMeta := func() {
		if metaObj, mErr := fRoot.NewObject(ctx, metaRelPath); mErr == nil {
			_ = metaObj.Remove(ctx)
		}
	}

	if !isDir {
		dstRel := path.Join(managedTrashItemsSubdir, id)
		if err := operations.MoveFile(ctx, fRoot, fRoot, dstRel, cleanRel); err != nil {
			cleanupMeta()
			return ResponseError(fmt.Errorf("failed to move file to managed trash: %w", err))
		}
	} else {
		srcSubFs, err := fs.NewFs(ctx, makeFsTarget(remote, cleanRel))
		if err != nil {
			cleanupMeta()
			return ResponseError(fmt.Errorf("failed to open source folder: %w", err))
		}
		dstDirFs, err := fs.NewFs(ctx, makeFsTarget(remote, path.Join(managedTrashItemsSubdir, id)))
		if err != nil {
			cleanupMeta()
			return ResponseError(fmt.Errorf("failed to open managed trash folder: %w", err))
		}
		if err := rclonesync.MoveDir(ctx, dstDirFs, srcSubFs, true, true); err != nil {
			cleanupMeta()
			return ResponseError(fmt.Errorf("failed to move folder to managed trash: %w", err))
		}
	}

	return ResponseSuccess(map[string]string{
		"message": "Item moved to Trash",
	})
}

func listManagedTrashItems(ctx context.Context, remote, remoteType string) (TrashListResponse, error) {
	fRoot, _, _, err := resolveRemoteFsAndRelPath(ctx, remote, "")
	if err != nil {
		return TrashListResponse{Items: []TrashItem{}, SupportsEmptyTrash: true}, nil
	}
	entries, err := fRoot.List(ctx, managedTrashMetaSubdir)
	if err != nil {
		if errors.Is(err, fs.ErrorDirNotFound) {
			return TrashListResponse{Items: []TrashItem{}, SupportsEmptyTrash: true}, nil
		}
		return TrashListResponse{}, fmt.Errorf("managed trash list failed: %w", err)
	}
	objs := make([]fs.Object, 0, len(entries))
	for _, entry := range entries {
		if len(objs) >= trashMaxItems {
			break
		}
		obj, ok := entry.(fs.Object)
		if !ok || !strings.HasSuffix(obj.Remote(), ".json") {
			continue
		}
		objs = append(objs, obj)
	}

	const maxWorkers = 8
	sem := make(chan struct{}, maxWorkers)
	var (
		wg    sync.WaitGroup
		mu    sync.Mutex
		items = make([]TrashItem, 0, len(objs))
	)
	for _, obj := range objs {
		if ctx.Err() != nil {
			break
		}
		sem <- struct{}{}
		wg.Add(1)
		go func(o fs.Object) {
			defer func() {
				<-sem
				wg.Done()
			}()
			rc, err := o.Open(ctx)
			if err != nil {
				return
			}
			raw, readErr := io.ReadAll(io.LimitReader(rc, 16*1024))
			rc.Close()
			if readErr != nil {
				return
			}
			var meta managedTrashMeta
			if json.Unmarshal(raw, &meta) != nil || !isValidTrashEntryID(meta.ID) {
				return
			}
			mu.Lock()
			items = append(items, TrashItem{
				Remote:               remote,
				RemoteType:           remoteType,
				ID:                   meta.ID,
				Name:                 meta.Name,
				OriginalPath:         meta.OriginalPath,
				IsDir:                meta.IsDir,
				Size:                 meta.Size,
				TrashedTime:          meta.TrashedTime,
				CanRestore:           true,
				CanDeletePermanently: true,
			})
			mu.Unlock()
		}(obj)
	}
	wg.Wait()

	sort.Slice(items, func(i, j int) bool {
		return items[i].TrashedTime > items[j].TrashedTime
	})
	return TrashListResponse{
		Items:              items,
		SupportsEmptyTrash: true,
	}, nil
}

func restoreManagedTrashItem(ctx context.Context, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid managed trash item ID")
	}
	fRoot, _, _, err := resolveRemoteFsAndRelPath(ctx, remote, "")
	if err != nil {
		return err
	}
	metaPath := path.Join(managedTrashMetaSubdir, itemID+".json")
	metaObj, err := fRoot.NewObject(ctx, metaPath)
	if err != nil {
		return fmt.Errorf("managed trash metadata not found: %w", err)
	}
	rc, err := metaObj.Open(ctx)
	if err != nil {
		return err
	}
	raw, readErr := io.ReadAll(io.LimitReader(rc, 16*1024))
	rc.Close()
	if readErr != nil {
		return readErr
	}
	var meta managedTrashMeta
	if err := json.Unmarshal(raw, &meta); err != nil || meta.OriginalPath == "" || containsDotDotSegment(meta.OriginalPath) {
		return fmt.Errorf("invalid managed trash metadata")
	}

	if meta.IsDir {
		srcFs, err := fs.NewFs(ctx, makeFsTarget(remote, path.Join(managedTrashItemsSubdir, itemID)))
		if err != nil {
			return err
		}
		dstFs, err := fs.NewFs(ctx, makeFsTarget(remote, meta.OriginalPath))
		if err != nil {
			return err
		}
		if err := rclonesync.MoveDir(ctx, dstFs, srcFs, true, true); err != nil {
			return fmt.Errorf("failed to restore folder from managed trash: %w", err)
		}
	} else {
		srcRel := path.Join(managedTrashItemsSubdir, itemID)
		if err := operations.MoveFile(ctx, fRoot, fRoot, meta.OriginalPath, srcRel); err != nil {
			return fmt.Errorf("failed to restore file from managed trash: %w", err)
		}
	}
	_ = metaObj.Remove(ctx)
	return nil
}

func deleteManagedTrashItem(ctx context.Context, remote, itemID string) error {
	if !isValidTrashEntryID(itemID) {
		return fmt.Errorf("invalid managed trash item ID")
	}
	fRoot, _, _, err := resolveRemoteFsAndRelPath(ctx, remote, "")
	if err != nil {
		return err
	}
	itemPath := path.Join(managedTrashItemsSubdir, itemID)
	metaPath := path.Join(managedTrashMetaSubdir, itemID+".json")
	resp := deleteFsEntry(ctx, fRoot, itemPath, "")
	if !resp.Success {
		return fmt.Errorf("%s", resp.Error)
	}
	if metaObj, mErr := fRoot.NewObject(ctx, metaPath); mErr == nil {
		_ = metaObj.Remove(ctx)
	}
	return nil
}

func emptyManagedTrash(ctx context.Context, remote string) error {
	fRoot, _, _, err := resolveRemoteFsAndRelPath(ctx, remote, "")
	if err != nil {
		return err
	}
	if err := operations.Purge(ctx, fRoot, managedTrashDir); err != nil {
		if errors.Is(err, fs.ErrorDirNotFound) {
			return nil
		}
		return fmt.Errorf("failed to empty managed trash: %w", err)
	}
	return nil
}

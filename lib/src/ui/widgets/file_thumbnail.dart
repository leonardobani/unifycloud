import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/cloud_models.dart';
import '../../models/settings_models.dart';
import '../../providers/settings_provider.dart';
import '../../services/thumbnail_service.dart';
import 'file_type_icon.dart';

/// Visual presentation style for [FileThumbnail].
enum FileThumbnailStyle {
  /// Compact rounded square preview for List View tiles and Global Search rows.
  compact,

  /// Expanded card header preview for Explorer Grid View cards.
  grid,
}

/// Lazily loads and renders a lightweight visual thumbnail ("miniature") for a [CloudItem]
/// with smooth fade-in, automatic viewport cancellation, and instant [FileTypeIcon] fallback.
class FileThumbnail extends ConsumerStatefulWidget {
  const FileThumbnail({
    super.key,
    required this.remote,
    required this.item,
    this.currentPath,
    this.remoteType,
    this.style = FileThumbnailStyle.compact,
    this.compactSize = 40,
    this.fallbackIconSize = 28,
    this.maxDimension = ThumbnailService.defaultMaxDimension,
    this.borderRadius = 8,
  });

  final String remote;
  final CloudItem item;
  final String? currentPath;
  final String? remoteType;
  final FileThumbnailStyle style;
  final double compactSize;
  final double fallbackIconSize;
  final int maxDimension;
  final double borderRadius;

  @override
  ConsumerState<FileThumbnail> createState() => _FileThumbnailState();
}

class _FileThumbnailState extends ConsumerState<FileThumbnail> {
  ThumbnailHandle? _handle;
  ThumbnailPayload? _payload;
  String? _activeRequestKey;

  @override
  void initState() {
    super.initState();
    final mode = ref.read(settingsProvider).thumbnailMode;
    _syncThumbnailRequest(mode, notifyState: false);
  }

  @override
  void didUpdateWidget(covariant FileThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    final mode = ref.read(settingsProvider).thumbnailMode;
    _syncThumbnailRequest(mode, notifyState: true);
  }

  @override
  void dispose() {
    _handle?.cancel();
    _handle = null;
    super.dispose();
  }

  String _computeRequestKey(ThumbnailMode mode) {
    final modIso = widget.item.modTime?.toUtc().toIso8601String() ?? '';
    return '${widget.remote}::${widget.currentPath ?? ''}::${widget.item.path}::${widget.item.size}::$modIso::${widget.remoteType ?? ''}::${mode.name}::${widget.maxDimension}';
  }

  void _syncThumbnailRequest(
    ThumbnailMode mode, {
    required bool notifyState,
  }) {
    final key = _computeRequestKey(mode);
    if (key == _activeRequestKey) return;

    _handle?.cancel();
    _handle = null;
    _activeRequestKey = key;

    if (mode == ThumbnailMode.off ||
        widget.item.isDir ||
        ThumbnailService.classifyFile(widget.item) ==
            ThumbnailFileKind.unsupported) {
      if (_payload != null) {
        if (notifyState && mounted) {
          setState(() => _payload = null);
        } else {
          _payload = null;
        }
      }
      return;
    }

    final service = ref.read(thumbnailServiceProvider);
    final syncHit = service.getCachedSync(
      remote: widget.remote,
      item: widget.item,
      currentPath: widget.currentPath,
      remoteType: widget.remoteType,
      modeOverride: mode,
      maxSize: widget.maxDimension,
    );

    if (syncHit != null && syncHit.hasVisual) {
      if (notifyState && mounted) {
        setState(() => _payload = syncHit);
      } else {
        _payload = syncHit;
      }
      return;
    }

    if (_payload != null) {
      if (notifyState && mounted) {
        setState(() => _payload = null);
      } else {
        _payload = null;
      }
    }

    final handle = service.requestThumbnail(
      remote: widget.remote,
      item: widget.item,
      currentPath: widget.currentPath,
      remoteType: widget.remoteType,
      modeOverride: mode,
      maxSize: widget.maxDimension,
    );
    _handle = handle;

    handle.future.then((result) {
      if (!mounted || _activeRequestKey != key) return;
      if (result != null && result.hasVisual) {
        setState(() => _payload = result);
      }
    });
  }

  ImageProvider _buildImageProvider(ThumbnailPayload payload) {
    // Cap both width and height with ResizeImagePolicy.fit so extreme aspect-ratio
    // images (e.g. tall screenshots or panoramas) cannot allocate multi-MB textures,
    // and use a smaller decode target for compact list tiles.
    final decodeCap = widget.style == FileThumbnailStyle.compact
        ? math.min(widget.maxDimension, 128)
        : widget.maxDimension;
    if (payload.localFilePath != null && payload.localFilePath!.isNotEmpty) {
      return ResizeImage(
        FileImage(File(payload.localFilePath!)),
        width: decodeCap,
        height: decodeCap,
        policy: ResizeImagePolicy.fit,
      );
    }
    return ResizeImage(
      MemoryImage(payload.bytes!),
      width: decodeCap,
      height: decodeCap,
      policy: ResizeImagePolicy.fit,
    );
  }

  Widget _buildFallback() {
    final icon = FileTypeIcon(
      fileName: widget.item.name,
      isDir: widget.item.isDir,
      size: widget.fallbackIconSize,
    );
    if (widget.style == FileThumbnailStyle.grid) {
      return Center(child: icon);
    }
    return SizedBox(
      width: widget.compactSize,
      height: widget.compactSize,
      child: Center(child: icon),
    );
  }

  Widget? _buildTypeBadge(ThumbnailFileKind kind) {
    final isGrid = widget.style == FileThumbnailStyle.grid;
    switch (kind) {
      case ThumbnailFileKind.video:
        return Container(
          padding: EdgeInsets.all(isGrid ? 4 : 2),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.68),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.play_arrow_rounded,
            size: isGrid ? 16 : 11,
            color: Colors.white,
          ),
        );
      case ThumbnailFileKind.pdf:
        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: isGrid ? 5 : 3,
            vertical: isGrid ? 2 : 1,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFD32F2F).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            'PDF',
            style: TextStyle(
              color: Colors.white,
              fontSize: isGrid ? 9 : 7,
              fontWeight: FontWeight.w700,
              height: 1.0,
              letterSpacing: 0.3,
            ),
          ),
        );
      case ThumbnailFileKind.officeDoc:
        return Container(
          padding: EdgeInsets.all(isGrid ? 3 : 2),
          decoration: BoxDecoration(
            color: const Color(0xFF1976D2).withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Icon(
            Icons.description_rounded,
            size: isGrid ? 12 : 9,
            color: Colors.white,
          ),
        );
      case ThumbnailFileKind.image:
      case ThumbnailFileKind.unsupported:
        return null;
    }
  }

  Widget _buildThumbnailVisual(
    BuildContext context,
    ThumbnailPayload payload,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDocument = payload.kind == ThumbnailFileKind.pdf ||
        payload.kind == ThumbnailFileKind.officeDoc;
    final bgColor =
        isDocument ? Colors.white : colorScheme.surfaceContainerHighest;
    final badge = _buildTypeBadge(payload.kind);
    final isGrid = widget.style == FileThumbnailStyle.grid;

    final imageWidget = Image(
      key: ValueKey('file_thumbnail_img_${_activeRequestKey ?? ''}'),
      image: _buildImageProvider(payload),
      fit: BoxFit.cover,
      alignment: isDocument ? Alignment.topCenter : Alignment.center,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => _buildFallback(),
    );

    final content = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: bgColor, child: imageWidget),
        if (badge != null)
          Positioned(
            right: isGrid ? 6 : 2,
            bottom: isGrid ? 6 : 2,
            child: badge,
          ),
      ],
    );

    if (isGrid) {
      return ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(widget.borderRadius),
        ),
        child: content,
      );
    }

    return Container(
      width: widget.compactSize,
      height: widget.compactSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          (widget.borderRadius - 1).clamp(0, 24),
        ),
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ThumbnailMode>(
      settingsProvider.select((s) => s.thumbnailMode),
      (previous, next) {
        if (mounted) {
          _syncThumbnailRequest(next, notifyState: true);
        }
      },
    );
    final mode = ref.watch(settingsProvider.select((s) => s.thumbnailMode));

    final payload = mode == ThumbnailMode.off ? null : _payload;
    final child = (payload != null && payload.hasVisual)
        ? _buildThumbnailVisual(context, payload)
        : _buildFallback();

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: KeyedSubtree(
        key: ValueKey(payload != null && payload.hasVisual),
        child: child,
      ),
    );
  }
}

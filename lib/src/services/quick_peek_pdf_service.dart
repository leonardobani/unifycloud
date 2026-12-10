import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Metadata for an opened PDF document inside QuickPeek.
class QuickPeekPdfDocument {
  const QuickPeekPdfDocument({
    required this.docId,
    required this.pageCount,
    required this.pageSizes,
    this.isCliBackend = false,
    this.localPath = '',
  });

  final int docId;
  final int pageCount;
  final List<({double width, double height})> pageSizes;
  final bool isCliBackend;
  final String localPath;
}

/// Exception thrown when opening a password-protected PDF.
class QuickPeekPdfPasswordRequiredException implements Exception {
  const QuickPeekPdfPasswordRequiredException([this.message = 'Password required']);
  final String message;

  @override
  String toString() => message;
}

/// Abstract PDF rendering backend (Android PdfRenderer, Linux dlopen Poppler,
/// Linux CLI pdftoppm/Ghostscript fallback) — injectable for tests.
abstract class QuickPeekPdfBackend {
  Future<QuickPeekPdfDocument> openDocument(String path);
  Future<Uint8List?> renderPage({
    required QuickPeekPdfDocument doc,
    required int pageIndex,
    required int targetWidthPx,
  });
  Future<void> closeDocument(QuickPeekPdfDocument doc);
}

class NativeQuickPeekPdfBackend implements QuickPeekPdfBackend {
  static const MethodChannel _channel =
      MethodChannel('dev.leonardobani.unifycloud/quick_peek_pdf');
  static const Duration _nativeCallTimeout = Duration(seconds: 15);

  int _cliDocCounter = 100000;
  String? _linuxCliTool; // 'pdftoppm', 'gs', or ''
  String? _linuxCliExe;
  String? _linuxPdfInfoExe;
  String? _linuxGsExe;
  bool _cliToolChecked = false;
  int _tmpCounter = 0;

  @override
  Future<QuickPeekPdfDocument> openDocument(String path) async {
    try {
      final res = await _channel
          .invokeMapMethod<String, dynamic>(
            'openDocument',
            {'path': path},
          )
          .timeout(_nativeCallTimeout);
      if (res != null) {
        final docId = (res['docId'] as num).toInt();
        final pageCount = (res['pageCount'] as num).toInt();
        final rawPages = (res['pages'] as List<dynamic>? ?? const []);
        final sizes = rawPages.map((dynamic entry) {
          final m = entry as Map;
          return (
            width: (m['width'] as num?)?.toDouble() ?? 612.0,
            height: (m['height'] as num?)?.toDouble() ?? 792.0,
          );
        }).toList(growable: false);
        return QuickPeekPdfDocument(
          docId: docId,
          pageCount: pageCount,
          pageSizes: sizes,
          localPath: path,
        );
      }
    } on PlatformException catch (e) {
      if (e.code == 'PASSWORD_REQUIRED') {
        throw QuickPeekPdfPasswordRequiredException(
          e.message ?? 'Password required',
        );
      }
      if (e.code != 'UNAVAILABLE' || !Platform.isLinux) {
        rethrow;
      }
    } on MissingPluginException {
      if (!Platform.isLinux) rethrow;
    } on TimeoutException {
      if (!Platform.isLinux) {
        throw PlatformException(
          code: 'TIMEOUT',
          message: 'Timed out opening PDF document',
        );
      }
    }

    // Linux CLI fallback (pdfinfo + pdftoppm or Ghostscript /usr/bin/gs).
    return openLinuxCliDocument(path);
  }

  @override
  Future<Uint8List?> renderPage({
    required QuickPeekPdfDocument doc,
    required int pageIndex,
    required int targetWidthPx,
  }) async {
    if (doc.isCliBackend) {
      return renderLinuxCliPage(doc.localPath, pageIndex, targetWidthPx);
    }
    return _channel
        .invokeMethod<Uint8List>('renderPage', {
          'docId': doc.docId,
          'pageIndex': pageIndex,
          'width': targetWidthPx.clamp(64, 2400),
        })
        .timeout(_nativeCallTimeout);
  }

  @override
  Future<void> closeDocument(QuickPeekPdfDocument doc) async {
    if (doc.isCliBackend) return;
    try {
      await _channel
          .invokeMethod<void>('closeDocument', {'docId': doc.docId})
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  Future<String?> _findLinuxExecutable(String name) async {
    final dirs = <String>[
      ...(Platform.environment['PATH'] ?? '').split(':'),
      '/usr/bin',
      '/usr/local/bin',
    ];
    final seen = <String>{};
    for (final dir in dirs) {
      if (dir.isEmpty || !seen.add(dir)) continue;
      final candidate = p.join(dir, name);
      if (await File(candidate).exists()) {
        return candidate;
      }
    }
    return null;
  }

  Future<String> _detectLinuxCliTool() async {
    if (_cliToolChecked) return _linuxCliTool ?? '';
    _cliToolChecked = true;
    final pdftoppm = await _findLinuxExecutable('pdftoppm');
    _linuxPdfInfoExe = await _findLinuxExecutable('pdfinfo');
    _linuxGsExe = await _findLinuxExecutable('gs');
    if (pdftoppm != null) {
      _linuxCliTool = 'pdftoppm';
      _linuxCliExe = pdftoppm;
      return 'pdftoppm';
    }
    if (_linuxGsExe != null) {
      _linuxCliTool = 'gs';
      _linuxCliExe = _linuxGsExe;
      return 'gs';
    }
    _linuxCliTool = '';
    return '';
  }

  Future<QuickPeekPdfDocument> openLinuxCliDocument(String path) async {
    final tool = await _detectLinuxCliTool();
    if (tool.isEmpty) {
      throw PlatformException(
        code: 'UNAVAILABLE',
        message: 'No PDF renderer available on this system',
      );
    }

    var pageCount = 0;
    var pageSizes = <({double width, double height})>[];

    if (tool == 'pdftoppm' && _linuxPdfInfoExe != null) {
      try {
        final info = await Process.run(_linuxPdfInfoExe!, ['--', path])
            .timeout(const Duration(seconds: 6));
        final err = info.stderr.toString().toLowerCase();
        if (err.contains('incorrect password') || err.contains('encrypted')) {
          throw const QuickPeekPdfPasswordRequiredException();
        }
        final out = info.stdout.toString();
        final match = RegExp(r'Pages:\s+(\d+)').firstMatch(out);
        if (match != null) {
          pageCount = int.tryParse(match.group(1)!) ?? 0;
        }
        final sizeMatch =
            RegExp(r'Page size:\s+([\d.]+)\s*x\s*([\d.]+)').firstMatch(out);
        if (sizeMatch != null && pageCount > 0) {
          final w = double.tryParse(sizeMatch.group(1)!) ?? 612.0;
          final h = double.tryParse(sizeMatch.group(2)!) ?? 792.0;
          pageSizes = List.generate(
            pageCount,
            (_) => (width: w > 1 ? w : 612.0, height: h > 1 ? h : 792.0),
            growable: false,
          );
        }
      } catch (e) {
        if (e is QuickPeekPdfPasswordRequiredException) rethrow;
      }
    }

    if (pageCount <= 0 && _linuxGsExe != null) {
      final res = await Process.run(_linuxGsExe!, [
        '-q',
        '-dNODISPLAY',
        '-dNOSAFER',
        '-sFNAME=$path',
        '-c',
        'FNAME (r) file runpdfbegin pdfpagecount = '
            '1 1 pdfpagecount 200 min { '
            'pdfgetpage /MediaBox pget { '
            'aload pop 3 -1 roll sub abs 3 1 roll sub abs = = '
            '} { 612 = 792 = } ifelse '
            '} for quit',
      ]).timeout(const Duration(seconds: 10));
      final stderrStr = res.stderr.toString().toLowerCase();
      if (stderrStr.contains('password') || stderrStr.contains('encrypted')) {
        throw const QuickPeekPdfPasswordRequiredException();
      }
      final lines = res.stdout
          .toString()
          .split(RegExp(r'\r?\n'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList(growable: false);
      if (lines.isNotEmpty) {
        pageCount = int.tryParse(lines.first) ?? 0;
        if (pageCount > 0) {
          final parsed = <({double width, double height})>[];
          for (var i = 1; i + 1 < lines.length && parsed.length < pageCount; i += 2) {
            final w = double.tryParse(lines[i]) ?? 612.0;
            final h = double.tryParse(lines[i + 1]) ?? 792.0;
            parsed.add((
              width: w > 1 ? w : 612.0,
              height: h > 1 ? h : 792.0,
            ));
          }
          final fallback =
              parsed.isNotEmpty ? parsed.first : (width: 612.0, height: 792.0);
          while (parsed.length < pageCount) {
            parsed.add(fallback);
          }
          pageSizes = parsed;
        }
      }
    }

    if (pageCount <= 0) {
      pageCount = 1;
    }
    if (pageSizes.length != pageCount) {
      pageSizes = List.generate(
        pageCount,
        (_) => (width: 612.0, height: 792.0),
        growable: false,
      );
    }
    return QuickPeekPdfDocument(
      docId: ++_cliDocCounter,
      pageCount: pageCount,
      pageSizes: pageSizes,
      isCliBackend: true,
      localPath: path,
    );
  }

  Future<Uint8List?> renderLinuxCliPage(
    String pdfPath,
    int pageIndex,
    int targetWidthPx,
  ) async {
    final tool = await _detectLinuxCliTool();
    final exe = _linuxCliExe;
    if (tool.isEmpty || exe == null) return null;

    final pageNum = pageIndex + 1;
    final tmpDir = Directory(
      p.join(Directory.systemTemp.path, 'unifycloud_pdf_pages'),
    );
    if (!await tmpDir.exists()) {
      await tmpDir.create(recursive: true);
    }
    final stamp = '${DateTime.now().microsecondsSinceEpoch}_${++_tmpCounter}';
    final baseOut = p.join(tmpDir.path, 'p_$stamp');
    final outFile = File('$baseOut.png');

    try {
      final ProcessResult res;
      if (tool == 'pdftoppm') {
        res = await Process.run(exe, [
          '-png',
          '-f',
          '$pageNum',
          '-l',
          '$pageNum',
          '-scale-to-x',
          '${targetWidthPx.clamp(128, 2200)}',
          '-scale-to-y',
          '-1',
          '-singlefile',
          '--',
          pdfPath,
          baseOut,
        ]).timeout(const Duration(seconds: 15));
      } else {
        final dpi = (targetWidthPx / 8.5).round().clamp(48, 220);
        res = await Process.run(exe, [
          '-q',
          '-dNOPAUSE',
          '-dBATCH',
          '-dSAFER',
          '-sDEVICE=png16m',
          '-r$dpi',
          '-dFirstPage=$pageNum',
          '-dLastPage=$pageNum',
          '-sOutputFile=${outFile.path}',
          '-f',
          pdfPath,
        ]).timeout(const Duration(seconds: 15));
      }
      if (res.exitCode != 0 || !await outFile.exists()) return null;
      final bytes = await outFile.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    } finally {
      try {
        if (await outFile.exists()) await outFile.delete();
      } catch (_) {}
    }
  }
}

/// Riverpod provider for [QuickPeekPdfBackend] (overridable in tests).
final quickPeekPdfBackendProvider = Provider<QuickPeekPdfBackend>((ref) {
  return NativeQuickPeekPdfBackend();
});

/// Bounded LRU page-bitmap cache wrapping [QuickPeekPdfBackend] so multi-hundred-page
/// PDFs stay crisp and memory-safe.
class QuickPeekPdfSession {
  QuickPeekPdfSession({
    required this.backend,
    required this.document,
    this.maxCachedPages = 6,
  });

  final QuickPeekPdfBackend backend;
  final QuickPeekPdfDocument document;
  final int maxCachedPages;

  final LinkedHashMap<String, Uint8List> _pageCache =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inflight = {};
  bool _closed = false;

  int get cachedPageCount => _pageCache.length;

  Uint8List? getCachedPageSync(int pageIndex, int widthBucket) {
    final key = '${pageIndex}_$widthBucket';
    final hit = _pageCache.remove(key);
    if (hit != null) {
      _pageCache[key] = hit;
    }
    return hit;
  }

  Future<Uint8List?> renderPage(int pageIndex, {int targetWidthPx = 1080}) {
    if (_closed || pageIndex < 0 || pageIndex >= document.pageCount) {
      return Future<Uint8List?>.value();
    }
    // Quantize width into 128 px buckets so slight layout jitter hits cache.
    final bucket = ((targetWidthPx + 64) ~/ 128) * 128;
    final key = '${pageIndex}_$bucket';
    final cached = getCachedPageSync(pageIndex, bucket);
    if (cached != null) return Future<Uint8List?>.value(cached);

    final existing = _inflight[key];
    if (existing != null) return existing;

    final fut = backend
        .renderPage(
          doc: document,
          pageIndex: pageIndex,
          targetWidthPx: bucket.clamp(128, 2400),
        )
        .then((bytes) {
      if (!_closed && bytes != null && bytes.isNotEmpty) {
        _pageCache.remove(key);
        _pageCache[key] = bytes;
        while (_pageCache.length > maxCachedPages) {
          _pageCache.remove(_pageCache.keys.first);
        }
      }
      return bytes;
    }).whenComplete(() {
      _inflight.remove(key);
    });

    _inflight[key] = fut;
    return fut;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _pageCache.clear();
    _inflight.clear();
    await backend.closeDocument(document);
  }
}

import 'dart:convert';

/// Utilities for normalizing and sanitizing OAuth token JSON and Rclone INI configs.
class TokenUtils {
  static final RegExp _keyStartRegex = RegExp(r'^[a-zA-Z0-9_-]+$');

  /// Normalizes a token string into valid JSON for Rclone / golang.org/x/oauth2.
  ///
  /// Handles:
  /// - Standard valid JSON strings.
  /// - Dart's `Map.toString()` output (e.g. `{access_token: ya29..., expires_in: 3599}`).
  /// - Computes ISO8601 `expiry` timestamp from `expires_in` if `expiry` is missing.
  static String normalizeTokenJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;

    // 1. Try standard JSON decode
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        final map = Map<String, dynamic>.from(decoded);
        _ensureExpiry(map);
        return jsonEncode(map);
      }
      return trimmed;
    } catch (_) {}

    // 2. Deterministic O(n) parser for Dart Map.toString() output:
    // e.g. {access_token: ya29.xxx, refresh_token: 1//xxx, scope: https://..., token_type: Bearer, expires_in: 3599}
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final inner = trimmed.substring(1, trimmed.length - 1).trim();
        final map = _parseDartMapEntriesLinear(inner);
        if (map.isNotEmpty) {
          _ensureExpiry(map);
          return jsonEncode(map);
        }
      } catch (_) {}
    }

    return trimmed;
  }

  /// Linear-time O(n) parser for unquoted `key: value, key2: value2` pairs
  /// (immune to regex catastrophic backtracking / ReDoS).
  static Map<String, dynamic> _parseDartMapEntriesLinear(String inner) {
    final map = <String, dynamic>{};
    if (inner.isEmpty) return map;

    // Find all `, <validKey>:` boundaries in a single left-to-right pass.
    final entryStarts = <({int start, String key, int valStart})>[];

    ({String key, int valStart})? tryReadKeyAt(int pos) {
      var i = pos;
      while (i < inner.length && (inner[i] == ' ' || inner[i] == '\t')) {
        i++;
      }
      final keyStart = i;
      while (i < inner.length) {
        final c = inner.codeUnitAt(i);
        final isKeyChar = (c >= 48 && c <= 57) || // 0-9
            (c >= 65 && c <= 90) || // A-Z
            (c >= 97 && c <= 122) || // a-z
            c == 95 || // _
            c == 45; // -
        if (!isKeyChar) break;
        i++;
      }
      if (i == keyStart) return null;
      final key = inner.substring(keyStart, i);
      if (!_keyStartRegex.hasMatch(key)) return null;
      while (i < inner.length && (inner[i] == ' ' || inner[i] == '\t')) {
        i++;
      }
      if (i >= inner.length || inner[i] != ':') return null;
      return (key: key, valStart: i + 1);
    }

    final first = tryReadKeyAt(0);
    if (first == null) return map;
    entryStarts.add((start: 0, key: first.key, valStart: first.valStart));

    for (var i = first.valStart; i < inner.length; i++) {
      if (inner[i] == ',') {
        final next = tryReadKeyAt(i + 1);
        if (next != null) {
          entryStarts.add((start: i, key: next.key, valStart: next.valStart));
          i = next.valStart - 1;
        }
      }
    }

    for (var idx = 0; idx < entryStarts.length; idx++) {
      final entry = entryStarts[idx];
      final valEnd =
          idx + 1 < entryStarts.length ? entryStarts[idx + 1].start : inner.length;
      var valStr = inner.substring(entry.valStart, valEnd).trim();
      final parsedNum = num.tryParse(valStr);
      if (parsedNum != null) {
        map[entry.key] = parsedNum;
      } else if (valStr.toLowerCase() == 'true') {
        map[entry.key] = true;
      } else if (valStr.toLowerCase() == 'false') {
        map[entry.key] = false;
      } else {
        if (valStr.length >= 2 &&
            ((valStr.startsWith('"') && valStr.endsWith('"')) ||
                (valStr.startsWith("'") && valStr.endsWith("'")))) {
          valStr = valStr.substring(1, valStr.length - 1);
        }
        map[entry.key] = valStr;
      }
    }

    return map;
  }

  /// Calculates RFC3339 / ISO8601 expiry if expires_in is present and expiry is absent.
  static void _ensureExpiry(Map<String, dynamic> map) {
    if (!map.containsKey('expiry') && map.containsKey('expires_in')) {
      final exp = map['expires_in'];
      if (exp is num) {
        map['expiry'] = DateTime.now()
            .toUtc()
            .add(Duration(seconds: exp.toInt()))
            .toIso8601String();
      }
    }
  }

  /// Scans an INI configuration string and heals any malformed `token = ...` lines.
  static String sanitizeIniConfig(String iniContent) {
    if (iniContent.isEmpty) return iniContent;

    final lines = iniContent.split('\n');
    var modified = false;
    final sanitizedLines = <String>[];

    for (final line in lines) {
      final eqIdx = line.indexOf('=');
      if (eqIdx > 0) {
        final rawKey = line.substring(0, eqIdx).trim();
        if (rawKey == 'token') {
          final keyPart = line.substring(0, eqIdx + 1);
          final valPart = line.substring(eqIdx + 1).trim();
          if (valPart.isNotEmpty) {
            final normalized = normalizeTokenJson(valPart);
            if (normalized != valPart) {
              sanitizedLines.add('$keyPart $normalized');
              modified = true;
              continue;
            }
          }
        }
      }
      sanitizedLines.add(line);
    }

    return modified ? sanitizedLines.join('\n') : iniContent;
  }
}

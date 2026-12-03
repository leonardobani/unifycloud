import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifycloud/src/models/cloud_error.dart';
import 'package:unifycloud/src/utils/token_utils.dart';

void main() {
  group('TokenUtils.normalizeTokenJson Tests', () {
    test('converts Dart Map.toString() format into valid JSON with UTC expiry', () {
      const dartMapString =
          '{access_token: ya29.a0AfH6SM..., token_type: Bearer, refresh_token: 1//0g..., expires_in: 3599, scope: https://www.googleapis.com/auth/drive https://www.googleapis.com/auth/drive.file}';

      final before = DateTime.now().toUtc();
      final normalized = TokenUtils.normalizeTokenJson(dartMapString);
      final after = DateTime.now().toUtc();

      expect(normalized.startsWith('{"'), isTrue);
      final decoded = jsonDecode(normalized) as Map<String, dynamic>;
      expect(decoded['access_token'], equals('ya29.a0AfH6SM...'));
      expect(decoded['token_type'], equals('Bearer'));
      expect(decoded['refresh_token'], equals('1//0g...'));
      expect(decoded['expires_in'], equals(3599));
      expect(
        decoded['scope'],
        equals(
          'https://www.googleapis.com/auth/drive https://www.googleapis.com/auth/drive.file',
        ),
      );

      final expiryRaw = decoded['expiry'] as String;
      expect(expiryRaw.endsWith('Z'), isTrue);
      final expiry = DateTime.parse(expiryRaw);
      expect(
        expiry.isAfter(before.add(const Duration(seconds: 3598))),
        isTrue,
      );
      expect(
        expiry.isBefore(after.add(const Duration(seconds: 3601))),
        isTrue,
      );
    });

    test('parses booleans, quoted values, and preserves existing expiry', () {
      final validJson = jsonEncode({
        'access_token': 'ya29.valid',
        'token_type': 'Bearer',
        'expires_in': 3600,
        'expiry': '2030-01-01T00:00:00.000Z',
      });

      final normalized = TokenUtils.normalizeTokenJson(validJson);
      final decoded = jsonDecode(normalized) as Map<String, dynamic>;
      expect(decoded['access_token'], equals('ya29.valid'));
      expect(decoded['expiry'], equals('2030-01-01T00:00:00.000Z'));

      const mapWithBoolAndQuotes =
          '{access_token: "quoted_tok", refresh_token: \'single_quoted\', active: true, revoked: false}';
      final normalizedMap = TokenUtils.normalizeTokenJson(mapWithBoolAndQuotes);
      final decodedMap = jsonDecode(normalizedMap) as Map<String, dynamic>;
      expect(decodedMap['access_token'], equals('quoted_tok'));
      expect(decodedMap['refresh_token'], equals('single_quoted'));
      expect(decodedMap['active'], isTrue);
      expect(decodedMap['revoked'], isFalse);
      expect(decodedMap.containsKey('expiry'), isFalse);
    });

    test('handles empty, whitespace, non-Map JSON, and unparseable strings safely', () {
      expect(TokenUtils.normalizeTokenJson(''), equals(''));
      expect(TokenUtils.normalizeTokenJson('   \n\t '), equals(''));
      expect(TokenUtils.normalizeTokenJson('123'), equals('123'));
      expect(TokenUtils.normalizeTokenJson('[1, 2]'), equals('[1, 2]'));
      expect(TokenUtils.normalizeTokenJson('true'), equals('true'));
      expect(TokenUtils.normalizeTokenJson('not_a_token'), equals('not_a_token'));
      expect(TokenUtils.normalizeTokenJson('{}'), equals('{}'));

      // Non-numeric expires_in must not crash or inject invalid expiry
      final nonNumeric = TokenUtils.normalizeTokenJson('{"access_token":"abc","expires_in":"3600"}');
      final decoded = jsonDecode(nonNumeric) as Map<String, dynamic>;
      expect(decoded['expires_in'], equals('3600'));
      expect(decoded.containsKey('expiry'), isFalse);
    });
  });

  group('TokenUtils.sanitizeIniConfig Tests', () {
    test('sanitizes malformed token line while preserving other sections intact', () {
      const corruptedIni = '''
[GoogleDrive]
type = drive
token = {access_token: ya29.corrupted, token_type: Bearer, expires_in: 3599}

[LocalDisk]
type = local
copy_links = true
''';

      final sanitized = TokenUtils.sanitizeIniConfig(corruptedIni);

      expect(sanitized, contains('[GoogleDrive]'));
      expect(sanitized, contains('type = drive'));
      expect(sanitized, contains('[LocalDisk]\ntype = local\ncopy_links = true'));

      final tokenLine = sanitized
          .split('\n')
          .firstWhere((line) => line.trim().startsWith('token = '));
      final tokenJson = tokenLine.substring(tokenLine.indexOf('=') + 1).trim();
      final decoded = jsonDecode(tokenJson) as Map<String, dynamic>;
      expect(decoded['access_token'], equals('ya29.corrupted'));
      expect(decoded['token_type'], equals('Bearer'));
      expect(DateTime.tryParse(decoded['expiry'] as String), isNotNull);
    });

    test('returns identical string when INI is empty or already normalized', () {
      expect(TokenUtils.sanitizeIniConfig(''), equals(''));

      const cleanIni = '''
[GoogleDrive]
type = drive
token = {"access_token":"ok","expiry":"2030-01-01T00:00:00.000Z"}
token_type = Bearer
''';
      expect(TokenUtils.sanitizeIniConfig(cleanIni), equals(cleanIni));

      const emptyTokenIni = '[Drive]\ntoken = \n';
      expect(TokenUtils.sanitizeIniConfig(emptyTokenIni), equals(emptyTokenIni));
    });

    test('does not corrupt keys prefixed with token such as token_url', () {
      const ini = '''
[CustomOAuth]
type = webdav
token_url = {not_a_token: https://example.com/oauth}
token = {access_token: abc123, token_type: Bearer}
''';
      final sanitized = TokenUtils.sanitizeIniConfig(ini);
      expect(
        sanitized,
        contains('token_url = {not_a_token: https://example.com/oauth}'),
      );
      expect(sanitized, contains('"access_token":"abc123"'));
    });

    test('handles pathological ReDoS-like malformed token input in linear time', () {
      final pathological = '{${'a: ' * 3000}end: val}';
      final sw = Stopwatch()..start();
      final result = TokenUtils.normalizeTokenJson(pathological);
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(200));
      expect(result, isNotEmpty);
    });
  });

  group('CloudErrorType OAuth Client Error Classification', () {
    test('classifies rclone oauth client creation failure as authExpired', () {
      const errorMsg =
          'Exception: ListDirectory failed: failed to access remote "GoogleDrive:": drive: failed when making oauth client: failed to create oauth client: invalid character \'a\' looking for beginning of object key string';

      final errorType = CloudErrorType.fromError(errorMsg);
      expect(errorType, equals(CloudErrorType.authExpired));
      expect(errorType.canRetry, isFalse);
      expect(errorType.userFriendlyMessage, contains('Reconnect'));
    });
  });
}

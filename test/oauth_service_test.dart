import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:unifycloud/src/services/oauth_service.dart';

void main() {
  group('OAuthService Classification & Credential Helpers', () {
    test('isTransientNetworkError classifies socket/TLS/HTTP errors and rejects unrelated errors', () {
      expect(
        OAuthService.isTransientNetworkError(
          const SocketException(
            "Failed host lookup: 'login.microsoftonline.com'",
            osError: OSError('No address associated with hostname', 7),
          ),
        ),
        isTrue,
      );
      expect(OAuthService.isTransientNetworkError(const HandshakeException('tls')), isTrue);
      expect(OAuthService.isTransientNetworkError(const TlsException('tls')), isTrue);
      expect(OAuthService.isTransientNetworkError(const HttpException('broken')), isTrue);

      for (final msg in [
        "SocketException: Failed host lookup: 'oauth2.googleapis.com'",
        'Connection closed before full header was received',
        'Network is unreachable',
        'Handshake terminated',
        'Request timed out',
        'Connection reset by peer',
      ]) {
        expect(
          OAuthService.isTransientNetworkError(http.ClientException(msg)),
          isTrue,
          reason: 'Expected transient for: $msg',
        );
      }

      expect(
        OAuthService.isTransientNetworkError(http.ClientException('Invalid URI format')),
        isFalse,
      );
      expect(
        OAuthService.isTransientNetworkError(
          Exception('Token exchange failed (invalid_grant: Code expired)'),
        ),
        isFalse,
      );
    });

    test('hasUnifyCloudCredentials, getUnifyCloudClientId, and getUnifyCloudClientSecret expose only dedicated credentials', () {
      expect(OAuthService.hasUnifyCloudCredentials('drive'), isTrue);
      expect(OAuthService.hasUnifyCloudCredentials('dropbox'), isFalse);
      expect(OAuthService.hasUnifyCloudCredentials('onedrive'), isFalse);
      expect(OAuthService.hasUnifyCloudCredentials('sftp'), isFalse);

      expect(
        OAuthService.getUnifyCloudClientId('drive'),
        equals('385045734963-5eltblchsoogc9e4fmfnpab4ah3tl5r8.apps.googleusercontent.com'),
      );
      expect(
        OAuthService.getUnifyCloudClientId('drive'),
        isNot(equals(OAuthService.rcloneDriveClientId)),
      );
      final driveSecret = OAuthService.getUnifyCloudClientSecret('drive')!;
      expect(
        sha256.convert(ascii.encode(driveSecret)).toString(),
        equals('07caf80aa83af038f14012cce7a5150d1235bd9945689da5935b71317937c4b6'),
      );
      expect(OAuthService.getUnifyCloudClientId('dropbox'), isNull);
      expect(OAuthService.getUnifyCloudClientSecret('dropbox'), isNull);
      expect(OAuthService.getUnifyCloudClientId('onedrive'), isNull);
      expect(OAuthService.getUnifyCloudClientSecret('onedrive'), isNull);
      expect(OAuthService.getUnifyCloudClientId('sftp'), isNull);
      expect(OAuthService.getUnifyCloudClientSecret('sftp'), isNull);

      // Rclone fallback credentials remain available for all OAuth providers
      expect(OAuthService.getRcloneClientId('dropbox'), equals(OAuthService.rcloneDropboxClientId));
      expect(OAuthService.getRcloneClientSecret('dropbox'), equals(OAuthService.rcloneDropboxClientSecret));
      expect(OAuthService.getRcloneClientId('onedrive'), equals(OAuthService.rcloneOneDriveClientId));
      expect(OAuthService.getRcloneClientSecret('onedrive'), equals(OAuthService.rcloneOneDriveClientSecret));
    });
  });

  group('OAuthService Network & Background Recovery Tests', () {
    test('authenticate waits for foreground, retries OneDrive token exchange, and falls back to /me/drives', () async {
      var isInForeground = false;
      var waitCalls = 0;
      var tokenAttempts = 0;
      var meDriveAttempts = 0;
      var meDrivesAttempts = 0;
      late Uri capturedAuthUrl;
      late Map<String, String> capturedTokenBody;

      final mockClient = MockClient((request) async {
        if (request.url.toString() ==
            'https://login.microsoftonline.com/common/oauth2/v2.0/token') {
          tokenAttempts++;
          if (tokenAttempts == 1) {
            throw http.ClientException(
              "SocketException: Failed host lookup: 'login.microsoftonline.com' (OS Error: No address associated with hostname, errno= 7)",
              request.url,
            );
          }
          capturedTokenBody = request.bodyFields;
          return http.Response(
            jsonEncode({
              'access_token': 'onedrive_access_123',
              'refresh_token': 'onedrive_refresh_456',
              'token_type': 'Bearer',
            }),
            200,
          );
        }

        if (request.url.toString() == 'https://graph.microsoft.com/v1.0/me/drive') {
          meDriveAttempts++;
          return http.Response('Not found', 404);
        }

        if (request.url.toString() == 'https://graph.microsoft.com/v1.0/me/drives') {
          meDrivesAttempts++;
          return http.Response(
            jsonEncode({
              'value': [
                {'id': 'business_drive_xyz', 'driveType': 'business'},
              ],
            }),
            200,
          );
        }

        return http.Response('Not found', 404);
      });

      late Future<http.Response> callbackFuture;
      bool? readyBrowserOpened;
      final service = OAuthService.forTesting(
        httpClient: mockClient,
        isMobilePlatform: () => true,
        isAppInForeground: () => isInForeground,
        waitForForeground: (timeout) async {
          waitCalls++;
          isInForeground = true;
        },
        retryDelays: const [Duration(milliseconds: 1), Duration(milliseconds: 1)],
        browserLauncher: (authUrl) async {
          capturedAuthUrl = authUrl;
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final state = authUrl.queryParameters['state']!;
          callbackFuture = http.get(
            redirectUri.replace(
              queryParameters: {'code': 'auth_code_xyz', 'state': state},
            ),
          );
          return true;
        },
      );

      final result = await service.authenticate(
        providerType: 'onedrive',
        clientId: OAuthService.rcloneOneDriveClientId,
        timeout: const Duration(seconds: 10),
        onAuthUrlReady: (_, opened) => readyBrowserOpened = opened,
      );
      final callbackRes = await callbackFuture;

      expect(callbackRes.statusCode, equals(200));
      expect(callbackRes.body, contains('Authentication successful!'));
      expect(readyBrowserOpened, isTrue);
      expect(capturedAuthUrl.queryParameters['code_challenge_method'], equals('S256'));
      expect(capturedTokenBody['code'], equals('auth_code_xyz'));
      expect(capturedTokenBody['code_verifier'], isNotEmpty);
      expect(capturedTokenBody['client_secret'], equals(OAuthService.rcloneOneDriveClientSecret));

      expect(waitCalls, equals(1));
      expect(tokenAttempts, equals(2));
      expect(meDriveAttempts, equals(1));
      expect(meDrivesAttempts, equals(1));
      expect(result['access_token'], equals('onedrive_access_123'));
      expect(result['drive_id'], equals('business_drive_xyz'));
      expect(result['drive_type'], equals('business'));
    });

    test('authenticate retries Google Drive token exchange on transient foreground DNS glitch', () async {
      var tokenAttempts = 0;

      final mockClient = MockClient((request) async {
        if (request.url.toString() == 'https://oauth2.googleapis.com/token') {
          tokenAttempts++;
          if (tokenAttempts <= 2) {
            throw const SocketException(
              "Failed host lookup: 'oauth2.googleapis.com'",
              osError: OSError('No address associated with hostname', 7),
            );
          }
          return http.Response(
            jsonEncode({
              'access_token': 'gdrive_access_789',
              'refresh_token': 'gdrive_refresh_012',
              'token_type': 'Bearer',
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      late Future<http.Response> callbackFuture;
      final service = OAuthService.forTesting(
        httpClient: mockClient,
        isMobilePlatform: () => true,
        isAppInForeground: () => true,
        retryDelays: const [
          Duration(milliseconds: 1),
          Duration(milliseconds: 1),
          Duration(milliseconds: 1),
        ],
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final state = authUrl.queryParameters['state']!;
          callbackFuture = http.get(
            redirectUri.replace(
              queryParameters: {'code': 'gdrive_code_111', 'state': state},
            ),
          );
          return true;
        },
      );

      final result = await service.authenticate(
        providerType: 'drive',
        clientId: OAuthService.rcloneDriveClientId,
        timeout: const Duration(seconds: 10),
      );
      await callbackFuture;

      expect(tokenAttempts, equals(3));
      expect(result['access_token'], equals('gdrive_access_789'));
    });

    test('authenticate handles Dropbox flow, non-mobile retry exhaustion, and Graph failure tolerance', () async {
      // 1. Dropbox succeeds even when browserLauncher returns false
      final dbClient = MockClient((request) async {
        expect(request.url.toString(), equals('https://api.dropboxapi.com/oauth2/token'));
        return http.Response(jsonEncode({'access_token': 'db_tok'}), 200);
      });
      bool? openedFlag;
      late Future<http.Response> dbCallback;
      final dbService = OAuthService.forTesting(
        httpClient: dbClient,
        isMobilePlatform: () => false,
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final state = authUrl.queryParameters['state']!;
          dbCallback = http.get(
            redirectUri.replace(queryParameters: {'code': 'db_code', 'state': state}),
          );
          return false;
        },
      );
      final dbTokens = await dbService.authenticate(
        providerType: 'dropbox',
        clientId: OAuthService.rcloneDropboxClientId,
        onAuthUrlReady: (_, opened) => openedFlag = opened,
      );
      await dbCallback;
      expect(openedFlag, isFalse);
      expect(dbTokens['access_token'], equals('db_tok'));

      // 2. Non-mobile exhausts retries and rethrows without calling waitForForeground
      var failAttempts = 0;
      var waitCalls = 0;
      final failClient = MockClient((request) async {
        failAttempts++;
        throw const SocketException('Network unreachable');
      });
      late Future<http.Response> failCallback;
      final failService = OAuthService.forTesting(
        httpClient: failClient,
        isMobilePlatform: () => false,
        isAppInForeground: () => false,
        waitForForeground: (_) async => waitCalls++,
        retryDelays: const [Duration(milliseconds: 1), Duration(milliseconds: 1)],
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final state = authUrl.queryParameters['state']!;
          failCallback = http.get(
            redirectUri.replace(queryParameters: {'code': 'c', 'state': state}),
          );
          return true;
        },
      );
      await expectLater(
        () => failService.authenticate(
          providerType: 'drive',
          clientId: OAuthService.rcloneDriveClientId,
        ),
        throwsA(isA<SocketException>()),
      );
      await failCallback;
      expect(failAttempts, equals(3)); // 1 initial + 2 retries
      expect(waitCalls, equals(0));
    });

    test('authenticate handles loopback HTTP edge cases: favicon, unknown path, CSRF state mismatch, OAuth error, and unsupported provider', () async {
      final service = OAuthService.forTesting(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        browserLauncher: (_) async => true,
      );

      // Unsupported provider
      await expectLater(
        () => service.authenticate(providerType: 'unsupported_provider', clientId: 'id'),
        throwsUnsupportedError,
      );

      // Loopback: favicon (404), non-callback (404), POST (405), and forged state mismatch (400)
      // are all rejected without aborting the active login session, so the real callback succeeds.
      late Future<List<http.Response>> mismatchResponses;
      final mismatchService = OAuthService.forTesting(
        httpClient: MockClient(
          (_) async => http.Response(jsonEncode({'access_token': 'ok_after_probe'}), 200),
        ),
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final validState = authUrl.queryParameters['state']!;
          mismatchResponses = () async {
            final fav = await http.get(redirectUri.replace(path: '/favicon.ico'));
            final other = await http.get(redirectUri.replace(path: '/other'));
            final postAttempt = await http.post(redirectUri);
            final bad = await http.get(
              redirectUri.replace(queryParameters: {'code': 'abc', 'state': 'wrong_state'}),
            );
            final good = await http.get(
              redirectUri.replace(queryParameters: {'code': 'valid_code', 'state': validState}),
            );
            return [fav, other, postAttempt, bad, good];
          }();
          return true;
        },
      );

      final probeTokens = await mismatchService.authenticate(
        providerType: 'drive',
        clientId: OAuthService.rcloneDriveClientId,
      );
      expect(probeTokens['access_token'], equals('ok_after_probe'));
      final responses = await mismatchResponses;
      expect(responses[0].statusCode, equals(404));
      expect(responses[1].statusCode, equals(404));
      expect(responses[2].statusCode, equals(405));
      expect(responses[3].statusCode, equals(400));
      expect(responses[4].statusCode, equals(200));

      // OAuth error_description returned by provider
      late Future<http.Response> errResponse;
      final errService = OAuthService.forTesting(
        httpClient: MockClient((_) async => http.Response('{}', 200)),
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          errResponse = http.get(
            redirectUri.replace(
              queryParameters: {
                'error': 'access_denied',
                'error_description': 'User cancelled consent',
              },
            ),
          );
          return true;
        },
      );
      await expectLater(
        () => errService.authenticate(
          providerType: 'drive',
          clientId: OAuthService.rcloneDriveClientId,
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('User cancelled consent'),
          ),
        ),
      );
      expect((await errResponse).statusCode, equals(400));
    });

    test('port 53682 conflict throws for defaultClientId and falls back to ephemeral port for custom clientId', () async {
      final occupiedServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        OAuthService.rcloneOAuthPort,
      );
      addTearDown(() => occupiedServer.close(force: true));

      late Future<http.Response> callbackFuture;
      final service = OAuthService.forTesting(
        httpClient: MockClient(
          (_) async => http.Response(jsonEncode({'access_token': 'custom_ok'}), 200),
        ),
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final state = authUrl.queryParameters['state']!;
          callbackFuture = http.get(
            redirectUri.replace(
              host: '127.0.0.1',
              queryParameters: {'code': 'custom_code', 'state': state},
            ),
          );
          return true;
        },
      );

      // Default clientId requires port 53682 -> throws
      await expectLater(
        () => service.authenticate(
          providerType: 'drive',
          clientId: OAuthService.rcloneDriveClientId,
        ),
        throwsA(
          isA<Exception>().having((e) => e.toString(), 'message', contains('53682')),
        ),
      );

      // UnifyCloud Drive Desktop client falls back to an ephemeral 127.0.0.1 port and completes
      Uri? ucReadyUrl;
      late Future<http.Response> ucCallbackFuture;
      late Map<String, String> ucTokenBody;
      final ucService = OAuthService.forTesting(
        httpClient: MockClient((request) async {
          ucTokenBody = request.bodyFields;
          return http.Response(jsonEncode({'access_token': 'uc_ok'}), 200);
        }),
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final state = authUrl.queryParameters['state']!;
          ucCallbackFuture = http.get(
            redirectUri.replace(
              queryParameters: {'code': 'uc_code', 'state': state},
            ),
          );
          return true;
        },
      );
      final ucTokens = await ucService.authenticate(
        providerType: 'drive',
        clientId: OAuthService.getUnifyCloudClientId('drive')!,
        clientSecret: OAuthService.getUnifyCloudClientSecret('drive'),
        onAuthUrlReady: (url, _) => ucReadyUrl = url,
      );
      expect((await ucCallbackFuture).statusCode, equals(200));
      final ucRedirect = Uri.parse(ucReadyUrl!.queryParameters['redirect_uri']!);
      expect(ucRedirect.host, equals('127.0.0.1'));
      expect(ucRedirect.port, isNot(equals(OAuthService.rcloneOAuthPort)));
      expect(ucRedirect.port, greaterThan(0));
      expect(ucTokenBody['client_id'], equals(OAuthService.getUnifyCloudClientId('drive')));
      expect(ucTokenBody['client_secret'], equals(OAuthService.getUnifyCloudClientSecret('drive')));
      expect(ucTokens['access_token'], equals('uc_ok'));

      // Custom clientId falls back to an ephemeral port and completes
      Uri? readyUrl;
      final tokens = await service.authenticate(
        providerType: 'drive',
        clientId: 'custom-user-client-id',
        onAuthUrlReady: (url, _) => readyUrl = url,
      );
      expect((await callbackFuture).statusCode, equals(200));
      final usedRedirect = Uri.parse(readyUrl!.queryParameters['redirect_uri']!);
      expect(usedRedirect.host, equals('127.0.0.1'));
      expect(usedRedirect.port, isNot(equals(OAuthService.rcloneOAuthPort)));
      expect(usedRedirect.port, greaterThan(0));
      expect(tokens['access_token'], equals('custom_ok'));
    });

    test('authenticate does not retry non-network HTTP 400 and formats non-JSON HTTP 500 cleanly', () async {
      var tokenAttempts = 0;
      var waitCalls = 0;

      final mockClient = MockClient((request) async {
        tokenAttempts++;
        if (tokenAttempts == 1) {
          return http.Response(
            jsonEncode({
              'error': 'invalid_grant',
              'error_description': 'Authorization code expired',
            }),
            400,
          );
        }
        return http.Response('Internal Server Error', 500);
      });

      late Future<http.Response> callbackFuture;
      final service = OAuthService.forTesting(
        httpClient: mockClient,
        isMobilePlatform: () => true,
        isAppInForeground: () => false,
        waitForForeground: (_) async => waitCalls++,
        retryDelays: const [Duration(milliseconds: 1)],
        browserLauncher: (authUrl) async {
          final redirectUri = Uri.parse(authUrl.queryParameters['redirect_uri']!);
          final state = authUrl.queryParameters['state']!;
          callbackFuture = http.get(
            redirectUri.replace(queryParameters: {'code': 'bad_code', 'state': state}),
          );
          return true;
        },
      );

      await expectLater(
        () => service.authenticate(
          providerType: 'drive',
          clientId: OAuthService.rcloneDriveClientId,
          timeout: const Duration(seconds: 10),
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('invalid_grant: Authorization code expired'),
          ),
        ),
      );
      await callbackFuture;
      expect(tokenAttempts, equals(1));
      expect(waitCalls, equals(0));

      await expectLater(
        () => service.exchangeCodeForTokens(
          config: OAuthService.supportedProviders['drive']!,
          clientId: 'id',
          code: 'c',
          redirectUri: 'http://localhost:53682/',
        ),
        throwsA(
          isA<Exception>().having((e) => e.toString(), 'message', contains('HTTP 500')),
        ),
      );
    });

    test('getOneDriveDriveInfo returns null cleanly when Graph API fails', () async {
      final service = OAuthService(
        MockClient((_) async => http.Response('Unauthorized', 401)),
      );
      expect(await service.getOneDriveDriveInfo(accessToken: 'bad'), isNull);
    });
  });
}

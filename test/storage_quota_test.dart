import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/models/cloud_models.dart';
import 'package:unifycloud/src/providers/cloud_accounts_provider.dart';
import 'package:unifycloud/src/ui/screens/home_screen.dart';
import 'package:unifycloud/src/ui/widgets/expandable_error_box.dart';

class MockCloudAccountsNotifier extends CloudAccountsNotifier {
  MockCloudAccountsNotifier(this.initialState);
  final CloudAccountsState initialState;

  @override
  CloudAccountsState build() => initialState;
}

void main() {
  group('StorageQuota Unit & Formatting Tests', () {
    test('StorageQuota.formatBytes formats units correctly', () {
      expect(StorageQuota.formatBytes(-1), equals('--'));
      expect(StorageQuota.formatBytes(0), equals('0 B'));
      expect(StorageQuota.formatBytes(500), equals('500.0 B'));
      expect(StorageQuota.formatBytes(1024), equals('1.0 KB'));
      expect(StorageQuota.formatBytes(1024 * 1024 * 50), equals('50.0 MB'));
      expect(StorageQuota.formatBytes(1024 * 1024 * 1024 * 15), equals('15.0 GB'));
      expect(StorageQuota.formatBytes(1024 * 1024 * 1024 * 1024 * 2), equals('2.0 TB'));
    });

    test('StorageQuota calculates effective values and percentages', () {
      const q1 = StorageQuota(
        total: 100 * 1024 * 1024 * 1024,
        used: 25 * 1024 * 1024 * 1024,
        free: 75 * 1024 * 1024 * 1024,
      );
      expect(q1.hasData, isTrue);
      expect(q1.effectiveTotal, equals(100 * 1024 * 1024 * 1024));
      expect(q1.effectiveUsed, equals(25 * 1024 * 1024 * 1024));
      expect(q1.effectiveFree, equals(75 * 1024 * 1024 * 1024));
      expect(q1.usedPercentage, closeTo(0.25, 0.001));

      const q2 = StorageQuota(
        total: 100 * 1024 * 1024 * 1024,
        free: 60 * 1024 * 1024 * 1024,
      );
      expect(q2.hasData, isTrue);
      expect(q2.effectiveUsed, equals(40 * 1024 * 1024 * 1024));
      expect(q2.usedPercentage, closeTo(0.40, 0.001));

      const q3 = StorageQuota();
      expect(q3.hasData, isFalse);
      expect(q3.effectiveTotal, equals(0));
      expect(q3.effectiveUsed, equals(0));
      expect(q3.usedPercentage, equals(0.0));
    });

    test('StorageQuota serializes to and from JSON', () {
      final jsonMap = {'total': 1000, 'used': 300, 'free': 700};
      final quota = StorageQuota.fromJson(jsonMap);
      expect(quota.total, equals(1000));
      expect(quota.used, equals(300));
      expect(quota.free, equals(700));

      final serialized = quota.toJson();
      expect(serialized, equals(jsonMap));
    });
  });

  group('CloudAccountsState Aggregate Storage Tests', () {
    test('Calculates aggregate storage metrics across multiple remotes', () {
      const state = CloudAccountsState(
        remotes: [
          CloudRemote(
            name: 'GoogleDrive',
            type: 'drive',
            quota: StorageQuota(
              total: 15 * 1024 * 1024 * 1024,
              used: 5 * 1024 * 1024 * 1024,
              free: 10 * 1024 * 1024 * 1024,
            ),
          ),
          CloudRemote(
            name: 'DiscoLocale',
            type: 'local',
            quota: StorageQuota(
              total: 500 * 1024 * 1024 * 1024,
              used: 200 * 1024 * 1024 * 1024,
              free: 300 * 1024 * 1024 * 1024,
            ),
          ),
          CloudRemote(name: 'SFTPBackup', type: 'sftp'),
        ],
      );

      expect(state.hasStorageData, isTrue);
      expect(state.totalStorageBytes, equals(515 * 1024 * 1024 * 1024));
      expect(state.usedStorageBytes, equals(205 * 1024 * 1024 * 1024));
      expect(state.freeStorageBytes, equals(310 * 1024 * 1024 * 1024));
      expect(state.usedStoragePercentage, closeTo(205.0 / 515.0, 0.001));
    });
  });

  group('HomeScreen Storage Overview & States Widget Tests', () {
    Widget buildHome(CloudAccountsState state) {
      return ProviderScope(
        key: UniqueKey(),
        overrides: [
          cloudAccountsProvider.overrideWith(() => MockCloudAccountsNotifier(state)),
        ],
        child: const MaterialApp(
          locale: Locale('it'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: HomeScreen(),
        ),
      );
    }

    testWidgets('displays actual numbers and exact LinearProgressIndicator values for aggregate storage',
        (tester) async {
      const gDriveQuota = StorageQuota(
        total: 100 * 1024 * 1024 * 1024,
        used: 25 * 1024 * 1024 * 1024,
        free: 75 * 1024 * 1024 * 1024,
      );
      const localQuota = StorageQuota(
        total: 400 * 1024 * 1024 * 1024,
        used: 100 * 1024 * 1024 * 1024,
        free: 300 * 1024 * 1024 * 1024,
      );

      await tester.pumpWidget(
        buildHome(
          const CloudAccountsState(
            remotes: [
              CloudRemote(name: 'GoogleDrive', type: 'drive', quota: gDriveQuota),
              CloudRemote(name: 'DiscoLocale', type: 'local', quota: localQuota),
            ],
          ),
        ),
      );

      expect(find.text('Panoramica Storage Aggregato'), findsOneWidget);
      expect(find.text('125.0 GB / 500.0 GB'), findsOneWidget);
      expect(find.text('25.0% occupato'), findsOneWidget);
      expect(find.text('375.0 GB disponibili'), findsOneWidget);
      expect(find.text('25.0 GB / 100.0 GB'), findsOneWidget);
      expect(find.text('75.0 GB liberi'), findsOneWidget);
      expect(find.text('100.0 GB / 400.0 GB'), findsOneWidget);
      expect(find.text('300.0 GB liberi'), findsOneWidget);

      final indicators = tester
          .widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .toList();
      expect(indicators, hasLength(3));
      expect(indicators[0].value, closeTo(0.25, 0.001));
      expect(indicators[1].value, closeTo(0.25, 0.001));
      expect(indicators[2].value, closeTo(0.25, 0.001));
    });

    testWidgets('renders empty state, calculating-quota state, loading state, and error state accurately',
        (tester) async {
      // Empty remotes state
      await tester.pumpWidget(buildHome(const CloudAccountsState()));
      expect(find.text('Nessun Provider Cloud Collegato'), findsOneWidget);
      expect(find.text('Aggiungi Primo Cloud'), findsOneWidget);

      // Remotes without quota => calculating message + indeterminate LinearProgressIndicator
      await tester.pumpWidget(
        buildHome(
          const CloudAccountsState(
            remotes: [CloudRemote(name: 'MySFTP', type: 'sftp')],
          ),
        ),
      );
      expect(find.text('Calcolo quote storage in corso o spazio illimitato...'), findsOneWidget);
      final calcIndicators = tester
          .widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .toList();
      expect(calcIndicators, isNotEmpty);
      expect(calcIndicators.first.value, isNull);

      // Loading state
      await tester.pumpWidget(
        buildHome(const CloudAccountsState(isLoading: true)),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Error state
      await tester.pumpWidget(
        buildHome(const CloudAccountsState(error: 'Failed to load remotes')),
      );
      expect(find.byType(ExpandableErrorBox), findsOneWidget);
    });
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/l10n/l10n_extension.dart';
import 'package:unifycloud/src/ui/widgets/expandable_error_box.dart';

void main() {
  group('ExpandableErrorBox Widget Tests', () {
    final longSampleError = List.generate(
      25,
      (i) => 'Line $i: Exception at backend/drive.go:${100 + i} -> oauth token failed',
    ).join('\n');

    Widget createTestApp({
      String? error,
      bool initiallyExpanded = false,
      Color? accentColor,
      ThemeData? theme,
    }) {
      return MaterialApp(
        theme: theme,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(
          body: Center(
            child: ExpandableErrorBox(
              error: error ?? longSampleError,
              initiallyExpanded: initiallyExpanded,
              accentColor: accentColor,
            ),
          ),
        ),
      );
    }

    testWidgets(
        'Collapsed state shows truncated preview Text, accent styling, and toggles to SelectableText',
        (tester) async {
      await tester.pumpWidget(createTestApp(accentColor: Colors.orange));
      await tester.pumpAndSettle();

      expect(find.text('Error Details'), findsOneWidget);
      expect(find.text('Expand'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);
      expect(find.text('Copy error'), findsNothing);

      final preview = tester.widget<Text>(find.text(longSampleError));
      expect(preview.maxLines, 2);
      expect(preview.overflow, TextOverflow.ellipsis);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.bug_report_outlined)).color,
        Colors.orange.withValues(alpha: 0.9),
      );

      // Expand -> SelectableText & Collapse visible
      await tester.tap(find.text('Error Details'));
      await tester.pumpAndSettle();

      expect(find.text('Collapse'), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      expect(find.text('Copy error'), findsOneWidget);
      final selectable = tester.widget<SelectableText>(find.byType(SelectableText));
      expect(selectable.data, longSampleError);

      // Collapse again -> back to preview
      await tester.tap(find.text('Collapse'));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsNothing);
      expect(find.text('Expand'), findsOneWidget);
    });

    testWidgets(
        'Copy error writes clipboard, shows SnackBar feedback, resets after 2s, and cleans timer on dispose',
        (tester) async {
      final clipboardCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        clipboardCalls.add(call);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(createTestApp(initiallyExpanded: true));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Copy error'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final setDataCall = clipboardCalls.lastWhere(
        (c) => c.method == 'Clipboard.setData',
      );
      expect((setDataCall.arguments as Map)['text'], longSampleError);
      expect(find.text('Copied!'), findsOneWidget);
      expect(find.text('Error details copied to clipboard'), findsOneWidget);

      // Wait >2s so _copied reverts to false
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Copy error'), findsOneWidget);

      // Tap again and dispose mid-timer to confirm timer cancellation is safe
      await tester.tap(find.text('Copy error'));
      await tester.pump();
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Expanded multi-line error actually scrolls Scrollable offset and adapts container fill to dark theme',
        (tester) async {
      await tester.pumpWidget(
        createTestApp(
          initiallyExpanded: true,
          theme: ThemeData.dark(),
        ),
      );
      await tester.pumpAndSettle();

      final scrollView = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      final controller = scrollView.controller!;
      expect(controller.offset, 0.0);

      // Verify dark-theme translucent black background on expanded error box
      final expandedContainer = tester
          .widgetList<Container>(find.byType(Container))
          .firstWhere((c) {
        final dec = c.decoration;
        return dec is BoxDecoration &&
            dec.color == Colors.black.withValues(alpha: 0.3);
      });
      expect(expandedContainer, isNotNull);

      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(0.0));

      // Report Issue button opens GitLab preview dialog
      expect(find.text('Report Issue'), findsOneWidget);
      await tester.tap(find.text('Report Issue'));
      await tester.pumpAndSettle();
      expect(find.text('Report Issue on GitLab'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Report Issue on GitLab'), findsNothing);
    });
  });
}

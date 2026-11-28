import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unifycloud/src/ui/widgets/adaptive_draggable.dart';

void main() {
  group('AdaptiveDraggable Tests', () {
    testWidgets('Touch swipe scrolls ListView and cancels delayed drag on early movement',
        (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      var dragStarted = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView.builder(
              controller: scrollController,
              itemCount: 50,
              itemBuilder: (context, index) {
                return AdaptiveDraggable<String>(
                  data: 'item_$index',
                  touchDelay: const Duration(milliseconds: 300),
                  onDragStarted: () => dragStarted = true,
                  feedback: Material(child: Text('Dragging $index')),
                  child: SizedBox(height: 80, child: Text('Item $index')),
                );
              },
            ),
          ),
        ),
      );

      await tester.drag(find.text('Item 0'), const Offset(0, -240));
      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(100.0));
      expect(dragStarted, isFalse);

      // Even after waiting past touchDelay, moved gesture must not revive drag
      await tester.pump(const Duration(milliseconds: 400));
      expect(dragStarted, isFalse);
    });

    testWidgets(
        'Touch hold triggers haptic feedback, completes drop on DragTarget, and supports disabling haptic',
        (tester) async {
      final haptics = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments?.toString() ?? 'default');
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      var started = 0;
      var completed = 0;
      var cancelled = 0;
      String? droppedData;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AdaptiveDraggable<String>(
                  data: 'payload_1',
                  touchDelay: const Duration(milliseconds: 250),
                  onDragStarted: () => started++,
                  onDragCompleted: () => completed++,
                  onDraggableCanceled: (_, _) => cancelled++,
                  feedback: const Material(child: Text('Feedback')),
                  child: const SizedBox(
                    width: 120,
                    height: 60,
                    child: Center(child: Text('TouchSource')),
                  ),
                ),
                const SizedBox(height: 80),
                DragTarget<String>(
                  onAcceptWithDetails: (details) => droppedData = details.data,
                  builder: (_, _, _) => const SizedBox(
                    width: 140,
                    height: 80,
                    child: Center(child: Text('DropTarget')),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('TouchSource')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(started, 0);

      await tester.pump(const Duration(milliseconds: 200));
      expect(started, 1);
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      expect(find.text('Feedback'), findsOneWidget);

      await gesture.moveTo(tester.getCenter(find.text('DropTarget')));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(droppedData, 'payload_1');
      expect(completed, 1);
      expect(cancelled, 0);

      // Re-pump with hapticFeedbackOnStart = false -> no new haptic call
      haptics.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: AdaptiveDraggable<String>(
                data: 'no_haptic',
                touchDelay: const Duration(milliseconds: 150),
                hapticFeedbackOnStart: false,
                onDragStarted: () => started++,
                feedback: const Material(child: Text('Feedback2')),
                child: const Text('QuietSource'),
              ),
            ),
          ),
        ),
      );
      final g2 = await tester.startGesture(tester.getCenter(find.text('QuietSource')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(started, 2);
      expect(haptics, isEmpty);
      await g2.up();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'Mouse click-and-drag starts immediately past slop, cancels outside target, and ignores touchDelay',
        (tester) async {
      var dragStarted = false;
      var cancelledCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const MaterialScrollBehavior().copyWith(
            dragDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
            },
          ),
          home: Scaffold(
            body: ListView.builder(
              itemCount: 30,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return AdaptiveDraggable<String>(
                    data: 'mouse_item',
                    touchDelay: const Duration(seconds: 5),
                    onDragStarted: () => dragStarted = true,
                    onDraggableCanceled: (_, _) => cancelledCount++,
                    feedback: const Material(child: Text('MouseFeedback')),
                    child: const SizedBox(height: 80, child: Text('MouseSource')),
                  );
                }
                return SizedBox(height: 80, child: Text('Spacer $index'));
              },
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('MouseSource')),
        kind: PointerDeviceKind.mouse,
      );

      // Zero-movement mouse down while Scrollable competes in gesture arena does NOT start drag
      await tester.pump();
      expect(dragStarted, isFalse);

      // Moving immediately triggers drag despite 5s touchDelay
      await gesture.moveBy(const Offset(35, 0));
      await tester.pump();
      expect(dragStarted, isTrue);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(cancelledCount, 1);
    });

    testWidgets(
        'touchDragEnabled=false blocks touch drag (allowing onLongPress) while mouse drag still works',
        (tester) async {
      var dragStarted = false;
      var longPressed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: AdaptiveDraggable<String>(
                data: 'disabled_touch',
                touchDelay: const Duration(milliseconds: 150),
                touchDragEnabled: false,
                onDragStarted: () => dragStarted = true,
                feedback: const Material(child: Text('Dragging')),
                child: GestureDetector(
                  onLongPress: () => longPressed = true,
                  child: const Text('TargetItem'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.longPress(find.text('TargetItem'));
      await tester.pumpAndSettle();
      expect(dragStarted, isFalse);
      expect(longPressed, isTrue);

      // Mouse drag remains active even with touchDragEnabled: false
      final mouse = await tester.startGesture(
        tester.getCenter(find.text('TargetItem')),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(dragStarted, isTrue);
      await mouse.up();
      await tester.pumpAndSettle();
    });

    testWidgets('Disposing mid-delay cleanly cancels pending timer without callback',
        (tester) async {
      var dragStarted = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdaptiveDraggable<String>(
              data: 'temp',
              touchDelay: const Duration(milliseconds: 300),
              onDragStarted: () => dragStarted = true,
              feedback: const Material(child: Text('Temp')),
              child: const Text('DisposingSource'),
            ),
          ),
        ),
      );

      final g = await tester.startGesture(tester.getCenter(find.text('DisposingSource')));
      await tester.pump(const Duration(milliseconds: 100));

      // Dispose widget before 300ms timer fires
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      await tester.pump(const Duration(milliseconds: 400));
      await g.up();

      expect(dragStarted, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}

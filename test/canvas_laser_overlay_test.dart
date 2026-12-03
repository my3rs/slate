import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart';
import 'package:slate/core/widgets/canvas_laser_overlay.dart';
import 'package:slate/features/whiteboard/slate_markdraw_controller.dart';

void main() {
  group('CanvasLaserOverlay', () {
    testWidgets('tracks hover dot, draws multi-stroke trails, and decays cleanly',
        (tester) async {
      final key = GlobalKey<CanvasLaserOverlayState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox.expand(
              child: CanvasLaserOverlay(
                key: key,
                enabled: true,
                decayDuration: const Duration(milliseconds: 200),
              ),
            ),
          ),
        ),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(50, 50));
      await tester.pump();
      await mouse.moveTo(const Offset(120, 120));
      await tester.pump();
      expect(key.currentState!.pointerPosition, const Offset(120, 120));
      expect(key.currentState!.isDrawing, isFalse);

      // Stroke 1
      await mouse.down(const Offset(120, 120));
      await tester.pump(const Duration(milliseconds: 16));
      await mouse.moveTo(const Offset(200, 160));
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentState!.isDrawing, isTrue);
      expect(key.currentState!.activeStrokeCount, 1);
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentState!.isDrawing, isFalse);

      // Stroke 2 immediately while stroke 1 is still fading
      await mouse.down(const Offset(240, 200));
      await tester.pump(const Duration(milliseconds: 16));
      await mouse.moveTo(const Offset(300, 240));
      await tester.pump(const Duration(milliseconds: 16));
      expect(key.currentState!.activeStrokeCount, 2);
      await mouse.up();
      await tester.pump();

      // Hover exit clears pointer dot
      await mouse.removePointer();
      await tester.pump();
      expect(key.currentState!.pointerPosition, isNull);
    });

    testWidgets(
        'consumePointerEvents blocks primary taps while forwarding scroll and secondary pan',
        (tester) async {
      var underlyingTapped = false;
      var scrollEvents = 0;
      Offset? panStartedAt;
      Offset? panDelta;
      var panEnded = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => underlyingTapped = true,
                  child: const SizedBox.expand(),
                ),
                CanvasLaserOverlay(
                  enabled: true,
                  consumePointerEvents: true,
                  onPointerSignal: (_) => scrollEvents++,
                  onSecondaryPanStart: (pos) => panStartedAt = pos,
                  onSecondaryPanUpdate: (delta) => panDelta = delta,
                  onSecondaryPanEnd: () => panEnded = true,
                ),
              ],
            ),
          ),
        ),
      );

      // Primary tap should be absorbed by laser overlay, not trigger underlying canvas
      await tester.tapAt(const Offset(150, 150));
      await tester.pump();
      expect(underlyingTapped, isFalse);

      // Wheel scroll signal should be forwarded
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      tester.binding.handlePointerEvent(
        pointer.hover(const Offset(150, 150)),
      );
      tester.binding.handlePointerEvent(
        pointer.scroll(const Offset(0, -40)),
      );
      await tester.pump();
      expect(scrollEvents, 1);

      // Secondary mouse drag should forward pan start/update/end
      final rightMouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await rightMouse.down(const Offset(200, 200));
      await tester.pump();
      await rightMouse.moveTo(const Offset(240, 215));
      await tester.pump();
      await rightMouse.up();
      await tester.pump();

      expect(panStartedAt, const Offset(200, 200));
      expect(panDelta, const Offset(40, 15));
      expect(panEnded, isTrue);
    });

    testWidgets('disabled overlay ignores pointer events', (tester) async {
      final key = GlobalKey<CanvasLaserOverlayState>();
      var underlyingTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => underlyingTapped = true,
                  child: const SizedBox.expand(),
                ),
                CanvasLaserOverlay(
                  key: key,
                  enabled: false,
                  consumePointerEvents: true,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tapAt(const Offset(100, 100));
      await tester.pump();
      expect(underlyingTapped, isTrue);
      expect(key.currentState!.activeStrokeCount, 0);
    });
  });

  group('SlateMarkdrawController laser suppression', () {
    test('hides system cursor and suppresses native markdraw laser trail', () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      controller.switchTool(ToolType.laser);
      expect(controller.cursorForTool, SystemMouseCursors.none);

      controller.onPointerDown(const Offset(10, 10));
      controller.onPointerMove(const Offset(50, 50), const Offset(40, 40));
      controller.onPointerUp(const Offset(50, 50));

      expect(controller.activeTool, isA<LaserTool>());
      expect((controller.activeTool as LaserTool).activeTrail, isEmpty);
    });
  });
}

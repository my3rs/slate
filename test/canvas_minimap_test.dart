import 'package:flutter_test/flutter_test.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element;
import 'package:mind_map_flutter/mind_map_flutter.dart';
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/core/widgets/canvas_minimap.dart';
import 'package:slate/features/mindmap/widgets/mindmap_minimap.dart';
import 'package:slate/features/whiteboard/slate_markdraw_controller.dart';
import 'package:slate/features/whiteboard/widgets/whiteboard_minimap.dart';

void main() {
  group('CanvasMinimapMapper', () {
    test('round-trips world <-> map coordinates accurately', () {
      final mapper = CanvasMinimapMapper.fromBounds(
        contentBounds: const Rect.fromLTWH(-200, -100, 600, 400),
        viewportRect: const Rect.fromLTWH(0, 0, 300, 200),
        mapSize: const Size(200, 124),
        padding: 10,
      );

      const sample = Offset(125.0, 64.0);
      final mapped = mapper.worldToMap(sample);
      final roundTrip = mapper.mapToWorld(mapped);

      expect(roundTrip.dx, closeTo(sample.dx, 1e-6));
      expect(roundTrip.dy, closeTo(sample.dy, 1e-6));
    });

    test('handles empty contentBounds by framing viewportRect', () {
      final mapper = CanvasMinimapMapper.fromBounds(
        contentBounds: null,
        viewportRect: const Rect.fromLTWH(0, 0, 800, 600),
        mapSize: const Size(200, 124),
      );

      final lens = mapper.worldRectToMap(const Rect.fromLTWH(0, 0, 800, 600));
      expect(lens.center.dx, closeTo(100.0, 1e-4));
      expect(lens.center.dy, closeTo(62.0, 1e-4));
      expect(lens.width, lessThan(200.0));
      expect(lens.height, lessThan(124.0));
    });
  });

  group('CanvasMinimap widget', () {
    testWidgets('shows empty label and invokes navigation on tap', (
      tester,
    ) async {
      Offset? navigated;

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Center(
              child: CanvasMinimap(
                contentBounds: null,
                viewportRect: const Rect.fromLTWH(0, 0, 800, 600),
                canvasBackground: Colors.white,
                paintContent: (_, __) {},
                onNavigateToWorldCenter: (center) => navigated = center,
              ),
            ),
          ),
        ),
      );

      expect(find.text('空白画布'), findsOneWidget);

      await tester.tap(find.byType(CanvasMinimap));
      await tester.pump();

      expect(navigated, isNotNull);
      expect(navigated!.dx, closeTo(400.0, 2.0));
      expect(navigated!.dy, closeTo(300.0, 2.0));
    });
  });

  group('WhiteboardMinimap', () {
    testWidgets('updates MarkdrawController viewport when clicked', (
      tester,
    ) async {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      controller.applyResult(
        AddElementResult(
          RectangleElement(
            id: ElementId.generate(),
            x: 1000,
            y: 800,
            width: 300,
            height: 200,
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Center(
              child: WhiteboardMinimap(
                controller: controller,
                canvasSize: const Size(800, 600),
              ),
            ),
          ),
        ),
      );

      final initialOffset = controller.editorState.viewport.offset;
      final minimapRect = tester.getRect(find.byType(WhiteboardMinimap));
      // Tap near bottom-right of minimap where the (1000, 800) rectangle sits.
      await tester.tapAt(
        Offset(minimapRect.right - 24, minimapRect.bottom - 24),
      );
      await tester.pump();

      final updatedOffset = controller.editorState.viewport.offset;
      expect(updatedOffset, isNot(equals(initialOffset)));
      expect(updatedOffset.dx, greaterThan(initialOffset.dx));
      expect(updatedOffset.dy, greaterThan(initialOffset.dy));
    });
  });

  group('MindMapMinimap', () {
    testWidgets('updates MindMapController translation when clicked', (
      tester,
    ) async {
      final controller = MindMapController(
        initialData: MindMapData(
          nodeData: NodeData.create(
            topic: '中心主题',
            children: <NodeData>[
              NodeData.create(topic: '分支 1'),
              NodeData.create(topic: '分支 2'),
            ],
          ),
          theme: MindMapTheme.light,
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.light(),
          home: Scaffold(
            body: Center(
              child: MindMapMinimap(
                controller: controller,
                viewportSize: const Size(800, 600),
              ),
            ),
          ),
        ),
      );

      final initialTranslation = controller.zoomPanManager.translation;
      final minimapRect = tester.getRect(find.byType(MindMapMinimap));
      await tester.tapAt(
        Offset(minimapRect.left + 28, minimapRect.top + 28),
      );
      await tester.pump();

      expect(
        controller.zoomPanManager.translation,
        isNot(equals(initialTranslation)),
      );
    });
  });
}

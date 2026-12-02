import 'package:flutter_test/flutter_test.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/features/whiteboard/slate_markdraw_controller.dart';
import 'package:slate/features/whiteboard/widgets/whiteboard_property_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SlateMarkdrawController', () {
    test('switches back to select tool after drawing a shape', () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      expect(controller.toolLocked, isFalse);

      controller.switchTool(ToolType.rectangle);
      expect(controller.editorState.activeToolType, ToolType.rectangle);

      controller.onPointerDown(const Offset(10, 10));
      controller.onPointerMove(const Offset(110, 80), const Offset(100, 70));
      controller.onPointerUp(const Offset(110, 80));

      expect(controller.editorState.scene.activeElements.length, 1);
      expect(controller.editorState.activeToolType, ToolType.select);
    });

    test('switches back to select tool after freedraw stroke', () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      controller.switchTool(ToolType.freedraw);

      controller.onPointerDown(const Offset(20, 20));
      controller.onPointerMove(const Offset(60, 40), const Offset(40, 20));
      controller.onPointerUp(const Offset(60, 40));

      expect(controller.editorState.scene.activeElements.length, 1);
      expect(controller.editorState.activeToolType, ToolType.select);
    });

    test('text tool starts inline editing and switches back to select tool', () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      controller.switchTool(ToolType.text);
      expect(controller.editorState.activeToolType, ToolType.text);

      controller.onPointerDown(const Offset(50, 50));
      controller.onPointerUp(const Offset(50, 50));

      expect(controller.editingTextElementId, isNotNull);
      expect(controller.editorState.activeToolType, ToolType.select);

      controller.textEditingController.text = 'Hello Slate';
      controller.commitTextEditing();

      expect(controller.editingTextElementId, isNull);
      expect(controller.editorState.activeToolType, ToolType.select);
      expect(controller.editorState.scene.activeElements.length, 1);
      final textElem =
          controller.editorState.scene.activeElements.first as TextElement;
      expect(textElem.text, 'Hello Slate');
    });

    test('groupSelected and ungroupSelected manage groupIds with undo support',
        () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(10, 10));
      controller.onPointerMove(const Offset(90, 70), const Offset(80, 60));
      controller.onPointerUp(const Offset(90, 70));

      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(140, 10));
      controller.onPointerMove(const Offset(220, 70), const Offset(80, 60));
      controller.onPointerUp(const Offset(220, 70));
      controller.cancelTextEditing();

      final elements = controller.editorState.scene.activeElements;
      expect(elements.length, 2);

      // Select both elements
      controller.applyResult(
        SetSelectionResult(elements.map((e) => e.id).toSet()),
      );
      expect(controller.canGroupSelected, isTrue);
      expect(controller.canUngroupSelected, isFalse);

      // Group works even while a non-select tool is active
      final ungroupedOverlay = controller.buildSelectionOverlay();
      expect(ungroupedOverlay, isNotNull);
      expect(ungroupedOverlay!.elementBounds, hasLength(2));

      expect(controller.groupSelected(), isTrue);
      final groupedOverlay = controller.buildSelectionOverlay();
      expect(groupedOverlay, isNotNull);
      expect(groupedOverlay!.elementBounds, isEmpty);

      final grouped = controller.selectedElements;
      expect(grouped.length, 2);
      expect(grouped[0].groupIds, hasLength(1));
      expect(grouped[1].groupIds, equals(grouped[0].groupIds));
      expect(controller.canUngroupSelected, isTrue);

      // Ungroup removes the groupId
      expect(controller.ungroupSelected(), isTrue);
      for (final e in controller.selectedElements) {
        expect(e.groupIds, isEmpty);
      }
      expect(controller.canUngroupSelected, isFalse);

      // Undo restores the grouped state
      controller.undo();
      for (final e in controller.editorState.scene.activeElements) {
        expect(e.groupIds, hasLength(1));
      }
    });

    test('secondary pointer suppression preserves selection and selects group',
        () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(10, 10));
      controller.onPointerMove(const Offset(90, 70), const Offset(80, 60));
      controller.onPointerUp(const Offset(90, 70));

      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(140, 10));
      controller.onPointerMove(const Offset(220, 70), const Offset(80, 60));
      controller.onPointerUp(const Offset(220, 70));
      controller.cancelTextEditing();

      final allIds =
          controller.editorState.scene.activeElements.map((e) => e.id).toSet();
      controller.applyResult(SetSelectionResult(allIds));
      expect(controller.groupSelected(), isTrue);

      // Suppressed secondary click on empty area does not draw or deselect
      controller.beginSecondaryPointerSuppression();
      controller.onPointerDown(const Offset(300, 300));
      controller.onPointerUp(const Offset(300, 300));
      controller.endSecondaryPointerSuppression();

      expect(controller.editorState.scene.activeElements.length, 2);
      expect(controller.editorState.selectedIds, equals(allIds));

      // Clear selection, then right-click on one grouped element -> selects whole group
      controller.applyResult(SetSelectionResult(<ElementId>{}));
      controller.selectElementAtIfUnselected(const Offset(50, 40));
      expect(controller.editorState.selectedIds, equals(allIds));
    });

    test('layer order, alignment, lock, duplicate, and delete work on any tool',
        () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(10, 20));
      controller.onPointerMove(const Offset(90, 80), const Offset(80, 60));
      controller.onPointerUp(const Offset(90, 80));

      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(140, 60));
      controller.onPointerMove(const Offset(220, 120), const Offset(80, 60));
      controller.onPointerUp(const Offset(220, 120));
      controller.cancelTextEditing();

      final initial = controller.editorState.scene.activeElements;
      expect(initial.length, 2);
      final firstId = initial[0].id;
      final secondId = initial[1].id;

      // Layer order: bring first element to front (higher fractional index)
      controller.applyResult(SetSelectionResult(<ElementId>{firstId}));
      expect(controller.bringToFrontSelected(), isTrue);
      expect(
        controller.editorState.scene.orderedElements.last.id,
        firstId,
      );
      expect(controller.sendToBackSelected(), isTrue);
      expect(
        controller.editorState.scene.orderedElements.first.id,
        firstId,
      );

      // Alignment: align both to left edge
      controller.applyResult(SetSelectionResult(<ElementId>{firstId, secondId}));
      expect(controller.alignSelected(AlignmentUtils.alignLeft), isTrue);
      final aligned = controller.selectedElements;
      expect(aligned[0].x, aligned[1].x);

      // Lock toggle
      expect(controller.isSelectionLocked, isFalse);
      expect(controller.toggleLockSelected(), isTrue);
      expect(controller.isSelectionLocked, isTrue);
      expect(controller.toggleLockSelected(), isTrue);
      expect(controller.isSelectionLocked, isFalse);

      // Duplicate adds 2 elements
      expect(controller.duplicateSelected(), isTrue);
      expect(controller.editorState.scene.activeElements.length, 4);

      // Delete removes currently selected (the 2 duplicated elements)
      expect(controller.deleteSelected(), isTrue);
      expect(controller.editorState.scene.activeElements.length, 2);
    });

    testWidgets(
      'WhiteboardPropertyPanel renders all sections and opens pickers cleanly under material_ui',
      (tester) async {
        final controller = SlateMarkdrawController();
        addTearDown(controller.dispose);

        Future<void> pumpPanel() async {
          await tester.pumpWidget(
            MaterialApp(
              theme: SlateTheme.light(),
              builder: (context, child) {
                // ignore: deprecated_member_use
                return MaterialUiCompatibilityBridge(child: child!);
              },
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topRight,
                  child: WhiteboardPropertyPanel(
                    controller: controller,
                    canvasSize: const Size(800, 600),
                  ),
                ),
              ),
            ),
          );
        }

        // 1. Rectangle creation tool (includes ColorPickerButton + Edges)
        controller.switchTool(ToolType.rectangle);
        await pumpPanel();
        expect(find.byType(ColorPickerButton), findsNWidgets(2));
        expect(tester.takeException(), isNull);

        // Tap custom color picker button to verify popup opens cleanly
        await tester.tap(find.byType(ColorPickerButton).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Dismiss popup by tapping outside
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // 2. Arrow creation tool (arrow type + start/end arrowheads)
        controller.switchTool(ToolType.arrow);
        await pumpPanel();
        expect(find.text('起点箭头'), findsOneWidget);
        expect(find.text('终点箭头'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 3. Text creation tool (font family + custom size + text align)
        controller.switchTool(ToolType.text);
        await pumpPanel();
        expect(find.text('字体'), findsOneWidget);
        expect(find.text('文字对齐'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap "更多字体" to verify FontPickerOverlay opens cleanly
        await tester.tap(find.byIcon(Icons.more_horiz_rounded));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      },
    );
  });
}

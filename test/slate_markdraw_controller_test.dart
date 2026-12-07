import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;
import 'package:slate/core/models/document_type.dart';
import 'package:slate/core/models/tab_document.dart';
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/features/whiteboard/slate_markdraw_controller.dart';
import 'package:slate/features/whiteboard/whiteboard_view.dart';
import 'package:slate/features/whiteboard/widgets/whiteboard_property_panel.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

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

    test('centerContent centers small scenes at 100% and fits oversized scenes',
        () {
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      const canvasSize = Size(1000, 800);

      // Empty scene: no-op
      expect(controller.centerContent(canvasSize), isFalse);
      expect(controller.editorState.viewport, const ViewportState());

      // Small element off-center at (500, 400) size 200x100 -> center (600, 450)
      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(500, 400));
      controller.onPointerMove(const Offset(700, 500), const Offset(200, 100));
      controller.onPointerUp(const Offset(700, 500));

      expect(controller.centerContent(canvasSize), isTrue);
      final smallVp = controller.editorState.viewport;
      expect(smallVp.zoom, closeTo(1.0, 1e-6));
      final screenCenterOfSmall = smallVp.sceneToScreen(const Offset(600, 450));
      expect(screenCenterOfSmall.dx, closeTo(500.0, 1e-3));
      expect(screenCenterOfSmall.dy, closeTo(400.0, 1e-3));

      // Oversized scene: add an element far away so width=2400, height=1600
      controller.applyResult(UpdateViewportResult(const ViewportState()));
      controller.switchTool(ToolType.rectangle);
      controller.onPointerDown(const Offset(2700, 1900));
      controller.onPointerMove(const Offset(2900, 2000), const Offset(200, 100));
      controller.onPointerUp(const Offset(2900, 2000));

      expect(controller.centerContent(canvasSize), isTrue);
      final largeVp = controller.editorState.viewport;
      expect(largeVp.zoom, lessThan(1.0));
      // Combined bounds: x=[500..2900] (center 1700), y=[400..2000] (center 1200)
      final screenCenterOfLarge = largeVp.sceneToScreen(const Offset(1700, 1200));
      expect(screenCenterOfLarge.dx, closeTo(500.0, 1e-3));
      expect(screenCenterOfLarge.dy, closeTo(400.0, 1e-3));
    });

    testWidgets(
      'WhiteboardView reveals with opacity/scale animation and centers loaded content',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final workspace = WorkspaceController(
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(workspace.dispose);

        final excalidrawJson = jsonEncode(<String, dynamic>{
          'type': 'excalidraw',
          'version': 2,
          'source': 'slate-test',
          'elements': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'rect-1',
              'type': 'rectangle',
              'x': 600,
              'y': 400,
              'width': 200,
              'height': 100,
              'angle': 0,
              'strokeColor': '#1e1e1e',
              'backgroundColor': 'transparent',
              'fillStyle': 'solid',
              'strokeWidth': 2,
              'strokeStyle': 'solid',
              'roughness': 1,
              'opacity': 100,
              'groupIds': <String>[],
              'seed': 1,
              'version': 1,
              'versionNonce': 1,
              'isDeleted': false,
              'boundElements': null,
              'updated': 1,
              'link': null,
              'locked': false,
            },
          ],
          'appState': <String, dynamic>{
            'viewBackgroundColor': '#ffffff',
          },
        });

        final doc = TabDocument(
          id: 'wb-centered',
          title: '测试白板',
          type: DocumentType.whiteboard,
          initialContent: excalidrawJson,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            builder: (context, child) {
              // ignore: deprecated_member_use
              return MaterialUiCompatibilityBridge(child: child!);
            },
            home: Scaffold(
              body: SizedBox(
                width: 1000,
                height: 800,
                child: WhiteboardView(
                  document: doc,
                  workspace: workspace,
                  onSave: () {},
                  onSaveAs: () {},
                  onOpen: () {},
                  onExportPng: () {},
                  onExportSvg: () {},
                  onImportLibrary: () {},
                  onExportLibrary: () {},
                ),
              ),
            ),
          ),
        );

        // On first frame, canvas starts hidden & slightly scaled down
        final opacityBefore = tester.widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byType(MarkdrawEditor),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        final scaleBefore = tester.widget<AnimatedScale>(
          find.ancestor(
            of: find.byType(MarkdrawEditor),
            matching: find.byType(AnimatedScale),
          ),
        );
        expect(opacityBefore.opacity, 0.0);
        expect(scaleBefore.scale, 0.96);

        // After post-frame callbacks & reveal animation settle
        await tester.pumpAndSettle();

        final opacityAfter = tester.widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byType(MarkdrawEditor),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        final scaleAfter = tester.widget<AnimatedScale>(
          find.ancestor(
            of: find.byType(MarkdrawEditor),
            matching: find.byType(AnimatedScale),
          ),
        );
        expect(opacityAfter.opacity, 1.0);
        expect(scaleAfter.scale, 1.0);

        // Loaded element (center at 700, 450) should be centered in 1000x800 canvas
        final editor = tester.widget<MarkdrawEditor>(find.byType(MarkdrawEditor));
        final vp = editor.controller!.editorState.viewport;
        expect(vp.zoom, closeTo(1.0, 1e-6));
        final screenCenter = vp.sceneToScreen(const Offset(700, 450));
        expect(screenCenter.dx, closeTo(500.0, 1e-3));
        expect(screenCenter.dy, closeTo(400.0, 1e-3));
      },
    );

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

    test('insertImages inserts, cascades, undoes, serializes, and exports PNG/SVG',
        () async {
      // Valid 1x1 red PNG
      final pngBytes = Uint8List.fromList(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==',
        ),
      );
      final controller = SlateMarkdrawController();
      addTearDown(controller.dispose);

      // Start from a non-select tool to verify automatic switch back to select
      controller.switchTool(ToolType.freedraw);

      final inserted = await controller.insertImages(
        <SlateImagePayload>[
          SlateImagePayload(bytes: pngBytes, filename: 'photo_1.png'),
          SlateImagePayload(bytes: pngBytes, filename: 'photo_2.png'),
        ],
        const Size(800, 600),
        sceneCenter: const Offset(200, 150),
      );

      expect(inserted, hasLength(2));
      expect(controller.editorState.activeToolType, ToolType.select);
      expect(controller.selectedElements, hasLength(2));
      expect(controller.editorState.scene.files, hasLength(1)); // deduplicated
      expect(inserted[1].x - inserted[0].x, closeTo(24.0, 1e-6));
      expect(inserted[1].y - inserted[0].y, closeTo(24.0, 1e-6));

      // Excalidraw round-trip preserves image elements & embedded file bytes
      final serialized =
          controller.serializeScene(format: DocumentFormat.excalidraw);
      final reloaded = SlateMarkdrawController();
      addTearDown(reloaded.dispose);
      reloaded.loadFromContent(serialized, 'board.excalidraw');
      expect(
        reloaded.editorState.scene.activeElements.whereType<ImageElement>(),
        hasLength(2),
      );
      expect(reloaded.editorState.scene.files, hasLength(1));

      // Export SVG embeds image data URL and exportPng produces valid PNG bytes
      final svg = controller.exportSvg(selectedOnly: false);
      expect(svg, contains('data:image/png;base64,'));

      final exportedPng = await controller.exportPng(
        scale: 1,
        selectedOnly: false,
      );
      expect(exportedPng, isNotNull);
      expect(exportedPng!.length, greaterThan(8));
      // PNG magic header
      expect(exportedPng.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);

      // Undo removes the whole inserted batch
      controller.undo();
      expect(controller.editorState.scene.activeElements, isEmpty);
      controller.redo();
      expect(controller.editorState.scene.activeElements, hasLength(2));
    });

    testWidgets(
      'WhiteboardPropertyPanel hides stroke/fill controls when only images are selected',
      (tester) async {
        final pngBytes = Uint8List.fromList(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==',
          ),
        );
        final controller = SlateMarkdrawController();
        addTearDown(controller.dispose);

        await tester.runAsync(() async {
          await controller.insertImage(
            pngBytes,
            'sample.png',
            const Size(800, 600),
          );
        });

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

        expect(find.text('不透明度'), findsOneWidget);
        expect(find.text('图层顺序'), findsOneWidget);
        expect(find.text('操作'), findsOneWidget);
        expect(find.text('描边颜色'), findsNothing);
        expect(find.text('背景填充'), findsNothing);
        expect(find.text('手绘风格'), findsNothing);
      },
    );

    testWidgets(
      'WhiteboardView toolbar insert image button inserts image and marks document dirty',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pngBytes = Uint8List.fromList(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==',
          ),
        );

        final workspace = WorkspaceController();
        addTearDown(workspace.dispose);
        workspace.createTab(DocumentType.whiteboard);
        final doc = workspace.activeTab!;

        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            builder: (context, child) {
              // ignore: deprecated_member_use
              return MaterialUiCompatibilityBridge(child: child!);
            },
            home: Scaffold(
              body: WhiteboardView(
                document: doc,
                workspace: workspace,
                onSave: () {},
                onSaveAs: () {},
                onOpen: () {},
                onExportPng: () {},
                onExportSvg: () {},
                onImportLibrary: () {},
                onExportLibrary: () {},
                onPickImages: () async => <SlateImagePayload>[
                  SlateImagePayload(bytes: pngBytes, filename: 'picked.png'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final insertBtn = find.byKey(const ValueKey<String>('wb_tool_insert_image'));
        expect(insertBtn, findsOneWidget);

        await tester.runAsync(() async {
          await tester.tap(insertBtn);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        final editor = tester.widget<MarkdrawEditor>(find.byType(MarkdrawEditor));
        final images = editor.controller!.editorState.scene.activeElements
            .whereType<ImageElement>()
            .toList();
        expect(images, hasLength(1));
        expect(workspace.activeTab!.isDirty, isTrue);
      },
    );
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:markdraw/markdraw.dart' hide TextAlign;
import 'package:material_ui/material_ui.dart' hide Element, SelectionOverlay;
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/data/storage/whiteboard_library_store.dart';
import 'package:slate/features/whiteboard/slate_markdraw_controller.dart';
import 'package:slate/features/whiteboard/widgets/whiteboard_library_panel.dart';

RectangleElement _sampleRect({
  String? id,
  double x = 10,
  double y = 20,
  double width = 120,
  double height = 80,
}) {
  return RectangleElement(
    id: id != null ? ElementId(id) : ElementId.generate(),
    x: x,
    y: y,
    width: width,
    height: height,
  );
}

void main() {
  group('WhiteboardLibraryStore', () {
    late Directory tempDir;
    late File storageFile;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('slate_lib_test_');
      storageFile = File('${tempDir.path}/whiteboard_library.excalidrawlib');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists added items and reloads across instances', () async {
      final store = WhiteboardLibraryStore(
        storageFileResolver: () => storageFile,
      );
      final added = await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '流程图节点',
      );
      expect(added, isNotNull);
      expect(added!.name, '流程图节点');
      expect(store.length, 1);
      expect(await storageFile.exists(), isTrue);

      final reloaded = WhiteboardLibraryStore(
        storageFileResolver: () => storageFile,
      );
      await reloaded.load();
      expect(reloaded.length, 1);
      expect(reloaded.items.first.name, '流程图节点');
      expect(reloaded.items.first.elements.length, 1);

      store.dispose();
      reloaded.dispose();
    });

    test('imports .excalidrawlib, resolves duplicate IDs and empty names',
        () async {
      final store = WhiteboardLibraryStore(
        storageFileResolver: () => storageFile,
      );
      await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '原始素材',
      );

      final exported = store.exportContent();
      // Importing the exact same file again must deduplicate IDs instead of colliding.
      final importedCount = await store.importFromContent(
        exported,
        'sample.excalidrawlib',
      );
      expect(importedCount, 1);
      expect(store.length, 2);
      expect(store.items[0].id, isNot(equals(store.items[1].id)));

      // Empty name in v2 payload gets a fallback Chinese name.
      final unnamedDoc = LibraryDocument(
        items: <LibraryItem>[
          LibraryItem(
            id: 'unnamed-1',
            name: '',
            elements: <Element>[_sampleRect()],
          ),
        ],
      );
      final unnamedJson = ExcalidrawLibCodec.serialize(unnamedDoc);
      final count2 = await store.importFromContent(
        unnamedJson,
        'unnamed.excalidrawlib',
      );
      expect(count2, 1);
      expect(store.items.last.name, '素材 3');

      store.dispose();
    });

    test('supports rename, duplicate, partial export, batch remove, and clear',
        () async {
      final store = WhiteboardLibraryStore(
        storageFileResolver: () => storageFile,
      );
      final a = (await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '服务器',
      ))!;
      final b = (await store.addFromElements(
        elements: <Element>[_sampleRect(x: 30)],
        name: '数据库',
      ))!;

      expect(await store.renameItem(a.id, '应用服务器'), isTrue);
      expect(store.items.first.name, '应用服务器');

      final copy = await store.duplicateItem(a.id);
      expect(copy, isNotNull);
      expect(copy!.name, '应用服务器 副本');
      expect(store.length, 3);

      // Search is case-insensitive
      expect(store.search('服务器').length, 2);
      expect(store.search('数据库').length, 1);
      expect(store.search('不存在'), isEmpty);

      // Partial export only serializes requested IDs
      final partialJson = store.exportContent(itemIds: <String>{b.id});
      final parsedPartial = ExcalidrawLibCodec.parse(partialJson).value;
      expect(parsedPartial.items.length, 1);
      expect(parsedPartial.items.first.name, '数据库');

      // Batch remove
      final removed = await store.removeItems(<String>[a.id, copy.id]);
      expect(removed, 2);
      expect(store.length, 1);
      expect(store.items.first.id, b.id);

      // Clear all
      final cleared = await store.clearAll();
      expect(cleared, 1);
      expect(store.isEmpty, isTrue);

      store.dispose();
    });
  });

  group('WhiteboardLibraryPanel widget', () {
    late WhiteboardLibraryStore store;
    late SlateMarkdrawController controller;

    setUp(() {
      store = WhiteboardLibraryStore(storageFileResolver: () => null);
      controller = SlateMarkdrawController();
    });

    tearDown(() {
      controller.dispose();
      store.dispose();
    });

    Widget wrapPanel({
      VoidCallback? onImport,
      VoidCallback? onExport,
      Future<void> Function(Set<String> ids, {String? suggestedName})?
          onExportSelected,
      ValueChanged<LibraryItem>? onPlaceItem,
      Future<void> Function()? onAddSelection,
      VoidCallback? onClose,
    }) {
      return MaterialApp(
        theme: SlateTheme.light(),
        home: Scaffold(
          body: SizedBox(
            height: 600,
            child: WhiteboardLibraryPanel(
              store: store,
              controller: controller,
              canvasSize: const Size(1000, 700),
              onImportLibrary: onImport ?? () {},
              onExportLibrary: onExport ?? () {},
              onExportSelectedItems: onExportSelected ??
                  (_, {String? suggestedName}) async {},
              onPlaceItem: onPlaceItem ?? (_) {},
              onAddSelectionToLibrary: onAddSelection ?? () async {},
              onClose: onClose ?? () {},
            ),
          ),
        ),
      );
    }

    testWidgets('shows empty state and triggers import', (tester) async {
      var importTapped = false;
      await tester.pumpWidget(
        wrapPanel(onImport: () => importTapped = true),
      );

      expect(find.text('素材库'), findsOneWidget);
      expect(find.text('素材库为空'), findsOneWidget);

      await tester.tap(find.text('导入素材库'));
      await tester.pump();
      expect(importTapped, isTrue);
    });

    testWidgets('lists items, filters by search, places item on tap',
        (tester) async {
      await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '网关图标',
      );
      await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '用户终端',
      );

      LibraryItem? placed;
      await tester.pumpWidget(
        wrapPanel(onPlaceItem: (item) => placed = item),
      );

      expect(find.text('2'), findsOneWidget);
      expect(find.text('网关图标'), findsOneWidget);
      expect(find.text('用户终端'), findsOneWidget);

      // Search filters the grid
      await tester.enterText(find.byType(TextField), '网关');
      await tester.pump();
      expect(find.text('网关图标'), findsOneWidget);
      expect(find.text('用户终端'), findsNothing);

      // Tapping item places it
      await tester.tap(find.text('网关图标'));
      await tester.pump();
      expect(placed?.name, '网关图标');
    });

    testWidgets('supports batch selection, batch export, and batch delete',
        (tester) async {
      final item1 = (await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '组件 A',
      ))!;
      final item2 = (await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '组件 B',
      ))!;

      Set<String>? exportedIds;
      await tester.pumpWidget(
        wrapPanel(
          onExportSelected: (ids, {String? suggestedName}) async {
            exportedIds = ids;
          },
        ),
      );

      // Enter batch management mode
      await tester.tap(find.byTooltip('批量管理'));
      await tester.pump();

      expect(find.text('全选'), findsOneWidget);
      expect(find.text('已选 0'), findsOneWidget);

      // Select first item
      await tester.tap(find.text('组件 A'));
      await tester.pump();
      expect(find.text('已选 1'), findsOneWidget);

      // Export selected
      await tester.tap(find.byTooltip('导出选中素材'));
      await tester.pump();
      expect(exportedIds, <String>{item1.id});

      // Delete selected with confirmation dialog
      await tester.tap(find.byTooltip('删除选中素材'));
      await tester.pumpAndSettle();
      expect(find.text('删除选中素材'), findsOneWidget);

      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(store.length, 1);
      expect(store.items.first.id, item2.id);

      // Flush SlateToast auto-dismiss timer cleanly before teardown.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });
}

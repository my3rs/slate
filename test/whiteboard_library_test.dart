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

    test(
        'imports .excalidrawlib, deduplicates by ID, groups by file name, and persists groups',
        () async {
      final store = WhiteboardLibraryStore(
        storageFileResolver: () => storageFile,
      );
      final existing = (await store.addFromElements(
        elements: <Element>[_sampleRect()],
        name: '原始素材',
      ))!;
      expect(store.groupOf(existing.id), WhiteboardLibraryStore.defaultGroupName);

      final exported = store.exportContent();
      // Re-importing an identical item ID must skip it instead of duplicating.
      final duplicateImport = await store.importFromContent(
        exported,
        'sample.excalidrawlib',
      );
      expect(duplicateImport.importedCount, 0);
      expect(duplicateImport.skippedCount, 1);
      expect(duplicateImport.groupName, 'sample');
      expect(store.length, 1);

      // Importing a mixed batch (1 duplicate ID + 2 new items, including an
      // unnamed item and an intra-batch duplicate ID) only adds unique new items
      // under the file-derived group name.
      final mixedDoc = LibraryDocument(
        items: <LibraryItem>[
          LibraryItem(
            id: existing.id,
            name: '重复项',
            elements: <Element>[_sampleRect()],
          ),
          LibraryItem(
            id: 'aws-ec2',
            name: 'EC2 实例',
            elements: <Element>[_sampleRect(x: 20)],
          ),
          LibraryItem(
            id: 'aws-ec2',
            name: '同文件重复 EC2',
            elements: <Element>[_sampleRect(x: 25)],
          ),
          LibraryItem(
            id: 'unnamed-1',
            name: '',
            elements: <Element>[_sampleRect(x: 40)],
          ),
        ],
      );
      final mixedJson = ExcalidrawLibCodec.serialize(mixedDoc);
      final mixedResult = await store.importFromContent(
        mixedJson,
        '/tmp/AWS 架构图.excalidrawlib',
      );
      expect(mixedResult.groupName, 'AWS 架构图');
      expect(mixedResult.importedCount, 2);
      expect(mixedResult.skippedCount, 2);
      expect(store.length, 3);
      expect(store.items[1].id, 'aws-ec2');
      expect(store.items[1].name, 'EC2 实例');
      expect(store.items[2].name, '素材 3');
      expect(store.groupOf('aws-ec2'), 'AWS 架构图');
      expect(store.groupOf('unnamed-1'), 'AWS 架构图');

      final groups = store.groupedItems();
      expect(groups.map((g) => g.name).toList(), <String>[
        WhiteboardLibraryStore.defaultGroupName,
        'AWS 架构图',
      ]);
      expect(groups[0].items.length, 1);
      expect(groups[1].items.length, 2);

      // Search matches both item name and group name.
      expect(store.groupedItems(query: 'AWS').single.items.length, 2);

      // Reloading from disk preserves group assignments and order.
      final reloaded = WhiteboardLibraryStore(
        storageFileResolver: () => storageFile,
      );
      await reloaded.load();
      expect(reloaded.length, 3);
      expect(reloaded.groupNames, <String>[
        WhiteboardLibraryStore.defaultGroupName,
        'AWS 架构图',
      ]);
      expect(reloaded.groupOf('aws-ec2'), 'AWS 架构图');

      // Group rename and remove work and update persisted metadata.
      expect(await reloaded.renameGroup('AWS 架构图', '云架构'), isTrue);
      expect(reloaded.groupOf('aws-ec2'), '云架构');
      expect(await reloaded.removeGroup('云架构'), 2);
      expect(reloaded.length, 1);
      expect(reloaded.groupNames, <String>[
        WhiteboardLibraryStore.defaultGroupName,
      ]);

      store.dispose();
      reloaded.dispose();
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

    testWidgets('displays imported libraries in collapsible filename groups',
        (tester) async {
      final flowDoc = LibraryDocument(
        items: <LibraryItem>[
          LibraryItem(
            id: 'flow-1',
            name: '判断菱形',
            elements: <Element>[_sampleRect()],
          ),
        ],
      );
      final netDoc = LibraryDocument(
        items: <LibraryItem>[
          LibraryItem(
            id: 'net-1',
            name: '负载均衡',
            elements: <Element>[_sampleRect(x: 20)],
          ),
        ],
      );
      await store.importFromContent(
        ExcalidrawLibCodec.serialize(flowDoc),
        '流程图模板.excalidrawlib',
      );
      await store.importFromContent(
        ExcalidrawLibCodec.serialize(netDoc),
        '网络拓扑.excalidrawlib',
      );

      await tester.pumpWidget(wrapPanel());

      expect(find.text('流程图模板'), findsOneWidget);
      expect(find.text('网络拓扑'), findsOneWidget);
      expect(find.text('判断菱形'), findsOneWidget);
      expect(find.text('负载均衡'), findsOneWidget);

      // Tapping a group header collapses its items.
      await tester.tap(find.text('流程图模板'));
      await tester.pump();
      expect(find.text('判断菱形'), findsNothing);
      expect(find.text('负载均衡'), findsOneWidget);

      // Searching temporarily expands matching groups and matches group name.
      await tester.enterText(find.byType(TextField), '流程图');
      await tester.pump();
      expect(find.text('判断菱形'), findsOneWidget);
      expect(find.text('负载均衡'), findsNothing);
    });
  });
}

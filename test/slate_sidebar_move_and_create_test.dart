import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slate/core/models/document_type.dart';
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/data/storage/local_file_repository.dart';
import 'package:slate/features/workspace/widgets/slate_sidebar.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

class _FakeMovableLocalFileRepository extends LocalFileRepository {
  _FakeMovableLocalFileRepository(this.entriesByFolder);

  final Map<String, List<WorkspaceFileEntry>> entriesByFolder;

  @override
  Future<bool> directoryExists(String path) async =>
      entriesByFolder.containsKey(path);

  @override
  Future<List<WorkspaceFileEntry>> listWorkspaceFiles(String folderPath) async {
    return entriesByFolder[folderPath] ?? const <WorkspaceFileEntry>[];
  }

  @override
  Future<String> moveFile(String sourcePath, String targetDirPath) async {
    final sepIdx = sourcePath.lastIndexOf('/');
    final oldParent = sourcePath.substring(0, sepIdx);
    final fileName = sourcePath.substring(sepIdx + 1);
    final newPath = '$targetDirPath/$fileName';
    if (newPath == sourcePath) return sourcePath;

    final oldList = List<WorkspaceFileEntry>.of(
      entriesByFolder[oldParent] ?? const <WorkspaceFileEntry>[],
    );
    final idx = oldList.indexWhere((e) => e.path == sourcePath);
    if (idx == -1) throw StateError('原文件不存在');
    final entry = oldList.removeAt(idx);
    entriesByFolder[oldParent] = oldList;

    final targetList = List<WorkspaceFileEntry>.of(
      entriesByFolder[targetDirPath] ?? const <WorkspaceFileEntry>[],
    );
    targetList.add(
      WorkspaceFileEntry(
        path: newPath,
        name: entry.name,
        type: entry.type,
        modifiedAt: entry.modifiedAt,
      ),
    );
    entriesByFolder[targetDirPath] = targetList;
    return newPath;
  }

  @override
  Future<String> moveDirectory(
    String sourceDirPath,
    String targetParentDirPath,
  ) async {
    if (targetParentDirPath == sourceDirPath ||
        targetParentDirPath.startsWith('$sourceDirPath/')) {
      throw ArgumentError('不能将文件夹移动到自身或其子文件夹中');
    }
    final sepIdx = sourceDirPath.lastIndexOf('/');
    final oldParent = sourceDirPath.substring(0, sepIdx);
    final folderName = sourceDirPath.substring(sepIdx + 1);
    final newPath = '$targetParentDirPath/$folderName';
    if (newPath == sourceDirPath) return sourceDirPath;

    final oldList = List<WorkspaceFileEntry>.of(
      entriesByFolder[oldParent] ?? const <WorkspaceFileEntry>[],
    );
    final idx = oldList.indexWhere((e) => e.path == sourceDirPath);
    if (idx == -1) throw StateError('原文件夹不存在');
    final entry = oldList.removeAt(idx);
    entriesByFolder[oldParent] = oldList;

    final targetList = List<WorkspaceFileEntry>.of(
      entriesByFolder[targetParentDirPath] ?? const <WorkspaceFileEntry>[],
    );
    targetList.add(
      WorkspaceFileEntry(
        path: newPath,
        name: entry.name,
        isDirectory: true,
        modifiedAt: entry.modifiedAt,
      ),
    );
    entriesByFolder[targetParentDirPath] = targetList;

    final updated = <String, List<WorkspaceFileEntry>>{};
    for (final item in entriesByFolder.entries) {
      String remap(String p) {
        if (p == sourceDirPath) return newPath;
        if (p.startsWith('$sourceDirPath/')) {
          return '$newPath${p.substring(sourceDirPath.length)}';
        }
        return p;
      }

      updated[remap(item.key)] = item.value
          .map(
            (e) => WorkspaceFileEntry(
              path: remap(e.path),
              name: e.name,
              type: e.type,
              isDirectory: e.isDirectory,
              modifiedAt: e.modifiedAt,
            ),
          )
          .toList();
    }
    entriesByFolder
      ..clear()
      ..addAll(updated);
    return newPath;
  }
}

void main() {
  group('SlateSidebar drag-and-drop, folder create, and move-to', () {
    testWidgets(
      'creates whiteboard and mindmap inside folder via right-click menu',
      (tester) async {
        final now = DateTime(2026, 12, 7);
        final repo = _FakeMovableLocalFileRepository(
          <String, List<WorkspaceFileEntry>>{
            '/root': <WorkspaceFileEntry>[
              WorkspaceFileEntry(
                path: '/root/第一章',
                name: '第一章',
                isDirectory: true,
                modifiedAt: now,
              ),
            ],
            '/root/第一章': const <WorkspaceFileEntry>[],
          },
        );

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/root');

        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            home: Scaffold(
              body: SizedBox(
                width: 260,
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => SlateSidebar(
                    workspace: controller,
                    onOpenFilePath: (_) {},
                    onOpenRemoteEntry: (_) {},
                    onSyncPendingRemote: () {},
                    onOpenSettings: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Right-click folder -> 新建白板.
        await tester.tap(find.text('第一章'), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('新建白板'));
        await tester.pumpAndSettle();

        expect(find.text('位置：第一章'), findsOneWidget);
        expect(find.text('.excalidraw'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '勾股定理');
        await tester.tap(find.widgetWithText(FilledButton, '创建'));
        await tester.pumpAndSettle();

        final sep = Platform.pathSeparator;
        expect(controller.activeTab?.type, DocumentType.whiteboard);
        expect(controller.activeTab?.title, '勾股定理');
        expect(
          controller.activeTab?.filePath,
          '/root/第一章$sep勾股定理.excalidraw',
        );

        // Right-click folder -> 新建导图.
        await tester.tap(find.text('第一章'), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('新建导图'));
        await tester.pumpAndSettle();

        expect(find.text('.slate.mm.json'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '知识框架');
        await tester.tap(find.widgetWithText(FilledButton, '创建'));
        await tester.pumpAndSettle();

        expect(controller.activeTab?.type, DocumentType.mindmap);
        expect(controller.activeTab?.title, '知识框架');
        expect(
          controller.activeTab?.filePath,
          '/root/第一章$sep知识框架.slate.mm.json',
        );
      },
    );

    testWidgets(
      'drags file into a folder and back to root header in sidebar',
      (tester) async {
        final now = DateTime(2026, 12, 7);
        final repo = _FakeMovableLocalFileRepository(
          <String, List<WorkspaceFileEntry>>{
            '/root': <WorkspaceFileEntry>[
              WorkspaceFileEntry(
                path: '/root/教案',
                name: '教案',
                isDirectory: true,
                modifiedAt: now,
              ),
              WorkspaceFileEntry(
                path: '/root/草稿.excalidraw',
                name: '草稿',
                type: DocumentType.whiteboard,
                modifiedAt: now,
              ),
            ],
            '/root/教案': const <WorkspaceFileEntry>[],
          },
        );

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/root');

        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            home: Scaffold(
              body: SizedBox(
                width: 260,
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => SlateSidebar(
                    workspace: controller,
                    onOpenFilePath: (_) {},
                    onOpenRemoteEntry: (_) {},
                    onSyncPendingRemote: () {},
                    onOpenSettings: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Drag '草稿' onto folder '教案'.
        final fileCenter = tester.getCenter(find.text('草稿'));
        final folderCenter = tester.getCenter(find.text('教案'));
        final gesture = await tester.startGesture(fileCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.moveTo(folderCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(controller.isLocalFolderExpanded('/root/教案'), isTrue);
        expect(
          repo.entriesByFolder['/root/教案']!.map((e) => e.path),
          contains('/root/教案/草稿.excalidraw'),
        );
        expect(
          repo.entriesByFolder['/root']!.map((e) => e.path),
          isNot(contains('/root/草稿.excalidraw')),
        );

        // Drag '草稿' back onto the root header ('root') to move back to root.
        final nestedFileCenter = tester.getCenter(find.text('草稿'));
        final headerCenter = tester.getCenter(find.text('root'));
        final gestureBack = await tester.startGesture(nestedFileCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await gestureBack.moveTo(headerCenter);
        await tester.pump(const Duration(milliseconds: 50));
        await gestureBack.up();
        await tester.pumpAndSettle();

        expect(
          repo.entriesByFolder['/root']!.map((e) => e.path),
          contains('/root/草稿.excalidraw'),
        );
        expect(repo.entriesByFolder['/root/教案'], isEmpty);

        // Drain toast timer.
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'moves file and folder via right-click 移动到 dialog with cycle exclusion',
      (tester) async {
        final now = DateTime(2026, 12, 7);
        final repo = _FakeMovableLocalFileRepository(
          <String, List<WorkspaceFileEntry>>{
            '/root': <WorkspaceFileEntry>[
              WorkspaceFileEntry(
                path: '/root/第一单元',
                name: '第一单元',
                isDirectory: true,
                modifiedAt: now,
              ),
              WorkspaceFileEntry(
                path: '/root/归档',
                name: '归档',
                isDirectory: true,
                modifiedAt: now,
              ),
              WorkspaceFileEntry(
                path: '/root/白板A.excalidraw',
                name: '白板A',
                type: DocumentType.whiteboard,
                modifiedAt: now,
              ),
            ],
            '/root/第一单元': <WorkspaceFileEntry>[
              WorkspaceFileEntry(
                path: '/root/第一单元/子目录',
                name: '子目录',
                isDirectory: true,
                modifiedAt: now,
              ),
            ],
            '/root/第一单元/子目录': const <WorkspaceFileEntry>[],
            '/root/归档': const <WorkspaceFileEntry>[],
          },
        );

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/root');

        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            home: Scaffold(
              body: SizedBox(
                width: 260,
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => SlateSidebar(
                    workspace: controller,
                    onOpenFilePath: (_) {},
                    onOpenRemoteEntry: (_) {},
                    onSyncPendingRemote: () {},
                    onOpenSettings: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Right-click file '白板A' -> 移动到 -> select '第一单元' -> confirm.
        await tester.tap(find.text('白板A'), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('移动到'));
        await tester.pumpAndSettle();

        expect(find.text('将「白板A」移动至：'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('move_folder:/root/第一单元')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, '移动'));
        await tester.pumpAndSettle();

        expect(
          repo.entriesByFolder['/root/第一单元']!.map((e) => e.path),
          contains('/root/第一单元/白板A.excalidraw'),
        );

        // 2. Right-click folder '第一单元' -> 移动到 -> verify '第一单元' is excluded -> move into '归档'.
        await tester.tap(find.text('第一单元'), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('移动到'));
        await tester.pumpAndSettle();

        expect(find.text('将「第一单元」移动至：'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('move_folder:/root/第一单元')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('move_folder:/root/归档')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, '移动'));
        await tester.pumpAndSettle();

        expect(
          repo.entriesByFolder['/root/归档']!.map((e) => e.path),
          contains('/root/归档/第一单元'),
        );
        expect(
          repo.entriesByFolder['/root/归档/第一单元']!.map((e) => e.path),
          contains('/root/归档/第一单元/白板A.excalidraw'),
        );

        // Drain toast timer.
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
    );

    test(
      'WorkspaceController moves files and folders on disk and updates open tabs',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('slate_disk_move_test');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final sep = Platform.pathSeparator;
        final dirA = Directory('${tempDir.path}${sep}A');
        final dirB = Directory('${tempDir.path}${sep}B');
        final subA = Directory('${dirA.path}${sep}Sub');
        await dirA.create();
        await dirB.create();
        await subA.create();

        final file = File('${dirA.path}$sep笔记.excalidraw');
        await file.writeAsString('{"type":"excalidraw"}');

        final controller = WorkspaceController(
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath(tempDir.path);
        await controller.openFileAtPath(file.path);

        // Move file from A into B.
        final moveFileMsg = await controller.moveLocalFile(file.path, dirB.path);
        expect(moveFileMsg, contains('笔记'));
        final movedFilePath = '${dirB.path}$sep笔记.excalidraw';
        expect(await File(movedFilePath).exists(), isTrue);
        expect(await file.exists(), isFalse);
        expect(controller.activeTab?.filePath, movedFilePath);

        // Moving folder A into its own child A/Sub must throw ArgumentError.
        await expectLater(
          () => controller.moveLocalFolder(dirA.path, subA.path),
          throwsArgumentError,
        );

        // Move folder B (containing 笔记.excalidraw) into A.
        final moveDirMsg = await controller.moveLocalFolder(dirB.path, dirA.path);
        expect(moveDirMsg, contains('B'));
        final movedDirPath = '${dirA.path}${sep}B';
        final movedNestedFilePath = '$movedDirPath$sep笔记.excalidraw';
        expect(await Directory(movedDirPath).exists(), isTrue);
        expect(await File(movedNestedFilePath).exists(), isTrue);
        expect(controller.activeTab?.filePath, movedNestedFilePath);
      },
    );
  });
}

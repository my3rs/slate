import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slate/core/models/document_type.dart';
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/data/storage/local_file_repository.dart';
import 'package:slate/features/workspace/widgets/slate_sidebar.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

class _FakeLocalFileRepository extends LocalFileRepository {
  _FakeLocalFileRepository(this.entriesByFolder, {this.listGate});

  final Map<String, List<WorkspaceFileEntry>> entriesByFolder;
  final Future<void> Function(String folderPath)? listGate;

  @override
  Future<bool> directoryExists(String path) async =>
      entriesByFolder.containsKey(path);

  @override
  Future<List<WorkspaceFileEntry>> listWorkspaceFiles(String folderPath) async {
    if (listGate != null) {
      await listGate!(folderPath);
    }
    return entriesByFolder[folderPath] ?? const <WorkspaceFileEntry>[];
  }

  @override
  Future<String> renameFile(String oldPath, String newBaseName) async {
    final sepIdx = oldPath.lastIndexOf('/');
    final parent = oldPath.substring(0, sepIdx);
    final oldFileName = oldPath.substring(sepIdx + 1);
    final ext = LocalFileRepository.extractKnownExtension(oldFileName);
    final newPath = '$parent/$newBaseName$ext';

    final list = entriesByFolder[parent];
    if (list != null) {
      entriesByFolder[parent] = list.map((e) {
        if (e.path != oldPath) return e;
        return WorkspaceFileEntry(
          path: newPath,
          name: newBaseName,
          type: e.type,
          modifiedAt: e.modifiedAt,
        );
      }).toList();
    }
    return newPath;
  }

  @override
  Future<String> renameDirectory(String oldPath, String newFolderName) async {
    final sepIdx = oldPath.lastIndexOf('/');
    final parent = oldPath.substring(0, sepIdx);
    final newPath = '$parent/$newFolderName';

    final parentList = entriesByFolder[parent];
    if (parentList != null) {
      entriesByFolder[parent] = parentList.map((e) {
        if (e.path != oldPath) return e;
        return WorkspaceFileEntry(
          path: newPath,
          name: newFolderName,
          isDirectory: true,
          modifiedAt: e.modifiedAt,
        );
      }).toList();
    }

    final updatedMap = <String, List<WorkspaceFileEntry>>{};
    for (final item in entriesByFolder.entries) {
      String remap(String p) {
        if (p == oldPath) return newPath;
        if (p.startsWith('$oldPath/')) {
          return '$newPath${p.substring(oldPath.length)}';
        }
        return p;
      }

      updatedMap[remap(item.key)] = item.value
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
      ..addAll(updatedMap);
    return newPath;
  }
}

void main() {
  group('SlateSidebar tree view', () {
    testWidgets(
      'expands and collapses nested local folders inline without entering them',
      (tester) async {
        final now = DateTime(2026, 12, 2);
        final repo = _FakeLocalFileRepository(<String, List<WorkspaceFileEntry>>{
          '/root': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/root/第一章',
              name: '第一章',
              isDirectory: true,
              modifiedAt: now,
            ),
            WorkspaceFileEntry(
              path: '/root/空目录',
              name: '空目录',
              isDirectory: true,
              modifiedAt: now,
            ),
            WorkspaceFileEntry(
              path: '/root/根目录白板.excalidraw',
              name: '根目录白板',
              type: DocumentType.whiteboard,
              modifiedAt: now,
            ),
          ],
          '/root/第一章': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/root/第一章/子目录',
              name: '子目录',
              isDirectory: true,
              modifiedAt: now,
            ),
            WorkspaceFileEntry(
              path: '/root/第一章/课程导图.slate.mm.json',
              name: '课程导图',
              type: DocumentType.mindmap,
              modifiedAt: now,
            ),
          ],
          '/root/第一章/子目录': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/root/第一章/子目录/练习题.excalidraw',
              name: '练习题',
              type: DocumentType.whiteboard,
              modifiedAt: now,
            ),
          ],
          '/root/空目录': const <WorkspaceFileEntry>[],
        });

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/root');

        String? openedPath;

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
                    onOpenFilePath: (p) => openedPath = p,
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

        // Root items visible; nested items hidden initially.
        expect(find.text('第一章'), findsOneWidget);
        expect(find.text('空目录'), findsOneWidget);
        expect(find.text('根目录白板'), findsOneWidget);
        expect(find.text('子目录'), findsNothing);
        expect(find.text('课程导图'), findsNothing);

        // Tap '第一章' -> expands inline while keeping root items visible.
        await tester.tap(find.text('第一章'));
        await tester.pumpAndSettle();

        expect(find.text('根目录白板'), findsOneWidget);
        expect(find.text('子目录'), findsOneWidget);
        expect(find.text('课程导图'), findsOneWidget);
        expect(find.text('练习题'), findsNothing);
        expect(
          tester.getTopLeft(find.text('子目录')).dx,
          greaterThan(tester.getTopLeft(find.text('第一章')).dx),
        );

        // Expand nested '子目录' -> shows '练习题', and tapping it opens the file.
        await tester.tap(find.text('子目录'));
        await tester.pumpAndSettle();
        expect(find.text('练习题'), findsOneWidget);
        await tester.tap(find.text('练习题'));
        await tester.pump();
        expect(openedPath, '/root/第一章/子目录/练习题.excalidraw');

        // Expand '空目录' -> shows centered '空文件夹' placeholder.
        await tester.tap(find.text('空目录'));
        await tester.pumpAndSettle();
        expect(find.text('空文件夹'), findsOneWidget);
        final sidebarCenter = tester.getCenter(find.byType(SlateSidebar)).dx;
        final emptyTextCenter = tester.getCenter(find.text('空文件夹')).dx;
        expect(emptyTextCenter, closeTo(sidebarCenter, 1.0));

        // Tap '第一章' again -> collapses its entire subtree.
        await tester.tap(find.text('第一章'));
        await tester.pumpAndSettle();
        expect(find.text('子目录'), findsNothing);
        expect(find.text('课程导图'), findsNothing);
        expect(find.text('练习题'), findsNothing);
      },
    );

    testWidgets(
      'renames local folders and files via context menu and keeps folder expanded',
      (tester) async {
        final now = DateTime(2026, 12, 2);
        final repo = _FakeLocalFileRepository(<String, List<WorkspaceFileEntry>>{
          '/root': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/root/第一章',
              name: '第一章',
              isDirectory: true,
              modifiedAt: now,
            ),
          ],
          '/root/第一章': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/root/第一章/课程导图.slate.mm.json',
              name: '课程导图',
              type: DocumentType.mindmap,
              modifiedAt: now,
            ),
          ],
        });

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

        // Expand '第一章' first.
        await tester.tap(find.text('第一章'));
        await tester.pumpAndSettle();
        expect(find.text('课程导图'), findsOneWidget);

        // Right-click file '课程导图' -> rename to '新导图'.
        await tester.tap(find.text('课程导图'), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('重命名'));
        await tester.pumpAndSettle();
        expect(find.text('重命名文件'), findsOneWidget);
        expect(find.text('.slate.mm.json'), findsOneWidget);

        await tester.enterText(find.byType(TextField), '新导图');
        await tester.tap(find.widgetWithText(FilledButton, '重命名'));
        await tester.pumpAndSettle();

        expect(find.text('新导图'), findsOneWidget);
        expect(find.text('课程导图'), findsNothing);

        // Right-click folder '第一章' -> rename to '第一单元'.
        await tester.tap(find.text('第一章'), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('重命名'));
        await tester.pumpAndSettle();
        expect(find.text('重命名文件夹'), findsOneWidget);

        await tester.enterText(find.byType(TextField), '第一单元');
        await tester.tap(find.widgetWithText(FilledButton, '重命名'));
        await tester.pumpAndSettle();

        expect(find.text('第一单元'), findsOneWidget);
        expect(find.text('第一章'), findsNothing);
        // Folder stays expanded and child file remains visible.
        expect(find.text('新导图'), findsOneWidget);

        // Drain the 2s toast auto-dismiss timer before test teardown.
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
      },
    );

    test(
      'WorkspaceController renames local files and folders on disk and updates open tabs',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('slate_disk_rename_test');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final sep = Platform.pathSeparator;
        final chapterDir = Directory('${tempDir.path}$sep第一章');
        await chapterDir.create();
        final mindmapFile =
            File('${chapterDir.path}$sep课程导图.slate.mm.json');
        await mindmapFile.writeAsString('{"format":"slate-mindmap","payload":{}}');

        final controller = WorkspaceController(
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath(tempDir.path);
        await controller.toggleLocalFolderExpanded(chapterDir.path);
        await controller.openFileAtPath(mindmapFile.path);

        final fileMsg =
            await controller.renameLocalFile(mindmapFile.path, '新导图');
        expect(fileMsg, contains('新导图'));
        final renamedFilePath = '${chapterDir.path}$sep新导图.slate.mm.json';
        expect(await File(renamedFilePath).exists(), isTrue);
        expect(await mindmapFile.exists(), isFalse);
        expect(controller.activeTab?.title, '新导图');
        expect(controller.activeTab?.filePath, renamedFilePath);

        final folderMsg =
            await controller.renameLocalFolder(chapterDir.path, '第一单元');
        expect(folderMsg, contains('第一单元'));
        final renamedDirPath = '${tempDir.path}$sep第一单元';
        final movedFilePath = '$renamedDirPath$sep新导图.slate.mm.json';
        expect(await Directory(renamedDirPath).exists(), isTrue);
        expect(await chapterDir.exists(), isFalse);
        expect(controller.isLocalFolderExpanded(renamedDirPath), isTrue);
        expect(controller.activeTab?.filePath, movedFilePath);
        expect(controller.recentFilePaths, contains(movedFilePath));
      },
    );

    testWidgets(
      'keeps folder arrow mounted and animates smoothly without spinner flicker on fast expand',
      (tester) async {
        final now = DateTime(2026, 12, 2);
        Completer<void>? expandGate;
        final repo = _FakeLocalFileRepository(
          <String, List<WorkspaceFileEntry>>{
            '/root': <WorkspaceFileEntry>[
              WorkspaceFileEntry(
                path: '/root/第一章',
                name: '第一章',
                isDirectory: true,
                modifiedAt: now,
              ),
            ],
            '/root/第一章': <WorkspaceFileEntry>[
              WorkspaceFileEntry(
                path: '/root/第一章/课程导图.slate.mm.json',
                name: '课程导图',
                type: DocumentType.mindmap,
                modifiedAt: now,
              ),
            ],
          },
          listGate: (folderPath) async {
            final gate = expandGate;
            if (folderPath == '/root/第一章' && gate != null) {
              await gate.future;
            }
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

        // Fast expand: completes well before the 180ms spinner delay.
        expandGate = Completer<void>();
        await tester.tap(find.text('第一章'));
        await tester.pump();

        // While loading (< 180ms), spinner is not shown and arrow stays mounted.
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byIcon(Icons.keyboard_arrow_right_rounded), findsOneWidget);

        // Complete loading after 16ms and advance 32ms into the rotation animation.
        expandGate.complete();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(CircularProgressIndicator), findsNothing);

        await tester.pump(const Duration(milliseconds: 32));
        final rotation = tester.widget<RotationTransition>(
          find.ancestor(
            of: find.byIcon(Icons.keyboard_arrow_right_rounded),
            matching: find.byType(RotationTransition),
          ),
        );
        // Smoothly animating between 0.0 and 0.25 (did not snap/jump directly to 0.25).
        expect(rotation.turns.value, greaterThan(0.0));
        expect(rotation.turns.value, lessThan(0.25));

        await tester.pumpAndSettle();
        expect(rotation.turns.value, closeTo(0.25, 0.001));
        expect(find.text('课程导图'), findsOneWidget);

        // Collapse, then test a slow load (> 180ms) shows the spinner after delay.
        await tester.tap(find.text('第一章'));
        await tester.pumpAndSettle();

        expandGate = Completer<void>();
        await tester.tap(find.text('第一章'));
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsNothing);

        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.byIcon(Icons.keyboard_arrow_right_rounded), findsOneWidget);

        expandGate.complete();
        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('课程导图'), findsOneWidget);
      },
    );

    testWidgets(
      'animates refresh button with M3E shape morph and spring-settle spin',
      (tester) async {
        final now = DateTime(2026, 12, 2);
        Completer<void>? refreshGate;
        var listCalls = 0;

        final repo = _FakeLocalFileRepository(
          <String, List<WorkspaceFileEntry>>{
            '/root': <WorkspaceFileEntry>[
              WorkspaceFileEntry(
                path: '/root/根目录白板.excalidraw',
                name: '根目录白板',
                type: DocumentType.whiteboard,
                modifiedAt: now,
              ),
            ],
          },
          listGate: (folderPath) async {
            listCalls++;
            if (folderPath == '/root' && refreshGate != null) {
              await refreshGate.future;
            }
          },
        );

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/root');
        final initialCalls = listCalls;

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

        final refreshIconFinder = find.byIcon(Icons.refresh_rounded);
        expect(refreshIconFinder, findsOneWidget);

        Transform readRefreshTransform() {
          return tester.widget<Transform>(
            find.ancestor(
              of: refreshIconFinder,
              matching: find.byType(Transform),
            ).first,
          );
        }

        AnimatedContainer readRefreshContainer() {
          return tester.widget<AnimatedContainer>(
            find.ancestor(
              of: refreshIconFinder,
              matching: find.byType(AnimatedContainer),
            ).first,
          );
        }

        // At rest: circular container (radius 16) and identity transform.
        expect(
          (readRefreshContainer().decoration! as BoxDecoration).borderRadius,
          BorderRadius.circular(16.0),
        );
        expect(readRefreshTransform().transform, Matrix4.identity());

        // Trigger a slow refresh and verify continuous spin + squircle morph.
        refreshGate = Completer<void>();
        await tester.tap(refreshIconFinder);
        await tester.pump();
        expect(listCalls, initialCalls + 1);

        // Morphed to M3E squircle (radius 9) while refreshing.
        expect(
          (readRefreshContainer().decoration! as BoxDecoration).borderRadius,
          BorderRadius.circular(9.0),
        );

        // Advance mid-spin (> 120ms): transform is rotated away from identity,
        // list stays mounted with slim M3E progress bar and dimmed opacity.
        await tester.pump(const Duration(milliseconds: 200));
        expect(readRefreshTransform().transform, isNot(Matrix4.identity()));
        expect(find.text('根目录白板'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        // Complete the async refresh; progress bar clears and list plays the
        // M3E staggered wave reveal (mid-reveal opacity < 1.0).
        refreshGate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(find.byType(LinearProgressIndicator), findsNothing);
        final midRevealOpacity = tester.widget<Opacity>(
          find.ancestor(
            of: find.text('根目录白板'),
            matching: find.byType(Opacity),
          ).first,
        );
        expect(midRevealOpacity.opacity, lessThan(1.0));

        // After settling, both button and list return cleanly to rest.
        await tester.pumpAndSettle();
        expect(
          (readRefreshContainer().decoration! as BoxDecoration).borderRadius,
          BorderRadius.circular(16.0),
        );
        expect(readRefreshTransform().transform, Matrix4.identity());
        expect(
          find.ancestor(
            of: find.text('根目录白板'),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );

        // Fast refresh (no gate) skips progress bar flicker, triggers button
        // spin + list staggered reveal, and settles cleanly.
        refreshGate = null;
        await tester.tap(refreshIconFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(listCalls, initialCalls + 2);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(
          (readRefreshContainer().decoration! as BoxDecoration).borderRadius,
          BorderRadius.circular(9.0),
        );
        expect(readRefreshTransform().transform, isNot(Matrix4.identity()));
        expect(
          tester
              .widget<Opacity>(
                find.ancestor(
                  of: find.text('根目录白板'),
                  matching: find.byType(Opacity),
                ).first,
              )
              .opacity,
          lessThan(1.0),
        );

        await tester.pumpAndSettle();
        expect(
          (readRefreshContainer().decoration! as BoxDecoration).borderRadius,
          BorderRadius.circular(16.0),
        );
        expect(readRefreshTransform().transform, Matrix4.identity());
      },
    );
  });
}

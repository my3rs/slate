import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slate/app/slate_shell.dart';
import 'package:slate/core/models/document_type.dart';
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/data/remote/webdav_client.dart';
import 'package:slate/data/remote/webdav_config.dart';
import 'package:slate/data/storage/local_file_repository.dart';
import 'package:slate/features/workspace/widgets/slate_save_document_dialog.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

class _FakeLocalFileRepository extends LocalFileRepository {
  _FakeLocalFileRepository(this.entriesByFolder);

  final Map<String, List<WorkspaceFileEntry>> entriesByFolder;
  final Map<String, String> writtenFiles = <String, String>{};
  String? lastPickedSavePath;
  String? lastInitialDirectory;
  String? lastSuggestedFileName;

  @override
  Future<bool> directoryExists(String path) async =>
      entriesByFolder.containsKey(path);

  @override
  Future<List<WorkspaceFileEntry>> listWorkspaceFiles(String folderPath) async {
    return entriesByFolder[folderPath] ?? const <WorkspaceFileEntry>[];
  }

  @override
  Future<void> createDirectory(String parentPath, String folderName) async {
    final normalizedParent = parentPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final newPath = '$normalizedParent/$folderName';
    entriesByFolder[newPath] = const <WorkspaceFileEntry>[];
    final siblings =
        List<WorkspaceFileEntry>.of(entriesByFolder[normalizedParent] ?? const []);
    siblings.add(
      WorkspaceFileEntry(
        path: newPath,
        name: folderName,
        isDirectory: true,
        modifiedAt: DateTime(2026, 12, 7),
      ),
    );
    entriesByFolder[normalizedParent] = siblings;
  }

  @override
  Future<String?> pickSavePath({
    required String suggestedFileName,
    required DocumentType type,
    String? initialDirectory,
  }) async {
    lastSuggestedFileName = suggestedFileName;
    lastInitialDirectory = initialDirectory;
    return lastPickedSavePath;
  }

  @override
  Future<void> writeAtomic(String path, String content) async {
    writtenFiles[path] = content;
  }
}

class _FakeWebDavClient extends WebDavClient {
  const _FakeWebDavClient(this.entriesBySubPath);

  final Map<String, List<WebDavRemoteEntry>> entriesBySubPath;

  @override
  Future<List<WebDavRemoteEntry>> listFiles(
    WebDavProfile profile, {
    String subPath = '',
  }) async {
    return entriesBySubPath[subPath] ?? const <WebDavRemoteEntry>[];
  }
}

class _InMemoryWebDavProfileStore extends WebDavProfileStore {
  const _InMemoryWebDavProfileStore();

  @override
  Future<({List<WebDavProfile> profiles, String? activeProfileId})>
      load() async {
    return (profiles: const <WebDavProfile>[], activeProfileId: null);
  }

  @override
  Future<void> save({
    required List<WebDavProfile> profiles,
    required String? activeProfileId,
  }) async {}
}

void main() {
  group('SlateSaveDocumentDialog', () {
    testWidgets(
      'allows expanding nested local folders, creating a subfolder, and saving to chosen location',
      (tester) async {
        final now = DateTime(2026, 12, 7);
        final repo = _FakeLocalFileRepository(<String, List<WorkspaceFileEntry>>{
          '/workspace': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/workspace/数学',
              name: '数学',
              isDirectory: true,
              modifiedAt: now,
            ),
            WorkspaceFileEntry(
              path: '/workspace/根目录文件.excalidraw',
              name: '根目录文件',
              type: DocumentType.whiteboard,
              modifiedAt: now,
            ),
          ],
          '/workspace/数学': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/workspace/数学/第一章',
              name: '第一章',
              isDirectory: true,
              modifiedAt: now,
            ),
          ],
          '/workspace/数学/第一章': const <WorkspaceFileEntry>[],
        });

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/workspace');

        SlateSaveTargetSelection? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      result = await SlateSaveDocumentDialog.show(
                        context,
                        workspace: controller,
                        document: controller.activeTab!,
                      );
                    },
                    child: const Text('打开保存'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开保存'));
        await tester.pumpAndSettle();

        // Root and top-level subfolder are visible; files are excluded.
        expect(find.text('保存白板'), findsOneWidget);
        expect(find.text('workspace'), findsOneWidget);
        expect(find.text('根目录'), findsOneWidget);
        expect(find.text('数学'), findsOneWidget);
        expect(find.text('根目录文件'), findsNothing);
        expect(find.text('第一章'), findsNothing);

        // Expand '数学' to reveal '第一章', then select '第一章'.
        await tester.tap(find.byKey(const ValueKey<String>('save_folder_expand:数学')));
        await tester.pumpAndSettle();
        expect(find.text('第一章'), findsOneWidget);

        await tester.tap(find.text('第一章'));
        await tester.pumpAndSettle();
        expect(find.text('workspace / 数学 / 第一章'), findsOneWidget);

        // Validate invalid filename shows inline error.
        await tester.enterText(find.byType(TextField), 'bad/name');
        await tester.tap(find.widgetWithText(FilledButton, '保存'));
        await tester.pumpAndSettle();
        expect(find.text('文件名不能包含 / 或 \\'), findsOneWidget);
        expect(result, isNull);

        // Enter valid filename and confirm.
        await tester.enterText(find.byType(TextField), '函数图像');
        await tester.tap(find.widgetWithText(FilledButton, '保存'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.kind, SlateSaveTargetKind.workspaceFolder);
        expect(result!.fileName, '函数图像');
        expect(result!.folderPath, '/workspace/数学/第一章');
      },
    );

    testWidgets(
      'supports choosing system file picker via 选择其他位置...',
      (tester) async {
        final now = DateTime(2026, 12, 7);
        final repo = _FakeLocalFileRepository(<String, List<WorkspaceFileEntry>>{
          '/workspace': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/workspace/物理',
              name: '物理',
              isDirectory: true,
              modifiedAt: now,
            ),
          ],
          '/workspace/物理': const <WorkspaceFileEntry>[],
        });

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/workspace');

        SlateSaveTargetSelection? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      result = await SlateSaveDocumentDialog.show(
                        context,
                        workspace: controller,
                        document: controller.activeTab!,
                      );
                    },
                    child: const Text('打开保存'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开保存'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), '力学草图');
        await tester.tap(find.text('物理'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('选择其他位置...'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.kind, SlateSaveTargetKind.systemPicker);
        expect(result!.fileName, '力学草图');
        expect(result!.initialDirectory, '/workspace/物理');
      },
    );

    testWidgets(
      'supports selecting a WebDAV subfolder in save dialog',
      (tester) async {
        const profile = WebDavProfile(
          id: 'nas_1',
          name: '教室 NAS',
          baseUrl: 'https://nas.local/dav',
          username: 'teacher',
        );
        const fakeWebDav = _FakeWebDavClient(<String, List<WebDavRemoteEntry>>{
          '': <WebDavRemoteEntry>[
            WebDavRemoteEntry(
              relativePath: '高一',
              name: '高一',
              isDirectory: true,
            ),
          ],
          '高一': <WebDavRemoteEntry>[
            WebDavRemoteEntry(
              relativePath: '高一/备课',
              name: '备课',
              isDirectory: true,
            ),
          ],
          '高一/备课': <WebDavRemoteEntry>[],
        });

        final controller = WorkspaceController(
          webdavClient: fakeWebDav,
          webdavProfileStore: const _InMemoryWebDavProfileStore(),
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.saveWebdavProfile(profile);
        await controller.setStorageSourceMode(StorageSourceMode.webdav);

        SlateSaveTargetSelection? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      result = await SlateSaveDocumentDialog.show(
                        context,
                        workspace: controller,
                        document: controller.activeTab!,
                      );
                    },
                    child: const Text('打开保存'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开保存'));
        await tester.pumpAndSettle();

        expect(find.text('教室 NAS'), findsOneWidget);
        expect(find.text('保存到本地...'), findsOneWidget);
        expect(find.text('高一'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('save_folder_expand:高一')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('备课'));
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), '第一节');
        await tester.tap(find.widgetWithText(FilledButton, '保存'));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.kind, SlateSaveTargetKind.workspaceFolder);
        expect(result!.fileName, '第一节');
        expect(result!.folderPath, '高一/备课');

        final bound = controller.bindTabToRemoteFolder(
          controller.activeTab!.id,
          result!.fileName,
          remoteSubPath: result!.folderPath,
        );
        expect(bound, isTrue);
        expect(controller.activeTab!.remotePath, '高一/备课/第一节.excalidraw');
      },
    );

    testWidgets(
      'SlateShell saves untitled whiteboard into chosen subfolder',
      (tester) async {
        final now = DateTime(2026, 12, 7);
        final repo = _FakeLocalFileRepository(<String, List<WorkspaceFileEntry>>{
          '/workspace': <WorkspaceFileEntry>[
            WorkspaceFileEntry(
              path: '/workspace/教案',
              name: '教案',
              isDirectory: true,
              modifiedAt: now,
            ),
          ],
          '/workspace/教案': const <WorkspaceFileEntry>[],
        });

        final controller = WorkspaceController(
          fileRepository: repo,
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath('/workspace');

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: SlateTheme.light(),
            builder: (context, child) {
              // ignore: deprecated_member_use
              return MaterialUiCompatibilityBridge(child: child!);
            },
            home: SlateShell(workspace: controller),
          ),
        );
        await tester.pump();

        // Dismiss first-run dialog if shown.
        final localModeFinder = find.text('本机模式');
        if (localModeFinder.evaluate().isNotEmpty) {
          await tester.tap(localModeFinder);
          await tester.pumpAndSettle();
        }

        // Click top-bar Save button on the untitled whiteboard.
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(find.text('保存白板'), findsOneWidget);
        expect(find.text('保存位置'), findsOneWidget);

        // Select subfolder '教案' inside the dialog and save as '几何'.
        await tester.tap(find.byKey(const ValueKey<String>('save_folder:/workspace/教案')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '几何');
        await tester.tap(find.widgetWithText(FilledButton, '保存'));
        await tester.pumpAndSettle();

        final sep = Platform.pathSeparator;
        final expectedPath = '/workspace/教案$sep几何.excalidraw';
        expect(repo.writtenFiles.containsKey(expectedPath), isTrue);
        expect(controller.activeTab?.filePath, expectedPath);
        expect(controller.activeTab?.title, '几何');
        expect(controller.activeTab?.isDirty, isFalse);
        expect(controller.isLocalFolderExpanded('/workspace/教案'), isTrue);

        // Drain toast auto-dismiss timer.
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
      },
    );

    test(
      'WorkspaceController writes untitled whiteboard to chosen local subfolder on disk',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('slate_save_subfolder_test');
        addTearDown(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });

        final sep = Platform.pathSeparator;
        final subDir = Directory('${tempDir.path}$sep教案');
        await subDir.create();

        final controller = WorkspaceController(
          enableAutoSaveTimer: false,
          loadPersistedState: false,
        );
        addTearDown(controller.dispose);
        await controller.setWorkspaceFolderPath(tempDir.path);
        final tabId = controller.activeTab!.id;
        controller.registerSerializer(tabId, () => '{"type":"excalidraw"}');

        expect(
          controller.bindTabToLocalFolder(tabId, '几何', folderPath: subDir.path),
          isTrue,
        );
        final msg = await controller.saveActiveTab();
        expect(msg, contains('几何'));

        final expectedPath = '${subDir.path}$sep几何.excalidraw';
        expect(await File(expectedPath).exists(), isTrue);
        expect(await File('${tempDir.path}$sep几何.excalidraw').exists(), isFalse);
        expect(controller.isLocalFolderExpanded(subDir.path), isTrue);
      },
    );
  });
}

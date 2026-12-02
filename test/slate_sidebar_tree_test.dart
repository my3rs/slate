import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slate/core/models/document_type.dart';
import 'package:slate/core/theme/slate_theme.dart';
import 'package:slate/data/storage/local_file_repository.dart';
import 'package:slate/features/workspace/widgets/slate_sidebar.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

class _FakeLocalFileRepository extends LocalFileRepository {
  const _FakeLocalFileRepository(this.entriesByFolder);

  final Map<String, List<WorkspaceFileEntry>> entriesByFolder;

  @override
  Future<List<WorkspaceFileEntry>> listWorkspaceFiles(String folderPath) async {
    return entriesByFolder[folderPath] ?? const <WorkspaceFileEntry>[];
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

        // Expand '空目录' -> shows '空文件夹' placeholder.
        await tester.tap(find.text('空目录'));
        await tester.pumpAndSettle();
        expect(find.text('空文件夹'), findsOneWidget);

        // Tap '第一章' again -> collapses its entire subtree.
        await tester.tap(find.text('第一章'));
        await tester.pumpAndSettle();
        expect(find.text('子目录'), findsNothing);
        expect(find.text('课程导图'), findsNothing);
        expect(find.text('练习题'), findsNothing);
      },
    );
  });
}

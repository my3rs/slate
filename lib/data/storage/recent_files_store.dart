import 'dart:convert';
import 'dart:io';

import 'slate_data_paths.dart';

/// Lightweight local JSON persistence for workspace settings and recent files.
class WorkspacePersistenceState {
  const WorkspacePersistenceState({
    this.workspaceFolderPath,
    this.recentFilePaths = const <String>[],
    this.autoSaveEnabled = true,
    this.sidebarOpenByDefault = false,
    this.sidebarWidth = 248.0,
    this.storageSourceMode = 'local',
  });

  final String? workspaceFolderPath;
  final List<String> recentFilePaths;
  final bool autoSaveEnabled;
  final bool sidebarOpenByDefault;
  final double sidebarWidth;

  /// `'local'` or `'webdav'`.
  final String storageSourceMode;
}

class RecentFilesStore {
  const RecentFilesStore({
    this.maxRecentCount = 15,
    this.overrideFile,
  });

  final int maxRecentCount;
  final File? overrideFile;

  File? _resolveStateFile() {
    return overrideFile ?? SlateDataPaths.instance.workspaceStateFile;
  }

  Future<WorkspacePersistenceState> load() async {
    try {
      final file = _resolveStateFile();
      if (file == null || !await file.exists()) {
        return const WorkspacePersistenceState();
      }
      final raw = await file.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const WorkspacePersistenceState();
      }

      final recent = <String>[];
      final rawRecent = decoded['recentFilePaths'];
      if (rawRecent is List) {
        for (final item in rawRecent) {
          if (item is String && item.isNotEmpty) {
            recent.add(item);
          }
        }
      }

      return WorkspacePersistenceState(
        workspaceFolderPath: decoded['workspaceFolderPath'] as String?,
        recentFilePaths: recent.take(maxRecentCount).toList(growable: false),
        autoSaveEnabled: decoded['autoSaveEnabled'] != false,
        sidebarOpenByDefault: decoded['sidebarOpenByDefault'] == true,
        sidebarWidth: (decoded['sidebarWidth'] as num?)?.toDouble() ?? 248.0,
        storageSourceMode:
            (decoded['storageSourceMode'] as String?) ?? 'local',
      );
    } catch (_) {
      return const WorkspacePersistenceState();
    }
  }

  Future<void> save(WorkspacePersistenceState state) async {
    try {
      final file = _resolveStateFile();
      if (file == null) return;
      await file.parent.create(recursive: true);
      final payload = const JsonEncoder.withIndent('  ').convert(
        <String, dynamic>{
          'workspaceFolderPath': state.workspaceFolderPath,
          'recentFilePaths':
              state.recentFilePaths.take(maxRecentCount).toList(),
          'autoSaveEnabled': state.autoSaveEnabled,
          'sidebarOpenByDefault': state.sidebarOpenByDefault,
          'sidebarWidth': state.sidebarWidth,
          'storageSourceMode': state.storageSourceMode,
        },
      );
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, encoding: utf8, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } catch (_) {
      // Non-fatal persistence failure should never disrupt drawing.
    }
  }
}

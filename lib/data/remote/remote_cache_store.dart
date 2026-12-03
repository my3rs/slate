import 'dart:convert';
import 'dart:io';

import '../storage/slate_data_paths.dart';

/// Cached local copy of a remote WebDAV file with sync metadata.
class CachedRemoteFile {
  const CachedRemoteFile({
    required this.content,
    required this.baseEtag,
    required this.pendingSync,
    required this.updatedAt,
  });

  final String content;
  final String? baseEtag;
  final bool pendingSync;
  final DateTime updatedAt;
}

/// Local-First cache store for WebDAV files under `~/.slate/remote_cache/<profileId>/`.
/// Ensures offline classroom availability while tracking `baseEtag` and `pendingSync`.
class RemoteCacheStore {
  const RemoteCacheStore({this.overrideRootDir});

  final Directory? overrideRootDir;

  Directory? _resolveProfileDir(String profileId) {
    final safeProfile = _sanitizeSegment(profileId);
    final root = overrideRootDir ?? SlateDataPaths.instance.remoteCacheDir;
    if (root == null) return null;
    return Directory('${root.path}${Platform.pathSeparator}$safeProfile');
  }

  (File contentFile, File metaFile)? _resolveFiles(
    String profileId,
    String relativePath,
  ) {
    final dir = _resolveProfileDir(profileId);
    if (dir == null) return null;
    final safeName = _sanitizeSegment(relativePath);
    final sep = Platform.pathSeparator;
    return (
      File('${dir.path}$sep$safeName'),
      File('${dir.path}$sep$safeName.meta.json'),
    );
  }

  Future<CachedRemoteFile?> read(String profileId, String relativePath) async {
    final pair = _resolveFiles(profileId, relativePath);
    if (pair == null) return null;
    final (contentFile, metaFile) = pair;
    if (!await contentFile.exists()) return null;

    final content = await contentFile.readAsString(encoding: utf8);
    String? baseEtag;
    bool pendingSync = false;
    DateTime updatedAt = (await contentFile.stat()).modified;

    if (await metaFile.exists()) {
      try {
        final decoded = jsonDecode(await metaFile.readAsString(encoding: utf8));
        if (decoded is Map<String, dynamic>) {
          baseEtag = decoded['baseEtag'] as String?;
          pendingSync = decoded['pendingSync'] == true;
          final rawTime = decoded['updatedAt'] as String?;
          if (rawTime != null) {
            updatedAt = DateTime.tryParse(rawTime) ?? updatedAt;
          }
        }
      } catch (_) {
        // Fallback to content file metadata.
      }
    }

    return CachedRemoteFile(
      content: content,
      baseEtag: baseEtag,
      pendingSync: pendingSync,
      updatedAt: updatedAt,
    );
  }

  Future<void> write({
    required String profileId,
    required String relativePath,
    required String content,
    required String? baseEtag,
    required bool pendingSync,
  }) async {
    final pair = _resolveFiles(profileId, relativePath);
    if (pair == null) return;
    final (contentFile, metaFile) = pair;
    await contentFile.parent.create(recursive: true);

    await _writeAtomic(contentFile, content);
    final metaJson = const JsonEncoder.withIndent('  ').convert(
      <String, dynamic>{
        'relativePath': relativePath,
        'baseEtag': baseEtag,
        'pendingSync': pendingSync,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
    await _writeAtomic(metaFile, metaJson);
  }

  Future<void> delete(String profileId, String relativePath) async {
    final pair = _resolveFiles(profileId, relativePath);
    if (pair == null) return;
    final (contentFile, metaFile) = pair;
    if (await contentFile.exists()) {
      await contentFile.delete();
    }
    if (await metaFile.exists()) {
      await metaFile.delete();
    }
  }

  /// Moves a cached remote file entry from [oldRelativePath] to [newRelativePath].
  Future<void> rename(
    String profileId,
    String oldRelativePath,
    String newRelativePath,
  ) async {
    if (oldRelativePath == newRelativePath) return;
    final cached = await read(profileId, oldRelativePath);
    if (cached == null) return;
    await write(
      profileId: profileId,
      relativePath: newRelativePath,
      content: cached.content,
      baseEtag: cached.baseEtag,
      pendingSync: cached.pendingSync,
    );
    await delete(profileId, oldRelativePath);
  }

  /// Moves all cached remote file entries under [oldPrefix]/ to [newPrefix]/.
  Future<void> renamePrefix(
    String profileId,
    String oldPrefix,
    String newPrefix,
  ) async {
    if (oldPrefix == newPrefix) return;
    final dir = _resolveProfileDir(profileId);
    if (dir == null || !await dir.exists()) return;

    final matches = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.meta.json')) continue;
      try {
        final decoded = jsonDecode(await entity.readAsString(encoding: utf8));
        if (decoded is Map<String, dynamic>) {
          final relPath = decoded['relativePath'] as String?;
          if (relPath != null && relPath.startsWith('$oldPrefix/')) {
            matches.add(relPath);
          }
        }
      } catch (_) {
        // Ignore unreadable metadata files.
      }
    }

    for (final oldRelPath in matches) {
      final suffix = oldRelPath.substring(oldPrefix.length);
      await rename(profileId, oldRelPath, '$newPrefix$suffix');
    }
  }

  Future<void> _writeAtomic(File target, String content) async {
    final tmp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
    await tmp.writeAsString(content, encoding: utf8, flush: true);
    try {
      if (await target.exists()) {
        await target.delete();
      }
      await tmp.rename(target.path);
    } catch (_) {
      if (await tmp.exists()) {
        await tmp.delete();
      }
      rethrow;
    }
  }

  String _sanitizeSegment(String input) {
    return input.replaceAll(RegExp(r'[^a-zA-Z0-9._\-\u4e00-\u9fa5]'), '_');
  }
}

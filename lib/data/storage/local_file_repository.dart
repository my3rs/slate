import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../core/models/document_type.dart';
import '../adapters/mindmap_format_adapter.dart';
import '../adapters/simple_mind_map_adapter.dart';

/// Result returned when reading a local Slate or SimpleMindMap document.
class LoadedLocalFile {
  const LoadedLocalFile({
    required this.path,
    required this.title,
    required this.type,
    required this.content,
    this.isImportedExternal = false,
    this.conversionWarnings = const <String>[],
  });

  final String path;
  final String title;
  final DocumentType type;
  final String content;

  /// True when loaded via an external adapter (e.g. `.smm`), so saving will
  /// prompt for a native `.slate.mm.json` path rather than overwriting `.smm`.
  final bool isImportedExternal;
  final List<String> conversionWarnings;
}

/// Entry (subdirectory or supported document) shown in the local folder sidebar.
class WorkspaceFileEntry {
  const WorkspaceFileEntry({
    required this.path,
    required this.name,
    this.type,
    this.isDirectory = false,
    required this.modifiedAt,
  });

  final String path;
  final String name;
  final DocumentType? type;
  final bool isDirectory;
  final DateTime modifiedAt;
}

/// Local-first file I/O repository with atomic writes, directory scanning,
/// binary export, and SimpleMindMap format adaptation for macOS & Windows 10+.
class LocalFileRepository {
  const LocalFileRepository({
    MindMapFormatAdapter? simpleMindMapAdapter,
  }) : _smmAdapter = simpleMindMapAdapter ?? const SimpleMindMapAdapter();

  static const String mindMapEnvelopeFormat = 'slate-mindmap';
  static const int mindMapSchemaVersion = 1;

  final MindMapFormatAdapter _smmAdapter;

  /// Opens a native file dialog and reads `.excalidraw`, `.markdraw`, `.json`, or `.smm`.
  Future<LoadedLocalFile?> pickAndReadFile() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: '打开文件',
      type: FileType.custom,
      allowedExtensions: const <String>['excalidraw', 'markdraw', 'json', 'smm'],
      withData: false,
    );

    final path = result?.files.single.path;
    if (path == null || path.isEmpty) return null;
    return readFileAtPath(path);
  }

  /// Reads and decodes a supported document at [path], automatically converting
  /// SimpleMindMap (`.smm` / `.json`) payloads when detected.
  Future<LoadedLocalFile> readFileAtPath(String path) async {
    final file = File(path);
    final rawContent = await file.readAsString(encoding: utf8);
    final fileName = path.split(RegExp(r'[\\/]')).last;
    final title = stripKnownExtension(fileName);

    // Check if JSON matches SimpleMindMap external format.
    try {
      final decoded = jsonDecode(rawContent);
      if (decoded is Map<String, dynamic> && _smmAdapter.canParse(decoded)) {
        final converted = _smmAdapter.importToNative(decoded);
        return LoadedLocalFile(
          path: path,
          title: title,
          type: DocumentType.mindmap,
          content: const JsonEncoder.withIndent('  ').convert(converted.data),
          isImportedExternal: true,
          conversionWarnings: converted.report.warnings,
        );
      }
    } catch (_) {
      // Non-JSON text (e.g., .markdraw) falls through to standard detection.
    }

    final type = _detectDocumentType(path, rawContent);
    return LoadedLocalFile(
      path: path,
      title: title,
      type: type,
      content: rawContent,
    );
  }

  /// Opens a native folder picker for binding a local workspace directory.
  Future<String?> pickWorkspaceFolder() async {
    return FilePicker.platform.getDirectoryPath(
      dialogTitle: '选择文件夹',
    );
  }

  /// Checks whether a local directory exists at [path].
  Future<bool> directoryExists(String path) => Directory(path).exists();

  /// Lists subdirectories and supported Slate / SimpleMindMap files in [folderPath].
  Future<List<WorkspaceFileEntry>> listWorkspaceFiles(String folderPath) async {
    final dir = Directory(folderPath);
    if (!await dir.exists()) return const <WorkspaceFileEntry>[];

    final entries = <WorkspaceFileEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      final name = entity.path.split(RegExp(r'[\\/]')).last;
      if (name.startsWith('.') || name.endsWith('.tmp')) continue;

      if (entity is Directory) {
        final stat = await entity.stat();
        entries.add(
          WorkspaceFileEntry(
            path: entity.path,
            name: name,
            isDirectory: true,
            modifiedAt: stat.modified,
          ),
        );
        continue;
      }

      if (entity is! File) continue;

      final lower = name.toLowerCase();
      DocumentType? type;
      if (lower.endsWith('.excalidraw') || lower.endsWith('.markdraw')) {
        type = DocumentType.whiteboard;
      } else if (lower.endsWith('.slate.mm.json') ||
          lower.endsWith('.smm') ||
          lower.endsWith('.json')) {
        type = DocumentType.mindmap;
      }
      if (type == null) continue;

      final stat = await entity.stat();
      entries.add(
        WorkspaceFileEntry(
          path: entity.path,
          name: stripKnownExtension(name),
          type: type,
          modifiedAt: stat.modified,
        ),
      );
    }

    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      if (a.isDirectory) {
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      return b.modifiedAt.compareTo(a.modifiedAt);
    });
    return entries;
  }

  /// Creates a new subdirectory inside [parentPath].
  Future<void> createDirectory(String parentPath, String folderName) async {
    final clean = folderName.trim();
    if (clean.isEmpty || clean.contains('/') || clean.contains(r'\')) {
      throw ArgumentError('文件夹名称无效');
    }
    final sep = Platform.pathSeparator;
    final normalizedParent =
        parentPath.endsWith('/') || parentPath.endsWith(r'\')
            ? parentPath
            : '$parentPath$sep';
    final dir = Directory('$normalizedParent$clean');
    if (await dir.exists()) {
      throw StateError('文件夹「$clean」已存在');
    }
    await dir.create(recursive: false);
  }

  /// Deletes a local document file at [path] if it exists.
  Future<void> deleteFile(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Renames a local document file at [oldPath] to [newBaseName], preserving
  /// its known file extension. Returns the new full path.
  Future<String> renameFile(String oldPath, String newBaseName) async {
    final clean = newBaseName.trim();
    if (clean.isEmpty ||
        clean == '.' ||
        clean == '..' ||
        clean.contains('/') ||
        clean.contains(r'\')) {
      throw ArgumentError('文件名称无效');
    }

    final file = File(oldPath);
    if (!await file.exists()) {
      throw StateError('原文件不存在');
    }

    final trimmedOld = oldPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final sepIdx = trimmedOld.lastIndexOf(RegExp(r'[\\/]'));
    final parentPrefix = sepIdx < 0 ? '' : trimmedOld.substring(0, sepIdx + 1);
    final oldFileName = sepIdx < 0 ? trimmedOld : trimmedOld.substring(sepIdx + 1);
    final ext = extractKnownExtension(oldFileName);
    final newPath = '$parentPrefix$clean$ext';

    if (newPath == oldPath) return oldPath;

    if (oldPath.toLowerCase() != newPath.toLowerCase() &&
        await FileSystemEntity.type(newPath, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw StateError('文件「$clean」已存在');
    }

    await file.rename(newPath);
    return newPath;
  }

  /// Renames a local subdirectory at [oldPath] to [newFolderName].
  /// Returns the new full directory path.
  Future<String> renameDirectory(String oldPath, String newFolderName) async {
    final clean = newFolderName.trim();
    if (clean.isEmpty ||
        clean == '.' ||
        clean == '..' ||
        clean.contains('/') ||
        clean.contains(r'\')) {
      throw ArgumentError('文件夹名称无效');
    }

    final trimmedOld = oldPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final dir = Directory(trimmedOld);
    if (!await dir.exists()) {
      throw StateError('原文件夹不存在');
    }

    final sepIdx = trimmedOld.lastIndexOf(RegExp(r'[\\/]'));
    final parentPrefix = sepIdx < 0 ? '' : trimmedOld.substring(0, sepIdx + 1);
    final newPath = '$parentPrefix$clean';

    if (newPath == trimmedOld) return trimmedOld;

    if (trimmedOld.toLowerCase() != newPath.toLowerCase() &&
        await FileSystemEntity.type(newPath, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw StateError('文件夹「$clean」已存在');
    }

    await dir.rename(newPath);
    return newPath;
  }

  /// Moves a local document file at [sourcePath] into [targetDirPath].
  /// Returns the new full file path.
  Future<String> moveFile(String sourcePath, String targetDirPath) async {
    final trimmedSource = sourcePath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final trimmedTargetDir = targetDirPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final file = File(trimmedSource);
    if (!await file.exists()) {
      throw StateError('原文件不存在');
    }
    final targetDir = Directory(trimmedTargetDir);
    if (!await targetDir.exists()) {
      throw StateError('目标文件夹不存在');
    }

    final fileName = trimmedSource.split(RegExp(r'[\\/]')).last;
    final sep = Platform.pathSeparator;
    final newPath = '$trimmedTargetDir$sep$fileName';
    if (newPath == trimmedSource) return trimmedSource;

    if (trimmedSource.toLowerCase() != newPath.toLowerCase() &&
        await FileSystemEntity.type(newPath, followLinks: false) !=
            FileSystemEntityType.notFound) {
      final displayName = stripKnownExtension(fileName);
      throw StateError('目标文件夹中已存在同名文件「$displayName」');
    }

    await file.rename(newPath);
    return newPath;
  }

  /// Moves a local directory at [sourceDirPath] into [targetParentDirPath].
  /// Returns the new full directory path.
  Future<String> moveDirectory(
    String sourceDirPath,
    String targetParentDirPath,
  ) async {
    final trimmedSource = sourceDirPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final trimmedTargetParent =
        targetParentDirPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final dir = Directory(trimmedSource);
    if (!await dir.exists()) {
      throw StateError('原文件夹不存在');
    }
    final targetParent = Directory(trimmedTargetParent);
    if (!await targetParent.exists()) {
      throw StateError('目标文件夹不存在');
    }

    final normSource = trimmedSource.replaceAll('\\', '/');
    final normTarget = trimmedTargetParent.replaceAll('\\', '/');
    if (normTarget == normSource || normTarget.startsWith('$normSource/')) {
      throw ArgumentError('不能将文件夹移动到自身或其子文件夹中');
    }

    final folderName = trimmedSource.split(RegExp(r'[\\/]')).last;
    final sep = Platform.pathSeparator;
    final newPath = '$trimmedTargetParent$sep$folderName';
    if (newPath == trimmedSource) return trimmedSource;

    if (trimmedSource.toLowerCase() != newPath.toLowerCase() &&
        await FileSystemEntity.type(newPath, followLinks: false) !=
            FileSystemEntityType.notFound) {
      throw StateError('目标文件夹中已存在同名文件夹「$folderName」');
    }

    await dir.rename(newPath);
    return newPath;
  }

  /// Opens a native save dialog for a document and ensures proper extension.
  Future<String?> pickSavePath({
    required String suggestedFileName,
    required DocumentType type,
    String? initialDirectory,
  }) async {
    final allowedExt = type == DocumentType.whiteboard ? 'excalidraw' : 'json';
    final selectedPath = await FilePicker.platform.saveFile(
      dialogTitle: '保存${type.displayName}',
      fileName: suggestedFileName,
      initialDirectory: initialDirectory,
      type: FileType.custom,
      allowedExtensions: <String>[allowedExt],
    );

    if (selectedPath == null || selectedPath.isEmpty) return null;
    return _ensureExtension(selectedPath, type);
  }

  /// Opens a native file dialog to read an `.excalidrawlib` / `.markdrawlib` library file.
  Future<({String fileName, String content})?> pickAndReadLibraryFile() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: '导入白板素材库 (.excalidrawlib / .markdrawlib)',
      type: FileType.custom,
      allowedExtensions: const <String>['excalidrawlib', 'markdrawlib', 'json'],
      withData: false,
    );
    final path = result?.files.single.path;
    if (path == null || path.isEmpty) return null;
    final content = await File(path).readAsString(encoding: utf8);
    final fileName = path.split(RegExp(r'[\\/]')).last;
    return (fileName: fileName, content: content);
  }

  /// Opens a native save dialog for exporting PNG, SVG, SimpleMindMap `.smm`, or `.excalidrawlib`.
  Future<String?> pickExportPath({
    required String dialogTitle,
    required String suggestedFileName,
    required String extension,
  }) async {
    final cleanExt = extension.replaceFirst('.', '').toLowerCase();
    final selectedPath = await FilePicker.platform.saveFile(
      dialogTitle: dialogTitle,
      fileName: suggestedFileName,
      type: FileType.custom,
      allowedExtensions: <String>[cleanExt],
    );
    if (selectedPath == null || selectedPath.isEmpty) return null;
    if (selectedPath.toLowerCase().endsWith('.$cleanExt')) {
      return selectedPath;
    }
    return '$selectedPath.$cleanExt';
  }

  /// Atomically writes UTF-8 text to disk using a temporary file + rename.
  Future<void> writeAtomic(String path, String content) async {
    final targetFile = File(path);
    final tempFile = File('$path.tmp');
    await tempFile.writeAsString(content, encoding: utf8, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(path);
  }

  /// Atomically writes binary bytes (e.g. exported PNG) to disk.
  Future<void> writeBytesAtomic(String path, Uint8List bytes) async {
    final targetFile = File(path);
    final tempFile = File('$path.tmp');
    await tempFile.writeAsBytes(bytes, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(path);
  }

  /// Wraps raw `mind_map_flutter` JSON into the versioned `.slate.mm.json` envelope.
  String wrapMindMapPayload(String nativeJson) {
    final decoded = jsonDecode(nativeJson);
    final envelope = <String, dynamic>{
      'format': mindMapEnvelopeFormat,
      'schemaVersion': mindMapSchemaVersion,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'engine': 'mind_map_flutter',
      'payload': decoded,
    };
    return const JsonEncoder.withIndent('  ').convert(envelope);
  }

  /// Converts native `mind_map_flutter` JSON string to SimpleMindMap JSON string.
  MindMapConversionResult<String> convertNativeToSimpleMindMap(
    String nativeJson,
  ) {
    final decoded = jsonDecode(nativeJson) as Map<String, dynamic>;
    final converted = _smmAdapter.exportFromNative(decoded);
    return MindMapConversionResult<String>(
      data: const JsonEncoder.withIndent('  ').convert(converted.data),
      report: converted.report,
    );
  }

  /// Extracts the inner `mind_map_flutter` payload from either a Slate envelope
  /// or a raw JSON export.
  Map<String, dynamic>? unwrapMindMapPayload(String rawContent) {
    try {
      final decoded = jsonDecode(rawContent);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['format'] == mindMapEnvelopeFormat &&
          decoded['payload'] is Map<String, dynamic>) {
        return decoded['payload'] as Map<String, dynamic>;
      }
      return decoded;
    } catch (_) {
      return null;
    }
  }

  DocumentType _detectDocumentType(String path, String content) {
    final inferred = DocumentType.fromPath(path);
    if (inferred == DocumentType.whiteboard) return DocumentType.whiteboard;
    if (path.toLowerCase().endsWith('.smm')) return DocumentType.mindmap;

    try {
      final decoded = jsonDecode(content);
      if (decoded is Map<String, dynamic>) {
        if (decoded['type'] == 'excalidraw') return DocumentType.whiteboard;
        if (decoded['format'] == mindMapEnvelopeFormat ||
            decoded.containsKey('nodeData')) {
          return DocumentType.mindmap;
        }
      }
    } catch (_) {
      // Non-JSON text (e.g. .markdraw) falls back to whiteboard.
    }

    return inferred ?? DocumentType.whiteboard;
  }

  String _ensureExtension(String path, DocumentType type) {
    final lower = path.toLowerCase();
    if (type == DocumentType.whiteboard) {
      if (lower.endsWith('.excalidraw') || lower.endsWith('.markdraw')) {
        return path;
      }
      return '$path.excalidraw';
    }
    if (lower.endsWith('.slate.mm.json') || lower.endsWith('.json')) {
      return path;
    }
    return '$path.slate.mm.json';
  }

  static String extractKnownExtension(String fileName) {
    final lower = fileName.toLowerCase();
    for (final ext in const <String>[
      '.slate.mm.json',
      '.excalidraw',
      '.markdraw',
      '.smm',
      '.json',
    ]) {
      if (lower.endsWith(ext)) {
        return fileName.substring(fileName.length - ext.length);
      }
    }
    return '';
  }

  static String stripKnownExtension(String fileName) {
    final ext = extractKnownExtension(fileName);
    if (ext.isNotEmpty) {
      return fileName.substring(0, fileName.length - ext.length);
    }
    return fileName;
  }
}

import 'dart:io';

/// Unified data directory resolver supporting both:
/// - **Portable Mode** (`<app_dir>/slate_data/`): automatically active when a
///   writable `slate_data` folder exists next to the executable (Windows) or
///   outside the `.app` bundle (macOS) — ideal for USB drives in resettable
///   classroom machines.
/// - **Standard Mode** (`~/.slate/` or `%APPDATA%\.slate`): default for daily
///   personal computers.
class SlateDataPaths {
  SlateDataPaths({
    String? overrideExecutablePath,
    String? overrideHomeDir,
  })  : _overrideExecutablePath = overrideExecutablePath,
        _overrideHomeDir = overrideHomeDir {
    refresh();
  }

  static final SlateDataPaths instance = SlateDataPaths();

  static const String portableFolderName = 'slate_data';

  final String? _overrideExecutablePath;
  final String? _overrideHomeDir;

  bool _isPortableMode = false;
  Directory? _activeDataDir;
  Directory? _localDeviceDataDir;
  String? _appOuterDirPath;
  String? _portableCandidatePath;

  bool get isPortableMode => _isPortableMode;
  Directory? get activeDataDir => _activeDataDir;
  String? get activeDataDirPath => _activeDataDir?.path;
  Directory? get localDeviceDataDir => _localDeviceDataDir;
  String? get portableCandidatePath => _portableCandidatePath;

  /// True only on genuine first launch when neither `<app_dir>/slate_data/`
  /// nor `~/.slate/workspace_state.json` exists AND `<app_dir>` is writable.
  bool get needsFirstRunModeChoice {
    if (_isPortableMode) return false;
    final stateFile = workspaceStateFile;
    if (stateFile != null && stateFile.existsSync()) return false;
    final outer = _appOuterDirPath;
    if (outer == null || outer.isEmpty) return false;
    final outerDir = Directory(outer);
    return outerDir.existsSync() && _isDirectoryWritable(outerDir);
  }

  File? get workspaceStateFile => _childFile('workspace_state.json');
  File? get remoteEndpointsFile => _childFile('remote_endpoints.json');
  File? get credentialVaultFile => _childFile('vault.enc');
  File? get whiteboardLibraryFile =>
      _childFile('whiteboard_library.excalidrawlib');
  Directory? get remoteCacheDir => _childDir('remote_cache');

  /// Device-local files that always stay on the current machine (`~/.slate/` or
  /// `%APPDATA%\.slate`) and never travel with a portable `slate_data/` folder.
  File? get trustedDeviceVaultFile => _localDeviceChildFile('trusted_device.enc');
  File? get localDeviceKeyFile => _localDeviceChildFile('.device_key');

  /// Re-evaluates whether `<app_dir>/slate_data/` exists and is writable.
  void refresh() {
    final appDir = resolveAppOuterDirectory(
      executablePath: _overrideExecutablePath ?? Platform.resolvedExecutable,
    );
    _appOuterDirPath = appDir;
    final sep = Platform.pathSeparator;
    final home = _overrideHomeDir ??
        Platform.environment['HOME'] ??
        Platform.environment['APPDATA'] ??
        Platform.environment['USERPROFILE'];
    _localDeviceDataDir =
        (home != null && home.isNotEmpty) ? Directory('$home$sep.slate') : null;

    if (appDir != null && appDir.isNotEmpty) {
      final candidatePath = '$appDir$sep$portableFolderName';
      _portableCandidatePath = candidatePath;
      final candidate = Directory(candidatePath);
      if (candidate.existsSync() && _isDirectoryWritable(candidate)) {
        _isPortableMode = true;
        _activeDataDir = candidate;
        return;
      }
    }

    _isPortableMode = false;
    _activeDataDir = _localDeviceDataDir;
  }

  /// Creates `<app_dir>/slate_data/` to opt into Portable Mode and switches
  /// active paths to it. Throws a descriptive [FileSystemException] or
  /// [StateError] if the app directory is read-only (e.g. macOS `/Applications`
  /// or a read-only mount).
  Future<Directory> initializePortableDirectory() async {
    final targetPath = _portableCandidatePath;
    if (targetPath == null || targetPath.isEmpty) {
      throw StateError('无法解析程序所在目录');
    }

    final previousDir = _activeDataDir;
    final dir = Directory(targetPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    if (!_isDirectoryWritable(dir)) {
      throw StateError('当前程序目录不可写，请将应用复制到可写 U 盘或目录后再初始化便携模式');
    }

    // Copy existing non-credential JSON configs so settings carry over cleanly.
    if (previousDir != null && previousDir.path != dir.path) {
      final sep = Platform.pathSeparator;
      for (final fileName in const <String>[
        'workspace_state.json',
        'remote_endpoints.json',
        'vault.enc',
        'whiteboard_library.excalidrawlib',
      ]) {
        final src = File('${previousDir.path}$sep$fileName');
        final dst = File('${dir.path}$sep$fileName');
        if (await src.exists() && !await dst.exists()) {
          await src.copy(dst.path);
        }
      }
    }

    refresh();
    return dir;
  }

  /// Resolves the directory sitting directly next to the user-facing app:
  /// - macOS `.app` bundle: `<outer>/Slate.app/Contents/MacOS/slate` -> `<outer>`
  /// - Windows / plain binary: `<outer>/slate.exe` -> `<outer>`
  static String? resolveAppOuterDirectory({required String executablePath}) {
    if (executablePath.trim().isEmpty) return null;
    final normalized = executablePath.replaceAll('\\', '/');
    final lower = normalized.toLowerCase();
    final macBundleMarker = '.app/contents/macos/';
    final markerIdx = lower.indexOf(macBundleMarker);
    if (markerIdx != -1) {
      final appPath = normalized.substring(0, markerIdx + 4);
      final lastSlash = appPath.lastIndexOf('/');
      if (lastSlash > 0) {
        return appPath.substring(0, lastSlash);
      }
      return '/';
    }

    if (executablePath.contains('\\') && !executablePath.contains('/')) {
      final trimmed = executablePath.replaceFirst(RegExp(r'\\+$'), '');
      final lastBackslash = trimmed.lastIndexOf('\\');
      if (lastBackslash > 0) {
        return trimmed.substring(0, lastBackslash);
      }
      if (lastBackslash == 0) {
        return '\\';
      }
    }

    final parent = File(executablePath).parent.path;
    return parent.isEmpty ? null : parent;
  }

  bool _isDirectoryWritable(Directory dir) {
    final probe = File(
      '${dir.path}${Platform.pathSeparator}.slate_write_probe_${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      probe.writeAsStringSync('');
      if (probe.existsSync()) {
        probe.deleteSync();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  File? _childFile(String name) {
    final root = _activeDataDir;
    if (root == null) return null;
    return File('${root.path}${Platform.pathSeparator}$name');
  }

  File? _localDeviceChildFile(String name) {
    final root = _localDeviceDataDir;
    if (root == null) return null;
    return File('${root.path}${Platform.pathSeparator}$name');
  }

  Directory? _childDir(String name) {
    final root = _activeDataDir;
    if (root == null) return null;
    return Directory('${root.path}${Platform.pathSeparator}$name');
  }
}

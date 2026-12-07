import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../core/models/document_type.dart';
import '../../core/models/tab_document.dart';
import '../../data/adapters/simple_mind_map_adapter.dart';
import '../../data/remote/credential_vault.dart';
import '../../data/remote/remote_cache_store.dart';
import '../../data/remote/trusted_device_store.dart';
import '../../data/remote/webdav_client.dart';
import '../../data/remote/webdav_config.dart';
import '../../data/storage/local_file_repository.dart';
import '../../data/storage/recent_files_store.dart';
import '../../data/storage/slate_data_paths.dart';
import '../../data/storage/whiteboard_library_store.dart';

typedef DocumentSerializer = String Function();

/// Active workspace storage source configured in Settings.
enum StorageSourceMode {
  local,
  webdav,
}

/// Export handlers registered by the active Whiteboard or MindMap view.
class TabExportHandlers {
  const TabExportHandlers({
    this.exportPng,
    this.exportSvg,
  });

  final Future<Uint8List?> Function({double pixelRatio})? exportPng;
  final String? Function()? exportSvg;
}

/// View-level command hooks registered by the active Whiteboard or MindMap view.
class TabViewActions {
  const TabViewActions({
    this.toggleFocusMode,
    this.resetZoom,
    this.zoomToFit,
    this.importLibrary,
    this.exportLibrary,
  });

  final VoidCallback? toggleFocusMode;
  final VoidCallback? resetZoom;
  final VoidCallback? zoomToFit;
  final void Function(String content, String fileName)? importLibrary;
  final String Function()? exportLibrary;
}

/// Lightweight native ChangeNotifier driving Slate's desktop workspace shell:
/// multi-tab lifecycle, local folder sidebar, Headscale WebDAV remote library
/// with local-first cache & ETag conflict protection, auto-save, and presentation mode.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    LocalFileRepository? fileRepository,
    RecentFilesStore? recentFilesStore,
    WebDavClient? webdavClient,
    WebDavProfileStore? webdavProfileStore,
    RemoteCacheStore? remoteCacheStore,
    CredentialVault? credentialVault,
    TrustedDeviceStore? trustedDeviceStore,
    WhiteboardLibraryStore? whiteboardLibraryStore,
    Duration autoSaveInterval = const Duration(seconds: 30),
    bool enableAutoSaveTimer = true,
    bool loadPersistedState = true,
  })  : _fileRepository = fileRepository ?? const LocalFileRepository(),
        _recentFilesStore = recentFilesStore ?? const RecentFilesStore(),
        _webdavClient = webdavClient ?? const WebDavClient(),
        _webdavProfileStore = webdavProfileStore ?? const WebDavProfileStore(),
        _remoteCacheStore = remoteCacheStore ?? const RemoteCacheStore(),
        _credentialVault = credentialVault ?? CredentialVault(),
        _trustedDeviceStore = trustedDeviceStore ?? TrustedDeviceStore(),
        _whiteboardLibrary =
            whiteboardLibraryStore ?? WhiteboardLibraryStore(),
        _ownsWhiteboardLibrary = whiteboardLibraryStore == null {
    _tabs.add(_createUntitledDocument(DocumentType.whiteboard));
    if (enableAutoSaveTimer) {
      _autoSaveTimer = Timer.periodic(autoSaveInterval, (_) => _runAutoSave());
    }
    if (loadPersistedState) {
      unawaited(_loadPersistedState());
    }
  }

  final LocalFileRepository _fileRepository;
  final RecentFilesStore _recentFilesStore;
  final WebDavClient _webdavClient;
  final WebDavProfileStore _webdavProfileStore;
  final RemoteCacheStore _remoteCacheStore;
  final CredentialVault _credentialVault;
  final TrustedDeviceStore _trustedDeviceStore;
  final WhiteboardLibraryStore _whiteboardLibrary;
  final bool _ownsWhiteboardLibrary;

  final List<TabDocument> _tabs = <TabDocument>[];
  final Map<String, DocumentSerializer> _serializers =
      <String, DocumentSerializer>{};
  final Map<String, TabExportHandlers> _exportHandlers =
      <String, TabExportHandlers>{};
  final Map<String, TabViewActions> _viewActions = <String, TabViewActions>{};

  static const double defaultSidebarWidth = 248.0;
  static const double minSidebarWidth = 180.0;
  static const double maxSidebarWidth = 480.0;

  Timer? _autoSaveTimer;
  bool _disposed = false;
  int _sequence = 0;
  int _activeIndex = 0;
  ThemeMode _themeMode = ThemeMode.light;
  final ValueNotifier<ThemeMode> _themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.light);
  bool _isPresentationMode = false;
  bool _isWhiteboardLibraryOpen = false;
  bool _isSidebarOpen = false;
  bool _sidebarOpenByDefault = false;
  double _sidebarWidth = defaultSidebarWidth;
  bool _autoSaveEnabled = true;
  StorageSourceMode _storageSourceMode = StorageSourceMode.local;

  String? _workspaceFolderPath;
  String _localSubPath = '';
  List<WorkspaceFileEntry> _workspaceFiles = const <WorkspaceFileEntry>[];
  final Set<String> _expandedLocalFolders = <String>{};
  final Set<String> _loadingLocalFolders = <String>{};
  final Map<String, List<WorkspaceFileEntry>> _localFolderChildren =
      <String, List<WorkspaceFileEntry>>{};
  List<String> _recentFilePaths = const <String>[];

  // Headscale WebDAV remote state
  List<WebDavProfile> _webdavProfiles = const <WebDavProfile>[];
  String? _activeWebdavProfileId;
  String _remoteSubPath = '';
  List<WebDavRemoteEntry> _remoteFiles = const <WebDavRemoteEntry>[];
  final Set<String> _expandedRemoteFolders = <String>{};
  final Set<String> _loadingRemoteFolders = <String>{};
  final Map<String, List<WebDavRemoteEntry>> _remoteFolderChildren =
      <String, List<WebDavRemoteEntry>>{};
  bool _isRemoteLoading = false;
  bool _isRemoteOnline = false;
  String? _remoteErrorMessage;
  bool _hasCredentialVault = false;
  String? _sessionVaultPassphrase;
  bool _isCurrentDeviceTrusted = false;

  List<TabDocument> get tabs => List<TabDocument>.unmodifiable(_tabs);
  int get activeIndex => _activeIndex;
  TabDocument? get activeTab =>
      _tabs.isEmpty ? null : _tabs[_activeIndex.clamp(0, _tabs.length - 1)];
  ThemeMode get themeMode => _themeMode;
  ValueListenable<ThemeMode> get themeModeListenable => _themeModeNotifier;
  bool get isPresentationMode => _isPresentationMode;
  bool get isWhiteboardLibraryOpen => _isWhiteboardLibraryOpen;
  WhiteboardLibraryStore get whiteboardLibrary => _whiteboardLibrary;
  bool get isSidebarOpen => _isSidebarOpen;
  bool get sidebarOpenByDefault => _sidebarOpenByDefault;
  double get sidebarWidth => _sidebarWidth;
  bool get autoSaveEnabled => _autoSaveEnabled;
  StorageSourceMode get storageSourceMode => _storageSourceMode;
  bool get isPortableMode => SlateDataPaths.instance.isPortableMode;
  bool get needsFirstRunModeChoice =>
      SlateDataPaths.instance.needsFirstRunModeChoice;
  String? get activeDataDirPath => SlateDataPaths.instance.activeDataDirPath;
  String? get workspaceFolderPath => _workspaceFolderPath;
  String get localSubPath => _localSubPath;
  String? get _currentLocalDirPath {
    final root = _workspaceFolderPath;
    if (root == null || root.isEmpty) return null;
    if (_localSubPath.isEmpty) return root;
    final sep = Platform.pathSeparator;
    final normalizedRoot =
        root.endsWith('/') || root.endsWith('\\') ? root : '$root$sep';
    return '$normalizedRoot${_localSubPath.replaceAll('/', sep)}';
  }

  List<WorkspaceFileEntry> get workspaceFiles =>
      List<WorkspaceFileEntry>.unmodifiable(_workspaceFiles);
  bool isLocalFolderExpanded(String folderPath) =>
      _expandedLocalFolders.contains(folderPath);
  bool isLocalFolderLoading(String folderPath) =>
      _loadingLocalFolders.contains(folderPath);
  List<WorkspaceFileEntry> localFolderChildren(String folderPath) =>
      List<WorkspaceFileEntry>.unmodifiable(
        _localFolderChildren[folderPath] ?? const <WorkspaceFileEntry>[],
      );
  List<String> get recentFilePaths =>
      List<String>.unmodifiable(_recentFilePaths);

  List<WebDavProfile> get webdavProfiles =>
      List<WebDavProfile>.unmodifiable(_webdavProfiles);
  String? get activeWebdavProfileId => _activeWebdavProfileId;
  String get remoteSubPath => _remoteSubPath;
  WebDavProfile? get activeWebdavProfile {
    if (_activeWebdavProfileId == null) return null;
    for (final p in _webdavProfiles) {
      if (p.id == _activeWebdavProfileId) return p;
    }
    return _webdavProfiles.isNotEmpty ? _webdavProfiles.first : null;
  }

  List<WebDavRemoteEntry> get remoteFiles =>
      List<WebDavRemoteEntry>.unmodifiable(_remoteFiles);
  bool isRemoteFolderExpanded(String relativePath) =>
      _expandedRemoteFolders.contains(relativePath);
  bool isRemoteFolderLoading(String relativePath) =>
      _loadingRemoteFolders.contains(relativePath);
  List<WebDavRemoteEntry> remoteFolderChildren(String relativePath) =>
      List<WebDavRemoteEntry>.unmodifiable(
        _remoteFolderChildren[relativePath] ?? const <WebDavRemoteEntry>[],
      );
  bool get isRemoteLoading => _isRemoteLoading;
  bool get isRemoteOnline => _isRemoteOnline;
  String? get remoteErrorMessage => _remoteErrorMessage;
  bool get hasCredentialVault => _hasCredentialVault;
  bool get isVaultUnlocked => _sessionVaultPassphrase != null;
  bool get needsVaultUnlock =>
      _hasCredentialVault && _sessionVaultPassphrase == null;
  bool get isCurrentDeviceTrusted => _isCurrentDeviceTrusted;
  int get pendingRemoteSyncCount =>
      _tabs.where((t) => t.isRemote && t.pendingRemoteSync).length;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _autoSaveTimer?.cancel();
    _themeModeNotifier.dispose();
    if (_ownsWhiteboardLibrary) {
      _whiteboardLibrary.dispose();
    }
    super.dispose();
  }

  void registerSerializer(String tabId, DocumentSerializer serializer) {
    _serializers[tabId] = serializer;
  }

  void unregisterSerializer(String tabId, {DocumentSerializer? expected}) {
    if (expected != null && _serializers[tabId] != expected) return;
    _serializers.remove(tabId);
  }

  void registerExportHandlers(String tabId, TabExportHandlers handlers) {
    _exportHandlers[tabId] = handlers;
  }

  void unregisterExportHandlers(String tabId) {
    _exportHandlers.remove(tabId);
  }

  void registerViewActions(String tabId, TabViewActions actions) {
    _viewActions[tabId] = actions;
  }

  void unregisterViewActions(String tabId) {
    _viewActions.remove(tabId);
  }

  void createTab(DocumentType type) {
    final doc = _createUntitledDocument(type);
    _tabs.add(doc);
    _activeIndex = _tabs.length - 1;
    notifyListeners();
  }

  /// Display label for the currently active target directory (local folder or
  /// WebDAV profile + subfolder), or `null` when saving should use the OS picker.
  String? get currentSaveTargetLabel {
    if (_storageSourceMode == StorageSourceMode.webdav) {
      final profile = activeWebdavProfile;
      if (profile == null) return null;
      return _remoteSubPath.isEmpty
          ? profile.name
          : '${profile.name}/$_remoteSubPath';
    }
    final root = _workspaceFolderPath;
    if (root == null || root.isEmpty) return null;
    final rootName = root.split(RegExp(r'[\\/]')).last;
    return _localSubPath.isEmpty ? rootName : '$rootName/$_localSubPath';
  }

  /// Binds an untitled tab to a filename inside [folderPath] (or the currently
  /// browsed local folder when omitted).
  bool bindTabToLocalFolder(
    String tabId,
    String baseName, {
    String? folderPath,
  }) {
    final folder = folderPath ?? _currentLocalDirPath;
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (folder == null || folder.isEmpty || idx == -1) return false;

    final tab = _tabs[idx];
    final cleanName = baseName.trim().isEmpty
        ? tab.type.defaultUntitledName
        : baseName.trim();
    if (cleanName == '.' ||
        cleanName == '..' ||
        cleanName.contains('/') ||
        cleanName.contains(r'\')) {
      throw ArgumentError('文件名称无效');
    }
    final fileName = '$cleanName${tab.type.defaultExtension}';
    final sep = Platform.pathSeparator;
    final normalizedFolder =
        folder.endsWith('/') || folder.endsWith(r'\') ? folder : '$folder$sep';
    final fullPath = '$normalizedFolder$fileName';

    _tabs[idx] = tab.copyWith(
      title: cleanName,
      filePath: fullPath,
    );
    notifyListeners();
    return true;
  }

  /// Binds an untitled tab to a filename inside the currently browsed local folder.
  bool bindTabToCurrentLocalFolder(String tabId, String baseName) {
    return bindTabToLocalFolder(tabId, baseName);
  }

  /// Binds an untitled tab to a filename inside [remoteSubPath] (or the
  /// currently browsed WebDAV folder when omitted).
  bool bindTabToRemoteFolder(
    String tabId,
    String baseName, {
    String? remoteSubPath,
  }) {
    final profile = activeWebdavProfile;
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (profile == null || idx == -1) return false;

    final tab = _tabs[idx];
    final cleanName = baseName.trim().isEmpty
        ? tab.type.defaultUntitledName
        : baseName.trim();
    if (cleanName == '.' ||
        cleanName == '..' ||
        cleanName.contains('/') ||
        cleanName.contains(r'\')) {
      throw ArgumentError('文件名称无效');
    }
    final fileName = '$cleanName${tab.type.defaultExtension}';
    final targetSubPath = _trimRemoteSlashes(remoteSubPath ?? _remoteSubPath);
    final remotePath =
        targetSubPath.isEmpty ? fileName : '$targetSubPath/$fileName';

    _tabs[idx] = tab.copyWith(
      title: cleanName,
      remoteProfileId: profile.id,
      remotePath: remotePath,
      pendingRemoteSync: true,
    );
    notifyListeners();
    return true;
  }

  /// Binds an untitled tab to a filename inside the currently browsed WebDAV folder.
  bool bindTabToCurrentRemote(String tabId, String baseName) {
    return bindTabToRemoteFolder(tabId, baseName);
  }

  /// Lists immediate subdirectories inside a local [folderPath].
  Future<List<WorkspaceFileEntry>> listLocalSubdirectories(
    String folderPath,
  ) async {
    final entries = await _fileRepository.listWorkspaceFiles(folderPath);
    return entries.where((e) => e.isDirectory).toList(growable: false);
  }

  /// Lists immediate subdirectories inside a WebDAV [relativePath].
  Future<List<WebDavRemoteEntry>> listRemoteSubdirectories(
    String relativePath,
  ) async {
    final profile = activeWebdavProfile;
    if (profile == null) return const <WebDavRemoteEntry>[];
    final entries = await _webdavClient.listFiles(
      profile,
      subPath: _trimRemoteSlashes(relativePath),
    );
    return entries.where((e) => e.isDirectory).toList(growable: false);
  }

  /// Creates a new document pre-bound to [folderPath] (or the currently browsed
  /// local folder when omitted).
  void createLocalTabInFolder(
    DocumentType type,
    String baseName, {
    String? folderPath,
  }) {
    final folder = folderPath ?? _currentLocalDirPath;
    if (folder == null || folder.isEmpty) {
      createTab(type);
      return;
    }
    final cleanName = baseName.trim().isEmpty
        ? type.defaultUntitledName
        : baseName.trim();
    if (cleanName == '.' ||
        cleanName == '..' ||
        cleanName.contains('/') ||
        cleanName.contains(r'\')) {
      throw ArgumentError('文件名称无效');
    }
    final fileName = '$cleanName${type.defaultExtension}';
    final sep = Platform.pathSeparator;
    final normalizedFolder =
        folder.endsWith('/') || folder.endsWith('\\') ? folder : '$folder$sep';
    final fullPath = '$normalizedFolder$fileName';

    _sequence += 1;
    final doc = TabDocument(
      id: 'tab_$_sequence',
      title: cleanName,
      type: type,
      filePath: fullPath,
      isDirty: true,
    );
    _tabs.add(doc);
    _activeIndex = _tabs.length - 1;
    notifyListeners();
  }

  void selectTab(int index) {
    if (index < 0 || index >= _tabs.length || index == _activeIndex) return;
    _activeIndex = index;
    notifyListeners();
  }

  void selectNextTab() {
    if (_tabs.length <= 1) return;
    _activeIndex = (_activeIndex + 1) % _tabs.length;
    notifyListeners();
  }

  void selectPreviousTab() {
    if (_tabs.length <= 1) return;
    _activeIndex = (_activeIndex - 1 + _tabs.length) % _tabs.length;
    notifyListeners();
  }

  void closeTab(int index) {
    if (index < 0 || index >= _tabs.length) return;
    final removed = _tabs.removeAt(index);
    _serializers.remove(removed.id);
    _exportHandlers.remove(removed.id);
    _viewActions.remove(removed.id);

    if (_tabs.isEmpty) {
      _activeIndex = -1;
      _isPresentationMode = false;
    } else if (_activeIndex >= _tabs.length) {
      _activeIndex = _tabs.length - 1;
    } else if (index < _activeIndex) {
      _activeIndex -= 1;
    }
    notifyListeners();
  }

  void markDirty(String tabId) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx == -1 || _tabs[idx].isDirty) return;
    _tabs[idx] = _tabs[idx].copyWith(isDirty: true);
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _themeModeNotifier.value = mode;
    notifyListeners();
  }

  void toggleThemeMode(Brightness currentBrightness) {
    _themeMode =
        currentBrightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark;
    _themeModeNotifier.value = _themeMode;
    notifyListeners();
  }

  void togglePresentationMode() {
    if (!_isPresentationMode && _tabs.isEmpty) return;
    _isPresentationMode = !_isPresentationMode;
    notifyListeners();
  }

  void exitPresentationMode() {
    if (!_isPresentationMode) return;
    _isPresentationMode = false;
    notifyListeners();
  }

  void toggleSidebar() {
    _isSidebarOpen = !_isSidebarOpen;
    notifyListeners();
  }

  void toggleSidebarOpenByDefault() {
    _sidebarOpenByDefault = !_sidebarOpenByDefault;
    notifyListeners();
    unawaited(_persistState());
  }

  void setSidebarWidth(double width, {bool persist = false}) {
    final clamped =
        width.clamp(minSidebarWidth, maxSidebarWidth).toDouble();
    final changed = (_sidebarWidth - clamped).abs() > 0.01;
    if (changed) {
      _sidebarWidth = clamped;
      notifyListeners();
    }
    if (persist) {
      unawaited(_persistState());
    }
  }

  void resetSidebarWidth() {
    setSidebarWidth(defaultSidebarWidth, persist: true);
  }

  void toggleAutoSave() {
    _autoSaveEnabled = !_autoSaveEnabled;
    notifyListeners();
    unawaited(_persistState());
  }

  Future<void> setStorageSourceMode(StorageSourceMode mode) async {
    if (_storageSourceMode == mode) return;
    _storageSourceMode = mode;
    notifyListeners();
    unawaited(_persistState());
    if (mode == StorageSourceMode.webdav && activeWebdavProfile != null) {
      await refreshRemoteFiles();
    }
  }

  void triggerActiveFocusMode() {
    final tab = activeTab;
    if (tab == null) return;
    _viewActions[tab.id]?.toggleFocusMode?.call();
  }

  void triggerActiveResetZoom() {
    final tab = activeTab;
    if (tab == null) return;
    _viewActions[tab.id]?.resetZoom?.call();
  }

  void triggerActiveZoomToFit() {
    final tab = activeTab;
    if (tab == null) return;
    _viewActions[tab.id]?.zoomToFit?.call();
  }

  // ---------------------------------------------------------------------------
  // Headscale WebDAV Remote Profile & Local-First Sync
  // ---------------------------------------------------------------------------

  Future<void> testWebdavConnection(WebDavProfile profile) {
    return _webdavClient.testConnection(profile);
  }

  Future<void> saveWebdavProfile(WebDavProfile profile) async {
    final next = List<WebDavProfile>.of(_webdavProfiles);
    final idx = next.indexWhere((p) => p.id == profile.id);
    if (idx == -1) {
      next.add(profile);
    } else {
      next[idx] = profile;
    }
    _webdavProfiles = next;
    _activeWebdavProfileId = profile.id;
    notifyListeners();
    await _webdavProfileStore.save(
      profiles: _webdavProfiles,
      activeProfileId: _activeWebdavProfileId,
    );
    await _syncVaultIfUnlocked();
    await refreshRemoteFiles();
  }

  Future<void> deleteWebdavProfile(String profileId) async {
    _webdavProfiles =
        _webdavProfiles.where((p) => p.id != profileId).toList(growable: false);
    if (_activeWebdavProfileId == profileId) {
      _activeWebdavProfileId =
          _webdavProfiles.isNotEmpty ? _webdavProfiles.first.id : null;
      _remoteFiles = const <WebDavRemoteEntry>[];
      _isRemoteOnline = false;
    }
    notifyListeners();
    await _webdavProfileStore.save(
      profiles: _webdavProfiles,
      activeProfileId: _activeWebdavProfileId,
    );
    await _syncVaultIfUnlocked();
  }

  /// Sets or updates the unlock passphrase and encrypts current WebDAV secrets.
  Future<void> setVaultPassphrase(String passphrase) async {
    final clean = passphrase.trim();
    if (clean.isEmpty) {
      throw const VaultUnlockException('解锁口令不能为空');
    }
    _sessionVaultPassphrase = clean;
    await _syncVaultIfUnlocked(forceWrite: true);
    _hasCredentialVault = true;
    if (_isCurrentDeviceTrusted) {
      final vaultId = await _credentialVault.readVaultId();
      if (vaultId != null) {
        await _trustedDeviceStore.savePassphrase(
          vaultId: vaultId,
          passphrase: clean,
        );
      }
    }
    notifyListeners();
  }

  /// Unlocks `vault.enc` with [passphrase] and restores WebDAV secrets into RAM.
  /// When [trustDevice] is true, also saves the verified passphrase in this
  /// device's local encrypted trust store for future automatic unlock.
  Future<void> unlockVault(
    String passphrase, {
    bool trustDevice = false,
  }) async {
    final clean = passphrase.trim();
    final secrets = await _credentialVault.unlock(passphrase: clean);
    _sessionVaultPassphrase = clean;
    _applyUnlockedSecrets(secrets);
    if (trustDevice) {
      final vaultId = await _credentialVault.readVaultId();
      if (vaultId != null) {
        await _trustedDeviceStore.savePassphrase(
          vaultId: vaultId,
          passphrase: clean,
        );
        _isCurrentDeviceTrusted = true;
      }
    }
    notifyListeners();
    if (_storageSourceMode == StorageSourceMode.webdav &&
        activeWebdavProfile != null) {
      await refreshRemoteFiles();
    }
  }

  /// Enables or disables automatic vault unlock on the current device.
  Future<void> setTrustCurrentDevice(bool trusted) async {
    final vaultId = await _credentialVault.readVaultId();
    if (!trusted) {
      if (vaultId != null) {
        await _trustedDeviceStore.revokeTrust(vaultId);
      }
      _isCurrentDeviceTrusted = false;
      notifyListeners();
      return;
    }

    if (!_hasCredentialVault || vaultId == null) {
      throw const VaultUnlockException('请先设置 WebDAV 解锁口令');
    }
    final passphrase = _sessionVaultPassphrase;
    if (passphrase == null || passphrase.isEmpty) {
      throw const VaultUnlockException('请先输入口令解锁后再信任当前设备');
    }
    await _trustedDeviceStore.savePassphrase(
      vaultId: vaultId,
      passphrase: passphrase,
    );
    _isCurrentDeviceTrusted = true;
    notifyListeners();
  }

  /// Deletes `vault.enc` and reverts to memory-only session credentials.
  Future<void> clearVault() async {
    final vaultId = await _credentialVault.readVaultId();
    if (vaultId != null) {
      await _trustedDeviceStore.revokeTrust(vaultId);
    }
    await _credentialVault.deleteVault();
    _sessionVaultPassphrase = null;
    _hasCredentialVault = false;
    _isCurrentDeviceTrusted = false;
    notifyListeners();
  }

  void _applyUnlockedSecrets(Map<String, String> secrets) {
    _webdavProfiles = _webdavProfiles.map((p) {
      final saved = secrets[p.id];
      return (saved != null && saved.isNotEmpty)
          ? p.copyWith(password: saved)
          : p;
    }).toList(growable: false);
  }

  Future<void> _syncVaultIfUnlocked({bool forceWrite = false}) async {
    final passphrase = _sessionVaultPassphrase;
    if (passphrase == null) return;
    final secrets = <String, String>{
      for (final p in _webdavProfiles)
        if (p.password.isNotEmpty) p.id: p.password,
    };
    if (!forceWrite && secrets.isEmpty && !_hasCredentialVault) return;
    await _credentialVault.saveSecrets(
      passphrase: passphrase,
      secrets: secrets,
    );
    _hasCredentialVault = true;
  }

  Future<void> selectWebdavProfile(String profileId) async {
    if (_activeWebdavProfileId == profileId) return;
    _activeWebdavProfileId = profileId;
    _remoteSubPath = '';
    _expandedRemoteFolders.clear();
    _loadingRemoteFolders.clear();
    _remoteFolderChildren.clear();
    notifyListeners();
    await _webdavProfileStore.save(
      profiles: _webdavProfiles,
      activeProfileId: _activeWebdavProfileId,
    );
    await refreshRemoteFiles();
  }

  Future<void> toggleRemoteFolderExpanded(String relativePath) async {
    if (_expandedRemoteFolders.contains(relativePath)) {
      _expandedRemoteFolders.remove(relativePath);
      notifyListeners();
      return;
    }

    final profile = activeWebdavProfile;
    if (profile == null) return;

    _expandedRemoteFolders.add(relativePath);
    _loadingRemoteFolders.add(relativePath);
    notifyListeners();

    try {
      final children = await _webdavClient.listFiles(
        profile,
        subPath: relativePath,
      );
      if (_disposed || _activeWebdavProfileId != profile.id) return;
      _remoteFolderChildren[relativePath] = children;
      _isRemoteOnline = true;
      _remoteErrorMessage = null;
    } catch (e) {
      if (_disposed) return;
      _expandedRemoteFolders.remove(relativePath);
      _remoteErrorMessage = e.toString();
    } finally {
      _loadingRemoteFolders.remove(relativePath);
      notifyListeners();
    }
  }

  Future<void> enterRemoteFolder(String relativePath) async {
    _remoteSubPath = relativePath;
    await refreshRemoteFiles();
  }

  Future<void> navigateRemoteUp() async {
    if (_remoteSubPath.isEmpty) return;
    final parts = _remoteSubPath.split('/')..removeWhere((s) => s.isEmpty);
    if (parts.isNotEmpty) parts.removeLast();
    _remoteSubPath = parts.join('/');
    await refreshRemoteFiles();
  }

  Future<String> createRemoteFolder(
    String folderName, {
    String? parentRelativePath,
  }) async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      throw const WebDavException('请先配置 WebDAV 连接');
    }
    final clean = folderName.trim();
    if (clean.isEmpty || clean.contains('/') || clean.contains('\\')) {
      throw const WebDavException('文件夹名称无效');
    }
    final base = (parentRelativePath ?? _remoteSubPath).trim();
    final relPath = base.isEmpty ? clean : '$base/$clean';
    await _webdavClient.createDirectory(profile, relPath);
    if (parentRelativePath != null && parentRelativePath.isNotEmpty) {
      _expandedRemoteFolders.add(parentRelativePath);
    }
    await refreshRemoteFiles();
    return '已创建文件夹「$clean」';
  }

  /// Deletes a file on the active WebDAV server, removes its local cache,
  /// closes any open tab referencing it, and refreshes the remote list.
  Future<String> deleteRemoteFile(WebDavRemoteEntry entry) async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      throw const WebDavException('请先配置 WebDAV 连接');
    }
    if (entry.isDirectory) {
      throw const WebDavException('暂不支持删除文件夹');
    }
    await _webdavClient.deleteFile(profile, entry.relativePath);
    await _remoteCacheStore.delete(profile.id, entry.relativePath);

    final openIdx = _tabs.indexWhere(
      (t) => t.remoteProfileId == profile.id && t.remotePath == entry.relativePath,
    );
    if (openIdx != -1) {
      closeTab(openIdx);
    }
    await refreshRemoteFiles();
    return '已删除远端文件「${entry.name}」';
  }

  /// Renames a remote file on the active WebDAV server, moves its local cache,
  /// updates any open tab referencing it, and refreshes the remote list.
  Future<String> renameRemoteFile(
    WebDavRemoteEntry entry,
    String newBaseName,
  ) async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      throw const WebDavException('请先配置 WebDAV 连接');
    }
    if (entry.isDirectory) {
      throw const WebDavException('目标不是文件');
    }
    final clean = newBaseName.trim();
    if (clean.isEmpty ||
        clean == '.' ||
        clean == '..' ||
        clean.contains('/') ||
        clean.contains(r'\')) {
      throw const WebDavException('文件名称无效');
    }

    final cleanOld = _trimRemoteSlashes(entry.relativePath);
    final slashIdx = cleanOld.lastIndexOf('/');
    final parent = slashIdx == -1 ? '' : cleanOld.substring(0, slashIdx);
    final oldFileName =
        slashIdx == -1 ? cleanOld : cleanOld.substring(slashIdx + 1);
    final ext = LocalFileRepository.extractKnownExtension(oldFileName);
    final newFileName = '$clean$ext';
    final newRelPath = parent.isEmpty ? newFileName : '$parent/$newFileName';

    if (newRelPath == cleanOld) {
      return '文件名未更改';
    }

    await _webdavClient.move(
      profile,
      cleanOld,
      newRelPath,
      isDirectory: false,
    );
    await _remoteCacheStore.rename(profile.id, cleanOld, newRelPath);

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.remoteProfileId == profile.id && tab.remotePath == cleanOld) {
        _tabs[i] = tab.copyWith(
          title: clean,
          remotePath: newRelPath,
        );
      }
    }
    notifyListeners();
    await refreshRemoteFiles();
    return '已重命名为「$clean」';
  }

  /// Renames a remote folder on the active WebDAV server, updates cached
  /// entries, expanded folder state, and any open tabs inside it.
  Future<String> renameRemoteFolder(
    WebDavRemoteEntry entry,
    String newFolderName,
  ) async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      throw const WebDavException('请先配置 WebDAV 连接');
    }
    if (!entry.isDirectory) {
      throw const WebDavException('目标不是文件夹');
    }
    final clean = newFolderName.trim();
    if (clean.isEmpty ||
        clean == '.' ||
        clean == '..' ||
        clean.contains('/') ||
        clean.contains(r'\')) {
      throw const WebDavException('文件夹名称无效');
    }

    final cleanOld = _trimRemoteSlashes(entry.relativePath);
    final slashIdx = cleanOld.lastIndexOf('/');
    final parent = slashIdx == -1 ? '' : cleanOld.substring(0, slashIdx);
    final newRelPath = parent.isEmpty ? clean : '$parent/$clean';

    if (newRelPath == cleanOld) {
      return '文件夹名未更改';
    }

    await _webdavClient.move(
      profile,
      cleanOld,
      newRelPath,
      isDirectory: true,
    );
    await _remoteCacheStore.renamePrefix(profile.id, cleanOld, newRelPath);

    final remappedSubPath = _remapRemotePath(_remoteSubPath, cleanOld, newRelPath);
    if (remappedSubPath != null) {
      _remoteSubPath = remappedSubPath;
    }

    final remappedExpanded = <String>{};
    for (final path in _expandedRemoteFolders) {
      remappedExpanded.add(_remapRemotePath(path, cleanOld, newRelPath) ?? path);
    }
    _expandedRemoteFolders
      ..clear()
      ..addAll(remappedExpanded);

    final remappedChildren = <String, List<WebDavRemoteEntry>>{};
    for (final item in _remoteFolderChildren.entries) {
      final key = _remapRemotePath(item.key, cleanOld, newRelPath) ?? item.key;
      remappedChildren[key] = item.value;
    }
    _remoteFolderChildren
      ..clear()
      ..addAll(remappedChildren);

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.remoteProfileId == profile.id && tab.remotePath != null) {
        final remapped =
            _remapRemotePath(tab.remotePath!, cleanOld, newRelPath);
        if (remapped != null) {
          _tabs[i] = tab.copyWith(remotePath: remapped);
        }
      }
    }
    notifyListeners();
    await refreshRemoteFiles();
    return '已重命名为「$clean」';
  }

  /// Moves a remote file on the active WebDAV server into [targetSubPath]
  /// (empty string = root), updates cache and open tabs, and refreshes.
  Future<String> moveRemoteFile(
    WebDavRemoteEntry entry,
    String targetSubPath,
  ) async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      throw const WebDavException('请先配置 WebDAV 连接');
    }
    if (entry.isDirectory) {
      throw const WebDavException('目标不是文件');
    }

    final cleanOld = _trimRemoteSlashes(entry.relativePath);
    final cleanTarget = _trimRemoteSlashes(targetSubPath);
    final fileName = cleanOld.split('/').last;
    final newRelPath = cleanTarget.isEmpty ? fileName : '$cleanTarget/$fileName';

    if (newRelPath == cleanOld) {
      return '文件已在目标文件夹中';
    }

    await _webdavClient.move(
      profile,
      cleanOld,
      newRelPath,
      isDirectory: false,
    );
    await _remoteCacheStore.rename(profile.id, cleanOld, newRelPath);

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.remoteProfileId == profile.id && tab.remotePath == cleanOld) {
        _tabs[i] = tab.copyWith(remotePath: newRelPath);
      }
    }
    _expandRemoteAncestorsForFile(newRelPath);
    notifyListeners();
    await refreshRemoteFiles();
    return '已移动「${entry.name}」';
  }

  /// Moves a remote folder on the active WebDAV server into [targetParentSubPath]
  /// (empty string = root), updates cache, expanded state, and open tabs.
  Future<String> moveRemoteFolder(
    WebDavRemoteEntry entry,
    String targetParentSubPath,
  ) async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      throw const WebDavException('请先配置 WebDAV 连接');
    }
    if (!entry.isDirectory) {
      throw const WebDavException('目标不是文件夹');
    }

    final cleanOld = _trimRemoteSlashes(entry.relativePath);
    final cleanTarget = _trimRemoteSlashes(targetParentSubPath);
    if (cleanTarget == cleanOld || cleanTarget.startsWith('$cleanOld/')) {
      throw const WebDavException('不能将文件夹移动到自身或其子文件夹中');
    }

    final folderName = cleanOld.split('/').last;
    final newRelPath =
        cleanTarget.isEmpty ? folderName : '$cleanTarget/$folderName';
    if (newRelPath == cleanOld) {
      return '文件夹已在目标位置';
    }

    await _webdavClient.move(
      profile,
      cleanOld,
      newRelPath,
      isDirectory: true,
    );
    await _remoteCacheStore.renamePrefix(profile.id, cleanOld, newRelPath);

    final remappedSubPath =
        _remapRemotePath(_remoteSubPath, cleanOld, newRelPath);
    if (remappedSubPath != null) {
      _remoteSubPath = remappedSubPath;
    }

    final remappedExpanded = <String>{};
    for (final path in _expandedRemoteFolders) {
      remappedExpanded
          .add(_remapRemotePath(path, cleanOld, newRelPath) ?? path);
    }
    _expandedRemoteFolders
      ..clear()
      ..addAll(remappedExpanded);

    final remappedChildren = <String, List<WebDavRemoteEntry>>{};
    for (final item in _remoteFolderChildren.entries) {
      final key = _remapRemotePath(item.key, cleanOld, newRelPath) ?? item.key;
      remappedChildren[key] = item.value;
    }
    _remoteFolderChildren
      ..clear()
      ..addAll(remappedChildren);

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.remoteProfileId == profile.id && tab.remotePath != null) {
        final remapped =
            _remapRemotePath(tab.remotePath!, cleanOld, newRelPath);
        if (remapped != null) {
          _tabs[i] = tab.copyWith(remotePath: remapped);
        }
      }
    }
    _expandRemoteAncestorsForFile(newRelPath);
    notifyListeners();
    await refreshRemoteFiles();
    return '已移动文件夹「${entry.name}」';
  }

  Future<void> refreshRemoteFiles() async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      _remoteFiles = const <WebDavRemoteEntry>[];
      _expandedRemoteFolders.clear();
      _loadingRemoteFolders.clear();
      _remoteFolderChildren.clear();
      _isRemoteOnline = false;
      _remoteErrorMessage = null;
      notifyListeners();
      return;
    }

    _isRemoteLoading = true;
    _remoteErrorMessage = null;
    notifyListeners();

    try {
      final list = await _webdavClient.listFiles(
        profile,
        subPath: _remoteSubPath,
      );
      if (_disposed || _activeWebdavProfileId != profile.id) return;
      _remoteFiles = list;
      _isRemoteOnline = true;
      _remoteErrorMessage = null;

      final expandedSnapshot = _expandedRemoteFolders.toList(growable: false);
      for (final folderRelPath in expandedSnapshot) {
        try {
          final children = await _webdavClient.listFiles(
            profile,
            subPath: folderRelPath,
          );
          if (_disposed || _activeWebdavProfileId != profile.id) return;
          _remoteFolderChildren[folderRelPath] = children;
        } catch (_) {
          _expandedRemoteFolders.remove(folderRelPath);
          _remoteFolderChildren.remove(folderRelPath);
        }
      }
    } catch (e) {
      _isRemoteOnline = false;
      _remoteErrorMessage = e.toString();
    } finally {
      _isRemoteLoading = false;
      notifyListeners();
    }
  }

  /// Opens a remote WebDAV file with freshness check (always fetches latest when
  /// online and cache has no unsynced edits; falls back to local cache when offline).
  Future<String> openRemoteFile(WebDavRemoteEntry entry) async {
    final profile = activeWebdavProfile;
    if (profile == null) {
      throw const WebDavException('请先配置群晖 WebDAV 连接');
    }

    final existingIdx = _tabs.indexWhere(
      (t) => t.remoteProfileId == profile.id && t.remotePath == entry.relativePath,
    );
    if (existingIdx != -1) {
      _activeIndex = existingIdx;
      notifyListeners();
      return '已切换至内网文件「${entry.name}」';
    }

    final cached =
        await _remoteCacheStore.read(profile.id, entry.relativePath);
    String content;
    String? baseEtag;
    bool pendingSync = false;
    bool openedOffline = false;

    try {
      // Freshness check: fetch latest from NAS when online unless local cache has unsynced edits.
      if (cached != null && !cached.pendingSync && entry.etag != null && cached.baseEtag == entry.etag) {
        content = cached.content;
        baseEtag = cached.baseEtag;
      } else if (cached != null && cached.pendingSync) {
        content = cached.content;
        baseEtag = cached.baseEtag;
        pendingSync = true;
      } else {
        final downloaded =
            await _webdavClient.downloadFile(profile, entry.relativePath);
        content = downloaded.content;
        baseEtag = downloaded.etag ?? entry.etag;
        await _remoteCacheStore.write(
          profileId: profile.id,
          relativePath: entry.relativePath,
          content: content,
          baseEtag: baseEtag,
          pendingSync: false,
        );
      }
      _isRemoteOnline = true;
    } catch (e) {
      if (cached != null) {
        content = cached.content;
        baseEtag = cached.baseEtag;
        pendingSync = cached.pendingSync;
        openedOffline = true;
        _isRemoteOnline = false;
      } else {
        rethrow;
      }
    }

    // Detect if the remote file is a SimpleMindMap `.smm` / `.json`.
    var finalType = entry.type ?? DocumentType.whiteboard;
    var finalContent = content;
    var isImportedSmm = false;
    try {
      final decoded = jsonDecode(content);
      const smmAdapter = SimpleMindMapAdapter();
      if (decoded is Map<String, dynamic> && smmAdapter.canParse(decoded)) {
        final converted = smmAdapter.importToNative(decoded);
        finalType = DocumentType.mindmap;
        finalContent = const JsonEncoder.withIndent('  ').convert(converted.data);
        isImportedSmm = true;
      }
    } catch (_) {
      // Standard whiteboard or Slate mindmap payload.
    }

    _sequence += 1;
    final doc = TabDocument(
      id: 'tab_$_sequence',
      title: entry.name,
      type: finalType,
      remoteProfileId: isImportedSmm ? null : profile.id,
      remotePath: isImportedSmm ? null : entry.relativePath,
      remoteBaseEtag: isImportedSmm ? null : baseEtag,
      pendingRemoteSync: pendingSync,
      isDirty: isImportedSmm || pendingSync,
      initialContent: finalContent,
    );
    _tabs.add(doc);
    _activeIndex = _tabs.length - 1;
    notifyListeners();

    if (openedOffline) {
      return '当前离线，已从本地缓存打开「${entry.name}」';
    }
    if (pendingSync) {
      return '已加载「${entry.name}」的本地未同步缓存，保存后可推送至 NAS';
    }
    return '已从内网加载「${entry.name}」';
  }

  /// Creates a new blank document bound to the active WebDAV profile & subfolder.
  void createRemoteTab(
    DocumentType type,
    String baseName, {
    String? remoteSubPath,
  }) {
    final profile = activeWebdavProfile;
    if (profile == null) return;

    final cleanName = baseName.trim().isEmpty
        ? type.defaultUntitledName
        : baseName.trim();
    if (cleanName == '.' ||
        cleanName == '..' ||
        cleanName.contains('/') ||
        cleanName.contains(r'\')) {
      throw ArgumentError('文件名称无效');
    }
    final fileName = '$cleanName${type.defaultExtension}';
    final targetSubPath = _trimRemoteSlashes(remoteSubPath ?? _remoteSubPath);
    final remotePath =
        targetSubPath.isEmpty ? fileName : '$targetSubPath/$fileName';
    _sequence += 1;
    final doc = TabDocument(
      id: 'tab_$_sequence',
      title: cleanName,
      type: type,
      remoteProfileId: profile.id,
      remotePath: remotePath,
      isDirty: true,
      pendingRemoteSync: true,
    );
    _tabs.add(doc);
    _activeIndex = _tabs.length - 1;
    notifyListeners();
  }

  /// Attempts to upload all tabs that have pending offline local-cache edits.
  Future<String> syncPendingRemoteTabs() async {
    int synced = 0;
    int conflicts = 0;
    int offline = 0;

    for (final tab in List<TabDocument>.of(_tabs)) {
      if (!tab.isRemote || !tab.pendingRemoteSync) continue;
      try {
        await saveTabById(tab.id);
        synced += 1;
      } on WebDavConflictException {
        conflicts += 1;
      } catch (_) {
        offline += 1;
      }
    }

    await refreshRemoteFiles();
    if (conflicts > 0) {
      return '已同步 $synced 个文件，$conflicts 个文件存在远端冲突，请切换至对应标签页保存处理';
    }
    if (offline > 0) {
      return '内网暂不可达，仍有 $offline 个文件保留在本地缓存';
    }
    return synced > 0 ? '已将 $synced 个内网文件同步至 NAS' : '所有内网文件均为最新状态';
  }

  // ---------------------------------------------------------------------------
  // Local File Operations & Unified Save (Local Disk + WebDAV Local-First)
  // ---------------------------------------------------------------------------

  Future<String?> openFromDisk() async {
    final loaded = await _fileRepository.pickAndReadFile();
    if (loaded == null) return null;
    return _openLoadedFile(loaded);
  }

  Future<String?> openFileAtPath(String path) async {
    final loaded = await _fileRepository.readFileAtPath(path);
    return _openLoadedFile(loaded);
  }

  String _openLoadedFile(LoadedLocalFile loaded) {
    if (!loaded.isImportedExternal) {
      final existingIdx = _tabs.indexWhere((t) => t.filePath == loaded.path);
      if (existingIdx != -1) {
        _activeIndex = existingIdx;
        notifyListeners();
        return '已切换至 ${loaded.title}';
      }
    }

    _sequence += 1;
    final doc = TabDocument(
      id: 'tab_$_sequence',
      title: loaded.title,
      type: loaded.type,
      filePath: loaded.isImportedExternal ? null : loaded.path,
      isDirty: loaded.isImportedExternal,
      initialContent: loaded.content,
    );
    _tabs.add(doc);
    _activeIndex = _tabs.length - 1;
    _recordRecentFile(loaded.path);
    notifyListeners();

    if (loaded.isImportedExternal) {
      if (loaded.conversionWarnings.isNotEmpty) {
        return '已导入 SimpleMindMap「${loaded.title}」（${loaded.conversionWarnings.first}）';
      }
      return '已导入 SimpleMindMap「${loaded.title}」，保存时将存为 Slate 格式';
    }
    return '已打开 ${loaded.title}';
  }

  /// Saves the active tab. For remote WebDAV tabs, writes to local cache first,
  /// then uploads with ETag conflict checking (may throw [WebDavConflictException]).
  Future<String?> saveActiveTab({
    bool saveAs = false,
    bool forceRemoteOverwrite = false,
    String? suggestedFileName,
    String? initialDirectory,
  }) async {
    final tab = activeTab;
    if (tab == null) return null;
    return saveTabById(
      tab.id,
      saveAs: saveAs,
      forceRemoteOverwrite: forceRemoteOverwrite,
      suggestedFileName: suggestedFileName,
      initialDirectory: initialDirectory,
    );
  }

  Future<String?> saveTabById(
    String tabId, {
    bool saveAs = false,
    bool forceRemoteOverwrite = false,
    String? suggestedFileName,
    String? initialDirectory,
  }) async {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx == -1) return null;
    final tab = _tabs[idx];

    final serializer = _serializers[tab.id];
    if (serializer == null) {
      throw StateError('当前文档视图尚未就绪，无法保存');
    }

    final rawContent = serializer();
    final contentToWrite = tab.type == DocumentType.mindmap
        ? _fileRepository.wrapMindMapPayload(rawContent)
        : rawContent;

    // Remote WebDAV save path (unless user explicitly invoked Save As to local disk).
    if (tab.isRemote && !saveAs) {
      return _saveRemoteTab(
        tab: tab,
        contentToWrite: contentToWrite,
        forceOverwrite: forceRemoteOverwrite,
      );
    }

    String? targetPath = saveAs ? null : tab.filePath;
    targetPath ??= await _fileRepository.pickSavePath(
      suggestedFileName: suggestedFileName ?? tab.suggestedFileName,
      type: tab.type,
      initialDirectory: initialDirectory ?? _resolveInitialSaveDirectory(tab),
    );
    if (targetPath == null || targetPath.isEmpty) return null;

    await _fileRepository.writeAtomic(targetPath, contentToWrite);

    final fileName = targetPath.split(RegExp(r'[\\/]')).last;
    final updatedTitle = LocalFileRepository.stripKnownExtension(fileName);
    final currentIdx = _tabs.indexWhere((t) => t.id == tab.id);
    if (currentIdx != -1) {
      _tabs[currentIdx] = _tabs[currentIdx].copyWith(
        title: updatedTitle,
        filePath: targetPath,
        isDirty: false,
      );
    }
    _recordRecentFile(targetPath);
    if (_isPathInsideWorkspace(targetPath)) {
      _expandLocalAncestorsForFile(targetPath);
      unawaited(refreshWorkspaceFiles());
    }
    notifyListeners();
    return '已保存 $updatedTitle';
  }

  String? _resolveInitialSaveDirectory(TabDocument tab) {
    final filePath = tab.filePath;
    if (filePath != null && filePath.isNotEmpty) {
      final sepIdx = filePath.lastIndexOf(RegExp(r'[\\/]'));
      if (sepIdx > 0) {
        return filePath.substring(0, sepIdx);
      }
    }
    return _currentLocalDirPath;
  }

  bool _isPathInsideWorkspace(String path) {
    final root = _workspaceFolderPath;
    if (root == null || root.isEmpty) return false;
    final normalizedRoot =
        root.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    final normalizedPath = path.replaceAll('\\', '/');
    return normalizedPath == normalizedRoot ||
        normalizedPath.startsWith('$normalizedRoot/');
  }

  void _expandLocalAncestorsForFile(String filePath) {
    final root = _workspaceFolderPath;
    if (root == null || root.isEmpty) return;
    final trimmedRoot = root.replaceFirst(RegExp(r'[\\/]+$'), '');
    final sepIdx = filePath.lastIndexOf(RegExp(r'[\\/]'));
    if (sepIdx <= trimmedRoot.length) return;

    final parentDir = filePath.substring(0, sepIdx);
    final rel = parentDir.substring(trimmedRoot.length + 1);
    final sep = Platform.pathSeparator;
    var current = trimmedRoot;
    for (final segment in rel.split(RegExp(r'[\\/]'))) {
      if (segment.isEmpty) continue;
      current = '$current$sep$segment';
      _expandedLocalFolders.add(current);
    }
  }

  void _expandRemoteAncestorsForFile(String remotePath) {
    final cleaned = _trimRemoteSlashes(remotePath);
    final segments = cleaned.split('/')..removeWhere((s) => s.isEmpty);
    if (segments.length <= 1) return;
    var current = '';
    for (var i = 0; i < segments.length - 1; i++) {
      current = current.isEmpty ? segments[i] : '$current/${segments[i]}';
      _expandedRemoteFolders.add(current);
    }
  }

  Future<String> _saveRemoteTab({
    required TabDocument tab,
    required String contentToWrite,
    required bool forceOverwrite,
  }) async {
    final profileId = tab.remoteProfileId!;
    final remotePath = tab.remotePath!;
    WebDavProfile? profile;
    for (final p in _webdavProfiles) {
      if (p.id == profileId) {
        profile = p;
        break;
      }
    }

    // Step 1: Always atomically persist to local cache first (Local-First safety).
    await _remoteCacheStore.write(
      profileId: profileId,
      relativePath: remotePath,
      content: contentToWrite,
      baseEtag: tab.remoteBaseEtag,
      pendingSync: true,
    );

    if (profile == null) {
      _updateTab(tab.id, (t) => t.copyWith(isDirty: false, pendingRemoteSync: true));
      return '已保存至本地缓存（未找到对应内网配置）';
    }

    // Step 2: Conditional WebDAV PUT with ETag conflict detection.
    try {
      final newEtag = await _webdavClient.uploadFile(
        profile,
        remotePath,
        contentToWrite,
        expectedEtag: tab.remoteBaseEtag,
        forceOverwrite: forceOverwrite,
      );
      await _remoteCacheStore.write(
        profileId: profileId,
        relativePath: remotePath,
        content: contentToWrite,
        baseEtag: newEtag ?? tab.remoteBaseEtag,
        pendingSync: false,
      );
      _isRemoteOnline = true;
      _updateTab(
        tab.id,
        (t) => t.copyWith(
          remoteBaseEtag: newEtag ?? t.remoteBaseEtag,
          pendingRemoteSync: false,
          isDirty: false,
        ),
      );
      _expandRemoteAncestorsForFile(remotePath);
      unawaited(refreshRemoteFiles());
      return '已保存并同步至内网 NAS：${tab.title}';
    } on WebDavConflictException {
      _updateTab(
        tab.id,
        (t) => t.copyWith(pendingRemoteSync: true, isDirty: true),
      );
      rethrow;
    } on WebDavException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        _updateTab(
          tab.id,
          (t) => t.copyWith(pendingRemoteSync: true, isDirty: true),
        );
        rethrow;
      }
      // Other server/transient errors: safely cached locally for later sync.
      _isRemoteOnline = false;
      _updateTab(
        tab.id,
        (t) => t.copyWith(pendingRemoteSync: true, isDirty: false),
      );
      return '远端保存失败（${e.statusCode ?? '网络异常'}），已保存至本地缓存（待同步）';
    } catch (_) {
      // Offline fallback: safely cached locally for later sync.
      _isRemoteOnline = false;
      _updateTab(
        tab.id,
        (t) => t.copyWith(pendingRemoteSync: true, isDirty: false),
      );
      return '内网暂不可达，已安全保存至本地缓存（待同步）';
    }
  }

  /// Saves a conflicting remote tab as a new copy on the same WebDAV server.
  Future<String?> saveRemoteTabAsCopy(String tabId) async {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx == -1) return null;
    final tab = _tabs[idx];
    if (!tab.isRemote) return null;

    final stamp = DateTime.now();
    final suffix =
        '${stamp.month.toString().padLeft(2, '0')}${stamp.day.toString().padLeft(2, '0')}_${stamp.hour.toString().padLeft(2, '0')}${stamp.minute.toString().padLeft(2, '0')}';
    final copyTitle = '${tab.title}_副本_$suffix';
    final copyRemotePath = '$copyTitle${tab.type.defaultExtension}';

    _updateTab(
      tab.id,
      (t) => t.copyWith(
        title: copyTitle,
        remotePath: copyRemotePath,
        remoteBaseEtag: '',
      ),
    );
    return saveTabById(tab.id, forceRemoteOverwrite: true);
  }

  void _updateTab(String tabId, TabDocument Function(TabDocument) updater) {
    final idx = _tabs.indexWhere((t) => t.id == tabId);
    if (idx == -1) return;
    _tabs[idx] = updater(_tabs[idx]);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Exports & Library
  // ---------------------------------------------------------------------------

  Future<String?> exportActiveAsPng({double pixelRatio = 2.0}) async {
    final tab = activeTab;
    if (tab == null) return null;
    final handler = _exportHandlers[tab.id]?.exportPng;
    if (handler == null) return null;

    final path = await _fileRepository.pickExportPath(
      dialogTitle: '导出为 PNG 图片',
      suggestedFileName: '${tab.title}.png',
      extension: 'png',
    );
    if (path == null) return null;

    final bytes = await handler(pixelRatio: pixelRatio);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('无法生成 PNG 图片数据');
    }
    await _fileRepository.writeBytesAtomic(path, bytes);
    return '已导出 PNG：${path.split(RegExp(r'[\\/]')).last}';
  }

  Future<String?> exportActiveAsSvg() async {
    final tab = activeTab;
    if (tab == null || tab.type != DocumentType.whiteboard) return null;
    final handler = _exportHandlers[tab.id]?.exportSvg;
    if (handler == null) return null;

    final path = await _fileRepository.pickExportPath(
      dialogTitle: '导出为 SVG 矢量图',
      suggestedFileName: '${tab.title}.svg',
      extension: 'svg',
    );
    if (path == null) return null;

    final svg = handler();
    if (svg == null || svg.isEmpty) {
      throw StateError('无法生成 SVG 矢量数据');
    }
    await _fileRepository.writeAtomic(path, svg);
    return '已导出 SVG：${path.split(RegExp(r'[\\/]')).last}';
  }

  Future<String?> exportActiveAsSimpleMindMap() async {
    final tab = activeTab;
    if (tab == null || tab.type != DocumentType.mindmap) return null;
    final serializer = _serializers[tab.id];
    if (serializer == null) {
      throw StateError('当前文档视图尚未就绪，无法保存');
    }

    final path = await _fileRepository.pickExportPath(
      dialogTitle: '导出为 SimpleMindMap (.smm)',
      suggestedFileName: '${tab.title}.smm',
      extension: 'smm',
    );
    if (path == null) return null;

    final converted =
        _fileRepository.convertNativeToSimpleMindMap(serializer());
    await _fileRepository.writeAtomic(path, converted.data);
    final fileName = path.split(RegExp(r'[\\/]')).last;
    if (converted.report.hasWarnings) {
      return '已导出 $fileName（${converted.report.warnings.first}）';
    }
    return '已导出 SimpleMindMap：$fileName';
  }

  void toggleWhiteboardLibrary() {
    setWhiteboardLibraryOpen(!_isWhiteboardLibraryOpen);
  }

  void setWhiteboardLibraryOpen(bool value) {
    if (_isWhiteboardLibraryOpen == value) return;
    _isWhiteboardLibraryOpen = value;
    notifyListeners();
  }

  Future<String?> importWhiteboardLibrary() async {
    final picked = await _fileRepository.pickAndReadLibraryFile();
    if (picked == null) return null;

    final result = await _whiteboardLibrary.importFromContent(
      picked.content,
      picked.fileName,
    );
    if (result.importedCount == 0 && result.skippedCount == 0) {
      return '未在 ${picked.fileName} 中找到有效素材';
    }
    _isWhiteboardLibraryOpen = true;
    notifyListeners();
    if (result.importedCount == 0) {
      return '${picked.fileName} 中的 ${result.skippedCount} 个素材已存在，未重复导入';
    }
    if (result.skippedCount > 0) {
      return '已导入 ${result.importedCount} 个素材至分组「${result.groupName}」（跳过 ${result.skippedCount} 个重复）';
    }
    return '已导入 ${result.importedCount} 个素材至分组「${result.groupName}」';
  }

  Future<String?> exportWhiteboardLibrary({
    Set<String>? itemIds,
    String? suggestedName,
  }) async {
    final targetCount = itemIds == null
        ? _whiteboardLibrary.length
        : _whiteboardLibrary.items
            .where((item) => itemIds.contains(item.id))
            .length;
    if (targetCount == 0) {
      throw StateError('当前素材库为空，暂无可导出的素材');
    }

    final baseName = (suggestedName != null && suggestedName.trim().isNotEmpty)
        ? suggestedName.trim()
        : (activeTab?.title ?? 'Slate素材库');
    final path = await _fileRepository.pickExportPath(
      dialogTitle: '导出白板素材库 (.excalidrawlib)',
      suggestedFileName: '$baseName.excalidrawlib',
      extension: 'excalidrawlib',
    );
    if (path == null) return null;

    final libContent = _whiteboardLibrary.exportContent(itemIds: itemIds);
    await _fileRepository.writeAtomic(path, libContent);
    final fileName = path.split(RegExp(r'[\\/]')).last;
    return '已导出 $targetCount 个素材至 $fileName';
  }

  Future<void> bindWorkspaceFolder() async {
    final folder = await _fileRepository.pickWorkspaceFolder();
    if (folder == null || folder.isEmpty) return;
    await setWorkspaceFolderPath(folder);
  }

  /// Sets the local workspace root folder directly (also used in tests).
  Future<void> setWorkspaceFolderPath(String folder) async {
    if (folder.isEmpty) return;
    _workspaceFolderPath = folder;
    _localSubPath = '';
    _expandedLocalFolders.clear();
    _loadingLocalFolders.clear();
    _localFolderChildren.clear();
    _isSidebarOpen = true;
    await refreshWorkspaceFiles();
    unawaited(_persistState());
  }

  Future<void> toggleLocalFolderExpanded(String folderPath) async {
    if (_expandedLocalFolders.contains(folderPath)) {
      _expandedLocalFolders.remove(folderPath);
      notifyListeners();
      return;
    }

    _expandedLocalFolders.add(folderPath);
    _loadingLocalFolders.add(folderPath);
    notifyListeners();

    try {
      final children = await _fileRepository.listWorkspaceFiles(folderPath);
      if (_disposed) return;
      _localFolderChildren[folderPath] = children;
    } finally {
      _loadingLocalFolders.remove(folderPath);
      notifyListeners();
    }
  }

  Future<void> enterLocalFolder(String folderPath) async {
    final root = _workspaceFolderPath;
    if (root == null || root.isEmpty) return;
    final normalizedRoot = root.replaceAll('\\', '/').replaceFirst(RegExp(r'/$'), '');
    final normalizedTarget = folderPath.replaceAll('\\', '/').replaceFirst(RegExp(r'/$'), '');
    if (normalizedTarget.startsWith('$normalizedRoot/')) {
      _localSubPath = normalizedTarget.substring(normalizedRoot.length + 1);
    }
    await refreshWorkspaceFiles();
  }

  Future<void> navigateLocalUp() async {
    if (_localSubPath.isEmpty) return;
    final parts = _localSubPath.split('/')..removeWhere((s) => s.isEmpty);
    if (parts.isNotEmpty) parts.removeLast();
    _localSubPath = parts.join('/');
    await refreshWorkspaceFiles();
  }

  Future<String> createLocalFolder(
    String folderName, {
    String? parentPath,
  }) async {
    final parent = parentPath ?? _currentLocalDirPath;
    if (parent == null || parent.isEmpty) {
      throw StateError('请先选择本地文件夹');
    }
    final clean = folderName.trim();
    await _fileRepository.createDirectory(parent, clean);
    if (parentPath != null && parentPath.isNotEmpty) {
      _expandedLocalFolders.add(parentPath);
    }
    await refreshWorkspaceFiles();
    return '已创建文件夹「$clean」';
  }

  /// Deletes a local file from disk, removes it from recent files, closes any
  /// open tab referencing it, and refreshes the workspace file list.
  Future<String> deleteLocalFile(String path) async {
    await _fileRepository.deleteFile(path);

    final fileName = path.split(RegExp(r'[\\/]')).last;
    final displayName = LocalFileRepository.stripKnownExtension(fileName);

    if (_recentFilePaths.contains(path)) {
      _recentFilePaths =
          _recentFilePaths.where((p) => p != path).toList(growable: false);
      unawaited(_persistState());
    }

    final openIdx = _tabs.indexWhere((t) => t.filePath == path);
    if (openIdx != -1) {
      closeTab(openIdx);
    }
    await refreshWorkspaceFiles();
    return '已删除文件「$displayName」';
  }

  /// Renames a local file on disk, updates recent files and any open tab
  /// referencing it, and refreshes the workspace file list.
  Future<String> renameLocalFile(String oldPath, String newBaseName) async {
    final newPath = await _fileRepository.renameFile(oldPath, newBaseName);
    final newFileName = newPath.split(RegExp(r'[\\/]')).last;
    final displayName = LocalFileRepository.stripKnownExtension(newFileName);

    if (newPath == oldPath) {
      return '文件名未更改';
    }

    if (_recentFilePaths.contains(oldPath)) {
      final updated = <String>[];
      for (final p in _recentFilePaths) {
        final next = p == oldPath ? newPath : p;
        if (!updated.contains(next)) {
          updated.add(next);
        }
      }
      _recentFilePaths = updated;
      unawaited(_persistState());
    }

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.filePath == oldPath) {
        _tabs[i] = tab.copyWith(
          title: displayName,
          filePath: newPath,
        );
      }
    }
    notifyListeners();
    await refreshWorkspaceFiles();
    return '已重命名为「$displayName」';
  }

  /// Renames a local folder on disk, updates expanded folder state, recent
  /// files, and any open tabs inside it, and refreshes the workspace tree.
  Future<String> renameLocalFolder(String oldPath, String newFolderName) async {
    final newPath =
        await _fileRepository.renameDirectory(oldPath, newFolderName);
    final displayName = newPath.split(RegExp(r'[\\/]')).last;

    if (newPath == oldPath.replaceFirst(RegExp(r'[\\/]+$'), '')) {
      return '文件夹名未更改';
    }

    final remappedExpanded = <String>{};
    for (final p in _expandedLocalFolders) {
      remappedExpanded.add(_remapLocalPath(p, oldPath, newPath) ?? p);
    }
    _expandedLocalFolders
      ..clear()
      ..addAll(remappedExpanded);

    final remappedChildren = <String, List<WorkspaceFileEntry>>{};
    for (final item in _localFolderChildren.entries) {
      final key = _remapLocalPath(item.key, oldPath, newPath) ?? item.key;
      remappedChildren[key] = item.value;
    }
    _localFolderChildren
      ..clear()
      ..addAll(remappedChildren);

    var recentChanged = false;
    final updatedRecent = <String>[];
    for (final p in _recentFilePaths) {
      final remapped = _remapLocalPath(p, oldPath, newPath);
      if (remapped != null) {
        recentChanged = true;
      }
      final next = remapped ?? p;
      if (!updatedRecent.contains(next)) {
        updatedRecent.add(next);
      }
    }
    if (recentChanged) {
      _recentFilePaths = updatedRecent;
      unawaited(_persistState());
    }

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.filePath != null) {
        final remapped = _remapLocalPath(tab.filePath!, oldPath, newPath);
        if (remapped != null) {
          _tabs[i] = tab.copyWith(filePath: remapped);
        }
      }
    }
    notifyListeners();
    await refreshWorkspaceFiles();
    return '已重命名为「$displayName」';
  }

  /// Moves a local file on disk into [targetDirPath], updates recent files and
  /// open tabs, expands target ancestors, and refreshes the workspace tree.
  Future<String> moveLocalFile(String sourcePath, String targetDirPath) async {
    final newPath = await _fileRepository.moveFile(sourcePath, targetDirPath);
    final fileName = newPath.split(RegExp(r'[\\/]')).last;
    final displayName = LocalFileRepository.stripKnownExtension(fileName);

    if (newPath == sourcePath.replaceFirst(RegExp(r'[\\/]+$'), '')) {
      return '文件已在目标文件夹中';
    }

    if (_recentFilePaths.contains(sourcePath)) {
      final updated = <String>[];
      for (final p in _recentFilePaths) {
        final next = p == sourcePath ? newPath : p;
        if (!updated.contains(next)) {
          updated.add(next);
        }
      }
      _recentFilePaths = updated;
      unawaited(_persistState());
    }

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.filePath == sourcePath) {
        _tabs[i] = tab.copyWith(filePath: newPath);
      }
    }

    if (_isPathInsideWorkspace(newPath)) {
      _expandLocalAncestorsForFile(newPath);
    }
    notifyListeners();
    await refreshWorkspaceFiles();
    return '已移动「$displayName」';
  }

  /// Moves a local folder on disk into [targetParentDirPath], updates expanded
  /// folder state, recent files, and open tabs, and refreshes the workspace tree.
  Future<String> moveLocalFolder(
    String sourceDirPath,
    String targetParentDirPath,
  ) async {
    final trimmedOld = sourceDirPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final newPath = await _fileRepository.moveDirectory(
      trimmedOld,
      targetParentDirPath,
    );
    final displayName = newPath.split(RegExp(r'[\\/]')).last;

    if (newPath == trimmedOld) {
      return '文件夹已在目标位置';
    }

    final remappedExpanded = <String>{};
    for (final p in _expandedLocalFolders) {
      remappedExpanded.add(_remapLocalPath(p, trimmedOld, newPath) ?? p);
    }
    _expandedLocalFolders
      ..clear()
      ..addAll(remappedExpanded);

    final remappedChildren = <String, List<WorkspaceFileEntry>>{};
    for (final item in _localFolderChildren.entries) {
      final key = _remapLocalPath(item.key, trimmedOld, newPath) ?? item.key;
      remappedChildren[key] = item.value;
    }
    _localFolderChildren
      ..clear()
      ..addAll(remappedChildren);

    var recentChanged = false;
    final updatedRecent = <String>[];
    for (final p in _recentFilePaths) {
      final remapped = _remapLocalPath(p, trimmedOld, newPath);
      if (remapped != null) {
        recentChanged = true;
      }
      final next = remapped ?? p;
      if (!updatedRecent.contains(next)) {
        updatedRecent.add(next);
      }
    }
    if (recentChanged) {
      _recentFilePaths = updatedRecent;
      unawaited(_persistState());
    }

    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      if (tab.filePath != null) {
        final remapped = _remapLocalPath(tab.filePath!, trimmedOld, newPath);
        if (remapped != null) {
          _tabs[i] = tab.copyWith(filePath: remapped);
        }
      }
    }

    if (_isPathInsideWorkspace(newPath)) {
      _expandLocalAncestorsForFile(newPath);
    }
    notifyListeners();
    await refreshWorkspaceFiles();
    return '已移动文件夹「$displayName」';
  }

  static String _trimRemoteSlashes(String path) {
    var cleaned = path.trim();
    while (cleaned.startsWith('/')) {
      cleaned = cleaned.substring(1);
    }
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  static String? _remapLocalPath(
    String path,
    String oldDirPath,
    String newDirPath,
  ) {
    final trimmedOld = oldDirPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    final trimmedNew = newDirPath.replaceFirst(RegExp(r'[\\/]+$'), '');
    if (path == trimmedOld) return trimmedNew;
    if (path.startsWith('$trimmedOld/') || path.startsWith('$trimmedOld\\')) {
      return '$trimmedNew${path.substring(trimmedOld.length)}';
    }
    return null;
  }

  static String? _remapRemotePath(
    String path,
    String oldDirRelPath,
    String newDirRelPath,
  ) {
    if (path == oldDirRelPath) return newDirRelPath;
    if (path.startsWith('$oldDirRelPath/')) {
      return '$newDirRelPath${path.substring(oldDirRelPath.length)}';
    }
    return null;
  }

  Future<void> refreshWorkspaceFiles() async {
    final folder = _currentLocalDirPath;
    if (folder == null || folder.isEmpty) {
      _workspaceFiles = const <WorkspaceFileEntry>[];
      _expandedLocalFolders.clear();
      _loadingLocalFolders.clear();
      _localFolderChildren.clear();
      notifyListeners();
      return;
    }
    _workspaceFiles = await _fileRepository.listWorkspaceFiles(folder);
    final expandedSnapshot = _expandedLocalFolders.toList(growable: false);
    for (final path in expandedSnapshot) {
      if (await _fileRepository.directoryExists(path)) {
        _localFolderChildren[path] =
            await _fileRepository.listWorkspaceFiles(path);
      } else {
        _expandedLocalFolders.remove(path);
        _localFolderChildren.remove(path);
      }
    }
    if (_disposed) return;
    notifyListeners();
  }

  void clearRecentFiles() {
    _recentFilePaths = const <String>[];
    notifyListeners();
    unawaited(_persistState());
  }

  Future<void> _runAutoSave() async {
    if (!_autoSaveEnabled) return;
    for (final tab in List<TabDocument>.of(_tabs)) {
      if (!tab.isDirty) continue;
      if (!tab.isRemote && (tab.filePath == null || tab.filePath!.isEmpty)) {
        continue;
      }
      try {
        await saveTabById(tab.id);
      } catch (_) {
        // Silently defer conflicts / offline errors to manual save or sync.
      }
    }
  }

  void _recordRecentFile(String path) {
    final next = <String>[
      path,
      ..._recentFilePaths.where((p) => p != path),
    ];
    _recentFilePaths = next.take(15).toList(growable: false);
    unawaited(_persistState());
  }

  Future<void> _loadPersistedState() async {
    await _whiteboardLibrary.load();
    if (_disposed) return;
    final persisted = await _recentFilesStore.load();
    if (_disposed) return;
    _workspaceFolderPath = persisted.workspaceFolderPath;
    _recentFilePaths = persisted.recentFilePaths;
    _autoSaveEnabled = persisted.autoSaveEnabled;
    _sidebarOpenByDefault = persisted.sidebarOpenByDefault;
    _isSidebarOpen = persisted.sidebarOpenByDefault;
    _sidebarWidth = persisted.sidebarWidth
        .clamp(minSidebarWidth, maxSidebarWidth)
        .toDouble();
    _storageSourceMode = persisted.storageSourceMode == 'webdav'
        ? StorageSourceMode.webdav
        : StorageSourceMode.local;
    if (_workspaceFolderPath != null && _workspaceFolderPath!.isNotEmpty) {
      final files =
          await _fileRepository.listWorkspaceFiles(_workspaceFolderPath!);
      if (_disposed) return;
      _workspaceFiles = files;
    }

    final webdavState = await _webdavProfileStore.load();
    if (_disposed) return;
    _webdavProfiles = webdavState.profiles;
    _activeWebdavProfileId = webdavState.activeProfileId ??
        (_webdavProfiles.isNotEmpty ? _webdavProfiles.first.id : null);
    final hasVault = await _credentialVault.hasVault();
    if (_disposed) return;
    _hasCredentialVault = hasVault;

    var autoUnlocked = false;
    if (hasVault) {
      final vaultId = await _credentialVault.readVaultId();
      if (_disposed) return;
      if (vaultId != null) {
        final savedPassphrase = await _trustedDeviceStore.loadPassphrase(vaultId);
        if (_disposed) return;
        if (savedPassphrase != null && savedPassphrase.isNotEmpty) {
          try {
            final secrets =
                await _credentialVault.unlock(passphrase: savedPassphrase);
            if (_disposed) return;
            _sessionVaultPassphrase = savedPassphrase;
            _isCurrentDeviceTrusted = true;
            _applyUnlockedSecrets(secrets);
            autoUnlocked = true;
          } on VaultUnlockException {
            // Passphrase was likely rotated on another device; clear stale trust.
            await _trustedDeviceStore.revokeTrust(vaultId);
            if (_disposed) return;
            _isCurrentDeviceTrusted = false;
          }
        }
      }
    }

    notifyListeners();
    if (autoUnlocked &&
        _storageSourceMode == StorageSourceMode.webdav &&
        activeWebdavProfile != null) {
      unawaited(refreshRemoteFiles());
    }
  }

  /// Creates `<app_dir>/slate_data/` to enable Portable Mode and persists state there.
  Future<String> initializePortableMode() async {
    final dir = await SlateDataPaths.instance.initializePortableDirectory();
    await _persistState();
    await _webdavProfileStore.save(
      profiles: _webdavProfiles,
      activeProfileId: _activeWebdavProfileId,
    );
    notifyListeners();
    return '已启用便携模式：${dir.path}';
  }

  /// Confirms Standard Mode on first launch by persisting initial state to `~/.slate/`.
  Future<void> confirmStandardMode() async {
    await _persistState();
    notifyListeners();
  }

  Future<void> _persistState() {
    return _recentFilesStore.save(
      WorkspacePersistenceState(
        workspaceFolderPath: _workspaceFolderPath,
        recentFilePaths: _recentFilePaths,
        autoSaveEnabled: _autoSaveEnabled,
        sidebarOpenByDefault: _sidebarOpenByDefault,
        sidebarWidth: _sidebarWidth,
        storageSourceMode: _storageSourceMode == StorageSourceMode.webdav
            ? 'webdav'
            : 'local',
      ),
    );
  }

  TabDocument _createUntitledDocument(DocumentType type) {
    _sequence += 1;
    return TabDocument(
      id: 'tab_$_sequence',
      title: '${type.defaultUntitledName} $_sequence',
      type: type,
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/m3e_connected_button_group.dart';
import '../../../core/widgets/slate_text_prompt_dialog.dart';
import '../../../core/widgets/slate_toast.dart';
import '../../../data/remote/webdav_config.dart';
import '../workspace_controller.dart';
import 'webdav_config_dialog.dart';

/// Top-level categories shown in the left navigation rail of [SlateSettingsDialog].
enum SettingsSection {
  general,
  storage,
  security,
  about,
}

/// M3E categorized desktop settings dialog with a left navigation sidebar and
/// right tonal-card detail pane (no dividers or hairline borders).
class SlateSettingsDialog extends StatefulWidget {
  const SlateSettingsDialog({
    super.key,
    required this.workspace,
    this.initialSection = SettingsSection.general,
  });

  final WorkspaceController workspace;
  final SettingsSection initialSection;

  /// Compile-time app version injected via `--dart-define=APP_VERSION=...`.
  static const String _rawAppVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '0.1.0',
  );

  /// Normalizes a version string by trimming whitespace and stripping any
  /// leading `v`/`V` prefix, falling back to `'0.1.0'` when empty.
  static String resolveAppVersion([String raw = _rawAppVersion]) {
    var normalized = raw.trim();
    if (normalized.startsWith('v') || normalized.startsWith('V')) {
      normalized = normalized.substring(1).trim();
    }
    return normalized.isEmpty ? '0.1.0' : normalized;
  }

  static Future<void> show(
    BuildContext context, {
    required WorkspaceController workspace,
    SettingsSection initialSection = SettingsSection.general,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => SlateSettingsDialog(
        workspace: workspace,
        initialSection: initialSection,
      ),
    );
  }

  @override
  State<SlateSettingsDialog> createState() => _SlateSettingsDialogState();
}

class _SlateSettingsDialogState extends State<SlateSettingsDialog> {
  late SettingsSection _activeSection;

  WorkspaceController get _workspace => widget.workspace;

  @override
  void initState() {
    super.initState();
    _activeSection = widget.initialSection;
  }

  Future<void> _openWebdavEditor(
    BuildContext context, {
    WebDavProfile? initial,
  }) async {
    final result = await WebDavConfigDialog.show(
      context,
      workspace: _workspace,
      initialProfile: initial,
    );
    if (result != null) {
      await _workspace.saveWebdavProfile(result);
    }
  }

  void _showSnack(BuildContext context, String message, {bool isError = false}) {
    if (!context.mounted) return;
    SlateToast.show(context, message, isError: isError);
  }

  Future<void> _promptSetVaultPassphrase(BuildContext context) async {
    final passphrase = await SlateTextPromptDialog.show(
      context,
      title: _workspace.hasCredentialVault ? '修改解锁口令' : '设置解锁口令',
      subtitle: '用于 AES-256-GCM 加密保存 WebDAV 密码（可设 4~6 位短口令）',
      labelText: '解锁口令',
      obscureText: true,
      confirmLabel: '保存',
    );
    if (passphrase == null || passphrase.trim().isEmpty) return;
    try {
      await _workspace.setVaultPassphrase(passphrase);
      if (context.mounted) {
        _showSnack(context, '已加密保存 WebDAV 凭据至 vault.enc');
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, '设置口令失败：$e', isError: true);
      }
    }
  }

  Future<void> _promptUnlockVault(
    BuildContext context, {
    bool trustDevice = false,
  }) async {
    final passphrase = await SlateTextPromptDialog.show(
      context,
      title: trustDevice ? '解锁并信任当前设备' : '解锁 WebDAV 凭据',
      subtitle: trustDevice ? '输入解锁口令以解锁，并在本机启用启动自动解锁' : null,
      labelText: '解锁口令',
      obscureText: true,
      confirmLabel: trustDevice ? '解锁并信任' : '解锁',
    );
    if (passphrase == null || passphrase.trim().isEmpty) return;
    try {
      await _workspace.unlockVault(passphrase, trustDevice: trustDevice);
      if (context.mounted) {
        _showSnack(
          context,
          trustDevice ? '已信任当前设备，下次启动将自动解锁' : '已解锁 WebDAV 凭据',
        );
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, '$e', isError: true);
      }
    }
  }

  Future<void> _handleToggleTrustCurrentDevice(
    BuildContext context,
    bool enabled,
  ) async {
    if (!enabled) {
      try {
        await _workspace.setTrustCurrentDevice(false);
        if (context.mounted) {
          _showSnack(context, '已取消信任当前设备，下次启动需输入口令解锁');
        }
      } catch (e) {
        if (context.mounted) {
          _showSnack(context, '操作失败：$e', isError: true);
        }
      }
      return;
    }

    if (_workspace.needsVaultUnlock) {
      await _promptUnlockVault(context, trustDevice: true);
      return;
    }

    try {
      await _workspace.setTrustCurrentDevice(true);
      if (context.mounted) {
        _showSnack(context, '已信任当前设备，下次启动将自动解锁');
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, '$e', isError: true);
      }
    }
  }

  String _sectionTitle(SettingsSection section) {
    return switch (section) {
      SettingsSection.general => '常规与外观',
      SettingsSection.storage => '存储与同步',
      SettingsSection.security => '数据与安全',
      SettingsSection.about => '关于 Slate',
    };
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final screenSize = MediaQuery.sizeOf(context);
    final dialogWidth = (screenSize.width - 48).clamp(360.0, 680.0);
    final dialogHeight = (screenSize.height - 64).clamp(360.0, 500.0);

    return ListenableBuilder(
      listenable: _workspace,
      builder: (context, _) {
        return Dialog(
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(24),
          child: SizedBox(
            width: dialogWidth,
            height: dialogHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Left navigation rail
                Container(
                  width: 172,
                  color: colorScheme.surfaceContainerLow,
                  padding: const EdgeInsets.fromLTRB(10, 18, 10, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                        child: Text(
                          '设置',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                      _SettingsNavItem(
                        icon: Icons.tune_rounded,
                        label: '常规与外观',
                        selected: _activeSection == SettingsSection.general,
                        onTap: () => setState(
                          () => _activeSection = SettingsSection.general,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _SettingsNavItem(
                        icon: Icons.cloud_outlined,
                        label: '存储与同步',
                        selected: _activeSection == SettingsSection.storage,
                        onTap: () => setState(
                          () => _activeSection = SettingsSection.storage,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _SettingsNavItem(
                        icon: Icons.shield_outlined,
                        label: '数据与安全',
                        selected: _activeSection == SettingsSection.security,
                        showBadge: _workspace.needsVaultUnlock,
                        onTap: () => setState(
                          () => _activeSection = SettingsSection.security,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _SettingsNavItem(
                        icon: Icons.info_outline_rounded,
                        label: '关于 Slate',
                        selected: _activeSection == SettingsSection.about,
                        onTap: () => setState(
                          () => _activeSection = SettingsSection.about,
                        ),
                      ),
                    ],
                  ),
                ),

                // Right detail pane
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 14, 10, 10),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                _sectionTitle(_activeSection),
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close_rounded, size: 18),
                              visualDensity: VisualDensity.compact,
                              tooltip: '关闭',
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 160),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (currentChild, previousChildren) {
                            return Stack(
                              alignment: Alignment.topLeft,
                              fit: StackFit.expand,
                              children: <Widget>[
                                ...previousChildren,
                                if (currentChild != null) currentChild,
                              ],
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey<SettingsSection>(_activeSection),
                            child: SingleChildScrollView(
                              padding:
                                  const EdgeInsets.fromLTRB(24, 4, 24, 24),
                              child: switch (_activeSection) {
                                SettingsSection.general =>
                                  _buildGeneralSection(context),
                                SettingsSection.storage =>
                                  _buildStorageSection(context),
                                SettingsSection.security =>
                                  _buildSecuritySection(context),
                                SettingsSection.about =>
                                  _buildAboutSection(context),
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSectionLabel(BuildContext context, String text) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }

  TextStyle? _itemTitleStyle(BuildContext context) {
    return Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        );
  }

  TextStyle? _itemSubtitleStyle(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Theme.of(context).textTheme.bodySmall?.copyWith(
          fontSize: 12,
          color: colorScheme.onSurfaceVariant,
        );
  }

  Widget _buildGeneralSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDarkSurface = Theme.of(context).brightness == Brightness.dark;
    final themeMode = _workspace.themeMode;
    final themeSubtitle = switch (themeMode) {
      ThemeMode.light => '当前为浅色主题',
      ThemeMode.dark => '当前为深色主题',
      ThemeMode.system => '跟随系统外观设置',
    };
    final titleStyle = _itemTitleStyle(context);
    final subtitleStyle = _itemSubtitleStyle(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildSectionLabel(context, '工作区偏好'),
        Material(
          color: colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  dense: true,
                  title: Text('启动时展开侧边栏', style: titleStyle),
                  subtitle: Text('打开应用时默认显示文件浏览侧边栏', style: subtitleStyle),
                  value: _workspace.sidebarOpenByDefault,
                  onChanged: (_) => _workspace.toggleSidebarOpenByDefault(),
                ),
                SwitchListTile(
                  dense: true,
                  title: Text('自动保存 (30s)', style: titleStyle),
                  subtitle: Text('每隔 30 秒自动保存已关联路径的文档', style: subtitleStyle),
                  value: _workspace.autoSaveEnabled,
                  onChanged: (_) => _workspace.toggleAutoSave(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _buildSectionLabel(context, '外观主题'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('界面配色', style: titleStyle),
                    const SizedBox(height: 2),
                    Text(themeSubtitle, style: subtitleStyle),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              M3EConnectedButtonGroup<ThemeMode>(
                expand: false,
                height: 34,
                unselectedColor: isDarkSurface
                    ? colorScheme.surfaceContainerHigh
                    : colorScheme.surfaceContainerLowest,
                items: const <M3EConnectedButtonItem<ThemeMode>>[
                  M3EConnectedButtonItem<ThemeMode>(
                    value: ThemeMode.light,
                    icon: Icons.light_mode_outlined,
                    label: '浅色',
                  ),
                  M3EConnectedButtonItem<ThemeMode>(
                    value: ThemeMode.dark,
                    icon: Icons.dark_mode_outlined,
                    label: '深色',
                  ),
                  M3EConnectedButtonItem<ThemeMode>(
                    value: ThemeMode.system,
                    icon: Icons.brightness_auto_outlined,
                    label: '系统',
                  ),
                ],
                selectedValue: themeMode,
                onSelected: _workspace.setThemeMode,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStorageSection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mode = _workspace.storageSourceMode;
    final titleStyle = _itemTitleStyle(context);
    final subtitleStyle = _itemSubtitleStyle(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildSectionLabel(context, '默认存储位置'),
        M3EConnectedButtonGroup<StorageSourceMode>(
          expand: true,
          height: 38,
          unselectedColor: colorScheme.surfaceContainer,
          items: const <M3EConnectedButtonItem<StorageSourceMode>>[
            M3EConnectedButtonItem<StorageSourceMode>(
              value: StorageSourceMode.local,
              icon: Icons.folder_outlined,
              label: '本地文件夹',
            ),
            M3EConnectedButtonItem<StorageSourceMode>(
              value: StorageSourceMode.webdav,
              icon: Icons.dns_outlined,
              label: 'WebDAV',
            ),
          ],
          selectedValue: mode,
          onSelected: _workspace.setStorageSourceMode,
        ),
        const SizedBox(height: 12),
        if (mode == StorageSourceMode.local)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.folder_open_rounded,
                  size: 18,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('工作区文件夹', style: titleStyle),
                      const SizedBox(height: 2),
                      Text(
                        _workspace.workspaceFolderPath ?? '未选择文件夹',
                        overflow: TextOverflow.ellipsis,
                        style: subtitleStyle,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(fontSize: 12.5),
                  ),
                  onPressed: _workspace.bindWorkspaceFolder,
                  child: Text(
                    _workspace.workspaceFolderPath == null ? '选择' : '更换',
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('服务器节点', style: titleStyle),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        textStyle: const TextStyle(fontSize: 12.5),
                      ),
                      onPressed: () => _openWebdavEditor(context),
                      icon: const Icon(Icons.add_rounded, size: 15),
                      label: const Text('添加'),
                    ),
                  ],
                ),
                if (_workspace.webdavProfiles.isEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '暂无配置，点击右上角添加 WebDAV 服务器节点',
                    style: subtitleStyle,
                  ),
                ] else ...<Widget>[
                  const SizedBox(height: 8),
                  for (final profile in _workspace.webdavProfiles)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Material(
                        color: profile.id == _workspace.activeWebdavProfileId
                            ? colorScheme.primaryContainer
                            : colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                        child: ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: Icon(
                            profile.id == _workspace.activeWebdavProfileId
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 17,
                            color: colorScheme.primary,
                          ),
                          title: Text(profile.name, style: titleStyle),
                          subtitle: Text(
                            profile.baseUrl,
                            overflow: TextOverflow.ellipsis,
                            style: subtitleStyle,
                          ),
                          onTap: () =>
                              _workspace.selectWebdavProfile(profile.id),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                ),
                                visualDensity: VisualDensity.compact,
                                tooltip: '编辑',
                                onPressed: () => _openWebdavEditor(
                                  context,
                                  initial: profile,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                ),
                                visualDensity: VisualDensity.compact,
                                tooltip: '删除',
                                onPressed: () =>
                                    _workspace.deleteWebdavProfile(profile.id),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSecuritySection(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final titleStyle = _itemTitleStyle(context);
    final subtitleStyle = _itemSubtitleStyle(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildSectionLabel(context, '运行数据目录'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                _workspace.isPortableMode
                    ? Icons.usb_rounded
                    : Icons.computer_rounded,
                size: 18,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _workspace.isPortableMode
                          ? '便携模式（slate_data）'
                          : '本机模式（~/.slate）',
                      style: titleStyle,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _workspace.activeDataDirPath ?? '仅当前会话内存',
                      overflow: TextOverflow.ellipsis,
                      style: subtitleStyle,
                    ),
                  ],
                ),
              ),
              if (!_workspace.isPortableMode) ...<Widget>[
                const SizedBox(width: 8),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(fontSize: 12.5),
                  ),
                  onPressed: () async {
                    try {
                      final msg = await _workspace.initializePortableMode();
                      if (context.mounted) {
                        _showSnack(context, msg);
                      }
                    } catch (e) {
                      if (context.mounted) {
                        _showSnack(
                          context,
                          '初始化便携目录失败：$e',
                          isError: true,
                        );
                      }
                    }
                  },
                  child: const Text('启用便携'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildSectionLabel(context, '凭据加密与设备信任'),
        Material(
          color: colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      _workspace.isVaultUnlocked
                          ? Icons.lock_open_rounded
                          : Icons.lock_outline_rounded,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('WebDAV 加密口令', style: titleStyle),
                          const SizedBox(height: 2),
                          Text(
                            !_workspace.hasCredentialVault
                                ? '未设置（密码仅存当前会话内存）'
                                : _workspace.isVaultUnlocked
                                    ? '已加密保存至 vault.enc（已解锁）'
                                    : '已加密保存至 vault.enc（待解锁）',
                            style: subtitleStyle,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_workspace.needsVaultUnlock)
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(fontSize: 12.5),
                        ),
                        onPressed: () => _promptUnlockVault(context),
                        child: const Text('解锁'),
                      )
                    else
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(fontSize: 12.5),
                        ),
                        onPressed: () => _promptSetVaultPassphrase(context),
                        child: Text(
                          _workspace.hasCredentialVault ? '改口令' : '设置口令',
                        ),
                      ),
                    if (_workspace.hasCredentialVault) ...<Widget>[
                      const SizedBox(width: 4),
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(fontSize: 12.5),
                        ),
                        onPressed: () async {
                          await _workspace.clearVault();
                          if (context.mounted) {
                            _showSnack(context, '已清除加密凭据文件');
                          }
                        },
                        child: const Text('清除'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('信任当前设备', style: titleStyle),
                  subtitle: Text(
                    !_workspace.hasCredentialVault
                        ? '设置解锁口令后可开启，开启后本机无需每次输入口令'
                        : _workspace.isCurrentDeviceTrusted
                            ? '已信任：本机启动时自动解锁，不会同步到其他设备'
                            : '开启后本机启动时自动解锁，无需每次输入口令',
                    style: subtitleStyle,
                  ),
                  value: _workspace.isCurrentDeviceTrusted,
                  onChanged: _workspace.hasCredentialVault
                      ? (enabled) => _handleToggleTrustCurrentDevice(
                            context,
                            enabled,
                          )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAboutSection(BuildContext context) {
    final appVersion = SlateSettingsDialog.resolveAppVersion();
    const logoAssetPath = 'assets/logo/slate_logo.png';
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final titleStyle = _itemTitleStyle(context);
    final subtitleStyle = _itemSubtitleStyle(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.asset(
                  logoAssetPath,
                  width: 68,
                  height: 68,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          'Slate',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            'v$appVersion',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '面向课堂教学的本地优先绘图与板书工具，集成手绘风格无限白板与思维导图。',
                      style: subtitleStyle?.copyWith(height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildSectionLabel(context, '核心模块'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: <Widget>[
              _buildAboutInfoRow(context, '白板引擎', 'markdraw'),
              const SizedBox(height: 8),
              _buildAboutInfoRow(context, '思维导图', 'mind_map_flutter'),
              const SizedBox(height: 8),
              _buildAboutInfoRow(context, '技术栈', 'Flutter 原生桌面端'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.description_outlined,
                size: 18,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('开源许可', style: titleStyle),
                    const SizedBox(height: 2),
                    Text('查看第三方依赖与许可证声明', style: subtitleStyle),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  textStyle: const TextStyle(fontSize: 12.5),
                ),
                onPressed: () {
                  showLicensePage(
                    context: context,
                    applicationName: 'Slate',
                    applicationVersion: appVersion,
                    applicationIcon: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.asset(
                          logoAssetPath,
                          width: 56,
                          height: 56,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('查看'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAboutInfoRow(
    BuildContext context,
    String label,
    String value,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      children: <Widget>[
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}

class _SettingsNavItem extends StatelessWidget {
  const _SettingsNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showBadge = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurfaceVariant;

    return Material(
      color: selected ? colorScheme.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: <Widget>[
              Icon(icon, size: 17, color: foreground),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontSize: 13,
                        color: selected
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurface,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                ),
              ),
              if (showBadge)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

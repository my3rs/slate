import 'package:material_ui/material_ui.dart';

import '../../../data/remote/webdav_config.dart';
import '../workspace_controller.dart';

/// M3E dialog for configuring a WebDAV endpoint.
class WebDavConfigDialog extends StatefulWidget {
  const WebDavConfigDialog({
    super.key,
    required this.workspace,
    this.initialProfile,
  });

  final WorkspaceController workspace;
  final WebDavProfile? initialProfile;

  static Future<WebDavProfile?> show(
    BuildContext context, {
    required WorkspaceController workspace,
    WebDavProfile? initialProfile,
  }) {
    return showDialog<WebDavProfile>(
      context: context,
      builder: (_) => WebDavConfigDialog(
        workspace: workspace,
        initialProfile: initialProfile,
      ),
    );
  }

  @override
  State<WebDavConfigDialog> createState() => _WebDavConfigDialogState();
}

class _WebDavConfigDialogState extends State<WebDavConfigDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _userController;
  late final TextEditingController _passController;
  late bool _allowSelfSigned;

  bool _isTesting = false;
  String? _testFeedback;
  bool _testSucceeded = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialProfile;
    _nameController = TextEditingController(text: initial?.name ?? 'NAS');
    _urlController = TextEditingController(text: initial?.baseUrl ?? '');
    _userController = TextEditingController(text: initial?.username ?? '');
    _passController = TextEditingController(text: initial?.password ?? '');
    _allowSelfSigned = initial?.allowSelfSignedCert ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  WebDavProfile _buildDraft() {
    final id = widget.initialProfile?.id ??
        'webdav_${DateTime.now().millisecondsSinceEpoch}';
    return WebDavProfile(
      id: id,
      name: _nameController.text.trim().isEmpty
          ? 'NAS'
          : _nameController.text.trim(),
      baseUrl: _urlController.text.trim(),
      username: _userController.text.trim(),
      password: _passController.text,
      allowSelfSignedCert: _allowSelfSigned,
    );
  }

  Future<void> _testConnection() async {
    setState(() {
      _isTesting = true;
      _testFeedback = null;
      _testSucceeded = false;
    });
    try {
      await widget.workspace.testWebdavConnection(_buildDraft());
      if (!mounted) return;
      setState(() {
        _testSucceeded = true;
        _testFeedback = '连接成功';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testFeedback = '连接失败：$e';
      });
    } finally {
      if (mounted) {
        setState(() => _isTesting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(widget.initialProfile == null ? '添加 WebDAV' : '编辑 WebDAV'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: '名称',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _urlController,
                decoration: InputDecoration(
                  labelText: '服务器地址',
                  hintText: 'https://nas.example.local:5006/slate',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _userController,
                      decoration: InputDecoration(
                        labelText: '账号',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _passController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: '密码',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('允许自签名 HTTPS 证书'),
                value: _allowSelfSigned,
                onChanged: (v) => setState(() => _allowSelfSigned = v),
              ),
              if (_testFeedback != null) ...<Widget>[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _testSucceeded
                        ? colorScheme.primaryContainer
                        : colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _testFeedback!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: _testSucceeded
                              ? colorScheme.onPrimaryContainer
                              : colorScheme.onErrorContainer,
                        ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton.icon(
          onPressed: _isTesting ? null : _testConnection,
          icon: _isTesting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.wifi_tethering_rounded, size: 16),
          label: const Text('测试连接'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_buildDraft()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

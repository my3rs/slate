import 'package:material_ui/material_ui.dart';

import '../core/theme/slate_theme.dart';
import '../features/workspace/workspace_controller.dart';
import 'slate_shell.dart';

/// Root Material 3 Expressive application widget for Slate.
class SlateApp extends StatefulWidget {
  const SlateApp({super.key});

  @override
  State<SlateApp> createState() => _SlateAppState();
}

class _SlateAppState extends State<SlateApp> {
  late final WorkspaceController _workspace;

  @override
  void initState() {
    super.initState();
    _workspace = WorkspaceController();
  }

  @override
  void dispose() {
    _workspace.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _workspace.themeModeListenable,
      child: SlateShell(workspace: _workspace),
      builder: (context, themeMode, home) {
        return MaterialApp(
          title: 'Slate',
          debugShowCheckedModeBanner: false,
          themeMode: themeMode,
          theme: SlateTheme.light(),
          darkTheme: SlateTheme.dark(),
          builder: (BuildContext context, Widget? child) {
            // Bridge theme & localizations for third-party editors still on SDK material.
            // ignore: deprecated_member_use
            return MaterialUiCompatibilityBridge(child: child!);
          },
          home: home,
        );
      },
    );
  }
}

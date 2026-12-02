import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform channel bridge for frameless desktop window operations
/// (dragging, double-click zoom/maximize, window controls, and fullscreen/maximized state).
class WindowService extends ChangeNotifier {
  WindowService._() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static final WindowService instance = WindowService._();

  static const MethodChannel _channel = MethodChannel('slate/window');

  bool _isFullScreen = false;
  bool _isMaximized = false;
  bool _initialized = false;

  bool get isFullScreen => _isFullScreen;
  bool get isMaximized => _isMaximized;

  Future<void> ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'getWindowState',
      );
      if (result != null) {
        _applyState(result);
      }
    } on MissingPluginException {
      // Safe no-op in widget tests or unsupported platforms.
    } on PlatformException {
      // Ignore transient platform errors during startup.
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onWindowStateChanged' && call.arguments is Map) {
      final map = Map<String, dynamic>.from(call.arguments as Map);
      _applyState(map);
    }
    return null;
  }

  void _applyState(Map<String, dynamic> state) {
    final nextFullScreen = state['isFullScreen'] == true;
    final nextMaximized = state['isMaximized'] == true;
    if (nextFullScreen != _isFullScreen || nextMaximized != _isMaximized) {
      _isFullScreen = nextFullScreen;
      _isMaximized = nextMaximized;
      notifyListeners();
    }
  }

  Future<void> startDragging() => _invokeSafe('startDragging');

  Future<void> handleTitleBarDoubleClick() =>
      _invokeSafe('handleTitleBarDoubleClick');

  Future<void> minimize() => _invokeSafe('minimize');

  Future<void> toggleMaximize() => _invokeSafe('toggleMaximize');

  Future<void> close() => _invokeSafe('close');

  Future<void> _invokeSafe(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } on MissingPluginException {
      // Safe no-op in widget tests.
    } on PlatformException {
      // Ignore platform errors.
    }
  }
}

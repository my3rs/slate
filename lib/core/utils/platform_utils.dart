import 'package:flutter/foundation.dart';

/// Platform helpers scoped to macOS and Windows 10+.
abstract final class PlatformUtils {
  static bool get isMacOS => defaultTargetPlatform == TargetPlatform.macOS;

  static bool get isWindows => defaultTargetPlatform == TargetPlatform.windows;

  /// Human-readable primary shortcut modifier label (`⌘` on macOS, `Ctrl` on Windows).
  static String get primaryModifierLabel => isMacOS ? '⌘' : 'Ctrl';

  static String shortcutHint(String key) => '$primaryModifierLabel+$key';
}

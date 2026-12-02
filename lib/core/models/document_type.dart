import 'package:material_ui/material_ui.dart';

/// The two core document modes supported by Slate.
enum DocumentType {
  whiteboard,
  mindmap;

  String get displayName => switch (this) {
        DocumentType.whiteboard => '白板',
        DocumentType.mindmap => '思维导图',
      };

  String get defaultExtension => switch (this) {
        DocumentType.whiteboard => '.excalidraw',
        DocumentType.mindmap => '.slate.mm.json',
      };

  String get defaultUntitledName => switch (this) {
        DocumentType.whiteboard => '未命名白板',
        DocumentType.mindmap => '未命名导图',
      };

  IconData get icon => switch (this) {
        DocumentType.whiteboard => Icons.draw_rounded,
        DocumentType.mindmap => Icons.account_tree_rounded,
      };

  /// Infers document type from a local file path.
  static DocumentType? fromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.excalidraw') || lower.endsWith('.markdraw')) {
      return DocumentType.whiteboard;
    }
    if (lower.endsWith('.slate.mm.json') || lower.endsWith('.json')) {
      return DocumentType.mindmap;
    }
    return null;
  }
}

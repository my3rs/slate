import 'package:flutter/foundation.dart';

import 'document_type.dart';

/// Represents an open document tab inside Slate's desktop workspace.
/// Supports both local disk files and Headscale WebDAV remote files with local-first cache.
@immutable
class TabDocument {
  const TabDocument({
    required this.id,
    required this.title,
    required this.type,
    this.filePath,
    this.remoteProfileId,
    this.remotePath,
    this.remoteBaseEtag,
    this.pendingRemoteSync = false,
    this.isDirty = false,
    this.initialContent,
  });

  final String id;
  final String title;
  final DocumentType type;
  final String? filePath;

  /// Non-null when this tab is backed by a Headscale WebDAV server profile.
  final String? remoteProfileId;

  /// Relative filename/path on the WebDAV server (e.g. `lesson1.excalidraw`).
  final String? remotePath;

  /// Last synchronized ETag from the WebDAV server for multi-machine conflict detection.
  final String? remoteBaseEtag;

  /// True when edits were saved to local cache while offline and await WebDAV upload.
  final bool pendingRemoteSync;

  final bool isDirty;

  /// Optional raw file payload loaded from disk or WebDAV when opening an existing file.
  final String? initialContent;

  bool get isRemote =>
      remoteProfileId != null &&
      remoteProfileId!.isNotEmpty &&
      remotePath != null &&
      remotePath!.isNotEmpty;

  String get suggestedFileName {
    if (remotePath != null && remotePath!.isNotEmpty) {
      return remotePath!.split(RegExp(r'[\\/]')).last;
    }
    if (filePath != null && filePath!.isNotEmpty) {
      return filePath!.split(RegExp(r'[\\/]')).last;
    }
    return '$title${type.defaultExtension}';
  }

  TabDocument copyWith({
    String? title,
    String? filePath,
    String? remoteProfileId,
    String? remotePath,
    String? remoteBaseEtag,
    bool? pendingRemoteSync,
    bool? isDirty,
    String? initialContent,
  }) {
    return TabDocument(
      id: id,
      title: title ?? this.title,
      type: type,
      filePath: filePath ?? this.filePath,
      remoteProfileId: remoteProfileId ?? this.remoteProfileId,
      remotePath: remotePath ?? this.remotePath,
      remoteBaseEtag: remoteBaseEtag ?? this.remoteBaseEtag,
      pendingRemoteSync: pendingRemoteSync ?? this.pendingRemoteSync,
      isDirty: isDirty ?? this.isDirty,
      initialContent: initialContent ?? this.initialContent,
    );
  }
}

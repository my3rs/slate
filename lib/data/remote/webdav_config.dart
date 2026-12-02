import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../storage/slate_data_paths.dart';

/// Connection profile for a Headscale / LAN WebDAV endpoint (e.g. Synology NAS).
@immutable
class WebDavProfile {
  const WebDavProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.username = '',
    this.password = '',
    this.allowSelfSignedCert = false,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String username;
  final String password;
  final bool allowSelfSignedCert;

  String get normalizedBaseUrl {
    final trimmed = baseUrl.trim();
    return trimmed.endsWith('/') ? trimmed : '$trimmed/';
  }

  WebDavProfile copyWith({
    String? name,
    String? baseUrl,
    String? username,
    String? password,
    bool? allowSelfSignedCert,
  }) {
    return WebDavProfile(
      id: id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      allowSelfSignedCert: allowSelfSignedCert ?? this.allowSelfSignedCert,
    );
  }

  Map<String, dynamic> toPersistentJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'username': username,
        'allowSelfSignedCert': allowSelfSignedCert,
      };

  factory WebDavProfile.fromJson(Map<String, dynamic> json) {
    return WebDavProfile(
      id: (json['id'] as String?) ?? 'default',
      name: (json['name'] as String?) ?? '群晖 NAS',
      baseUrl: (json['baseUrl'] as String?) ?? '',
      username: (json['username'] as String?) ?? '',
      allowSelfSignedCert: json['allowSelfSignedCert'] == true,
    );
  }
}

/// Persists non-credential WebDAV endpoint metadata locally.
class WebDavProfileStore {
  const WebDavProfileStore({this.overrideFile});

  final File? overrideFile;

  File? _resolveFile() {
    return overrideFile ?? SlateDataPaths.instance.remoteEndpointsFile;
  }

  Future<({List<WebDavProfile> profiles, String? activeProfileId})>
      load() async {
    try {
      final file = _resolveFile();
      if (file == null || !await file.exists()) {
        return (profiles: const <WebDavProfile>[], activeProfileId: null);
      }
      final raw = await file.readAsString(encoding: utf8);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return (profiles: const <WebDavProfile>[], activeProfileId: null);
      }

      final profiles = <WebDavProfile>[];
      final rawList = decoded['profiles'];
      if (rawList is List) {
        for (final item in rawList) {
          if (item is Map<String, dynamic>) {
            profiles.add(WebDavProfile.fromJson(item));
          }
        }
      }
      return (
        profiles: profiles,
        activeProfileId: decoded['activeProfileId'] as String?,
      );
    } catch (_) {
      return (profiles: const <WebDavProfile>[], activeProfileId: null);
    }
  }

  Future<void> save({
    required List<WebDavProfile> profiles,
    required String? activeProfileId,
  }) async {
    try {
      final file = _resolveFile();
      if (file == null) return;
      await file.parent.create(recursive: true);
      final payload = const JsonEncoder.withIndent('  ').convert(
        <String, dynamic>{
          'activeProfileId': activeProfileId,
          'profiles': profiles.map((p) => p.toPersistentJson()).toList(),
        },
      );
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, encoding: utf8, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    } catch (_) {
      // Non-fatal persistence failure.
    }
  }
}

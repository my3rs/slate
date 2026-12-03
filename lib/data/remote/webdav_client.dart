import 'dart:convert';
import 'dart:io';

import '../../core/models/document_type.dart';
import '../storage/local_file_repository.dart';
import 'webdav_config.dart';

/// Metadata for a remote folder or file on a WebDAV server.
class WebDavRemoteEntry {
  const WebDavRemoteEntry({
    required this.relativePath,
    required this.name,
    this.type,
    this.isDirectory = false,
    this.etag,
    this.lastModified,
    this.contentLength,
  });

  /// Path relative to the profile's `baseUrl`, e.g. `week1/notes.excalidraw`.
  final String relativePath;
  final String name;
  final DocumentType? type;
  final bool isDirectory;
  final String? etag;
  final String? lastModified;
  final int? contentLength;
}

class WebDavFileMeta {
  const WebDavFileMeta({
    this.etag,
    this.lastModified,
    required this.exists,
  });

  final String? etag;
  final String? lastModified;
  final bool exists;
}

class WebDavDownloadResult {
  const WebDavDownloadResult({
    required this.content,
    this.etag,
    this.lastModified,
  });

  final String content;
  final String? etag;
  final String? lastModified;
}

/// Thrown when the remote file's ETag changed on another machine before upload.
class WebDavConflictException implements Exception {
  const WebDavConflictException({
    required this.remotePath,
    required this.expectedEtag,
    required this.actualEtag,
  });

  final String remotePath;
  final String? expectedEtag;
  final String? actualEtag;

  @override
  String toString() =>
      '远端文件「$remotePath」已被其他设备更新（期望 ETag: $expectedEtag，当前远端: $actualEtag）';
}

class WebDavException implements Exception {
  const WebDavException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode != null ? 'WebDAV 错误 ($statusCode)：$message' : message;
}

/// Pure `dart:io` lightweight WebDAV client tailored for Synology NAS & OpenList
/// over Headscale virtual intranet — zero third-party HTTP or XML dependencies.
class WebDavClient {
  const WebDavClient({
    this.connectionTimeout = const Duration(seconds: 6),
  });

  final Duration connectionTimeout;

  static const String _propfindBody = '''<?xml version="1.0" encoding="utf-8"?>
<D:propfind xmlns:D="DAV:">
  <D:prop>
    <D:resourcetype/>
    <D:getetag/>
    <D:getlastmodified/>
    <D:getcontentlength/>
  </D:prop>
</D:propfind>''';

  /// Verifies connectivity and credentials via `PROPFIND` (Depth: 0).
  Future<void> testConnection(WebDavProfile profile) async {
    final uri = _parseBaseUri(profile);
    final client = _createHttpClient(profile);
    try {
      final request = await client.openUrl('PROPFIND', uri);
      _applyAuthHeaders(request, profile);
      request.headers.set('Depth', '0');
      request.headers.set('Content-Type', 'application/xml; charset=utf-8');
      final bodyBytes = utf8.encode(_propfindBody);
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);

      final response = await request.close().timeout(connectionTimeout);
      await response.drain<void>();

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw WebDavException('认证失败，请检查账号或 WebDAV 权限',
            statusCode: response.statusCode);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WebDavException('无法访问目标目录', statusCode: response.statusCode);
      }
    } finally {
      client.close(force: true);
    }
  }

  /// Lists subdirectories and supported Slate / SimpleMindMap files under [subPath].
  Future<List<WebDavRemoteEntry>> listFiles(
    WebDavProfile profile, {
    String subPath = '',
  }) async {
    final cleanSub = _trimSlashes(subPath);
    final uri = resolveDirectoryUri(profile, cleanSub);
    final client = _createHttpClient(profile);
    try {
      final request = await client.openUrl('PROPFIND', uri);
      _applyAuthHeaders(request, profile);
      request.headers.set('Depth', '1');
      request.headers.set('Content-Type', 'application/xml; charset=utf-8');
      final bodyBytes = utf8.encode(_propfindBody);
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);

      final response = await request.close().timeout(connectionTimeout);
      final body = await utf8.decoder.bind(response).join();

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw WebDavException('认证失败，请检查账号密码',
            statusCode: response.statusCode);
      }
      if (response.statusCode != 207 &&
          (response.statusCode < 200 || response.statusCode >= 300)) {
        throw WebDavException('列举远端目录失败', statusCode: response.statusCode);
      }

      return parsePropfindXml(body, basePath: uri.path, subPath: cleanSub);
    } finally {
      client.close(force: true);
    }
  }

  /// Creates a new directory on the WebDAV server via `MKCOL`.
  Future<void> createDirectory(
    WebDavProfile profile,
    String relativeDirPath,
  ) async {
    final cleanPath = _trimSlashes(relativeDirPath);
    if (cleanPath.isEmpty) {
      throw const WebDavException('文件夹名称无效');
    }
    final uri = resolveDirectoryUri(profile, cleanPath);
    final client = _createHttpClient(profile);
    try {
      var response = await _sendMkcol(client, uri, profile);

      // Some WebDAV servers redirect trailing-slash MKCOL paths (301/302/307/308);
      // re-issue with auth header preserved instead of letting HttpClient strip it.
      if (response.statusCode == 301 ||
          response.statusCode == 302 ||
          response.statusCode == 307 ||
          response.statusCode == 308) {
        final loc = response.headers.value(HttpHeaders.locationHeader);
        if (loc != null && loc.isNotEmpty) {
          final redirectUri = uri.resolve(loc);
          response = await _sendMkcol(client, redirectUri, profile);
        }
      }

      if (response.statusCode == 405) {
        throw const WebDavException('文件夹已存在', statusCode: 405);
      }
      if (response.statusCode == 401) {
        if (profile.username.isNotEmpty && profile.password.isEmpty) {
          throw const WebDavException(
            '当前会话尚未输入 WebDAV 密码，请在「设置 → 编辑节点」中重新填写密码',
            statusCode: 401,
          );
        }
        throw const WebDavException('认证失败，请检查账号密码或 WebDAV 写入权限',
            statusCode: 401);
      }
      if (response.statusCode == 403) {
        throw const WebDavException('无权创建远端文件夹，请检查目录写入权限',
            statusCode: 403);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WebDavException('创建远端文件夹失败', statusCode: response.statusCode);
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _sendMkcol(
    HttpClient client,
    Uri uri,
    WebDavProfile profile,
  ) async {
    final request = await client.openUrl('MKCOL', uri);
    request.followRedirects = false;
    _applyAuthHeaders(request, profile);
    request.contentLength = 0;
    final response = await request.close().timeout(connectionTimeout);
    await response.drain<void>();
    return response;
  }

  /// Checks remote file existence and current ETag / Last-Modified via `HEAD`.
  Future<WebDavFileMeta> headFile(
    WebDavProfile profile,
    String relativePath,
  ) async {
    final uri = resolveRemoteUri(profile, relativePath);
    final client = _createHttpClient(profile);
    try {
      var response = await _sendHead(client, uri, profile);

      if (_isRedirect(response.statusCode)) {
        final loc = response.headers.value(HttpHeaders.locationHeader);
        if (loc != null && loc.isNotEmpty) {
          response = await _sendHead(client, uri.resolve(loc), profile);
        }
      }

      if (response.statusCode == 404) {
        return const WebDavFileMeta(exists: false);
      }
      if (response.statusCode == 401) {
        if (profile.username.isNotEmpty && profile.password.isEmpty) {
          throw const WebDavException(
            '当前会话尚未输入 WebDAV 密码，请在「设置 → 编辑节点」中重新填写密码',
            statusCode: 401,
          );
        }
        throw const WebDavException('认证失败，请检查账号密码', statusCode: 401);
      }
      if (response.statusCode == 403) {
        throw const WebDavException('无权访问远端文件，请检查 WebDAV 权限',
            statusCode: 403);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WebDavException('查询远端文件状态失败', statusCode: response.statusCode);
      }

      return WebDavFileMeta(
        exists: true,
        etag: _normalizeEtag(response.headers.value('etag')),
        lastModified: response.headers.value('last-modified'),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _sendHead(
    HttpClient client,
    Uri uri,
    WebDavProfile profile,
  ) async {
    final request =
        await client.openUrl('HEAD', uri).timeout(connectionTimeout);
    request.followRedirects = false;
    _applyAuthHeaders(request, profile);
    return request.close().timeout(connectionTimeout);
  }

  /// Downloads UTF-8 file content along with its current ETag and Last-Modified.
  Future<WebDavDownloadResult> downloadFile(
    WebDavProfile profile,
    String relativePath,
  ) async {
    final uri = resolveRemoteUri(profile, relativePath);
    final client = _createHttpClient(profile);
    try {
      final request = await client.getUrl(uri).timeout(connectionTimeout);
      _applyAuthHeaders(request, profile);
      final response = await request.close().timeout(connectionTimeout);
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(connectionTimeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WebDavException('下载远端文件失败', statusCode: response.statusCode);
      }

      return WebDavDownloadResult(
        content: body,
        etag: _normalizeEtag(response.headers.value('etag')),
        lastModified: response.headers.value('last-modified'),
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Uploads UTF-8 content via `PUT`, verifying [expectedEtag] first unless [forceOverwrite] is true.
  /// Returns the updated ETag from the server.
  Future<String?> uploadFile(
    WebDavProfile profile,
    String relativePath,
    String content, {
    String? expectedEtag,
    bool forceOverwrite = false,
  }) async {
    if (!forceOverwrite && expectedEtag != null && expectedEtag.isNotEmpty) {
      final meta = await headFile(profile, relativePath);
      if (meta.exists &&
          meta.etag != null &&
          meta.etag!.isNotEmpty &&
          meta.etag != _normalizeEtag(expectedEtag)) {
        throw WebDavConflictException(
          remotePath: relativePath,
          expectedEtag: _normalizeEtag(expectedEtag),
          actualEtag: meta.etag,
        );
      }
    }

    final uri = resolveRemoteUri(profile, relativePath);
    final bytes = utf8.encode(content);
    final client = _createHttpClient(profile);
    try {
      var response = await _sendPut(client, uri, profile, bytes);

      if (_isRedirect(response.statusCode)) {
        final loc = response.headers.value(HttpHeaders.locationHeader);
        if (loc != null && loc.isNotEmpty) {
          response = await _sendPut(client, uri.resolve(loc), profile, bytes);
        }
      }

      if (response.statusCode == 412) {
        throw WebDavConflictException(
          remotePath: relativePath,
          expectedEtag: expectedEtag,
          actualEtag: null,
        );
      }
      if (response.statusCode == 401) {
        if (profile.username.isNotEmpty && profile.password.isEmpty) {
          throw const WebDavException(
            '当前会话尚未输入 WebDAV 密码，请在「设置 → 编辑节点」中重新填写密码',
            statusCode: 401,
          );
        }
        throw const WebDavException('认证失败，请检查账号密码或 WebDAV 写入权限',
            statusCode: 401);
      }
      if (response.statusCode == 403) {
        throw const WebDavException('无权写入远端文件，请检查目录写入权限',
            statusCode: 403);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WebDavException('上传远端文件失败', statusCode: response.statusCode);
      }

      final returnedEtag = _normalizeEtag(response.headers.value('etag'));
      if (returnedEtag != null && returnedEtag.isNotEmpty) {
        return returnedEtag;
      }
      // Some WebDAV servers omit ETag in 204 PUT responses; fetch via HEAD.
      try {
        final meta = await headFile(profile, relativePath);
        return meta.etag;
      } catch (_) {
        return null;
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _sendPut(
    HttpClient client,
    Uri uri,
    WebDavProfile profile,
    List<int> bytes,
  ) async {
    final request = await client.putUrl(uri).timeout(connectionTimeout);
    request.followRedirects = false;
    _applyAuthHeaders(request, profile);
    request.headers.set('Content-Type', 'application/json; charset=utf-8');
    request.contentLength = bytes.length;
    request.add(bytes);

    final response = await request.close().timeout(connectionTimeout);
    await response.drain<void>().timeout(connectionTimeout);
    return response;
  }

  /// Deletes a remote file on the WebDAV server via `DELETE`.
  Future<void> deleteFile(
    WebDavProfile profile,
    String relativePath,
  ) async {
    final cleanPath = _trimSlashes(relativePath);
    if (cleanPath.isEmpty) {
      throw const WebDavException('文件路径无效');
    }
    final uri = resolveRemoteUri(profile, cleanPath);
    final client = _createHttpClient(profile);
    try {
      var response = await _sendDelete(client, uri, profile);

      if (_isRedirect(response.statusCode)) {
        final loc = response.headers.value(HttpHeaders.locationHeader);
        if (loc != null && loc.isNotEmpty) {
          response = await _sendDelete(client, uri.resolve(loc), profile);
        }
      }

      if (response.statusCode == 404) {
        return;
      }
      if (response.statusCode == 401) {
        if (profile.username.isNotEmpty && profile.password.isEmpty) {
          throw const WebDavException(
            '当前会话尚未输入 WebDAV 密码，请在「设置 → 编辑节点」中重新填写密码',
            statusCode: 401,
          );
        }
        throw const WebDavException('认证失败，请检查账号密码或 WebDAV 删除权限',
            statusCode: 401);
      }
      if (response.statusCode == 403) {
        throw const WebDavException('无权删除远端文件，请检查目录写入权限',
            statusCode: 403);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WebDavException('删除远端文件失败', statusCode: response.statusCode);
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _sendDelete(
    HttpClient client,
    Uri uri,
    WebDavProfile profile,
  ) async {
    final request =
        await client.openUrl('DELETE', uri).timeout(connectionTimeout);
    request.followRedirects = false;
    _applyAuthHeaders(request, profile);
    final response = await request.close().timeout(connectionTimeout);
    await response.drain<void>().timeout(connectionTimeout);
    return response;
  }

  /// Renames/moves a remote file or directory on the WebDAV server via `MOVE`.
  Future<void> move(
    WebDavProfile profile,
    String oldRelativePath,
    String newRelativePath, {
    bool isDirectory = false,
  }) async {
    final cleanOld = _trimSlashes(oldRelativePath);
    final cleanNew = _trimSlashes(newRelativePath);
    final kind = isDirectory ? '文件夹' : '文件';
    if (cleanOld.isEmpty || cleanNew.isEmpty) {
      throw WebDavException('$kind路径无效');
    }
    if (cleanOld == cleanNew) return;

    final sourceUri = isDirectory
        ? resolveDirectoryUri(profile, cleanOld)
        : resolveRemoteUri(profile, cleanOld);
    final destUri = isDirectory
        ? resolveDirectoryUri(profile, cleanNew)
        : resolveRemoteUri(profile, cleanNew);

    final client = _createHttpClient(profile);
    try {
      var response = await _sendMove(client, sourceUri, destUri, profile);

      if (_isRedirect(response.statusCode)) {
        final loc = response.headers.value(HttpHeaders.locationHeader);
        if (loc != null && loc.isNotEmpty) {
          response = await _sendMove(
            client,
            sourceUri.resolve(loc),
            destUri,
            profile,
          );
        }
      }

      if (response.statusCode == 412) {
        throw WebDavException('目标$kind已存在', statusCode: 412);
      }
      if (response.statusCode == 404) {
        throw WebDavException('原远端$kind不存在', statusCode: 404);
      }
      if (response.statusCode == 401) {
        if (profile.username.isNotEmpty && profile.password.isEmpty) {
          throw const WebDavException(
            '当前会话尚未输入 WebDAV 密码，请在「设置 → 编辑节点」中重新填写密码',
            statusCode: 401,
          );
        }
        throw const WebDavException(
          '认证失败，请检查账号密码或 WebDAV 写入权限',
          statusCode: 401,
        );
      }
      if (response.statusCode == 403) {
        throw WebDavException(
          '无权重命名远端$kind，请检查目录写入权限',
          statusCode: 403,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw WebDavException('重命名远端$kind失败', statusCode: response.statusCode);
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _sendMove(
    HttpClient client,
    Uri sourceUri,
    Uri destinationUri,
    WebDavProfile profile,
  ) async {
    final request =
        await client.openUrl('MOVE', sourceUri).timeout(connectionTimeout);
    request.followRedirects = false;
    _applyAuthHeaders(request, profile);
    request.headers.set('Destination', destinationUri.toString());
    request.headers.set('Overwrite', 'F');
    request.contentLength = 0;
    final response = await request.close().timeout(connectionTimeout);
    await response.drain<void>().timeout(connectionTimeout);
    return response;
  }

  static bool _isRedirect(int statusCode) {
    return statusCode == 301 ||
        statusCode == 302 ||
        statusCode == 307 ||
        statusCode == 308;
  }

  /// Resolves a relative file name/path against [profile.normalizedBaseUrl] with proper URI encoding.
  static Uri resolveRemoteUri(WebDavProfile profile, String relativePath) {
    final base = _parseBaseUri(profile);
    final cleanRel = relativePath.startsWith('/')
        ? relativePath.substring(1)
        : relativePath;
    final segments = <String>[
      ...base.pathSegments.where((s) => s.isNotEmpty),
      ...cleanRel.split('/').where((s) => s.isNotEmpty),
    ];
    return base.replace(pathSegments: segments);
  }

  /// Resolves a directory URI with a guaranteed trailing slash and single-pass UTF-8 encoding.
  /// Avoids `uri.replace(path: '${uri.path}/')`, which double-encodes percent sequences.
  static Uri resolveDirectoryUri(WebDavProfile profile, [String subPath = '']) {
    final base = _parseBaseUri(profile);
    final cleanSub = _trimSlashes(subPath);
    final segments = <String>[
      ...base.pathSegments.where((s) => s.isNotEmpty),
      if (cleanSub.isNotEmpty)
        ...cleanSub.split('/').where((s) => s.isNotEmpty),
      '',
    ];
    return base.replace(pathSegments: segments);
  }

  /// Parses WebDAV `207 Multi-Status` XML responses from Synology NAS / OpenList / Nginx.
  static List<WebDavRemoteEntry> parsePropfindXml(
    String xml, {
    required String basePath,
    String subPath = '',
  }) {
    final entries = <WebDavRemoteEntry>[];
    final normalizedBase = _normalizeDirPath(_decodeHrefPath(basePath));
    final prefix = _trimSlashes(subPath);

    final responseRegex = RegExp(
      r'<(?:\w+:)?response\b[^>]*>([\s\S]*?)</(?:\w+:)?response>',
      caseSensitive: false,
    );

    for (final match in responseRegex.allMatches(xml)) {
      final block = match.group(1) ?? '';
      final rawHref = _extractXmlTag(block, 'href');
      if (rawHref == null || rawHref.isEmpty) continue;

      final decodedPath = _decodeHrefPath(rawHref);
      if (_normalizeDirPath(decodedPath) == normalizedBase) continue;

      final itemName =
          decodedPath.split('/').where((s) => s.isNotEmpty).lastOrNull;
      if (itemName == null ||
          itemName.isEmpty ||
          itemName.startsWith('.') ||
          itemName.endsWith('.tmp')) {
        continue;
      }

      final relPath = prefix.isEmpty ? itemName : '$prefix/$itemName';
      final isDir = RegExp(r'<(?:\w+:)?collection\b', caseSensitive: false)
          .hasMatch(block);

      if (isDir) {
        entries.add(
          WebDavRemoteEntry(
            relativePath: relPath,
            name: itemName,
            isDirectory: true,
            lastModified: _extractXmlTag(block, 'getlastmodified'),
          ),
        );
        continue;
      }

      final lower = itemName.toLowerCase();
      DocumentType? type;
      if (lower.endsWith('.excalidraw') || lower.endsWith('.markdraw')) {
        type = DocumentType.whiteboard;
      } else if (lower.endsWith('.slate.mm.json') ||
          lower.endsWith('.smm') ||
          lower.endsWith('.json')) {
        type = DocumentType.mindmap;
      }
      if (type == null) continue;

      final etag = _normalizeEtag(_extractXmlTag(block, 'getetag'));
      final lastMod = _extractXmlTag(block, 'getlastmodified');
      final lenStr = _extractXmlTag(block, 'getcontentlength');

      entries.add(
        WebDavRemoteEntry(
          relativePath: relPath,
          name: LocalFileRepository.stripKnownExtension(itemName),
          type: type,
          etag: etag,
          lastModified: lastMod,
          contentLength: lenStr != null ? int.tryParse(lenStr.trim()) : null,
        ),
      );
    }

    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  static Uri _parseBaseUri(WebDavProfile profile) {
    final uri = Uri.tryParse(profile.normalizedBaseUrl);
    if (uri == null ||
        (!uri.isScheme('http') && !uri.isScheme('https')) ||
        uri.host.isEmpty) {
      throw const WebDavException('无效的 WebDAV 地址，请以 http:// 或 https:// 开头');
    }
    return uri;
  }

  HttpClient _createHttpClient(WebDavProfile profile) {
    final client = HttpClient()..connectionTimeout = connectionTimeout;
    if (profile.allowSelfSignedCert) {
      client.badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
    }
    return client;
  }

  void _applyAuthHeaders(HttpClientRequest request, WebDavProfile profile) {
    if (profile.username.isNotEmpty || profile.password.isNotEmpty) {
      final token = base64Encode(
        utf8.encode('${profile.username}:${profile.password}'),
      );
      request.headers.set(HttpHeaders.authorizationHeader, 'Basic $token');
    }
  }

  static String? _extractXmlTag(String xmlBlock, String localName) {
    final regex = RegExp(
      r'<(?:\w+:)?' + localName + r'\b[^>]*>([\s\S]*?)</(?:\w+:)?' + localName + r'>',
      caseSensitive: false,
    );
    final raw = regex.firstMatch(xmlBlock)?.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static String _decodeHrefPath(String href) {
    final uri = Uri.tryParse(href);
    final path = uri != null ? uri.path : href;
    try {
      return Uri.decodeComponent(path);
    } catch (_) {
      return path;
    }
  }

  static String _normalizeDirPath(String path) {
    var normalized = path.trim().replaceAll(RegExp(r'/+'), '/');
    if (normalized.isEmpty) return '/';
    if (!normalized.startsWith('/')) {
      normalized = '/$normalized';
    }
    return normalized.endsWith('/') ? normalized : '$normalized/';
  }

  static String _trimSlashes(String path) {
    var cleaned = path.trim();
    while (cleaned.startsWith('/')) {
      cleaned = cleaned.substring(1);
    }
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  static String? _normalizeEtag(String? raw) {
    if (raw == null) return null;
    var cleaned = raw.trim();
    if (cleaned.startsWith('W/')) {
      cleaned = cleaned.substring(2).trim();
    }
    if (cleaned.startsWith('"') &&
        cleaned.endsWith('"') &&
        cleaned.length >= 2) {
      cleaned = cleaned.substring(1, cleaned.length - 1);
    }
    return cleaned.isEmpty ? null : cleaned;
  }
}

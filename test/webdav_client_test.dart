import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:slate/core/models/document_type.dart';
import 'package:slate/data/remote/remote_cache_store.dart';
import 'package:slate/data/remote/webdav_client.dart';
import 'package:slate/data/remote/webdav_config.dart';
import 'package:slate/features/workspace/workspace_controller.dart';

void main() {
  group('WebDavClient.parsePropfindXml', () {
    test('parses Synology-style DAV multistatus XML with UTF-8 filenames', () {
      const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/slate/</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype><D:collection/></D:resourcetype>
      </D:prop>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/slate/%E7%AC%AC1%E8%AF%BE.excalidraw</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype/>
        <D:getetag>"abc-123"</D:getetag>
        <D:getcontentlength>1024</D:getcontentlength>
      </D:prop>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/slate/chapter2.slate.mm.json</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype/>
        <D:getetag>W/"etag-456"</D:getetag>
      </D:prop>
    </D:propstat>
  </D:response>
  <D:response>
    <D:href>/slate/notes.txt</D:href>
    <D:propstat>
      <D:prop><D:resourcetype/></D:prop>
    </D:propstat>
  </D:response>
</D:multistatus>''';

      final entries = WebDavClient.parsePropfindXml(xml, basePath: '/slate/');
      expect(entries.length, 2);

      final mindmap = entries.firstWhere((e) => e.type == DocumentType.mindmap);
      expect(mindmap.relativePath, 'chapter2.slate.mm.json');
      expect(mindmap.name, 'chapter2');
      expect(mindmap.etag, 'etag-456');

      final board = entries.firstWhere((e) => e.type == DocumentType.whiteboard);
      expect(board.relativePath, '第1课.excalidraw');
      expect(board.name, '第1课');
      expect(board.etag, 'abc-123');
      expect(board.contentLength, 1024);
    });

    test('resolves remote URI with proper segment encoding', () {
      const profile = WebDavProfile(
        id: 'nas',
        name: 'Synology',
        baseUrl: 'https://nas.example.local:5006/slate',
      );
      final uri = WebDavClient.resolveRemoteUri(profile, '第1课.excalidraw');
      expect(uri.scheme, 'https');
      expect(uri.port, 5006);
      expect(uri.pathSegments, <String>['slate', '第1课.excalidraw']);
    });

    test(
        'resolveDirectoryUri appends trailing slash without double-encoding UTF-8',
        () {
      const profile = WebDavProfile(
        id: 'nas',
        name: 'Synology',
        baseUrl: 'https://nas.example.local:5006/slate',
      );
      final uri = WebDavClient.resolveDirectoryUri(profile, '第一单元');
      expect(uri.path, '/slate/%E7%AC%AC%E4%B8%80%E5%8D%95%E5%85%83/');
      expect(uri.path.contains('%25'), isFalse);
    });

    test('skips self directory in PROPFIND when basePath is percent-encoded',
        () {
      const xml = '''<?xml version="1.0" encoding="utf-8"?>
<D:multistatus xmlns:D="DAV:">
  <D:response>
    <D:href>/slate/%E7%AC%AC%E4%B8%80%E5%8D%95%E5%85%83/</D:href>
    <D:propstat>
      <D:prop>
        <D:resourcetype><D:collection/></D:resourcetype>
      </D:prop>
    </D:propstat>
  </D:response>
</D:multistatus>''';

      final entries = WebDavClient.parsePropfindXml(
        xml,
        basePath: '/slate/%E7%AC%AC%E4%B8%80%E5%8D%95%E5%85%83/',
        subPath: '第一单元',
      );
      expect(entries, isEmpty);
    });
  });

  group('RemoteCacheStore', () {
    test('persists cached content, baseEtag, and pendingSync atomically',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('slate_cache_test');
      addTearDown(() => tempDir.delete(recursive: true));

      final store = RemoteCacheStore(overrideRootDir: tempDir);
      await store.write(
        profileId: 'nas_1',
        relativePath: '第1课.excalidraw',
        content: '{"type":"excalidraw"}',
        baseEtag: 'etag-v1',
        pendingSync: true,
      );

      final cached = await store.read('nas_1', '第1课.excalidraw');
      expect(cached, isNotNull);
      expect(cached!.content, '{"type":"excalidraw"}');
      expect(cached.baseEtag, 'etag-v1');
      expect(cached.pendingSync, isTrue);

      await store.delete('nas_1', '第1课.excalidraw');
      expect(await store.read('nas_1', '第1课.excalidraw'), isNull);
    });

    test('renames single cached file and folder prefix entries', () async {
      final tempDir =
          await Directory.systemTemp.createTemp('slate_cache_rename_test');
      addTearDown(() => tempDir.delete(recursive: true));

      final store = RemoteCacheStore(overrideRootDir: tempDir);
      await store.write(
        profileId: 'nas_1',
        relativePath: '第一章/笔记.excalidraw',
        content: '{"v":1}',
        baseEtag: 'etag-1',
        pendingSync: false,
      );

      await store.rename('nas_1', '第一章/笔记.excalidraw', '第一章/讲义.excalidraw');
      expect(await store.read('nas_1', '第一章/笔记.excalidraw'), isNull);
      final renamed = await store.read('nas_1', '第一章/讲义.excalidraw');
      expect(renamed?.content, '{"v":1}');

      await store.renamePrefix('nas_1', '第一章', '第一单元');
      expect(await store.read('nas_1', '第一章/讲义.excalidraw'), isNull);
      final moved = await store.read('nas_1', '第一单元/讲义.excalidraw');
      expect(moved?.content, '{"v":1}');
      expect(moved?.baseEtag, 'etag-1');
    });
  });

  group('WebDavClient HTTP operations', () {
    test(
        'uploadFile verifies HEAD without Content-Length request header, follows PUT redirect with auth, and deleteFile removes remote file',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final methods = <String>[];
      String? headRequestContentLength;
      String? redirectedPutAuth;
      String storedBody = '{"v":1}';
      String currentEtag = '"etag-1"';

      server.listen((req) async {
        methods.add('${req.method} ${req.uri.path}');
        if (req.method == 'HEAD') {
          headRequestContentLength =
              req.headers.value(HttpHeaders.contentLengthHeader);
          req.response.statusCode = 200;
          req.response.headers.set('etag', currentEtag);
          req.response.headers.contentLength = utf8.encode(storedBody).length;
          await req.response.close();
        } else if (req.method == 'PUT' && req.uri.path == '/slate/map.slate.mm.json') {
          await req.drain<void>();
          req.response.statusCode = 307;
          req.response.headers
              .set(HttpHeaders.locationHeader, '/slate/final/map.slate.mm.json');
          await req.response.close();
        } else if (req.method == 'PUT' &&
            req.uri.path == '/slate/final/map.slate.mm.json') {
          redirectedPutAuth =
              req.headers.value(HttpHeaders.authorizationHeader);
          storedBody = await utf8.decoder.bind(req).join();
          currentEtag = '"etag-2"';
          req.response.statusCode = 204;
          req.response.headers.set('etag', currentEtag);
          await req.response.close();
        } else if (req.method == 'DELETE') {
          req.response.statusCode = 204;
          await req.response.close();
        } else {
          req.response.statusCode = 404;
          await req.response.close();
        }
      });

      final profile = WebDavProfile(
        id: 'nas_http',
        name: 'NAS',
        baseUrl: 'http://127.0.0.1:${server.port}/slate',
        username: 'teacher',
        password: 'secret',
      );
      const client = WebDavClient(connectionTimeout: Duration(seconds: 3));

      final updatedEtag = await client.uploadFile(
        profile,
        'map.slate.mm.json',
        '{"v":2}',
        expectedEtag: 'etag-1',
      );
      expect(updatedEtag, 'etag-2');
      expect(headRequestContentLength, isNull);
      expect(redirectedPutAuth, startsWith('Basic '));
      expect(storedBody, '{"v":2}');

      await client.deleteFile(profile, 'map.slate.mm.json');
      expect(methods.last, 'DELETE /slate/map.slate.mm.json');
    });

    test('WorkspaceController deletes local and remote files and closes open tabs',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('slate_del_test');
      addTearDown(() => tempDir.delete(recursive: true));

      final localFile = File('${tempDir.path}${Platform.pathSeparator}demo.excalidraw');
      await localFile.writeAsString('{"type":"excalidraw"}');

      final controller = WorkspaceController(
        remoteCacheStore: RemoteCacheStore(overrideRootDir: tempDir),
        enableAutoSaveTimer: false,
        loadPersistedState: false,
      );
      addTearDown(controller.dispose);

      await controller.openFileAtPath(localFile.path);
      expect(controller.activeTab?.filePath, localFile.path);

      final msg = await controller.deleteLocalFile(localFile.path);
      expect(msg, contains('demo'));
      expect(await localFile.exists(), isFalse);
      expect(controller.tabs.any((t) => t.filePath == localFile.path), isFalse);
    });

    test('WebDavClient.move sends MOVE with Destination and Overwrite: F',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      final recorded = <({String method, String path, String? dest, String? overwrite})>[];

      server.listen((req) async {
        recorded.add((
          method: req.method,
          path: req.uri.path,
          dest: req.headers.value('destination'),
          overwrite: req.headers.value('overwrite'),
        ));
        await req.drain<void>();
        if (req.uri.path.contains('exists')) {
          req.response.statusCode = 412;
        } else {
          req.response.statusCode = 201;
        }
        await req.response.close();
      });

      final profile = WebDavProfile(
        id: 'nas_move',
        name: 'NAS',
        baseUrl: 'http://127.0.0.1:${server.port}/slate',
        username: 'teacher',
        password: 'secret',
      );
      const client = WebDavClient(connectionTimeout: Duration(seconds: 3));

      await client.move(
        profile,
        '第一章/旧文件.excalidraw',
        '第一章/新文件.excalidraw',
        isDirectory: false,
      );
      expect(recorded.last.method, 'MOVE');
      expect(recorded.last.overwrite, 'F');
      expect(
        recorded.last.dest,
        'http://127.0.0.1:${server.port}/slate/%E7%AC%AC%E4%B8%80%E7%AB%A0/%E6%96%B0%E6%96%87%E4%BB%B6.excalidraw',
      );

      await client.move(
        profile,
        '第一章',
        '第一单元',
        isDirectory: true,
      );
      expect(recorded.last.method, 'MOVE');
      expect(recorded.last.path, '/slate/%E7%AC%AC%E4%B8%80%E7%AB%A0/');
      expect(
        recorded.last.dest,
        'http://127.0.0.1:${server.port}/slate/%E7%AC%AC%E4%B8%80%E5%8D%95%E5%85%83/',
      );

      await expectLater(
        client.move(profile, 'exists.excalidraw', 'other.excalidraw'),
        throwsA(
          isA<WebDavException>().having((e) => e.statusCode, 'statusCode', 412),
        ),
      );
    });
  });
}

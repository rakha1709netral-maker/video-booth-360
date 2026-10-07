import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/services/drive_service.dart';
import 'package:videobooth/services/google_auth.dart';

class Credentials implements DriveCredentials {
  @override
  String? email = 'operator@example.test';
  int refreshes = 0;
  @override
  Future<String> token({String? invalidToken}) async {
    if (invalidToken != null) refreshes++;
    return refreshes == 0 ? 'old-token' : 'new-token';
  }
}

void main() {
  late Directory root;
  late BoothStore store;
  late Credentials credentials;
  final bytes = List<int>.generate(1024, (i) => i % 256);
  Json metadata({String? checksum}) => {
    'id': 'fixed-id',
    'size': '${bytes.length}',
    'md5Checksum': checksum ?? md5.convert(bytes).toString(),
    'webViewLink':
        'https://drive.google.com/file/d/fixed-id/view?resourcekey=test',
  };
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('booth-drive-test-');
    store = await BoothStore.open(
      directory: root,
      factory: databaseFactoryFfiNoIsolate,
    );
    credentials = Credentials();
    await store.saveEvent(
      BoothEvent(
        id: 'e',
        name: 'Event',
        createdAt: DateTime.now(),
        recipe: RenderRecipe.preset(0),
        folderId: 'event-folder',
        folderUrl: 'https://drive.google.com/event',
        driveEmail: credentials.email,
      ),
    );
    await store.file('output.mp4').writeAsBytes(bytes);
    await store.addJob(
      CaptureJob({
        'id': 'j',
        'eventId': 'e',
        'eventName': 'Event',
        'code': 'TEST01',
        'createdAt': DateTime.now().toIso8601String(),
        'sourcePath': 'source.mp4',
        'outputPath': 'output.mp4',
        'recipe': RenderRecipe.preset(0).toJson(),
        'state': 'uploading',
        'folderId': 'session-folder',
        'folderUrl': 'https://drive.google.com/session',
        'driveFileId': 'fixed-id',
      }),
    );
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  test('expired authorization retries once with refreshed token', () async {
    var calls = 0;
    final drive = DriveService(
      credentials,
      client: MockClient((request) async {
        calls++;
        return request.headers['Authorization'] == 'Bearer old-token'
            ? http.Response('{}', 401)
            : http.Response('{"ids":["new-id"]}', 200);
      }),
    );
    expect(await drive.generateId(), 'new-id');
    expect(calls, 2);
    expect(credentials.refreshes, 1);
  });

  test(
    'resume uses server acknowledged byte range and preserves complete URL',
    () async {
      await store.updateJob('j', {
        'uploadUri': 'https://www.googleapis.com/upload/session',
      });
      var completed = false;
      var bodyUploads = 0;
      final drive = DriveService(
        credentials,
        client: MockClient((request) async {
          if (request.method == 'GET') {
            return completed
                ? http.Response(jsonEncode(metadata()), 200)
                : http.Response('{}', 404);
          }
          if (request.headers['Content-Range'] == 'bytes */1024') {
            return http.Response('', 308, headers: {'range': 'bytes=0-511'});
          }
          expect(request.headers['Content-Range'], 'bytes 512-1023/1024');
          expect(request.bodyBytes, bytes.sublist(512));
          bodyUploads++;
          completed = true;
          return http.Response(jsonEncode(metadata()), 200);
        }),
      );
      await drive.upload(store, 'j', (_) {});
      expect(bodyUploads, 1);
      expect(store.job('j').state, JobState.complete);
      expect(store.job('j').driveUrl, endsWith('?resourcekey=test'));
      expect(store.job('j').uploadUri, isNull);
    },
  );

  test('a completed upload after lost response is verified without creating a duplicate', () async {
    final drive = DriveService(
      credentials,
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, endsWith('/fixed-id'));
        return http.Response(jsonEncode(metadata()), 200);
      }),
    );
    await drive.upload(store, 'j', (_) {});
    expect(store.job('j').state, JobState.complete);
    expect(store.job('j').driveFileId, 'fixed-id');
  });

  test('wrong checksum never enables video QR', () async {
    final drive = DriveService(
      credentials,
      client: MockClient(
        (_) async =>
            http.Response(jsonEncode(metadata(checksum: 'wrong')), 200),
      ),
    );
    await expectLater(
      drive.upload(store, 'j', (_) {}),
      throwsA(isA<DriveFailure>()),
    );
    expect(store.job('j').driveUrl, isNull);
    expect(store.job('j').state, isNot(JobState.complete));
  });

  test('expired resumable session restarts with original file ID', () async {
    await store.updateJob('j', {
      'uploadUri': 'https://www.googleapis.com/upload/expired',
    });
    var completed = false;
    final drive = DriveService(
      credentials,
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return completed
              ? http.Response(jsonEncode(metadata()), 200)
              : http.Response('{}', 404);
        }
        if (request.url.path.endsWith('/expired')) {
          return http.Response('{}', 410);
        }
        if (request.method == 'POST') {
          expect((jsonDecode(request.body) as Json)['id'], 'fixed-id');
          return http.Response(
            '',
            200,
            headers: {'location': 'https://www.googleapis.com/upload/new'},
          );
        }
        expect(request.bodyBytes, bytes);
        completed = true;
        return http.Response(jsonEncode(metadata()), 201);
      }),
    );
    await drive.upload(store, 'j', (_) {});
    expect(store.job('j').state, JobState.complete);
  });

  test(
    'switching Google accounts does not upload event to the wrong account',
    () async {
      credentials.email = 'other@example.test';
      final drive = DriveService(
        credentials,
        client: MockClient((_) async => fail('No request should be sent.')),
      );
      await expectLater(
        drive.upload(store, 'j', (_) {}),
        throwsA(isA<DriveFailure>()),
      );
    },
  );

  test('resumable range parser rejects malformed acknowledgements', () {
    expect(DriveService.acknowledgedBytes(null), 0);
    expect(DriveService.acknowledgedBytes('bytes=0-262143'), 262144);
    expect(
      () => DriveService.acknowledgedBytes('bytes=20-30'),
      throwsA(isA<DriveFailure>()),
    );
  });

  test('parallel preparation creates only one event folder', () async {
    await store.saveEvent(
      BoothEvent(
        id: 'new',
        name: 'Concurrent',
        createdAt: DateTime.now(),
        recipe: RenderRecipe.preset(0),
      ),
    );
    var generated = 0, created = 0;
    var public = false;
    final drive = DriveService(
      credentials,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/generateIds')) {
          generated++;
          return http.Response('{"ids":["folder-new"]}', 200);
        }
        if (request.method == 'POST' && request.url.path.endsWith('/files')) {
          created++;
          return http.Response('{"id":"folder-new"}', 200);
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/permissions')) {
          public = true;
          return http.Response('{}', 200);
        }
        return created == 0
            ? http.Response('{}', 404)
            : http.Response(
                jsonEncode({
                  'id': 'folder-new',
                  'mimeType': 'application/vnd.google-apps.folder',
                  'webViewLink':
                      'https://drive.google.com/drive/folders/folder-new',
                  'permissions': public
                      ? [
                          {'type': 'anyone', 'role': 'reader'},
                        ]
                      : [],
                }),
                200,
              );
      }),
    );
    await Future.wait([
      drive.prepareEvent(store, 'new'),
      drive.prepareEvent(store, 'new'),
    ]);
    expect(generated, 1);
    expect(created, 1);
    expect(store.event('new').driveReady, true);
  });

  test('both Google rate limit reasons are retryable', () {
    final drive = DriveService(credentials);
    for (final reason in ['rateLimitExceeded', 'userRateLimitExceeded']) {
      expect(
        () => drive.decode(
          http.Response(
            jsonEncode({
              'error': {'message': reason},
            }),
            403,
          ),
        ),
        throwsA(
          isA<DriveFailure>().having((e) => e.retryable, 'retryable', true),
        ),
      );
    }
    drive.client.close();
  });
}

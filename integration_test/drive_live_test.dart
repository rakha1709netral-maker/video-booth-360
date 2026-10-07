import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/services/drive_service.dart';
import 'package:videobooth/services/google_auth.dart';

// Drops one successful server acknowledgement, as if the connection vanished.
// The next upload must query the saved resumable session rather than duplicate it.
class InterruptingClient extends http.BaseClient {
  final delegate = http.Client();
  bool interrupt = true;
  bool interrupted = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await delegate.send(request);
    final range =
        request.headers['Content-Range'] ??
        request.headers['content-range'] ??
        '';
    if (interrupt &&
        !interrupted &&
        request.method == 'PUT' &&
        range.startsWith('bytes 0-') &&
        response.statusCode == 308) {
      interrupted = true;
      await response.stream.drain<void>();
      throw const SocketException('Simulated lost upload acknowledgement');
    }
    return response;
  }

  @override
  void close() {
    delegate.close();
    super.close();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Google sign-in public folder resumable upload and guest download',
    (tester) async {
      final support = await getApplicationSupportDirectory();
      final store = await BoothStore.open(
        directory: Directory(
          '${support.path}/drive-live-${DateTime.now().millisecondsSinceEpoch}',
        ),
      );
      final auth = GoogleAuth();
      final client = InterruptingClient();
      final drive = DriveService(auth, client: client);
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Uji Google Drive\n\nPilih akun operator dan izinkan akses Google. Setelah itu aplikasi menguji upload otomatis.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final fixture = await const MethodChannel(
          'id.booth360/diagnostic_media',
        ).invokeMethod<String>('generateUploadFixture');
        expect(fixture, endsWith('synthetic-test-upload.mp4'));
        await auth.initialize();
        if (auth.email == null) await auth.connect();
        // Interactive authorization is permitted only during this explicitly launched test.
        try {
          await auth.token();
        } on DriveAuthRequired {
          await auth.connect();
        }
        expect(auth.email, isNotNull);
        debugPrint('LIVE_AUTH_OK');
        final id = const Uuid().v4();
        final now = DateTime.now();
        final event = BoothEvent(
          id: id,
          name: 'Uji Drive Video Booth ${now.day}-${now.month}-${now.year}',
          createdAt: now,
          recipe: RenderRecipe.preset(0),
        );
        await store.saveEvent(event);
        await drive.prepareEvent(store, id);
        await drive.prepareSlots(store, id, count: 1);
        expect(store.event(id).driveReady, true);
        debugPrint('LIVE_FOLDER ${store.event(id).folderUrl}');
        await store.importFile(fixture!, 'output.mp4');
        final file = store.file('output.mp4');
        expect(await file.length(), greaterThan(DriveService.chunkSize));
        final jobId = const Uuid().v4();
        await store.addJob(
          CaptureJob({
            'id': jobId,
            'eventId': id,
            'eventName': event.name,
            'code': 'UJI-${id.substring(0, 6)}',
            'createdAt': now.toIso8601String(),
            'sourcePath': 'output.mp4',
            'outputPath': 'output.mp4',
            'recipe': event.recipe.toJson(),
            'state': JobState.ready.name,
          }),
        );
        await expectLater(
          drive.upload(store, jobId, (_) {}),
          throwsA(isA<SocketException>()),
        );
        expect(client.interrupted, true);
        expect(store.job(jobId).uploadUri, isNotNull);
        final stableId = store.job(jobId).driveFileId;
        debugPrint('LIVE_RESUME_CHECKPOINT_OK');
        client.interrupt = false;
        await drive.upload(store, jobId, (_) {});
        expect(store.job(jobId).state, JobState.complete);
        expect(store.job(jobId).driveFileId, stableId);
        await drive.upload(store, jobId, (_) {});
        expect(store.job(jobId).driveFileId, stableId);
        final link = Uri.parse(store.job(jobId).driveUrl!);
        debugPrint('LIVE_VIDEO $link');
        final downloadUrl = Uri.https('drive.google.com', '/uc', {
          'export': 'download',
          'id': stableId!,
          if (link.queryParameters['resourcekey'] != null)
            'resourcekey': link.queryParameters['resourcekey']!,
        });
        final guest = http.Client();
        try {
          final response = await guest
              .get(downloadUrl)
              .timeout(const Duration(minutes: 2));
          expect(response.statusCode, 200);
          expect(
            md5.convert(response.bodyBytes).toString(),
            (await md5.bind(file.openRead()).first).toString(),
            reason: 'Guest must receive the exact MP4 without Google login.',
          );
          debugPrint(
            'LIVE_GUEST_DOWNLOAD_CHECKSUM_OK bytes=${response.bodyBytes.length}',
          );
        } finally {
          guest.close();
        }
        debugPrint('LIVE_TEST_STORE ${store.root.path}');
      } finally {
        auth.dispose();
        client.close();
        await store.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 12)),
  );
}

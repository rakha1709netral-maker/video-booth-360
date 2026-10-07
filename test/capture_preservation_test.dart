import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:videobooth/app_services.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/services/drive_service.dart';
import 'package:videobooth/services/google_auth.dart';
import 'package:videobooth/services/job_queue.dart';
import 'package:videobooth/services/media_engine.dart';

class ShortClipEngine extends MediaEngine {
  @override
  Future<MediaInfo> probe(String path) async =>
      MediaInfo({'durationMs': 2000, 'frameRate': 30});
  @override
  Future<int> freeBytes(String path) async => 1000000000;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  test('interrupted camera clip survives in app storage without entering render queue', () async {
    final root = await Directory.systemTemp.createTemp('booth-preservation-');
    final store = await BoothStore.open(
      directory: Directory('${root.path}/app'),
      factory: databaseFactoryFfiNoIsolate,
    );
    final auth = GoogleAuth();
    final engine = ShortClipEngine();
    final drive = DriveService(auth);
    final queue = JobQueue(store, engine, drive, auth);
    final app = AppServices(store, auth, engine, drive, queue);
    try {
      final source = await File('${root.path}/camera.mp4')
          .writeAsBytes([0, 1, 2, 3]);
      final event = BoothEvent(
        id: 'e',
        name: 'Test',
        createdAt: DateTime.now(),
        recipe: RenderRecipe.preset(0),
      );
      await store.saveEvent(event);
      await expectLater(
        app.importCapture(event, source.path),
        throwsStateError,
      );
      expect(store.jobs, isEmpty);
      final id = await app.importCapture(
        event,
        source.path,
        preserveIncomplete: true,
      );
      await source.delete();
      final job = store.job(id);
      expect(job.state, JobState.renderFailed);
      expect(job.data['incomplete'], true);
      expect(await store.file(job.sourcePath).readAsBytes(), [0, 1, 2, 3]);
      expect(job.data['sourceWarning'], contains('30 fps'));
    } finally {
      queue.dispose();
      auth.dispose();
      drive.client.close();
      await store.close();
      await root.delete(recursive: true);
    }
  });
}

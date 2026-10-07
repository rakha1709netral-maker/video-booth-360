import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';

void main() {
  late Directory root;
  late BoothStore store;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    root = await Directory.systemTemp.createTemp('booth-store-test-');
    store = await BoothStore.open(
      directory: root,
      factory: databaseFactoryFfiNoIsolate,
    );
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  test('two concurrent captures cannot claim the same QR folder', () async {
    await store.addSlot(
      const SessionSlot(
        id: 'slot-1',
        eventId: 'event',
        folderId: 'folder',
        url: 'https://drive.google.com/folder',
      ),
    );
    final slots = await Future.wait([
      store.reserveSlot('event', 'capture-a'),
      store.reserveSlot('event', 'capture-b'),
    ]);
    expect(slots.whereType<SessionSlot>(), hasLength(1));
    expect(store.availableSlots('event'), 0);
    final winner = slots[0] != null ? 'capture-a' : 'capture-b';
    expect((await store.reserveSlot('event', winner))!.folderId, 'folder');
  });

  test(
    'restarting recovers work and preserves upload session identity',
    () async {
      for (final state in [JobState.rendering, JobState.uploading]) {
        await store.addJob(
          CaptureJob({
            'id': state.name,
            'eventId': 'event',
            'eventName': 'Test',
            'code': state.name,
            'createdAt': DateTime.now().toIso8601String(),
            'sourcePath': 'raw.mp4',
            'recipe': RenderRecipe.preset(0).toJson(),
            'state': state.name,
            'driveFileId': 'fixed-id',
            'uploadUri': 'https://www.googleapis.com/upload/session',
          }),
        );
      }
      await store.close();
      store = await BoothStore.open(
        directory: root,
        factory: databaseFactoryFfiNoIsolate,
      );
      await store.recoverInterruptedJobs();
      expect(store.job('rendering').state, JobState.recorded);
      expect(store.job('uploading').state, JobState.ready);
      expect(store.job('uploading').driveFileId, 'fixed-id');
      expect(store.job('uploading').uploadUri, isNotNull);
    },
  );

  test('parallel partial updates preserve unrelated fields', () async {
    await store.addJob(
      CaptureJob({
        'id': 'j',
        'eventId': 'e',
        'createdAt': '2026-10-06T00:00:00',
        'state': 'recorded',
      }),
    );
    await Future.wait([
      store.updateJob('j', {'folderUrl': 'folder-link'}),
      store.updateJob('j', {'driveFileId': 'id'}),
    ]);
    expect(store.job('j').folderUrl, 'folder-link');
    expect(store.job('j').driveFileId, 'id');
  });

  test('media paths cannot escape application data directory', () {
    expect(() => store.file('../private.mp4'), throwsArgumentError);
    expect(store.file('captures/a/source.mp4').path, startsWith(root.path));
  });
}

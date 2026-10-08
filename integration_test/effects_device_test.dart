import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/services/media_engine.dart';

// Synthetic moving test chart + sine tones, provisioned with adb. Never uploads.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('effects render on Redmi with forward music and reverse picture', (
    tester,
  ) async {
    final support = await getApplicationSupportDirectory();
    final store = await BoothStore.open(
      directory: Directory('${support.path}/effects-test'),
    );
    final media = MediaEngine();
    // Native offscreen rendering does not need a UI frame; do not wait on a
    // locked phone's compositor. Visual UI coverage lives in operator tests.
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: Text('Uji boomerang & filter lokal')),
        ),
      ),
    );
    try {
      await store.importFile(
        '${support.path}/effects-source.mp4',
        'source.mp4',
      );
      await store.importFile('${support.path}/effects-music.mp3', 'music.mp3');
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 720, 50),
        Paint()..color = Colors.red,
      );
      canvas.drawRect(
        const Rect.fromLTWH(0, 1230, 720, 50),
        Paint()..color = Colors.blue,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(720, 1280);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await store.file('frame.png').writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
      final base = RenderRecipe(
        segments: const [
          SpeedSegment(sourceMs: 500, speed: 2),
          SpeedSegment(sourceMs: 1000, speed: .5),
          SpeedSegment(sourceMs: 500, speed: 2),
        ],
        width: 720,
        height: 1280,
        framePath: 'frame.png',
      );
      for (final (id, recipe) in [
        ('forward', base),
        (
          'boom',
          base.withChanges({
            'boomerang': true,
            'musicPath': 'music.mp3',
            'fadeMs': 100,
          }),
        ),
        (
          'mono',
          base.withChanges({
            'boomerang': true,
            'filter': 'mono',
            'filterStrength': 1.0,
          }),
        ),
        (
          'camera-audio',
          base.withChanges({'boomerang': true, 'keepCameraAudio': true}),
        ),
        for (final filter in ['warm', 'cool', 'vivid'])
          (filter, base.withChanges({'filter': filter, 'filterStrength': 1.0})),
        (
          '4k',
          RenderRecipe(
            segments: const [SpeedSegment(sourceMs: 500, speed: 1)],
            width: 2160,
            height: 3840,
            boomerang: true,
          ),
        ),
      ]) {
        final watch = Stopwatch()..start();
        final job = CaptureJob({
          'id': id,
          'sourcePath': 'source.mp4',
          'recipe': recipe.toJson(),
        });
        final output = await media.render(store, job);
        expect(output.width, recipe.width);
        expect(output.height, recipe.height);
        expect(
          (output.durationMs - recipe.outputMs).abs(),
          lessThanOrEqualTo(34),
        );
        debugPrint(
          'EFFECT_RENDER $id ${output.width}x${output.height} duration=${output.durationMs} elapsedMs=${watch.elapsedMilliseconds}',
        );
      }
      const regressionJob = String.fromEnvironment('REGRESSION_JOB');
      if (regressionJob.isNotEmpty) {
        // Read the reported session, copy inputs into this isolated test store.
        // Never rewrite its result, upload it, or change operator database rows.
        final operatorStore = await BoothStore.open();
        late RenderRecipe recipe;
        try {
          final reported = operatorStore.job(regressionJob);
          recipe = reported.recipe;
          await store.importFile(
            operatorStore.file(reported.sourcePath).path,
            'real-source.mp4',
          );
          for (final path in [
            recipe.musicPath,
            recipe.framePath,
          ].whereType<String>()) {
            await store.file(path).parent.create(recursive: true);
            await store.importFile(operatorStore.file(path).path, path);
          }
        } finally {
          await operatorStore.close();
        }
        for (final boom in [false, true]) {
          final effective = recipe.withChanges({'boomerang': boom});
          final watch = Stopwatch()..start();
          final output = await media.render(
            store,
            CaptureJob({
              'id': boom ? 'real-boom' : 'real-forward',
              'sourcePath': 'real-source.mp4',
              'recipe': effective.toJson(),
            }),
          );
          expect(
            (output.durationMs - effective.outputMs).abs(),
            lessThanOrEqualTo(34),
          );
          debugPrint(
            'REGRESSION_RENDER boom=$boom duration=${output.durationMs} elapsedMs=${watch.elapsedMilliseconds}',
          );
        }
      }
      final reversing = Completer<void>();
      final subscription = media.progress.listen((event) {
        if (event['jobId'] == 'cancel' &&
            (event['progress'] as num) > .46 &&
            !reversing.isCompleted) {
          reversing.complete();
        }
      });
      final cancelJob = CaptureJob({
        'id': 'cancel',
        'sourcePath': 'source.mp4',
        'recipe': base.withChanges({'boomerang': true}).toJson(),
      });
      final failed = expectLater(
        media.render(store, cancelJob),
        throwsA(isA<Exception>()),
      );
      await reversing.future.timeout(const Duration(seconds: 60));
      await media.cancel();
      await failed;
      await subscription.cancel();
      await media.render(
        store,
        CaptureJob({
          'id': 'after-cancel',
          'sourcePath': 'source.mp4',
          'recipe': base.toJson(),
        }),
      );
      expect(
        await store
            .file('captures/cancel/render.partial.mp4.forward.mp4')
            .exists(),
        isFalse,
      );
      expect(
        await store
            .file('captures/cancel/render.partial.mp4.reverse.mp4')
            .exists(),
        isFalse,
      );
      debugPrint('EFFECT_CANCEL recovery passed');
      debugPrint('EFFECT_ARTIFACTS ${store.root.path}');
    } finally {
      await store.close();
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}

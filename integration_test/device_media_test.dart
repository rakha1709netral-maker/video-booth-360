import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/services/media_engine.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('real camera and all three native speed compositions', (
    tester,
  ) async {
    final media = MediaEngine();
    final support = await getApplicationSupportDirectory();
    final root = Directory(
      '${support.path}/device-test-${DateTime.now().millisecondsSinceEpoch}',
    );
    final store = await BoothStore.open(directory: root);
    final lenses = await availableCameras();
    final camera = CameraController(
      lenses.firstWhere((c) => c.lensDirection == CameraLensDirection.back),
      ResolutionPreset.veryHigh,
      fps: 30,
      enableAudio: true,
    );
    try {
      const existingSource = String.fromEnvironment('TEST_SOURCE');
      if (existingSource.isEmpty) {
        await camera.initialize();
        await camera.lockCaptureOrientation(DeviceOrientation.portraitUp);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  const SafeArea(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'UJI MEDIA: merekam 12 detik, lalu render 3 pola.',
                      ),
                    ),
                  ),
                  Expanded(child: CameraPreview(camera)),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        await camera.startVideoRecording();
        await Future<void>.delayed(const Duration(seconds: 12));
        final clip = await camera.stopVideoRecording();
        await store.importFile(clip.path, 'source.mp4');
        await camera.dispose();
      } else {
        await store.importFile(existingSource, 'source.mp4');
      }
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: Text('Menguji render native. Jangan tutup aplikasi.'),
            ),
          ),
        ),
      );
      final source = await media.probe(store.file('source.mp4').path);
      debugPrint(
        'DEVICE_SOURCE duration=${source.durationMs} fps=${source.frameRate} resolution=${source.width}x${source.height}',
      );
      expect(source.durationMs, greaterThanOrEqualTo(10000));

      // Asymmetric PNG reveals flipped overlays. This is a test fixture, not user media.
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 1080, 70),
        Paint()..color = Colors.red,
      );
      canvas.drawRect(
        const Rect.fromLTWH(0, 1850, 1080, 70),
        Paint()..color = Colors.blue,
      );
      final picture = recorder.endRecording();
      final frame = await picture.toImage(1080, 1920);
      final png = await frame.toByteData(format: ui.ImageByteFormat.png);
      await store.file('frame.png').writeAsBytes(png!.buffer.asUint8List());
      frame.dispose();
      picture.dispose();
      final music = File('${support.path}/test-tone.mp3');
      if (await music.exists()) await store.importFile(music.path, 'tone.mp3');
      for (
        var variant = 0;
        variant < (await music.exists() ? 6 : 3);
        variant++
      ) {
        final preset = variant % 3;
        final recipe = RenderRecipe.preset(preset).withChanges({
          'framePath': 'frame.png',
          'keepCameraAudio': variant < 3,
          if (variant >= 3) 'musicPath': 'tone.mp3',
          'musicStartMs': 100,
          'loopMusic': true,
          'musicVolume': 0.5,
          'fadeMs': 500,
        });
        final job = CaptureJob({
          'id': 'pattern-$variant',
          'sourcePath': 'source.mp4',
          'recipe': recipe.toJson(),
        });
        final watch = Stopwatch()..start();
        final result = await media.render(store, job);
        debugPrint(
          'DEVICE_RENDER variant=$variant preset=$preset duration=${result.durationMs} fps=${result.frameRate} resolution=${result.width}x${result.height} elapsedMs=${watch.elapsedMilliseconds} path=${store.file('captures/${job.id}/result.mp4').path}',
        );
        expect(
          (result.durationMs - recipe.outputMs).abs(),
          lessThanOrEqualTo(34),
        );
        expect(result.width, 1080);
        expect(result.height, 1920);
      }
      debugPrint('DEVICE_ARTIFACTS ${root.path}');
    } finally {
      await camera.dispose();
      await store.close();
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}

import 'dart:io';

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
  testWidgets('phone records and renders 720p and 4K profiles', (tester) async {
    final support = await getApplicationSupportDirectory();
    final store = await BoothStore.open(
      directory: Directory(
        '${support.path}/resolution-test-${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    final media = MediaEngine();
    final lenses = await availableCameras();
    final rear = lenses.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.back,
    );
    try {
      for (final (width, height, preset, bitrate) in [
        (720, 1280, ResolutionPreset.high, 8000000),
        (2160, 3840, ResolutionPreset.ultraHigh, 32000000),
      ]) {
        final camera = CameraController(
          rear,
          preset,
          fps: 30,
          videoBitrate: bitrate,
          enableAudio: false,
        );
        try {
          await camera.initialize();
          await camera.lockCaptureOrientation(DeviceOrientation.portraitUp);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Stack(
                  children: [
                    CameraPreview(camera),
                    const SafeArea(
                      child: Text('Uji resolusi lokal, tanpa upload'),
                    ),
                  ],
                ),
              ),
            ),
          );
          await tester.pump();
          await camera.prepareForVideoRecording();
          await camera.startVideoRecording();
          await Future<void>.delayed(const Duration(seconds: 4));
          final raw = await camera.stopVideoRecording();
          await store.importFile(raw.path, 'source-$width.mp4');
          await tester.pumpWidget(const SizedBox.shrink());
        } finally {
          await camera.dispose();
        }

        final source = await media.probe(store.file('source-$width.mp4').path);
        debugPrint(
          'RESOLUTION_SOURCE target=$width x $height actual=${source.width}x${source.height} fps=${source.frameRate} duration=${source.durationMs}',
        );
        expect(source.durationMs, greaterThanOrEqualTo(1500));
        final recipe = RenderRecipe(
          segments: const [SpeedSegment(sourceMs: 1500, speed: 1)],
          width: width,
          height: height,
        );
        final job = CaptureJob({
          'id': 'resolution-$width',
          'sourcePath': 'source-$width.mp4',
          'recipe': recipe.toJson(),
        });
        final rendered = await media.render(store, job);
        debugPrint(
          'RESOLUTION_RENDER target=$width x $height actual=${rendered.width}x${rendered.height} duration=${rendered.durationMs}',
        );
        expect(rendered.width, width);
        expect(rendered.height, height);
        expect(
          (rendered.durationMs - recipe.outputMs).abs(),
          lessThanOrEqualTo(34),
        );
      }
      debugPrint('RESOLUTION_ARTIFACTS ${store.root.path}');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await store.close();
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}

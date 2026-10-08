import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:videobooth/app_services.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/main.dart';
import 'package:videobooth/services/drive_service.dart';
import 'package:videobooth/services/google_auth.dart';
import 'package:videobooth/services/job_queue.dart';
import 'package:videobooth/services/media_engine.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('operator countdown captures and renders through persistent queue', (
    tester,
  ) async {
    final support = await getApplicationSupportDirectory();
    final store = await BoothStore.open(
      directory: Directory(
        '${support.path}/operator-test-${DateTime.now().millisecondsSinceEpoch}',
      ),
    );
    final auth = GoogleAuth();
    final engine = MediaEngine();
    final drive = DriveService(auth);
    final queue = JobQueue(store, engine, drive, auth);
    final app = AppServices(store, auth, engine, drive, queue);
    await store.saveEvent(
      BoothEvent(
        id: 'test',
        name: 'Uji Redmi',
        createdAt: DateTime.now(),
        recipe: RenderRecipe.preset(0).withChanges({
          'boomerang': const bool.fromEnvironment('TEST_BOOMERANG'),
        }),
        captureFps: const int.fromEnvironment('TEST_FPS', defaultValue: 60),
      ),
    );
    try {
      await tester.pumpWidget(BoothApp(services: app));
      await queue.start();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Uji Redmi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mulai booth'));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        final button = find.widgetWithText(FilledButton, 'Mulai countdown');
        if (button.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(button).onPressed != null) {
          break;
        }
      }
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('TEST_FRONT')) {
        for (var attempt = 0; attempt < 5; attempt++) {
          final preview = tester.widget<CameraPreview>(
            find.byType(CameraPreview),
          );
          if (preview.controller.description.lensDirection ==
              CameraLensDirection.front) {
            break;
          }
          await tester.tap(find.byTooltip('Ganti kamera'));
          for (var wait = 0; wait < 100; wait++) {
            await tester.pump(const Duration(milliseconds: 100));
            final previews = find.byType(CameraPreview);
            if (previews.evaluate().isNotEmpty &&
                !identical(
                  tester.widget<CameraPreview>(previews).controller,
                  preview.controller,
                ) &&
                tester
                    .widget<CameraPreview>(previews)
                    .controller
                    .value
                    .isInitialized) {
              break;
            }
          }
        }
        expect(
          tester
              .widget<CameraPreview>(find.byType(CameraPreview))
              .controller
              .description
              .lensDirection,
          CameraLensDirection.front,
        );
      }
      await tester.tap(find.text('Mulai countdown'));
      for (var i = 0; i < 450; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        if (store.jobs.isNotEmpty &&
            [
              JobState.ready,
              JobState.renderFailed,
            ].contains(store.jobs.first.state)) {
          break;
        }
      }
      expect(tester.takeException(), isNull);
      expect(store.jobs, hasLength(1));
      final job = store.jobs.single;
      debugPrint(
        'OPERATOR_RESULT state=${job.state} sourceMs=${job.data['sourceDurationMs']} actualFps=${job.data['captureFrameRate']} outputMs=${job.data['actualDurationMs']} error=${job.error} root=${store.root.path}',
      );
      expect(job.state, JobState.ready, reason: job.error);
      expect(await store.file(job.outputPath!).exists(), true);
      final output = await engine.probe(store.file(job.outputPath!).path);
      expect(
        output.width,
        const int.fromEnvironment('EXPECTED_1080_WIDTH', defaultValue: 1080),
      );
      expect(output.height, job.recipe.height);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('QR video menunggu upload'), findsOneWidget);
      await binding.convertFlutterSurfaceToImage();
      await tester.pump(const Duration(milliseconds: 500));
      await store
          .file('review-screen.png')
          .writeAsBytes(await binding.takeScreenshot('review'));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      queue.dispose();
      auth.dispose();
      drive.client.close();
      await store.close();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}

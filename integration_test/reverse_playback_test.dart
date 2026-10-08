import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:videobooth/app_services.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/services/drive_service.dart';
import 'package:videobooth/services/google_auth.dart';
import 'package:videobooth/services/job_queue.dart';
import 'package:videobooth/services/media_engine.dart';
import 'package:videobooth/ui/review_page.dart';
import 'package:videobooth/ui/widgets.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('review picture keeps moving across turnaround and former freeze', (
    tester,
  ) async {
    final support = await getApplicationSupportDirectory();
    final store = await BoothStore.open(
      directory: Directory('${support.path}/effects-test'),
    );
    final id = 'review-${DateTime.now().millisecondsSinceEpoch}';
    await store.addJob(
      CaptureJob({
        'id': id,
        'eventId': 'local-regression',
        'eventName': 'Uji lokal',
        'code': 'REVERSE-CHECK',
        'createdAt': DateTime.now().toIso8601String(),
        'state': 'ready',
        'sourcePath': 'real-source.mp4',
        'outputPath': 'captures/real-boom/result.mp4',
        'recipe': RenderRecipe(
          segments: const [SpeedSegment(sourceMs: 14000, speed: 1)],
          boomerang: true,
        ).toJson(),
      }),
    );
    final auth = GoogleAuth(), media = MediaEngine();
    final drive = DriveService(auth);
    final queue = JobQueue(
      store,
      media,
      drive,
      auth,
    ); // Never started; no uploads.
    try {
      await tester.pumpWidget(
        ServicesScope(
          services: AppServices(store, auth, media, drive, queue),
          child: MaterialApp(
            theme: boothTheme(),
            home: ReviewPage(jobId: id),
          ),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.byType(VideoPlayer).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(VideoPlayer), findsOneWidget);
      final controller = tester
          .widget<VideoPlayer>(find.byType(VideoPlayer))
          .controller;
      await controller.setVolume(0);
      await controller.setLooping(false);
      await controller.seekTo(const Duration(seconds: 12));
      await binding.convertFlutterSurfaceToImage();
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      Uint8List? previous;
      var previousPosition = 12000;
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 2500));
        await tester.pump();
        final position = (await controller.position)!.inMilliseconds;
        expect(position, greaterThan(previousPosition + 1500));
        expect(controller.value.hasError, isFalse);
        previousPosition = position;
        final bytes = await binding.takeScreenshot('reverse-$i');
        await store.file('reverse-review-$i.png').writeAsBytes(bytes);
        final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
        final image = (await codec.getNextFrame()).image;
        final rgba = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        var difference = 0.0, count = 0;
        if (previous != null) {
          for (var y = image.height ~/ 5; y < image.height * 3 ~/ 5; y += 8) {
            for (
              var x = image.width * 3 ~/ 10;
              x < image.width * 7 ~/ 10;
              x += 8
            ) {
              final at = (y * image.width + x) * 4;
              for (var c = 0; c < 3; c++) {
                difference += (rgba[at + c] - previous[at + c]).abs();
                count++;
              }
            }
          }
          difference /= count;
          expect(
            difference,
            greaterThan(.05),
            reason: 'Picture frozen at $position ms',
          );
        }
        debugPrint(
          'REVERSE_PLAYBACK positionMs=$position pictureDifference=$difference',
        );
        previous = Uint8List.fromList(rgba);
        image.dispose();
        codec.dispose();
        if (position >= controller.value.duration.inMilliseconds - 100) break;
      }
      expect(previousPosition, greaterThanOrEqualTo(27000));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      queue.dispose();
      auth.dispose();
      drive.client.close();
      await store.close();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}

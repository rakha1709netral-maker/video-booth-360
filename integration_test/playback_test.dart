import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:video_player/video_player.dart';
import 'package:videobooth/app_services.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/services/drive_service.dart';
import 'package:videobooth/services/google_auth.dart';
import 'package:videobooth/services/job_queue.dart';
import 'package:videobooth/services/media_engine.dart';
import 'package:videobooth/ui/review_page.dart';
import 'package:videobooth/ui/widgets.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'review and decoded MP4 preserve overlay at start middle and end',
    (tester) async {
      const testStore = String.fromEnvironment('TEST_STORE');
      const testVideo = String.fromEnvironment('TEST_VIDEO');
      expect(testStore, isNotEmpty);
      expect(testVideo, isNotEmpty);
      final store = await BoothStore.open(directory: Directory(testStore));
      final auth = GoogleAuth();
      final engine = MediaEngine();
      final drive = DriveService(auth);
      final queue = JobQueue(store, engine, drive, auth);
      final player = VideoPlayerController.file(File(testVideo));
      try {
        await tester.pumpWidget(
          ServicesScope(
            services: AppServices(store, auth, engine, drive, queue),
            child: MaterialApp(
              theme: boothTheme(),
              home: ReviewPage(jobId: store.jobs.first.id),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 2));
        await binding.convertFlutterSurfaceToImage();
        await tester.pump(const Duration(milliseconds: 500));
        await store
            .file('review-screen.png')
            .writeAsBytes(await binding.takeScreenshot('review'));
        expect(tester.takeException(), isNull);
        await player.initialize();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Center(
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: VideoPlayer(player),
                ),
              ),
            ),
          ),
        );
        for (final ms in [500, 7500, 13500]) {
          await player.seekTo(Duration(milliseconds: ms));
          await player.play();
          await tester.pump(const Duration(milliseconds: 150));
          await player.pause();
          await tester.pump(const Duration(milliseconds: 300));
          final bytes = await binding.takeScreenshot('frame-$ms');
          await store.file('frame-$ms.png').writeAsBytes(bytes);
        final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
          final image = (await codec.getNextFrame()).image;
          final rgba = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final videoHeight = image.width * 16 / 9;
          final yOffset = (image.height - videoHeight) / 2;
          final top =
              ((yOffset + 25).round() * image.width + image.width ~/ 2) * 4;
          final bottom =
              ((yOffset + videoHeight - 25).round() * image.width +
                  image.width ~/ 2) *
              4;
          expect(
            rgba!.getUint8(top),
            greaterThan(180),
            reason: 'Red top frame at $ms ms',
          );
          expect(rgba.getUint8(top + 2), lessThan(100));
          expect(
            rgba.getUint8(bottom + 2),
            greaterThan(180),
            reason: 'Blue bottom frame at $ms ms',
          );
          expect(rgba.getUint8(bottom), lessThan(100));
          image.dispose();
          codec.dispose();
        }
        debugPrint('PLAYBACK_ARTIFACTS ${store.root.path}');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await player.dispose();
        queue.dispose();
        auth.dispose();
        drive.client.close();
        await store.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

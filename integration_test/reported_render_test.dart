import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/domain/models.dart';
import 'package:videobooth/services/media_engine.dart';

// Reproduce a reported render locally; never start the upload queue or modify
// the operator session. Supply --dart-define=REGRESSION_JOB=<session UUID>.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('reported source renders at the expected device resolution', (
    tester,
  ) async {
    const id = String.fromEnvironment('REGRESSION_JOB');
    expect(id, isNotEmpty);
    final support = await getApplicationSupportDirectory();
    final store = await BoothStore.open(
      directory: Directory('${support.path}/reported-render-test'),
    );
    final operator = await BoothStore.open();
    final media = MediaEngine();
    runApp(const MaterialApp(home: Scaffold(body: Text('Uji render lokal'))));
    try {
      final reported = operator.job(id);
      await store.importFile(
        operator.file(reported.sourcePath).path,
        'source.mp4',
      );
      for (final path in [
        reported.recipe.musicPath,
        reported.recipe.framePath,
      ].whereType<String>()) {
        await store.importFile(operator.file(path).path, path);
      }
      for (final (name, changes) in <(String, Map<String, dynamic>)>[
        ('forward', {'boomerang': false}),
        ('boom', {'boomerang': true}),
        ('720', {'boomerang': false, 'width': 720, 'height': 1280}),
      ]) {
        final recipe = reported.recipe.withChanges(changes);
        final watch = Stopwatch()..start();
        final output = await media.render(
          store,
          CaptureJob({
            'id': name,
            'sourcePath': 'source.mp4',
            'recipe': recipe.toJson(),
          }),
        );
        // Hardware AVC on this phone aligns portrait width to 1088, while
        // its software encoder outputs the requested 1080 pixels exactly.
        expect(
          output.width,
          recipe.width == 1080 ? anyOf(1080, 1088) : recipe.width,
        );
        expect(output.height, recipe.height);
        expect(
          (output.durationMs - recipe.outputMs).abs(),
          lessThanOrEqualTo(50),
        );
        debugPrint(
          'REPORTED_RENDER $name ${output.width}x${output.height} duration=${output.durationMs} elapsedMs=${watch.elapsedMilliseconds}',
        );
      }
    } finally {
      await operator.close();
      await store.close();
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:videobooth/app_services.dart';
import 'package:videobooth/data/booth_store.dart';
import 'package:videobooth/main.dart';
import 'package:videobooth/services/drive_service.dart';
import 'package:videobooth/services/google_auth.dart';
import 'package:videobooth/services/job_queue.dart';
import 'package:videobooth/services/media_engine.dart';

void main() {
  late Directory root;
  late BoothStore store;
  late AppServices app;
  setUpAll(() async {
    sqfliteFfiInit();
    final font = FontLoader('Roboto')
      ..addFont(
        File('test/fonts/Roboto-Regular.ttf')
            .readAsBytes()
            .then((bytes) => ByteData.sublistView(bytes)),
      );
    await font.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('booth-ui-test-');
    store = await BoothStore.open(
      directory: root,
      factory: databaseFactoryFfiNoIsolate,
    );
    final auth = GoogleAuth(), media = MediaEngine();
    final drive = DriveService(auth);
    app = AppServices(
      store,
      auth,
      media,
      drive,
      JobQueue(store, media, drive, auth),
    );
  });
  tearDown(() async {
    app.queue.dispose();
    app.auth.dispose();
    await store.close();
    await root.delete(recursive: true);
  });

  testWidgets(
    'operator creates an event and duration updates on a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(BoothApp(services: app));
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/brand/arfaka-logo.png'),
          tester.element(find.byType(Scaffold).first),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/home_empty.png'),
      );
      await tester.ensureVisible(find.text('Buat event'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buat event'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Event Pengujian',
      );
      await tester.enterText(find.byType(TextFormField).at(1), '4');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('REKAM  9 dtk'), findsOneWidget);
      expect(find.text('HASIL  9 dtk'), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/event_editor.png'),
      );
      await tester.scrollUntilVisible(
        find.text('Boomerang · maju lalu mundur'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Boomerang · maju lalu mundur'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Original'));
      await tester.tap(find.text('Original'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warm').last);
      await tester.pumpAndSettle();
      expect(find.text('Kekuatan filter 70%'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Resolusi video hasil'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('1080p · 1080 × 1920'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('720p · 720 × 1280').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Simpan event'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Simpan event'));
      await tester.pumpAndSettle();
      expect(store.events.single.name, 'Event Pengujian');
      expect(store.events.single.recipe.sourceMs, 9000);
      expect(store.events.single.recipe.outputMs, 18000);
      expect(store.events.single.recipe.boomerang, isTrue);
      expect(store.events.single.recipe.filter, 'warm');
      expect(store.events.single.recipe.width, 720);
      expect(store.events.single.recipe.height, 1280);
      expect(tester.takeException(), isNull);
    },
  );
}

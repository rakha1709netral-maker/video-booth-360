import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_services.dart';
import 'data/booth_store.dart';
import 'services/drive_service.dart';
import 'services/google_auth.dart';
import 'services/job_queue.dart';
import 'services/media_engine.dart';
import 'ui/home_page.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  try {
    final store = await BoothStore.open();
    final auth = GoogleAuth();
    final media = MediaEngine();
    final drive = DriveService(auth);
    final queue = JobQueue(store, media, drive, auth);
    final services = AppServices(store, auth, media, drive, queue);
    await auth.initialize();
    runApp(BoothApp(services: services));
    unawaited(queue.start());
  } catch (error) {
    runApp(
      MaterialApp(
        theme: boothTheme(),
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  'Penyimpanan aplikasi belum dapat dibuka.\n\n$error',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BoothApp extends StatelessWidget {
  const BoothApp({super.key, required this.services});
  final AppServices services;
  @override
  Widget build(BuildContext context) => ServicesScope(
    services: services,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Video Booth 360',
      theme: boothTheme(),
      home: const HomePage(),
    ),
  );
}

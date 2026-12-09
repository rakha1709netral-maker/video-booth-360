import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_services.dart';
import 'data/booth_store.dart';
import 'services/google_auth.dart';
import 'services/job_queue.dart';
import 'services/media_engine.dart';
import 'services/server_storage_service.dart';
import 'ui/home_page.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const BoothBootstrap());
}

class BoothBootstrap extends StatefulWidget {
  const BoothBootstrap({super.key});

  @override
  State<BoothBootstrap> createState() => _BoothBootstrapState();
}

class _BoothBootstrapState extends State<BoothBootstrap> {
  AppServices? services;
  Object? startupError;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    final minimumLoading = Future<void>.delayed(
      const Duration(milliseconds: 900),
    );
    try {
      final store = await BoothStore.open();
      final auth = GoogleAuth();
      final media = MediaEngine();
      final storage = ServerStorageService();
      final queue = JobQueue(store, media, storage, auth);
      final services = AppServices(store, auth, media, storage, queue);
      await auth.initialize();
      await minimumLoading;
      if (!mounted) return;
      setState(() => this.services = services);
      unawaited(queue.start());
    } catch (error) {
      await minimumLoading;
      if (mounted) setState(() => startupError = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (services != null) return BoothApp(services: services!);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: boothTheme(),
      home: startupError == null
          ? const BrandLoadingScreen()
          : Scaffold(
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      'Penyimpanan aplikasi belum dapat dibuka.\n\n$startupError',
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

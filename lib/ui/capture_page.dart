import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_services.dart';
import '../domain/models.dart';
import 'review_page.dart';
import 'widgets.dart';

class CapturePage extends StatefulWidget {
  const CapturePage({super.key, required this.event});
  final BoothEvent event;
  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> with WidgetsBindingObserver {
  CameraController? camera;
  AppServices? app;
  List<CameraDescription> cameras = [];
  int selected = 0;
  int? countdown;
  int elapsedMs = 0;
  bool initializing = false;
  bool recording = false;
  bool saving = false;
  bool active = true;
  String? failure;
  String? savedPath;
  Timer? timer;
  final stopwatch = Stopwatch();
  bool get busy => countdown != null || recording || saving;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (app == null) {
      app = ServicesScope.of(context);
      app!.queue.setCapturing(true);
      unawaited(_initialize());
    }
  }

  Future<void> _initialize() async {
    if (initializing || !active || !mounted) return;
    setState(() {
      initializing = true;
      failure = null;
    });
    try {
      cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw StateError('Tidak ada kamera tersedia pada perangkat ini.');
      }
      if (camera == null) {
        selected = cameras.indexWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
        );
        if (selected < 0) selected = 0;
      }
      final previous = camera;
      if (previous != null) {
        // Remove the old CameraPreview before disposing its controller. A
        // rebuild during lens switching otherwise calls buildPreview on it.
        setState(() => camera = null);
        await WidgetsBinding.instance.endOfFrame;
        await previous.dispose();
        if (!mounted || !active) return;
      }
      final controller = CameraController(
        cameras[selected],
        switch (widget.event.recipe.width) {
          720 => ResolutionPreset.high,
          2160 => ResolutionPreset.ultraHigh,
          _ => ResolutionPreset.veryHigh,
        },
        enableAudio: widget.event.recipe.keepCameraAudio,
        fps: widget.event.captureFps,
        videoBitrate: switch (widget.event.recipe.width) {
          720 => 8000000,
          2160 => 32000000,
          _ => 16000000,
        },
      );
      camera = controller;
      await controller.initialize();
      if (!mounted || !active) {
        await controller.dispose();
        camera = null;
        return;
      }
      await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      try {
        await controller.setFlashMode(FlashMode.off);
      } catch (_) {
        /* No flash on some lenses. */
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => failure =
              'Kamera belum dapat dibuka. Periksa izin kamera dan dukungan ${widget.event.captureFps} fps.\n$e',
        );
      }
    } finally {
      if (mounted) setState(() => initializing = false);
    }
  }

  void _beginCountdown() {
    if (busy || camera?.value.isInitialized != true) return;
    setState(() {
      countdown = widget.event.countdownSeconds;
      elapsedMs = 0;
    });
    _cue();
    timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || !active) {
        timer.cancel();
        return;
      }
      if (countdown! <= 1) {
        timer.cancel();
        setState(() => countdown = null);
        unawaited(_record());
      } else {
        setState(() => countdown = countdown! - 1);
        _cue();
      }
    });
  }

  void _cue() {
    if (countdown == widget.event.cueAtSeconds) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
    } else {
      HapticFeedback.selectionClick();
    }
  }

  Future<void> _record() async {
    if (!mounted || !active) return;
    setState(() => recording = true);
    try {
      await camera!.prepareForVideoRecording();
      await camera!.startVideoRecording();
      stopwatch
        ..reset()
        ..start();
      timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!mounted) return;
        setState(() => elapsedMs = stopwatch.elapsedMilliseconds);
        // CameraX can report start before its first encoded frame (about 1s
        // on the tested Redmi). Keep enough headroom for startup and trim.
        if (elapsedMs >= widget.event.recipe.sourceMs + 1500) {
          unawaited(_finishRecording());
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => recording = false);
        showError(context, e);
      }
    }
  }

  Future<void> _finishRecording() async {
    if (saving || !recording) return;
    timer?.cancel();
    stopwatch.stop();
    setState(() => saving = true);
    try {
      final clip = await camera!.stopVideoRecording();
      savedPath = clip.path;
      if (mounted) setState(() => recording = false);
      await _saveClip();
    } catch (e) {
      if (mounted) {
        setState(() {
          recording = false;
          failure = 'Rekaman belum tersimpan ke antrean. ${e.toString()}';
        });
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _saveClip() async {
    final path = savedPath;
    if (path == null) return;
    final id = await app!.importCapture(
      widget.event,
      path,
      preserveIncomplete: true,
    );
    savedPath = null;
    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => ReviewPage(jobId: id)),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (!active) {
      timer?.cancel();
      if (countdown != null) setState(() => countdown = null);
      if (recording && !saving) {
        unawaited(_finishRecording());
      } else if (!saving) {
        final old = camera;
        camera = null;
        unawaited(old?.dispose());
      }
    } else if (!saving && !recording && savedPath == null) {
      unawaited(_initialize());
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    stopwatch.stop();
    WidgetsBinding.instance.removeObserver(this);
    camera?.dispose();
    app?.queue.setCapturing(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(widget.event.name),
        actions: [
          if (!busy && cameras.length > 1)
            IconButton(
              tooltip: 'Ganti kamera',
              onPressed: initializing
                  ? null
                  : () {
                      selected = (selected + 1) % cameras.length;
                      unawaited(_initialize());
                    },
              icon: const Icon(Icons.cameraswitch_outlined),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (camera?.value.isInitialized == true)
                          LayoutBuilder(
                            builder: (context, constraints) => FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                width: constraints.maxWidth,
                                height:
                                    constraints.maxWidth *
                                    camera!.value.aspectRatio,
                                child: CameraPreview(camera!),
                              ),
                            ),
                          )
                        else
                          const Center(child: CircularProgressIndicator()),
                        if (widget.event.recipe.framePath != null &&
                            app != null)
                          IgnorePointer(
                            child: Image.file(
                              app!.store.file(widget.event.recipe.framePath!),
                              fit: BoxFit.fill,
                            ),
                          ),
                        if (failure != null)
                          ColoredBox(
                            color: Colors.black87,
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Center(
                                child: SingleChildScrollView(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.info_outline,
                                        color: Colors.amberAccent,
                                        size: 40,
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        failure!,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 20),
                                      FilledButton(
                                        onPressed: initializing || saving
                                            ? null
                                            : savedPath != null
                                            ? () async {
                                                setState(() => saving = true);
                                                try {
                                                  await _saveClip();
                                                } catch (e) {
                                                  if (context.mounted) {
                                                    showError(context, e);
                                                  }
                                                } finally {
                                                  if (mounted) {
                                                    setState(
                                                      () => saving = false,
                                                    );
                                                  }
                                                }
                                              }
                                            : _initialize,
                                        child: Text(
                                          savedPath != null
                                              ? 'Coba simpan rekaman'
                                              : 'Coba buka kamera',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (countdown != null)
                          ColoredBox(
                            color: Colors.black38,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '$countdown',
                                  style: const TextStyle(
                                    fontSize: 128,
                                    fontWeight: FontWeight.w800,
                                    color: lime,
                                  ),
                                ),
                                Text(
                                  countdown == widget.event.cueAtSeconds
                                      ? 'TEKAN REMOTE RIG'
                                      : 'BERSIAP POSE',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (recording)
                          Positioned(
                            top: 20,
                            left: 20,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.circle,
                                    size: 12,
                                    color: Colors.redAccent,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'REC ${(elapsedMs / 1000).toStringAsFixed(1)}s',
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: Column(
                children: [
                  if (recording)
                    LinearProgressIndicator(
                      value: (elapsedMs / widget.event.recipe.sourceMs).clamp(
                        0,
                        1,
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    saving
                        ? 'Menyimpan rekaman…'
                        : recording
                        ? 'Rekam berhenti otomatis'
                        : 'Rekam ±${secondsLabel(widget.event.recipe.sourceMs + 1500)} → hasil ${secondsLabel(widget.event.recipe.outputMs)}',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: busy
                          ? countdown != null
                                ? () {
                                    timer?.cancel();
                                    setState(() => countdown = null);
                                  }
                                : null
                          : camera?.value.isInitialized == true &&
                                failure == null
                          ? _beginCountdown
                          : null,
                      icon: Icon(
                        countdown != null
                            ? Icons.close
                            : Icons.fiber_manual_record,
                      ),
                      label: Text(
                        countdown != null
                            ? 'Batalkan countdown'
                            : recording
                            ? 'Sedang merekam…'
                            : saving
                            ? 'Menyimpan…'
                            : 'Mulai countdown',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

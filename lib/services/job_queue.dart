import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;
import 'package:wakelock_plus/wakelock_plus.dart';

import '../data/booth_store.dart';
import '../domain/models.dart';
import 'drive_service.dart';
import 'google_auth.dart';
import 'media_engine.dart';
import 'video_storage.dart';

class JobQueue extends ChangeNotifier with WidgetsBindingObserver {
  JobQueue(this.store, this.engine, this.drive, this.auth);
  final BoothStore store;
  final MediaEngine engine;
  final VideoStorage drive;
  final GoogleAuth auth;
  Timer? _timer;
  StreamSubscription<Json>? _mediaProgress;
  bool _renderBusy = false;
  bool _uploadBusy = false;
  bool capturing = false;
  bool foreground = true;
  bool _disposed = false;
  final Map<String, double> progress = {};
  final Set<String> _activeJobIds = {};
  final Set<String> _deletingJobIds = {};
  final Set<String> _deletingEventIds = {};
  bool get rendering => _renderBusy;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    await store.recoverInterruptedJobs();
    _mediaProgress = engine.progress.listen(
      (event) {
        progress[event['jobId'] as String] = (event['progress'] as num)
            .toDouble();
        notifyListeners();
      },
      onError: (Object _) {
        /* Native render result carries errors. */
      },
    );
    store.addListener(kick);
    auth.addListener(kick);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => kick());
    kick();
  }

  void setCapturing(bool value) {
    capturing = value;
    _wake();
    kick();
    // Capture routes change this flag while mounting/unmounting. Notify the
    // surrounding routes only after the current widget tree is stable.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) notifyListeners();
      });
    } else if (!_disposed) {
      notifyListeners();
    }
  }

  void _wake() {
    unawaited(
      WakelockPlus.toggle(
        enable: foreground && (capturing || _renderBusy || _uploadBusy),
      ).catchError((_) {}),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    _wake();
    if (foreground) kick();
  }

  void kick() {
    if (_disposed || !foreground) return;
    final oldest = store.jobs.reversed.toList();
    if (!_renderBusy && !capturing) {
      for (final job in oldest) {
        if (job.state == JobState.recorded && !_isDeleting(job)) {
          unawaited(_render(job));
          break;
        }
      }
    }
    if (!_uploadBusy) {
      for (final job in oldest) {
        if (!_isDeleting(job) &&
            (job.state == JobState.ready ||
                (job.state == JobState.uploadFailed &&
                    job.nextRetryAt > 0 &&
                    job.nextRetryAt <=
                        DateTime.now().millisecondsSinceEpoch))) {
          unawaited(_upload(job));
          break;
        }
      }
    }
  }

  Future<void> _render(CaptureJob job) async {
    _activeJobIds.add(job.id);
    _renderBusy = true;
    _wake();
    try {
      await store.updateJob(job.id, {
        'state': JobState.rendering.name,
        'error': null,
      });
      final result = await engine.render(store, store.job(job.id));
      await store.updateJob(job.id, {
        'state': JobState.ready.name,
        'outputPath': 'captures/${job.id}/result.mp4',
        'actualDurationMs': result.durationMs,
        'actualWidth': result.width,
        'actualHeight': result.height,
      });
    } catch (e) {
      await store.updateJob(job.id, {
        'state': JobState.renderFailed.name,
        'error': _message(e),
      });
    } finally {
      _activeJobIds.remove(job.id);
      _renderBusy = false;
      progress.remove(job.id);
      _wake();
      notifyListeners();
      kick();
    }
  }

  Future<void> _upload(CaptureJob job) async {
    _activeJobIds.add(job.id);
    _uploadBusy = true;
    _wake();
    try {
      await store.updateJob(job.id, {
        'state': JobState.uploading.name,
        'error': null,
      });
      await drive.upload(store, job.id, (value) {
        progress[job.id] = value;
        notifyListeners();
      });
    } catch (e) {
      final retryable =
          e is SocketException ||
          e is TimeoutException ||
          e is http.ClientException ||
          (e is DriveFailure && e.retryable);
      final attempts = job.attempts + 1;
      final delaySeconds = math
          .min(600, 15 * math.pow(2, math.min(attempts - 1, 6)))
          .toInt();
      await store.updateJob(job.id, {
        'state': JobState.uploadFailed.name,
        'error': _message(e),
        'attempts': attempts,
        'nextRetryAt': retryable
            ? DateTime.now()
                  .add(Duration(seconds: delaySeconds))
                  .millisecondsSinceEpoch
            : 0,
      });
    } finally {
      _activeJobIds.remove(job.id);
      _uploadBusy = false;
      progress.remove(job.id);
      _wake();
      notifyListeners();
      kick();
    }
  }

  Future<void> retry(String id) async {
    final job = store.job(id);
    if ([
      JobState.rendering,
      JobState.uploading,
      JobState.complete,
    ].contains(job.state)) {
      return;
    }
    await store.updateJob(id, {
      'state': job.outputPath == null
          ? JobState.recorded.name
          : JobState.ready.name,
      'error': null,
      'attempts': 0,
      'nextRetryAt': 0,
    });
  }

  Future<bool> deleteJob(String id) async {
    if (_activeJobIds.contains(id) || _deletingJobIds.contains(id)) {
      return false;
    }
    final job = store.jobs.where((item) => item.id == id).firstOrNull;
    if (job == null ||
        job.state == JobState.rendering ||
        job.state == JobState.uploading) {
      return false;
    }
    _deletingJobIds.add(id);
    notifyListeners();
    try {
      await store.deleteJob(id);
      return true;
    } finally {
      _deletingJobIds.remove(id);
      notifyListeners();
      kick();
    }
  }

  Future<bool> deleteEvent(String id) async {
    if (capturing || _deletingEventIds.contains(id)) return false;
    final eventJobs = store.jobs.where((job) => job.eventId == id);
    if (eventJobs.any(
      (job) =>
          _activeJobIds.contains(job.id) ||
          job.state == JobState.rendering ||
          job.state == JobState.uploading,
    )) {
      return false;
    }
    _deletingEventIds.add(id);
    notifyListeners();
    try {
      await store.deleteEvent(id);
      return true;
    } finally {
      _deletingEventIds.remove(id);
      notifyListeners();
      kick();
    }
  }

  bool _isDeleting(CaptureJob job) =>
      _deletingJobIds.contains(job.id) ||
      _deletingEventIds.contains(job.eventId);

  String _message(Object error) =>
      error.toString().replaceFirst(RegExp(r'^(Bad state: |Exception: )'), '');

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _mediaProgress?.cancel();
    store.removeListener(kick);
    auth.removeListener(kick);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

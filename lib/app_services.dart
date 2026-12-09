import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:uuid/uuid.dart';

import 'data/booth_store.dart';
import 'domain/models.dart';
import 'services/drive_service.dart';
import 'services/google_auth.dart';
import 'services/job_queue.dart';
import 'services/media_engine.dart';
import 'services/video_storage.dart';

class AppServices {
  AppServices(this.store, this.auth, this.media, this.drive, this.queue);
  final BoothStore store;
  final GoogleAuth auth;
  final MediaEngine media;
  final VideoStorage drive;
  final JobQueue queue;

  Future<String> importCapture(
    BoothEvent event,
    String source, {
    RenderRecipe? recipe,
    String? existingSource,
    String? folderId,
    String? folderUrl,
    bool preserveIncomplete = false,
  }) async {
    final selectedRecipe = recipe ?? event.recipe;
    final error = selectedRecipe.validate();
    if (error != null) throw StateError(error);
    final info = await media.probe(source);
    final incomplete =
        info.durationMs + 34 <
        selectedRecipe.sourceMs + selectedRecipe.trimStartMs;
    if (incomplete && !preserveIncomplete) {
      throw StateError(
        'Video terlalu pendek. Dibutuhkan ${secondsLabel(selectedRecipe.sourceMs + selectedRecipe.trimStartMs)}.',
      );
    }
    final id = const Uuid().v4();
    final now = DateTime.now();
    final code =
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}-${id.substring(0, 4).toUpperCase()}';
    String localPath;
    if (existingSource != null) {
      localPath = existingSource;
    } else {
      final bytes = await File(source).length();
      if (await media.freeBytes(store.root.path) < bytes + 100 * 1024 * 1024) {
        throw StateError(
          'Ruang penyimpanan tidak cukup untuk menyimpan rekaman.',
        );
      }
      localPath = await store.importFile(source, 'captures/$id/source.mp4');
    }
    final slot = folderId == null
        ? await store.reserveSlot(event.id, id)
        : null;
    final sourceWarnings = <String>[
      if (info.frameRate > 0 &&
          info.frameRate < selectedRecipe.minimumCaptureFps())
        'Sumber ${info.frameRate.toStringAsFixed(0)} fps; bagian slow dapat terlihat kurang halus.',
      if (info.width > 0 &&
          info.height > 0 &&
          (info.width < selectedRecipe.width ||
              info.height < selectedRecipe.height))
        'Sumber ${info.width} × ${info.height}; hasil ${selectedRecipe.resolutionLabel} akan diperbesar tanpa menambah detail.',
    ];
    await store.addJob(
      CaptureJob({
        'id': id,
        'eventId': event.id,
        'eventName': event.name,
        'code': code,
        'createdAt': now.toIso8601String(),
        'sourcePath': localPath,
        'recipe': selectedRecipe.toJson(),
        'state': incomplete
            ? JobState.renderFailed.name
            : JobState.recorded.name,
        'incomplete': incomplete,
        'sourceDurationMs': info.durationMs,
        'error': incomplete
            ? 'Rekaman terputus sebelum durasi preset terpenuhi. Klip asli sudah disimpan; gunakan Bagikan rekaman asli untuk mengambilnya, lalu rekam ulang.'
            : null,
        'folderId': folderId ?? slot?.folderId,
        'folderUrl': folderUrl ?? slot?.url,
        'captureFrameRate': info.frameRate,
        'sourceWarning': sourceWarnings.isEmpty
            ? null
            : sourceWarnings.join(' '),
      }),
    );
    return id;
  }
}

class ServicesScope extends InheritedWidget {
  const ServicesScope({
    super.key,
    required this.services,
    required super.child,
  });
  final AppServices services;
  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServicesScope>()!.services;
  @override
  bool updateShouldNotify(ServicesScope oldWidget) =>
      services != oldWidget.services;
}

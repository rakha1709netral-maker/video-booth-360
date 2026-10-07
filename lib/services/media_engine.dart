import 'package:flutter/services.dart';

import '../data/booth_store.dart';
import '../domain/models.dart';

class MediaInfo {
  MediaInfo(Json data)
    : durationMs = (data['durationMs'] as num).toInt(),
      width = (data['width'] as num?)?.toInt() ?? 0,
      height = (data['height'] as num?)?.toInt() ?? 0,
      frameRate = (data['frameRate'] as num?)?.toDouble() ?? 0;
  final int durationMs;
  final int width;
  final int height;
  final double frameRate;
}

class MediaEngine {
  static const channel = MethodChannel('id.booth360/media');
  static const events = EventChannel('id.booth360/media_progress');
  Stream<Json> get progress => events.receiveBroadcastStream().map(
    (e) => Map<String, dynamic>.from(e as Map),
  );

  Future<MediaInfo> probe(String path) async => MediaInfo(
    Map<String, dynamic>.from(
      (await channel.invokeMethod<Map>('probe', {'path': path}))!,
    ),
  );

  Future<int> freeBytes(String path) async =>
      (await channel.invokeMethod<num>('freeBytes', {'path': path}))!.toInt();

  Future<MediaInfo> render(BoothStore store, CaptureJob job) async {
    final recipe = job.recipe;
    final error = recipe.validate();
    if (error != null) throw StateError(error);
    final source = store.file(job.sourcePath);
    if (!await source.exists()) throw StateError('Klip asli tidak ditemukan.');
    final info = await probe(source.path);
    // A camera may stop a few frames after its timer. Never silently render a truncated recording.
    if (info.durationMs + 34 < recipe.sourceMs + recipe.trimStartMs) {
      throw StateError(
        'Rekaman ${secondsLabel(info.durationMs)} terlalu pendek untuk preset ${secondsLabel(recipe.sourceMs + recipe.trimStartMs)}.',
      );
    }
    final output = store.file('captures/${job.id}/result.mp4');
    final temporary = store.file('captures/${job.id}/render.partial.mp4');
    await output.parent.create(recursive: true);
    final estimatedBitrate = switch (recipe.width) {
      720 => 8000000,
      2160 => 32000000,
      _ => 16000000,
    };
    final estimatedBytes =
        recipe.outputSeconds *
            estimatedBitrate /
            8 *
            (recipe.boomerang ? 3 : 1) +
        100 * 1024 * 1024;
    if (await freeBytes(output.parent.path) < estimatedBytes) {
      throw StateError('Ruang penyimpanan tidak cukup untuk render.');
    }
    if (await temporary.exists()) await temporary.delete();
    final nativeRecipe = recipe.toJson();
    for (final key in ['musicPath', 'framePath']) {
      final relative = nativeRecipe[key] as String?;
      if (relative != null) {
        final asset = store.file(relative);
        if (!await asset.exists()) {
          throw StateError('Aset event tidak ditemukan: $key.');
        }
        nativeRecipe[key] = asset.path;
      }
    }
    await channel.invokeMethod<void>('render', {
      'jobId': job.id,
      'sourcePath': source.path,
      'outputPath': temporary.path,
      'recipe': nativeRecipe,
    });
    final result = await probe(temporary.path);
    if ((result.durationMs - recipe.outputMs).abs() >
        (1000 / recipe.fps).ceil()) {
      throw StateError(
        'Durasi hasil tidak cocok dengan preset (${result.durationMs} ms / ${recipe.outputMs} ms).',
      );
    }
    if (result.width != recipe.width || result.height != recipe.height) {
      throw StateError(
        'Resolusi hasil tidak cocok dengan profil event (${result.width} x ${result.height}).',
      );
    }
    if (await output.exists()) await output.delete();
    await temporary.rename(output.path);
    return result;
  }

  Future<void> cancel() => channel.invokeMethod<void>('cancel');
}

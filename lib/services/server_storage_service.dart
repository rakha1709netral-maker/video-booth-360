import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../data/booth_store.dart';
import '../domain/models.dart';
import 'drive_service.dart';
import 'video_storage.dart';

class ServerStorageService implements VideoStorage {
  ServerStorageService({http.Client? client, String? baseUrl})
    : client = client ?? http.Client(),
      baseUrl = (baseUrl ??
              const String.fromEnvironment(
                'VIDEO_SERVER_URL',
                defaultValue: 'https://booth.rakhayuda.my.id',
              ))
          .replaceFirst(RegExp(r'/$'), '');

  final http.Client client;
  final String baseUrl;
  static const chunkSize = 4 * 1024 * 1024;

  Uri _uri(String path) => Uri.parse('$baseUrl$path');

  Future<Json> _json(http.Response response) async {
    Json body = {};
    try {
      body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body) as Json;
    } catch (_) {
      /* Keep the status-based message. */
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw DriveFailure(
        body['error'] as String? ??
            'Server video gagal merespons (${response.statusCode}).',
        retryable: response.statusCode >= 500 || response.statusCode == 408,
      );
    }
    return body;
  }

  Map<String, String> _eventHeaders(String eventId) => {
    'X-Booth-Event-Token': eventId,
    'Accept': 'application/json',
  };

  @override
  Future<void> prepareEvent(BoothStore store, String eventId) async {
    final event = store.event(eventId);
    await store.updateEvent(eventId, {
      'folderId': event.id,
      'folderUrl': '$baseUrl/e/${event.id}',
      'driveEmail': 'server',
    });
  }

  @override
  Future<void> prepareSlots(
    BoothStore store,
    String eventId, {
    int count = 5,
  }) async {
    final event = store.event(eventId);
    if (!event.driveReady) await prepareEvent(store, eventId);
    final response = await client
        .post(
          _uri('/api/v1/slots'),
          headers: {..._eventHeaders(eventId), 'Content-Type': 'application/json'},
          body: jsonEncode({'count': count}),
        )
        .timeout(const Duration(seconds: 30));
    final body = await _json(response);
    for (final raw in (body['slots'] as List? ?? const [])) {
      final slot = Map<String, dynamic>.from(raw as Map);
      await store.addSlot(
        SessionSlot(
          id: slot['id'] as String,
          eventId: eventId,
          folderId: slot['id'] as String,
          url: slot['url'] as String,
        ),
      );
    }
  }

  Future<void> _ensureSlot(BoothStore store, CaptureJob job) async {
    if (job.folderId != null) return;
    var slot = await store.reserveSlot(job.eventId, job.id);
    if (slot == null) {
      await prepareSlots(store, job.eventId, count: 1);
      slot = await store.reserveSlot(job.eventId, job.id);
    }
    if (slot == null) throw const DriveFailure('Slot video belum tersedia.');
    await store.updateJob(job.id, {
      'folderId': slot.folderId,
      'folderUrl': slot.url,
    });
  }

  @override
  Future<void> upload(
    BoothStore store,
    String jobId,
    void Function(double) onProgress,
  ) async {
    var job = store.job(jobId);
    await _ensureSlot(store, job);
    job = store.job(jobId);
    final outputPath = job.outputPath;
    final slot = job.folderId;
    if (outputPath == null) throw const DriveFailure('Render video belum selesai.');
    if (slot == null) throw const DriveFailure('Slot video belum tersedia.');
    final file = store.file(outputPath);
    if (!await file.exists()) throw const DriveFailure('File video tidak ditemukan.');
    final size = await file.length();
    var offset = 0;
    while (offset < size) {
      final end = offset + chunkSize > size ? size : offset + chunkSize;
      final bytes = await file.openRead(offset, end).fold<List<int>>(
        <int>[],
        (all, chunk) => all..addAll(chunk),
      );
      final response = await client
          .put(
            _uri('/api/v1/videos/$slot'),
            headers: {
              ..._eventHeaders(job.eventId),
              'Content-Type': 'video/mp4',
              'Content-Length': '${bytes.length}',
              'Content-Range': 'bytes $offset-${end - 1}/$size',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 120));
      if (response.statusCode == 409) {
        final body = await _json(response);
        final received = (body['received'] as num?)?.toInt();
        if (received == null || received <= offset || received > size) {
          throw const DriveFailure('Offset upload server tidak valid.', retryable: true);
        }
        offset = received;
        continue;
      }
      final body = await _json(response);
      offset = end;
      onProgress(offset / size);
      await store.updateJob(jobId, {'uploadedBytes': offset});
      if (body['state'] == 'ready') {
        await store.updateJob(jobId, {
          'state': JobState.complete.name,
          'driveFileId': slot,
          'driveUrl': body['url'] as String? ?? '$baseUrl/v/$slot',
          'uploadedBytes': size,
          'attempts': 0,
          'nextRetryAt': 0,
          'error': null,
        });
      }
    }
    if (store.job(jobId).state != JobState.complete) {
      throw const DriveFailure('Server belum mengonfirmasi video selesai.', retryable: true);
    }
  }
}

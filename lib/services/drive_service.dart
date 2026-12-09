import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../data/booth_store.dart';
import '../domain/models.dart';
import 'google_auth.dart';
import 'video_storage.dart';

class DriveFailure implements Exception {
  const DriveFailure(this.message, {this.retryable = false});
  final String message;
  final bool retryable;
  @override
  String toString() => message;
}

class DriveService implements VideoStorage {
  DriveService(this.credentials, {http.Client? client})
    : client = client ?? http.Client();
  final DriveCredentials credentials;
  final http.Client client;
  static const _api = 'https://www.googleapis.com/drive/v3';
  static const chunkSize = 4 * 1024 * 1024;
  final Map<String, Future<void>> _eventPreparation = {};

  Future<http.Response> request(
    String method,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    var token = await credentials.token();
    for (var attempt = 0; attempt < 2; attempt++) {
      final req = http.Request(method, url)
        ..headers.addAll({'Authorization': 'Bearer $token', ...?headers});
      if (body is String) req.body = body;
      if (body is List<int>) req.bodyBytes = body;
      final response = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 90));
      if (response.statusCode != 401) return response;
      if (attempt == 0) token = await credentials.token(invalidToken: token);
    }
    throw const DriveAuthRequired();
  }

  Json decode(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String message = 'Google Drive gagal merespons (${response.statusCode}).';
      try {
        message =
            (jsonDecode(response.body) as Json)['error']['message'] as String;
      } catch (_) {
        /* Keep status-based message. */
      }
      throw DriveFailure(
        message,
        retryable:
            response.statusCode >= 500 ||
            response.statusCode == 429 ||
            response.statusCode == 408 ||
            (response.statusCode == 403 &&
                response.body.toLowerCase().contains('ratelimit')),
      );
    }
    return response.body.isEmpty ? {} : jsonDecode(response.body) as Json;
  }

  Future<String> generateId() async =>
      (decode(
                    await request(
                      'GET',
                      Uri.parse('$_api/files/generateIds?count=1&space=drive'),
                    ),
                  )['ids']
                  as List)
              .single
          as String;

  Future<Json?> metadata(String id) async {
    final response = await request(
      'GET',
      Uri.parse('$_api/files/$id').replace(
        queryParameters: {
          'fields': 'id,mimeType,webViewLink,size,md5Checksum,trashed,permissions(type,role),capabilities(canAddChildren)',
        },
      ),
    );
    if (response.statusCode == 404) return null;
    return decode(response);
  }

  void checkAccount(BoothEvent event) {
    if (credentials.email == null) throw const DriveAuthRequired();
    if (event.driveEmail != null && credentials.email != event.driveEmail) {
      throw DriveFailure(
        'Event ini terhubung ke ${event.driveEmail}. Masuk menggunakan akun tersebut.',
      );
    }
  }

  @override
  Future<void> prepareEvent(BoothStore store, String eventId) async {
    final pending = _eventPreparation[eventId];
    if (pending != null) return pending;
    final operation = _prepareEvent(store, eventId);
    _eventPreparation[eventId] = operation;
    try {
      await operation;
    } finally {
      _eventPreparation.remove(eventId);
    }
  }

  Future<void> _prepareEvent(BoothStore store, String eventId) async {
    var event = store.event(eventId);
    checkAccount(event);
    var id = event.folderId;
    if (id == null) {
      id = await generateId();
      await store.updateEvent(eventId, {
        'folderId': id,
        'driveEmail': credentials.email,
      });
      event = store.event(eventId);
    }
    var meta = await metadata(id);
    if (meta == null) {
      decode(
        await request(
          'POST',
          Uri.parse('$_api/files'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'id': id,
            'name': '360 • ${event.name}',
            'mimeType': 'application/vnd.google-apps.folder',
            'appProperties': {'boothEventId': event.id},
          }),
        ),
      );
    } else if (meta['trashed'] == true ||
        meta['mimeType'] != 'application/vnd.google-apps.folder') {
      throw const DriveFailure('Folder event sudah dihapus atau tidak valid.');
    }
    final permissions = meta?['permissions'] as List? ?? [];
    if (!permissions.any(
      (p) => p['type'] == 'anyone' && p['role'] == 'reader',
    )) {
      decode(
        await request(
          'POST',
          Uri.parse('$_api/files/$id/permissions'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'type': 'anyone',
            'role': 'reader',
            'allowFileDiscovery': false,
          }),
        ),
      );
    }
    meta = await metadata(id);
    final url = meta?['webViewLink'] as String?;
    if (url == null ||
        !(meta?['permissions'] as List? ?? []).any(
          (p) => p['type'] == 'anyone' && p['role'] == 'reader',
        )) {
      throw const DriveFailure(
        'Akses publik folder belum berhasil diverifikasi.',
      );
    }
    await store.updateEvent(eventId, {'folderUrl': url});
  }

  @override
  Future<void> prepareSlots(
    BoothStore store,
    String eventId, {
    int count = 5,
  }) async {
    if (!store.event(eventId).driveReady) await prepareEvent(store, eventId);
    final event = store.event(eventId);
    checkAccount(event);
    for (var i = 0; i < count; i++) {
      final slotId = const Uuid().v4();
      final result = decode(
        await request(
          'POST',
          Uri.parse('$_api/files?fields=id,webViewLink'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': 'Sesi ${slotId.substring(0, 8).toUpperCase()}',
            'mimeType': 'application/vnd.google-apps.folder',
            'parents': [event.folderId],
            'appProperties': {'boothSlotId': slotId},
          }),
        ),
      );
      final url = result['webViewLink'] as String?;
      if (url == null) {
        throw const DriveFailure('Tautan folder sesi belum tersedia.');
      }
      await store.addSlot(
        SessionSlot(
          id: slotId,
          eventId: eventId,
          folderId: result['id'] as String,
          url: url,
        ),
      );
    }
  }

  Future<void> ensureJobFolder(BoothStore store, CaptureJob job) async {
    if (job.folderId != null) return;
    var slot = await store.reserveSlot(job.eventId, job.id);
    if (slot == null) {
      await prepareSlots(store, job.eventId, count: 1);
      slot = await store.reserveSlot(job.eventId, job.id);
    }
    if (slot == null) throw const DriveFailure('Folder sesi belum tersedia.');
    await store.updateJob(job.id, {
      'folderId': slot.folderId,
      'folderUrl': slot.url,
    });
    // A meaningful filename lets guests identify their session in the public event folder.
    decode(
      await request(
        'PATCH',
        Uri.parse('$_api/files/${slot.folderId}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'name': 'Sesi ${job.code}'}),
      ),
    );
  }

  @override
  Future<void> upload(
    BoothStore store,
    String jobId,
    void Function(double) onProgress,
  ) async {
    var job = store.job(jobId);
    checkAccount(store.event(job.eventId));
    await ensureJobFolder(store, job);
    job = store.job(jobId);
    final outputPath = job.outputPath;
    if (outputPath == null) {
      throw const DriveFailure('Render video belum selesai.');
    }
    final file = store.file(outputPath);
    if (!await file.exists()) {
      throw const DriveFailure('File video hasil tidak ditemukan.');
    }
    final size = await file.length();
    final checksum = (await md5.bind(file.openRead()).first).toString();
    var fileId = job.driveFileId;
    if (fileId == null) {
      fileId = await generateId();
      await store.updateJob(jobId, {'driveFileId': fileId});
    }
    final existing = await metadata(fileId);
    if (existing != null) {
      await _finish(store, jobId, existing, size, checksum);
      onProgress(1);
      return;
    }
    var session = job.uploadUri;
    var offset = 0;
    if (session != null) {
      final check = await request(
        'PUT',
        _uploadUri(session),
        headers: {'Content-Range': 'bytes */$size', 'Content-Length': '0'},
      );
      if (check.statusCode == 200 || check.statusCode == 201) {
        await _finish(
          store,
          jobId,
          (await metadata(fileId)) ?? decode(check),
          size,
          checksum,
        );
        onProgress(1);
        return;
      }
      if (check.statusCode == 308) {
        offset = acknowledgedBytes(check.headers['range']);
      } else if (check.statusCode == 404 || check.statusCode == 410) {
        session = null;
        await store.updateJob(jobId, {'uploadUri': null});
      } else {
        decode(check);
      }
    }
    if (session == null) {
      final start = await request(
        'POST',
        Uri.parse(
          'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id,webViewLink,size,md5Checksum',
        ),
        headers: {
          'Content-Type': 'application/json; charset=UTF-8',
          'X-Upload-Content-Type': 'video/mp4',
          'X-Upload-Content-Length': '$size',
        },
        body: jsonEncode({
          'id': fileId,
          'name': '${job.code}.mp4',
          'mimeType': 'video/mp4',
          'parents': [job.folderId],
          'appProperties': {'boothCaptureId': job.id},
        }),
      );
      if (start.statusCode == 409) {
        final meta = await metadata(fileId);
        if (meta != null) {
          await _finish(store, jobId, meta, size, checksum);
          onProgress(1);
          return;
        }
      }
      decode(start);
      session = start.headers['location'];
      if (session == null) {
        throw const DriveFailure(
          'Google Drive tidak mengembalikan sesi upload.',
          retryable: true,
        );
      }
      _uploadUri(session);
      await store.updateJob(jobId, {'uploadUri': session});
    }
    if (offset < 0 || offset > size) {
      throw const DriveFailure('Posisi resume upload tidak valid.');
    }
    var noProgress = 0;
    while (offset < size) {
      final end = math.min(offset + chunkSize, size);
      final bytes = await file
          .openRead(offset, end)
          .fold<List<int>>([], (a, b) => a..addAll(b));
      final response = await request(
        'PUT',
        _uploadUri(session),
        headers: {
          'Content-Type': 'video/mp4',
          'Content-Range': 'bytes $offset-${end - 1}/$size',
        },
        body: bytes,
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        await _finish(
          store,
          jobId,
          (await metadata(fileId)) ?? decode(response),
          size,
          checksum,
        );
        onProgress(1);
        return;
      }
      if (response.statusCode != 308) {
        decode(response);
      }
      final acknowledged = acknowledgedBytes(response.headers['range']);
      if (acknowledged < offset || acknowledged > end) {
        throw const DriveFailure(
          'Google Drive mengembalikan posisi upload yang tidak valid.',
          retryable: true,
        );
      }
      noProgress = acknowledged == offset ? noProgress + 1 : 0;
      if (noProgress >= 3) {
        throw const DriveFailure(
          'Upload belum menerima data; coba lagi.',
          retryable: true,
        );
      }
      offset = acknowledged;
      onProgress(offset / size);
      await store.updateJob(jobId, {'uploadedBytes': offset});
    }
    final meta = await metadata(fileId);
    if (meta == null) {
      throw const DriveFailure(
        'Upload belum dikonfirmasi selesai oleh Google Drive.',
        retryable: true,
      );
    }
    await _finish(store, jobId, meta, size, checksum);
  }

  static int acknowledgedBytes(String? range) {
    if (range == null) return 0;
    final match = RegExp(r'^bytes=0-(\d+)$').firstMatch(range);
    if (match == null) {
      throw const DriveFailure('Respons resume upload tidak valid.');
    }
    return int.parse(match.group(1)!) + 1;
  }

  Uri _uploadUri(String value) {
    final uri = Uri.parse(value);
    if (uri.scheme != 'https' ||
        !['www.googleapis.com', 'content.googleapis.com'].contains(uri.host)) {
      throw const DriveFailure('Alamat sesi upload tidak valid.');
    }
    return uri;
  }

  Future<void> _finish(
    BoothStore store,
    String id,
    Json metadata,
    int size,
    String checksum,
  ) async {
    if (metadata['trashed'] == true ||
        int.tryParse('${metadata['size']}') != size ||
        metadata['md5Checksum'] != checksum) {
      throw const DriveFailure(
        'Ukuran atau checksum file Drive belum cocok dengan video lokal.',
      );
    }
    final link = metadata['webViewLink'] as String?;
    if (link == null) {
      throw const DriveFailure(
        'Tautan video Drive belum tersedia.',
        retryable: true,
      );
    }
    await store.updateJob(id, {
      'state': JobState.complete.name,
      'driveUrl': link,
      'uploadUri': null,
      'uploadedBytes': size,
      'attempts': 0,
      'nextRetryAt': 0,
      'error': null,
    });
  }
}

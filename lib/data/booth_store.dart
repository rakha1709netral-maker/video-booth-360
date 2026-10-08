import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../domain/models.dart';

class BoothStore extends ChangeNotifier {
  BoothStore(this.db, this.root);
  final Database db;
  final Directory root;
  List<BoothEvent> events = [];
  List<CaptureJob> jobs = [];
  List<SessionSlot> slots = [];

  static Future<BoothStore> open({
    Directory? directory,
    DatabaseFactory? factory,
  }) async {
    final root =
        directory ??
        Directory(
          p.join((await getApplicationSupportDirectory()).path, 'booth360'),
        );
    await root.create(recursive: true);
    final db = await (factory ?? databaseFactory).openDatabase(
      p.join(root.path, 'booth.db'),
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE events (id TEXT PRIMARY KEY, data TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE jobs (id TEXT PRIMARY KEY, event_id TEXT NOT NULL, created_at TEXT NOT NULL, data TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE slots (id TEXT PRIMARY KEY, event_id TEXT NOT NULL, folder_id TEXT NOT NULL UNIQUE, url TEXT NOT NULL, claimed_by TEXT UNIQUE)',
          );
          await db.execute('CREATE INDEX jobs_event ON jobs(event_id)');
          await db.execute(
            'CREATE INDEX slots_available ON slots(event_id, claimed_by)',
          );
        },
      ),
    );
    final store = BoothStore(db, root);
    await store.reload();
    return store;
  }

  File file(String relative) {
    final resolved = p.normalize(p.join(root.path, relative));
    if (!p.isWithin(root.path, resolved)) {
      throw ArgumentError('Lokasi media tidak valid.');
    }
    return File(resolved);
  }

  Future<String> importFile(String source, String relative) async {
    final destination = file(relative);
    await destination.parent.create(recursive: true);
    await File(source).copy(destination.path);
    return relative;
  }

  Future<void> reload() async {
    events =
        (await db.query('events'))
            .map(
              (r) =>
                  BoothEvent.fromJson(jsonDecode(r['data'] as String) as Json),
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    jobs = (await db.query(
      'jobs',
      orderBy: 'created_at DESC',
    )).map((r) => CaptureJob(jsonDecode(r['data'] as String) as Json)).toList();
    slots = (await db.query(
      'slots',
      orderBy: 'id ASC',
    )).map(SessionSlot.fromRow).toList();
    notifyListeners();
  }

  BoothEvent event(String id) => events.firstWhere((e) => e.id == id);
  CaptureJob job(String id) => jobs.firstWhere((j) => j.id == id);
  int availableSlots(String eventId) =>
      slots.where((s) => s.eventId == eventId && s.claimedBy == null).length;

  Future<void> saveEvent(BoothEvent event) async {
    await db.insert('events', {
      'id': event.id,
      'data': jsonEncode(event.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await reload();
  }

  Future<void> updateEvent(String id, Json changes) async {
    await db.transaction((txn) async {
      final row = (await txn.query(
        'events',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      final data = jsonDecode(row['data'] as String) as Json;
      await txn.update(
        'events',
        {
          'data': jsonEncode({...data, ...changes}),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    await reload();
  }

  Future<void> addJob(CaptureJob job) async {
    await db.insert('jobs', {
      'id': job.id,
      'event_id': job.eventId,
      'created_at': job.createdAt.toIso8601String(),
      'data': jsonEncode(job.data),
    });
    await reload();
  }

  Future<void> updateJob(String id, Json changes) async {
    await db.transaction((txn) async {
      final row = (await txn.query(
        'jobs',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      final data = jsonDecode(row['data'] as String) as Json;
      await txn.update(
        'jobs',
        {
          'data': jsonEncode({...data, ...changes}),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    await reload();
  }

  Future<void> deleteJob(String id) async {
    CaptureJob? removed;
    await db.transaction((txn) async {
      final rows = await txn.query('jobs', where: 'id = ?', whereArgs: [id]);
      if (rows.isEmpty) return;
      removed = CaptureJob(jsonDecode(rows.single['data'] as String) as Json);
      if ([JobState.rendering, JobState.uploading].contains(removed!.state)) {
        throw StateError('Video sedang diproses dan belum bisa dihapus.');
      }
      await txn.delete('jobs', where: 'id = ?', whereArgs: [id]);
      if (removed!.driveFileId == null) {
        await txn.update(
          'slots',
          {'claimed_by': null},
          where: 'claimed_by = ?',
          whereArgs: [id],
        );
      }
    });
    final deleted = removed;
    if (deleted == null) return;
    try {
      await _deleteUnreferencedFiles({
        deleted.sourcePath,
        if (deleted.outputPath != null) deleted.outputPath!,
        'captures/$id/result.mp4',
        'captures/$id/render.partial.mp4',
        'captures/$id/render.partial.mp4.forward.mp4',
        'captures/$id/render.partial.mp4.reverse.mp4',
      });
      await _deleteEmptyCaptureDirectory(id);
    } finally {
      await reload();
    }
  }

  Future<void> deleteEvent(String id) async {
    BoothEvent? removedEvent;
    List<CaptureJob>? removedJobs;
    await db.transaction((txn) async {
      final eventRows = await txn.query(
        'events',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (eventRows.isEmpty) return;
      removedEvent = BoothEvent.fromJson(
        jsonDecode(eventRows.single['data'] as String) as Json,
      );
      final jobRows = await txn.query(
        'jobs',
        where: 'event_id = ?',
        whereArgs: [id],
      );
      final eventJobs = jobRows
          .map((row) => CaptureJob(jsonDecode(row['data'] as String) as Json))
          .toList();
      removedJobs = eventJobs;
      if (eventJobs.any(
        (job) =>
            job.state == JobState.rendering || job.state == JobState.uploading,
      )) {
        throw StateError('Event memiliki video yang sedang diproses.');
      }
      await txn.delete('jobs', where: 'event_id = ?', whereArgs: [id]);
      await txn.delete('slots', where: 'event_id = ?', whereArgs: [id]);
      await txn.delete('events', where: 'id = ?', whereArgs: [id]);
    });
    final deletedEvent = removedEvent;
    final deletedJobs = removedJobs;
    if (deletedEvent == null || deletedJobs == null) return;
    final files = <String>{
      if (deletedEvent.recipe.musicPath != null) deletedEvent.recipe.musicPath!,
      if (deletedEvent.recipe.framePath != null) deletedEvent.recipe.framePath!,
      for (final job in deletedJobs) ...[
        job.sourcePath,
        if (job.outputPath != null) job.outputPath!,
        'captures/${job.id}/result.mp4',
        'captures/${job.id}/render.partial.mp4',
        'captures/${job.id}/render.partial.mp4.forward.mp4',
        'captures/${job.id}/render.partial.mp4.reverse.mp4',
      ],
    };
    try {
      await _deleteUnreferencedFiles(files);
      for (final job in deletedJobs) {
        await _deleteEmptyCaptureDirectory(job.id);
      }
    } finally {
      await reload();
    }
  }

  Future<void> _deleteUnreferencedFiles(Set<String> candidates) async {
    final rows = await db.query('jobs', columns: ['data']);
    final referenced = <String>{};
    for (final row in rows) {
      final data = jsonDecode(row['data'] as String) as Json;
      referenced.add(data['sourcePath'] as String);
      final output = data['outputPath'] as String?;
      if (output != null) referenced.add(output);
      final recipe = RenderRecipe.fromJson(
        Map<String, dynamic>.from(data['recipe'] as Map),
      );
      if (recipe.musicPath != null) referenced.add(recipe.musicPath!);
      if (recipe.framePath != null) referenced.add(recipe.framePath!);
    }
    final eventRows = await db.query('events', columns: ['data']);
    for (final row in eventRows) {
      final event = BoothEvent.fromJson(
        jsonDecode(row['data'] as String) as Json,
      );
      final music = event.recipe.musicPath;
      final frame = event.recipe.framePath;
      if (music != null) referenced.add(music);
      if (frame != null) referenced.add(frame);
    }
    for (final relative in candidates.difference(referenced)) {
      final media = file(relative);
      if (await media.exists()) await media.delete();
    }
  }

  Future<void> _deleteEmptyCaptureDirectory(String id) async {
    final directory = Directory(file('captures/$id/source.mp4').parent.path);
    if (await directory.exists() && await directory.list().isEmpty) {
      await directory.delete();
    }
  }

  Future<void> addSlot(SessionSlot slot) async {
    await db.insert(
      'slots',
      slot.toRow(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await reload();
  }

  Future<SessionSlot?> reserveSlot(String eventId, String captureId) async {
    final slot = await db.transaction((txn) async {
      final existing = await txn.query(
        'slots',
        where: 'claimed_by = ?',
        whereArgs: [captureId],
        limit: 1,
      );
      if (existing.isNotEmpty) return SessionSlot.fromRow(existing.single);
      final rows = await txn.query(
        'slots',
        where: 'event_id = ? AND claimed_by IS NULL',
        whereArgs: [eventId],
        limit: 1,
        orderBy: 'id ASC',
      );
      if (rows.isEmpty) return null;
      final item = SessionSlot.fromRow(rows.single);
      await txn.update(
        'slots',
        {'claimed_by': captureId},
        where: 'id = ? AND claimed_by IS NULL',
        whereArgs: [item.id],
      );
      return SessionSlot(
        id: item.id,
        eventId: item.eventId,
        folderId: item.folderId,
        url: item.url,
        claimedBy: captureId,
      );
    });
    await reload();
    return slot;
  }

  Future<void> recoverInterruptedJobs() async {
    for (final job in List<CaptureJob>.from(jobs)) {
      if (job.state == JobState.rendering) {
        await updateJob(job.id, {
          'state': JobState.recorded.name,
          'error': 'Render terputus; dijadwalkan ulang.',
        });
      } else if (job.state == JobState.uploading) {
        await updateJob(job.id, {'state': JobState.ready.name, 'error': null});
      }
    }
  }

  Future<void> close() async {
    await db.close();
    dispose();
  }
}

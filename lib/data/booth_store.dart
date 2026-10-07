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

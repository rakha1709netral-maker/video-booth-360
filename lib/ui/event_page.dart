import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../domain/models.dart';
import 'capture_page.dart';
import 'event_editor.dart';
import 'home_page.dart';
import 'review_page.dart';
import 'widgets.dart';

class EventPage extends StatefulWidget {
  const EventPage({super.key, required this.eventId});
  final String eventId;
  @override
  State<EventPage> createState() => _EventPageState();
}

class _EventPageState extends State<EventPage> {
  bool preparing = false;
  bool importing = false;
  @override
  Widget build(BuildContext context) {
    final app = ServicesScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app.store, app.queue, app.auth]),
      builder: (context, _) {
        final event = app.store.events
            .where((item) => item.id == widget.eventId)
            .firstOrNull;
        if (event == null) {
          return const Scaffold(
            body: Center(child: Text('Event sudah dihapus.')),
          );
        }
        final jobs = app.store.jobs
            .where((j) => j.eventId == event.id)
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(event.name),
            actions: [
              IconButton(
                tooltip: 'Edit event',
                icon: const Icon(Icons.tune),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EventEditor(event: event),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Hapus event dan video lokal',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deleteEvent(app, event, jobs.length),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2C3C2C), panelColor],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.threesixty, color: lime),
                        SizedBox(width: 10),
                        Text(
                          'BOOTH SIAP',
                          style: TextStyle(
                            letterSpacing: 2,
                            fontSize: 11,
                            color: lime,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    PatternStrip(event.recipe),
                    const SizedBox(height: 20),
                    Text(
                      '${event.recipe.resolutionLabel} · ${event.countdownSeconds} detik countdown · kamera ${event.captureFps} fps',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tekan remote saat angka ${event.cueAtSeconds}.',
                      style: const TextStyle(color: Colors.white54),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              DurationSummary(event.recipe),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: app.queue.rendering
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CapturePage(event: event),
                        ),
                      ),
                icon: const Icon(Icons.videocam_rounded),
                label: Text(
                  app.queue.rendering
                      ? 'Menunggu render selesai…'
                      : 'Mulai booth',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: importing ? null : () => _import(app, event),
                icon: const Icon(Icons.video_file_outlined),
                label: Text(
                  importing ? 'Menyalin video…' : 'Impor video dari HP',
                ),
              ),
              const SectionTitle('Aset event'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      _asset(
                        Icons.music_note,
                        'Musik',
                        event.recipe.musicPath == null
                            ? 'Belum dipilih'
                            : 'MP3 siap · mulai ${secondsLabel(event.recipe.musicStartMs)}',
                      ),
                      const Divider(height: 24),
                      _asset(
                        Icons.crop_portrait,
                        'Frame',
                        event.recipe.framePath == null
                            ? 'Tanpa frame'
                            : 'PNG transparan siap',
                      ),
                    ],
                  ),
                ),
              ),
              const SectionTitle(
                'Ambil hasil lewat QR',
                subtitle: 'Folder publik di Google Drive operator.',
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            event.driveReady
                                ? Icons.cloud_done_outlined
                                : Icons.cloud_outlined,
                            color: lime,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              event.driveReady
                                  ? '${app.store.availableSlots(event.id)} folder sesi siap'
                                  : 'Siapkan Drive sebelum event',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'QR sesi membuka folder tempat video akan muncul. QR langsung ke video tersedia setelah unggah selesai.',
                        style: TextStyle(color: Colors.white60, height: 1.5),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.tonalIcon(
                        onPressed: preparing ? null : () => _prepare(app),
                        icon: preparing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add_to_drive),
                        label: Text(
                          preparing
                              ? 'Menyiapkan folder…'
                              : event.driveReady
                              ? 'Siapkan 5 QR sesi lagi'
                              : 'Hubungkan & siapkan 5 QR sesi',
                        ),
                      ),
                      if (event.folderUrl != null)
                        TextButton.icon(
                          onPressed: () => showQr(
                            context,
                            url: event.folderUrl!,
                            title: 'Semua hasil event',
                            subtitle: 'Siapa saja yang memiliki link dapat melihat seluruh video event ini.',
                          ),
                          icon: const Icon(Icons.qr_code),
                          label: const Text('QR folder event'),
                        ),
                    ],
                  ),
                ),
              ),
              SectionTitle('Hasil sesi', subtitle: '${jobs.length} video'),
              if (jobs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Hasil sesi pertama akan tampil di sini.',
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
              for (final job in jobs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: JobTile(
                    job: job,
                    progress: app.queue.progress[job.id],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _asset(IconData icon, String label, String value) => Row(
    children: [
      Icon(icon, color: Colors.white60),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            Text(
              value,
              style: const TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ],
        ),
      ),
    ],
  );

  Future<void> _prepare(AppServices app) async {
    setState(() => preparing = true);
    try {
      if (app.auth.email == null) await app.auth.connect();
      await app.drive.prepareSlots(app.store, widget.eventId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Folder publik dan QR sesi siap.')),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => preparing = false);
    }
  }

  Future<void> _deleteEvent(
    AppServices app,
    BoothEvent event,
    int videoCount,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus event ini?'),
        content: Text(
          'Event “${event.name}”, $videoCount sesi, rekaman asli, hasil render, dan aset musik/frame lokal akan dihapus dari HP.'
          '\n\nFolder, video, dan QR yang sudah tersimpan di Google Drive tidak ikut terhapus.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus event'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final deleted = await app.queue.deleteEvent(event.id);
      if (!mounted) return;
      if (deleted) {
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Selesaikan rekam, render, atau upload event ini sebelum menghapusnya.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _import(AppServices app, BoothEvent event) async {
    setState(() => importing = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['mp4', 'mov'],
      );
      final path = picked?.path;
      if (path == null) return;
      final id = await app.importCapture(event, path);
      if (mounted) {
        await Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => ReviewPage(jobId: id)));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }
}

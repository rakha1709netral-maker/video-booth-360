import 'package:flutter/material.dart';

import '../app_services.dart';
import '../domain/models.dart';
import 'event_editor.dart';
import 'event_page.dart';
import 'review_page.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final app = ServicesScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app.store, app.auth, app.queue]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              const Icon(Icons.camera_rounded, color: lime),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  ['ARFAKA 360', 'Antrean hasil', 'Pengaturan'][tab],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            if (tab == 0)
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: Chip(
                  label: Text('${app.store.events.length} EVENT'),
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
        body: switch (tab) {
          0 => _events(app),
          1 => _jobs(app),
          _ => _settings(app),
        },
        floatingActionButton: tab == 0 && app.store.events.isNotEmpty
            ? FloatingActionButton.extended(
                onPressed: _createEvent,
                icon: const Icon(Icons.add),
                label: const Text('Buat event'),
              )
            : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (value) => setState(() => tab = value),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.auto_awesome_mosaic_outlined),
              selectedIcon: Icon(Icons.auto_awesome_mosaic),
              label: 'Event',
            ),
            NavigationDestination(
              icon: Icon(Icons.cloud_upload_outlined),
              selectedIcon: Icon(Icons.cloud_upload),
              label: 'Antrean',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_rounded),
              label: 'Pengaturan',
            ),
          ],
        ),
      ),
    );
  }

  void _createEvent() =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const EventEditor()));

  Widget _events(AppServices app) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
    children: [
      Container(
        padding: const EdgeInsets.all(12),
        margin: const EdgeInsets.only(bottom: 24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: ClipRect(
          child: Align(
            heightFactor: .76,
            child: Image.asset(
              'assets/brand/arfaka-logo.png',
              width: double.infinity,
              fit: BoxFit.fitWidth,
              semanticLabel: 'Arfaka Visual Studio',
            ),
          ),
        ),
      ),
      Text(
        'Siap untuk putaran\nberikutnya.',
        style: Theme.of(context).textTheme.headlineLarge,
      ),
      const SizedBox(height: 12),
      const Text(
        'Satu event. Semua momen tersimpan.',
        style: TextStyle(color: Colors.white60),
      ),
      if (app.store.events.isEmpty)
        EmptyState(
          verticalPadding: 20,
          icon: Icons.threesixty_rounded,
          title: 'Mulai dari event pertama',
          description: 'Atur pola gerak video, musik, dan frame. Kamu bisa merekam meski sedang offline.',
          action: FilledButton.icon(
            onPressed: _createEvent,
            icon: const Icon(Icons.add),
            label: const Text('Buat event'),
          ),
        ),
      for (final event in app.store.events)
        Padding(
          padding: const EdgeInsets.only(top: 20),
          child: Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EventPage(eventId: event.id),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            event.name,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        const Icon(Icons.arrow_outward_rounded, color: lime),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${event.createdAt.day}/${event.createdAt.month}/${event.createdAt.year}  ·  ${app.store.jobs.where((j) => j.eventId == event.id).length} video',
                      style: const TextStyle(color: Colors.white54),
                    ),
                    const SizedBox(height: 20),
                    PatternStrip(event.recipe),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text(
                          'Rekam ${secondsLabel(event.recipe.sourceMs)}',
                          style: const TextStyle(color: Colors.white60),
                        ),
                        const Spacer(),
                        Text(
                          'Hasil ${secondsLabel(event.recipe.outputMs)}',
                          style: const TextStyle(
                            color: lime,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 28),
                    Row(
                      children: [
                        Icon(
                          event.driveReady
                              ? Icons.cloud_done_outlined
                              : Icons.phone_android,
                          size: 16,
                          color: event.driveReady ? lime : Colors.white54,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          event.driveReady
                              ? 'Drive terhubung · ${app.store.availableSlots(event.id)} QR siap'
                              : 'Tersimpan lokal',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _jobs(AppServices app) => app.store.jobs.isEmpty
      ? ListView(
          children: const [
            EmptyState(
              icon: Icons.movie_creation_outlined,
              title: 'Belum ada video',
              description:
                  'Hasil rekaman dan progres unggah akan muncul di sini.',
            ),
          ],
        )
      : ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: app.store.jobs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) => JobTile(
            job: app.store.jobs[index],
            progress: app.queue.progress[app.store.jobs[index].id],
          ),
        );

  Widget _settings(AppServices app) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const SectionTitle(
        'Akun Google Drive',
        subtitle: 'Hasil video disimpan di akun operator.',
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.add_to_drive, size: 38, color: lime),
              const SizedBox(height: 16),
              Text(
                app.auth.email ?? 'Belum terhubung',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: app.auth.busy
                    ? null
                    : () async {
                        try {
                          await app.auth.connect();
                          app.queue.kick();
                        } catch (e) {
                          if (mounted) showError(context, e);
                        }
                      },
                icon: const Icon(Icons.login_rounded),
                label: Text(
                  app.auth.busy
                      ? 'Menghubungkan…'
                      : app.auth.email == null
                      ? 'Hubungkan Google'
                      : 'Perbarui izin Google',
                ),
              ),
              if (app.auth.email != null)
                TextButton(
                  onPressed: () async {
                    try {
                      await app.auth.signOut();
                    } catch (e) {
                      if (mounted) showError(context, e);
                    }
                  },
                  child: const Text('Keluar dari Google'),
                ),
              if (!app.auth.configured)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Koneksi Google belum diaktifkan pada build ini. Event, rekam, dan render lokal tetap tersedia.',
                    style: TextStyle(color: Colors.amberAccent, height: 1.5),
                  ),
                ),
            ],
          ),
        ),
      ),
      const SectionTitle('Saat event berlangsung'),
      const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            'Biarkan aplikasi terbuka selama render dan unggah. Jika aplikasi tertutup, antrean akan dipulihkan saat dibuka lagi.\n\nMotor rig dijalankan melalui remote operator ketika tanda countdown muncul.\n\nFolder event dapat dilihat oleh siapa saja yang memiliki link.',
            style: TextStyle(height: 1.6, color: Colors.white70),
          ),
        ),
      ),
      const SectionTitle('Penyimpanan video di HP'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Rekaman asli dan hasil MP4 disimpan di folder privat aplikasi, bukan Galeri. Gunakan Bagikan / simpan MP4 untuk menyalin hasil ke lokasi lain.',
                style: TextStyle(height: 1.5, color: Colors.white70),
              ),
              const SizedBox(height: 12),
              SelectableText(
                '${app.store.root.path}/captures/',
                style: const TextStyle(color: lime, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),
      const Center(
        child: Text(
          'Arfaka Video Booth 360 · 0.2.5',
          style: TextStyle(color: Colors.white38),
        ),
      ),
    ],
  );
}

class JobTile extends StatelessWidget {
  const JobTile({super.key, required this.job, this.progress});
  final CaptureJob job;
  final double? progress;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => ReviewPage(jobId: job.id)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .05),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    job.state == JobState.complete
                        ? Icons.cloud_done
                        : Icons.movie_outlined,
                    color: job.state == JobState.complete
                        ? lime
                        : Colors.white70,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        job.code,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        job.eventName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        job.stateLabel,
                        style: TextStyle(
                          color: job.error == null ? lime : Colors.amberAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Hapus video dari HP',
                  onPressed:
                      job.state == JobState.rendering ||
                          job.state == JobState.uploading
                      ? null
                      : () => _delete(context),
                  icon: const Icon(Icons.delete_outline),
                ),
                const Icon(Icons.chevron_right, color: Colors.white38),
              ],
            ),
            if (progress != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(value: progress),
              ),
          ],
        ),
      ),
    ),
  );

  Future<void> _delete(BuildContext context) async {
    final app = ServicesScope.of(context);
    final hasDriveCopy = job.driveFileId != null || job.driveUrl != null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus video dari HP?'),
        content: Text(
          'Rekaman asli, hasil render, dan sesi ini akan dihapus dari penyimpanan aplikasi.'
          '${hasDriveCopy ? '\n\nVideo yang sudah diunggah dan QR di Google Drive tetap tersedia.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus dari HP'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final deleted = await app.queue.deleteJob(job.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            deleted
                ? 'Video lokal dihapus.'
                : 'Video sedang diproses. Coba hapus lagi setelah selesai.',
          ),
        ),
      );
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }
}

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../app_services.dart';
import '../domain/models.dart';
import 'widgets.dart';

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key, required this.jobId});
  final String jobId;
  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  VideoPlayerController? player;
  String? loadedPath;
  bool loading = false;
  bool working = false;
  String? playbackError;

  Future<void> _load(AppServices app, String path) async {
    if (loading || loadedPath == path) return;
    loading = true;
    loadedPath = path;
    try {
      await player?.dispose();
      final next = VideoPlayerController.file(app.store.file(path));
      player = next;
      await next.initialize();
      await next.setLooping(true);
      playbackError = null;
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() {});
    } catch (e) {
      playbackError = e.toString();
      if (mounted) setState(() {});
    } finally {
      loading = false;
    }
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ServicesScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app.store, app.queue]),
      builder: (context, _) {
        final job = app.store.job(widget.jobId);
        if (job.outputPath != null && loadedPath != job.outputPath) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _load(app, job.outputPath!);
          });
        }
        return Scaffold(
          appBar: AppBar(title: Text('Sesi ${job.code}')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: ColoredBox(
                        color: Colors.black,
                        child: player?.value.isInitialized == true
                            ? GestureDetector(
                                onTap: () {
                                  player!.value.isPlaying
                                      ? player!.pause()
                                      : player!.play();
                                  setState(() {});
                                },
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    SizedBox.expand(
                                      child: FittedBox(
                                        fit: BoxFit.contain,
                                        child: SizedBox(
                                          width: player!.value.size.width,
                                          height: player!.value.size.height,
                                          child: VideoPlayer(player!),
                                        ),
                                      ),
                                    ),
                                    if (!player!.value.isPlaying)
                                      Container(
                                        padding: const EdgeInsets.all(18),
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.black54,
                                        ),
                                        child: const Icon(
                                          Icons.play_arrow_rounded,
                                          size: 46,
                                          color: lime,
                                        ),
                                      ),
                                  ],
                                ),
                              )
                            : Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (job.state == JobState.rendering ||
                                          job.state == JobState.recorded)
                                        const CircularProgressIndicator()
                                      else
                                        const Icon(
                                          Icons.movie_outlined,
                                          size: 54,
                                          color: lime,
                                        ),
                                      const SizedBox(height: 24),
                                      Text(
                                        playbackError ?? job.stateLabel,
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            job.state == JobState.complete
                                ? Icons.cloud_done
                                : Icons.timelapse,
                            color: lime,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              job.stateLabel,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (app.queue.progress[job.id] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: LinearProgressIndicator(
                            value: app.queue.progress[job.id],
                          ),
                        ),
                      if (job.error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            job.error!,
                            style: const TextStyle(
                              color: Colors.amberAccent,
                              height: 1.5,
                            ),
                          ),
                        ),
                      if (job.data['sourceWarning'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            job.data['sourceWarning'] as String,
                            style: const TextStyle(
                              color: Colors.amberAccent,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      Text(
                        'Video hasil ${secondsLabel((job.data['actualDurationMs'] as num?) ?? job.recipe.outputMs)} · ${job.data['actualWidth'] ?? job.recipe.width} × ${job.data['actualHeight'] ?? job.recipe.height} · MP4',
                        style: const TextStyle(color: Colors.white54),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: job.driveUrl == null
                    ? null
                    : () => showQr(
                        context,
                        url: job.driveUrl!,
                        title: 'Video kamu siap',
                        subtitle:
                            'Scan untuk membuka dan mengambil video sesi ${job.code}.',
                      ),
                icon: const Icon(Icons.qr_code_rounded),
                label: Text(
                  job.driveUrl == null
                      ? 'QR video menunggu upload'
                      : 'Tampilkan QR video',
                ),
              ),
              if (job.folderUrl != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: OutlinedButton.icon(
                    onPressed: () => showQr(
                      context,
                      url: job.folderUrl!,
                      title: 'Simpan link sesi kamu',
                      subtitle: job.state == JobState.complete
                          ? 'Video sesi ${job.code} sudah tersedia di folder ini.'
                          : 'Video sesi ${job.code} sedang disiapkan. Folder mungkin masih kosong. Simpan link, lalu buka atau refresh setelah unggah selesai.',
                    ),
                    icon: const Icon(Icons.folder_open_rounded),
                    label: const Text('QR folder sesi · ambil nanti'),
                  ),
                ),
              if ((job.state == JobState.renderFailed &&
                      job.data['incomplete'] != true) ||
                  job.state == JobState.uploadFailed)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        await app.queue.retry(job.id);
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Coba lagi'),
                  ),
                ),
              if (job.outputPath != null || job.data['incomplete'] == true)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final box = context.findRenderObject() as RenderBox?;
                        await SharePlus.instance.share(
                          ShareParams(
                            files: [
                              XFile(
                                app.store
                                    .file(job.outputPath ?? job.sourcePath)
                                    .path,
                              ),
                            ],
                            sharePositionOrigin: box == null
                                ? null
                                : box.localToGlobal(Offset.zero) & box.size,
                          ),
                        );
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                    icon: const Icon(Icons.ios_share),
                    label: Text(
                      job.outputPath == null
                          ? 'Bagikan rekaman asli'
                          : 'Bagikan / simpan MP4',
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: working || job.data['incomplete'] == true
                    ? null
                    : () => _trimVariant(app, job),
                icon: const Icon(Icons.content_cut),
                label: const Text('Buat versi dengan titik awal berbeda'),
              ),
              const SizedBox(height: 10),
              const Text(
                'Rekaman asli tetap tersimpan di aplikasi. Biarkan aplikasi terbuka sampai upload selesai.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _trimVariant(AppServices app, CaptureJob job) async {
    setState(() => working = true);
    try {
      await player?.pause();
      final info = await app.media.probe(app.store.file(job.sourcePath).path);
      final maximum = (info.durationMs - job.recipe.sourceMs).clamp(0, 60000);
      if (maximum < 50) {
        throw StateError(
          'Klip asli tidak mempunyai durasi cadangan untuk menggeser awal.',
        );
      }
      var trim = job.recipe.trimStartMs.toDouble().clamp(
        0.0,
        maximum.toDouble(),
      );
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Geser awal rekaman'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Lewati ${secondsLabel(trim)} di awal. Versi baru tetap memakai pola dan aset sesi ini.',
                ),
                Slider(
                  value: trim,
                  min: 0,
                  max: maximum.toDouble(),
                  onChanged: (v) => setDialogState(() => trim = v),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Render versi baru'),
              ),
            ],
          ),
        ),
      );
      if (accepted != true) return;
      final id = await app.importCapture(
        app.store.event(job.eventId),
        app.store.file(job.sourcePath).path,
        recipe: job.recipe.withChanges({'trimStartMs': trim.round()}),
        existingSource: job.sourcePath,
        folderId: job.folderId,
        folderUrl: job.folderUrl,
      );
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => ReviewPage(jobId: id)),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => working = false);
    }
  }
}

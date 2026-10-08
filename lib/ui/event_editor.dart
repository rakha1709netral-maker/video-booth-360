import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../app_services.dart';
import '../domain/models.dart';
import 'widgets.dart';

class EventEditor extends StatefulWidget {
  const EventEditor({super.key, this.event});
  final BoothEvent? event;
  @override
  State<EventEditor> createState() => _EventEditorState();
}

class _SegmentDraft {
  _SegmentDraft(SpeedSegment segment)
    : duration = TextEditingController(
        text: (segment.sourceMs / 1000).toString(),
      ),
      speed = segment.speed;
  final TextEditingController duration;
  double speed;
}

class _EventEditorState extends State<EventEditor> {
  final form = GlobalKey<FormState>();
  final patternSection = GlobalKey();
  final musicSection = GlobalKey();
  final appearanceSection = GlobalKey();
  final cameraSection = GlobalKey();
  late final TextEditingController name;
  late final TextEditingController musicStart;
  late List<_SegmentDraft> segments;
  late RenderRecipe assets;
  late int countdown;
  late int cue;
  late int captureFps;
  bool saving = false;
  bool importing = false;
  String? musicName;
  VideoPlayerController? musicPlayer;

  @override
  void initState() {
    super.initState();
    assets = widget.event?.recipe ?? RenderRecipe.preset(0);
    name = TextEditingController(text: widget.event?.name ?? '');
    musicStart = TextEditingController(
      text: (assets.musicStartMs / 1000).toString(),
    );
    segments = assets.segments.map(_SegmentDraft.new).toList();
    countdown = widget.event?.countdownSeconds ?? 5;
    cue = widget.event?.cueAtSeconds ?? 3;
    captureFps = widget.event?.captureFps ?? 60;
  }

  int _milliseconds(String value) {
    final number = double.tryParse(value.replaceAll(',', '.'));
    return number != null && number.isFinite ? (number * 1000).round() : 0;
  }

  RenderRecipe get recipe => assets.withChanges({
    'segments': segments
        .map(
          (s) => SpeedSegment(
            sourceMs: _milliseconds(s.duration.text),
            speed: s.speed,
          ).toJson(),
        )
        .toList(),
    'musicStartMs': _milliseconds(musicStart.text),
  });

  void _jumpTo(GlobalKey section) {
    final target = section.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      alignment: .08,
    );
  }

  @override
  void dispose() {
    name.dispose();
    musicStart.dispose();
    for (final s in segments) {
      s.duration.dispose();
    }
    musicPlayer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = ServicesScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.event == null ? 'Buat event' : 'Pengaturan event'),
      ),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Text(
                'Siapkan pola, musik, tampilan, lalu kamera. Durasi video hasil dihitung otomatis.',
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
            ),
            TextFormField(
              controller: name,
              decoration: const InputDecoration(
                labelText: 'Nama event',
                hintText: 'Contoh: Wedding Raka & Alya',
              ),
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Isi nama event.'
                  : null,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.speed_rounded, size: 18),
                  label: const Text('1 Pola'),
                  onPressed: () => _jumpTo(patternSection),
                ),
                ActionChip(
                  avatar: const Icon(Icons.music_note_rounded, size: 18),
                  label: const Text('2 Musik'),
                  onPressed: () => _jumpTo(musicSection),
                ),
                ActionChip(
                  avatar: const Icon(Icons.auto_awesome_outlined, size: 18),
                  label: const Text('3 Tampilan'),
                  onPressed: () => _jumpTo(appearanceSection),
                ),
                ActionChip(
                  avatar: const Icon(Icons.videocam_outlined, size: 18),
                  label: const Text('4 Kamera'),
                  onPressed: () => _jumpTo(cameraSection),
                ),
              ],
            ),
            SectionTitle(
              '1 · Pola kecepatan',
              subtitle: 'Pilih contoh, lalu atur durasi setiap bagian.',
              key: patternSection,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < 3; i++)
                  ActionChip(
                    label: Text(
                      [
                        '2× · slow · 2×',
                        '2× · slow',
                        '2× · slow · 2× · slow',
                      ][i],
                    ),
                    onPressed: () {
                      final previous = segments;
                      setState(
                        () =>
                            segments = RenderRecipe.preset(i).segments
                                .map(_SegmentDraft.new)
                                .toList(),
                      );
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        for (final segment in previous) {
                          segment.duration.dispose();
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < segments.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 17,
                          backgroundColor: segments[i].speed < 1
                              ? lime
                              : Colors.white12,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              color: segments[i].speed < 1
                                  ? canvasColor
                                  : Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            key: ObjectKey(segments[i]),
                            controller: segments[i].duration,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Rekam',
                              suffixText: 'dtk',
                            ),
                            onChanged: (_) => setState(() {}),
                            validator: (v) {
                              final ms = _milliseconds(v ?? '');
                              return ms < 250 || ms > 30000
                                  ? '0,25–30 dtk'
                                  : null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 92,
                          child: DropdownButtonFormField<double>(
                            isExpanded: true,
                            initialValue: segments[i].speed,
                            key: ValueKey(
                              '${identityHashCode(segments[i])}-${segments[i].speed}',
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Speed',
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 16,
                              ),
                            ),
                            items: [.25, .5, 1.0, 2.0, 4.0]
                                .map(
                                  (v) => DropdownMenuItem(
                                    value: v,
                                    child: Text('$v×'),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => segments[i].speed = v!),
                          ),
                        ),
                        if (segments.length > 1)
                          IconButton(
                            tooltip: 'Hapus segmen',
                            onPressed: () {
                              final removed = segments.removeAt(i);
                              setState(() {});
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) => removed.duration.dispose(),
                              );
                            },
                            icon: const Icon(
                              Icons.remove_circle_outline,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (segments.length < 8)
              TextButton.icon(
                onPressed: () => setState(
                  () => segments.add(
                    _SegmentDraft(const SpeedSegment(sourceMs: 2000, speed: 2)),
                  ),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Tambah bagian'),
              ),
            SectionTitle(
              '2 · Musik latar',
              subtitle: 'Lagu dipasang sepanjang video hasil.',
              key: musicSection,
            ),
            OutlinedButton.icon(
              onPressed: importing ? null : () => _pickMusic(app),
              icon: const Icon(Icons.audio_file_outlined),
              label: Text(
                assets.musicPath == null
                    ? 'Impor MP3'
                    : musicName ?? 'Ganti MP3',
              ),
            ),
            if (assets.musicPath != null) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: musicStart,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Mulai lagu pada detik',
                  suffixText: 'dtk',
                ),
                onChanged: (_) => setState(() {}),
                validator: (v) {
                  final parsed = double.tryParse(
                    (v ?? '').replaceAll(',', '.'),
                  );
                  return parsed == null || !parsed.isFinite || parsed < 0
                      ? 'Isi angka nol atau lebih.'
                      : null;
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.volume_up_outlined),
                  Expanded(
                    child: Slider(
                      value: assets.musicVolume,
                      onChanged: (v) => setState(
                        () => assets = assets.withChanges({'musicVolume': v}),
                      ),
                    ),
                  ),
                  Text('${(assets.musicVolume * 100).round()}%'),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ulangi jika lagu terlalu pendek'),
                value: assets.loopMusic,
                onChanged: (v) => setState(
                  () => assets = assets.withChanges({'loopMusic': v}),
                ),
              ),
              DropdownButtonFormField<int>(
                initialValue: assets.fadeMs,
                decoration: const InputDecoration(
                  labelText: 'Fade masuk & keluar',
                ),
                items: [0, 250, 500, 1000, 2000]
                    .map(
                      (v) => DropdownMenuItem(
                        value: v,
                        child: Text(v == 0 ? 'Tanpa fade' : secondsLabel(v)),
                      ),
                    )
                    .toList(),
                onChanged: (v) =>
                    setState(() => assets = assets.withChanges({'fadeMs': v})),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _previewMusic(app),
                      icon: Icon(
                        musicPlayer?.value.isPlaying == true
                            ? Icons.pause
                            : Icons.play_arrow,
                      ),
                      label: const Text('Dengarkan lagu'),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      musicPlayer?.pause();
                      setState(
                        () => assets = assets.withChanges({'musicPath': null}),
                      );
                    },
                    child: const Text('Hapus musik'),
                  ),
                ],
              ),
            ],
            SectionTitle(
              '3 · Tampilan video',
              subtitle: 'Pilih frame PNG dan efek untuk video hasil.',
              key: appearanceSection,
            ),
            if (assets.framePath != null)
              Center(
                child: Container(
                  height: 230,
                  width: 130,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF485052),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Image.file(
                    app.store.file(assets.framePath!),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: importing ? null : () => _pickFrame(app),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: Text(
                assets.framePath == null
                    ? 'Impor PNG transparan'
                    : 'Ganti frame',
              ),
            ),
            if (assets.framePath != null)
              TextButton(
                onPressed: () => setState(
                  () => assets = assets.withChanges({'framePath': null}),
                ),
                child: const Text('Hapus frame'),
              ),
            const SectionTitle('Efek video'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Boomerang · maju lalu mundur'),
              subtitle: const Text(
                'Putar mundur sekali setelah pola selesai. Durasi hasil menjadi dua kali; musik tetap maju.',
              ),
              value: assets.boomerang,
              onChanged: (value) => setState(
                () => assets = assets.withChanges({'boomerang': value}),
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: assets.filter,
              decoration: const InputDecoration(labelText: 'Filter video'),
              items: RenderRecipe.filters.entries
                  .map(
                    (entry) => DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(
                () => assets = assets.withChanges({'filter': value}),
              ),
            ),
            if (assets.filter != 'original') ...[
              const SizedBox(height: 12),
              Text('Kekuatan filter ${(assets.filterStrength * 100).round()}%'),
              Slider(
                value: assets.filterStrength,
                divisions: 20,
                onChanged: (value) => setState(
                  () => assets = assets.withChanges({'filterStrength': value}),
                ),
              ),
            ],
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Efek terlihat pada hasil render. Frame PNG mempertahankan warna aslinya. Boomerang membutuhkan waktu render tambahan; suara kamera hanya ada pada bagian maju.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
            SectionTitle('4 · Kamera & countdown', key: cameraSection),
            DropdownButtonFormField<int>(
              key: ValueKey('resolution-${assets.width}'),
              initialValue: assets.width,
              decoration: const InputDecoration(
                labelText: 'Resolusi video hasil',
              ),
              items: const [
                DropdownMenuItem(value: 720, child: Text('720p · 720 × 1280')),
                DropdownMenuItem(
                  value: 1080,
                  child: Text('1080p · 1080 × 1920'),
                ),
                DropdownMenuItem(value: 2160, child: Text('4K · 2160 × 3840')),
              ],
              onChanged: (width) => setState(() {
                assets = assets.withChanges({
                  'width': width,
                  'height': switch (width) {
                    720 => 1280,
                    2160 => 3840,
                    _ => 1920,
                  },
                });
                if (width == 2160 && captureFps > 30) captureFps = 30;
              }),
            ),
            const SizedBox(height: 12),
            const Text(
              '4K memakai 30 fps saat dipilih; ubah secara manual jika HP mendukung 4K 60 fps. Jika kamera merekam di bawah 4K, hasil diperbesar tanpa menambah detail.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: ValueKey('capture-fps-$captureFps'),
              initialValue: captureFps,
              decoration: const InputDecoration(
                labelText: 'Frame rate rekam yang diminta',
              ),
              items: [30, 60, 120]
                  .map((v) => DropdownMenuItem(value: v, child: Text('$v fps')))
                  .toList(),
              onChanged: (v) => setState(() => captureFps = v!),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Pola ini idealnya memakai minimal ${recipe.minimumCaptureFps()} fps. Dukungan bergantung pada kamera HP.',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: countdown,
                    decoration: const InputDecoration(labelText: 'Countdown'),
                    items: [3, 5, 7, 10]
                        .map(
                          (v) => DropdownMenuItem(
                            value: v,
                            child: Text('$v detik'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() {
                      countdown = v!;
                      cue = math.min(cue, countdown);
                    }),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    key: ValueKey('cue-$countdown-$cue'),
                    initialValue: cue,
                    decoration: const InputDecoration(labelText: 'Cue remote'),
                    items: List.generate(
                      countdown,
                      (i) => DropdownMenuItem(
                        value: i + 1,
                        child: Text('Angka ${i + 1}'),
                      ),
                    ),
                    onChanged: (v) => setState(() => cue = v!),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sertakan suara kamera'),
              subtitle: const Text(
                'Kecepatan suaranya mengikuti bagian video.',
              ),
              value: assets.keepCameraAudio,
              onChanged: (v) => setState(
                () => assets = assets.withChanges({'keepCameraAudio': v}),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          decoration: const BoxDecoration(
            color: panelColor,
            border: Border(top: BorderSide(color: Colors.white12)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'REKAM  ${secondsLabel(recipe.sourceMs)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      'HASIL  ${secondsLabel(recipe.outputMs)}',
                      style: const TextStyle(
                        color: lime,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: saving || importing ? null : () => _save(app),
                icon: const Icon(Icons.check),
                label: Text(saving ? 'Menyimpan…' : 'Simpan event'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save(AppServices app) async {
    if (!form.currentState!.validate()) return;
    final error = recipe.validate();
    if (error != null) {
      showError(context, error);
      return;
    }
    setState(() => saving = true);
    try {
      if (recipe.musicPath != null) {
        final info = await app.media.probe(
          app.store.file(recipe.musicPath!).path,
        );
        if (recipe.musicStartMs >= info.durationMs) {
          throw StateError('Titik awal musik melewati akhir lagu.');
        }
        if (!recipe.loopMusic &&
            info.durationMs - recipe.musicStartMs < recipe.outputMs) {
          throw StateError(
            'Lagu terlalu pendek. Aktifkan ulang musik atau pilih bagian lain.',
          );
        }
      }
      if (widget.event != null) {
        await app.store.updateEvent(widget.event!.id, {
          'name': name.text.trim(),
          'recipe': recipe.toJson(),
          'countdownSeconds': countdown,
          'cueAtSeconds': cue,
          'captureFps': captureFps,
        });
      } else {
        await app.store.saveEvent(
          BoothEvent(
            id: const Uuid().v4(),
            name: name.text.trim(),
            createdAt: DateTime.now(),
            recipe: recipe,
            countdownSeconds: countdown,
            cueAtSeconds: cue,
            captureFps: captureFps,
          ),
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _pickMusic(AppServices app) async {
    setState(() => importing = true);
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['mp3'],
      );
      if (picked?.path == null) return;
      if (await File(picked!.path!).length() > 100 * 1024 * 1024) {
        throw StateError('Pilih MP3 berukuran maksimal 100 MB.');
      }
      final info = await app.media.probe(picked.path!);
      if (info.durationMs < 250) {
        throw StateError('File MP3 tidak mempunyai durasi yang dapat dipakai.');
      }
      final relative = await app.store.importFile(
        picked.path!,
        'assets/${const Uuid().v4()}.mp3',
      );
      await musicPlayer?.dispose();
      musicPlayer = null;
      if (mounted) {
        setState(() {
          assets = assets.withChanges({'musicPath': relative});
          musicName = picked.name;
          musicStart.text = '0';
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  Future<void> _previewMusic(AppServices app) async {
    try {
      if (musicPlayer?.value.isPlaying == true) {
        await musicPlayer!.pause();
      } else {
        if (musicPlayer == null) {
          musicPlayer = VideoPlayerController.file(
            app.store.file(assets.musicPath!),
          );
          await musicPlayer!.initialize();
        }
        await musicPlayer!.seekTo(Duration(milliseconds: recipe.musicStartMs));
        await musicPlayer!.setVolume(assets.musicVolume);
        await musicPlayer!.play();
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _pickFrame(AppServices app) async {
    setState(() => importing = true);
    try {
      final selection = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png'],
      );
      final path = selection?.path;
      if (path == null) return;
      if (await File(path).length() > 20 * 1024 * 1024) {
        throw StateError('Pilih PNG berukuran maksimal 20 MB.');
      }
      final bytes = await File(path).readAsBytes();
      if (bytes.length < 8 ||
          bytes[0] != 137 ||
          bytes[1] != 80 ||
          bytes[2] != 78 ||
          bytes[3] != 71) {
        throw StateError('Berkas harus berupa PNG.');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width > 4096 || descriptor.height > 4096) {
        descriptor.dispose();
        buffer.dispose();
        throw StateError('Resolusi frame maksimal 4096 × 4096 piksel.');
      }
      final codec = await descriptor.instantiateCodec();
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      var transparent = false;
      if (rgba != null) {
        for (var i = 3; i < rgba.lengthInBytes; i += 64) {
          if (rgba.getUint8(i) < 250) {
            transparent = true;
            break;
          }
        }
      }
      if (!transparent) {
        image.dispose();
        throw StateError(
          'PNG ini tidak transparan dan akan menutupi video. Pilih frame dengan bagian tengah transparan.',
        );
      }
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final frameWidth = assets.width;
      final frameHeight = assets.height;
      final scale = math.min(
        frameWidth / image.width,
        frameHeight / image.height,
      );
      final targetWidth = image.width * scale,
          targetHeight = image.height * scale;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(
          (frameWidth - targetWidth) / 2,
          (frameHeight - targetHeight) / 2,
          targetWidth,
          targetHeight,
        ),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      final normalized = await picture.toImage(frameWidth, frameHeight);
      final png = await normalized.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      normalized.dispose();
      final relative = 'assets/${const Uuid().v4()}.png';
      final file = app.store.file(relative);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(png!.buffer.asUint8List(), flush: true);
      if (mounted) {
        setState(() => assets = assets.withChanges({'framePath': relative}));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }
}

import 'dart:math' as math;

typedef Json = Map<String, dynamic>;

class SpeedSegment {
  const SpeedSegment({required this.sourceMs, required this.speed});
  final int sourceMs;
  final double speed;
  double get outputMs => sourceMs / speed;
  String get label =>
      '${speed == speed.roundToDouble() ? speed.toInt() : speed}×';
  Json toJson() => {'sourceMs': sourceMs, 'speed': speed};
  factory SpeedSegment.fromJson(Json json) => SpeedSegment(
    sourceMs: (json['sourceMs'] as num).toInt(),
    speed: (json['speed'] as num).toDouble(),
  );
}

class RenderRecipe {
  RenderRecipe({
    required List<SpeedSegment> segments,
    this.musicPath,
    this.framePath,
    this.musicStartMs = 0,
    this.musicVolume = .8,
    this.loopMusic = true,
    this.keepCameraAudio = false,
    this.fadeMs = 500,
    this.trimStartMs = 0,
    this.width = 1080,
    this.height = 1920,
    this.fps = 30,
    this.boomerang = false,
    this.filter = 'original',
    this.filterStrength = .7,
  }) : segments = List.unmodifiable(segments);

  final List<SpeedSegment> segments;
  final String? musicPath;
  final String? framePath;
  final int musicStartMs;
  final double musicVolume;
  final bool loopMusic;
  final bool keepCameraAudio;
  final int fadeMs;
  final int trimStartMs;
  final int width;
  final int height;
  final int fps;
  final bool boomerang;
  final String filter;
  final double filterStrength;
  static const filters = {
    'original': 'Original',
    'warm': 'Warm',
    'cool': 'Cool',
    'vivid': 'Vivid',
    'mono': 'Hitam putih',
  };
  String get resolutionLabel => switch (width) {
    720 => '720p',
    2160 => '4K',
    _ => '1080p',
  };
  int get sourceMs =>
      segments.fold(0, (sum, segment) => sum + segment.sourceMs);
  int get forwardUs =>
      (segments.fold<double>(0, (sum, s) => sum + s.outputMs) * 1000).round();
  int get outputUs => forwardUs * (boomerang ? 2 : 1);
  double get outputSeconds => outputUs / 1000000;
  int get outputMs => (outputUs / 1000).round();

  static RenderRecipe preset(int index) => RenderRecipe(
    segments: switch (index) {
      1 => const [
        SpeedSegment(sourceMs: 2000, speed: 2),
        SpeedSegment(sourceMs: 4000, speed: .5),
      ],
      2 => const [
        SpeedSegment(sourceMs: 2000, speed: 2),
        SpeedSegment(sourceMs: 3000, speed: .5),
        SpeedSegment(sourceMs: 2000, speed: 2),
        SpeedSegment(sourceMs: 3000, speed: .5),
      ],
      _ => const [
        SpeedSegment(sourceMs: 2000, speed: 2),
        SpeedSegment(sourceMs: 3000, speed: .5),
        SpeedSegment(sourceMs: 2000, speed: 2),
      ],
    },
  );

  String? validate() {
    if (segments.isEmpty || segments.length > 8) {
      return 'Gunakan 1 sampai 8 segmen.';
    }
    for (final s in segments) {
      if (s.sourceMs < 250 || s.sourceMs > 30000) {
        return 'Durasi setiap segmen harus 0,25–30 detik.';
      }
      if (!s.speed.isFinite || s.speed < .25 || s.speed > 4) {
        return 'Kecepatan harus 0,25×–4×.';
      }
    }
    if (sourceMs > 60000) return 'Total rekaman maksimal 60 detik.';
    if (outputUs > 180000000) return 'Total video hasil maksimal 180 detik.';
    if (musicStartMs < 0 || trimStartMs < 0) {
      return 'Titik awal tidak boleh negatif.';
    }
    if (!musicVolume.isFinite || musicVolume < 0 || musicVolume > 1) {
      return 'Volume musik tidak valid.';
    }
    if (fadeMs < 0 || fadeMs > 5000) return 'Fade maksimal 5 detik.';
    if (!filters.containsKey(filter) ||
        !filterStrength.isFinite ||
        filterStrength < 0 ||
        filterStrength > 1) {
      return 'Pengaturan filter tidak valid.';
    }
    if (!((width == 720 && height == 1280) ||
            (width == 1080 && height == 1920) ||
            (width == 2160 && height == 3840)) ||
        fps != 30) {
      return 'Profil output belum didukung.';
    }
    return null;
  }

  int minimumCaptureFps() =>
      (fps / segments.map((s) => s.speed).reduce(math.min)).ceil();

  Json toJson() => {
    'segments': segments.map((s) => s.toJson()).toList(),
    'musicPath': musicPath,
    'framePath': framePath,
    'musicStartMs': musicStartMs,
    'musicVolume': musicVolume,
    'loopMusic': loopMusic,
    'keepCameraAudio': keepCameraAudio,
    'fadeMs': fadeMs,
    'trimStartMs': trimStartMs,
    'width': width,
    'height': height,
    'fps': fps,
    'boomerang': boomerang,
    'filter': filter,
    'filterStrength': filterStrength,
  };
  RenderRecipe withChanges(Json changes) =>
      RenderRecipe.fromJson({...toJson(), ...changes});
  factory RenderRecipe.fromJson(Json json) => RenderRecipe(
    segments: (json['segments'] as List)
        .map((s) => SpeedSegment.fromJson(Map<String, dynamic>.from(s as Map)))
        .toList(),
    musicPath: json['musicPath'] as String?,
    framePath: json['framePath'] as String?,
    musicStartMs: (json['musicStartMs'] as num?)?.toInt() ?? 0,
    musicVolume: (json['musicVolume'] as num?)?.toDouble() ?? .8,
    loopMusic: json['loopMusic'] as bool? ?? true,
    keepCameraAudio: json['keepCameraAudio'] as bool? ?? false,
    fadeMs: (json['fadeMs'] as num?)?.toInt() ?? 500,
    trimStartMs: (json['trimStartMs'] as num?)?.toInt() ?? 0,
    width: (json['width'] as num?)?.toInt() ?? 1080,
    height: (json['height'] as num?)?.toInt() ?? 1920,
    fps: (json['fps'] as num?)?.toInt() ?? 30,
    boomerang: json['boomerang'] as bool? ?? false,
    filter: json['filter'] as String? ?? 'original',
    filterStrength: (json['filterStrength'] as num?)?.toDouble() ?? .7,
  );
}

class BoothEvent {
  BoothEvent({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.recipe,
    this.countdownSeconds = 5,
    this.cueAtSeconds = 3,
    this.captureFps = 60,
    this.folderId,
    this.folderUrl,
    this.driveEmail,
  });
  final String id;
  final String name;
  final DateTime createdAt;
  final RenderRecipe recipe;
  final int countdownSeconds;
  final int cueAtSeconds;
  final int captureFps;
  final String? folderId;
  final String? folderUrl;
  final String? driveEmail;
  bool get driveReady =>
      folderId != null && folderUrl != null && driveEmail != null;
  Json toJson() => {
    'id': id,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
    'recipe': recipe.toJson(),
    'countdownSeconds': countdownSeconds,
    'cueAtSeconds': cueAtSeconds,
    'captureFps': captureFps,
    'folderId': folderId,
    'folderUrl': folderUrl,
    'driveEmail': driveEmail,
  };
  BoothEvent withChanges(Json changes) =>
      BoothEvent.fromJson({...toJson(), ...changes});
  factory BoothEvent.fromJson(Json json) => BoothEvent(
    id: json['id'] as String,
    name: json['name'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    recipe: RenderRecipe.fromJson(
      Map<String, dynamic>.from(json['recipe'] as Map),
    ),
    countdownSeconds: (json['countdownSeconds'] as num?)?.toInt() ?? 5,
    cueAtSeconds: (json['cueAtSeconds'] as num?)?.toInt() ?? 3,
    captureFps: (json['captureFps'] as num?)?.toInt() ?? 60,
    folderId: json['folderId'] as String?,
    folderUrl: json['folderUrl'] as String?,
    driveEmail: json['driveEmail'] as String?,
  );
}

enum JobState {
  recorded,
  rendering,
  ready,
  uploading,
  complete,
  renderFailed,
  uploadFailed,
}

class CaptureJob {
  CaptureJob(Json data) : data = Map.unmodifiable(data);
  final Json data;
  String get id => data['id'] as String;
  String get eventId => data['eventId'] as String;
  String get eventName => data['eventName'] as String;
  String get code => data['code'] as String;
  DateTime get createdAt => DateTime.parse(data['createdAt'] as String);
  String get sourcePath => data['sourcePath'] as String;
  String? get outputPath => data['outputPath'] as String?;
  String? get folderId => data['folderId'] as String?;
  String? get folderUrl => data['folderUrl'] as String?;
  String? get driveFileId => data['driveFileId'] as String?;
  String? get driveUrl => data['driveUrl'] as String?;
  String? get uploadUri => data['uploadUri'] as String?;
  String? get error => data['error'] as String?;
  int get attempts => (data['attempts'] as num?)?.toInt() ?? 0;
  int get nextRetryAt => (data['nextRetryAt'] as num?)?.toInt() ?? 0;
  JobState get state => JobState.values.byName(data['state'] as String);
  RenderRecipe get recipe =>
      RenderRecipe.fromJson(Map<String, dynamic>.from(data['recipe'] as Map));
  String get stateLabel => switch (state) {
    JobState.recorded => 'Menunggu render',
    JobState.rendering => 'Merender',
    JobState.ready => 'Siap diunggah',
    JobState.uploading => 'Mengunggah',
    JobState.complete => 'Tersimpan di Drive',
    JobState.renderFailed => 'Render perlu diulang',
    JobState.uploadFailed => 'Unggahan tertunda',
  };
  CaptureJob withChanges(Json changes) => CaptureJob({...data, ...changes});
}

class SessionSlot {
  const SessionSlot({
    required this.id,
    required this.eventId,
    required this.folderId,
    required this.url,
    this.claimedBy,
  });
  final String id;
  final String eventId;
  final String folderId;
  final String url;
  final String? claimedBy;
  Json toRow() => {
    'id': id,
    'event_id': eventId,
    'folder_id': folderId,
    'url': url,
    'claimed_by': claimedBy,
  };
  factory SessionSlot.fromRow(Json row) => SessionSlot(
    id: row['id'] as String,
    eventId: row['event_id'] as String,
    folderId: row['folder_id'] as String,
    url: row['url'] as String,
    claimedBy: row['claimed_by'] as String?,
  );
}

String secondsLabel(num milliseconds) =>
    '${(milliseconds / 1000).toStringAsFixed(milliseconds % 1000 == 0 ? 0 : 2)} dtk';

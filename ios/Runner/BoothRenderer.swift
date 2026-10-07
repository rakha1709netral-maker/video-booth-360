import AVFoundation
import Flutter
import UIKit

final class BoothRenderer: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var events: FlutterEventSink?
  private var exporter: AVAssetExportSession?
  private var renderTask: Task<Void, Never>?
  private var progressTimer: Timer?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = BoothRenderer()
    let channel = FlutterMethodChannel(name: "id.booth360/media", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: channel)
    FlutterEventChannel(name: "id.booth360/media_progress", binaryMessenger: registrar.messenger()).setStreamHandler(instance)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.events = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    events = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "probe":
      guard let path = args["path"] as? String else { result(failure("Lokasi media tidak tersedia.")); return }
      Task { @MainActor in
        do { result(try await probe(path)) }
        catch { result(failure(error.localizedDescription)) }
      }
    case "freeBytes":
      do {
        let attributes = try FileManager.default.attributesOfFileSystem(forPath: args["path"] as? String ?? NSHomeDirectory())
        result((attributes[.systemFreeSize] as? NSNumber)?.int64Value ?? 0)
      } catch { result(failure(error.localizedDescription)) }
    case "render":
      guard renderTask == nil else { result(failure("Satu render masih berjalan.")); return }
      renderTask = Task { @MainActor in
        do { try await render(args); result(nil) }
        catch { result(failure(error.localizedDescription)) }
        progressTimer?.invalidate()
        progressTimer = nil
        exporter = nil
        renderTask = nil
      }
    case "cancel":
      renderTask?.cancel()
      exporter?.cancelExport()
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func failure(_ message: String) -> FlutterError {
    FlutterError(code: "MEDIA_FAILED", message: message, details: nil)
  }

  private func problem(_ message: String) -> NSError {
    NSError(domain: "VideoBooth", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }

  private func time(_ milliseconds: Double) -> CMTime {
    CMTime(seconds: milliseconds / 1000, preferredTimescale: 60000)
  }

  private func number(_ recipe: [String: Any], _ key: String, _ fallback: Double = 0) -> Double {
    (recipe[key] as? NSNumber)?.doubleValue ?? fallback
  }

  private func probe(_ path: String) async throws -> [String: Any] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let duration = try await asset.load(.duration)
    var width: CGFloat = 0, height: CGFloat = 0
    var fps: Float = 0
    if let track = try await asset.loadTracks(withMediaType: .video).first {
      let size = try await track.load(.naturalSize)
      let transform = try await track.load(.preferredTransform)
      let bounds = CGRect(origin: .zero, size: size).applying(transform)
      width = abs(bounds.width); height = abs(bounds.height)
      fps = try await track.load(.nominalFrameRate)
    }
    guard duration.seconds.isFinite else { throw problem("Durasi media tidak valid.") }
    return ["durationMs": Int64((duration.seconds * 1000).rounded()), "width": Int(width), "height": Int(height), "frameRate": fps]
  }

  @MainActor
  private func render(_ args: [String: Any]) async throws {
    guard let sourcePath = args["sourcePath"] as? String,
      let outputPath = args["outputPath"] as? String,
      let recipe = args["recipe"] as? [String: Any],
      let segments = recipe["segments"] as? [[String: Any]], !segments.isEmpty, segments.count <= 8
    else { throw problem("Parameter render tidak valid.") }
    if recipe["boomerang"] as? Bool == true || (recipe["filter"] as? String ?? "original") != "original" {
      throw problem("Boomerang dan filter versi ini baru tersedia di Android.")
    }

    let asset = AVURLAsset(url: URL(fileURLWithPath: sourcePath))
    guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first else { throw problem("Track video tidak ditemukan.") }
    let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first
    let composition = AVMutableComposition()
    guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw problem("Track komposisi tidak dapat dibuat.") }
    let keepAudio = recipe["keepCameraAudio"] as? Bool ?? false
    let originalAudio = keepAudio && sourceAudio != nil ? composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) : nil
    var sourceCursor = time(number(recipe, "trimStartMs"))
    var cursor = CMTime.zero
    for segment in segments {
      try Task.checkCancellation()
      let durationMs = number(segment, "sourceMs")
      let speed = number(segment, "speed")
      guard durationMs >= 250, durationMs <= 30000, speed.isFinite, speed >= 0.25, speed <= 4 else { throw problem("Segmen tidak valid.") }
      let duration = time(durationMs)
      let scaled = time(durationMs / speed)
      let range = CMTimeRange(start: sourceCursor, duration: duration)
      try video.insertTimeRange(range, of: sourceVideo, at: cursor)
      video.scaleTimeRange(CMTimeRange(start: cursor, duration: duration), toDuration: scaled)
      if let audio = originalAudio, let source = sourceAudio {
        try audio.insertTimeRange(range, of: source, at: cursor)
        audio.scaleTimeRange(CMTimeRange(start: cursor, duration: duration), toDuration: scaled)
      }
      cursor = CMTimeAdd(cursor, scaled)
      sourceCursor = CMTimeAdd(sourceCursor, duration)
    }

    let renderSize = CGSize(width: number(recipe, "width", 1080), height: number(recipe, "height", 1920))
    let naturalSize = try await sourceVideo.load(.naturalSize)
    let preferred = try await sourceVideo.load(.preferredTransform)
    let bounds = CGRect(origin: .zero, size: naturalSize).applying(preferred)
    let scale = max(renderSize.width / abs(bounds.width), renderSize.height / abs(bounds.height))
    let transform = preferred.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
      .concatenating(CGAffineTransform(scaleX: scale, y: scale))
      .concatenating(CGAffineTransform(translationX: (renderSize.width - abs(bounds.width) * scale) / 2,
        y: (renderSize.height - abs(bounds.height) * scale) / 2))
    let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: video)
    layerInstruction.setTransform(transform, at: .zero)
    let instruction = AVMutableVideoCompositionInstruction()
    instruction.timeRange = CMTimeRange(start: .zero, duration: cursor)
    instruction.layerInstructions = [layerInstruction]
    let videoComposition = AVMutableVideoComposition()
    videoComposition.renderSize = renderSize
    videoComposition.frameDuration = CMTime(value: 1, timescale: Int32(number(recipe, "fps", 30)))
    videoComposition.instructions = [instruction]

    if let framePath = recipe["framePath"] as? String {
      guard let image = UIImage(contentsOfFile: framePath)?.cgImage else { throw problem("Frame PNG tidak dapat dibaca.") }
      let parent = CALayer(), videoLayer = CALayer(), overlay = CALayer()
      parent.frame = CGRect(origin: .zero, size: renderSize)
      videoLayer.frame = parent.bounds
      overlay.frame = parent.bounds
      overlay.contents = image
      overlay.contentsGravity = .resize
      parent.addSublayer(videoLayer)
      parent.addSublayer(overlay)
      videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)
    }

    var mixParameters: [AVAudioMixInputParameters] = []
    if let audio = originalAudio {
      let parameters = AVMutableAudioMixInputParameters(track: audio)
      parameters.audioTimePitchAlgorithm = .spectral
      parameters.setVolume(1, at: .zero)
      mixParameters.append(parameters)
    }
    if let musicPath = recipe["musicPath"] as? String {
      let music = AVURLAsset(url: URL(fileURLWithPath: musicPath))
      guard let source = try await music.loadTracks(withMediaType: .audio).first,
        let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
      else { throw problem("Track musik tidak ditemukan.") }
      let duration = try await music.load(.duration)
      let start = time(number(recipe, "musicStartMs"))
      let available = CMTimeSubtract(duration, start)
      guard available.seconds > 0 else { throw problem("Titik awal musik melewati akhir lagu.") }
      if recipe["loopMusic"] as? Bool != true && available < cursor { throw problem("Lagu terlalu pendek; aktifkan ulang musik.") }
      var audioCursor = CMTime.zero
      while audioCursor < cursor {
        try Task.checkCancellation()
        let length = CMTimeMinimum(available, CMTimeSubtract(cursor, audioCursor))
        try target.insertTimeRange(CMTimeRange(start: start, duration: length), of: source, at: audioCursor)
        audioCursor = CMTimeAdd(audioCursor, length)
      }
      let parameters = AVMutableAudioMixInputParameters(track: target)
      let volume = Float(number(recipe, "musicVolume", 0.8))
      let fade = CMTimeMinimum(time(number(recipe, "fadeMs", 500)), CMTimeMultiplyByFloat64(cursor, multiplier: 0.5))
      parameters.setVolume(volume, at: .zero)
      if fade > .zero {
        parameters.setVolumeRamp(fromStartVolume: 0, toEndVolume: volume, timeRange: CMTimeRange(start: .zero, duration: fade))
        parameters.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0,
          timeRange: CMTimeRange(start: CMTimeSubtract(cursor, fade), duration: fade))
      }
      mixParameters.append(parameters)
    }
    let audioMix = AVMutableAudioMix()
    audioMix.inputParameters = mixParameters
    guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw problem("Encoder video tidak tersedia.") }
    exporter = session
    session.videoComposition = videoComposition
    session.audioMix = audioMix
    session.outputURL = URL(fileURLWithPath: outputPath)
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    session.timeRange = CMTimeRange(start: .zero, duration: cursor)
    let jobId = args["jobId"] as? String ?? ""
    progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self, weak session] _ in
      guard let session else { return }
      self?.events?(["jobId": jobId, "progress": Double(session.progress)])
    }
    try Task.checkCancellation()
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      session.exportAsynchronously {
        if session.status == .completed { continuation.resume() }
        else { continuation.resume(throwing: session.error ?? self.problem("Render dibatalkan atau gagal.")) }
      }
    }
  }
}

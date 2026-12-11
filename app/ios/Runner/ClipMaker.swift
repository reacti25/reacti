import AVFoundation
import CoreImage
import Flutter
import Photos
import UIKit

/// Makes the shared clip: one tall video with a media and the reaction to it,
/// side by side, in step (lib/helpers/clip_maker.dart).
///
/// The recipe (where each half sits, which part of each file plays) comes
/// from Dart (lib/features/chat/logic/clip_recipe.dart), so this file decides
/// nothing about looks or timing. It reads both files frame by frame, draws
/// each frame of the clip with Core Image and writes an H.264 and AAC mp4.
/// The reaction's sound is kept; the media's own sound is left out, because
/// the reaction's microphone already recorded it.
final class ClipMaker {
  private let channel: FlutterMethodChannel

  /// The clip being made, if any; "cancel" stops it.
  private var job: Task<Void, Never>?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "reacti/clip_maker", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "make":
      guard let recipe = Recipe(call.arguments) else {
        return result(FlutterError(code: "failed", message: "bad recipe", details: nil))
      }
      job?.cancel()
      job = Task { [weak self] in
        let answer: Any?
        do {
          answer = try await self?.make(recipe)
        } catch is CancellationError {
          answer = FlutterError(code: "cancelled", message: nil, details: nil)
        } catch let error as ClipError {
          answer = FlutterError(code: error.rawValue, message: nil, details: nil)
        } catch {
          // URLSession reports a cancelled download as its own error.
          let cancelled = (error as? URLError)?.code == .cancelled
          answer = FlutterError(
            code: cancelled ? "cancelled" : "failed", message: "\(error)", details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    case "cancel":
      job?.cancel()
      result(nil)
    case "saveToPhotos":
      guard let path = call.arguments as? String else { return result(false) }
      Self.saveToPhotos(URL(fileURLWithPath: path)) { saved in
        DispatchQueue.main.async { result(saved) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Makes the clip of [recipe] and returns its path. A clip made before is
  /// kept in the caches folder under the recipe's key and returned at once.
  private func make(_ recipe: Recipe) async throws -> String {
    let folder = try FileManager.default
      .url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("clips", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let finished = folder.appendingPathComponent("\(recipe.key).mp4")
    if FileManager.default.fileExists(atPath: finished.path) { return finished.path }

    // Everything unfinished lives in a work folder that is always removed.
    let work = FileManager.default.temporaryDirectory
      .appendingPathComponent("clip-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: work) }

    async let reaction = Self.fetch(recipe.reactionUrl, into: work, name: "reaction")
    async let media = Self.fetch(recipe.mediaUrl, into: work, name: "media")
    let draft = work.appendingPathComponent("clip.mp4")
    try await Self.render(recipe, reaction: try await reaction, media: try await media, to: draft) {
      [weak self] fraction in
      DispatchQueue.main.async { self?.channel.invokeMethod("progress", arguments: fraction) }
    }
    try FileManager.default.moveItem(at: draft, to: finished)
    return finished.path
  }

  /// Downloads [url] into [folder] as [name], keeping the file's extension:
  /// the video reader tells the format from it.
  private static func fetch(_ url: URL, into folder: URL, name: String) async throws -> URL {
    do {
      let (downloaded, response) = try await URLSession.shared.download(from: url)
      if let http = response as? HTTPURLResponse, http.statusCode != 200 {
        throw ClipError.download
      }
      let kind = url.pathExtension.isEmpty ? "mp4" : url.pathExtension
      let file = folder.appendingPathComponent("\(name).\(kind)")
      try FileManager.default.moveItem(at: downloaded, to: file)
      return file
    } catch let error as URLError where error.code != .cancelled {
      throw ClipError.download
    }
  }

  /// Draws and writes the clip, frame by frame, 30 a second.
  private static func render(
    _ recipe: Recipe, reaction: URL, media: URL, to file: URL,
    progress: @escaping (Double) -> Void
  ) async throws {
    let canvas = CGRect(origin: .zero, size: recipe.size)
    let context = CIContext()
    let reactionAsset = AVURLAsset(url: reaction)
    let face = try await FrameSource(asset: reactionAsset, from: recipe.reactionStart)

    // What never changes is drawn once: the dark background, the mark, and
    // the media when it is a photo.
    var still = CIImage(color: .black).cropped(to: canvas)
    still = markImage(recipe).composited(over: still)
    var film: FrameSource?
    if recipe.mediaIsVideo {
      film = try await FrameSource(asset: AVURLAsset(url: media), from: recipe.mediaStart)
    } else {
      guard let photo = CIImage(contentsOf: media, options: [.applyOrientationProperty: true])
      else { throw ClipError.read }
      still = place(photo, in: recipe.media, canvas: recipe.size).composited(over: still)
    }
    guard let flat = context.createCGImage(still, from: canvas) else { throw ClipError.write }
    let base = CIImage(cgImage: flat)

    let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
    let pictures = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(recipe.size.width),
        AVVideoHeightKey: Int(recipe.size.height),
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_500_000],
      ])
    pictures.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: pictures,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: Int(recipe.size.width),
        kCVPixelBufferHeightKey as String: Int(recipe.size.height),
      ])
    writer.add(pictures)
    let sound = try await SoundSource(asset: reactionAsset, recipe: recipe)
    if let sound { writer.add(sound.input) }

    guard writer.startWriting() else { throw ClipError.write }
    // Times in the file count from the reaction's first kept frame.
    writer.startSession(atSourceTime: recipe.reactionStart)
    do {
      let frames = max(1, Int((recipe.length.seconds * 30).rounded(.up)))
      for index in 0..<frames {
        try Task.checkCancellation()
        let moment = CMTime(value: CMTimeValue(index), timescale: 30)
        let time = recipe.reactionStart + moment
        // Sound is fed up to each picture, so neither track runs ahead and
        // makes the writer wait for the other.
        try await sound?.feed(upTo: time, writer: writer)

        var image = base
        if let frame = film?.frame(at: recipe.mediaStart + moment) {
          image = place(frame, in: recipe.media, canvas: recipe.size).composited(over: image)
        }
        if let frame = face.frame(at: time) {
          image = place(frame, in: recipe.reaction, canvas: recipe.size).composited(over: image)
        }

        try await waitUntilReady(pictures, writer: writer)
        var buffer: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool {
          CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        guard let buffer else { throw ClipError.write }
        context.render(image, to: buffer, bounds: canvas, colorSpace: CGColorSpaceCreateDeviceRGB())
        guard adaptor.append(buffer, withPresentationTime: time) else { throw ClipError.write }
        if index % 6 == 0 { progress(Double(index + 1) / Double(frames)) }
      }
      try await sound?.feed(upTo: .positiveInfinity, writer: writer)
    } catch {
      writer.cancelWriting()
      throw error
    }
    pictures.markAsFinished()
    writer.endSession(atSourceTime: recipe.reactionStart + recipe.length)
    await writer.finishWriting()
    guard writer.status == .completed else { throw ClipError.write }
  }

  /// Waits until [input] takes more data. The writer asks for a pause now
  /// and then while it encodes.
  fileprivate static func waitUntilReady(_ input: AVAssetWriterInput, writer: AVAssetWriter)
    async throws
  {
    while !input.isReadyForMoreMediaData {
      guard writer.status == .writing else { throw ClipError.write }
      try await Task.sleep(nanoseconds: 2_000_000)
    }
  }

  /// [image] scaled to fill [rect] and cut at its edges, as the screen's
  /// halves are. [rect] counts from the top-left corner of a picture of size
  /// [canvas]; Core Image counts from the bottom-left.
  private static func place(_ image: CIImage, in rect: CGRect, canvas: CGSize) -> CIImage {
    let target = CGRect(
      x: rect.minX, y: canvas.height - rect.maxY, width: rect.width, height: rect.height)
    let source = image.extent
    let scale = max(target.width / source.width, target.height / source.height)
    let centre = CGAffineTransform(
      translationX: target.midX - source.width * scale / 2,
      y: target.midY - source.height * scale / 2)
    let filled =
      image
      .transformed(by: CGAffineTransform(translationX: -source.minX, y: -source.minY))
      .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
      .transformed(by: centre)
    return filled.cropped(to: target)
  }

  /// The mark's text, drawn in the middle of its band.
  private static func markImage(_ recipe: Recipe) -> CIImage {
    let band = recipe.mark
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let drawn = UIGraphicsImageRenderer(size: band.size, format: format).image { _ in
      let text = NSAttributedString(
        string: recipe.markText,
        attributes: [
          .font: UIFont.systemFont(ofSize: band.height * 0.45, weight: .semibold),
          .foregroundColor: UIColor.white,
        ])
      let size = text.size()
      text.draw(at: CGPoint(x: (band.width - size.width) / 2, y: (band.height - size.height) / 2))
    }
    guard let image = CIImage(image: drawn) else { return CIImage.empty() }
    return image.transformed(
      by: CGAffineTransform(translationX: band.minX, y: recipe.size.height - band.maxY))
  }

  /// Adds the video at [file] to the Photos library. Asks once for
  /// permission to add (not to read); [done] gets whether it was saved.
  private static func saveToPhotos(_ file: URL, done: @escaping (Bool) -> Void) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else { return done(false) }
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
      }) { saved, _ in done(saved) }
    }
  }
}

/// Why a clip could not be made; the raw value is the error code Dart gets.
private enum ClipError: String, Error {
  /// A file could not be downloaded.
  case download
  /// A file could not be read as a video or a photo.
  case read
  /// The clip could not be drawn or written.
  case write
}

/// The recipe sent by Dart (ClipRecipe.toMap plus the two files and a key).
private struct Recipe {
  /// Names the finished file; letters, digits and dashes only.
  let key: String
  let mediaUrl: URL
  let reactionUrl: URL
  let mediaIsVideo: Bool
  /// The clip's picture, in pixels.
  let size: CGSize
  /// Where each part sits, counted from the top-left corner.
  let media: CGRect
  let reaction: CGRect
  let mark: CGRect
  let markText: String
  /// Where each file starts playing, and how long the clip is.
  let reactionStart: CMTime
  let mediaStart: CMTime
  let length: CMTime

  init?(_ arguments: Any?) {
    guard let map = arguments as? [String: Any],
      let key = map["key"] as? String, !key.isEmpty,
      key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
      let mediaUrl = (map["mediaUrl"] as? String).flatMap(URL.init(string:)),
      let reactionUrl = (map["reactionUrl"] as? String).flatMap(URL.init(string:)),
      let mediaIsVideo = map["mediaIsVideo"] as? Bool,
      let width = map["width"] as? Int, let height = map["height"] as? Int,
      let media = Self.rect(map["media"]), let reaction = Self.rect(map["reaction"]),
      let mark = Self.rect(map["mark"]),
      let markText = map["markText"] as? String,
      let reactionStartMs = map["reactionStartMs"] as? Int,
      let mediaStartMs = map["mediaStartMs"] as? Int,
      let lengthMs = map["lengthMs"] as? Int, lengthMs > 0
    else { return nil }
    self.key = key
    self.mediaUrl = mediaUrl
    self.reactionUrl = reactionUrl
    self.mediaIsVideo = mediaIsVideo
    self.size = CGSize(width: width, height: height)
    self.media = media
    self.reaction = reaction
    self.mark = mark
    self.markText = markText
    self.reactionStart = CMTime(value: CMTimeValue(reactionStartMs), timescale: 1000)
    self.mediaStart = CMTime(value: CMTimeValue(mediaStartMs), timescale: 1000)
    self.length = CMTime(value: CMTimeValue(lengthMs), timescale: 1000)
  }

  /// A rect from `[left, top, width, height]`.
  private static func rect(_ value: Any?) -> CGRect? {
    guard let numbers = value as? [NSNumber], numbers.count == 4 else { return nil }
    return CGRect(
      x: numbers[0].doubleValue, y: numbers[1].doubleValue,
      width: numbers[2].doubleValue, height: numbers[3].doubleValue)
  }
}

/// Reads a video's frames in order, upright, and answers what it shows at a
/// given time.
private final class FrameSource {
  private let reader: AVAssetReader
  private let output: AVAssetReaderVideoCompositionOutput
  /// The frame showing now, and the one read ahead with its time.
  private var current: CIImage?
  private var next: (time: CMTime, image: CIImage)?
  private var ended = false

  /// Opens [asset]'s video for reading from [start] on.
  init(asset: AVAsset, from start: CMTime) async throws {
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
      throw ClipError.read
    }
    let duration = try await asset.load(.duration)
    // A start at the very end would read nothing: step back for one frame.
    let begin = min(start, max(.zero, duration - CMTime(value: 1, timescale: 10)))
    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = CMTimeRange(start: begin, end: duration)
    let output = AVAssetReaderVideoCompositionOutput(
      videoTracks: [track],
      videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    // Turns a video filmed sideways the right way up, as players do.
    output.videoComposition = try await AVMutableVideoComposition.videoComposition(
      withPropertiesOf: asset)
    guard reader.canAdd(output) else { throw ClipError.read }
    reader.add(output)
    guard reader.startReading() else { throw ClipError.read }
    self.reader = reader
    self.output = output
  }

  /// The frame showing at [time]: the newest one at or before it. Before
  /// its first frame that is the first frame, and after its last the last,
  /// so a video shorter than the clip holds its last picture.
  func frame(at time: CMTime) -> CIImage? {
    while !ended {
      if next == nil {
        guard let sample = output.copyNextSampleBuffer(),
          let pixels = CMSampleBufferGetImageBuffer(sample)
        else {
          ended = true
          break
        }
        next = (CMSampleBufferGetPresentationTimeStamp(sample), CIImage(cvPixelBuffer: pixels))
      }
      guard let upcoming = next, current == nil || upcoming.time <= time else { break }
      current = upcoming.image
      next = nil
    }
    return current
  }
}

/// Reads the reaction's sound for the part of it the clip keeps, and feeds
/// it to the writer as AAC.
private final class SoundSource {
  /// The writer's sound track; added to the writer by the caller.
  let input: AVAssetWriterInput
  private let reader: AVAssetReader
  private let output: AVAssetReaderTrackOutput
  private var pending: CMSampleBuffer?
  private var finished = false

  /// Nil when [asset] has no sound track: the clip is then silent.
  init?(asset: AVAsset, recipe: Recipe) async throws {
    guard let track = try await asset.loadTracks(withMediaType: .audio).first,
      let format = try await track.load(.formatDescriptions).first,
      let shape = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
      shape.mChannelsPerFrame > 0
    else { return nil }
    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = CMTimeRange(start: recipe.reactionStart, duration: recipe.length)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    // Same rate and channels as recorded: nothing to convert, only to pack.
    let input = AVAssetWriterInput(
      mediaType: .audio,
      outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: shape.mSampleRate,
        AVNumberOfChannelsKey: min(Int(shape.mChannelsPerFrame), 2),
      ])
    input.expectsMediaDataInRealTime = false
    guard reader.canAdd(output) else { throw ClipError.read }
    reader.add(output)
    guard reader.startReading() else { throw ClipError.read }
    self.reader = reader
    self.output = output
    self.input = input
    pending = output.copyNextSampleBuffer()
  }

  /// Hands the writer every piece of sound that starts at or before [time],
  /// and closes the track when the sound runs out.
  func feed(upTo time: CMTime, writer: AVAssetWriter) async throws {
    while !finished {
      guard let sample = pending else {
        input.markAsFinished()
        finished = true
        return
      }
      guard CMSampleBufferGetPresentationTimeStamp(sample) <= time else { return }
      try await ClipMaker.waitUntilReady(input, writer: writer)
      guard input.append(sample) else { throw ClipError.write }
      pending = output.copyNextSampleBuffer()
    }
  }
}

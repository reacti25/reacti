import AVFoundation
import CoreImage
import Flutter
import Photos
import UIKit
import Vision

/// Makes the shared clip: one tall video with a media and the reaction to it,
/// side by side, in step (lib/helpers/clip_maker.dart).
///
/// The recipe (where each half sits, which part of each file plays) comes
/// from Dart (lib/features/chat/logic/clip_recipe.dart), so this file decides
/// nothing about looks or timing. It reads both files frame by frame, draws
/// each frame of the clip with Core Image and writes an H.264 and AAC mp4.
/// The reaction's sound is kept; the media's own sound is left out, because
/// the reaction's microphone already recorded it. The clip ends on a still
/// picture, the end card, which Dart drew (lib/helpers/clip_end_card.dart).
///
/// It also answers where the face is through a reaction ("trackFace"), so
/// the chat, Watch together and the clip can frame the reaction around the
/// face (lib/features/chat/logic/face_framing.dart).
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
    case "trackFace":
      guard let source = call.arguments as? String,
        // An address on the server, or a file on the phone.
        let url = source.hasPrefix("http") ? URL(string: source) : URL(fileURLWithPath: source)
      else {
        return result(nil)
      }
      Task {
        let faces = await Self.trackFace(in: url)
        DispatchQueue.main.async { result(faces) }
      }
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
    var opened: FrameSource?
    if recipe.mediaIsVideo {
      opened = try await FrameSource(asset: AVURLAsset(url: media), from: recipe.mediaStart)
    } else {
      guard let photo = CIImage(contentsOf: media, options: [.applyOrientationProperty: true])
      else { throw ClipError.read }
      still = place(photo, in: recipe.media, canvas: recipe.size).composited(over: still)
    }
    let film = opened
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
    // Each track is fed on its own, whenever the writer asks for that
    // track. Feeding one and waiting for it before touching the other locks
    // up on a real iPhone: its encoder holds pictures back for a moment, the
    // writer then refuses more sound until pictures arrive, and nobody is
    // left to bring them. (The simulator's encoder holds nothing back.)
    let frames = max(1, Int((recipe.length.seconds * 30).rounded(.up)))
    // After the pair the clip holds the end card, silent, for its time.
    let card = recipe.endCard.map { place($0, in: canvas, canvas: recipe.size) }
    let cardFrames = card == nil ? 0 : Int((recipe.endCardLength.seconds * 30).rounded())
    let tally = FeedTally()
    var index = 0
    feed(pictures, tally: tally) {
      guard index < frames + cardFrames else { return false }
      let moment = CMTime(value: CMTimeValue(index), timescale: 30)
      let time = recipe.reactionStart + moment
      var image = base
      if index >= frames, let card {
        image = card
      } else {
        if let frame = film?.frame(at: recipe.mediaStart + moment) {
          image = ClipMaker.place(frame, in: recipe.media, canvas: recipe.size)
            .composited(over: image)
        }
        if let frame = face.frame(at: time) {
          image = ClipMaker.place(
            frame, in: recipe.reaction, canvas: recipe.size, keeping: recipe.reactionCrop
          ).composited(over: image)
        }
      }
      var buffer: CVPixelBuffer?
      if let pool = adaptor.pixelBufferPool {
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
      }
      guard let buffer else { throw ClipError.write }
      context.render(image, to: buffer, bounds: canvas, colorSpace: CGColorSpaceCreateDeviceRGB())
      guard adaptor.append(buffer, withPresentationTime: time) else { throw ClipError.write }
      index += 1
      if index % 6 == 0 { progress(Double(index) / Double(frames + cardFrames)) }
      return true
    }
    if let sound { feed(sound.input, tally: tally) { try sound.appendNext() } }
    do {
      try await tally.wait(on: writer)
    } catch {
      writer.cancelWriting()
      // Frees a feed that is still waiting on a file.
      face.stop()
      film?.stop()
      sound?.stop()
      throw error
    }
    writer.endSession(
      atSourceTime: recipe.reactionStart
        + CMTime(value: CMTimeValue(frames + cardFrames), timescale: 30))
    await writer.finishWriting()
    guard writer.status == .completed else { throw ClipError.write }
  }

  /// Hands [input] what [next] makes, whenever the writer asks for more of
  /// it, until [next] answers false (nothing left) or throws. [tally] hears
  /// each step and the end.
  private static func feed(
    _ input: AVAssetWriterInput, tally: FeedTally, next: @escaping () throws -> Bool
  ) {
    tally.opened()
    input.requestMediaDataWhenReady(on: DispatchQueue(label: "reacti.clip.feed")) {
      while input.isReadyForMoreMediaData {
        do {
          if try next() {
            tally.stepped()
            continue
          }
          input.markAsFinished()
          return tally.closed(nil)
        } catch {
          input.markAsFinished()
          return tally.closed(error)
        }
      }
    }
  }

  /// [image] scaled to fill [rect] and cut at its edges, as the screen's
  /// halves are. [rect] counts from the top-left corner of a picture of size
  /// [canvas]; Core Image counts from the bottom-left.
  ///
  /// [part], when given, is the piece of [image] to show, as fractions of it
  /// from its top-left corner (the recipe's `reactionCrop`): only that piece
  /// is placed. Without it the cut is around the middle.
  private static func place(
    _ image: CIImage, in rect: CGRect, canvas: CGSize, keeping part: CGRect? = nil
  ) -> CIImage {
    let target = CGRect(
      x: rect.minX, y: canvas.height - rect.maxY, width: rect.width, height: rect.height)
    var image = image
    if let part {
      let whole = image.extent
      image = image.cropped(
        to: CGRect(
          x: whole.minX + part.minX * whole.width,
          y: whole.minY + (1 - part.maxY) * whole.height,
          width: part.width * whole.width, height: part.height * whole.height))
    }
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

  /// Where the face is through the video at [url], for the framing rules in
  /// Dart (face_framing.dart): how many moments were looked at, then for
  /// each moment that showed a face its time in milliseconds and the face's
  /// box, as left, top, width and height in fractions of the upright picture
  /// from its top-left corner. Nil when the video cannot be read at all,
  /// which is not the same as "no face".
  ///
  /// A moment every half second is looked at with Apple's Vision (at least 6
  /// moments, at most 48). Vision finds a face at any angle and one that is
  /// partly hidden. Two people watching together are framed together: the
  /// box holds the biggest face and any other at least half its size.
  /// Nothing leaves the phone.
  ///
  /// A video on the server is saved to the phone first and deleted after:
  /// reading dozens of pictures over the network one by one is slow and
  /// uneven.
  private static func trackFace(in url: URL) async -> [Double]? {
    var file = url
    if !url.isFileURL {
      let name = "face-\(UUID().uuidString)"
      guard
        let fetched = try? await fetch(url, into: FileManager.default.temporaryDirectory, name: name)
      else { return nil }
      file = fetched
    }
    defer { if !url.isFileURL { try? FileManager.default.removeItem(at: file) } }
    let asset = AVURLAsset(url: file)
    guard let length = try? await asset.load(.duration).seconds, length > 0 else { return nil }
    let reader = AVAssetImageGenerator(asset: asset)
    reader.appliesPreferredTrackTransform = true
    reader.maximumSize = CGSize(width: 640, height: 640)
    // Without this the nearest stored frame is answered, often a whole
    // second away, and neighbouring moments would show the same picture.
    let near = CMTime(value: 1, timescale: 10)
    reader.requestedTimeToleranceBefore = near
    reader.requestedTimeToleranceAfter = near
    let moments = min(48, max(6, Int(length * 2)))
    var looked = 0.0
    var faces: [Double] = []
    for index in 0..<moments {
      let wanted = CMTime(
        seconds: length * (Double(index) + 0.5) / Double(moments), preferredTimescale: 600)
      guard let read = try? await reader.image(at: wanted) else { continue }
      let request = VNDetectFaceRectanglesRequest()
      #if targetEnvironment(simulator)
        // The simulator's graphics chip refuses Vision; its processor does not.
        request.usesCPUOnly = true
      #endif
      // A moment Vision could not look at is not a moment without a face.
      guard (try? VNImageRequestHandler(cgImage: read.image).perform([request])) != nil else {
        continue
      }
      looked += 1
      let boxes = (request.results ?? []).map(\.boundingBox)
      guard let biggest = boxes.map({ $0.width * $0.height }).max() else { continue }
      let box = boxes.filter { $0.width * $0.height >= biggest / 2 }.reduce(CGRect.null) {
        $0.union($1)
      }
      // Vision counts from the bottom-left corner, in fractions.
      faces += [
        read.actualTime.seconds * 1000, Double(box.minX), Double(1 - box.maxY),
        Double(box.width), Double(box.height),
      ]
    }
    return looked == 0 ? nil : [looked] + faces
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
  /// Making the clip stopped moving and was given up.
  case stuck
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
  /// Where each file starts playing, and how long the pair plays.
  let reactionStart: CMTime
  let mediaStart: CMTime
  let length: CMTime
  /// The piece of the reaction's picture to show, as fractions of it from
  /// its top-left corner; nil shows what is around its middle.
  let reactionCrop: CGRect?
  /// The picture the clip ends on and for how long; nil ends with the pair.
  let endCard: CIImage?
  let endCardLength: CMTime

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
    self.reactionCrop = Self.rect(map["reactionCrop"]).flatMap { $0.isEmpty ? nil : $0 }
    let endCardMs = map["endCardMs"] as? Int ?? 0
    self.endCard =
      endCardMs > 0
      ? (map["endCard"] as? FlutterStandardTypedData).flatMap { CIImage(data: $0.data) } : nil
    self.endCardLength = CMTime(value: CMTimeValue(endCardMs), timescale: 1000)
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

  /// Gives up reading; a read that is waiting on the file returns.
  func stop() { reader.cancelReading() }
}

/// What the feeds of a clip's tracks report, from the writer's own queues,
/// to the task that waits for them.
private final class FeedTally {
  private let lock = NSLock()
  private var open = 0
  private var steps = 0
  private var failure: Error?

  /// A track started being fed.
  func opened() { lock.withLock { open += 1 } }

  /// A track took one more piece.
  func stepped() { lock.withLock { steps += 1 } }

  /// A track is done; [error] when it broke.
  func closed(_ error: Error?) {
    lock.withLock {
      open -= 1
      failure = failure ?? error
    }
  }

  /// Returns when every track is done. Throws what a track threw, a
  /// cancellation, `write` when the writer broke, or `stuck` when nothing
  /// moved for twenty seconds (a piece takes a few thousandths of one), so
  /// the person sees "try again" instead of a ring that never ends.
  func wait(on writer: AVAssetWriter) async throws {
    var seen = 0
    var quiet = 0
    while true {
      let (open, steps, failure) = lock.withLock { (self.open, self.steps, self.failure) }
      if let failure { throw failure }
      if open == 0 { return }
      guard writer.status == .writing else { throw ClipError.write }
      quiet = steps == seen ? quiet + 1 : 0
      seen = steps
      if quiet > 400 { throw ClipError.stuck }
      try await Task.sleep(nanoseconds: 50_000_000)
    }
  }
}

/// Reads the reaction's sound for the part of it the clip keeps, and feeds
/// it to the writer as AAC.
private final class SoundSource {
  /// The writer's sound track; added to the writer by the caller.
  let input: AVAssetWriterInput
  private let reader: AVAssetReader
  private let output: AVAssetReaderTrackOutput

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
  }

  /// Hands the writer the next piece of sound; false when it ran out.
  func appendNext() throws -> Bool {
    guard let sample = output.copyNextSampleBuffer() else { return false }
    guard input.append(sample) else { throw ClipError.write }
    return true
  }

  /// Gives up reading; a read that is waiting on the file returns.
  func stop() { reader.cancelReading() }
}

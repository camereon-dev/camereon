import Flutter
import ImageIO
import MLKitFaceDetection
import MLKitVision
import UIKit
import Vision

/// All expensive work is serialized; a memory warning queues release after the
/// active call, never invalidating a session while ONNX Runtime is using it.
final class DetectionBridge {
  private let worker = DispatchQueue(label: "dev.camereon.detection", qos: .userInitiated)
  private let runtime = DetectionRuntime()
  private var busy = Set<String>()  // Main-thread only.
  private var memoryObserver: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger) {
    for kind in ["face_detection", "text_regions", "object_regions", "japanese_ocr"] {
      FlutterMethodChannel(name: "dev.camereon/\(kind)", binaryMessenger: messenger)
        .setMethodCallHandler { [weak self] call, result in
          guard let self else {
            result(FlutterError(code: "unavailable", message: "検出器を利用できません", details: nil))
            return
          }
          if call.method == "release" {
            self.worker.async {
              self.runtime.release()
              DispatchQueue.main.async { result(nil) }
            }
            return
          }
          guard call.method == "detect" else {
            result(FlutterMethodNotImplemented)
            return
          }
          guard let arguments = call.arguments as? [String: Any], !self.busy.contains(kind) else {
            result(FlutterError(code: "busy", message: "検出器を利用できません", details: nil))
            return
          }
          self.busy.insert(kind)
          self.worker.async {
            let response: Any
            do {
              response = try autoreleasepool { () -> [String: Any] in
                switch kind {
                case "japanese_ocr": return try Self.japaneseOcr(arguments)
                case "face_detection": return try Self.faces(arguments)
                case "text_regions":
                  let detailed = arguments["detailed"] as? Bool ?? true
                  return try TextRegionDetector(runtime: self.runtime).detect(
                    PixelImage(arguments, limit: detailed ? 2560 : 960), detailed: detailed)
                default:
                  return try ObjectRegionDetector(runtime: self.runtime).detect(
                    PixelImage(arguments, limit: 1600))
                }
              }
            } catch {
              // No image bytes, OCR text or native exception payloads in logs.
              response = FlutterError(
                code: "detectionFailed", message: "候補を検出できませんでした", details: nil)
            }
            DispatchQueue.main.async {
              self.busy.remove(kind)
              result(response)
            }
          }
        }
    }
    memoryObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self else { return }
      self.worker.async { self.runtime.release() }
    }
  }

  deinit {
    if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) }
  }

  private static func japaneseOcr(_ arguments: [String: Any]) throws -> [String: Any] {
    let pixels = try PixelImage(arguments, limit: 2560)
    guard let provider = CGDataProvider(data: Data(pixels.bytes) as CFData),
      let image = CGImage(width: pixels.width, height: pixels.height,
        bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels.width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { throw DetectionError() }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    guard try request.supportedRecognitionLanguages().contains("ja-JP") else {
      throw DetectionError()
    }
    request.recognitionLanguages = ["ja-JP", "en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
    let observations = request.results ?? []
    var lines = [[[String: Any]]]()
    for observation in observations.prefix(1000) {
      guard let candidate = observation.topCandidates(1).first else { continue }
      var glyphs = [[String: Any]]()
      for start in candidate.string.indices {
        let end = candidate.string.index(after: start)
        guard let box = try candidate.boundingBox(for: start..<end)?.boundingBox else { continue }
        let left = max(0, box.minX * Double(pixels.width))
        let top = max(0, (1 - box.maxY) * Double(pixels.height))
        let right = min(Double(pixels.width), box.maxX * Double(pixels.width))
        let bottom = min(Double(pixels.height), (1 - box.minY) * Double(pixels.height))
        if left < right && top < bottom {
          glyphs.append(["text": String(candidate.string[start..<end]),
                         "box": [left, top, right, bottom]])
        }
      }
      lines.append(glyphs)
    }
    return ["lines": lines, "truncated": observations.count > 1000]
  }

  private static func faces(_ arguments: [String: Any]) throws -> [String: Any] {
    guard let bytes = arguments["bytes"] as? FlutterStandardTypedData,
      let width = arguments["width"] as? Int, let height = arguments["height"] as? Int,
      width > 0, height > 0, width <= 25_000_000 / height,
      bytes.data.count <= 128 * 1024 * 1024,
      let source = CGImageSourceCreateWithData(bytes.data as CFData, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      properties[kCGImagePropertyPixelWidth] as? Int == width,
      properties[kCGImagePropertyPixelHeight] as? Int == height,
      let cg = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 1600,
        ] as CFDictionary)
    else { throw DetectionError() }
    let minFaceSize = arguments["minFaceSize"] as? Double ?? 0.02
    guard minFaceSize.isFinite, minFaceSize > 0, minFaceSize <= 1 else { throw DetectionError() }
    let options = FaceDetectorOptions()
    options.performanceMode = .accurate
    options.minFaceSize = CGFloat(minFaceSize)
    let detector = FaceDetector.faceDetector(options: options)
    let image = VisionImage(image: UIImage(cgImage: cg))
    image.orientation = .up
    let faces = try detector.results(in: image)
    // ML Kit outlines only the most prominent face in an image, so ask again
    // on a crop around each face. Small or surplus faces keep the oval.
    let outlineOptions = FaceDetectorOptions()
    outlineOptions.performanceMode = .accurate
    outlineOptions.contourMode = .all
    outlineOptions.minFaceSize = 0.25
    let outliner = FaceDetector.faceDetector(options: outlineOptions)
    return [
      "width": cg.width, "height": cg.height,
      "faces": faces.enumerated().map { index, face -> [String: Any] in
        var entry: [String: Any] = [
          "bounds": [face.frame.minX, face.frame.minY, face.frame.maxX, face.frame.maxY]
        ]
        if index < 12, let outline = Self.outline(of: face.frame, in: cg, using: outliner) {
          entry["contour"] = outline
        }
        return entry
      },
    ]
  }

  /// The face outline as x0, y0, x1, y1… in [image] pixels, or nil.
  private static func outline(of face: CGRect, in image: CGImage, using detector: FaceDetector)
    -> [CGFloat]?
  {
    guard min(face.width, face.height) >= 48 else { return nil }
    let crop = face.insetBy(dx: -face.width * 0.4, dy: -face.height * 0.4)
      .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
      .integral
    guard crop.width >= 48, crop.height >= 48, let part = image.cropping(to: crop) else {
      return nil
    }
    let input = VisionImage(image: UIImage(cgImage: part))
    input.orientation = .up
    guard let found = try? detector.results(in: input) else { return nil }
    let expected = face.offsetBy(dx: -crop.minX, dy: -crop.minY)
    let match = found.filter { $0.frame.intersects(expected) }.min { a, b in
      hypot(a.frame.midX - expected.midX, a.frame.midY - expected.midY)
        < hypot(b.frame.midX - expected.midX, b.frame.midY - expected.midY)
    }
    guard let points = match?.contour(ofType: .face)?.points, points.count >= 10 else {
      return nil
    }
    return points.flatMap { [$0.x + crop.minX, $0.y + crop.minY] }
  }
}

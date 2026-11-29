import Flutter
import ImageIO
import MLKitFaceDetection
import MLKitVision
import UIKit
import Vision

struct DetectionError: Error {}

/// RGBA pixels sent from Dart for OCR.
struct PixelImage {
  let bytes: [UInt8]
  let width: Int
  let height: Int

  init(_ arguments: [String: Any], limit: Int) throws {
    guard let data = arguments["bytes"] as? FlutterStandardTypedData,
      let w = arguments["width"] as? Int, let h = arguments["height"] as? Int,
      w > 0, h > 0, w <= limit, h <= limit, data.data.count == w * h * 4
    else { throw DetectionError() }
    bytes = Array(data.data)
    width = w
    height = h
  }
}

/// Face detection and Japanese OCR. Each kind runs one request at a time on a
/// shared serial queue.
final class DetectionBridge {
  private let worker = DispatchQueue(label: "dev.camereon.detection", qos: .userInitiated)
  private var busy = Set<String>()  // Main-thread only.

  init(messenger: FlutterBinaryMessenger) {
    for kind in ["face_detection", "japanese_ocr"] {
      FlutterMethodChannel(name: "dev.camereon/\(kind)", binaryMessenger: messenger)
        .setMethodCallHandler { [weak self] call, result in
          guard let self else {
            result(FlutterError(code: "unavailable", message: "検出器を利用できません", details: nil))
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
                kind == "japanese_ocr"
                  ? try Self.japaneseOcr(arguments) : try Self.faces(arguments)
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
    return [
      "width": cg.width, "height": cg.height,
      "faces": faces.map { face in
        [face.frame.minX, face.frame.minY, face.frame.maxX, face.frame.maxY]
      },
    ]
  }
}

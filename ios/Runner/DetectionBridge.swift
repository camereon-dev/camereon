import Flutter
import MLKitFaceDetection
import MLKitVision
import UIKit
import Vision

struct DetectionError: Error {}

/// OCR と顔検出で共有する画素。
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

  /// 再エンコードによるコピーを避ける。
  func cgImage() throws -> CGImage {
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { throw DetectionError() }
    return image
  }
}

/// 小さい画像を拡大せず、長辺に上限を設ける。
func shrink(_ image: CGImage, to side: Int) throws -> CGImage {
  let longest = max(image.width, image.height)
  guard longest > side else { return image }
  let scale = Double(side) / Double(longest)
  let w = max(1, Int((Double(image.width) * scale).rounded()))
  let h = max(1, Int((Double(image.height) * scale).rounded()))
  guard
    let context = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  else { throw DetectionError() }
  context.interpolationQuality = .high
  context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
  guard let shrunk = context.makeImage() else { throw DetectionError() }
  return shrunk
}

/// 画像処理が重ならないよう、顔検出と日本語 OCR を同じキューで実行する。
final class DetectionBridge {
  private let worker = DispatchQueue(label: "dev.camereon.detection", qos: .userInitiated)
  private var busy = Set<String>()  // メインスレッドだけで更新する。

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
              // 画像・認識文字列・例外の詳細をログに残さない。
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
    let image = try pixels.cgImage()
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
        guard let frame = try candidate.boundingBox(for: start..<end) else { continue }
        let box = frame.boundingBox
        let left = max(0, box.minX * Double(pixels.width))
        let top = max(0, (1 - box.maxY) * Double(pixels.height))
        let right = min(Double(pixels.width), box.maxX * Double(pixels.width))
        let bottom = min(Double(pixels.height), (1 - box.minY) * Double(pixels.height))
        if left < right && top < bottom {
          // 単語内の各文字に同じ枠が返っても、傾きを失わないようにする。
          let points: [CGPoint] = [frame.topLeft, frame.topRight, frame.bottomRight, frame.bottomLeft]
          var corners = [Double]()
          for point in points {
            corners.append(Double(point.x) * Double(pixels.width))
            corners.append((1.0 - Double(point.y)) * Double(pixels.height))
          }
          glyphs.append(["text": String(candidate.string[start..<end]),
                         "box": [left, top, right, bottom], "corners": corners])
        }
      }
      lines.append(glyphs)
    }
    return ["lines": lines, "truncated": observations.count > 1000]
  }

  /// 写真の再デコードを避けるため OCR と画素を共有する。
  private static func faces(_ arguments: [String: Any]) throws -> [String: Any] {
    let cg = try shrink(PixelImage(arguments, limit: 4096).cgImage(), to: 1600)
    let minFaceSize = arguments["minFaceSize"] as? Double ?? 0.02
    guard minFaceSize.isFinite, minFaceSize > 0, minFaceSize <= 1 else { throw DetectionError() }
    let options = FaceDetectorOptions()
    options.performanceMode = .accurate
    options.minFaceSize = CGFloat(minFaceSize)
    let detector = FaceDetector.faceDetector(options: options)
    let image = VisionImage(image: UIImage(cgImage: cg))
    image.orientation = .up
    let faces = try detector.results(in: image)
    // ML Kit が最も目立つ顔だけに輪郭を返すため、顔ごとに切り出す。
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

  /// 輪郭がなければ楕円で隠せるよう nil を返す。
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

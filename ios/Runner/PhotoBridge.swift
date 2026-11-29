import Flutter
import ImageIO
import Photos
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// Only rendered pixels enter Flutter; only flattened JPEG data leaves it.
final class PhotoBridge: NSObject, PHPickerViewControllerDelegate {
  private var pendingPick: FlutterResult?
  private var saving = false
  private let worker = DispatchQueue(label: "dev.camereon.photo", qos: .userInitiated)

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    FlutterMethodChannel(name: "dev.camereon/photo_picker", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "pick" else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.pick(result)
      }
    FlutterMethodChannel(name: "dev.camereon/photo_saver", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "save" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let bytes = (call.arguments as? [String: Any])?["bytes"] as? FlutterStandardTypedData
        else {
          result("failed")
          return
        }
        self?.save(bytes.data, result: result)
      }
    // Only the flattened, redacted JPEG from Dart is ever shared.
    FlutterMethodChannel(name: "dev.camereon/photo_share", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "share":
          guard let bytes = (call.arguments as? [String: Any])?["bytes"] as? FlutterStandardTypedData
          else {
            result(false)
            return
          }
          self?.share(bytes.data, result: result)
        case "open":
          // iOS cannot open one specific asset; Photos opens on recent items.
          guard let url = URL(string: "photos-redirect://") else {
            result(false)
            return
          }
          UIApplication.shared.open(url, options: [:]) { result($0) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    // Only a small thumbnail of the newest photo, for the library button.
    FlutterMethodChannel(name: "dev.camereon/photo_library", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        let arguments = call.arguments as? [String: Any]
        let size = min(max(arguments?["size"] as? Int ?? 192, 32), 1024)
        let id = arguments?["id"] as? String ?? ""
        switch call.method {
        case "latestThumbnail":
          self?.latestThumbnail(
            size: size, request: arguments?["request"] as? Bool ?? false, result: result)
        case "recent":
          self?.recent(
            offset: max(arguments?["offset"] as? Int ?? 0, 0),
            limit: min(max(arguments?["limit"] as? Int ?? 120, 1), 500),
            result: result)
        case "thumbnail":
          self?.thumbnail(id: id, size: size, result: result)
        case "image":
          self?.image(id: id, result: result)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    // Also exercised by device tests with oriented/HEIC inputs.
    FlutterMethodChannel(name: "dev.camereon/image_normalizer", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "normalize", let bytes = call.arguments as? FlutterStandardTypedData
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.worker.async {
          do {
            let data = try Self.normalize(bytes.data)
            DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: data)) }
          } catch {
            DispatchQueue.main.async { result(Self.failure()) }
          }
        }
      }
  }

  private static func access(_ status: PHAuthorizationStatus) -> String {
    switch status {
    case .authorized: return "granted"
    case .limited: return "limited"
    default: return "denied"
    }
  }

  private static func newestFirst() -> PHFetchOptions {
    let options = PHFetchOptions()
    options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    return options
  }

  private func recent(offset: Int, limit: Int, result: @escaping FlutterResult) {
    let access = Self.access(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    guard access != "denied" else {
      result(["access": access, "ids": [String]()])
      return
    }
    let assets = PHAsset.fetchAssets(with: .image, options: Self.newestFirst())
    var ids: [String] = []
    if offset < assets.count {
      let end = min(offset + limit, assets.count)
      assets.enumerateObjects(at: IndexSet(offset..<end), options: []) { asset, _, _ in
        ids.append(asset.localIdentifier)
      }
    }
    result(["access": access, "ids": ids])
  }

  private func asset(_ id: String) -> PHAsset? {
    PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
  }

  private func thumbnail(id: String, size: Int, result: @escaping FlutterResult) {
    guard let asset = asset(id) else {
      result(Self.failure())
      return
    }
    let options = PHImageRequestOptions()
    options.deliveryMode = .highQualityFormat
    options.resizeMode = .fast
    options.isNetworkAccessAllowed = true
    PHImageManager.default().requestImage(
      for: asset, targetSize: CGSize(width: size, height: size), contentMode: .aspectFill,
      options: options
    ) { image, _ in
      let data = image?.jpegData(compressionQuality: 0.85)
      DispatchQueue.main.async {
        result(data.map { FlutterStandardTypedData(bytes: $0) } ?? Self.failure())
      }
    }
  }

  private func image(id: String, result: @escaping FlutterResult) {
    guard let asset = asset(id) else {
      result(Self.failure())
      return
    }
    let options = PHImageRequestOptions()
    options.version = .current
    options.deliveryMode = .highQualityFormat
    options.isNetworkAccessAllowed = true
    PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) {
      [weak self] data, _, _, _ in
      guard let self else { return }
      self.worker.async {
        do {
          guard let data, data.count <= 128 * 1024 * 1024 else { throw PhotoError.invalid }
          let normalized = try autoreleasepool { try Self.normalize(data) }
          DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: normalized)) }
        } catch {
          DispatchQueue.main.async { result(Self.failure()) }
        }
      }
    }
  }

  private func latestThumbnail(size: Int, request: Bool, result: @escaping FlutterResult) {
    let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    // The system asks only once; later changes happen in Settings.
    if status == .notDetermined && request {
      PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
        DispatchQueue.main.async {
          self?.latestThumbnail(size: size, request: false, result: result)
        }
      }
      return
    }
    let access = Self.access(status)
    guard access != "denied" else {
      result(["access": access])
      return
    }
    let options = Self.newestFirst()
    options.fetchLimit = 1
    guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject else {
      result(["access": access])
      return
    }
    let request = PHImageRequestOptions()
    request.deliveryMode = .highQualityFormat
    request.resizeMode = .fast
    request.isNetworkAccessAllowed = false
    PHImageManager.default().requestImage(
      for: asset,
      targetSize: CGSize(width: size, height: size),
      contentMode: .aspectFill,
      options: request
    ) { image, _ in
      var reply: [String: Any] = ["access": access]
      if let data = image?.jpegData(compressionQuality: 0.85) {
        reply["bytes"] = FlutterStandardTypedData(bytes: data)
      }
      DispatchQueue.main.async { result(reply) }
    }
  }

  private static func failure() -> FlutterError {
    FlutterError(code: "failed", message: "写真を処理できませんでした。静止画・25メガピクセル以内の写真を選んでください。", details: nil)
  }

  private func pick(_ result: @escaping FlutterResult) {
    guard pendingPick == nil else {
      result(FlutterError(code: "busy", message: "写真を選択中です", details: nil))
      return
    }
    guard
      var presenter = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
        .first(where: { $0.isKeyWindow })?.rootViewController
    else {
      result(Self.failure())
      return
    }
    while let presented = presenter.presentedViewController { presenter = presented }
    pendingPick = result
    var configuration = PHPickerConfiguration()
    configuration.filter = .images
    configuration.selectionLimit = 1
    configuration.preferredAssetRepresentationMode = .current
    let picker = PHPickerViewController(configuration: configuration)
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let item = results.first?.itemProvider else {
      finishPick(nil)
      return
    }
    // Provider's temporary URL exists only during this callback; consume it here.
    item.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) {
      [weak self] url, error in
      guard let self else { return }
      do {
        guard error == nil, let url,
          let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size > 0, size <= 128 * 1024 * 1024
        else { throw PhotoError.invalid }
        let normalized = try autoreleasepool {
          try Self.normalize(Data(contentsOf: url, options: .mappedIfSafe))
        }
        DispatchQueue.main.async { self.finishPick(FlutterStandardTypedData(bytes: normalized)) }
      } catch {
        DispatchQueue.main.async { self.finishPick(Self.failure()) }
      }
    }
  }

  private func finishPick(_ value: Any?) {
    let callback = pendingPick
    pendingPick = nil
    callback?(value)
  }

  enum PhotoError: Error { case invalid }

  static func normalize(_ data: Data) throws -> Data {
    guard !data.isEmpty, data.count <= 128 * 1024 * 1024,
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      CGImageSourceGetCount(source) == 1,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0, width <= 25_000_000 / height
    else { throw PhotoError.invalid }
    let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
    guard (1...8).contains(orientation),
      let decoded = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: max(width, height),
          kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary),
      let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: decoded.width, height: decoded.height,
        bitsPerComponent: 8, bytesPerRow: decoded.width * 4, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw PhotoError.invalid }
    let bounds = CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height)
    context.setFillColor(UIColor.white.cgColor)
    context.fill(bounds)
    context.draw(decoded, in: bounds)
    guard let clean = context.makeImage() else { throw PhotoError.invalid }
    let output = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        output, UTType.png.identifier as CFString, 1, nil)
    else {
      throw PhotoError.invalid
    }
    CGImageDestinationAddImage(destination, clean, nil)
    guard CGImageDestinationFinalize(destination) else { throw PhotoError.invalid }
    return output as Data
  }

  private static func topViewController() -> UIViewController? {
    guard
      var presenter = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
        .first(where: { $0.isKeyWindow })?.rootViewController
    else { return nil }
    while let presented = presenter.presentedViewController { presenter = presented }
    return presenter
  }

  /// Share sheet over a temporary JPEG file, so X, Messages and "Save to
  /// Files" all receive a real image file. The file is removed afterwards.
  private func share(_ bytes: Data, result: @escaping FlutterResult) {
    guard bytes.count >= 4, bytes.count <= 128 * 1024 * 1024, bytes[0] == 0xFF, bytes[1] == 0xD8,
      let presenter = Self.topViewController()
    else {
      result(false)
      return
    }
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("camereon_\(UUID().uuidString).jpg")
    do {
      try bytes.write(to: file, options: [.atomic, .completeFileProtection])
    } catch {
      result(false)
      return
    }
    let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    sheet.completionWithItemsHandler = { _, _, _, _ in
      try? FileManager.default.removeItem(at: file)
    }
    if let popover = sheet.popoverPresentationController {
      // iPad: anchor near the bottom bar, where the share button is.
      let bounds = presenter.view.bounds
      popover.sourceView = presenter.view
      popover.sourceRect = CGRect(x: bounds.midX, y: bounds.maxY - 80, width: 1, height: 1)
      popover.permittedArrowDirections = []
    }
    presenter.present(sheet, animated: true)
    result(true)
  }

  private func save(_ bytes: Data, result: @escaping FlutterResult) {
    guard !saving, bytes.count >= 4, bytes.count <= 128 * 1024 * 1024,
      let source = CGImageSourceCreateWithData(bytes as CFData, nil),
      CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
      CGImageSourceGetCount(source) == 1,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0, width <= 25_000_000 / height
    else {
      result("failed")
      return
    }
    saving = true
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
      guard status == .authorized else {
        DispatchQueue.main.async {
          self?.saving = false
          result("permissionDenied")
        }
        return
      }
      PHPhotoLibrary.shared().performChanges({
        let request = PHAssetCreationRequest.forAsset()
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = "camereon_\(UUID().uuidString).jpg"
        options.uniformTypeIdentifier = UTType.jpeg.identifier
        // New asset, with exactly one resource. Never attach the input or adjustment data.
        request.addResource(with: .photo, data: bytes, options: options)
      }) { success, _ in
        DispatchQueue.main.async {
          self?.saving = false
          result(success ? "saved" : "failed")
        }
      }
    }
  }
}

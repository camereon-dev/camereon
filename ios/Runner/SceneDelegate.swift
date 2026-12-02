import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private let previewCover = UIView()

  override func sceneWillResignActive(_ scene: UIScene) {
    // UIKit が履歴用の画像を撮る前に、写真を含むウインドウ全体を覆う。
    if let window {
      previewCover.frame = window.bounds
      previewCover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      previewCover.backgroundColor = .black
      window.addSubview(previewCover)
    }
    super.sceneWillResignActive(scene)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    previewCover.removeFromSuperview()
  }
}

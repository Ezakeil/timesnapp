import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)

    // `window` only exists after the super call above — this is the real
    // place to wire up app-level method channels under the UIScene lifecycle,
    // not AppDelegate.didFinishLaunchingWithOptions.
    if let controller = window?.rootViewController as? FlutterViewController,
       let appDelegate = UIApplication.shared.delegate as? AppDelegate {
      appDelegate.setupImageChannel(messenger: controller.binaryMessenger)
    }
  }
}

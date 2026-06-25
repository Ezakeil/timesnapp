import Flutter
import UIKit
import Photos

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var imageChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // This app uses the UIScene lifecycle (see Info.plist's
    // UIApplicationSceneManifest) — `window` is owned by SceneDelegate and is
    // never populated here, so this is a no-op in practice. The real setup
    // happens in SceneDelegate via setupImageChannel(messenger:) once its
    // window actually exists. Left as a harmless fallback for any non-scene
    // launch path.
    if let controller = window?.rootViewController as? FlutterViewController {
      setupImageChannel(messenger: controller.binaryMessenger)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Registers the native image-processor method channel. Called from
  /// SceneDelegate once its window/rootViewController is available.
  func setupImageChannel(messenger: FlutterBinaryMessenger) {
    guard imageChannel == nil else { return }
    imageChannel = FlutterMethodChannel(
      name: "anti_fraud_timestamp/image_processor",
      binaryMessenger: messenger
    )
    imageChannel?.setMethodCallHandler { [weak self] call, result in
      self?.handleImageProcessor(call: call, result: result)
    }
  }

  private func handleImageProcessor(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "burnOverlay":
      handleBurnOverlay(call: call, result: result)
    case "saveImageToPhotoLibrary":
      handleSaveImageToPhotoLibrary(call: call, result: result)
    case "saveFileToPhotoLibrary":
      handleSaveFileToPhotoLibrary(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleBurnOverlay(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let jpegBytes = args["jpegBytes"] as? FlutterStandardTypedData else {
      result(FlutterError(code: "BAD_ARGS", message: "jpegBytes required", details: nil))
      return
    }

    let viewportAspect = args["viewportAspect"] as? Double ?? 0.5625
    let timeStr   = args["timeStr"]   as? String ?? ""
    let dateStr   = args["dateStr"]   as? String ?? ""
    let address   = args["address"]   as? String ?? ""
    let isOnline  = args["isOnline"]  as? Bool   ?? false
    let fontWhite = args["fontWhite"] as? Bool   ?? true
    let contrast  = args["contrast"]  as? Double ?? 0.45

    DispatchQueue.global(qos: .userInitiated).async {
      let burned = NativeImageProcessor.burnOverlay(
        jpegData: jpegBytes.data,
        viewportAspect: viewportAspect,
        timeStr: timeStr,
        dateStr: dateStr,
        address: address,
        isOnline: isOnline,
        fontWhite: fontWhite,
        contrast: contrast
      )
      DispatchQueue.main.async {
        if let data = burned {
          result(FlutterStandardTypedData(bytes: data))
        } else {
          result(FlutterError(code: "BURN_FAILED", message: "Native burn returned nil", details: nil))
        }
      }
    }
  }

  /// Writes image bytes (JPEG/PNG) directly into the system Photos library,
  /// so the asset actually shows up in the Photos app — writing to the app's
  /// own sandbox directory never does, regardless of permission state.
  private func handleSaveImageToPhotoLibrary(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let bytes = args["bytes"] as? FlutterStandardTypedData else {
      result(FlutterError(code: "BAD_ARGS", message: "bytes required", details: nil))
      return
    }
    let data = bytes.data

    PHPhotoLibrary.shared().performChanges({
      let request = PHAssetCreationRequest.forAsset()
      // Raw Data (no file extension to sniff) needs an explicit UTI hint —
      // without it PHAssetCreationRequest frequently fails to infer the
      // resource type and silently no-ops.
      let options = PHAssetResourceCreationOptions()
      options.uniformTypeIdentifier = "public.jpeg"
      request.addResource(with: .photo, data: data, options: options)
    }) { success, error in
      DispatchQueue.main.async {
        if success {
          result(true)
        } else {
          result(FlutterError(
            code: "SAVE_FAILED",
            message: error?.localizedDescription ?? "PHPhotoLibrary save failed",
            details: nil))
        }
      }
    }
  }

  /// Adds an existing file on disk (photo or video) to the system Photos
  /// library by reference, without re-reading it into memory.
  private func handleSaveFileToPhotoLibrary(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String,
          let isVideo = args["isVideo"] as? Bool else {
      result(FlutterError(code: "BAD_ARGS", message: "path and isVideo required", details: nil))
      return
    }
    let url = URL(fileURLWithPath: path)

    PHPhotoLibrary.shared().performChanges({
      let request = PHAssetCreationRequest.forAsset()
      request.addResource(with: isVideo ? .video : .photo, fileURL: url, options: nil)
    }) { success, error in
      DispatchQueue.main.async {
        if success {
          result(true)
        } else {
          result(FlutterError(
            code: "SAVE_FAILED",
            message: error?.localizedDescription ?? "PHPhotoLibrary save failed",
            details: nil))
        }
      }
    }
  }
}

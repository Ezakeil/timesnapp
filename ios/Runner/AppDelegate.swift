import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var imageChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      imageChannel = FlutterMethodChannel(
        name: "anti_fraud_timestamp/image_processor",
        binaryMessenger: controller.binaryMessenger
      )
      imageChannel?.setMethodCallHandler { [weak self] call, result in
        self?.handleImageProcessor(call: call, result: result)
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func handleImageProcessor(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "burnOverlay" else {
      result(FlutterMethodNotImplemented)
      return
    }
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
}

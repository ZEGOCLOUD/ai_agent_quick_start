import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let camera = FlutterMethodChannel(
      name: "quickstart/camera", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    camera.setMethodCallHandler { call, result in
      guard call.method == "positions" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result([
        "front": AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil,
        "back": AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil,
      ])
    }
  }
}

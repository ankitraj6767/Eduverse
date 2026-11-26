import Flutter
import Foundation
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    #if DEBUG
    // AppAuth uses the platform URL session. Do not retain token responses
    // in the application's HTTP cache.
    URLCache.shared.removeAllCachedResponses()
    URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, diskPath: nil)
    #endif
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "eduverse/workspace_capture",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      DispatchQueue.main.async {
        let delegates = UIApplication.shared.connectedScenes.compactMap {
          $0.delegate as? SceneDelegate
        }
        guard delegates.count == 1, let scene = delegates.first else {
          result(FlutterError(code: "capture_unavailable", message: nil, details: nil))
          return
        }

        let success: Bool
        switch call.method {
        case "arm":
          success = scene.armWorkspaceCapture()
        case "foregroundReady":
          success = scene.revealWorkspaceForeground()
        case "disarm":
          success = scene.disarmWorkspaceCapture()
        default:
          result(FlutterMethodNotImplemented)
          return
        }
        if success {
          result(true)
        } else {
          result(FlutterError(code: "capture_unavailable", message: nil, details: nil))
        }
      }
    }
  }
}

import Flutter
import UIKit
import GoogleMaps


@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GMSServices.provideAPIKey("AIzaSyA_6WfUTmQ1c9hPmnm3bRwvDkYjsfDd0lQ")
    // UIScene lifecycle: plugins are registered through this registrant.
    pluginRegistrant = PluginRegistrant()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

class PluginRegistrant: NSObject, FlutterPluginRegistrant {
  func register(with registry: FlutterPluginRegistry) {
    GeneratedPluginRegistrant.register(with: registry)
  }
}

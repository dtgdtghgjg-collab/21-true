import Flutter
import UIKit
import UserNotifications
import AVFoundation

private final class VolumeStream: NSObject, FlutterStreamHandler {
  private var observation: NSKeyValueObservation?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    let session = AVAudioSession.sharedInstance()
    events(Double(session.outputVolume))
    observation = session.observe(\.outputVolume, options: [.new]) { _, change in
      guard let volume = change.newValue else { return }
      DispatchQueue.main.async { events(Double(volume)) }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    observation?.invalidate()
    observation = nil
    return nil
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let volumeStream = VolumeStream()
  private var volumeChannel: FlutterEventChannel?
  private var audioChannel: FlutterMethodChannel?
  private var iconChannel: FlutterMethodChannel?
  private var iconChangePending = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let method = FlutterMethodChannel(name: "app21/audio", binaryMessenger: messenger)
    method.setMethodCallHandler { call, result in
      if call.method == "systemVolume" {
        result(Double(AVAudioSession.sharedInstance().outputVolume))
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    audioChannel = method
    let events = FlutterEventChannel(name: "app21/audio/volume", binaryMessenger: messenger)
    events.setStreamHandler(volumeStream)
    volumeChannel = events
    let icon = FlutterMethodChannel(name: "app21/icon", binaryMessenger: messenger)
    icon.setMethodCallHandler { [weak self] call, result in
      DispatchQueue.main.async {
        guard let self = self else {
          result(FlutterError(code: "ICON_UNAVAILABLE", message: nil, details: nil))
          return
        }
        self.handleIconCall(call, result: result)
      }
    }
    iconChannel = icon
  }

  private func bundledIconNames() -> [String] {
    let base = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
    let pad = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons~ipad") as? [String: Any]
    let icons = UIDevice.current.userInterfaceIdiom == .pad ? (pad ?? base) : base
    let variants = icons?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
    return variants.filter { !$0.key.isEmpty && $0.value is [String: Any] }.keys.sorted()
  }

  private func iconState() -> [String: Any] {
    let app = UIApplication.shared
    let current: Any = app.alternateIconName.map { $0 as Any } ?? NSNull()
    return [
      "supported": app.supportsAlternateIcons,
      "current": current,
      "variants": bundledIconNames()
    ]
  }

  private func handleIconCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "state" {
      result(iconState())
      return
    }
    guard call.method == "select" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let arguments = call.arguments as? [String: Any], let raw = arguments["name"] else {
      result(FlutterError(code: "ICON_INVALID", message: "Missing icon name", details: nil))
      return
    }
    let name: String?
    if raw is NSNull {
      name = nil
    } else if let chosen = raw as? String, bundledIconNames().contains(chosen) {
      name = chosen
    } else {
      result(FlutterError(code: "ICON_INVALID", message: "Icon is not bundled", details: nil))
      return
    }
    let app = UIApplication.shared
    guard app.supportsAlternateIcons, !iconChangePending else {
      result(FlutterError(code: "ICON_UNAVAILABLE", message: "Icon change unavailable", details: nil))
      return
    }
    if app.alternateIconName == name {
      result(iconState())
      return
    }
    iconChangePending = true
    app.setAlternateIconName(name) { error in
      DispatchQueue.main.async {
        self.iconChangePending = false
        if let error = error {
          result(FlutterError(code: "ICON_CHANGE_FAILED", message: error.localizedDescription, details: nil))
        } else {
          result(self.iconState())
        }
      }
    }
  }
}

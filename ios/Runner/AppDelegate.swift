import CoreLocation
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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CentinelaCompass") {
      CompassPlugin.register(with: registrar)
    }
  }
}

// Va en este fichero para no tocar el proyecto de Xcode.
/// Brújula: rumbo magnético (0 = norte magnético) hacia el que apunta la
/// parte de arriba del móvil. iOS ya fusiona y calibra los sensores en
/// CLHeading; Dart corrige luego al norte geográfico.
/// No necesita permiso de ubicación (el rumbo magnético no lo pide).
final class CompassPlugin: NSObject, FlutterPlugin, FlutterStreamHandler, CLLocationManagerDelegate {
  private static var instance: CompassPlugin?
  private let manager = CLLocationManager()
  private var sink: FlutterEventSink?

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = CompassPlugin()
    instance = plugin
    let methods = FlutterMethodChannel(name: "centinela/compass", binaryMessenger: registrar.messenger())
    methods.setMethodCallHandler { call, result in
      if call.method == "available" {
        result(CLLocationManager.headingAvailable())
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    let events = FlutterEventChannel(name: "centinela/compass/heading", binaryMessenger: registrar.messenger())
    events.setStreamHandler(plugin)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    manager.delegate = self
    manager.headingFilter = 1
    manager.headingOrientation = .portrait  // la app va en vertical en iPhone
    manager.startUpdatingHeading()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    manager.stopUpdatingHeading()
    sink = nil
    return nil
  }

  func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    // Precisión negativa = lectura no válida: se pide calibrar.
    let accuracy = newHeading.headingAccuracy < 0 ? 180.0 : newHeading.headingAccuracy
    sink?(["h": newHeading.magneticHeading, "a": accuracy])
  }

  /// La app muestra su propio aviso de calibración.
  func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }
}

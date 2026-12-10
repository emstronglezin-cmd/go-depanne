import Flutter
import UIKit

#if canImport(FirebaseCore) && canImport(FirebaseMessaging)
import FirebaseCore
import FirebaseMessaging
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Vrai si `GoogleService-Info.plist` est bien présent dans le bundle.
  /// Le fichier n'est jamais commité : sans lui, l'application démarre
  /// normalement et les notifications push sont simplement inactives.
  private var firebaseConfigured = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    #if canImport(FirebaseCore) && canImport(FirebaseMessaging)
    if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
      if FirebaseApp.app() == nil {
        FirebaseApp.configure()
      }
      firebaseConfigured = FirebaseApp.app() != nil
    }
    if !firebaseConfigured {
      NSLog("[push] GoogleService-Info.plist absent : notifications push inactives.")
    }
    #endif
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  /// Jeton APNs transmis à Firebase Messaging — uniquement si Firebase a démarré,
  /// sinon `Messaging.messaging()` lèverait une exception.
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    #if canImport(FirebaseCore) && canImport(FirebaseMessaging)
    if firebaseConfigured {
      Messaging.messaging().apnsToken = deviceToken
    }
    #endif
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }
}

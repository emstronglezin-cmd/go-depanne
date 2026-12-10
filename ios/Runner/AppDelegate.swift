import Flutter
import UIKit

#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(firebase_messaging)
import firebase_messaging
#endif

/// Point d'entrée iOS.
///
/// Deux contraintes se croisent ici :
///  1. Apple exige qu'un `UNUserNotificationCenter.delegate` soit assigné avant
///     la fin de `application(_:didFinishLaunchingWithOptions:)`. L'application
///     utilise le cycle **UIScene** : les plugins Flutter sont enregistrés après
///     le retour de cette méthode, donc l'appel explicite à
///     `FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()` est
///     obligatoire — c'est ce que documente firebase_messaging 17.1.0
///     (`ios/firebase_messaging/Sources/firebase_messaging/include/FLTFirebaseMessagingPlugin.h`) :
///     « Apps that adopt the UIScene lifecycle should call this from
///     application:didFinishLaunchingWithOptions: before returning ».
///  2. Firebase doit démarrer une seule fois, et l'application doit rester
///     lançable sans `GoogleService-Info.plist` (CI non signée, contributeur
///     sans secrets). Le fichier reste obligatoire pour une archive de
///     production signée : c'est le script `scripts/preflight-production.sh` et
///     le workflow `ios.yml` qui l'imposent, pas le code d'exécution.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Vrai si `GoogleService-Info.plist` était présent **et** si Firebase a
  /// réellement démarré. Sert de garde pour tous les appels Firebase ultérieurs.
  private var firebaseReady = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 1. Delegates de notification, avant tout retour vers `super`.
    //    `firebase_messaging` reste déclaré dans le Podfile, le module est donc
    //    toujours compilé ; le `canImport` protège d'une résolution de module
    //    manquante (ex. build sans pods installés).
    #if canImport(firebase_messaging)
    FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()
    #endif

    // 2. Firebase, une seule fois, et seulement si la configuration existe.
    #if canImport(FirebaseCore)
    let hasConfiguration =
      Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
    if hasConfiguration {
      if FirebaseApp.app() == nil {
        FirebaseApp.configure()
      }
      firebaseReady = FirebaseApp.app() != nil
    } else {
      NSLog("[push] GoogleService-Info.plist absent : notifications push inactives.")
    }
    #endif

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  /// Jeton APNs transmis à Firebase Messaging.
  ///
  /// `Messaging.messaging()` lève une exception si Firebase n'a pas démarré :
  /// d'où la garde. Le cycle UIScene ne change rien ici, APNs reste délivré à
  /// l'`UIApplicationDelegate`.
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    #if canImport(FirebaseCore) && canImport(FirebaseMessaging)
    if firebaseReady {
      Messaging.messaging().apnsToken = deviceToken
    }
    #endif
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  /// Échec d'enregistrement APNs : journalisé, jamais fatal. Un appareil sans
  /// réseau ou sans autorisation doit pouvoir utiliser l'application.
  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    NSLog("[push] enregistrement APNs impossible : %@", error.localizedDescription)
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }
}

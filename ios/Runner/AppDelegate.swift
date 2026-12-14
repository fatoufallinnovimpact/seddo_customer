import Flutter
import UIKit
import Firebase
import FirebaseMessaging
import GoogleMaps
#if canImport(ActivityKit)
import ActivityKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, MessagingDelegate {

  private var activeActivityId: String?
  private var tokenEventSink: FlutterEventSink?
  private var pushToStartEventSink: FlutterEventSink?

  private var liveChannelsConfigured = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {

    // Initialisation Google Maps SDK (priorité au cache dynamique distant, fallback sur clé par défaut)
    let cachedIosKey = UserDefaults.standard.string(forKey: "flutter.seddo_maps_key_ios")
    let activeIosKey = (cachedIosKey != nil && !cachedIosKey!.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      ? cachedIosKey!
      : "AIzaSyAy0NF-94Jy_2pDVX8_X5vtvs3_RPH40wk"
    GMSServices.provideAPIKey(activeIosKey)

    // Initialisation sécurisée de Firebase avec GoogleService-Info.plist
    if FirebaseApp.app() == nil,
       let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
       let _ = NSDictionary(contentsOfFile: path) {
      FirebaseApp.configure()
    }

    // Configuration des notifications push et délégués (uniquement si Firebase est configuré)
    if FirebaseApp.app() != nil {
      Messaging.messaging().delegate = self
    }
    UNUserNotificationCenter.current().delegate = self
    application.registerForRemoteNotifications()

    GeneratedPluginRegistrant.register(with: self)

    // Configuration robuste des canaux Live Activities pour Flutter
    // 1. Enregistrement prioritaire via registrar de plugin Flutter
    if let registrar = self.registrar(forPlugin: "SeddoLiveUpdatePlugin") {
      setupLiveActivityChannels(messenger: registrar.messenger())
    }

    let didFinish = super.application(application, didFinishLaunchingWithOptions: launchOptions)

    // 2. Fallback de sécurité après super.application (quand window est instanciée)
    if !liveChannelsConfigured {
      if let controller = window?.rootViewController as? FlutterViewController {
        setupLiveActivityChannels(messenger: controller.binaryMessenger)
      }
    }

    return didFinish
  }

  // MARK: - Flutter Method & Event Channels
  func ensureLiveChannelsConfigured(messenger: FlutterBinaryMessenger) {
    setupLiveActivityChannels(messenger: messenger, force: true)
  }

  private func setupLiveActivityChannels(messenger: FlutterBinaryMessenger, force: Bool = false) {
    if liveChannelsConfigured && !force { return }
    liveChannelsConfigured = true
    print("[ActivityKit] 🚀 Enregistrement des canaux Live Activities (sn.innov.seddo/live_updates) réussi !")

    let methodChannel = FlutterMethodChannel(
      name: "sn.innov.seddo/live_updates",
      binaryMessenger: messenger
    )

    methodChannel.setMethodCallHandler { [weak self] (call, result) in
      self?.handleLiveUpdateMethodCall(call: call, result: result)
    }

    let tokenChannel = FlutterEventChannel(
      name: "sn.innov.seddo/live_updates_tokens",
      binaryMessenger: messenger
    )
    tokenChannel.setStreamHandler(TokenStreamHandler { [weak self] sink in
      self?.tokenEventSink = sink
    })

    let pushToStartChannel = FlutterEventChannel(
      name: "sn.innov.seddo/live_updates_push_to_start",
      binaryMessenger: messenger
    )
    pushToStartChannel.setStreamHandler(TokenStreamHandler { [weak self] sink in
      self?.pushToStartEventSink = sink
      self?.listenToPushToStartTokens()
    })

    let mapsChannel = FlutterMethodChannel(
      name: "sn.innov.seddo/maps_config",
      binaryMessenger: messenger
    )
    mapsChannel.setMethodCallHandler { (call, result) in
      if call.method == "setMapsApiKey",
         let args = call.arguments as? [String: Any],
         let key = args["apiKey"] as? String,
         !key.isEmpty {
        UserDefaults.standard.set(key, forKey: "flutter.seddo_maps_key_ios")
        GMSServices.provideAPIKey(key)
        print("[MapsConfig] 🗺️ Clé iOS Google Maps synchronisée: \(key.prefix(8))...")
        result(true)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func handleLiveUpdateMethodCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    #if canImport(ActivityKit)
    if #available(iOS 16.1, *) {
      switch call.method {
      case "isSupported":
        let supported = ActivityAuthorizationInfo().areActivitiesEnabled
        print("[ActivityKit] 📱 isSupported appelé -> \(supported)")
        result(true)

      case "areActivitiesEnabled":
        let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
        print("[ActivityKit] 📱 areActivitiesEnabled appelé -> \(enabled)")
        result(enabled)

      case "startLiveUpdate":
        guard let args = call.arguments as? [String: Any] else {
          result(FlutterError(code: "INVALID_ARGS", message: "Arguments attendus", details: nil))
          return
        }
        print("[ActivityKit] 🚀 startLiveUpdate reçu avec args: \(args)")
        startLiveActivity(args: args, result: result)

      case "updateLiveUpdate":
        guard let args = call.arguments as? [String: Any] else {
          result(FlutterError(code: "INVALID_ARGS", message: "Arguments attendus", details: nil))
          return
        }
        updateLiveActivity(args: args, result: result)

      case "endLiveUpdate":
        guard let args = call.arguments as? [String: Any] else {
          endAllLiveActivities()
          result(nil)
          return
        }
        endLiveActivity(args: args, result: result)

      default:
        result(FlutterMethodNotImplemented)
      }
      return
    }
    #endif

    // Fallback pour iOS < 16.1
    if call.method == "isSupported" || call.method == "areActivitiesEnabled" {
      result(false)
    } else {
      result(nil)
    }
  }

  #if canImport(ActivityKit)
  @available(iOS 16.1, *)
  private func startLiveActivity(args: [String: Any], result: @escaping FlutterResult) {
    let rideId = args["rideId"] as? String ?? UUID().uuidString
    let driverName = args["driverName"] as? String ?? "Chauffeur"
    let carModel = args["carModel"] as? String ?? "Véhicule Seddo"
    let carColor = args["carColor"] as? String ?? "Gris"
    let licensePlate = args["licensePlate"] as? String ?? ""
    let departureText = args["departureText"] as? String ?? ""
    let destinationText = args["destinationText"] as? String ?? ""

    let status = args["phase"] as? String ?? "driverAssigned"
    let statusLabel = args["statusLabel"] as? String ?? "Chauffeur assigné"
    let etaMinutes = args["etaMinutes"] as? Int ?? 5
    let progress = (args["progress"] as? NSNumber)?.doubleValue ?? (args["progress"] as? Double) ?? 0.0
    let timestamp = args["updatedAtTimestamp"] as? Int ?? Int(Date().timeIntervalSince1970 * 1000)

    let attributes = RideActivityAttributes(
      rideId: rideId,
      driverName: driverName,
      carModel: carModel,
      carColor: carColor,
      licensePlate: licensePlate,
      departureText: departureText,
      destinationText: destinationText
    )

    let initialContentState = RideActivityAttributes.ContentState(
      status: status,
      statusLabel: statusLabel,
      etaMinutes: etaMinutes,
      progress: progress,
      updatedAtTimestamp: timestamp,
      driverName: driverName,
      carModel: carModel,
      carColor: carColor,
      licensePlate: licensePlate
    )

    // Si une Live Activity active existe déjà, on la met à jour directement
    let activeActivities = Activity<RideActivityAttributes>.activities.filter { $0.activityState == .active }
    if let existing = activeActivities.first(where: { $0.attributes.rideId == rideId }) ?? activeActivities.first {
      self.activeActivityId = existing.id
      print("[ActivityKit] 🔄 Live Activity déjà active (\(existing.id)), mise à jour directe !")
      Task {
        if #available(iOS 16.2, *) {
          let content = ActivityContent(state: initialContentState, staleDate: nil)
          await existing.update(content)
        } else {
          await existing.update(using: initialContentState)
        }
      }
      result(existing.id)
      return
    }

    do {
      var activity: Activity<RideActivityAttributes>

      if #available(iOS 16.2, *) {
        let content = ActivityContent(state: initialContentState, staleDate: nil)
        do {
          activity = try Activity<RideActivityAttributes>.request(
            attributes: attributes,
            content: content,
            pushType: .token
          )
        } catch {
          print("[ActivityKit] Note: pushType: .token non disponible (\(error.localizedDescription)), bascule en mode local")
          activity = try Activity<RideActivityAttributes>.request(
            attributes: attributes,
            content: content,
            pushType: nil
          )
        }
      } else {
        do {
          activity = try Activity<RideActivityAttributes>.request(
            attributes: attributes,
            contentState: initialContentState,
            pushType: .token
          )
        } catch {
          print("[ActivityKit] Note: pushType: .token non disponible (\(error.localizedDescription)), bascule en mode local")
          activity = try Activity<RideActivityAttributes>.request(
            attributes: attributes,
            contentState: initialContentState,
            pushType: nil
          )
        }
      }

      self.activeActivityId = activity.id
      print("[ActivityKit] ✅ Live Activity démarrée avec succès ! ID: \(activity.id)")

      // Écoute des mises à jour du jeton push APNs de cette activité (si disponible)
      Task {
        for await pushToken in activity.pushTokenUpdates {
          let tokenHex = pushToken.map { String(format: "%02x", $0) }.joined()
          print("[ActivityKit] 🔑 Jeton push de la Live Activity reçu: \(tokenHex)")
          DispatchQueue.main.async {
            self.tokenEventSink?(tokenHex)
          }
        }
      }

      result(activity.id)
    } catch {
      print("[ActivityKit] ❌ ERREUR au démarrage de la Live Activity: \(error.localizedDescription)")
      result(FlutterError(code: "ACTIVITY_START_ERROR", message: error.localizedDescription, details: nil))
    }
  }

  @available(iOS 16.1, *)
  private func updateLiveActivity(args: [String: Any], result: @escaping FlutterResult) {
    let activeActivities = Activity<RideActivityAttributes>.activities.filter { $0.activityState == .active }
    if activeActivities.isEmpty {
      print("[ActivityKit] ⚠️ Aucune activité active trouvée lors de la mise à jour, auto-démarrage de la Live Activity...")
      startLiveActivity(args: args, result: result)
      return
    }

    let status = args["phase"] as? String ?? "inProgress"
    let statusLabel = args["statusLabel"] as? String ?? ""
    let etaMinutes = args["etaMinutes"] as? Int ?? 0
    let progress = (args["progress"] as? NSNumber)?.doubleValue ?? (args["progress"] as? Double) ?? 0.0
    let timestamp = args["updatedAtTimestamp"] as? Int ?? Int(Date().timeIntervalSince1970 * 1000)
    let driverName = args["driverName"] as? String
    let carModel = args["carModel"] as? String
    let carColor = args["carColor"] as? String
    let licensePlate = args["licensePlate"] as? String

    let updatedContentState = RideActivityAttributes.ContentState(
      status: status,
      statusLabel: statusLabel,
      etaMinutes: etaMinutes,
      progress: progress,
      updatedAtTimestamp: timestamp,
      driverName: driverName,
      carModel: carModel,
      carColor: carColor,
      licensePlate: licensePlate
    )

    Task {
      for activity in activeActivities {
        if #available(iOS 16.2, *) {
          let content = ActivityContent(state: updatedContentState, staleDate: nil)
          await activity.update(content)
        } else {
          await activity.update(using: updatedContentState)
        }
      }
      DispatchQueue.main.async {
        result(nil)
      }
    }
  }

  @available(iOS 16.1, *)
  private func endLiveActivity(args: [String: Any], result: @escaping FlutterResult) {
    Task {
      for activity in Activity<RideActivityAttributes>.activities {
        if #available(iOS 16.2, *) {
          await activity.end(nil, dismissalPolicy: .immediate)
        } else {
          await activity.end(dismissalPolicy: .immediate)
        }
      }
      DispatchQueue.main.async {
        result(nil)
      }
    }
  }

  @available(iOS 16.1, *)
  private func endAllLiveActivities() {
    Task {
      for activity in Activity<RideActivityAttributes>.activities {
        if #available(iOS 16.2, *) {
          await activity.end(nil, dismissalPolicy: .immediate)
        } else {
          await activity.end(dismissalPolicy: .immediate)
        }
      }
    }
  }

  private func listenToPushToStartTokens() {
    if #available(iOS 17.2, *) {
      Task {
        for await tokenData in Activity<RideActivityAttributes>.pushToStartTokenUpdates {
          let tokenHex = tokenData.map { String(format: "%02x", $0) }.joined()
          print("[ActivityKit] 🔑 Jeton Push-to-Start (iOS 17.2+) reçu: \(tokenHex)")
          DispatchQueue.main.async {
            self.pushToStartEventSink?(tokenHex)
          }
        }
      }
    }
  }
  #endif

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    print("[APNs] Token APNs reçu et transmis à Firebase")
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    print("[APNs] ERREUR: \(error.localizedDescription)")
  }

  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    print("[FCM] Token FCM reçu: \(fcmToken ?? "nil")")
  }
}

// MARK: - FlutterStreamHandler Helper
class TokenStreamHandler: NSObject, FlutterStreamHandler {
  private let onListenBlock: (FlutterEventSink?) -> Void

  init(onListen: @escaping (FlutterEventSink?) -> Void) {
    self.onListenBlock = onListen
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    onListenBlock(events)
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    onListenBlock(nil)
    return nil
  }
}

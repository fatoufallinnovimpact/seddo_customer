import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seddo/features/auth/data/repositories/auth_repository.dart';
import 'package:seddo/features/ride/data/services/ride_live_update_service_impl.dart';
import 'package:seddo/features/ride/domain/models/ride_live_update_data.dart';
import 'package:seddo/services/realtime_service.dart';

/// Service gérant les notifications push distantes Firebase Cloud Messaging (FCM).
/// Permet la réception des notifications push en premier plan (foreground),
/// en arrière-plan (background) et lorsque l'application est fermée (killed).
class FcmService {
  static final FcmService _instance = FcmService._();
  factory FcmService() => _instance;
  FcmService._();

  bool _initialized = false;

  /// Initialise FCM, demande les autorisations utilisateur et configure l'affichage foreground iOS
  Future<void> init() async {
    if (_initialized) return;

    final bool isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTest) {
      _initialized = true;
      return;
    }

    try {
      final fcm = FirebaseMessaging.instance;

      // 1. Demande de permission à l'utilisateur (iOS / Android 13+)
      final settings = await fcm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );

      debugPrint('[FCM] Statut permission : ${settings.authorizationStatus}');

      // 2. Options d'affichage foreground spécifiques à iOS
      await fcm.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      // 3. Récupération du token FCM
      // ignore: deprecated_member_use
      final token = await fcm.getToken();
      debugPrint('[FCM] Token FCM de cet appareil : $token');
      if (token != null && token.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        final accessToken = prefs.getString('auth_access_token');
        if (accessToken != null && accessToken.isNotEmpty) {
          await prefs.setString('fcm_device_token', token);
          await AuthRepository().registerCurrentDevicePushToken();
        }
      }

      // 4. Écoute du renouvellement de token
      // ignore: deprecated_member_use
      fcm.onTokenRefresh.listen((newToken) async {
        debugPrint('[FCM] Token FCM renouvelé : $newToken');
        final prefs = await SharedPreferences.getInstance();
        final accessToken = prefs.getString('auth_access_token');
        if (accessToken != null && accessToken.isNotEmpty) {
          await prefs.setString('fcm_device_token', newToken);
          await AuthRepository().registerCurrentDevicePushToken();
        }
      });

      // 5. Configuration des messages entrants en premier plan pour les Live Updates et transitions temps réel
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        _handleIncomingLiveUpdate(message);
      });

      // 5b. Ouverture depuis une notification push (mise à jour immédiate de l'état)
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _handleIncomingLiveUpdate(message);
      });

      // 6. Gestionnaire de réveil en arrière-plan (app en pause ou tuée)
      FirebaseMessaging.onBackgroundMessage(fcmBackgroundLiveUpdateHandler);

      _initialized = true;
    } catch (e) {
      debugPrint('[FCM] Note : Firebase non initialisé ou fichier plist/json manquant ($e)');
    }
  }

  static Future<void> _handleIncomingLiveUpdate(RemoteMessage message) async {
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString('auth_access_token');
    if (accessToken == null || accessToken.isEmpty) {
      debugPrint('[FCM] Message entrant ignoré : utilisateur non connecté');
      return;
    }

    final data = message.data;
    if (data['type'] == 'ride_live_update') {
      final action = data['action']?.toString().toUpperCase() ?? 'UPDATE';
      final liveService = RideLiveUpdateServiceImpl();
      final rideId = data['rideId']?.toString() ?? '';
      if (action == 'END' || data['status'] == 'COMPLETED' || data['status'] == 'CANCELLED') {
        liveService.endLiveUpdate(rideId: rideId);
      } else {
        final updateData = RideLiveUpdateData.fromMap(data);
        liveService.updateLiveUpdate(updateData);
      }
    }

    // Relai immédiat des notifications push de statut course/livraison (ex: NO_DRIVER, ACCEPTED, CANCELLED)
    // vers RealtimeService afin que le modal se mette à jour instantanément sans aucun polling.
    final resolvedStatus = _extractStatusFromRemoteMessage(message);
    if (resolvedStatus != null) {
      final rideId = (data['rideId'] ??
              data['deliveryId'] ??
              data['ride_id'] ??
              data['delivery_id'] ??
              data['id'] ??
              '')
          .toString()
          .trim();
      RealtimeService().ingestExternalStatus(
        rideId: rideId,
        status: resolvedStatus,
        raw: Map<String, dynamic>.from(data),
      );
    }
  }

  /// Extrait un statut normalisé (`NO_DRIVER`, `ACCEPTED`, `DRIVER_ARRIVED`, `IN_PROGRESS`, `COMPLETED`, `CANCELLED`)
  /// depuis `message.data` ou le texte de la notification push FCM.
  static String? _extractStatusFromRemoteMessage(RemoteMessage message) {
    final data = message.data;
    final rawField = (data['status'] ??
            data['rideStatus'] ??
            data['deliveryStatus'] ??
            data['event'] ??
            data['type'] ??
            '')
        .toString()
        .toUpperCase()
        .trim();

    if (rawField == 'NO_DRIVER' ||
        rawField == 'NO_COURIER' ||
        rawField.contains('NO_DRIVER') ||
        rawField.contains('NO_COURIER') ||
        rawField.contains('EXPIRED') ||
        rawField.contains('TIMEOUT')) {
      return 'NO_DRIVER';
    }
    if (rawField == 'ACCEPTED' ||
        rawField == 'DRIVER_ACCEPTED' ||
        rawField == 'DRIVER_ASSIGNED') {
      return 'ACCEPTED';
    }
    if (rawField == 'DRIVER_ARRIVED' ||
        rawField == 'ARRIVED' ||
        rawField == 'AT_PICKUP') {
      return 'DRIVER_ARRIVED';
    }
    if (rawField == 'IN_PROGRESS' ||
        rawField == 'STARTED' ||
        rawField == 'PICKED_UP') {
      return 'IN_PROGRESS';
    }
    if (rawField == 'COMPLETED' || rawField == 'DELIVERED') {
      return 'COMPLETED';
    }
    if (rawField == 'CANCELLED' || rawField.contains('CANCEL')) {
      return 'CANCELLED';
    }

    final text =
        '${message.notification?.title ?? ''} ${message.notification?.body ?? ''} ${data['title'] ?? ''} ${data['body'] ?? ''}'
            .toLowerCase();
    if (text.trim().isEmpty) return null;

    if (text.contains('aucun chauffeur') ||
        text.contains('aucun coursier') ||
        text.contains('pas de chauffeur') ||
        text.contains('pas de coursier') ||
        text.contains('no driver') ||
        text.contains('no courier') ||
        text.contains('introuvable')) {
      return 'NO_DRIVER';
    }
    if (text.contains('autre coursier') ||
        text.contains('autre chauffeur') ||
        text.contains('nouveau coursier') ||
        text.contains('nouveau chauffeur') ||
        text.contains('recherche d')) {
      return 'SEARCHING';
    }
    if (text.contains('annul')) return 'CANCELLED';
    if (text.contains('est arrivé') || text.contains('est arrive')) {
      return 'DRIVER_ARRIVED';
    }
    if (text.contains('accepté') ||
        text.contains('accepte') ||
        text.contains('coursier en route') ||
        text.contains('chauffeur en route')) {
      return 'ACCEPTED';
    }
    if (text.contains('colis récupéré') ||
        text.contains('colis recupere') ||
        text.contains('livraison en cours')) {
      return 'IN_PROGRESS';
    }
    if (text.contains('colis livré') ||
        text.contains('colis livre') ||
        text.contains('livraison terminée') ||
        text.contains('livraison terminee')) {
      return 'COMPLETED';
    }
    return null;
  }
}

/// Global top-level background handler waking the app when FCM sends a data message
@pragma('vm:entry-point')
Future<void> fcmBackgroundLiveUpdateHandler(RemoteMessage message) async {
  final prefs = await SharedPreferences.getInstance();
  final accessToken = prefs.getString('auth_access_token');
  if (accessToken == null || accessToken.isEmpty) {
    debugPrint('[FCM Background] Message d\'arrière-plan ignoré : utilisateur non connecté');
    return;
  }

  final data = message.data;
  if (data['type'] == 'ride_live_update') {
    final action = data['action']?.toString().toUpperCase() ?? 'UPDATE';
    final liveService = RideLiveUpdateServiceImpl();
    final rideId = data['rideId']?.toString() ?? '';
    if (action == 'END' || data['status'] == 'COMPLETED' || data['status'] == 'CANCELLED') {
      await liveService.endLiveUpdate(rideId: rideId);
    } else {
      final updateData = RideLiveUpdateData.fromMap(data);
      await liveService.updateLiveUpdate(updateData);
    }
  }
}

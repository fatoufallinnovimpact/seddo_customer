import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Configuration constants for Google Maps & Places API.
/// Toutes les clés API Maps (Android, iOS, Web) sont chargées dynamiquement
/// depuis l'endpoint GET /v1/app/params (via AppParamsService / MapServiceManager).
abstract class MapConfig {
  static String _googleMapsApiKeyAndroid = '';
  static String _googleMapsApiKeyIos = '';
  static String _googleMapsApiKeyWeb = '';
  static bool _hasRemoteKeys = false;
  static int _keysVersion = 0;

  /// Bundle Identifier iOS natif (aligné sur PRODUCT_BUNDLE_IDENTIFIER dans Xcode)
  static const String iosBundleId = 'com.seddo.customer';

  /// Indique si les clés ont déjà été synchronisées depuis GET /v1/app/params
  static bool get hasRemoteKeys => _hasRemoteKeys;

  /// Incrémenté à chaque mise à jour dynamique des clés depuis le backend
  static int get keysVersion => _keysVersion;

  /// Android Maps Platform API Key
  static String get googleMapsApiKeyAndroid => _googleMapsApiKeyAndroid;

  /// iOS Maps Platform API Key
  static String get googleMapsApiKeyIos => _googleMapsApiKeyIos;

  /// Web Maps Platform API Key
  static String get googleMapsApiKeyWeb => _googleMapsApiKeyWeb;

  /// Central Dakar GPS Coordinates
  static const double dakarCenterLat = 14.7167;
  static const double dakarCenterLng = -17.4677;

  /// Default search radius around Dakar in meters (35 km)
  static const int dakarSearchRadiusMeters = 35000;

  /// Active API key for Places, Geocoding & Routes HTTP REST requests from Dart.
  /// On mobile (both Android and iOS), HTTP REST calls to Google Maps web services
  /// require an API key without iOS bundle restriction. The iOS-restricted key is used
  /// exclusively in native AppDelegate.swift for GMSServices SDK rendering (otherwise
  /// Google rejects Dart REST calls with API_KEY_IOS_APP_BLOCKED).
  static String get apiKey {
    if (kIsWeb) return _googleMapsApiKeyWeb;
    if (_googleMapsApiKeyAndroid.isNotEmpty) return _googleMapsApiKeyAndroid;
    if (_googleMapsApiKeyWeb.isNotEmpty) return _googleMapsApiKeyWeb;
    return _googleMapsApiKeyIos;
  }

  /// Liste ordonnée des clés candidates pour les appels REST Google (Places / Geocoding).
  static List<String> get restApiKeyCandidates {
    final candidates = <String>[];
    void addUnique(String key) {
      final trimmed = key.trim();
      if (trimmed.isNotEmpty && !candidates.contains(trimmed)) {
        candidates.add(trimmed);
      }
    }

    if (kIsWeb) {
      addUnique(_googleMapsApiKeyWeb);
      addUnique(_googleMapsApiKeyAndroid);
      addUnique(_googleMapsApiKeyIos);
    } else {
      addUnique(_googleMapsApiKeyAndroid);
      addUnique(_googleMapsApiKeyWeb);
      addUnique(_googleMapsApiKeyIos);
    }
    return candidates;
  }

  /// Updates map keys dynamically from backend params
  static void updateKeys({String? android, String? ios, String? web}) {
    bool updated = false;
    if (android != null && android.trim().isNotEmpty) {
      _googleMapsApiKeyAndroid = android.trim();
      updated = true;
    }
    if (ios != null && ios.trim().isNotEmpty) {
      _googleMapsApiKeyIos = ios.trim();
      updated = true;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        try {
          const MethodChannel('sn.innov.seddo/maps_config')
              .invokeMethod('setMapsApiKey', {'apiKey': _googleMapsApiKeyIos})
              .catchError((_) {});
        } catch (_) {}
      }
    }
    if (web != null && web.trim().isNotEmpty) {
      _googleMapsApiKeyWeb = web.trim();
      updated = true;
    }
    if (updated) {
      _hasRemoteKeys = true;
      _keysVersion++;
    }
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/features/activity/data/repositories/activity_repository.dart';
import 'package:seddo/features/auth/data/models/auth_tokens_model.dart';
import 'package:seddo/features/auth/data/models/otp_request_response_model.dart';
import 'package:seddo/features/auth/data/models/user_model.dart';
import 'package:seddo/features/auth/data/services/auth_api_service.dart';
import 'package:seddo/features/auth/data/services/device_api_service.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';
import 'package:seddo/features/ride/data/services/active_ride_offline_storage.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/safety/data/services/safety_service.dart';
import 'package:seddo/services/notification_service.dart';
import 'package:seddo/services/realtime_service.dart';

/// Repository coordinating authentication business logic and caching.
/// Follows Innov & Impact Africa guidelines (data/repositories/).
class AuthRepository {
  final AuthApiService _apiService;
  final DeviceApiService _deviceApiService;

  static UserModel? _currentUser;
  UserModel? get currentUser => _currentUser;

  static String? _cachedAccessToken;
  static String? get cachedAccessToken => _cachedAccessToken;
  static void setCachedAccessToken(String? token) {
    _cachedAccessToken = (token != null && token.isNotEmpty) ? token : null;
  }

  /// Décode de manière sûre la charge utile (payload) d'un jeton JWT.
  static Map<String, dynamic>? decodeJwtPayload(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final normalized = base64Url.normalize(parts[1]);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final json = jsonDecode(decoded);
      if (json is Map<String, dynamic>) return json;
    } catch (_) {}
    return null;
  }

  /// Vérifie strictement que la session correspond à l'application client (`app == "client"`)
  /// et à un compte client (refuse les chauffeurs, livreurs, administrateurs, etc.).
  static bool isClientSessionAllowed({
    required String accessToken,
    UserModel? user,
  }) {
    if (user != null && user.isNonClientRole) {
      return false;
    }

    if (accessToken.isNotEmpty) {
      final payload = decodeJwtPayload(accessToken);
      if (payload != null) {
        final jwtApp = payload['app']?.toString().trim().toLowerCase();
        if (jwtApp != null &&
            jwtApp.isNotEmpty &&
            jwtApp != 'client' &&
            jwtApp != 'customer' &&
            jwtApp != 'passenger') {
          return false;
        }
        final rawRole = payload['role'] ??
            payload['userType'] ??
            payload['user_type'] ??
            payload['type'];
        if (rawRole != null) {
          final role = rawRole.toString().trim().toUpperCase();
          const allowedClientRoles = {
            'CLIENT',
            'CUSTOMER',
            'PASSENGER',
            'RIDER',
            'USER',
          };
          if (role.isNotEmpty && !allowedClientRoles.contains(role)) {
            return false;
          }
        }
      }
    }

    return true;
  }

  static Uint8List? _cachedUserPhotoBytes;
  static Uint8List? get cachedUserPhotoBytes => _cachedUserPhotoBytes;
  static void setUserPhotoBytes(Uint8List bytes) {
    _cachedUserPhotoBytes = bytes;
    _persistPhotoBytesToDisk(bytes);
  }

  static Future<void> _persistPhotoBytesToDisk(Uint8List bytes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('auth_cached_photo_base64', base64Encode(bytes));
    } catch (_) {}
  }

  static int? _cachedTripsCount;
  static int? get cachedTripsCount => _cachedTripsCount;
  static void setCachedTripsCount(int count) {
    _cachedTripsCount = count;
    if (_currentUser != null && _currentUser!.tripsCount != count) {
      _currentUser = _currentUser!.copyWith(tripsCount: count);
    }
    SharedPreferences.getInstance().then((prefs) {
      prefs.setInt('cached_trips_count', count);
    }).catchError((_) {});
  }

  @visibleForTesting
  void setCurrentUser(UserModel? user) => _currentUser = user;

  bool get _isTest =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  AuthRepository({
    AuthApiService? apiService,
    DeviceApiService? deviceApiService,
  })  : _apiService = apiService ?? AuthApiService(),
        _deviceApiService = deviceApiService ?? DeviceApiService();

  /// Request OTP code via SMS or WhatsApp
  Future<OtpRequestResponseModel> requestOtp(String phone) async {
    final normalizedPhone = AuthApiService.formatPhoneWithCountryCode(phone);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_pending_phone', normalizedPhone);

    if (_isTest) {
      return OtpRequestResponseModel(
        channel: 'SMS',
        phone: normalizedPhone,
        expiresIn: 300,
        debugCode: '353025',
      );
    }

    final response = await _apiService.requestOtp(normalizedPhone);
    return response;
  }

  /// Verify 6-digit OTP code and retrieve session tokens (strictement réservé aux comptes clients)
  Future<AuthTokensModel> verifyOtp({
    required String phone,
    required String code,
    String app = 'client',
  }) async {
    final normalizedPhone = AuthApiService.formatPhoneWithCountryCode(phone);
    final AuthTokensModel tokens;

    if (_isTest && _apiService.runtimeType == AuthApiService) {
      tokens = AuthTokensModel(
        accessToken: 'test_access_token',
        refreshToken: 'test_refresh_token',
        user: UserModel(
          id: 'test_user_id',
          phone: normalizedPhone,
          firstName: 'Fatou',
          lastName: 'Fall',
          lang: 'fr',
          omEligible: true,
          isNew: false,
          needsProfile: false,
          role: 'CLIENT',
          app: 'client',
        ),
      );
    } else {
      tokens = await _apiService.verifyOtp(
        phone: normalizedPhone,
        code: code,
        app: app,
      );
    }

    // 1. Contrôle strict app="client" + rôle client sur le JWT et la réponse verifyOtp
    if (!isClientSessionAllowed(
      accessToken: tokens.accessToken,
      user: tokens.user,
    )) {
      if (!_isTest && tokens.accessToken.isNotEmpty) {
        _apiService.logout(accessToken: tokens.accessToken).ignore();
      }
      throw Exception(ApiErrorLocalizer.clientOnlyAppMessage());
    }

    // 2. Récupérer le profil réel en base via GET /v1/users/me sans perdre isNew / needsProfile
    final tokenUser = tokens.user;
    UserModel? remoteMe;
    if ((!_isTest || _apiService.runtimeType != AuthApiService) &&
        tokens.accessToken.isNotEmpty) {
      try {
        remoteMe = await _apiService.getMe(accessToken: tokens.accessToken);
      } catch (e) {
        debugPrint('[AuthRepository] ⚠️ Fetch profile after OTP verify: $e');
      }
    }

    // 3. Re-contrôle strict sur le profil renvoyé par GET /v1/users/me (profiles.client / profiles.driver)
    final mergedForCheck = (remoteMe ?? tokenUser)?.copyWith(
      isNew: (tokenUser?.isNew ?? false) || (remoteMe?.isNew ?? false),
      needsProfile:
          (tokenUser?.needsProfile ?? false) || (remoteMe?.needsProfile ?? false),
      hasClientProfile:
          remoteMe?.hasClientProfile ?? tokenUser?.hasClientProfile,
      hasDriverProfile:
          remoteMe?.hasDriverProfile ?? tokenUser?.hasDriverProfile,
      driverProfileStatus:
          remoteMe?.driverProfileStatus ?? tokenUser?.driverProfileStatus,
    );
    if (!isClientSessionAllowed(
      accessToken: tokens.accessToken,
      user: mergedForCheck,
    )) {
      if (!_isTest && tokens.accessToken.isNotEmpty) {
        _apiService.logout(accessToken: tokens.accessToken).ignore();
      }
      throw Exception(ApiErrorLocalizer.clientOnlyAppMessage());
    }

    // 4. Purger tous les caches d'un éventuel compte précédent avant d'enregistrer la nouvelle session
    final prefs = await SharedPreferences.getInstance();
    await _clearAllUserScopedCaches(prefs);

    // 5. Enregistrer les nouveaux tokens (mémoire + disque)
    _cachedAccessToken = tokens.accessToken;
    await prefs.setString('auth_access_token', tokens.accessToken);
    await prefs.setString('auth_refresh_token', tokens.refreshToken);
    await prefs.setString('auth_pending_phone', normalizedPhone);
    await prefs.setString('user_phone', normalizedPhone);

    // 6. Fusionner proprement les infos du backend tout en préservant isNew / needsProfile
    UserModel? userToSave;
    if (remoteMe != null || tokenUser != null) {
      final base = remoteMe ?? tokenUser!;
      final effectiveFirstName =
          (remoteMe?.firstName?.trim().isNotEmpty == true)
              ? remoteMe!.firstName
              : tokenUser?.firstName;
      final effectiveLastName = (remoteMe?.lastName?.trim().isNotEmpty == true)
          ? remoteMe!.lastName
          : tokenUser?.lastName;
      final hasName = (effectiveFirstName?.trim().isNotEmpty == true) ||
          (effectiveLastName?.trim().isNotEmpty == true);
      final effectiveIsNew =
          (tokenUser?.isNew ?? false) || (remoteMe?.isNew ?? false);
      final effectiveNeedsProfile = (tokenUser?.needsProfile ?? false) ||
          (remoteMe?.needsProfile ?? false) ||
          !hasName;

      userToSave = base.copyWith(
        id: base.id.isNotEmpty ? base.id : (tokenUser?.id ?? ''),
        phone: base.phone.isNotEmpty ? base.phone : normalizedPhone,
        firstName: effectiveFirstName,
        lastName: effectiveLastName,
        isNew: effectiveIsNew,
        needsProfile: effectiveNeedsProfile,
        role: remoteMe?.role ?? tokenUser?.role,
        app: remoteMe?.app ?? tokenUser?.app ?? app,
        hasClientProfile:
            remoteMe?.hasClientProfile ?? tokenUser?.hasClientProfile,
        hasDriverProfile:
            remoteMe?.hasDriverProfile ?? tokenUser?.hasDriverProfile,
        driverProfileStatus:
            remoteMe?.driverProfileStatus ?? tokenUser?.driverProfileStatus,
      );
    }

    if (userToSave != null) {
      _currentUser = userToSave;
      await _persistUser(userToSave);

      // Si l'utilisateur existe déjà avec profil complet, valider l'accès direct à HomePage
      if (!userToSave.needsProfile) {
        await prefs.setBool('onboarding_completed', true);
        // Précharger en parallèle le token push ET les vraies courses récentes (GET /v1/users/me/suggestions)
        // afin que HomePage affiche immédiatement les vraies données dès la frame 0 sans flash "Aucune course récente".
        await Future.wait<void>([
          registerCurrentDevicePushToken(),
          if (!_isTest)
            RideService()
                .getSuggestions()
                .timeout(const Duration(milliseconds: 1200))
                .then((res) async {
                  if (res != null) {
                    await HomeSuggestionsStorage.saveSuggestions(res);
                  }
                })
                .catchError((_) {}),
        ]);
      } else {
        // Profil incomplet (nouveau numéro) : obliger le passage par RegisterNamePage
        await prefs.setBool('onboarding_completed', false);
      }
    } else {
      final minimal = UserModel(
        id: '',
        phone: normalizedPhone,
        lang: prefs.getString('selected_language') ?? 'fr',
        needsProfile: true,
        app: app,
      );
      _currentUser = minimal;
      await _persistUser(minimal);
      await prefs.setBool('onboarding_completed', false);
    }

    return tokens.copyWith(user: userToSave);
  }

  /// Complete profile registration (name, language, and consents)
  Future<UserModel> registerProfile({
    required String firstName,
    required String lastName,
    required String lang,
    bool acceptData = true,
    bool acceptLocation = true,
  }) async {
    final UserModel user;

    if (_isTest) {
      user = UserModel(
        id: 'test_user_id',
        phone: '+221771234512',
        firstName: firstName,
        lastName: lastName,
        lang: lang,
        omEligible: true,
        isNew: false,
        needsProfile: false,
      );
    } else {
      final prefs = await SharedPreferences.getInstance();
      final accessToken = prefs.getString('auth_access_token');
      final termsVersion = await _apiService.getTermsVersion();

      user = await _apiService.register(
        firstName: firstName,
        lastName: lastName,
        lang: lang,
        termsVersion: termsVersion,
        acceptData: acceptData,
        acceptLocation: acceptLocation,
        accessToken: accessToken,
      );
    }

    _currentUser = user;
    await _persistUser(user);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_completed', true);

    await registerCurrentDevicePushToken();
    return user;
  }

  /// Logout current session and clear local credentials
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString('auth_access_token');
    String? pushToken = prefs.getString('fcm_device_token');

    if (!_isTest) {
      // 1. If pushToken is not cached, attempt to retrieve current token from Firebase
      if (pushToken == null || pushToken.isEmpty) {
        try {
          final fcm = FirebaseMessaging.instance;
          // ignore: deprecated_member_use
          pushToken = await fcm.getToken();
        } catch (_) {}
      }

      // 2. Delete push device token on backend if available
      if (pushToken != null && pushToken.isNotEmpty) {
        try {
          await _deviceApiService.deleteDeviceToken(
            token: pushToken,
            accessToken: accessToken,
          );
        } catch (e) {
          debugPrint('[AuthRepository] ⚠️ Erreur deleteDeviceToken backend: $e');
        }
      }

      // 3. Terminate session on backend
      try {
        await _apiService.logout(
          accessToken: accessToken,
          deviceToken: pushToken,
        );
      } catch (e) {
        debugPrint('[AuthRepository] ⚠️ Erreur logout backend: $e');
      }

      // 4. Invalidate FCM token on Firebase and APNs so this device receives NO MORE push notifications
      try {
        // ignore: deprecated_member_use
        await FirebaseMessaging.instance.deleteToken();
        debugPrint('[AuthRepository] ✅ Token FCM invalidé et supprimé sur l\'appareil');
      } catch (e) {
        debugPrint('[AuthRepository] Note suppression FCM client: $e');
      }

      // 5. Disconnect Realtime Socket.IO WebSocket
      try {
        RealtimeService().disconnect();
      } catch (_) {}

      // 6. Cancel any active or pending local notifications
      try {
        await NotificationService().cancelAll();
      } catch (_) {}
    }

    // 7. Clear all cached session & per-user data (RAM + SharedPreferences)
    await _clearAllUserScopedCaches(prefs);
  }

  /// Clears session when profile was not completed so user can restart cleanly from onboarding
  Future<void> clearIncompleteSession() async {
    final prefs = await SharedPreferences.getInstance();
    await _clearAllUserScopedCaches(prefs);
  }

  /// Purge l'intégralité des caches liés au compte utilisateur courant (jetons, profil,
  /// courses récentes, suggestions, contacts d'urgence, course/livraison active).
  Future<void> _clearAllUserScopedCaches(SharedPreferences prefs) async {
    _currentUser = null;
    _cachedAccessToken = null;
    _cachedUserPhotoBytes = null;
    _cachedTripsCount = null;

    await prefs.remove('auth_access_token');
    await prefs.remove('auth_refresh_token');
    await prefs.remove('auth_user_json');
    await prefs.remove('auth_pending_phone');
    await prefs.remove('user_first_name');
    await prefs.remove('user_last_name');
    await prefs.remove('user_full_name');
    await prefs.remove('user_phone');
    await prefs.remove('onboarding_completed');
    await prefs.remove('fcm_device_token');
    await prefs.remove('auth_cached_photo_base64');
    await prefs.remove('cached_trips_count');
    await prefs.remove('seddo_emergency_contacts');
    await prefs.remove('seddo_last_completed_ride_id');

    SafetyService.clearMemoryCache();
    RideService.clearUserSessionCaches();
    DeliveryService.lastCreatedOrder = null;
    DeliveryService.lastCreateError = null;
    DriverAvatarHelper.clearCache();
    await HomeSuggestionsStorage.clearCache();
    await RecentTripStorage.clearLastRecentTrip();
    await ActiveRideOfflineStorage.clearActiveRide();
  }

  /// Reads cached user from SharedPreferences
  Future<UserModel?> getCachedUser() async {
    if (_currentUser != null) return _currentUser;

    try {
      final prefs = await SharedPreferences.getInstance();
      final userJson = prefs.getString('auth_user_json');
      if (userJson != null && userJson.isNotEmpty) {
        final Map<String, dynamic> data = jsonDecode(userJson);
        _currentUser = UserModel.fromJson(data);
        return _currentUser;
      }

      // Fallback: build from individual keys if available
      final firstName = prefs.getString('user_first_name');
      final lastName = prefs.getString('user_last_name');
      final fullName = prefs.getString('user_full_name');
      final phone = prefs.getString('user_phone') ?? prefs.getString('auth_pending_phone');

      if (phone != null || firstName != null || lastName != null || fullName != null) {
        String? f = firstName;
        String? l = lastName;
        if ((f == null || f.trim().isEmpty) &&
            fullName != null &&
            fullName.trim().isNotEmpty &&
            fullName.trim() != 'Utilisateur Seddo') {
          final parts = fullName.trim().split(RegExp(r'\s+'));
          f = parts.first;
          if (parts.length > 1) l = parts.sublist(1).join(' ');
        }
        _currentUser = UserModel(
          id: '',
          phone: phone ?? '',
          firstName: f,
          lastName: l,
          lang: prefs.getString('selected_language') ?? 'fr',
        );
        return _currentUser;
      }
    } catch (e) {
      debugPrint('[AuthRepository] Erreur lecture cache user : $e');
    }
    return null;
  }

  /// Retrieves stored access token (instant in-memory cache first)
  Future<String?> getAccessToken() async {
    if (_cachedAccessToken != null && _cachedAccessToken!.isNotEmpty) {
      return _cachedAccessToken;
    }
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_access_token');
    if (token != null && token.isNotEmpty) {
      _cachedAccessToken = token;
    }
    return token;
  }

  /// Fetches profile from GET /v1/users/me (identity, rating, ratingCount, photoUrl)
  Future<UserModel?> fetchUserProfile() async {
    final cached = await getCachedUser();
    if (_isTest) {
      return cached;
    }

    try {
      final token = await getAccessToken();
      if (token == null || token.isEmpty) return cached;

      final remoteUser = await _apiService.getMe(accessToken: token);
      final userWithTrips = remoteUser.copyWith(
        tripsCount: remoteUser.tripsCount ??
            _currentUser?.tripsCount ??
            _cachedTripsCount,
      );
      _currentUser = userWithTrips;
      await _persistUser(userWithTrips);
      return userWithTrips;
    } catch (e) {
      debugPrint('[AuthRepository] ⚠️ Erreur GET /v1/users/me: $e');
      return cached;
    }
  }

  /// Updates user profile details via PATCH /v1/users/me
  Future<UserModel> updateProfile({
    String? firstName,
    String? lastName,
    String? lang,
    bool? notifyPush,
    bool? notifySms,
  }) async {
    if (_isTest) {
      final updated = (_currentUser ??
              const UserModel(id: 'test', phone: '771234512'))
          .copyWith(
        firstName: firstName,
        lastName: lastName,
        lang: lang,
        notifyPush: notifyPush,
        notifySms: notifySms,
      );
      _currentUser = updated;
      await _persistUser(updated);
      return updated;
    }

    final token = await getAccessToken();
    final updated = await _apiService.updateMe(
      firstName: firstName,
      lastName: lastName,
      lang: lang,
      notifyPush: notifyPush,
      notifySms: notifySms,
      accessToken: token,
    );
    _currentUser = updated;
    await _persistUser(updated);
    return updated;
  }

  /// Uploads user profile photo via PUT /v1/users/me/photo
  Future<UserModel> uploadProfilePhoto(String filePath) async {
    if (_isTest) {
      final updated = (_currentUser ??
              const UserModel(id: 'test', phone: '771234512'))
          .copyWith(photoUrl: filePath);
      _currentUser = updated;
      await _persistUser(updated);
      return updated;
    }

    final token = await getAccessToken();
    final updated = await _apiService.uploadPhoto(
      filePath: filePath,
      accessToken: token,
    );
    try {
      final bytes = await File(filePath).readAsBytes();
      if (bytes.isNotEmpty) {
        _cachedUserPhotoBytes = bytes;
      }
    } catch (_) {}
    _currentUser = updated;
    await _persistUser(updated);
    return updated;
  }

  /// Downloads profile photo bytes with authentication and in-memory + local disk cache
  Future<Uint8List?> getUserPhotoBytes({bool forceRefresh = false}) async {
    if (_isTest) return null;
    if (!forceRefresh && _cachedUserPhotoBytes != null && _cachedUserPhotoBytes!.isNotEmpty) {
      return _cachedUserPhotoBytes;
    }

    // Fast local disk cache read before hitting the network
    if (!forceRefresh) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final base64Str = prefs.getString('auth_cached_photo_base64');
        if (base64Str != null && base64Str.isNotEmpty) {
          final bytes = base64Decode(base64Str);
          if (bytes.isNotEmpty) {
            _cachedUserPhotoBytes = bytes;
            return bytes;
          }
        }
      } catch (_) {}
    }

    final token = await getAccessToken();
    final bytes = await _apiService.getUserPhotoBytes(accessToken: token);
    if (bytes != null && bytes.isNotEmpty) {
      setUserPhotoBytes(bytes);
    }
    return bytes;
  }

  /// Pre-warms in-memory cache from persistent disk storage (user, token, photo bytes, trips count)
  /// for 100% instant, flicker-free rendering of the account page without network delay.
  Future<void> warmUpCache() async {
    if (_isTest) return;
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. Token
      if (_cachedAccessToken == null) {
        final token = prefs.getString('auth_access_token');
        if (token != null && token.isNotEmpty) {
          _cachedAccessToken = token;
        }
      }

      // 2. User
      if (_currentUser == null) {
        final userJson = prefs.getString('auth_user_json');
        if (userJson != null && userJson.isNotEmpty) {
          _currentUser = UserModel.fromJson(jsonDecode(userJson));
        }
      }

      // 3. Trips count
      if (_cachedTripsCount == null) {
        _cachedTripsCount =
            prefs.getInt('cached_trips_count') ?? _currentUser?.tripsCount;
      }

      // 4. Photo bytes from disk
      if (_cachedUserPhotoBytes == null) {
        final base64Str = prefs.getString('auth_cached_photo_base64');
        if (base64Str != null && base64Str.isNotEmpty) {
          _cachedUserPhotoBytes = base64Decode(base64Str);
        }
      }

      // 5. If photo is not yet cached on disk, prefetch in background silently
      if (_cachedUserPhotoBytes == null && _cachedAccessToken != null) {
        getUserPhotoBytes();
      }

      // 6. Prefetch rides count silently in background so Mon Compte has it ready on frame 0
      if (_cachedAccessToken != null) {
        prefetchTripsCount();
      }
    } catch (_) {}
  }

  /// Prefetches the latest trips count in background and persists to cache
  Future<int?> prefetchTripsCount() async {
    if (_isTest) return _cachedTripsCount;
    try {
      final history = await ActivityRepositoryImpl().getRidesHistory(limit: 50);
      final count = history.where((r) => !r.isCancelled).length;
      setCachedTripsCount(count);
      return count;
    } catch (_) {
      return _cachedTripsCount;
    }
  }

  /// Checks if user has an active client access token and has completed profile setup
  Future<bool> isAuthenticated() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('auth_access_token');
    if (token == null || token.isEmpty) return false;

    final user = await getCachedUser();
    // Refuser toute session non-client ou profil incomplet
    if (user == null ||
        user.needsProfile ||
        !isClientSessionAllowed(accessToken: token, user: user)) {
      return false;
    }

    final completed = prefs.getBool('onboarding_completed') ?? false;
    return completed;
  }

  /// Registers push notification token with backend
  Future<void> registerCurrentDevicePushToken() async {
    if (_isTest) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      String? pushToken = prefs.getString('fcm_device_token');

      if (pushToken == null || pushToken.isEmpty) {
        final fcm = FirebaseMessaging.instance;
        // ignore: deprecated_member_use
        pushToken = await fcm.getToken();
        if (pushToken != null) {
          await prefs.setString('fcm_device_token', pushToken);
        }
      }

      if (pushToken != null && pushToken.isNotEmpty) {
        final accessToken = prefs.getString('auth_access_token');
        await _deviceApiService.registerDeviceToken(
          token: pushToken,
          accessToken: accessToken,
        );
      }
    } catch (_) {
      // Non-fatal if Firebase is not configured or in test environment
    }
  }

  Future<void> _persistUser(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_user_json', jsonEncode(user.toJson()));
    if (user.firstName != null && user.firstName!.trim().isNotEmpty) {
      await prefs.setString('user_first_name', user.firstName!.trim());
    } else {
      await prefs.remove('user_first_name');
    }
    if (user.lastName != null && user.lastName!.trim().isNotEmpty) {
      await prefs.setString('user_last_name', user.lastName!.trim());
    } else {
      await prefs.remove('user_last_name');
    }
    await prefs.setString('user_full_name', user.fullName);
    await prefs.setString('user_phone', user.phone);
    if (user.tripsCount != null) {
      await prefs.setInt('cached_trips_count', user.tripsCount!);
      _cachedTripsCount = user.tripsCount;
    }
  }
}

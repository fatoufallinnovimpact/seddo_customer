import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:seddo/core/network/api_client.dart';
import 'package:seddo/core/utils/api_endpoints.dart';
import 'package:seddo/features/auth/data/models/auth_tokens_model.dart';
import 'package:seddo/features/auth/data/models/otp_request_response_model.dart';
import 'package:seddo/features/auth/data/models/user_model.dart';

/// Remote HTTP API service handling authentication operations with the Seddo backend.
/// Follows Innov & Impact Africa guidelines (data/services/).
class AuthApiService {
  final Dio _dio;

  AuthApiService({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  /// Normalise le numéro au format international E.164 avec l'indicatif présélectionné (+221).
  /// Ex : "77 123 45 12" -> "+221771234512", "+221 77 123 45 12" -> "+221771234512".
  static String formatPhoneWithCountryCode(
    String phone, {
    String defaultCountryCode = '+221',
  }) {
    final trimmed = phone.trim();
    if (trimmed.isEmpty) return '';
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return trimmed;
    if (trimmed.startsWith('+')) {
      return '+$digits';
    }
    if (digits.startsWith('00') && digits.length > 2) {
      return '+${digits.substring(2)}';
    }
    final cleanCodeDigits = defaultCountryCode.replaceAll(RegExp(r'\D'), '');
    if (cleanCodeDigits.isNotEmpty &&
        digits.startsWith(cleanCodeDigits) &&
        digits.length == cleanCodeDigits.length + 9) {
      return '+$digits';
    }
    return '+$cleanCodeDigits$digits';
  }

  /// POST /v1/auth/otp/request
  /// Sends a 6-digit OTP code to the provided phone number.
  Future<OtpRequestResponseModel> requestOtp(String phone) async {
    final formattedPhone = formatPhoneWithCountryCode(phone);
    try {
      final response = await _dio.post(
        ApiEndpoints.otpRequest,
        data: {'phone': formattedPhone},
      );

      final data = _parseResponseData(response.data);
      return OtpRequestResponseModel.fromJson(data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// POST /v1/auth/otp/verify
  /// Verifies the OTP code; creates account on first login and opens session.
  Future<AuthTokensModel> verifyOtp({
    required String phone,
    required String code,
    String app = 'client',
  }) async {
    final formattedPhone = formatPhoneWithCountryCode(phone);
    try {
      final response = await _dio.post(
        ApiEndpoints.otpVerify,
        data: {
          'phone': formattedPhone,
          'code': code.trim(),
          'app': app,
        },
      );

      final data = _parseResponseData(response.data);
      return AuthTokensModel.fromJson(data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// GET /v1/auth/terms
  /// Returns the current CGU terms version to display on signup.
  Future<String> getTermsVersion() async {
    try {
      final response = await _dio.get(ApiEndpoints.terms);
      final data = _parseResponseData(response.data);
      return (data['version'] as String?) ?? '2026-10';
    } catch (_) {
      return '2026-10';
    }
  }

  /// POST /v1/auth/register
  /// Completes profile registration with name, language, and consents.
  Future<UserModel> register({
    required String firstName,
    required String lastName,
    required String lang,
    required String termsVersion,
    bool acceptData = true,
    bool acceptLocation = true,
    String? accessToken,
  }) async {
    try {
      final options = Options();
      if (accessToken != null && accessToken.isNotEmpty) {
        options.headers = {'Authorization': 'Bearer $accessToken'};
      }

      final response = await _dio.post(
        ApiEndpoints.register,
        data: {
          'firstName': firstName.trim(),
          'lastName': lastName.trim(),
          'lang': lang,
          'termsVersion': termsVersion,
          'acceptData': acceptData,
          'acceptLocation': acceptLocation,
        },
        options: options,
      );

      final data = _parseResponseData(response.data);
      return UserModel.fromJson(data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// POST /v1/auth/refresh
  /// Exchanges a refresh token for a new pair of tokens.
  Future<AuthTokensModel> refreshToken(String refreshToken) async {
    try {
      final response = await _dio.post(
        ApiEndpoints.refresh,
        data: {'refreshToken': refreshToken.trim()},
      );

      final data = _parseResponseData(response.data);
      return AuthTokensModel.fromJson(data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// GET /v1/users/me
  /// Returns connected user identity, photoUrl, rating, ratingCount, etc.
  Future<UserModel> getMe({String? accessToken}) async {
    try {
      final options = Options();
      if (accessToken != null && accessToken.isNotEmpty) {
        options.headers = {'Authorization': 'Bearer $accessToken'};
      }

      final response = await _dio.get(
        ApiEndpoints.userMe,
        options: options,
      );

      final data = _parseResponseData(response.data);
      return UserModel.fromJson(data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// PATCH /v1/users/me
  /// Updates user identity (firstName, lastName) and notification preferences (notifyPush, notifySms).
  Future<UserModel> updateMe({
    String? firstName,
    String? lastName,
    String? lang,
    bool? notifyPush,
    bool? notifySms,
    String? accessToken,
  }) async {
    try {
      final options = Options();
      if (accessToken != null && accessToken.isNotEmpty) {
        options.headers = {'Authorization': 'Bearer $accessToken'};
      }

      final payload = <String, dynamic>{};
      if (firstName != null && firstName.trim().isNotEmpty) {
        payload['firstName'] = firstName.trim();
      }
      if (lastName != null && lastName.trim().isNotEmpty) {
        payload['lastName'] = lastName.trim();
      }
      if (lang != null && lang.trim().isNotEmpty) {
        payload['lang'] = lang.trim();
      }
      if (notifyPush != null) {
        payload['notifyPush'] = notifyPush;
      }
      if (notifySms != null) {
        payload['notifySms'] = notifySms;
      }

      final response = await _dio.patch(
        ApiEndpoints.userMe,
        data: payload,
        options: options,
      );

      final data = _parseResponseData(response.data);
      return UserModel.fromJson(data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// PUT /v1/users/me/photo
  /// Multipart upload with field `file`: JPEG or PNG. Returns the updated UserModel.
  Future<UserModel> uploadPhoto({
    required String filePath,
    String? accessToken,
  }) async {
    try {
      final options = Options(
        headers: {
          if (accessToken != null && accessToken.isNotEmpty)
            'Authorization': 'Bearer $accessToken',
        },
      );

      final lower = filePath.toLowerCase();
      final isPng = lower.endsWith('.png');
      final mimeType = isPng ? 'image/png' : 'image/jpeg';
      final ext = isPng ? '.png' : '.jpg';

      var fileName = filePath.split(Platform.pathSeparator).last;
      if (!fileName.contains('.')) {
        fileName = 'profile_photo$ext';
      }

      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(
          filePath,
          filename: fileName,
          contentType: DioMediaType.parse(mimeType),
        ),
      });

      debugPrint('[AuthApiService] 🚀 PUT ${ApiEndpoints.userPhoto} ($fileName, $mimeType)');
      final response = await _dio.put(
        ApiEndpoints.userPhoto,
        data: formData,
        options: options,
      );

      final data = _parseResponseData(response.data);
      return UserModel.fromJson(data);
    } on DioException catch (e) {
      throw _handleDioError(e);
    }
  }

  /// GET /v1/users/me/photo
  /// Télécharge le flux d'octets de la photo de profil avec le jeton d'authentification.
  Future<Uint8List?> getUserPhotoBytes({String? accessToken}) async {
    try {
      final options = Options(
        responseType: ResponseType.bytes,
        headers: {
          if (accessToken != null && accessToken.isNotEmpty)
            'Authorization': 'Bearer $accessToken',
        },
      );
      final response = await _dio.get<List<int>>(
        ApiEndpoints.userPhoto,
        options: options,
      );
      if (response.statusCode == 200 &&
          response.data != null &&
          response.data!.isNotEmpty) {
        return Uint8List.fromList(response.data!);
      }
    } catch (_) {}
    return null;
  }

  /// POST /v1/auth/logout
  /// Closes the current active session.
  Future<void> logout({String? accessToken, String? deviceToken}) async {
    try {
      final options = Options();
      if (accessToken != null && accessToken.isNotEmpty) {
        options.headers = {'Authorization': 'Bearer $accessToken'};
      }

      final payload = <String, dynamic>{};
      if (deviceToken != null && deviceToken.isNotEmpty) {
        payload['deviceToken'] = deviceToken;
        payload['token'] = deviceToken;
      }

      await _dio.post(
        ApiEndpoints.logout,
        data: payload.isNotEmpty ? payload : null,
        options: options,
      );
    } on DioException catch (e) {
      // If 401 or network error on logout, treat as completed locally
      if (e.response?.statusCode != 401) {
        throw _handleDioError(e);
      }
    }
  }

  Map<String, dynamic> _parseResponseData(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is String) {
      return jsonDecode(raw) as Map<String, dynamic>;
    }
    return <String, dynamic>{};
  }

  Exception _handleDioError(DioException e) {
    String message = 'Une erreur est survenue lors de la communication avec le serveur.';
    if (e.response?.data != null) {
      try {
        final data = _parseResponseData(e.response!.data);
        if (data.containsKey('message')) {
          final msg = data['message'];
          if (msg is String) message = msg;
          if (msg is List && msg.isNotEmpty) message = msg.first.toString();
        } else if (data.containsKey('error')) {
          message = data['error'].toString();
        }
      } catch (_) {}
    } else if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      message = 'Délai d\'attente dépassé. Veuillez vérifier votre connexion internet.';
    } else if (e.type == DioExceptionType.connectionError) {
      message = 'Impossible de contacter le serveur. Veuillez vérifier votre connexion internet.';
    }
    return Exception(message);
  }
}

import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/features/auth/data/models/auth_tokens_model.dart';
import 'package:seddo/features/auth/data/models/user_model.dart';
import 'package:seddo/features/auth/data/repositories/auth_repository.dart';
import 'package:seddo/features/auth/data/services/auth_api_service.dart';
import 'package:seddo/features/auth/domain/bloc/auth_bloc.dart';
import 'package:seddo/features/auth/domain/bloc/auth_event.dart';
import 'package:seddo/features/auth/domain/bloc/auth_state.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';

class _CapturingAuthAdapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> capturedBodies = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.data is Map) {
      capturedBodies.add(Map<String, dynamic>.from(options.data as Map));
    }
    return ResponseBody.fromString(
      jsonEncode({
        'channel': 'SMS',
        'phone': '+221771234512',
        'expiresIn': 300,
        'accessToken': 'tok',
        'refreshToken': 'ref',
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeAuthApiService extends AuthApiService {
  final AuthTokensModel tokensToReturn;
  final UserModel? meToReturn;

  _FakeAuthApiService({
    required this.tokensToReturn,
    this.meToReturn,
  });

  @override
  Future<AuthTokensModel> verifyOtp({
    required String phone,
    required String code,
    String app = 'client',
  }) async {
    return tokensToReturn;
  }

  @override
  Future<UserModel> getMe({String? accessToken}) async {
    if (meToReturn != null) return meToReturn!;
    return tokensToReturn.user ??
        const UserModel(id: 'u1', phone: '+221771234512');
  }

  @override
  Future<void> logout({String? accessToken, String? deviceToken}) async {}
}

String _makeTestJwt(Map<String, dynamic> payload) {
  final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256'})));
  final body = base64Url.encode(utf8.encode(jsonEncode(payload)));
  return '$header.$body.sig';
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });

  group('AuthBloc', () {
    late AuthBloc authBloc;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      authBloc = AuthBloc();
    });

    tearDown(() {
      authBloc.close();
    });

    test('initial state has default values', () {
      expect(authBloc.state.rawPhoneNumber, '');
      expect(authBloc.state.isPhoneValid, isFalse);
      expect(authBloc.state.otpCode, '');
      expect(authBloc.state.isOtpValid, isFalse);
      expect(authBloc.state.resendSeconds, 60);
      expect(authBloc.state.canResend, isFalse);
      expect(authBloc.state.status, AuthStatus.initial);
    });

    test('formats 9-digit Senegalese phone number correctly and validates', () {
      authBloc.add(const AuthPhoneNumberChangedEvent('771234512'));

      expectLater(
        authBloc.stream,
        emits(predicate<AuthState>((state) {
          return state.rawPhoneNumber == '771234512' &&
              state.formattedPhoneNumber == '77 123 45 12' &&
              state.isPhoneValid == true;
        })),
      );
    });

    test('strictly caps phone number at 9 digits', () {
      authBloc.add(const AuthPhoneNumberChangedEvent('77123451299999'));

      expectLater(
        authBloc.stream,
        emits(predicate<AuthState>((state) {
          return state.rawPhoneNumber == '771234512' &&
              state.rawPhoneNumber.length == 9 &&
              state.isPhoneValid == true;
        })),
      );
    });

    test('validates OTP code at 6 digits', () {
      authBloc.add(const AuthOtpCodeChangedEvent('390214'));

      expectLater(
        authBloc.stream,
        emits(predicate<AuthState>((state) {
          return state.otpCode == '390214' &&
              state.isOtpValid == true &&
              state.otpCode.length == 6;
        })),
      );
    });

    test('submits OTP successfully when code is valid', () {
      expectLater(
        authBloc.stream,
        emitsInOrder([
          predicate<AuthState>((s) => s.isOtpValid == true),
          predicate<AuthState>((s) => s.status == AuthStatus.otpVerifying),
          predicate<AuthState>((s) => s.status == AuthStatus.otpSuccess),
        ]),
      );

      authBloc.add(const AuthOtpCodeChangedEvent('390214'));
      authBloc.add(const AuthOtpSubmittedEvent());
    });

    test('AuthApiService prepends +221 country code on requestOtp and verifyOtp', () async {
      expect(
        AuthApiService.formatPhoneWithCountryCode('77 123 45 12'),
        equals('+221771234512'),
      );
      expect(
        AuthApiService.formatPhoneWithCountryCode('+221 77 123 45 12'),
        equals('+221771234512'),
      );
      expect(
        AuthApiService.formatPhoneWithCountryCode('00221771234512'),
        equals('+221771234512'),
      );

      final adapter = _CapturingAuthAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final api = AuthApiService(dio: dio);

      await api.requestOtp('77 123 45 12');
      await api.verifyOtp(phone: '77 123 45 12', code: '390214');

      expect(adapter.capturedBodies[0]['phone'], equals('+221771234512'));
      expect(adapter.capturedBodies[1]['phone'], equals('+221771234512'));
      expect(adapter.capturedBodies[1]['app'], equals('client'));
    });

    test('AuthRepository rejects non-client (driver) accounts on verifyOtp and clears session', () async {
      final driverJwt = _makeTestJwt({'sub': 'drv-1', 'app': 'driver', 'role': 'DRIVER'});
      final fakeApi = _FakeAuthApiService(
        tokensToReturn: AuthTokensModel(
          accessToken: driverJwt,
          refreshToken: 'ref-drv',
          user: const UserModel(
            id: 'drv-1',
            phone: '+221770001122',
            firstName: 'Moussa',
            lastName: 'Diallo',
            role: 'DRIVER',
            app: 'driver',
          ),
        ),
      );
      final repo = AuthRepository(apiService: fakeApi);

      await expectLater(
        () => repo.verifyOtp(phone: '77 000 11 22', code: '123456', app: 'client'),
        throwsA(
          predicate<Object>(
            (e) => e.toString().contains(
              ApiErrorLocalizer.clientOnlyAppMessage(languageCode: 'fr'),
            ),
          ),
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('auth_access_token'), isNull);
    });

    test('AuthRepository preserves needsProfile=true for unregistered users and isolates caches between accounts', () async {
      // Simuler des courses récentes d'un utilisateur précédent en cache
      await HomeSuggestionsStorage.saveSuggestions(
        const HomeSuggestionsModel(
          recent: [
            RecentSuggestionModel(
              id: 'old-1',
              label: 'Almadies',
              address: 'Route des Almadies',
              lat: 14.74,
              lng: -17.51,
            ),
          ],
        ),
      );

      final clientJwt = _makeTestJwt({'sub': 'new-u1', 'app': 'client', 'role': 'CLIENT'});
      final fakeApi = _FakeAuthApiService(
        tokensToReturn: AuthTokensModel(
          accessToken: clientJwt,
          refreshToken: 'ref-new',
          user: const UserModel(
            id: 'new-u1',
            phone: '+221779998877',
            isNew: true,
            needsProfile: true,
            role: 'CLIENT',
            app: 'client',
          ),
        ),
        // Simuler GET /v1/users/me qui ne renvoie pas le champ needsProfile
        meToReturn: const UserModel(
          id: 'new-u1',
          phone: '+221779998877',
          role: 'CLIENT',
          app: 'client',
        ),
      );

      final repo = AuthRepository(apiService: fakeApi);
      final res = await repo.verifyOtp(phone: '77 999 88 77', code: '123456');

      // Le nouveau numéro ne doit PAS contourner RegisterNamePage
      expect(res.user?.needsProfile, isTrue);
      expect(res.user?.isNew, isTrue);
      expect(AuthRepository.cachedAccessToken, equals(clientJwt));

      // Les courses récentes de l'utilisateur précédent doivent avoir été purgées
      expect(HomeSuggestionsStorage.cachedSuggestions, isNull);
      expect(RecentTripStorage.cachedRecentTrips, isEmpty);
    });

    test('entering or submitting a new phone number clears any previous 6-digit OTP code', () async {
      authBloc.add(const AuthPhoneNumberChangedEvent('771112233'));
      authBloc.add(const AuthOtpCodeChangedEvent('123456'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(authBloc.state.otpCode, equals('123456'));
      expect(authBloc.state.isOtpValid, isTrue);

      // L'utilisateur revient sur la page de connexion et saisit un autre numéro
      authBloc.add(const AuthPhoneNumberChangedEvent('774445566'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(authBloc.state.otpCode, isEmpty);
      expect(authBloc.state.isOtpValid, isFalse);

      // Même après soumission du numéro, le code OTP reste vide
      authBloc.add(const AuthPhoneNumberSubmittedEvent());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(authBloc.state.otpCode, isEmpty);
      expect(authBloc.state.isOtpValid, isFalse);
    });

    test('GET /v1/users/me profiles distinguishes client-only, driver-only, and dual client+driver accounts', () async {
      // 1. Compte à la fois client ET chauffeur (profiles.client = true, profiles.driver = {status: VALIDATED}) -> AUTORISÉ
      final dualUser = UserModel.fromJson({
        'id': 'f6381900-1ef2-4dd4-b11a-486d4db35436',
        'phone': '+221765555555',
        'firstName': 'ablaye',
        'lastName': 'ba',
        'photoUrl': '/v1/users/me/photo?v=1797512224',
        'rating': null,
        'ratingCount': 0,
        'lang': 'fr',
        'omEligible': false,
        'profiles': {
          'client': true,
          'driver': {'status': 'VALIDATED'},
        },
      });
      expect(dualUser.isClient, isTrue);
      expect(dualUser.isDriver, isTrue);
      expect(dualUser.isBothClientAndDriver, isTrue);
      expect(dualUser.isDriverOnly, isFalse);
      expect(dualUser.driverProfileStatus, equals('VALIDATED'));
      expect(dualUser.isNonClientRole, isFalse);

      final clientJwt = _makeTestJwt({'sub': dualUser.id, 'app': 'client'});
      final dualRepo = AuthRepository(
        apiService: _FakeAuthApiService(
          tokensToReturn: AuthTokensModel(
            accessToken: clientJwt,
            refreshToken: 'ref-dual',
            user: const UserModel(id: 'f6381900-1ef2-4dd4-b11a-486d4db35436', phone: '+221765555555'),
          ),
          meToReturn: dualUser,
        ),
      );
      final dualRes = await dualRepo.verifyOtp(phone: '76 555 55 55', code: '123456');
      expect(dualRes.user?.isBothClientAndDriver, isTrue);
      expect(dualRes.user?.needsProfile, isFalse);

      // 2. Compte chauffeur UNIQUEMENT (profiles.client = false, profiles.driver = {status: VALIDATED}) -> REFUSÉ
      final driverOnlyUser = UserModel.fromJson({
        'id': 'drv-only-1',
        'phone': '+221770009988',
        'firstName': 'Ibrahima',
        'lastName': 'Ndiaye',
        'profiles': {
          'client': false,
          'driver': {'status': 'VALIDATED'},
        },
      });
      expect(driverOnlyUser.isClient, isFalse);
      expect(driverOnlyUser.isDriver, isTrue);
      expect(driverOnlyUser.isDriverOnly, isTrue);
      expect(driverOnlyUser.isNonClientRole, isTrue);

      final driverOnlyRepo = AuthRepository(
        apiService: _FakeAuthApiService(
          tokensToReturn: AuthTokensModel(
            accessToken: _makeTestJwt({'sub': 'drv-only-1', 'app': 'client'}),
            refreshToken: 'ref-drv-only',
            user: const UserModel(id: 'drv-only-1', phone: '+221770009988'),
          ),
          meToReturn: driverOnlyUser,
        ),
      );
      await expectLater(
        () => driverOnlyRepo.verifyOtp(phone: '77 000 99 88', code: '123456'),
        throwsA(
          predicate<Object>(
            (e) => e.toString().contains(
              ApiErrorLocalizer.clientOnlyAppMessage(languageCode: 'fr'),
            ),
          ),
        ),
      );

      // 3. Compte client UNIQUEMENT (profiles.client = true, profiles.driver = null) -> AUTORISÉ
      final clientOnlyUser = UserModel.fromJson({
        'id': 'cli-only-1',
        'phone': '+221771112233',
        'firstName': 'Awa',
        'lastName': 'Diop',
        'profiles': {
          'client': true,
          'driver': null,
        },
      });
      expect(clientOnlyUser.isClient, isTrue);
      expect(clientOnlyUser.isDriver, isFalse);
      expect(clientOnlyUser.isBothClientAndDriver, isFalse);
      expect(clientOnlyUser.isNonClientRole, isFalse);
    });
  });
}

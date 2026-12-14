import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seddo/features/auth/data/services/auth_api_service.dart';
import 'package:seddo/features/auth/domain/bloc/auth_bloc.dart';
import 'package:seddo/features/auth/domain/bloc/auth_event.dart';
import 'package:seddo/features/auth/domain/bloc/auth_state.dart';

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
    });
  });
}

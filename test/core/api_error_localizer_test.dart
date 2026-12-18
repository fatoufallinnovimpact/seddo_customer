import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';

void main() {
  tearDown(ApiErrorLocalizer.resetLanguage);

  group('ApiErrorLocalizer', () {
    test('translates English NestJS validation & business errors into clear French', () {
      ApiErrorLocalizer.setLanguage('fr');

      expect(
        ApiErrorLocalizer.localize(
          code: 'BAD REQUEST',
          rawMessage: ['handover must be one of the following values: DOOR, ENTRANCE'],
          statusCode: 400,
        ),
        contains('Porte-à-porte'),
      );

      expect(
        ApiErrorLocalizer.localize(
          code: 'BAD_REQUEST',
          rawMessage: 'Cannot cancel delivery in status IN_PROGRESS',
          statusCode: 400,
        ),
        contains('colis a déjà été récupéré'),
      );

      expect(
        ApiErrorLocalizer.localize(
          code: 'ACTIVE_DELIVERY',
          rawMessage: 'You already have an active delivery',
          statusCode: 409,
        ),
        equals('Vous avez déjà une livraison en cours.'),
      );

      expect(
        ApiErrorLocalizer.localize(
          code: 'BAD_REQUEST',
          rawMessage: 'Bad Request',
          statusCode: 400,
        ),
        contains('informations saisies sont invalides'),
      );
    });

    test('adapts messages dynamically to English and Wolof user locales', () {
      ApiErrorLocalizer.setLanguage('en');
      expect(
        ApiErrorLocalizer.localize(
          code: 'OUT_OF_ZONE',
          rawMessage: 'Pickup is outside service zone',
          statusCode: 422,
        ),
        equals('This area is not yet covered by Seddo.'),
      );
      expect(
        ApiErrorLocalizer.localize(
          dioType: DioExceptionType.connectionError,
        ),
        equals('No internet connection. Please check your network and try again.'),
      );

      ApiErrorLocalizer.setLanguage('wo');
      expect(
        ApiErrorLocalizer.localize(
          code: 'ACTIVE_DELIVERY',
          rawMessage: 'You already have an active delivery',
          statusCode: 409,
        ),
        equals('Am nga yónnee bu nekk ci yoon ba léegi.'),
      );
    });

    test('preserves already-clear French messages from backend when in French mode', () {
      ApiErrorLocalizer.setLanguage('fr');
      expect(
        ApiErrorLocalizer.localize(
          code: 'OUT_OF_ZONE',
          rawMessage: 'Zone hors couverture',
          statusCode: 422,
        ),
        equals('Zone hors couverture'),
      );
    });

    test('translates auth, payment, safety, profile and network errors from DioException & Map', () {
      ApiErrorLocalizer.setLanguage('fr');

      final otpErr = DioException(
        requestOptions: RequestOptions(path: '/v1/auth/otp/verify'),
        response: Response(
          requestOptions: RequestOptions(path: '/v1/auth/otp/verify'),
          statusCode: 400,
          data: {'code': 'OTP_EXPIRED', 'message': 'OTP code expired'},
        ),
      );
      expect(
        ApiErrorLocalizer.localizeError(otpErr),
        contains('code de vérification a expiré'),
      );

      final photoErr = DioException(
        requestOptions: RequestOptions(path: '/v1/users/me/photo'),
        response: Response(
          requestOptions: RequestOptions(path: '/v1/users/me/photo'),
          statusCode: 413,
          data: {'message': 'File too large'},
        ),
      );
      expect(
        ApiErrorLocalizer.localizeError(photoErr),
        contains('trop volumineuse'),
      );

      expect(
        ApiErrorLocalizer.localizeMap({'code': 'PAYMENT_DECLINED', 'reason': 'INSUFFICIENT_FUNDS'}),
        equals('Solde insuffisant pour effectuer ce paiement.'),
      );

      expect(
        ApiErrorLocalizer.localizeError(Exception('Max emergency contacts limit reached')),
        contains('maximum 3 contacts'),
      );

      expect(
        ApiErrorLocalizer.localizeError(const SocketException('Failed host lookup')),
        contains('Aucune connexion Internet'),
      );

      // Switch to English -> same errors become clear English
      ApiErrorLocalizer.setLanguage('en');
      expect(
        ApiErrorLocalizer.localizeError(otpErr),
        contains('verification code has expired'),
      );
      expect(
        ApiErrorLocalizer.localizeMap({'code': 'PAYMENT_DECLINED', 'reason': 'WRONG_PIN'}),
        contains('Incorrect PIN'),
      );
      expect(
        ApiErrorLocalizer.localizeError(Exception('Max emergency contacts limit reached')),
        contains('up to 3 emergency contacts'),
      );
    });
  });
}

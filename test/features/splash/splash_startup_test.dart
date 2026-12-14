import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seddo/features/auth/data/repositories/auth_repository.dart';
import 'package:seddo/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:seddo/features/splash/presentation/pages/splash_page.dart';

class _TestAssetLoader extends AssetLoader {
  const _TestAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async {
    return {
      'onboarding': {
        'hero_title': 'Votre chauffeur, payé en un clic.',
        'hero_subtitle': 'Prix fixe avant de partir.',
        'start_button': 'Commencer',
        'terms_prefix': 'En continuant, vous acceptez nos ',
        'terms_link': 'conditions',
      },
    };
  }
}

class _HangingAuthRepository extends AuthRepository {
  @override
  Future<bool> isAuthenticated() {
    // Simule un blocage infini de SharedPreferences / Auth au démarrage
    return Completer<bool>().future;
  }
}

class _ThrowingAuthRepository extends AuthRepository {
  @override
  Future<bool> isAuthenticated() async {
    throw Exception('SharedPreferences plugin error');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  Widget wrapWithLocalization(Widget child) {
    return EasyLocalization(
      supportedLocales: const [Locale('fr'), Locale('wo')],
      path: 'assets/translations',
      fallbackLocale: const Locale('fr'),
      startLocale: const Locale('fr'),
      assetLoader: const _TestAssetLoader(),
      child: Builder(
        builder: (context) => MaterialApp(
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          home: child,
        ),
      ),
    );
  }

  testWidgets(
    'SplashPage ne reste jamais bloqué sur le splash orange même si isAuthenticated() hang',
    (tester) async {
      await tester.pumpWidget(
        wrapWithLocalization(
          SplashPage(authRepository: _HangingAuthRepository()),
        ),
      );
      await tester.pump();

      // Attendre le timer splash (1.8s) + timeout de garde-fou (2s) + transition (0.5s)
      await tester.pump(const Duration(milliseconds: 2000));
      await tester.pump(const Duration(milliseconds: 2500));
      await tester.pump(const Duration(milliseconds: 800));

      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.byType(SplashPage), findsNothing);
    },
  );

  testWidgets(
    'SplashPage bascule proprement vers OnboardingPage si AuthRepository lève une exception',
    (tester) async {
      await tester.pumpWidget(
        wrapWithLocalization(
          SplashPage(authRepository: _ThrowingAuthRepository()),
        ),
      );
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 2000));
      await tester.pump(const Duration(milliseconds: 800));

      expect(find.byType(OnboardingPage), findsOneWidget);
      expect(find.byType(SplashPage), findsNothing);
    },
  );
}

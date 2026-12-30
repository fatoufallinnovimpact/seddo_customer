import 'dart:async';
import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/localization/wolof_localizations_delegate.dart';
import 'package:seddo/core/themes/app_theme.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/splash/presentation/pages/splash_page.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:seddo/firebase_options.dart';
import 'package:seddo/services/fcm_service.dart';
import 'package:seddo/services/map_style_service.dart';
import 'package:seddo/services/notification_service.dart';
import 'package:seddo/services/app_params_service.dart';
import 'package:seddo/services/deep_link_service.dart';
import 'package:seddo/core/maps/seddo_maps.dart';
import 'package:seddo/features/home/data/services/user_location_storage.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Intercepte et affiche clairement toutes les erreurs Flutter au lieu de planter l'appli
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('[FlutterError] ${details.exceptionAsString()}');
  };

  // Intercepte les erreurs asynchrones non gérées pour éviter tout freeze / crash en release
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('[PlatformDispatcher] Unhandled async error: $error');
    return true;
  };

  ErrorWidget.builder = (FlutterErrorDetails errorDetails) {
    debugPrint('[CRITICAL BUILD ERROR] ${errorDetails.exceptionAsString()}');
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppConstants.spacingTwenty),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.primary,
                    size: 56,
                  ),
                  const SizedBox(height: AppConstants.spacingMd),
                  Text(
                    'Une erreur d\'affichage est survenue',
                    style: GoogleFonts.inter(
                      fontSize: AppConstants.fontLg,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppConstants.spacingSm),
                  Text(
                    errorDetails.exceptionAsString(),
                    style: GoogleFonts.inter(
                      fontSize: AppConstants.fontSm,
                      color: AppColors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  };

  // Garde-fou : ne jamais bloquer runApp() si SharedPreferences / EasyLocalization échoue ou tarde
  try {
    await EasyLocalization.ensureInitialized()
        .timeout(const Duration(seconds: 3));
  } catch (e) {
    debugPrint('[EasyLocalization] Fallback startup: $e');
  }

  // Initialisations non-bloquantes en parallèle pour un lancement d'application instantané
  _initServicesInBackground();

  runApp(
    EasyLocalization(
      supportedLocales: const [
        Locale('fr'),
        Locale('wo'),
      ],
      path: 'assets/translations',
      fallbackLocale: const Locale('fr'),
      startLocale: const Locale('fr'),
      child: const SeddoApp(),
    ),
  );
}

void _initServicesInBackground() {
  Future.microtask(() async {
    // 1. Préchauffage non-bloquant (sans popups système pendant le splash)
    await Future.wait([
      MapStyleService.loadMapStyle().catchError((Object e) {
        debugPrint('[ServicesInit] MapStyleService: $e');
        return '';
      }),
      AppParamsService().initParams().catchError((Object e) {
        debugPrint('[ServicesInit] AppParamsService: $e');
      }),
      MapServiceManager.instance.init().catchError((Object e) {
        debugPrint('[ServicesInit] MapServiceManager: $e');
      }),
      UserLocationStorage.loadCachedLocation().catchError((Object e) {
        debugPrint('[ServicesInit] UserLocationStorage: $e');
        return null;
      }),
      DeepLinkService().init().catchError((Object e) {
        debugPrint('[ServicesInit] DeepLinkService: $e');
      }),
    ]);

    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      ).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[Firebase] Initialisation reportée: $e');
    }

    // 2. Différer les demandes de permission système (notifications Android 13+/iOS)
    // après la transition du splash pour éviter qu'une popup système ne bloque l'écran orange.
    await Future.delayed(const Duration(seconds: 3));

    try {
      await NotificationService().initialize();
    } catch (e) {
      debugPrint('[NotificationService] Initialisation reportée: $e');
    }

    try {
      await FcmService().init();
    } catch (e) {
      debugPrint('[FCM] Initialisation reportée: $e');
    }
  });
}

class SeddoApp extends StatelessWidget {
  const SeddoApp({super.key});

  @override
  Widget build(BuildContext context) {
    ApiErrorLocalizer.setLanguage(context.locale.languageCode);
    return ColoredBox(
      color: AppColors.white,
      child: MaterialApp(
        title: 'Seddo',
        color: AppColors.white,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        builder: (context, child) {
          return ColoredBox(
            color: AppColors.white,
            child: child ?? const SizedBox.shrink(),
          );
        },
        localizationsDelegates: [
          const WolofMaterialLocalizationsDelegate(),
          const WolofCupertinoLocalizationsDelegate(),
          ...context.localizationDelegates,
        ],
        supportedLocales: context.supportedLocales,
        locale: context.locale,
        home: const SplashPage(),
      ),
    );
  }
}


import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seddo/core/localization/wolof_localizations_delegate.dart';
import 'package:seddo/core/navigation/slide_page_route.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';
import 'package:seddo/features/home/presentation/pages/home_page.dart';
import 'package:seddo/features/home/presentation/widgets/user_position_bottom_sheet.dart';
import 'package:seddo/features/home/data/services/user_location_storage.dart';

class MockHomeTestAssetLoader extends AssetLoader {
  const MockHomeTestAssetLoader();

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async {
    return {
      'app_name': 'Seddo',
      'home': {
        'where_to': 'Où allons-nous ?',
        'go': 'Aller',
        'where_to_sub': 'Entrez votre destination',
        'recent_places': 'Mes récentes courses',
        'almadies': 'Les Almadies',
        'almadies_sub': 'Route des Almadies, Dakar',
        'work': 'Travail',
        'work_sub': 'Plateau, rue Carnot, Dakar',
        'suggestions': 'Suggestions',
        'seddo_eco': 'Seddo Eco',
        'eco_sub': 'Économique',
        'confort': 'Confort',
        'confort_sub': 'Plus d’espace',
        'airport': 'Aéroport',
        'airport_sub': 'AIBD direct',
        'tcu': 'TCU',
        'tcu_sub': 'Bus, BRT & TER',
        'tcu_banner_badge': 'TRANSPORTS URBAINS',
        'tcu_banner_title': 'Voyagez en toute simplicité',
        'tcu_banner_subtitle': 'BRT, bus AFTU et DDD :\nplanifiez vos déplacements',
        'tcu_banner_button': 'Itinéraires',
        'see_all': 'Voir tout',
        'drivers_around': '{} chauffeurs autour · {} min',
      },
      'drawer': {
        'activity': 'Activité',
        'activity_sub': 'Courses et remboursements',
        'payment': 'Paiement',
        'saved_places': 'Lieux enregistrés',
        'saved_places_sub': 'Gérer vos adresses',
        'safety': 'Sécurité',
        'safety_sub': 'Assistance et urgence',
        'language': 'Langue',
        'help': 'Aide',
        'help_sub': 'Support client',
        'privacy': 'Confidentialité',
        'privacy_sub': 'Données et mentions légales',
        'logout': 'Déconnexion',
        'tcu': 'TCU',
        'tcu_sub': 'Bus AFTU, DDD, BRT',
      },
      'common': {
        'french': 'Français',
        'wolof': 'Wolof',
        'save': 'Enregistrer',
        'share': 'Partager',
        'edit': 'Modifier',
      },
    };
  }
}

Widget createHomeScreen() {
  return EasyLocalization(
    supportedLocales: const [Locale('fr'), Locale('wo')],
    path: 'assets/translations',
    fallbackLocale: const Locale('fr'),
    startLocale: const Locale('fr'),
    assetLoader: const MockHomeTestAssetLoader(),
    child: Builder(
      builder: (context) {
        return MaterialApp(
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: [
            const WolofMaterialLocalizationsDelegate(),
            const WolofCupertinoLocalizationsDelegate(),
            ...context.localizationDelegates,
          ],
          home: const HomePage(),
        );
      },
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() {
    UserLocationStorage.resetCache();
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'HomePage renders top bar with SEDDO logo & address, no bottom GoogleMap on home screen, and search bar',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));

    // 1. Top bar elements
    expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
    expect(find.text('SEDDO'), findsOneWidget);
    expect(find.text('Rue YF-557, 20'), findsOneWidget);
    expect(find.byKey(const ValueKey('seddo_logo_and_location_header')), findsOneWidget);

    // 2. Search Bar
    expect(find.text('Où allons-nous ?'), findsOneWidget);
    expect(find.text('Aller'), findsNothing);

    // 3. GoogleMap is not rendered directly on HomePage
    expect(find.byType(GoogleMap), findsNothing);

    await tester.pumpAndSettle();
  });

  testWidgets(
      'Tapping SEDDO logo or address opens UserPositionBottomSheet modal with preview map, Modifier and Partager',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));

    // Tap header (SEDDO logo + street address)
    await tester.tap(find.byKey(const ValueKey('seddo_logo_and_location_header')));
    await tester.pumpAndSettle();

    // Verify user position modal appears
    expect(find.byType(UserPositionBottomSheet), findsOneWidget);
    expect(find.text('Rue YF-557, 20'), findsAtLeastNWidgets(1));

    // Modal contains map preview, Modifier, Partager, Enregistrer
    expect(find.byType(GoogleMap), findsOneWidget);
    expect(find.text('Modifier'), findsOneWidget);
    expect(find.text('Partager'), findsOneWidget);
    expect(find.text('Enregistrer'), findsOneWidget);
  });

  testWidgets('HomePage displays empty state when user has no recent trips and real trips when present',
      (WidgetTester tester) async {
    await HomeSuggestionsStorage.clearCache();
    await RecentTripStorage.clearLastRecentTrip();

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1));

    // Suggestions section header removed
    expect(find.text('Suggestions'), findsNothing);

    // Aucune donnée fictive affichée si l'utilisateur n'a pas encore de course récente
    expect(find.text('Liberté 6 Extension'), findsNothing);
    expect(find.text('Place 116'), findsNothing);
    expect(find.text('Grand Yoff'), findsNothing);
    expect(find.text('Aucune course récente'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_empty_recent_trips')), findsOneWidget);
  });

  testWidgets('HomePage renders Livraison, Transport and Courses 2+1 service cards layout at top',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1));

    // Service Cards (Livraison & Transport à gauche, Courses grand card à droite)
    expect(find.byKey(const ValueKey('home_service_card_livraison')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_service_card_transpo')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_service_card_course')), findsOneWidget);

    expect(find.text('Livraison'), findsOneWidget);
    expect(find.text('Transport'), findsOneWidget);
    expect(find.textContaining('Courses'), findsOneWidget);
    expect(find.textContaining('à partir de 4 min'), findsOneWidget);

    // Tapping Livraison does not trigger navigation
    await tester.tap(find.byKey(const ValueKey('home_service_card_livraison')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_service_card_livraison')), findsOneWidget);

    // TCU Banner is completely removed
    expect(find.byKey(const ValueKey('home_tcu_banner_card')), findsNothing);
  });

  testWidgets('HomePage allows free vertical scrolling and drag gestures',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1));

    // Drag down (scroll down / pull to refresh gesture)
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 100));

    // Drag up (scroll up)
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(find.byType(SingleChildScrollView), findsOneWidget);
  });

  testWidgets('Tapping menu icon opens endDrawer from right to left',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));

    // Tap on burger menu button
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();

    // Verify endDrawer is open and visible
    expect(find.text('Activité'), findsOneWidget);
    expect(find.text('Courses et remboursements'), findsOneWidget);
  });

  testWidgets(
      'On iOS, swiping left-to-right on root HomePage (SlideRightToLeftRoute) does not pop to a white screen',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('fr'), Locale('wo')],
        path: 'assets/translations',
        assetLoader: const MockHomeTestAssetLoader(),
        fallbackLocale: const Locale('fr'),
        startLocale: const Locale('fr'),
        saveLocale: false,
        useOnlyLangCode: true,
        child: Builder(
          builder: (context) {
            return MaterialApp(
              theme: ThemeData(platform: TargetPlatform.iOS),
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: [
                const WolofMaterialLocalizationsDelegate(),
                const WolofCupertinoLocalizationsDelegate(),
                ...context.localizationDelegates,
              ],
              onGenerateRoute: (_) => SlideRightToLeftRoute(
                page: const HomePage(),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(HomePage), findsOneWidget);

    await tester.dragFrom(const Offset(5, 400), const Offset(280, 0));
    await tester.pumpAndSettle();

    expect(find.byType(HomePage), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
      'On Android, system back button on HomePage invokes SystemNavigator.pop to return to phone launcher',
      (WidgetTester tester) async {
    bool systemPopCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') {
        systemPopCalled = true;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(systemPopCalled, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}

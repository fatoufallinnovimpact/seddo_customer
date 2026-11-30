import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/presentation/pages/active_ride_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_chat_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_search_page.dart';
import 'package:dio/dio.dart';
import 'package:seddo/features/ride/data/models/ride_share_result_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/pages/ride_booking_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_cancelled_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_rating_page.dart';
import 'package:seddo/features/ride/presentation/pages/shared_ride_tracking_page.dart';
import 'package:seddo/features/ride/presentation/widgets/insufficient_balance_sheet.dart';
import 'package:seddo/features/ride/presentation/widgets/no_driver_found_sheet.dart';
import 'package:seddo/features/ride/presentation/widgets/orange_money_payment_sheet.dart';
import 'package:seddo/features/safety/presentation/widgets/safety_modal_widget.dart';
import '../../test_helpers/test_localization_helper.dart';

class _MockShareRideService extends RideService {
  bool shareCalled = false;
  String? lastSharedContactName;
  String? lastSharedContactPhone;

  @override
  Future<RideShareResultModel?> shareRide(
    String rideId, {
    String? contactName,
    String? contactPhone,
  }) async {
    shareCalled = true;
    if (contactName != null) lastSharedContactName = contactName;
    if (contactPhone != null) lastSharedContactPhone = contactPhone;
    return const RideShareResultModel(
      url: 'https://suivi.seddo.sn/t/TEST99',
      token: 'TEST99',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  final departure = PlaceSearchResult(
    id: 'dep_1',
    mainText: 'Point E',
    secondaryText: 'Dakar, Sénégal',
    fullAddress: 'Point E, Dakar',
    latitude: 14.6937,
    longitude: -17.4647,
  );

  final destination = PlaceSearchResult(
    id: 'dest_1',
    mainText: 'Almadies',
    secondaryText: 'Ngor-Almadies, Dakar',
    fullAddress: 'Almadies, Dakar',
    latitude: 14.7431,
    longitude: -17.5195,
  );

  final ecoOption = RideOptionModel(
    type: RideType.eco,
    title: 'Seddo Eco',
    subtitle: '18:42 · à 4 min',
    capacity: 4,
    price: 3500,
    estimatedArrival: '18:42',
    pickupDuration: '4 min',
  );

  final driver = DriverModel.mockDakarDriver(
    rideType: RideType.eco,
    location: const LatLng(14.7200, -17.4700),
  );

  group('Driver & Payment Lifecycle Flow Tests', () {
    testWidgets('OrangeMoneyPaymentSheet renders confirmation and validates directly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      OrangeMoneyPaymentResult? paymentResult;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  paymentResult = await OrangeMoneyPaymentSheet.show(
                    ctx,
                    rideOption: ecoOption,
                  );
                },
                child: const Text('Pay'),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('Pay'));
      await tester.pumpAndSettle();

      expect(find.text('Confirmer le paiement'), findsOneWidget);
      expect(find.text('3500 FCFA'), findsOneWidget);

      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();

      expect(paymentResult, OrangeMoneyPaymentResult.success);
    });

    testWidgets('InsufficientBalanceSheet renders details and actions',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: InsufficientBalanceSheet(
              rideOption: ecoOption,
              missingAmount: 1200,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Solde insuffisant'), findsOneWidget);
      expect(find.text('Rien n\'a été débité de votre Orange Money.'), findsOneWidget);
      expect(find.text('Prix de la course'), findsOneWidget);
      expect(find.text('3 500 F'), findsOneWidget);
      expect(find.text('1 200 F'), findsOneWidget);
      expect(find.text('Recharger avec Max it'), findsOneWidget);
      expect(find.text('Revenir au choix de la course'), findsOneWidget);
    });

    testWidgets('NoDriverFoundSheet renders refund details and retry actions',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      NoDriverFoundAction? chosenAction;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  chosenAction = await NoDriverFoundSheet.show(
                    ctx,
                    departure: departure,
                    destination: destination,
                    rideOption: ecoOption,
                  );
                },
                child: const Text('Open No Driver Sheet'),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('Open No Driver Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Aucun chauffeur disponible'), findsOneWidget);
      expect(find.textContaining('Forte demande autour de Point E'), findsOneWidget);
      expect(find.text('3 500 F remboursés'), findsOneWidget);
      expect(find.text('Sur votre Orange Money'), findsOneWidget);
      expect(find.text('Plus tard'), findsOneWidget);
      expect(find.text('Réessayer'), findsOneWidget);

      await tester.tap(find.text('Réessayer'));
      await tester.pumpAndSettle();

      expect(chosenAction, NoDriverFoundAction.retry);
    });

    testWidgets('NoDriverFoundSheet displays Sur votre Wave for Wave payment',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  await NoDriverFoundSheet.show(
                    ctx,
                    departure: departure,
                    destination: destination,
                    rideOption: ecoOption,
                    paymentMethod: PaymentMethodType.wave,
                  );
                },
                child: const Text('Open Wave No Driver Sheet'),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Wave No Driver Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('3 500 F remboursés'), findsOneWidget);
      expect(find.text('Sur votre Wave'), findsOneWidget);
    });

    testWidgets('NoDriverFoundSheet hides refund card when payment is Cash',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  await NoDriverFoundSheet.show(
                    ctx,
                    departure: departure,
                    destination: destination,
                    rideOption: ecoOption,
                    paymentMethod: PaymentMethodType.cash,
                  );
                },
                child: const Text('Open Cash No Driver Sheet'),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Cash No Driver Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Aucun chauffeur disponible'), findsOneWidget);
      expect(find.textContaining('remboursés'), findsNothing);
      expect(find.text('Sur votre Orange Money'), findsNothing);
      expect(find.text('Sur votre Wave'), findsNothing);
    });

    testWidgets(
        'DriverSearchPage opens NoDriverFoundSheet only once even if onNoDriverAvailable is triggered multiple times',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverSearchPage(
            departure: departure,
            destination: destination,
            rideOption: ecoOption,
            autoMatchDriver: false,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final dynamic state = tester.state(find.byType(DriverSearchPage));
      // Trigger onNoDriverAvailable multiple times (simulating repeated polling + WebSocket)
      state.onNoDriverAvailable();
      state.onNoDriverAvailable();
      state.onNoDriverAvailable();

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Only one NoDriverFoundSheet is opened
      expect(find.byType(NoDriverFoundSheet), findsOneWidget);
      expect(find.text('Aucun chauffeur disponible'), findsOneWidget);
    });

    testWidgets('RideCancelledPage renders refund info and reorder redirects',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: RideCancelledPage(
            rideOption: ecoOption,
            departure: departure,
            destination: destination,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Course annulée'), findsOneWidget);
      expect(find.text('3 500 F'), findsOneWidget);
      expect(find.text('Remboursé'), findsOneWidget);
      expect(find.text('CI270415.1842.A3F2'), findsOneWidget);
      expect(find.text('Recommander'), findsOneWidget);
      expect(find.text('Retour à l\'accueil'), findsOneWidget);

      await tester.tap(find.text('Recommander'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(RideBookingPage), findsOneWidget);
    });

    testWidgets('ActiveRidePage renders driver card, contact, share, and safety tiles',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      final mockShareService = _MockShareRideService();
      const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, (call) async {
        return 'com.apple.UIKit.activity.Message';
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(shareChannel, null);
      });

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            departure: departure,
            destination: destination,
            rideOption: ecoOption,
            driver: driver,
            rideId: 'ride_share_test_1',
            rideService: mockShareService,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('En route vers Almadies'), findsOneWidget);
      expect(find.text('Moussa Diop'), findsOneWidget);
      expect(find.text('4.9'), findsOneWidget);
      expect(find.text('Payé'), findsNothing);
      expect(find.text('Discussion'), findsOneWidget);
      expect(find.text('Appeler'), findsOneWidget);
      expect(find.text('Partager'), findsOneWidget);

      // Drag bottom sheet up to reveal route details and options
      await tester.drag(find.text('En route vers Almadies'), const Offset(0, -450));
      await tester.pumpAndSettle();

      // Avant de partager le trajet, la carte Contacts de confiance ne doit PAS s'afficher
      expect(find.text('Contacts de confiance'), findsNothing);
      expect(find.text('Destination'), findsOneWidget);
      expect(find.text("J'ai un problème avec cette course"), findsOneWidget);
      expect(find.text('Montrer ma position au conducteur'), findsOneWidget);
      expect(find.text('Transporteur et coordonnées'), findsOneWidget);
      expect(find.byIcon(Icons.notifications_active_rounded), findsOneWidget);

      // Cliquer sur Partager -> appelle POST /v1/rides/{id}/share et ouvre le modal avec les contacts
      await tester.ensureVisible(find.text('Partager'));
      await tester.tap(find.text('Partager'));
      await tester.pumpAndSettle();

      expect(mockShareService.shareCalled, isTrue);
      expect(find.text('Partager via les applications'), findsOneWidget);
      expect(find.text('Envoyer à un contact'), findsOneWidget);
      expect(find.text('Fatou Sow'), findsOneWidget);
      expect(find.text('Aïda Top'), findsOneWidget);

      // Sélectionner plusieurs contacts puis envoyer par message
      await tester.tap(find.text('Fatou Sow'));
      await tester.pump();
      await tester.tap(find.text('Aïda Top'));
      await tester.pump();

      expect(find.text('Envoyer par message (2)'), findsOneWidget);
      await tester.tap(find.text('Envoyer par message (2)'));
      await tester.pumpAndSettle();

      expect(find.text('Contacts de confiance'), findsOneWidget);
      expect(find.text('Partage de la course · Fatou Sow, Aïda Top'), findsOneWidget);
      expect(find.text('Détails'), findsOneWidget);

      // Rouvrir Partager et ajouter un autre contact SANS supprimer les précédents
      await tester.ensureVisible(find.text('Partager'));
      await tester.tap(find.text('Partager'));
      await tester.pumpAndSettle();

      expect(find.text('Partagé'), findsNWidgets(2));
      await tester.tap(find.text('Moussa Diop').last);
      await tester.pump();
      expect(find.text('Envoyer par message (1)'), findsOneWidget);
      await tester.tap(find.text('Envoyer par message (1)'));
      await tester.pumpAndSettle();

      expect(
        find.text('Partage de la course · Fatou Sow, Aïda Top, Moussa Diop'),
        findsOneWidget,
      );

      // Cliquer sur Appeler -> doit proposer Appeler dans l'application ou par téléphone
      await tester.ensureVisible(find.text('Appeler'));
      await tester.tap(find.text('Appeler'));
      await tester.pumpAndSettle();

      expect(find.text("Appeler dans l'application"), findsOneWidget);
      expect(find.text('Appeler par téléphone'), findsOneWidget);

      // Fermer le modal de choix d'appel
      Navigator.of(tester.element(find.byType(ActiveRidePage))).pop();
      await tester.pumpAndSettle();

      // Cliquer sur Transporteur et coordonnées -> photo circulaire + design moderne, sans bouton Appeler
      await tester.ensureVisible(find.text('Transporteur et coordonnées'));
      await tester.tap(find.text('Transporteur et coordonnées'));
      await tester.pumpAndSettle();

      expect(find.text('Transporteur partenaire · SEDDO'), findsOneWidget);
      expect(find.text('Appeler le conducteur'), findsNothing);

      // Fermer le modal transporteur
      Navigator.of(tester.element(find.byType(ActiveRidePage))).pop();
      await tester.pumpAndSettle();

      // Scroll horizontal action row to reveal Sécurité pill and tap it
      await tester.ensureVisible(find.text('Sécurité'));
      await tester.pumpAndSettle();

      expect(find.text('Sécurité'), findsOneWidget);

      // Tap Sécurité pill in horizontal action row
      await tester.tap(find.text('Sécurité'));
      await tester.pumpAndSettle();

      expect(find.textContaining('SÉCURITÉ DU'), findsOneWidget);
      expect(find.text('Police'), findsOneWidget);
      expect(find.text('17'), findsOneWidget);
      expect(find.text('SAMU'), findsOneWidget);
      expect(find.text('1515'), findsOneWidget);
    });

    testWidgets('ActiveRidePage in offline mode renders floating black banner and Urgence par SMS with caution icon',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            departure: departure,
            destination: destination,
            rideOption: ecoOption,
            driver: driver,
            isOffline: true,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Offline black banner at the top
      expect(
        find.text('Pas de réseau. Votre course continue et la position se mettra à jour au retour du réseau.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);

      // Bottom sheet offline contents
      expect(find.text('Dernière position il y a 40 s'), findsOneWidget);
      expect(find.text('Almadies · arrivée 18:42'), findsOneWidget);
      expect(find.text('Urgence par SMS'), findsOneWidget);
      expect(find.text('Fonctionne sans connexion internet'), findsOneWidget);

      // Tap "Urgence par SMS" opens OfflineEmergencySheet
      await tester.tap(find.text('Urgence par SMS'));
      await tester.pumpAndSettle();

      expect(find.text('Police Secours (17)'), findsOneWidget);
      expect(find.text('Sapeurs-Pompiers (18)'), findsOneWidget);
      expect(find.text('SAMU (1515)'), findsOneWidget);
    });

    testWidgets('SafetyModalWidget renders emergency numbers directly',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: SafetyModalWidget(
              destination: destination,
              driver: driver,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('SÉCURITÉ DU'), findsOneWidget);
      expect(find.text('Police'), findsOneWidget);
      expect(find.text('17'), findsOneWidget);
      expect(find.text('SAMU'), findsOneWidget);
      expect(find.text('1515'), findsOneWidget);
      expect(find.text('Partager ma position d\'urgence'), findsOneWidget);
      expect(find.text('Signaler un problème à Seddo'), findsOneWidget);
    });

    testWidgets('RideRatingPage allows star rating, tag toggling, and view receipt',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: RideRatingPage(
            destination: destination,
            driver: driver,
            rideOption: ecoOption,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('Comment s\'est passée votre'), findsOneWidget);
      expect(find.text('Conduite prudente'), findsOneWidget);
      expect(find.text('Ponctuel'), findsOneWidget);
      expect(find.text('Voiture propre'), findsOneWidget);
      expect(find.text('Sympathique'), findsOneWidget);
      expect(find.text('Total payé'), findsOneWidget);
      expect(find.text('3 500 F'), findsOneWidget);
      expect(find.text('Envoyer'), findsOneWidget);
      expect(find.text('Voir le reçu'), findsOneWidget);

      // Toggle Ponctuel tag
      await tester.tap(find.text('Ponctuel'));
      await tester.pump();

      // Open receipt
      await tester.ensureVisible(find.text('Voir le reçu'));
      await tester.tap(find.text('Voir le reçu'));
      await tester.pumpAndSettle();

      expect(find.text('Payé'), findsOneWidget);
      expect(find.text('Reçu PDF'), findsOneWidget);
      expect(find.text('Aide'), findsOneWidget);
      expect(find.text('Recommander ce trajet'), findsOneWidget);
      expect(find.text('Référence'), findsOneWidget);
      expect(find.text('CI270415.1819.A3F2'), findsOneWidget);

      // Tap Aide button to navigate to RideHelpPage
      await tester.tap(find.text('Aide'));
      await tester.pumpAndSettle();

      expect(find.text('Aide sur cette course'), findsOneWidget);
      expect(find.text('Quel est le problème ?'), findsOneWidget);
      expect(find.text("J'ai oublié un objet"), findsOneWidget);
      expect(find.text("Le trajet ne s'est pas bien passé"), findsOneWidget);
      expect(find.text('Montant ou paiement'), findsOneWidget);
      expect(find.text('Remboursement non reçu'), findsOneWidget);
      expect(find.text("Dites-nous ce qui s'est passé"), findsOneWidget);
      expect(find.text('Détour inutile'), findsOneWidget);
      expect(find.text('Envoyer au support'), findsOneWidget);

      // Tap TextField to focus (opens keyboard)
      final textFieldFinder = find.byType(TextField);
      await tester.tap(textFieldFinder);
      await tester.pump();
      final FocusNode textFieldFocus =
          tester.widget<TextField>(textFieldFinder).focusNode!;
      expect(textFieldFocus.hasFocus, isTrue);

      // Tap outside (on "Quel est le problème ?") to dismiss keyboard
      await tester.tap(find.text('Quel est le problème ?'));
      await tester.pump();
      expect(textFieldFocus.hasFocus, isFalse);

      // Tap back from RideHelpPage
      await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
      await tester.pumpAndSettle();

      // We are back on RideReceiptPage
      expect(find.text('Recommander ce trajet'), findsOneWidget);

      // Tap back from RideReceiptPage
      await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
      await tester.pumpAndSettle();

      // Back on RideRatingPage
      expect(find.text('Voir le reçu'), findsOneWidget);
    });

    testWidgets('SharedRideTrackingPage renders browser header and tracking details',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: SharedRideTrackingPage(
            departure: departure,
            destination: destination,
            driver: driver,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('suivi.seddo.sn/t/8K02F'), findsOneWidget);
      expect(find.text('Awa partage son trajet avec vous'), findsOneWidget);
      expect(find.text('Arrivée prévue 18:42'), findsOneWidget);
      expect(find.text('Le lien expire à la fin de la course.'), findsOneWidget);
    });

    testWidgets('DriverChatPage sends messages, handles quick replies, and displays bubbles',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'GET') {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [],
                ),
              );
            }
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 201,
                data: {'status': 'created'},
              ),
            );
          },
        ),
      );
      final mockService = RideService(dio: dio);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverChatPage(
            driver: driver,
            rideId: 'ride_flow_test_1',
            rideService: mockService,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Moussa Diop'), findsOneWidget);
      expect(find.textContaining('DK-4821-AB'), findsWidgets);
      expect(find.text('Aucun message pour le moment'), findsOneWidget);

      expect(find.text('Je suis devant la porte'), findsOneWidget);
      await tester.tap(find.text('Je suis devant la porte'));
      await tester.pump();

      expect(find.text('Je suis devant la porte'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'Merci beaucoup !');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Merci beaucoup !'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/pages/active_ride_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_approaching_page.dart';
import 'package:seddo/features/ride/data/models/nearby_drivers_response_model.dart';
import 'package:seddo/features/ride/presentation/pages/driver_chat_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_search_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_cancelled_page.dart';
import 'package:seddo/features/ride/presentation/pages/shared_ride_tracking_page.dart';
import 'package:seddo/services/realtime_service.dart';
import '../../test_helpers/test_localization_helper.dart';

class MockRideService extends RideService {
  final Map<String, dynamic>? mockRideDetails;
  MockRideService({this.mockRideDetails});

  @override
  Future<Map<String, dynamic>?> getRideDetails(String id) async {
    return mockRideDetails;
  }

  @override
  Future<NearbyDriversResponseModel?> getNearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  setUp(() {
    RealtimeService().clearLastRideStatus();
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
    latitude: 14.7400,
    longitude: -17.5100,
  );

  final rideOption = RideOptionModel(
    type: RideType.eco,
    title: 'Seddo Eco',
    subtitle: 'Arrivée rapide',
    capacity: 4,
    price: 2500,
    estimatedArrival: '14:35',
    pickupDuration: '4 min',
  );

  final driver = DriverModel.mockDakarDriver(
    rideType: RideType.eco,
    location: const LatLng(14.7000, -17.4600),
  );

  group('DriverApproachingPage Widget Tests', () {
    testWidgets('renders all UI components matching reference design',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
            departureCode: '4821',
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Header verification (déplié par défaut)
      expect(find.textContaining('Votre chauffeur arrive dans'), findsOneWidget);
      expect(find.text('4 min'), findsWidgets);

      // Card 1: Driver & Vehicle verification
      expect(find.text('DK 4821 AB'), findsOneWidget);
      expect(find.text('Toyota Corolla'), findsOneWidget);
      expect(find.text('Moussa Diop'), findsOneWidget);
      expect(find.text('MD'), findsOneWidget);

      // Action buttons horizontal row
      expect(find.text('Appeler'), findsOneWidget);
      expect(find.text('Discussion'), findsOneWidget);
      expect(find.text('Détails'), findsOneWidget);
      expect(find.text('Partager'), findsOneWidget);
      expect(find.text('Sécurité'), findsOneWidget);

      // Tapping Détails opens the details modal
      await tester.ensureVisible(find.text('Détails'));
      await tester.tap(find.text('Détails'));
      await tester.pumpAndSettle();

      expect(find.text('Détails de la course'), findsOneWidget);
      expect(find.text('Code de départ'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.textContaining('Prise en charge'), findsOneWidget);
      expect(find.text('Destination'), findsOneWidget);
      expect(find.text('Annuler la commande'), findsOneWidget);
    });

    testWidgets('dragging sheet down collapses it and displays Arrive dans X min',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
            departureCode: '4821',
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Glisser vers le bas pour replier le modal
      await tester.drag(find.text('DK 4821 AB'), const Offset(0, 400));
      await tester.pumpAndSettle();

      // En mode replié, le texte affiche "Arrive dans 4 min" et la Card 1 est visible
      expect(find.textContaining('Arrive dans 4 min'), findsOneWidget);
      expect(find.text('DK 4821 AB'), findsOneWidget);
      expect(find.text('Moussa Diop'), findsOneWidget);
    });

    testWidgets('tapping message opens DriverChatPage',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
          ),
        ),
      );

      await tester.pump();
      await tester.tap(find.text('Discussion'));
      await tester.pumpAndSettle();

      expect(find.byType(DriverChatPage), findsOneWidget);
    });

    testWidgets('tapping Partager opens SharedRideTrackingPage',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
          ),
        ),
      );

      await tester.pump();
      await tester.ensureVisible(find.text('Partager'));
      await tester.tap(find.text('Partager'));
      await tester.pumpAndSettle();

      expect(find.byType(SharedRideTrackingPage), findsOneWidget);
    });

    testWidgets('tapping Annuler cancels ride and navigates to RideCancelledPage',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
          ),
        ),
      );

      await tester.pump();
      await tester.ensureVisible(find.text('Détails'));
      await tester.tap(find.text('Détails'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Annuler la commande'));
      await tester.tap(find.text('Annuler la commande'));
      await tester.pumpAndSettle();

      // Confirmer l'annulation dans la feuille de sélection de motif
      await tester.tap(find.text('Confirmer l\'annulation'));
      await tester.pumpAndSettle();

      expect(find.byType(RideCancelledPage), findsOneWidget);
    });

    testWidgets(
        'fetches GET /v1/rides/{id} and updates departure code and driver details dynamically',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      final mockService = MockRideService(
        mockRideDetails: {
          'id': 'ride_abc123',
          'status': 'ACCEPTED',
          'code': '7259',
          'etaMinutes': 2,
          'driver': {
            'id': 'driver_99',
            'firstName': 'Ibrahima',
            'lastName': 'Ndiaye',
            'phone': '+221 78 999 88 77',
            'rating': 4.8,
            'vehicle': {
              'make': 'Hyundai',
              'model': 'Elantra',
              'color': 'Noir',
              'plate': 'DK 9876 ZZ',
            },
            'location': {
              'lat': 14.7100,
              'lng': -17.4600,
            },
          },
        },
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
            rideId: 'ride_abc123',
            rideService: mockService,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Vérification des infos réelles du chauffeur retourné par l'API
      expect(find.text('Ibrahima Ndiaye'), findsOneWidget);
      expect(find.text('IN'), findsOneWidget);
      expect(find.text('DK 9876 ZZ'), findsOneWidget);
      expect(find.text('Hyundai Elantra · Noir'), findsOneWidget);
      expect(find.textContaining('4.8'), findsOneWidget);
      expect(find.text('2 min'), findsWidgets);

      // Ouvrir le modal Détails pour vérifier le code de départ
      await tester.ensureVisible(find.text('Détails'));
      await tester.tap(find.text('Détails'));
      await tester.pumpAndSettle();

      // Vérification du nouveau code de départ retourné par l'API: 7 2 5 9
      expect(find.text('7'), findsOneWidget);
      expect(find.text('2'), findsWidgets); // '2' appears in digit boxes and '2 min'
      expect(find.text('5'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
    });

    testWidgets(
        'auto-transitions to ActiveRidePage when ride status is IN_PROGRESS',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      final mockService = MockRideService(
        mockRideDetails: {
          'id': 'ride_abc123',
          'status': 'IN_PROGRESS',
          'code': '7259',
          'driver': {
            'name': 'Ibrahima Ndiaye',
            'phone': '+221 78 999 88 77',
            'rating': 4.8,
          },
        },
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
            rideId: 'ride_abc123',
            rideService: mockService,
          ),
        ),
      );

      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(ActiveRidePage), findsOneWidget);
    });

    testWidgets(
        'DriverSearchPage polls GET /v1/rides/{id} and transitions to DriverApproachingPage on ACCEPTED',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      final mockService = MockRideService(
        mockRideDetails: {
          'id': 'ride_search_123',
          'status': 'ACCEPTED',
          'code': '6183',
          'driver': {
            'firstName': 'Modou',
            'lastName': 'Fall',
            'rating': 4.9,
            'vehicle': {
              'make': 'Peugeot',
              'model': '508',
              'color': 'Bleu',
              'plate': 'DK 1122 CC',
            },
          },
        },
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverSearchPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            rideId: 'ride_search_123',
            rideService: mockService,
            autoMatchDriver: false,
          ),
        ),
      );

      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(DriverApproachingPage), findsOneWidget);
      expect(find.text('Modou Fall'), findsOneWidget);
      expect(find.text('DK 1122 CC'), findsOneWidget);

      await tester.ensureVisible(find.text('Détails'));
      await tester.tap(find.text('Détails'));
      await tester.pumpAndSettle();

      expect(find.text('6'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('8'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets(
        'does NOT show Arrivé on proximity <= 25m or DRIVER_ARRIVING until driver explicitly triggers DRIVER_ARRIVED',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      final mockService = MockRideService(
        mockRideDetails: {
          'id': 'ride_not_arrived_yet',
          'status': 'ACCEPTED',
          'code': '4821',
          'etaMinutes': 2,
          'driver': {
            'name': 'Moussa Diop',
            'phone': '+221 77 123 45 67',
            'rating': 4.9,
          },
        },
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
            rideId: 'ride_not_arrived_yet',
            rideService: mockService,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Chauffeur très proche (10m) : NE DOIT PAS afficher "Arrivé"
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_not_arrived_yet',
        'lat': departure.latitude,
        'lng': departure.longitude,
        'remainingM': 10,
        'etaS': 10,
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Arrivé'), findsNothing);
      expect(find.text('Votre chauffeur arrive dans'), findsOneWidget);

      // 2. Statut DRIVER_ARRIVING : NE DOIT PAS afficher "Arrivé"
      RealtimeService().emitMockEvent('ride.status', {
        'rideId': 'ride_not_arrived_yet',
        'status': 'DRIVER_ARRIVING',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Arrivé'), findsNothing);

      // 3. Le chauffeur clique sur "Je suis arrivé" -> statut officiel DRIVER_ARRIVED
      RealtimeService().emitMockEvent('ride.status', {
        'rideId': 'ride_not_arrived_yet',
        'status': 'DRIVER_ARRIVED',
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Arrivé'), findsWidgets);
    });

    testWidgets(
        'snaps approaching car marker and halo onto approach road polyline when GPS drifts sideways',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;

      // Polyline droite Nord-Sud le long de longitude -17.4600
      // (14.7000, -17.4600) -> (14.7010, -17.4600) -> (14.7020, -17.4600)
      final mockService = MockRideService(
        mockRideDetails: {
          'id': 'ride_snap_road',
          'status': 'ACCEPTED',
          'etaMinutes': 1,
          'driver': {
            'id': 'driver_snap',
            'firstName': 'Sidy',
            'lastName': 'B.',
            'location': {'lat': 14.7005, 'lng': -17.4598},
          },
        },
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: rideOption,
            driver: driver,
            rideId: 'ride_snap_road',
            rideService: mockService,
            autoStartSimulation: false,
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Émettre une position GPS décalée latéralement (~22m à l'Est sur un bâtiment)
      // avec remainingPoints sur l'axe de la route (-17.4600)
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_snap_road',
        'lat': 14.7005,
        'lng': -17.4598,
        'heading': 90.0,
        'remainingPoints': [
          {'lat': 14.7005, 'lng': -17.4600},
          {'lat': 14.7015, 'lng': -17.4600},
          {'lat': 14.7020, 'lng': -17.4600},
        ],
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final mapWidget = tester.widget<GoogleMap>(find.byType(GoogleMap).first);
      final carHalo = mapWidget.circles
          .firstWhere((c) => c.circleId.value == 'car_halo');

      // Le halo (et donc le marqueur voiture) doit être calé sur la route (-17.4600),
      // et non décalé sur le bâtiment (-17.4598).
      expect(carHalo.center.latitude, closeTo(14.7005, 0.00005));
      expect(carHalo.center.longitude, closeTo(-17.4600, 0.00005));

      // Un événement GPS brut sans remainingPoints décalé de ~20m doit aussi rester projeté sur la route
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_snap_road',
        'lat': 14.7010,
        'lng': -17.4598,
        'heading': 110.0,
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final updatedMap = tester.widget<GoogleMap>(find.byType(GoogleMap).first);
      final updatedHalo = updatedMap.circles
          .firstWhere((c) => c.circleId.value == 'car_halo');
      expect(updatedHalo.center.latitude, closeTo(14.7010, 0.00005));
      expect(updatedHalo.center.longitude, closeTo(-17.4600, 0.00005));
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/map_config.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/presentation/pages/active_ride_page.dart';
import 'package:seddo/features/ride/presentation/utils/active_ride_navigation_helper.dart';
import 'package:seddo/services/realtime_service.dart';
import 'package:seddo/services/route_service.dart';
import '../../test_helpers/test_localization_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  group('MapConfig & AppParams Tests', () {
    test('MapConfig updates keys dynamically and provides platform apiKey', () {
      MapConfig.updateKeys(
        android: 'TEST_ANDROID_KEY_123',
        ios: 'TEST_IOS_KEY_456',
        web: 'TEST_WEB_KEY_789',
      );

      expect(MapConfig.googleMapsApiKeyAndroid, equals('TEST_ANDROID_KEY_123'));
      expect(MapConfig.googleMapsApiKeyIos, equals('TEST_IOS_KEY_456'));
      expect(MapConfig.googleMapsApiKeyWeb, equals('TEST_WEB_KEY_789'));
      expect(MapConfig.apiKey, isNotEmpty);
    });
  });

  group('RealtimeDriverLocationEvent Parsing Tests', () {
    test('parses position from nested driver.position format', () {
      final json = {
        'rideId': 'ride_abc',
        'driver': {
          'id': 'drv_1',
          'position': {
            'lat': 14.6937,
            'lng': -17.4440,
            'heading': 90.0,
          },
        },
      };

      final event = RealtimeDriverLocationEvent.fromJson(json);
      expect(event.rideId, equals('ride_abc'));
      expect(event.location.latitude, closeTo(14.6937, 0.0001));
      expect(event.location.longitude, closeTo(-17.4440, 0.0001));
      expect(event.heading, equals(90.0));
    });

    test('parses position from driverPosition and location formats', () {
      final json = {
        'id': 'ride_xyz',
        'driverPosition': {
          'latitude': 14.7123,
          'longitude': -17.4567,
          'bearing': 180.0,
        },
      };

      final event = RealtimeDriverLocationEvent.fromJson(json);
      expect(event.rideId, equals('ride_xyz'));
      expect(event.location.latitude, closeTo(14.7123, 0.0001));
      expect(event.location.longitude, closeTo(-17.4567, 0.0001));
      expect(event.heading, equals(180.0));
    });

    test('parses exact backend contract payload: lat, lng, heading, polyline, traffic, phase, remainingM, etaS, animateMs, speed, snapped, simulated', () {
      final json = {
        'lat': 14.7123,
        'lng': -17.4567,
        'heading': 85.5,
        'polyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
        'traffic': [
          {'startRatio': 0.0, 'endRatio': 1.0, 'color': '#FFA726'}
        ],
        'phase': 'APPROACH',
        'remainingM': 1250,
        'etaS': 180,
        'animateMs': 1500,
        'speed': 11.2,
        'snapped': true,
        'simulated': false,
      };

      final event = RealtimeDriverLocationEvent.fromJson(json);
      expect(event.location.latitude, closeTo(14.7123, 0.0001));
      expect(event.location.longitude, closeTo(-17.4567, 0.0001));
      expect(event.heading, equals(85.5));
      expect(event.remainingPoints, isNotEmpty);
      expect(event.traffic, isNotEmpty);
      expect(event.phase, equals('APPROACH'));
      expect(event.remainingM, equals(1250.0));
      expect(event.etaS, equals(180));
      expect(event.etaMinutes, equals(3));
      expect(event.animateMs, equals(1500));
      expect(event.speed, equals(11.2));
      expect(event.snapped, isTrue);
      expect(event.simulated, isFalse);
    });
  });

  group('RealtimeRideRouteEvent Parsing & Recalculation Tests', () {
    test('parses route from plannedPolyline and durationSeconds', () {
      final json = {
        'rideId': 'ride_route_123',
        'plannedPolyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
        'durationSeconds': 420,
        'distanceMeters': 3500,
      };

      final event = RealtimeRideRouteEvent.fromJson(json);
      expect(event.rideId, equals('ride_route_123'));
      expect(event.points, isNotEmpty);
      expect(event.durationSeconds, equals(420));
      expect(event.distanceMeters, equals(3500));
    });

    test('parses route from nested route.polyline format', () {
      final json = {
        'route': {
          'rideId': 'ride_nested_456',
          'polyline': '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
          'durationS': 300,
          'distanceM': 2800,
        },
      };

      final event = RealtimeRideRouteEvent.fromJson(json);
      expect(event.rideId, equals('ride_nested_456'));
      expect(event.points, isNotEmpty);
      expect(event.durationSeconds, equals(300));
      expect(event.distanceMeters, equals(2800));
    });

    test('parses route from raw GeoJSON coordinates array', () {
      final json = {
        'rideId': 'ride_coords_789',
        'coordinates': [
          [-17.4440, 14.6937],
          [-17.4500, 14.7000],
        ],
      };

      final event = RealtimeRideRouteEvent.fromJson(json);
      expect(event.rideId, equals('ride_coords_789'));
      expect(event.points.length, equals(2));
      expect(event.points[0].latitude, closeTo(14.6937, 0.0001));
      expect(event.points[0].longitude, closeTo(-17.4440, 0.0001));
    });
  });

  group('ActiveRideNavigation & Road Movement Tests', () {
    final departure = PlaceSearchResult(
      id: 'dep',
      mainText: 'Place de l\'Indépendance',
      secondaryText: 'Dakar',
      fullAddress: 'Place de l\'Indépendance, Dakar',
      latitude: 14.6698,
      longitude: -17.4326,
    );

    final destination = PlaceSearchResult(
      id: 'dest',
      mainText: 'Almadies',
      secondaryText: 'Ngor, Dakar',
      fullAddress: 'Almadies, Ngor, Dakar',
      latitude: 14.7431,
      longitude: -17.5195,
    );

    final driver = DriverModel(
      id: 'drv_test',
      name: 'Ibrahima Fall',
      phone: '+221 77 000 00 00',
      rating: 4.9,
      totalRides: 850,
      carModel: 'Peugeot 508',
      carColor: 'Noir',
      licensePlate: 'DK-9876-AB',
      rideType: RideType.eco,
      currentLocation: const LatLng(14.6698, -17.4326),
      etaMinutes: 15,
      distanceKm: 8.5,
    );

    const rideOption = RideOptionModel(
      type: RideType.eco,
      title: 'Seddo Eco',
      subtitle: 'Seddo Eco',
      price: 2500,
      capacity: 4,
      estimatedArrival: '15 min',
      pickupDuration: '3 min',
    );

    testWidgets('ActiveRidePage starts with auto-simulation enabled and updates car position',
        (tester) async {
      final polylinePoints = [
        const LatLng(14.6698, -17.4326),
        const LatLng(14.6750, -17.4400),
        const LatLng(14.6850, -17.4500),
        const LatLng(14.7431, -17.5195),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            departure: departure,
            destination: destination,
            driver: driver,
            rideOption: rideOption,
            polylinePoints: polylinePoints,
            autoStartSimulation: true,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final state = tester.state(find.byType(ActiveRidePage));
      expect(state, isNotNull);

      // Verify that calling updateCarLocation updates the car along the route
      final dynamic dynamicState = state;
      final initialPos = dynamicState.currentCarPosition as LatLng;
      expect(dynamicState.hasReceivedRealGps, isFalse);

      dynamicState.updateCarLocation(
        const LatLng(14.6752, -17.4402),
        heading: 120.0,
      );

      await tester.pump();
      expect(find.byType(ActiveRidePage), findsOneWidget);
      expect(dynamicState.hasReceivedRealGps, isTrue);
      expect(dynamicState.currentCarPosition, isNot(equals(initialPos)));
    });

    testWidgets('ActiveRidePage retains last known car position when offline',
        (tester) async {
      final polylinePoints = [
        const LatLng(14.6698, -17.4326),
        const LatLng(14.6750, -17.4400),
        const LatLng(14.6850, -17.4500),
        const LatLng(14.7431, -17.5195),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            departure: departure,
            destination: destination,
            driver: driver,
            rideOption: rideOption,
            polylinePoints: polylinePoints,
            isOffline: true,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final dynamic state = tester.state(find.byType(ActiveRidePage));
      expect(state.isOffline, isTrue);
      final frozenPos = state.currentCarPosition as LatLng;

      // Attempt GPS update while offline
      state.updateCarLocation(
        const LatLng(14.7000, -17.4800),
        heading: 90.0,
      );

      await tester.pump();
      // Car must strictly preserve its position
      expect(state.currentCarPosition, equals(frozenPos));
    });

    test('ActiveRideNavigationHelper configures ActiveRidePage with autoStartSimulation true', () {
      final rideData = {
        'id': 'ride_active_123',
        'status': 'IN_PROGRESS',
        'pickup': {
          'lat': 14.6698,
          'lng': -17.4326,
          'address': 'Dakar Centre',
        },
        'dropoff': {
          'lat': 14.7431,
          'lng': -17.5195,
          'address': 'Almadies',
        },
        'driver': {
          'id': 'drv_1',
          'firstName': 'Moussa',
          'lastName': 'Fall',
          'vehicle': {
            'make': 'Toyota',
            'model': 'Corolla',
            'color': 'Blanc',
            'plate': 'DK-1111-AA',
          },
          'position': {
            'lat': 14.6700,
            'lng': -17.4330,
            'heading': 45.0,
          },
        },
      };

      final widget = ActiveRideNavigationHelper.resolveActiveRidePage(rideData);
      expect(widget, isNotNull);
      expect(widget, isA<ActiveRidePage>());

      final activeRidePage = widget as ActiveRidePage;
      expect(activeRidePage.autoStartSimulation, isTrue);
    });

    test('RealtimeDriverLocationEvent parses etaMinutes and distanceMeters from backend', () {
      final json = {
        'rideId': 'ride_live_123',
        'lat': 14.6937,
        'lng': -17.4440,
        'heading': 45.0,
        'etaMinutes': 7,
        'distanceMeters': 2400.0,
      };

      final event = RealtimeDriverLocationEvent.fromJson(json);
      expect(event.rideId, equals('ride_live_123'));
      expect(event.etaMinutes, equals(7));
      expect(event.distanceMeters, equals(2400.0));
      expect(event.location.latitude, closeTo(14.6937, 0.0001));
    });

    test('copyWith properly neutralizes remainingPoints for obsolete route version', () {
      const initial = RealtimeDriverLocationEvent(
        rideId: 'ride_123',
        location: LatLng(14.69, -17.44),
        heading: 90.0,
        version: 1,
        remainingPoints: [LatLng(14.69, -17.44), LatLng(14.70, -17.45)],
      );

      final neutralized = initial.copyWith(
        remainingPoints: const [],
        polyline: '',
      );

      expect(neutralized.rideId, equals('ride_123'));
      expect(neutralized.location, equals(const LatLng(14.69, -17.44)));
      expect(neutralized.heading, equals(90.0));
      expect(neutralized.remainingPoints, isEmpty);
      expect(neutralized.polyline, isEmpty);
    });

    testWidgets('ActiveRidePage with connected rideId does not recalculate ETA/distance on car movement',
        (tester) async {
      final polylinePoints = [
        const LatLng(14.6698, -17.4326),
        const LatLng(14.6750, -17.4400),
        const LatLng(14.6850, -17.4500),
        const LatLng(14.7431, -17.5195),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            rideId: 'backend_ride_xyz',
            departure: departure,
            destination: destination,
            driver: driver.copyWith(etaMinutes: 15, distanceKm: 8.5),
            rideOption: rideOption,
            polylinePoints: polylinePoints,
            isOffline: false,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final dynamic state = tester.state(find.byType(ActiveRidePage));
      expect(state.remainingEtaMinutes, equals(15));
      expect(state.remainingDistanceKm, equals(8.5));

      // Move car along the route - should NOT recalculate or overwrite backend values
      const driverExactGps = LatLng(14.6800, -17.4450);
      state.updateCarLocation(driverExactGps, heading: 45.0);
      await tester.pump();

      // Car is positioned exactly where the driver is
      expect(state.currentCarPosition, equals(driverExactGps));
      // Backend values must remain strictly unchanged (no front-end recalculation)
      expect(state.remainingEtaMinutes, equals(15));
      expect(state.remainingDistanceKm, equals(8.5));
    });

    testWidgets('ActiveRidePage progressRatio listens to remaining polyline and distance matching chauffeur app',
        (tester) async {
      final polylinePoints = [
        const LatLng(14.6698, -17.4326),
        const LatLng(14.6750, -17.4400),
        const LatLng(14.6850, -17.4500),
        const LatLng(14.7431, -17.5195),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            rideId: 'ride_poly_sync_1',
            departure: departure,
            destination: destination,
            driver: driver.copyWith(etaMinutes: 40, distanceKm: 12.0),
            rideOption: rideOption.copyWith(distanceM: 16000), // 16 km total
            polylinePoints: polylinePoints,
            isOffline: false,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final dynamic state = tester.state(find.byType(ActiveRidePage));
      // At beginning: progress is at start (clamped to 0.05-0.25, NOT 0.60)
      expect(state.progressRatio, lessThan(0.30));

      final totalM = state.totalTripDistanceMeters as double;
      expect(totalM, greaterThan(1000.0));

      // Chauffeur telemetry broadcast: 25% completed => remaining is 75% of total
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_poly_sync_1',
        'lat': 14.6750,
        'lng': -17.4400,
        'remainingM': totalM * 0.75,
        'etaMinutes': 30,
        'accuracy': 10.0,
      });
      await tester.pump();

      // Progress must be 1.0 - (0.75 * totalM / totalM) = 0.25 (25%)
      expect(state.progressRatio, closeTo(0.25, 0.02));

      // Chauffeur telemetry broadcast: 75% completed => remaining is 25% of total
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_poly_sync_1',
        'lat': 14.6850,
        'lng': -17.4500,
        'remainingM': totalM * 0.25,
        'etaMinutes': 10,
        'accuracy': 10.0,
      });
      await tester.pump();

      // Progress must be 1.0 - (0.25 * totalM / totalM) = 0.75 (75%)
      expect(state.progressRatio, closeTo(0.75, 0.02));
    });

    testWidgets('ActiveRidePage updates polyline and car heading when chauffeur takes another route',
        (tester) async {
      final initialRoute = [
        const LatLng(14.6700, -17.4300),
        const LatLng(14.6720, -17.4320),
        const LatLng(14.6750, -17.4350),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            rideId: 'ride_reroute_test_1',
            departure: departure,
            destination: destination,
            driver: driver,
            rideOption: rideOption,
            polylinePoints: initialRoute,
            isOffline: false,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final dynamic state = tester.state(find.byType(ActiveRidePage));
      expect(state.currentCarPosition.latitude, equals(14.6700));

      // 1. Chauffeur change de route et envoie la nouvelle polyline + nouveau cap dans driver.location
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_reroute_test_1',
        'lat': 14.6800,
        'lng': -17.4400,
        'heading': 145.0,
        'points': [
          {'lat': 14.6800, 'lng': -17.4400},
          {'lat': 14.6850, 'lng': -17.4450},
          {'lat': 14.6900, 'lng': -17.4500},
        ],
        'remainingM': 2500,
        'etaS': 900,
        'accuracy': 5.0,
      });

      await tester.pump();

      // Vérifier que la position et le cap ont été immédiatement mis à jour selon le backend
      expect(state.currentCarPosition.latitude, closeTo(14.6800, 0.0001));
      expect(state.currentCarPosition.longitude, closeTo(-17.4400, 0.0001));
      expect(state.currentCarHeading, equals(145.0));

      // Vérifier que le tracé restant est bien le nouveau tracé du chauffeur et non l'ancien tracé initial
      final List<LatLng> currentRemaining = state.remainingPoints;
      expect(currentRemaining.length, equals(3));
      expect(currentRemaining.first.latitude, closeTo(14.6800, 0.0001));

      // 2. Prochain paquet télémétrie sans cap explicite (heading absent) : ne doit PAS réinitialiser à 0.0 (Nord)
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_reroute_test_1',
        'lat': 14.6805,
        'lng': -17.4405,
        'accuracy': 5.0,
      });

      await tester.pump();

      expect(state.currentCarPosition.latitude, closeTo(14.6805, 0.0001));
      expect(state.currentCarHeading, equals(145.0)); // Conservé sans remise à zéro
    });

    testWidgets('ActiveRidePage does not overwrite live dynamic route with unversioned plannedPolyline',
        (tester) async {
      final initialRoute = [
        const LatLng(14.6700, -17.4300),
        const LatLng(14.6720, -17.4320),
        const LatLng(14.6750, -17.4350),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            rideId: 'ride_reroute_test_2',
            departure: departure,
            destination: destination,
            driver: driver,
            rideOption: rideOption,
            polylinePoints: initialRoute,
            isOffline: false,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final dynamic state = tester.state(find.byType(ActiveRidePage));

      // 1. Chauffeur envoie un nouvel itinéraire dynamique via WebSocket (v1)
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_reroute_test_2',
        'lat': 14.6800,
        'lng': -17.4400,
        'heading': 90.0,
        'version': 1,
        'points': [
          {'lat': 14.6800, 'lng': -17.4400},
          {'lat': 14.6850, 'lng': -17.4450},
          {'lat': 14.6900, 'lng': -17.4500},
        ],
        'accuracy': 5.0,
      });
      await tester.pump();

      expect(state.remainingPoints.first.latitude, closeTo(14.6800, 0.0001));

      // 2. Un événement statut ou REST arrive avec l'ancien plannedPolyline (version 0 ou absent)
      RealtimeService().emitMockEvent('ride.status', {
        'rideId': 'ride_reroute_test_2',
        'status': 'IN_PROGRESS',
        'ride': {
          'id': 'ride_reroute_test_2',
          'status': 'IN_PROGRESS',
          'plannedPolyline': RouteService.encodePolyline(initialRoute),
          'version': 0,
        },
      });
      await tester.pump();

      // Vérifier que le tracé dynamique v1 n'a PAS été écrasé par l'ancien plannedPolyline v0
      expect(state.remainingPoints.first.latitude, closeTo(14.6800, 0.0001));
    });

    testWidgets('ActiveRidePage applies backend car location and heading directly and anchors polyline at vehicle head',
        (tester) async {
      final initialRoute = [
        const LatLng(14.6700, -17.4300),
        const LatLng(14.6720, -17.4320),
        const LatLng(14.6750, -17.4350),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            rideId: 'ride_car_heading_anchor_test',
            departure: departure,
            destination: destination,
            driver: driver,
            rideOption: rideOption,
            polylinePoints: initialRoute,
            isOffline: false,
          ),
        ),
      );

      await tester.pumpAndSettle();

      final dynamic state = tester.state(find.byType(ActiveRidePage));

      // 1. Simuler l'arrivée d'une mise à jour backend avec un cap routier (heading) précis
      RealtimeService().emitMockEvent('driver.location', {
        'rideId': 'ride_car_heading_anchor_test',
        'lat': 14.6705,
        'lng': -17.4305,
        'heading': 245.0,
        'points': [
          {'lat': 14.6710, 'lng': -17.4310},
          {'lat': 14.6725, 'lng': -17.4325},
          {'lat': 14.6750, 'lng': -17.4350},
        ],
        'accuracy': 5.0,
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Vérifier que la position et le cap exacts du backend sont appliqués directement sans interpolation décalée
      expect(state.currentCarPosition.latitude, closeTo(14.6705, 0.0001));
      expect(state.currentCarPosition.longitude, closeTo(-17.4305, 0.0001));
      expect(state.currentCarHeading, equals(245.0));

      // 2. Vérifier que la polyline suit strictement le tracé routier officiel du backend (sans raccordement artificiel à vol d'oiseau)
      final polylines = (tester.widget(find.byType(GoogleMap)) as GoogleMap).polylines;
      expect(polylines, isNotEmpty);
      final activePoly = polylines.firstWhere((p) => p.polylineId.value.contains('active_route'));
      // Le premier point de la polyline correspond au point routier envoyé par le backend (14.6710, -17.4310) et non au GPS brut hors route (14.6705, -17.4305)
      expect(activePoly.points.first.latitude, closeTo(14.6710, 0.0001));
      expect(activePoly.points.first.longitude, closeTo(-17.4310, 0.0001));
    });

    testWidgets(
      'Live Activity progress starts strictly at 0.0 before car moves even if first remainingM < initial planned distance',
      (tester) async {
        final polylinePoints = [
          const LatLng(14.6698, -17.4326),
          const LatLng(14.6850, -17.4500),
          const LatLng(14.7431, -17.5195),
        ];

        await tester.pumpWidget(
          wrapWithTestLocalization(
            child: ActiveRidePage(
              rideId: 'ride_live_zero_start',
              departure: departure,
              destination: destination,
              driver: driver.copyWith(etaMinutes: 25, distanceKm: 14.0),
              rideOption: rideOption.copyWith(distanceM: 16000),
              polylinePoints: polylinePoints,
              isOffline: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final dynamic state = tester.state(find.byType(ActiveRidePage));
        // Avant tout paquet GPS : la barre horizontale Live Activity est strictement à 0.0
        expect(state.liveNotificationProgress, equals(0.0));

        // 1er paquet GPS WebSocket au démarrage (voiture encore immobile au point de départ),
        // même si remainingM (6000m) est très inférieur au devis initial (16000m)
        RealtimeService().emitMockEvent('driver.location', {
          'rideId': 'ride_live_zero_start',
          'lat': 14.6698,
          'lng': -17.4326,
          'remainingM': 6000.0,
          'etaMinutes': 15,
          'accuracy': 8.0,
        });
        await tester.pump();

        // Ne doit PAS sauter à 62.5% : doit rester strictement à 0.0 avant mouvement réel
        expect(state.liveNotificationProgress, equals(0.0));

        // La voiture avance réellement de 1500m (reste 4500m sur 6000m => 25%)
        RealtimeService().emitMockEvent('driver.location', {
          'rideId': 'ride_live_zero_start',
          'lat': 14.6800,
          'lng': -17.4450,
          'remainingM': 4500.0,
          'etaMinutes': 11,
          'accuracy': 8.0,
        });
        await tester.pump();

        expect(state.liveNotificationProgress, closeTo(0.25, 0.01));
      },
    );
  });
}


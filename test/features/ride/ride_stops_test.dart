import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/home/presentation/widgets/destination_search_bottom_sheet.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/domain/bloc/ride_stops_bloc.dart';
import 'package:seddo/features/ride/domain/bloc/ride_stops_event.dart';
import 'package:seddo/features/ride/domain/bloc/ride_stops_state.dart';
import 'package:seddo/features/ride/presentation/pages/active_ride_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_approaching_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_booking_page.dart';
import 'package:seddo/features/ride/presentation/utils/active_ride_navigation_helper.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_add_stop_card.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_itinerary_stops_sheet.dart';
import '../../test_helpers/test_localization_helper.dart';

PlaceSearchResult _place(String id, String title, double lat, double lng) {
  return PlaceSearchResult(
    id: id,
    mainText: title,
    secondaryText: 'Dakar, Sénégal',
    fullAddress: '$title, Dakar, Sénégal',
    latitude: lat,
    longitude: lng,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  final departure = _place('dep', 'Rue LIB-238, 1321', 14.7167, -17.4677);
  final destination =
      _place('dest', 'Centre Commercial Khalifa Sall', 14.6710, -17.4340);
  final stop1 = _place('s1', 'Rue LIB-41, 120', 14.7250, -17.4620);
  final stop2 = _place('s2', 'Point E', 14.6960, -17.4560);
  final stop3 = _place('s3', 'Médina', 14.6820, -17.4480);
  final stop4 = _place('s4', 'Plateau', 14.6690, -17.4380);

  group('RideStopsBloc Tests', () {
    test('adds up to 3 stops max, opens itinerary sheet, replaces & removes',
        () async {
      final bloc = RideStopsBloc(
        departure: departure,
        destination: destination,
      );
      addTearDown(bloc.close);

      expect(bloc.state.stops, isEmpty);
      expect(bloc.state.isItinerarySheetOpen, isFalse);
      expect(bloc.state.canAddMoreStops, isTrue);

      bloc.add(RideStopAdded(stop1));
      await pumpEventQueue();
      expect(bloc.state.stops, [stop1]);
      expect(bloc.state.isItinerarySheetOpen, isTrue);
      expect(bloc.state.orderedWaypoints, [departure, stop1, destination]);

      bloc.add(RideStopAdded(stop2));
      bloc.add(RideStopAdded(stop3));
      bloc.add(RideStopAdded(stop4)); // 4th must be ignored (max 3)
      await pumpEventQueue();
      expect(bloc.state.stops, [stop1, stop2, stop3]);
      expect(bloc.state.canAddMoreStops, isFalse);

      // Replace stop #2
      bloc.add(RideStopReplaced(index: 1, stop: stop4));
      await pumpEventQueue();
      expect(bloc.state.stops[1], stop4);

      // Remove stop #1
      bloc.add(const RideStopRemoved(0));
      await pumpEventQueue();
      expect(bloc.state.stops, [stop4, stop3]);
      expect(bloc.state.canAddMoreStops, isTrue);

      // Remove destination promotes last stop (stop3) to destination
      bloc.add(const RideDestinationRemoved());
      await pumpEventQueue();
      expect(bloc.state.destination, stop3);
      expect(bloc.state.stops, [stop4]);

      // Close itinerary sheet -> back to Choose Ride
      bloc.add(const RideItinerarySheetClosed());
      await pumpEventQueue();
      expect(bloc.state.isItinerarySheetOpen, isFalse);
      expect(bloc.state.stops, [stop4]);
    });
  });

  group('RideAddStopCard Widget Tests', () {
    testWidgets('displays neutral Add Stop card and triggers callbacks',
        (tester) async {
      var cardTapped = false;
      var plusTapped = false;

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: RideAddStopCard(
                stops: const [],
                onTap: () => cardTapped = true,
                onPlusTap: () => plusTapped = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ajouter un arrêt'), findsOneWidget);
      expect(
        find.text('Planifier une ou plusieurs haltes sur votre trajet'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('ride_add_stop_plus_button')));
      await tester.pump();
      expect(plusTapped, isTrue);

      await tester.tap(find.text('Ajouter un arrêt'));
      await tester.pump();
      expect(cardTapped, isTrue);
    });

    testWidgets('displays count and stop names when stops exist',
        (tester) async {
      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: RideAddStopCard(
                stops: [stop1, stop2],
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 arrêts ajoutés'), findsOneWidget);
      expect(find.text('Rue LIB-41, 120 • Point E'), findsOneWidget);
    });
  });

  group('RideItineraryStopsSheet Widget Tests', () {
    testWidgets('renders numbered stops, actions, max limit & Terminer button',
        (tester) async {
      int? deletedIndex;
      int? editedIndex;
      var destinationEdited = false;
      var addStopPressed = false;
      var donePressed = false;

      final state = RideStopsState(
        departure: departure,
        destination: destination,
        stops: [stop1],
        isItinerarySheetOpen: true,
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: RideItineraryStopsSheet(
                state: state,
                durationMinutes: 50,
                onDeleteStop: (i) => deletedIndex = i,
                onEditStop: (i) => editedIndex = i,
                onDeleteDestination: () {},
                onEditDestination: () => destinationEdited = true,
                onAddStop: () => addStopPressed = true,
                onDone: () => donePressed = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ITINÉRAIRE'), findsOneWidget);
      expect(find.text('Rue LIB-238, 1321'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Rue LIB-41, 120'), findsOneWidget);
      expect(find.text('Centre Commercial Khalifa Sall'), findsOneWidget);
      expect(find.text('• 50 min.'), findsOneWidget);
      expect(find.text('Ajouter un arrêt'), findsOneWidget);
      expect(find.text('Terminer'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ride_stop_delete_0')));
      await tester.tap(find.byKey(const Key('ride_stop_edit_0')));
      await tester.tap(find.byKey(const Key('ride_destination_edit')));
      await tester.tap(find.byKey(const Key('ride_itinerary_add_stop_button')));
      await tester.tap(find.byKey(const Key('ride_itinerary_done_button')));
      await tester.pump();

      expect(deletedIndex, 0);
      expect(editedIndex, 0);
      expect(destinationEdited, isTrue);
      expect(addStopPressed, isTrue);
      expect(donePressed, isTrue);
    });

    testWidgets('hides Ajouter un arrêt button once 3 stops are reached',
        (tester) async {
      final fullState = RideStopsState(
        departure: departure,
        destination: destination,
        stops: [stop1, stop2, stop3],
        isItinerarySheetOpen: true,
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: RideItineraryStopsSheet(
                state: fullState,
                durationMinutes: 45,
                onDeleteStop: (_) {},
                onEditStop: (_) {},
                onDeleteDestination: () {},
                onEditDestination: () {},
                onAddStop: () {},
                onDone: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ride_itinerary_add_stop_button')), findsNothing);
      expect(find.text('Maximum 3 arrêts atteint'), findsOneWidget);
    });
  });

  group('DestinationSearchBottomSheet Stop Mode', () {
    testWidgets('hides departure row when isStopMode is true', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: const Scaffold(
            body: DestinationSearchBottomSheet(
              initialPickup: 'Rue LIB-238, 1321',
              isStopMode: true,
              stopHintText: 'Ajouter un arrêt',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Departure row must be hidden in stop mode
      expect(find.text('Rue LIB-238, 1321'), findsNothing);
      expect(find.byIcon(Icons.hail_rounded), findsNothing);
      // Single stop TextField is shown with the stop hint
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Ajouter un arrêt'), findsOneWidget);
    });
  });

  group('RideBookingPage Integration', () {
    testWidgets(
        'renders RideAddStopCard below Comment vous trouver ? and above Commander',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: RideBookingPage(
            departure: departure,
            destination: destination,
            showHowToFindYouInitially: false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final landmarkFinder = find.text('Comment vous trouver ?');
      final addStopFinder = find.byKey(const Key('ride_add_stop_card'));
      final orderBtnFinder = find.byKey(const Key('ride_order_button'));

      expect(landmarkFinder, findsOneWidget);
      expect(addStopFinder, findsOneWidget);
      expect(orderBtnFinder, findsOneWidget);

      final landmarkY = tester.getTopLeft(landmarkFinder).dy;
      final addStopY = tester.getTopLeft(addStopFinder).dy;
      final orderBtnY = tester.getTopLeft(orderBtnFinder).dy;

      expect(addStopY, greaterThan(landmarkY));
      expect(orderBtnY, greaterThan(addStopY));
    });
  });

  group('POST /v1/rides/quote Stops Serialization Tests', () {
    test('sends exact stops array in POST /v1/rides/quote and parses response',
        () async {
      Map<String, dynamic>? capturedBody;
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            capturedBody = Map<String, dynamic>.from(options.data as Map);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'distanceM': 8200,
                  'durationS': 1320,
                  'polyline': '',
                  'zone': 'Dakar et banlieue',
                  'stops': [
                    {
                      'lat': 14.7250,
                      'lng': -17.4620,
                      'address': 'Rue LIB-41, 120, Dakar, Sénégal',
                    },
                  ],
                  'options': [
                    {
                      'quoteId': 'quote-with-stops-1',
                      'category': 'ECO',
                      'name': 'Seddo Eco',
                      'seats': 4,
                      'price': 4200,
                      'currency': 'XOF',
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final service = RideService(dio: dio);
      final quote = await service.getQuote(
        departure: departure,
        destination: destination,
        pickupNote: 'En face de la pharmacie',
        stops: [stop1, stop2, stop3, stop4], // must cap at 3
      );

      expect(capturedBody, isNotNull);
      expect(capturedBody!['pickupNote'], 'En face de la pharmacie');
      final sentStops = capturedBody!['stops'] as List;
      expect(sentStops.length, 3);
      expect(sentStops.first, {
        'lat': stop1.latitude,
        'lng': stop1.longitude,
        'address': stop1.fullAddress,
      });

      expect(quote, isNotNull);
      expect(quote!.ecoOption?.quoteId, 'quote-with-stops-1');
      expect(quote.ecoOption?.price, 4200);
      expect(quote.stops.length, 1);
      expect(quote.stops.first.address, 'Rue LIB-41, 120, Dakar, Sénégal');

      // When stops is empty, 'stops' key is omitted
      capturedBody = null;
      await service.getQuote(
        departure: departure,
        destination: destination,
      );
      expect(capturedBody!.containsKey('stops'), isFalse);
    });
  });

  group('Active Ride & Approaching Details Stops Tests', () {
    const testDriver = DriverModel(
      id: 'drv-stops-1',
      name: 'Moussa Diop',
      rating: 4.9,
      totalRides: 85,
      carModel: 'Toyota Corolla',
      carColor: 'Gris',
      licensePlate: 'DK-4521-AB',
      phone: '+221771234567',
      rideType: RideType.eco,
      currentLocation: LatLng(14.7160, -17.4670),
      etaMinutes: 4,
      distanceKm: 1.5,
    );

    const testOption = RideOptionModel(
      type: RideType.eco,
      title: 'Seddo Eco',
      subtitle: '4 min',
      capacity: 4,
      price: 3500,
      estimatedArrival: '16:15',
      pickupDuration: '4 min',
    );

    test('ActiveRideNavigationHelper extracts stops and forwards to ActiveRidePage', () {
      final page = ActiveRideNavigationHelper.resolveActiveRidePage({
        'id': 'ride-99',
        'status': 'IN_PROGRESS',
        'pickup': {'lat': 14.7167, 'lng': -17.4677, 'address': 'Point E, Dakar'},
        'dropoff': {'lat': 14.7449, 'lng': -17.5107, 'address': 'Almadies, Dakar'},
        'stops': [
          {'lat': 14.7250, 'lng': -17.4620, 'address': 'Rue LIB-41, 120, Dakar'},
          {'lat': 14.7310, 'lng': -17.4800, 'address': 'Mermoz, Dakar'},
        ],
      });

      expect(page, isA<ActiveRidePage>());
      final activePage = page as ActiveRidePage;
      expect(activePage.stops.length, 2);
      expect(activePage.stops[0].mainText, 'Rue LIB-41');
      expect(activePage.stops[1].mainText, 'Mermoz');
    });

    testWidgets(
        'DriverApproachingPage Details modal displays stops between Prise en charge and Destination',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            stops: [stop1, stop2],
            rideOption: testOption,
            driver: testDriver,
            autoStartSimulation: false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Open Details modal
      await tester.tap(find.text('Détails'));
      await tester.pumpAndSettle();

      final pickupFinder = find.textContaining('Prise en charge à');
      final stop1Finder = find.byKey(const Key('approaching_details_stop_0'));
      final stop2Finder = find.byKey(const Key('approaching_details_stop_1'));
      final destFinder = find.text('Destination');

      expect(pickupFinder, findsOneWidget);
      expect(stop1Finder, findsOneWidget);
      expect(stop2Finder, findsOneWidget);
      expect(destFinder, findsOneWidget);
      expect(find.text('Arrêt 1'), findsOneWidget);
      expect(find.text('Arrêt 2'), findsOneWidget);

      final pickupY = tester.getTopLeft(pickupFinder).dy;
      final stop1Y = tester.getTopLeft(stop1Finder).dy;
      final stop2Y = tester.getTopLeft(stop2Finder).dy;
      final destY = tester.getTopLeft(destFinder).dy;

      expect(stop1Y, greaterThan(pickupY));
      expect(stop2Y, greaterThan(stop1Y));
      expect(destY, greaterThan(stop2Y));
    });

    testWidgets(
        'ActiveRidePage Details card displays stops between Prise en charge and Destination',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            departure: departure,
            destination: destination,
            stops: [stop1, stop2],
            rideOption: testOption,
            driver: testDriver,
            autoStartSimulation: false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final pickupFinder = find.textContaining('Prise en charge à');
      final stop1Finder = find.byKey(const Key('active_ride_details_stop_0'));
      final stop2Finder = find.byKey(const Key('active_ride_details_stop_1'));
      final destFinder = find.text('Destination');

      expect(pickupFinder, findsOneWidget);
      expect(stop1Finder, findsOneWidget);
      expect(stop2Finder, findsOneWidget);
      expect(destFinder, findsOneWidget);
      expect(find.text('Arrêt 1'), findsOneWidget);
      expect(find.text('Arrêt 2'), findsOneWidget);

      final pickupY = tester.getTopLeft(pickupFinder).dy;
      final stop1Y = tester.getTopLeft(stop1Finder).dy;
      final stop2Y = tester.getTopLeft(stop2Finder).dy;
      final destY = tester.getTopLeft(destFinder).dy;

      expect(stop1Y, greaterThan(pickupY));
      expect(stop2Y, greaterThan(stop1Y));
      expect(destY, greaterThan(stop2Y));
    });

    test(
        'extractStopsFromRideJson handles string coordinates, ordering & nested stops',
        () {
      final stops = ActiveRideNavigationHelper.extractStopsFromRideJson({
        'ride': {
          'id': 'ride-str-coords',
          'stops': [
            {
              'order': 2,
              'lat': '14.6960',
              'lng': '-17.4560',
              'address': 'Point E, Dakar',
            },
            {
              'order': 1,
              'location': {'lat': 14.7250, 'lng': -17.4620},
              'formattedAddress': 'Rue LIB-41, Dakar',
            },
          ],
        },
      });

      expect(stops.length, 2);
      expect(stops[0].mainText, 'Rue LIB-41');
      expect(stops[0].latitude, closeTo(14.7250, 0.0001));
      expect(stops[1].mainText, 'Point E');
      expect(stops[1].latitude, closeTo(14.6960, 0.0001));
    });

    testWidgets(
        'DriverApproachingPage hydrates stops from GET /v1/rides/current when widget.stops is empty',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      RideService.clearActiveRideData();

      final mockDio = Dio();
      mockDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.endsWith('/v1/rides/current')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'ride': {
                      'id': 'ride-hydrate-approaching',
                      'status': 'ACCEPTED',
                      'stops': [
                        {
                          'order': 1,
                          'lat': '14.7250',
                          'lng': '-17.4620',
                          'address': 'Pharmacie Point E, Dakar',
                        },
                      ],
                    },
                  },
                ),
              );
            }
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': 'ride-hydrate-approaching',
                  'status': 'ACCEPTED',
                },
              ),
            );
          },
        ),
      );
      final mockRideService = RideService(dio: mockDio);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DriverApproachingPage(
            departure: departure,
            destination: destination,
            rideOption: testOption,
            driver: testDriver,
            rideId: 'ride-hydrate-approaching',
            rideService: mockRideService,
            autoStartSimulation: false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('approaching_btn_details')));
      await tester.pumpAndSettle();

      final pickupFinder = find.textContaining('Prise en charge à');
      final stop1Finder = find.byKey(const Key('approaching_details_stop_0'));
      final destFinder = find.text('Destination');

      expect(pickupFinder, findsOneWidget);
      expect(stop1Finder, findsOneWidget);
      expect(find.text('Pharmacie Point E'), findsOneWidget);
      expect(destFinder, findsOneWidget);

      expect(
        tester.getTopLeft(stop1Finder).dy,
        greaterThan(tester.getTopLeft(pickupFinder).dy),
      );
      expect(
        tester.getTopLeft(destFinder).dy,
        greaterThan(tester.getTopLeft(stop1Finder).dy),
      );
    });

    testWidgets(
        'ActiveRidePage hydrates stops from GET /v1/rides/current when widget.stops is empty',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      RideService.clearActiveRideData();

      final mockDio = Dio();
      mockDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.endsWith('/v1/rides/current')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'ride': {
                      'id': 'ride-hydrate-active',
                      'status': 'IN_PROGRESS',
                      'stops': [
                        {
                          'order': 1,
                          'lat': 14.7250,
                          'lng': -17.4620,
                          'address': 'Pharmacie Point E, Dakar',
                        },
                      ],
                    },
                  },
                ),
              );
            }
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': 'ride-hydrate-active',
                  'status': 'IN_PROGRESS',
                },
              ),
            );
          },
        ),
      );
      final mockRideService = RideService(dio: mockDio);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActiveRidePage(
            departure: departure,
            destination: destination,
            rideOption: testOption,
            driver: testDriver,
            rideId: 'ride-hydrate-active',
            rideService: mockRideService,
            autoStartSimulation: false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final pickupFinder = find.textContaining('Prise en charge à');
      final stop1Finder = find.byKey(const Key('active_ride_details_stop_0'));
      final destFinder = find.text('Destination');

      expect(pickupFinder, findsOneWidget);
      expect(stop1Finder, findsOneWidget);
      expect(find.text('Pharmacie Point E'), findsOneWidget);
      expect(destFinder, findsOneWidget);

      expect(
        tester.getTopLeft(stop1Finder).dy,
        greaterThan(tester.getTopLeft(pickupFinder).dy),
      );
      expect(
        tester.getTopLeft(destFinder).dy,
        greaterThan(tester.getTopLeft(stop1Finder).dy),
      );
    });
  });
}

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/activity/data/models/activity_item_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/repositories/delivery_repository.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_bloc.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_booking_page.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_itinerary_page.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_order_details_page.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_destination_search_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_order_form_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_order_summary_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_tracking_sheet.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/services/places_service.dart';
import '../../test_helpers/test_localization_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  const pickupLoc = LatLng(14.7167, -17.4677);
  final stop1 = DeliveryStopPoint(
    id: 's1',
    address: 'Marché Hlm',
    location: const LatLng(14.7120, -17.4480),
  );
  final stop2 = DeliveryStopPoint(
    id: 's2',
    address: "Centre D'imagerie Diagnostique",
    location: const LatLng(14.6960, -17.4560),
  );
  final stop3 = DeliveryStopPoint(
    id: 's3',
    address: 'Centre Commercial Khalifa Sall',
    location: const LatLng(14.6710, -17.4340),
  );
  final stop4 = DeliveryStopPoint(
    id: 's4',
    address: 'Plateau',
    location: const LatLng(14.6680, -17.4310),
  );
  final stop5 = DeliveryStopPoint(
    id: 's5',
    address: 'Almadies',
    location: const LatLng(14.7449, -17.5107),
  );

  group('DeliveryBloc Multi-Stops Tests', () {
    test('adds up to 3 intermediate stops + 1 final destination (4 max), updates details, replaces and removes',
        () async {
      final bloc = DeliveryBloc();
      addTearDown(bloc.close);

      expect(bloc.state.stops, isEmpty);
      expect(bloc.state.canAddMoreStops, isTrue);

      bloc.add(DeliveryStopAdded(stop1));
      bloc.add(DeliveryStopAdded(stop2));
      bloc.add(DeliveryStopAdded(stop3));
      bloc.add(DeliveryStopAdded(stop4));
      bloc.add(DeliveryStopAdded(stop5)); // 5th ignored (3 arrêts intermédiaires + 1 destination = 4 max)
      await pumpEventQueue();

      expect(bloc.state.stops.length, 4);
      expect(bloc.state.stops.map((s) => s.address).toList(), [
        'Marché Hlm',
        "Centre D'imagerie Diagnostique",
        'Centre Commercial Khalifa Sall',
        'Plateau',
      ]);
      expect(bloc.state.canAddMoreStops, isFalse);
      expect(bloc.state.hasMultipleStops, isTrue);

      bloc.add(
        DeliveryStopDetailsUpdated(
          index: 1,
          details: const DeliveryAddressDetails(
            address: "Centre D'imagerie Diagnostique",
            comment: 'Sonner au portail',
            contactPhone: '+221770001122',
          ),
        ),
      );
      await pumpEventQueue();
      expect(bloc.state.stops[1].details?.comment, 'Sonner au portail');

      bloc.add(DeliveryStopReplaced(index: 0, stop: stop5));
      await pumpEventQueue();
      expect(bloc.state.stops.first.address, 'Almadies');

      bloc.add(const DeliveryStopRemoved(1));
      await pumpEventQueue();
      expect(bloc.state.stops.length, 3);
      expect(bloc.state.canAddMoreStops, isTrue);
    });
  });

  group('Delivery Multi-Stops UI Tests', () {
    testWidgets(
        'DeliveryBookingPage hides Ajouter un arrêt before destination and shows it after',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await HomeSuggestionsStorage.saveSuggestions(
        const HomeSuggestionsModel(
          recent: [
            RecentSuggestionModel(
              id: 'rec_dest',
              label: 'Marché Hlm',
              address: 'Marché Hlm, Dakar',
              lat: 14.7120,
              lng: -17.4480,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: const DeliveryBookingPage(
            initialOrigin: 'Rue LIB-238, 1321',
            initialOriginLocation: pickupLoc,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('ENVOYER UN COLIS'), findsOneWidget);
      // Caché tant que l'adresse de livraison n'est pas renseignée
      expect(find.byKey(const Key('ride_add_stop_card')), findsNothing);

      // Choisir une adresse de destination via les trajets récents
      await tester.tap(find.text('Adresse de livraison'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('delivery_recent_item_0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Maintenant la carte Ajouter un arrêt est bien visible
      expect(find.byKey(const Key('ride_add_stop_card')), findsOneWidget);
      expect(find.text('Ajouter un arrêt'), findsOneWidget);
    });

    testWidgets(
        'DeliveryOrderFormModal displays 3 numbered intermediate stops (1, 2, 3) + final Destination and pills',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: DeliveryOrderFormModal(
              pickupAddress: 'Rue LIB-238, 1321',
              destinationAddress: stop4.address,
              pickupLocation: pickupLoc,
              destinationLocation: stop4.location,
              initialStops: [stop1, stop2, stop3, stop4],
              deliveryType: 'moto',
              estimatedPrice: 1800,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Express'), findsOneWidget);
      expect(find.text('Rue LIB-238, 1321'), findsOneWidget);
      expect(find.text('Marché Hlm'), findsOneWidget);
      expect(find.text("Centre D'imagerie Diagnostique"), findsOneWidget);
      expect(find.text('Centre Commercial Khalifa Sall'), findsOneWidget);
      expect(find.text('Plateau'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Destination'), findsOneWidget);
      expect(find.byKey(const Key('delivery_form_add_address_button')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_form_itinerary_button')),
          findsOneWidget);
    });

    testWidgets(
        'DeliveryOrderDetailsPage renders De + numbered stops 1, 2, 3 with Commentaire & Contact',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DeliveryOrderDetailsPage(
            pickupAddress: 'Rue LIB-238, 1321',
            destinationAddress: stop3.address,
            pickupLocation: pickupLoc,
            destinationLocation: stop3.location,
            initialStops: [stop1, stop2, stop3],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('De'), findsOneWidget);
      expect(find.text('Rue LIB-238, 1321'), findsOneWidget);
      expect(find.byKey(const Key('delivery_details_stop_section_0')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_details_stop_section_1')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_details_stop_section_2')),
          findsOneWidget);
      expect(find.text('Marché Hlm'), findsOneWidget);
      expect(find.text("Centre D'imagerie Diagnostique"), findsOneWidget);
      expect(find.text('Centre Commercial Khalifa Sall'), findsOneWidget);
    });

    testWidgets(
        'DeliveryItineraryPage displays 3 intermediate stops (1, 2, 3) + final Destination, enforces max 3 stops, and deletes a stop',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DeliveryItineraryPage(
            pickupLocation: pickupLoc,
            pickupAddress: 'Rue LIB-238, 1321',
            destinationLocation: stop4.location,
            destinationAddress: stop4.address,
            initialStops: [stop1, stop2, stop3, stop4],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Itinéraire'), findsOneWidget);
      expect(find.text('Maximum 3 arrêts atteint'), findsOneWidget);
      expect(find.byKey(const Key('delivery_itinerary_stop_row_0')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_itinerary_stop_row_1')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_itinerary_stop_row_2')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_itinerary_stop_row_3')),
          findsOneWidget);
      expect(find.text('Arrêt 1'), findsOneWidget);
      expect(find.text('Arrêt 2'), findsOneWidget);
      expect(find.text('Arrêt 3'), findsOneWidget);
      expect(find.text('Destination'), findsOneWidget);

      // Delete stop #2
      await tester.tap(find.byKey(const Key('delivery_itinerary_delete_stop_1')));
      await tester.pumpAndSettle();

      expect(find.text("Centre D'imagerie Diagnostique"), findsNothing);
      expect(find.byKey(const Key('delivery_itinerary_add_stop_button')),
          findsOneWidget);
    });

    testWidgets(
        'DeliveryDestinationSearchModal displays Trajets récents and selects a recent stop',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await HomeSuggestionsStorage.saveSuggestions(
        const HomeSuggestionsModel(
          recent: [
            RecentSuggestionModel(
              id: 'rec_1',
              label: 'Marché Hlm',
              address: 'Marché Hlm, Dakar',
              lat: 14.7120,
              lng: -17.4480,
            ),
            RecentSuggestionModel(
              id: 'rec_2',
              label: 'Point E',
              address: 'Rue PE 24, Dakar',
              lat: 14.6960,
              lng: -17.4560,
            ),
          ],
        ),
      );

      PlaceSearchResult? picked;
      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    picked = await DeliveryDestinationSearchModal.show(
                      context,
                      placesService: PlacesService(),
                      pickupLocation: pickupLoc,
                      title: 'Ajouter un arrêt',
                    );
                  },
                  child: const Text('Ouvrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ouvrir'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Ajouter un arrêt'), findsOneWidget);
      expect(find.text('Trajets récents'), findsOneWidget);
      expect(find.text('Marché Hlm'), findsOneWidget);
      expect(find.text('Point E'), findsOneWidget);

      await tester.tap(find.byKey(const Key('delivery_recent_item_0')));
      await tester.pumpAndSettle();

      expect(picked, isNotNull);
      expect(picked!.mainText, 'Marché Hlm');
      expect(picked!.latitude, 14.7120);
    });

    test('DeliveryService.requestQuote sends stops and parses backend stops & polyline',
        () async {
      Map<String, dynamic>? capturedRequestBody;
      final dio = Dio(BaseOptions(baseUrl: 'https://seddo-api.innov.sn'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            capturedRequestBody = Map<String, dynamic>.from(options.data as Map);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'distanceM': 11723,
                  'durationS': 741,
                  'polyline': 'autxA|pniB??SSgAhAeAfAo@p@q@',
                  'traffic': [],
                  'pickup': {
                    'lat': 14.6928,
                    'lng': -17.4467,
                    'address': 'Place de l’Indépendance, Plateau',
                  },
                  'stops': [
                    {
                      'lat': 14.7120,
                      'lng': -17.4480,
                      'address': 'Marché Hlm',
                    },
                  ],
                  'dropoff': {
                    'lat': 14.7449,
                    'lng': -17.5107,
                    'address': 'Almadies',
                  },
                  'expiresAt': '2026-12-30T10:02:30.418Z',
                  'maxWeightKg': 10,
                  'options': [
                    {
                      'quoteId': 'a38be696-57d2-45f2-86c6-7ff11ea69e6a',
                      'category': 'EXPRESS',
                      'name': 'Express Moto',
                      'courier': 'ANY',
                      'fromPrice': 1440,
                      'currency': 'XOF',
                      'pickupEtaS': 509,
                      'delays': [
                        {
                          'delay': 'ASAP',
                          'label': 'Dès que possible',
                          'price': 1620,
                          'pickupBy': '2026-12-30T10:06:08.240Z',
                          'deliverBy': '2026-12-30T10:18:29.240Z',
                        },
                      ],
                      'options': {
                        'doorToDoorFee': 100,
                        'insulatedBagFee': 200,
                      },
                      'surcharges': [],
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final service = DeliveryService(dio: dio);
      final quote = await service.requestQuote(
        pickup: const LatLng(14.6928, -17.4467),
        dropoff: const LatLng(14.7449, -17.5107),
        pickupAddress: 'Place de l’Indépendance, Plateau',
        dropoffAddress: 'Almadies',
        stops: [stop1],
      );

      expect(capturedRequestBody, isNotNull);
      expect(capturedRequestBody!['stops'], isA<List>());
      final sentStops = capturedRequestBody!['stops'] as List;
      expect(sentStops.length, 1);
      expect(sentStops.first['address'], 'Marché Hlm');
      expect(sentStops.first['lat'], 14.7120);
      expect(sentStops.first['lng'], -17.4480);

      expect(quote.stops.length, 1);
      expect(quote.stops.first.address, 'Marché Hlm');
      expect(quote.polylinePoints.length, greaterThanOrEqualTo(2));
      expect(quote.motoOption?.fromPrice, 1440);
      expect(quote.motoOption?.delays.first.price, 1620);
      expect(quote.maxWeightKg, 10);
    });

    test('DeliveryOrderModel and ActivityRideItem parse delivery stops', () {
      final order = DeliveryOrderModel.fromJson({
        'ride': {
          'id': 'deliv-1',
          'ref': 'SD-2001',
          'status': 'ACCEPTED',
          'service': 'DELIVERY',
          'category': 'EXPRESS',
          'categoryName': 'Express Moto',
          'pickup': {
            'lat': 14.6928,
            'lng': -17.4467,
            'address': 'Plateau',
          },
          'dropoff': {
            'lat': 14.7449,
            'lng': -17.5107,
            'address': 'Almadies',
          },
          'stops': [
            {
              'lat': 14.7120,
              'lng': -17.4480,
              'address': 'Marché Hlm',
            },
            {
              'lat': 14.6960,
              'lng': -17.4560,
              'address': 'Point E',
            },
          ],
          'price': 1620,
          'currency': 'XOF',
        },
      });

      expect(order.stops.length, 2);
      expect(order.stops[0].address, 'Marché Hlm');
      expect(order.stops[1].address, 'Point E');

      final activityItem = ActivityRideItem.fromBackendSummary({
        'id': 'deliv-1',
        'ref': 'SD-2001',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS',
        'pickup': {
          'lat': 14.6928,
          'lng': -17.4467,
          'address': 'Plateau',
        },
        'dropoff': {
          'lat': 14.7449,
          'lng': -17.5107,
          'address': 'Almadies',
        },
        'delivery': {
          'stops': [
            {
              'lat': 14.7120,
              'lng': -17.4480,
              'address': 'Marché Hlm',
            },
          ],
        },
        'price': 1620,
        'createdAt': '2026-12-30T10:00:00.000Z',
      });

      expect(activityItem.isDelivery, isTrue);
      expect(activityItem.stops.length, 1);
      expect(activityItem.stops.first.mainText, 'Marché Hlm');
    });

    testWidgets(
        'DeliveryTrackingSheet at step Recherche (step 1) displays ALL intermediate stops and DeliveryOrderSummaryModal displays them',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const trackingStops = [
        RideStopQuoteModel(
          lat: 14.7120,
          lng: -17.4480,
          address: 'Marché Hlm',
        ),
        RideStopQuoteModel(
          lat: 14.6960,
          lng: -17.4560,
          address: "Centre D'imagerie Diagnostique",
        ),
        RideStopQuoteModel(
          lat: 14.6710,
          lng: -17.4340,
          address: 'Centre Commercial Khalifa Sall',
        ),
      ];

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: const Scaffold(
            body: SingleChildScrollView(
              child: DeliveryTrackingSheet(
                pickupAddress: 'Place de l’Indépendance, Plateau',
                destinationAddress: 'Almadies',
                stops: trackingStops,
                pickupPhone: '+221770000001',
                destinationPhone: '+221770000002',
                price: 1620,
                initialStep: 1,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Arrêts intermédiaires'), findsOneWidget);
      expect(find.byKey(const Key('delivery_tracking_stop_0')), findsOneWidget);
      expect(find.byKey(const Key('delivery_tracking_stop_1')), findsOneWidget);
      expect(find.byKey(const Key('delivery_tracking_stop_2')), findsOneWidget);
      expect(find.text('Arrêt 1'), findsOneWidget);
      expect(find.text('Arrêt 2'), findsOneWidget);
      expect(find.text('Arrêt 3'), findsOneWidget);
      expect(find.text('Marché Hlm'), findsOneWidget);
      expect(find.text("Centre D'imagerie Diagnostique"), findsOneWidget);
      expect(find.text('Centre Commercial Khalifa Sall'), findsOneWidget);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: DeliveryOrderSummaryModal(
              pickupAddress: 'Place de l’Indépendance, Plateau',
              destinationAddress: 'Almadies',
              stops: trackingStops,
              serviceClass: 'Express Moto',
              orderDate: DateTime(2026, 12, 30, 10, 0),
              price: 1620,
              paymentMethod: 'Espèces',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
          find.byKey(const Key('delivery_summary_stops_section')), findsOneWidget);
      expect(find.byKey(const Key('delivery_summary_stop_0')), findsOneWidget);
      expect(find.byKey(const Key('delivery_summary_stop_1')), findsOneWidget);
      expect(find.text('Marché Hlm'), findsOneWidget);
      expect(find.text("Centre D'imagerie Diagnostique"), findsOneWidget);
    });

    testWidgets(
        'DeliveryItineraryPage requests backend quote polyline with all intermediate stops before ordering',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      Map<String, dynamic>? capturedBody;
      final dio = Dio(BaseOptions(baseUrl: 'https://seddo-api.innov.sn'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            capturedBody = Map<String, dynamic>.from(options.data as Map);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'distanceM': 15200,
                  'durationS': 900,
                  'polyline': 'autxA|pniB??SSgAhAeAfAo@p@q@',
                  'traffic': [],
                  'pickup': {
                    'lat': pickupLoc.latitude,
                    'lng': pickupLoc.longitude,
                    'address': 'Rue LIB-238, 1321',
                  },
                  'stops': [
                    {
                      'lat': stop1.location.latitude,
                      'lng': stop1.location.longitude,
                      'address': stop1.address,
                    },
                    {
                      'lat': stop2.location.latitude,
                      'lng': stop2.location.longitude,
                      'address': stop2.address,
                    },
                    {
                      'lat': stop3.location.latitude,
                      'lng': stop3.location.longitude,
                      'address': stop3.address,
                    },
                  ],
                  'dropoff': {
                    'lat': stop4.location.latitude,
                    'lng': stop4.location.longitude,
                    'address': stop4.address,
                  },
                  'expiresAt': '2026-12-30T11:02:30.418Z',
                  'maxWeightKg': 10,
                  'options': [],
                },
              ),
            );
          },
        ),
      );

      final bloc = DeliveryBloc(
        repository: DeliveryRepository(service: DeliveryService(dio: dio)),
      );
      addTearDown(bloc.close);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DeliveryItineraryPage(
            pickupLocation: pickupLoc,
            pickupAddress: 'Rue LIB-238, 1321',
            destinationLocation: stop4.location,
            destinationAddress: stop4.address,
            initialStops: [stop1, stop2, stop3, stop4],
            deliveryBloc: bloc,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(capturedBody, isNotNull);
      expect(capturedBody!['stops'], isA<List>());
      final sentStops = capturedBody!['stops'] as List;
      expect(sentStops.length, 3);
      expect(sentStops[0]['address'], 'Marché Hlm');
      expect(sentStops[1]['address'], "Centre D'imagerie Diagnostique");
      expect(sentStops[2]['address'], 'Centre Commercial Khalifa Sall');
      expect((capturedBody!['dropoff'] as Map)['address'], 'Plateau');
    });

    testWidgets(
        'DeliveryBookingPage renders backend polyline and stop markers from GET /v1/deliveries/current',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int currentCalls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://seddo-api.innov.sn'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('/v1/deliveries/current')) {
              currentCalls++;
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'ride': {
                      'id': 'active-deliv-99',
                      'ref': 'SD-2099',
                      'status': 'SEARCHING',
                      'service': 'DELIVERY',
                      'category': 'EXPRESS',
                      'categoryName': 'Express Moto',
                      'plannedPolyline': 'autxA|pniB??SSgAhAeAfAo@p@q@',
                      'plannedTraffic': [],
                      'pickup': {
                        'lat': pickupLoc.latitude,
                        'lng': pickupLoc.longitude,
                        'address': 'Rue LIB-238, 1321',
                      },
                      'dropoff': {
                        'lat': stop4.location.latitude,
                        'lng': stop4.location.longitude,
                        'address': stop4.address,
                      },
                      'stops': [
                        {
                          'lat': stop1.location.latitude,
                          'lng': stop1.location.longitude,
                          'address': stop1.address,
                        },
                        {
                          'lat': stop2.location.latitude,
                          'lng': stop2.location.longitude,
                          'address': stop2.address,
                        },
                        {
                          'lat': stop3.location.latitude,
                          'lng': stop3.location.longitude,
                          'address': stop3.address,
                        },
                      ],
                      'price': 2100,
                      'currency': 'XOF',
                    },
                  },
                ),
              );
              return;
            }
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {'drivers': [], 'count': 0},
              ),
            );
          },
        ),
      );

      final repo = DeliveryRepository(service: DeliveryService(dio: dio));
      final bloc = DeliveryBloc(repository: repo);
      addTearDown(bloc.close);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DeliveryBookingPage(
            deliveryBloc: bloc,
            deliveryRepository: repo,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(currentCalls, greaterThanOrEqualTo(1));

      final mapWidget = tester.widget<GoogleMap>(find.byType(GoogleMap));
      expect(mapWidget.polylines, isNotEmpty);
      expect(mapWidget.polylines.first.points.length, greaterThanOrEqualTo(2));

      final markerIds = mapWidget.markers.map((m) => m.markerId.value).toSet();
      expect(markerIds, contains('delivery_pickup_marker'));
      expect(markerIds, contains('delivery_destination_marker'));
      expect(markerIds, contains('delivery_stop_marker_1'));
      expect(markerIds, contains('delivery_stop_marker_2'));
      expect(markerIds, contains('delivery_stop_marker_3'));
    });
  });
}

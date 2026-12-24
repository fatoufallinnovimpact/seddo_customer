import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_bloc.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_booking_page.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_itinerary_page.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_order_details_page.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_destination_search_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_order_form_modal.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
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

  group('DeliveryBloc Multi-Stops Tests', () {
    test('adds up to 3 stops max, updates details, replaces and removes',
        () async {
      final bloc = DeliveryBloc();
      addTearDown(bloc.close);

      expect(bloc.state.stops, isEmpty);
      expect(bloc.state.canAddMoreStops, isTrue);

      bloc.add(DeliveryStopAdded(stop1));
      bloc.add(DeliveryStopAdded(stop2));
      bloc.add(DeliveryStopAdded(stop3));
      bloc.add(DeliveryStopAdded(stop4)); // 4th ignored (max 3)
      await pumpEventQueue();

      expect(bloc.state.stops.length, 3);
      expect(bloc.state.stops.map((s) => s.address).toList(), [
        'Marché Hlm',
        "Centre D'imagerie Diagnostique",
        'Centre Commercial Khalifa Sall',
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

      bloc.add(DeliveryStopReplaced(index: 0, stop: stop4));
      await pumpEventQueue();
      expect(bloc.state.stops.first.address, 'Plateau');

      bloc.add(const DeliveryStopRemoved(1));
      await pumpEventQueue();
      expect(bloc.state.stops.length, 2);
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
        'DeliveryOrderFormModal displays numbered destinations 1, 2, 3 and pills',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: Scaffold(
            body: DeliveryOrderFormModal(
              pickupAddress: 'Rue LIB-238, 1321',
              destinationAddress: stop3.address,
              pickupLocation: pickupLoc,
              destinationLocation: stop3.location,
              initialStops: [stop1, stop2, stop3],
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
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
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
        'DeliveryItineraryPage displays 1, 2, 3, enforces max 3, and deletes a stop',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: DeliveryItineraryPage(
            pickupLocation: pickupLoc,
            pickupAddress: 'Rue LIB-238, 1321',
            destinationLocation: stop3.location,
            destinationAddress: stop3.address,
            initialStops: [stop1, stop2, stop3],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Itinéraire'), findsOneWidget);
      expect(find.text('Maximum 3 adresses atteint'), findsOneWidget);
      expect(find.byKey(const Key('delivery_itinerary_stop_row_0')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_itinerary_stop_row_1')),
          findsOneWidget);
      expect(find.byKey(const Key('delivery_itinerary_stop_row_2')),
          findsOneWidget);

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
  });
}

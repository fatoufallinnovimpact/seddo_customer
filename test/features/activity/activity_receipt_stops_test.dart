import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/activity/data/models/activity_item_model.dart';
import 'package:seddo/features/activity/data/repositories/activity_repository.dart';
import 'package:seddo/features/activity/domain/bloc/activity_bloc.dart';
import 'package:seddo/features/activity/domain/bloc/activity_event.dart';
import 'package:seddo/features/activity/presentation/pages/activity_page.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/pages/ride_receipt_page.dart';
import '../../test_helpers/test_localization_helper.dart';

class _FakeActivityRepository implements ActivityRepository {
  final ActivityRideItem recentRide;
  final List<ActivityRideItem> pastRides;
  final List<ActivityRefundItem> refunds;

  _FakeActivityRepository({
    required this.recentRide,
    required this.pastRides,
    required this.refunds,
  });

  @override
  bool get isUsingRemoteData => true;

  @override
  Future<List<ActivityRideItem>> getRidesHistory({int limit = 50}) async =>
      [recentRide, ...pastRides];

  @override
  Future<ActivityRideItem?> getRideDetails(String id) async => recentRide;

  @override
  Future<ActivitySummary> getSummary({
    List<ActivityRideItem>? rides,
    List<ActivityRefundItem>? refunds,
  }) async =>
      const ActivitySummary(
        paidRidesCount: 2,
        totalSpentFormatted: '6 500 F',
        totalRefundedFormatted: '3 200 F',
        refundPaymentAccount: 'Orange Money',
      );

  @override
  Future<ActivityRideItem?> getRecentRide({List<ActivityRideItem>? rides}) async =>
      recentRide;

  @override
  Future<List<ActivityRideItem>> getPastRides({
    List<ActivityRideItem>? allRides,
    int page = 1,
    int pageSize = 3,
  }) async =>
      page == 1 ? pastRides : const [];

  @override
  Future<int> getTotalPastRidesCount({List<ActivityRideItem>? allRides}) async =>
      pastRides.length;

  @override
  Future<List<ActivityRefundItem>> getRefunds({
    List<ActivityRideItem>? rides,
  }) async =>
      refunds;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  const dep = PlaceSearchResult(
    id: 'dep',
    mainText: 'Sacré-Cœur 3',
    secondaryText: 'Dakar',
    fullAddress: 'Sacré-Cœur 3, Dakar',
    latitude: 14.7167,
    longitude: -17.4677,
  );
  const stop1 = PlaceSearchResult(
    id: 's1',
    mainText: 'Point E',
    secondaryText: 'Dakar',
    fullAddress: 'Point E, Dakar',
    latitude: 14.6960,
    longitude: -17.4560,
  );
  const stop2 = PlaceSearchResult(
    id: 's2',
    mainText: 'Mermoz',
    secondaryText: 'Dakar',
    fullAddress: 'Mermoz, Dakar',
    latitude: 14.7090,
    longitude: -17.4750,
  );
  const dest = PlaceSearchResult(
    id: 'dest',
    mainText: 'Almadies',
    secondaryText: 'Dakar',
    fullAddress: 'Almadies, Dakar',
    latitude: 14.7431,
    longitude: -17.5186,
  );

  group('Activity & Receipt Stops Tests', () {
    test(
        'ActivityRideItem & ActivityRefundItem parse stops from backend payloads',
        () {
      final summary = ActivityRideItem.fromBackendSummary({
        'id': 'ride-sum-1',
        'ref': 'SD-9001',
        'status': 'COMPLETED',
        'category': 'ECO',
        'price': 3500,
        'distanceM': 7200,
        'pickup': {
          'address': 'Sacré-Cœur 3, Dakar',
          'lat': 14.7167,
          'lng': -17.4677,
        },
        'dropoff': {
          'address': 'Almadies, Dakar',
          'lat': 14.7431,
          'lng': -17.5186,
        },
        'stops': [
          {'order': 1, 'address': 'Point E, Dakar', 'lat': 14.696, 'lng': -17.456},
          {'order': 2, 'address': 'Mermoz, Dakar', 'lat': 14.709, 'lng': -17.475},
        ],
      });

      expect(summary.stops.length, 2);
      expect(summary.stops[0].mainText, 'Point E');
      expect(summary.stops[1].mainText, 'Mermoz');

      final detail = ActivityRideItem.fromBackendDetail({
        'id': 'ride-det-1',
        'ref': 'SD-9002',
        'status': 'COMPLETED',
        'category': 'CONFORT',
        'price': 5000,
        'distanceM': 8500,
        'pickup': {'address': 'Plateau, Dakar', 'lat': 14.67, 'lng': -17.43},
        'dropoff': {'address': 'Ngor, Dakar', 'lat': 14.75, 'lng': -17.51},
        'stops': [
          {'order': 1, 'address': 'Médina, Dakar', 'lat': 14.682, 'lng': -17.448},
        ],
      });

      expect(detail.stops.length, 1);
      expect(detail.stops.first.mainText, 'Médina');

      final refund = ActivityRefundItem.fromBackend(
        {
          'id': 'ref-1',
          'rideId': 'ride-sum-1',
          'amount': 3500,
          'status': 'SUCCESS',
          'reason': 'NO_DRIVER',
        },
        associatedRide: summary,
      );

      expect(refund.effectiveStops.length, 2);
      expect(refund.effectiveStops[0].mainText, 'Point E');
    });

    testWidgets(
        'ActivityPage displays stops between departure and arrival in Courses & Remboursements and adds numbered stop markers on map',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final recentRide = ActivityRideItem(
        id: 'ride_recent_stops',
        title: 'Almadies',
        subtitle: 'Moussa · 7,8 km',
        price: 3500,
        priceText: '3 500 F',
        status: 'Terminée',
        dateTag: 'Aujourd\'hui · 14:20',
        dateText: 'Aujourd\'hui',
        departureTime: '14:20',
        arrivalTime: '14:42',
        durationText: '22 min',
        distanceText: '7,8 km',
        departure: dep,
        destination: dest,
        stops: const [stop1, stop2],
        orangeRef: 'SD-101',
        isRecentWithMap: true,
      );

      final pastRide = ActivityRideItem(
        id: 'ride_past_stops',
        title: 'Almadies',
        subtitle: 'Hier · 10:00 · 5,0 km',
        price: 3000,
        priceText: '3 000 F',
        status: 'Annulée',
        dateTag: 'Hier · 10:00',
        dateText: 'Hier',
        departureTime: '10:00',
        arrivalTime: '10:15',
        durationText: '15 min',
        distanceText: '5,0 km',
        departure: dep,
        destination: dest,
        stops: const [stop1],
        orangeRef: 'SD-102',
        isCancelled: true,
        isRefunded: true,
      );

      final refundItem = ActivityRefundItem(
        id: 'refund_with_stops',
        title: 'Almadies',
        subtitle: 'Hier · Aucun chauffeur',
        amountText: '+3 000 F',
        status: 'Remboursée',
        associatedRide: pastRide,
        rideId: pastRide.id,
        stops: const [stop1],
      );

      final bloc = ActivityBloc(
        repository: _FakeActivityRepository(
          recentRide: recentRide,
          pastRides: [pastRide],
          refunds: [refundItem],
        ),
      )..add(const ActivityLoadInitialEvent());
      addTearDown(bloc.close);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActivityPage(activityBloc: bloc),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // 1. Recent card shows stops between departure and destination
      expect(find.byKey(const Key('activity_recent_stop_0')), findsOneWidget);
      expect(find.byKey(const Key('activity_recent_stop_1')), findsOneWidget);
      expect(find.text('Point E'), findsWidgets);
      expect(find.text('Mermoz'), findsOneWidget);

      // 2. Preview GoogleMap has numbered stop markers
      final previewMap = tester.widget<GoogleMap>(find.byType(GoogleMap).first);
      final markerIds =
          previewMap.markers.map((m) => m.markerId.value).toSet();
      expect(markerIds, contains('preview_origin'));
      expect(markerIds, contains('preview_stop_1'));
      expect(markerIds, contains('preview_stop_2'));
      expect(markerIds, contains('preview_destination'));

      // 3. Past ride tile also shows stops
      expect(
        find.byKey(const Key('activity_past_ride_stops_ride_past_stops')),
        findsOneWidget,
      );

      // 4. Switch to Remboursements tab and verify stops on refund card
      bloc.add(const ActivityChangeTabEvent(ActivityTab.remboursements));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('activity_refund_stops_refund_with_stops')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('activity_refund_stop_refund_with_stops_0')),
        findsOneWidget,
      );
    });

    testWidgets(
        'RideReceiptPage displays stops between departure and arrival and numbered stop markers on map (including via GET /v1/rides/{id})',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockDio = Dio();
      mockDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'id': 'ride-receipt-stops-1',
                  'ref': 'SD-8888',
                  'status': 'COMPLETED',
                  'category': 'ECO',
                  'price': 3500,
                  'distanceM': 7800,
                  'durationS': 1320,
                  'pickup': {
                    'address': 'Sacré-Cœur 3, Dakar',
                    'lat': 14.7167,
                    'lng': -17.4677,
                  },
                  'dropoff': {
                    'address': 'Almadies, Dakar',
                    'lat': 14.7431,
                    'lng': -17.5186,
                  },
                  'stops': [
                    {
                      'order': 1,
                      'address': 'Point E, Dakar',
                      'lat': 14.6960,
                      'lng': -17.4560,
                    },
                    {
                      'order': 2,
                      'address': 'Mermoz, Dakar',
                      'lat': 14.7090,
                      'lng': -17.4750,
                    },
                  ],
                },
              ),
            );
          },
        ),
      );
      final mockRideService = RideService(dio: mockDio);

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: RideReceiptPage(
            rideId: 'ride-receipt-stops-1',
            rideService: mockRideService,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Verify stops appear vertically between departure and destination
      final depFinder = find.text('Sacré-Cœur 3');
      final stop1Finder = find.byKey(const Key('receipt_stop_0'));
      final stop2Finder = find.byKey(const Key('receipt_stop_1'));
      final destFinder = find.text('Almadies');

      expect(depFinder, findsOneWidget);
      expect(stop1Finder, findsOneWidget);
      expect(stop2Finder, findsOneWidget);
      expect(destFinder, findsOneWidget);
      expect(find.text('Arrêt 1'), findsOneWidget);
      expect(find.text('Arrêt 2'), findsOneWidget);
      expect(find.text('Point E'), findsOneWidget);
      expect(find.text('Mermoz'), findsOneWidget);

      final depY = tester.getTopLeft(depFinder).dy;
      final stop1Y = tester.getTopLeft(stop1Finder).dy;
      final stop2Y = tester.getTopLeft(stop2Finder).dy;
      final destY = tester.getTopLeft(destFinder).dy;

      expect(stop1Y, greaterThan(depY));
      expect(stop2Y, greaterThan(stop1Y));
      expect(destY, greaterThan(stop2Y));

      // Verify numbered stop markers on GoogleMap
      final receiptMap = tester.widget<GoogleMap>(find.byType(GoogleMap).first);
      final markerIds =
          receiptMap.markers.map((m) => m.markerId.value).toSet();
      expect(markerIds, contains('receipt_departure'));
      expect(markerIds, contains('receipt_stop_1'));
      expect(markerIds, contains('receipt_stop_2'));
      expect(markerIds, contains('receipt_destination'));
    });
  });
}

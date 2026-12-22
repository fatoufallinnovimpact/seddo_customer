import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/home/presentation/pages/home_page.dart';
import 'home_page_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Service cards layout strictly satisfies height alignment requirement',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(createHomeScreen());
    await tester.pump(const Duration(milliseconds: 600));

    final livraisonFinder = find.byKey(const ValueKey('home_service_card_livraison'));
    final transportFinder = find.byKey(const ValueKey('home_service_card_transpo'));
    final courseFinder = find.byKey(const ValueKey('home_service_card_course'));

    expect(livraisonFinder, findsOneWidget);
    expect(transportFinder, findsOneWidget);
    expect(courseFinder, findsOneWidget);

    final livraisonRect = tester.getRect(livraisonFinder);
    final transportRect = tester.getRect(transportFinder);
    final courseRect = tester.getRect(courseFinder);

    // 1. Top of Livraison card matches Top of Courses card
    expect(livraisonRect.top, closeTo(courseRect.top, 0.5));

    // 2. Bottom of Transport card matches Bottom of Courses card
    expect(transportRect.bottom, closeTo(courseRect.bottom, 0.5));

    // 3. Combined height of left cards + gap equals height of Courses card
    final leftTotalHeight = transportRect.bottom - livraisonRect.top;
    final courseHeight = courseRect.height;
    expect(leftTotalHeight, closeTo(courseHeight, 0.5));

    await tester.pumpAndSettle();
  });

  group('HomePage active card estimated clock labels', () {
    test('resolveActiveDeliveryEstimatedTimeLabel uses backend deliverBy and live ETA during IN_PROGRESS', () {
      final baseNow = DateTime(2026, 12, 22, 12, 30);
      final deliverAt = DateTime(2026, 12, 22, 12, 55);

      final searchingOrder = DeliveryOrderModel(
        id: 'del-1',
        ref: 'SD-2001',
        status: 'SEARCHING',
        category: 'EXPRESS',
        categoryName: 'Express Moto',
        deliverBy: deliverAt,
        durationS: 900,
      );
      expect(
        HomePage.resolveActiveDeliveryEstimatedTimeLabel(searchingOrder, now: baseNow),
        equals('Livraison vers 12:55'),
      );

      final inProgressOrder = DeliveryOrderModel(
        id: 'del-1',
        ref: 'SD-2001',
        status: 'IN_PROGRESS',
        category: 'EXPRESS_CAR',
        categoryName: 'Express Voiture',
        deliverBy: deliverAt,
        durationS: 900,
      );
      expect(
        HomePage.resolveActiveDeliveryEstimatedTimeLabel(
          inProgressOrder,
          liveEtaMin: 12,
          now: baseNow,
        ),
        equals('Livraison vers 12:42'),
      );
    });

    test('resolveActiveRideEstimatedTimeLabel uses backend arrival timestamp or durations', () {
      final baseNow = DateTime(2026, 12, 22, 14, 00);

      // 1. Explicit backend timestamp
      final explicitArrival = DateTime(2026, 12, 22, 14, 25).toIso8601String();
      expect(
        HomePage.resolveActiveRideEstimatedTimeLabel(
          {'status': 'IN_PROGRESS', 'estimatedArrivalAt': explicitArrival},
          now: baseNow,
        ),
        equals('Arrivée vers 14:25'),
      );

      // 2. Active trip with live route remaining duration (15 min)
      expect(
        HomePage.resolveActiveRideEstimatedTimeLabel(
          {
            'status': 'IN_PROGRESS',
            'durationS': 1200,
            'route': {'durationS': 900},
          },
          now: baseNow,
        ),
        equals('Arrivée vers 14:15'),
      );

      // 3. Approaching driver: 5 min approach + 20 min trip = 25 min -> 14:25
      expect(
        HomePage.resolveActiveRideEstimatedTimeLabel(
          {
            'status': 'ACCEPTED',
            'durationS': 1200,
            'route': {'durationS': 300},
          },
          now: baseNow,
        ),
        equals('Arrivée vers 14:25'),
      );
    });
  });
}

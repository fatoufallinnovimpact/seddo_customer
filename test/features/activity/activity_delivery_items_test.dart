import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/activity/data/models/activity_item_model.dart';
import 'package:seddo/features/activity/domain/bloc/activity_bloc.dart';
import 'package:seddo/features/activity/domain/bloc/activity_state.dart';
import 'package:seddo/features/activity/presentation/pages/activity_page.dart';
import '../../test_helpers/test_localization_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  group('Activity delivery parsing & display', () {
    test('fromBackendSummary detects delivery moto, delivery car, and VTC rides', () {
      final motoDelivery = ActivityRideItem.fromBackendSummary({
        'id': 'del-moto-1',
        'ref': 'SD-1711',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS',
        'categoryName': 'Express Moto',
        'price': 900,
        'distanceM': 5019,
        'pickup': {'lat': 14.7262, 'lng': -17.4905, 'address': 'Point E'},
        'dropoff': {'lat': 14.7449, 'lng': -17.5107, 'address': 'Almadies'},
      });

      final carDelivery = ActivityRideItem.fromBackendSummary({
        'id': 'del-car-1',
        'ref': 'SD-1712',
        'status': 'NO_DRIVER',
        'service': 'DELIVERY',
        'category': 'EXPRESS_CAR',
        'categoryName': 'Express Voiture',
        'price': 2700,
        'distanceM': 6200,
        'pickup': {'lat': 14.7262, 'lng': -17.4905, 'address': 'Plateau'},
        'dropoff': {'lat': 14.7449, 'lng': -17.5107, 'address': 'Aéroport AIBD'},
      });

      final normalRide = ActivityRideItem.fromBackendSummary({
        'id': 'ride-eco-1',
        'ref': 'SD-1713',
        'status': 'COMPLETED',
        'service': 'RIDE',
        'category': 'ECO',
        'price': 2500,
        'distanceM': 4500,
        'pickupAddress': 'Point E',
        'dropoffAddress': 'Mermoz',
      });

      expect(motoDelivery.isDelivery, isTrue);
      expect(motoDelivery.isDeliveryMoto, isTrue);
      expect(motoDelivery.isDeliveryCar, isFalse);
      expect(motoDelivery.iconType, ActivityRideIconType.deliveryMoto);
      expect(motoDelivery.deliveryBadgeLabel, 'Livraison moto');

      expect(carDelivery.isDelivery, isTrue);
      expect(carDelivery.isDeliveryCar, isTrue);
      expect(carDelivery.isDeliveryMoto, isFalse);
      expect(carDelivery.iconType, ActivityRideIconType.deliveryCar);
      expect(carDelivery.deliveryBadgeLabel, 'Livraison voiture');
      expect(carDelivery.status, 'Sans coursier');

      expect(normalRide.isDelivery, isFalse);
      expect(normalRide.iconType, ActivityRideIconType.car);
    });

    test('ActivityRideItem uses real backend driver rating (including 0.0, never fake 4.8/4.9)', () {
      final zeroRatingSummary = ActivityRideItem.fromBackendSummary({
        'id': 'ride-zero-1',
        'ref': 'SD-4001',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS',
        'price': 900,
        'driver': {
          'firstName': 'Ibrahima',
          'lastName': 'Ndiaye',
          'rating': 0,
        },
      });
      expect(zeroRatingSummary.driver?.rating, equals(0.0));

      final missingRatingDetail = ActivityRideItem.fromBackendDetail({
        'id': 'ride-null-1',
        'ref': 'SD-4002',
        'status': 'COMPLETED',
        'service': 'RIDE',
        'category': 'ECO',
        'price': 1500,
        'driver': {
          'firstName': 'Moussa',
          'lastName': 'Diop',
          'rating': null,
        },
      });
      expect(missingRatingDetail.driver?.rating, equals(0.0));

      final realRatingDetail = ActivityRideItem.fromBackendDetail({
        'id': 'ride-real-1',
        'ref': 'SD-4003',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS',
        'price': 1200,
        'driver': {
          'firstName': 'Awa',
          'lastName': 'Sall',
          'rating': 4.7,
        },
      });
      expect(realRatingDetail.driver?.rating, equals(4.7));
    });

    testWidgets(
        'ActivityPage displays Livraison moto / Livraison voiture badges and matching SVGs',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final motoDelivery = ActivityRideItem.fromBackendSummary({
        'id': 'del-moto-1',
        'ref': 'SD-1711',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS',
        'categoryName': 'Express Moto',
        'price': 900,
        'distanceM': 5019,
        'pickupAddress': 'Point E',
        'dropoffAddress': 'Almadies',
      });

      final carDelivery = ActivityRideItem.fromBackendSummary({
        'id': 'del-car-1',
        'ref': 'SD-1712',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS_CAR',
        'categoryName': 'Express Voiture',
        'price': 2700,
        'distanceM': 6200,
        'pickupAddress': 'Plateau',
        'dropoffAddress': 'Sacré-Coeur',
      });

      final bloc = ActivityBloc();
      addTearDown(bloc.close);
      bloc.emit(
        ActivityLoadedState(
          currentTab: ActivityTab.courses,
          summary: const ActivitySummary(
            paidRidesCount: 2,
            totalSpentFormatted: '3 600 F',
            totalRefundedFormatted: '0',
            refundPaymentAccount: '+221 77 000 00 00',
          ),
          recentRide: null,
          pastRides: [motoDelivery, carDelivery],
          refunds: const [],
        ),
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActivityPage(activityBloc: bloc),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Livraison moto'), findsOneWidget);
      expect(find.text('Livraison voiture'), findsOneWidget);

      final svgAssets = tester
          .widgetList<SvgPicture>(find.byType(SvgPicture))
          .map((w) => (w.bytesLoader as SvgAssetLoader).assetName)
          .toList();

      expect(
        svgAssets.where((a) => a == AppConstants.assetActivityDeliveryBoxIcon).length,
        equals(2),
      );
    });

    testWidgets(
        'ActivityPage Remboursements tab displays box.svg for delivery refunds (moto & car) and keeps standard icon for VTC',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final motoDelivery = ActivityRideItem.fromBackendSummary({
        'id': 'del-moto-ref-1',
        'ref': 'SD-1801',
        'status': 'CANCELLED',
        'service': 'DELIVERY',
        'category': 'EXPRESS',
        'categoryName': 'Express Moto',
        'price': 900,
        'pickupAddress': 'Point E',
        'dropoffAddress': 'Almadies',
      });

      final deliveryRefund = ActivityRefundItem.fromBackend(
        {
          'id': 'ref-del-1',
          'rideId': 'del-moto-ref-1',
          'rideRef': 'SD-1801',
          'amount': 900,
          'status': 'SUCCESS',
          'reason': 'NO_DRIVER',
        },
        associatedRide: motoDelivery,
      );

      final carDeliveryRefund = ActivityRefundItem.fromBackend({
        'id': 'ref-del-2',
        'rideId': 'del-car-ref-2',
        'rideRef': 'SD-1802',
        'service': 'DELIVERY',
        'category': 'EXPRESS_CAR',
        'amount': 2700,
        'status': 'SUCCESS',
        'reason': 'CANCELLED_BY_CLIENT',
      });

      final vtcRefund = ActivityRefundItem.fromBackend({
        'id': 'ref-vtc-1',
        'rideId': 'ride-vtc-1',
        'rideRef': 'SD-1803',
        'service': 'RIDE',
        'category': 'ECO',
        'amount': 1500,
        'status': 'SUCCESS',
        'reason': 'NO_DRIVER',
      });

      expect(deliveryRefund.isDeliveryRefund, isTrue);
      expect(carDeliveryRefund.isDeliveryRefund, isTrue);
      expect(vtcRefund.isDeliveryRefund, isFalse);

      final bloc = ActivityBloc();
      addTearDown(bloc.close);
      bloc.emit(
        ActivityLoadedState(
          currentTab: ActivityTab.remboursements,
          summary: const ActivitySummary(
            paidRidesCount: 0,
            totalSpentFormatted: '0 F',
            totalRefundedFormatted: '5 100 F',
            refundPaymentAccount: '+221 77 000 00 00',
          ),
          recentRide: null,
          pastRides: const [],
          refunds: [deliveryRefund, carDeliveryRefund, vtcRefund],
        ),
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActivityPage(activityBloc: bloc),
        ),
      );
      await tester.pumpAndSettle();

      final svgAssets = tester
          .widgetList<SvgPicture>(find.byType(SvgPicture))
          .map((w) => (w.bytesLoader as SvgAssetLoader).assetName)
          .toList();

      expect(
        svgAssets.where((a) => a == AppConstants.assetActivityDeliveryBoxIcon).length,
        equals(2),
      );
      expect(find.byIcon(Icons.currency_exchange_rounded), findsOneWidget);
    });

    testWidgets(
        'Recent delivery map card shows Express Moto or Express Voiture icon badge on top right without text label',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final recentMoto = ActivityRideItem.fromBackendSummary({
        'id': 'del-recent-moto',
        'ref': 'SD-1901',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS',
        'categoryName': 'Express Moto',
        'price': 900,
        'pickupAddress': 'Point E',
        'dropoffAddress': 'Almadies',
      });

      final recentCar = ActivityRideItem.fromBackendSummary({
        'id': 'del-recent-car',
        'ref': 'SD-1902',
        'status': 'COMPLETED',
        'service': 'DELIVERY',
        'category': 'EXPRESS_CAR',
        'categoryName': 'Express Voiture',
        'price': 2700,
        'pickupAddress': 'Plateau',
        'dropoffAddress': 'Sacré-Coeur',
      });

      final bloc = ActivityBloc();
      addTearDown(bloc.close);

      // 1. Recent Express Moto delivery
      bloc.emit(
        ActivityLoadedState(
          currentTab: ActivityTab.courses,
          summary: const ActivitySummary(
            paidRidesCount: 1,
            totalSpentFormatted: '900 F',
            totalRefundedFormatted: '0',
            refundPaymentAccount: '+221 77 000 00 00',
          ),
          recentRide: recentMoto,
          pastRides: const [],
          refunds: const [],
        ),
      );

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: ActivityPage(activityBloc: bloc),
        ),
      );
      await tester.pumpAndSettle();

      final motoSvgAssets = tester
          .widgetList<SvgPicture>(find.byType(SvgPicture))
          .map((w) => (w.bytesLoader as SvgAssetLoader).assetName)
          .toList();
      expect(motoSvgAssets, contains(AppConstants.assetActivityDeliveryMotoIcon));
      expect(find.text('Livraison moto'), findsNothing);

      // 2. Switch recent ride to Express Voiture delivery
      bloc.emit(
        ActivityLoadedState(
          currentTab: ActivityTab.courses,
          summary: const ActivitySummary(
            paidRidesCount: 1,
            totalSpentFormatted: '2 700 F',
            totalRefundedFormatted: '0',
            refundPaymentAccount: '+221 77 000 00 00',
          ),
          recentRide: recentCar,
          pastRides: const [],
          refunds: const [],
        ),
      );
      await tester.pumpAndSettle();

      final carImageAssets = tester
          .widgetList<Image>(find.byType(Image))
          .map((w) => w.image)
          .whereType<AssetImage>()
          .map((img) => img.assetName)
          .toList();
      expect(carImageAssets, contains(AppConstants.assetDeliveryCarLikaImage));
      expect(find.text('Livraison voiture'), findsNothing);
    });
  });
}

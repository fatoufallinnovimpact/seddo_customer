import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_tracking_sheet.dart';
import 'package:seddo/features/ride/data/models/ride_share_result_model.dart';
import 'package:seddo/features/ride/presentation/widgets/active_ride_offline_banner.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_share_modal.dart';
import '../../test_helpers/test_localization_helper.dart';
import 'dart:typed_data';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: child),
      ),
    );
  }

  DeliveryOrderModel makeOrder({
    required String status,
    required String category,
    required String categoryName,
  }) {
    return DeliveryOrderModel.fromJson({
      'id': 'order-1',
      'ref': 'SD-2026',
      'status': status,
      'category': category,
      'categoryName': categoryName,
      'service': 'DELIVERY',
      'price': 3420,
      'currency': 'XOF',
      'delivery': {
        'delay': 'ASAP',
        'handover': 'ENTRANCE',
        'insulatedBag': false,
        'code': '9367',
      },
      'payment': {
        'method': 'CASH',
        'status': 'TO_PAY_DRIVER',
        'amount': 3420,
      },
    });
  }

  testWidgets(
      'Renders new tracker header, 5 steps, moto SVGs and Détails/Partager cards while searching',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final motoOrder = makeOrder(
      status: 'SEARCHING',
      category: 'EXPRESS',
      categoryName: 'Express Moto',
    );

    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E, Dakar',
          destinationAddress: 'Almadies, Dakar',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 3420,
          paymentMethod: 'Espèces',
          order: motoOrder,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Recherche d'un coursier"), findsOneWidget);
    expect(
      find.text('Nous recherchons un coursier à proximité'),
      findsOneWidget,
    );

    // 5 step labels
    expect(find.text('Validé'), findsOneWidget);
    expect(find.text('Recherche'), findsOneWidget);
    expect(find.text('Collecte'), findsOneWidget);
    expect(find.text('En route'), findsOneWidget);
    expect(find.text('Livré'), findsOneWidget);

    // Action cards
    expect(find.text('Détails'), findsOneWidget);
    expect(find.text('Partager'), findsOneWidget);

    // Moto SVG icons loaded (and not car icons)
    final svgAssets = tester
        .widgetList<SvgPicture>(find.byType(SvgPicture))
        .map((w) => (w.bytesLoader as SvgAssetLoader).assetName)
        .toList();

    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerRadarIcon));
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerTimerIcon));
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerCheckIcon));
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerMotoIcon));
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerParcelIcon));
    expect(
      svgAssets,
      contains(AppConstants.assetDeliveryTrackerMotoMovingIcon),
    );
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerDeliveredIcon));
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerDetailsIcon));
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerShareIcon));
    expect(svgAssets, isNot(contains(AppConstants.assetDeliveryTrackerCarIcon)));
  });

  testWidgets('Switches dynamically to car SVGs for Express Voiture orders',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final carOrder = makeOrder(
      status: 'SEARCHING',
      category: 'EXPRESS_CAR',
      categoryName: 'Express Voiture',
    );

    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E, Dakar',
          destinationAddress: 'Almadies, Dakar',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 3420,
          paymentMethod: 'Espèces',
          order: carOrder,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final svgAssets = tester
        .widgetList<SvgPicture>(find.byType(SvgPicture))
        .map((w) => (w.bytesLoader as SvgAssetLoader).assetName)
        .toList();

    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerCarIcon));
    expect(svgAssets, contains(AppConstants.assetDeliveryTrackerCarMovingIcon));
    expect(
      svgAssets,
      isNot(contains(AppConstants.assetDeliveryTrackerMotoIcon)),
    );
    expect(
      svgAssets,
      isNot(contains(AppConstants.assetDeliveryTrackerMotoMovingIcon)),
    );
  });

  testWidgets(
      'Advances stepper & UI automatically on real-time status updates (SEARCHING -> ACCEPTED -> IN_PROGRESS -> COMPLETED)',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    double currentProgressWidth() {
      final fill = tester.widget<AnimatedFractionallySizedBox>(
        find.byType(AnimatedFractionallySizedBox),
      );
      return fill.widthFactor ?? 0.0;
    }

    // 1. SEARCHING -> step 2 active (25%)
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 3420,
          order: makeOrder(
            status: 'SEARCHING',
            category: 'EXPRESS_CAR',
            categoryName: 'Express Voiture',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(currentProgressWidth(), closeTo(0.25, 0.001));
    expect(find.text('Détails'), findsOneWidget);

    // 2. ACCEPTED via WebSocket -> step 3 active (50%), driver actions shown
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 3420,
          liveEtaMinutes: 6,
          order: makeOrder(
            status: 'ACCEPTED',
            category: 'EXPRESS_CAR',
            categoryName: 'Express Voiture',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(currentProgressWidth(), closeTo(0.50, 0.001));
    expect(find.text('Prise en charge dans ≈6 min'), findsOneWidget);
    expect(find.text('Appeler\nle coursier'), findsOneWidget);

    // 3. IN_PROGRESS via WebSocket -> step 4 active (75%)
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 3420,
          liveEtaMinutes: 9,
          order: makeOrder(
            status: 'IN_PROGRESS',
            category: 'EXPRESS_CAR',
            categoryName: 'Express Voiture',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(currentProgressWidth(), closeTo(0.75, 0.001));
    expect(find.text('Colis récupéré · livraison ≈9 min'), findsOneWidget);
    // Le bouton Annuler la commande est masqué dès que la livraison est IN_PROGRESS
    expect(find.text('Annuler la commande'), findsNothing);

    // 4. COMPLETED via WebSocket -> step 5 (100%) & Terminer button
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 3420,
          order: makeOrder(
            status: 'COMPLETED',
            category: 'EXPRESS_CAR',
            categoryName: 'Express Voiture',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(currentProgressWidth(), closeTo(1.0, 0.001));
    expect(find.text('Livraison terminée'), findsOneWidget);
    expect(find.text('Terminer'), findsOneWidget);

    // Sur Livraison terminée (COMPLETED), les 5 étapes y compris "Livré" sont cochées en check ✓
    final completedCheckIcons = tester
        .widgetList<SvgPicture>(find.byType(SvgPicture))
        .map((w) => (w.bytesLoader as SvgAssetLoader).assetName)
        .where((name) => name == AppConstants.assetDeliveryTrackerCheckIcon)
        .length;
    expect(completedCheckIcons, 5);
  });

  testWidgets(
      'Renders real driver name, real rating stars, new SVG icons and triggers onRateDriver',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));

    final acceptedOrder = DeliveryOrderModel.fromJson({
      'id': 'del-real-driver-1',
      'ref': 'SD-2001',
      'status': 'ACCEPTED',
      'category': 'EXPRESS',
      'categoryName': 'Express Moto',
      'service': 'DELIVERY',
      'price': 1500,
      'currency': 'XOF',
      'driver': {
        'id': 'drv-1',
        'firstName': 'Moussa',
        'lastName': 'Sall',
        'phone': '+221771234567',
        'ratingAvg': 3.5,
        'vehicle': {'plate': 'DK-8899-AB', 'model': 'Yamaha'},
      },
      'delivery': {
        'delay': 'ASAP',
        'handover': 'ENTRANCE',
        'code': '4412',
      },
      'payment': {
        'method': 'CASH',
        'status': 'TO_PAY_DRIVER',
        'amount': 1500,
      },
    });

    // Vérifier que DeliveryOrderModel.fromJson extrait le vrai nom et la vraie note (pas "Chauffeur Seddo")
    expect(acceptedOrder.driver, isNotNull);
    expect(acceptedOrder.driver!.name, 'Moussa Sall');
    expect(acceptedOrder.driver!.rating, 3.5);

    int? submittedRating;

    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 1500,
          liveEtaMinutes: 5,
          order: acceptedOrder,
          onRateDriver: (r) => submittedRating = r,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Moussa Sall'), findsOneWidget);
    expect(find.text('Chauffeur Seddo'), findsNothing);
    expect(find.text('3.5'), findsOneWidget);
    expect(find.text('DK-8899-AB'), findsOneWidget);
    expect(find.text('Appeler\nle coursier'), findsOneWidget);
    expect(find.text('Chat avec\nle coursier'), findsOneWidget);
    expect(find.text('Partager'), findsOneWidget);

    final acceptedSvgs = tester
        .widgetList<SvgPicture>(find.byType(SvgPicture))
        .map((w) => (w.bytesLoader as SvgAssetLoader).assetName)
        .toList();

    expect(acceptedSvgs, contains(AppConstants.assetDeliveryDriverCallIcon));
    expect(acceptedSvgs, contains(AppConstants.assetDeliveryDriverChatIcon));
    expect(acceptedSvgs, contains(AppConstants.assetDeliveryDriverShareIcon));
    expect(acceptedSvgs, contains(AppConstants.assetDeliveryDriverStarFilledIcon));
    // Pas d'étoiles de notation tant que la livraison n'est pas terminée
    expect(
      acceptedSvgs,
      isNot(contains(AppConstants.assetDeliveryDriverStarEmptyIcon)),
    );

    // Une fois la livraison terminée (COMPLETED), les 5 étoiles de notation apparaissent avant "Terminer"
    final completedOrder = acceptedOrder.copyWith(status: 'COMPLETED');
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 1500,
          liveEtaMinutes: 0,
          order: completedOrder,
          onRateDriver: (r) => submittedRating = r,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final emptyStarFinder = find.byWidgetPredicate(
      (w) =>
          w is SvgPicture &&
          (w.bytesLoader as SvgAssetLoader).assetName ==
              AppConstants.assetDeliveryDriverStarEmptyIcon,
    );
    expect(emptyStarFinder, findsNWidgets(5));

    // Taper la 5e étoile met à jour le badge sur "Excellent" et déclenche onRateDriver(5)
    await tester.tap(emptyStarFinder.last);
    await tester.pumpAndSettle();

    expect(submittedRating, 5);
    expect(find.text('Excellent'), findsOneWidget);
  });

  testWidgets(
      'Displays real 0.0 driver rating (never fake 4.9/5.0) and pre-cached avatar on frame 0',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(DriverAvatarHelper.clearCache);

    const photoPath = '/v1/rides/del-zero-rating/driver/photo';
    DriverAvatarHelper.setCached(
      photoPath,
      Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]),
    );

    final zeroRatingOrder = DeliveryOrderModel.fromJson({
      'ride': {
        'id': 'del-zero-rating',
        'ref': 'SD-2002',
        'status': 'ACCEPTED',
        'category': 'EXPRESS',
        'categoryName': 'Express Moto',
        'service': 'DELIVERY',
        'price': 900,
        'currency': 'XOF',
        'driver': {
          'id': 'drv-new',
          'firstName': 'Ibrahima',
          'lastName': 'Ndiaye',
          'phone': '+221770000000',
          'rating': 0,
          'photoUrl': photoPath,
        },
        'delivery': {
          'delay': 'ASAP',
          'handover': 'ENTRANCE',
          'code': '9120',
        },
        'payment': {
          'method': 'CASH',
          'status': 'TO_PAY_DRIVER',
          'amount': 900,
        },
      },
    });

    expect(zeroRatingOrder.driver, isNotNull);
    expect(zeroRatingOrder.driver!.rating, 0.0);

    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 900,
          liveEtaMinutes: 4,
          order: zeroRatingOrder,
        ),
      ),
    );
    // Frame 0 : photo déjà en mémoire sans flash d'initiales
    await tester.pump();

    expect(find.text('Ibrahima Ndiaye'), findsOneWidget);
    expect(find.text('0.0'), findsOneWidget);
    expect(find.text('4.9'), findsNothing);
    expect(find.text('5.0'), findsNothing);
    expect(find.text('Nouveau'), findsNothing);
    expect(find.text('Décevant'), findsNothing);
    expect(find.byKey(const ValueKey('driver_avatar_memory')), findsOneWidget);
  });

  testWidgets(
      'Tapping Partager calls backend share endpoint (POST /v1/rides/{id}/share) and opens RideShareModal with real URL',
      (tester) async {
    await initTestLocalization();
    await tester.binding.setSurfaceSize(const Size(430, 932));

    bool shareCalled = false;
    const backendShareUrl = 'https://seddo-api.innov.sn/v1/share/tok_del_999';

    final order = makeOrder(
      status: 'ACCEPTED',
      category: 'EXPRESS',
      categoryName: 'Express Moto',
    );

    await tester.pumpWidget(
      wrapWithTestLocalization(
        child: Scaffold(
          body: SingleChildScrollView(
            child: DeliveryTrackingSheet(
              pickupAddress: 'Point E',
              destinationAddress: 'Almadies',
              pickupPhone: '+221771112233',
              destinationPhone: '+221774445566',
              price: 1500,
              order: order,
              onShareOrder: ({String? contactName, String? contactPhone}) async {
                shareCalled = true;
                return const RideShareResultModel(
                  url: backendShareUrl,
                  token: 'tok_del_999',
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Partager'));
    await tester.pumpAndSettle();

    expect(shareCalled, isTrue);
    expect(find.byType(RideShareModal), findsOneWidget);
    expect(find.text(backendShareUrl), findsOneWidget);
  });

  testWidgets(
      'Cancelled delivery modal displays real driver photo (DriverAvatarWidget) when a driver was assigned',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(DriverAvatarHelper.clearCache);

    const photoPath = '/v1/rides/del-cancelled-1/driver/photo';
    DriverAvatarHelper.setCached(
      photoPath,
      Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]),
    );

    final cancelledOrder = DeliveryOrderModel.fromJson({
      'id': 'del-cancelled-1',
      'ref': 'SD-2003',
      'status': 'CANCELLED',
      'category': 'EXPRESS',
      'categoryName': 'Express Moto',
      'service': 'DELIVERY',
      'price': 900,
      'currency': 'XOF',
      'driver': {
        'id': 'drv-cancel',
        'firstName': 'Ousmane',
        'lastName': 'Ba',
        'phone': '+221771112233',
        'rating': 4.7,
        'photoUrl': photoPath,
      },
      'delivery': {
        'delay': 'ASAP',
        'handover': 'ENTRANCE',
        'code': '1122',
      },
      'payment': {
        'method': 'CASH',
        'status': 'TO_PAY_DRIVER',
        'amount': 900,
      },
    });

    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 900,
          initialStep: 2,
          order: cancelledOrder,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Commande annulée'), findsOneWidget);
    expect(find.byType(DriverAvatarWidget), findsOneWidget);
    expect(find.byKey(const ValueKey('driver_avatar_memory')), findsOneWidget);
    expect(find.text('Ousmane Ba'), findsOneWidget);
    expect(find.text('4.7'), findsOneWidget);
  });

  testWidgets(
      'Driver cancelling returns modal to Recherche with zero old driver info, and subsequent NO_DRIVER hides old driver photo and name',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(DriverAvatarHelper.clearCache);

    const photoPath = '/v1/rides/del-drv-cancel-1/driver/photo';
    DriverAvatarHelper.setCached(
      photoPath,
      Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]),
    );

    final acceptedOrder = DeliveryOrderModel.fromJson({
      'id': 'del-drv-cancel-1',
      'ref': 'SD-3005',
      'status': 'ACCEPTED',
      'acceptedAt': '2026-12-17T16:00:00.000Z',
      'category': 'EXPRESS',
      'categoryName': 'Express Moto',
      'service': 'DELIVERY',
      'price': 900,
      'currency': 'XOF',
      'driver': {
        'id': 'drv-cancelled',
        'firstName': 'Moussa',
        'lastName': 'Diop',
        'phone': '+221771112233',
        'rating': 4.8,
        'photoUrl': photoPath,
      },
      'delivery': {
        'delay': 'ASAP',
        'handover': 'ENTRANCE',
        'code': '1122',
      },
      'payment': {
        'method': 'CASH',
        'status': 'TO_PAY_DRIVER',
        'amount': 900,
      },
    });

    // 1. Étape ACCEPTED : le coursier et ses infos s'affichent
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 900,
          order: acceptedOrder,
          liveDriver: acceptedOrder.driver,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Moussa Diop'), findsOneWidget);
    expect(find.text('4.8'), findsOneWidget);
    expect(find.byType(DriverAvatarWidget), findsOneWidget);

    // 2. Le coursier annule -> retour en SEARCHING (driver: null) : retour étape Recherche sans infos de l'ancien coursier
    final backToSearchOrder = acceptedOrder.copyWith(
      status: 'SEARCHING',
      clearDriver: true,
    );
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 900,
          order: backToSearchOrder,
          liveDriver: null,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Recherche d\'un coursier'), findsOneWidget);
    expect(find.text('Moussa Diop'), findsNothing);
    expect(find.text('4.8'), findsNothing);
    expect(find.byType(DriverAvatarWidget), findsNothing);

    // 3. Ensuite le socket envoie NO_DRIVER (malgré acceptedAt présent de l'ancien coursier) : aucune photo/nom/étoiles
    final noDriverOrder = backToSearchOrder.copyWith(
      status: 'NO_DRIVER',
      clearDriver: true,
    );
    await tester.pumpWidget(
      wrap(
        DeliveryTrackingSheet(
          pickupAddress: 'Point E',
          destinationAddress: 'Almadies',
          pickupPhone: '+221771112233',
          destinationPhone: '+221774445566',
          price: 900,
          order: noDriverOrder,
          liveDriver: null,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Aucun coursier disponible'), findsOneWidget);
    expect(find.text('Moussa Diop'), findsNothing);
    expect(find.text('4.8'), findsNothing);
    expect(find.byType(DriverAvatarWidget), findsNothing);
  });

  testWidgets(
      'ActiveRideOfflineBanner displays delivery offline message and retry button when offline',
      (tester) async {
    bool retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              ActiveRideOfflineBanner(
                isOffline: true,
                message:
                    'Pas de réseau. Votre livraison continue et tout se rétablira automatiquement au retour de la connexion.',
                onRetry: () => retried = true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Connexion perdue'), findsOneWidget);
    expect(
      find.text(
        'Pas de réseau. Votre livraison continue et tout se rétablira automatiquement au retour de la connexion.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    expect(retried, isTrue);
  });
}

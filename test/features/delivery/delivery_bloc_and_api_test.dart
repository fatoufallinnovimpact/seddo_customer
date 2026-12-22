import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/models/nearby_delivery_drivers_model.dart';
import 'package:seddo/features/delivery/data/repositories/delivery_repository.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_bloc.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';

class _MockDeliveryHttpAdapter implements HttpClientAdapter {
  Map<String, dynamic>? lastQuoteBody;
  Map<String, dynamic>? lastOrderBody;
  Map<String, dynamic>? lastCancelBody;
  Map<String, dynamic>? lastRatingBody;
  String? lastRequestPath;
  int currentEndpointCalls = 0;
  int detailsEndpointCalls = 0;
  int cancelEndpointCalls = 0;
  int ratingEndpointCalls = 0;
  int nearbyDeliveriesCalls = 0;
  Map<String, dynamic>? lastNearbyQueryParams;
  int nextStatusCode = 200;
  Map<String, dynamic> quoteResponseJson;
  Map<String, dynamic> orderResponseJson;
  Map<String, dynamic>? currentResponseJson;
  Map<String, dynamic>? detailsResponseJson;
  Map<String, dynamic>? cancelResponseJson;
  Map<String, dynamic>? nearbyDeliveriesResponseJson;
  Map<String, dynamic>? errorResponseJson;

  _MockDeliveryHttpAdapter({
    required this.quoteResponseJson,
    required this.orderResponseJson,
    this.currentResponseJson,
    this.detailsResponseJson,
    this.cancelResponseJson,
  });

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequestPath = options.path;
    final bodyMap = options.data is Map
        ? Map<String, dynamic>.from(options.data as Map)
        : <String, dynamic>{};

    if (errorResponseJson != null) {
      final err = errorResponseJson!;
      return ResponseBody.fromString(
        jsonEncode(err),
        nextStatusCode,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path.contains('/rating')) {
      ratingEndpointCalls++;
      lastRatingBody = bodyMap;
      return ResponseBody.fromString(
        jsonEncode({'ok': true}),
        201,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path.contains('/v1/drivers/nearby/deliveries')) {
      nearbyDeliveriesCalls++;
      lastNearbyQueryParams = Map<String, dynamic>.from(options.queryParameters);
      return ResponseBody.fromString(
        jsonEncode(
          nearbyDeliveriesResponseJson ??
              const {
                'radiusM': 3000,
                'categories': [
                  {
                    'category': 'EXPRESS',
                    'name': 'Express Moto',
                    'vehicleTypes': ['MOTO', 'CAR'],
                    'count': 0,
                    'etaS': null,
                    'vehicles': [],
                  },
                  {
                    'category': 'EXPRESS_CAR',
                    'name': 'Express Voiture',
                    'vehicleTypes': ['CAR'],
                    'count': 0,
                    'etaS': null,
                    'vehicles': [],
                  },
                ],
              },
        ),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path.contains('/v1/deliveries/current')) {
      currentEndpointCalls++;
      return ResponseBody.fromString(
        jsonEncode(currentResponseJson ?? {'ride': null}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path.contains('/v1/deliveries/quote')) {
      lastQuoteBody = bodyMap;
      return ResponseBody.fromString(
        jsonEncode(quoteResponseJson),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path.contains('/v1/deliveries/') &&
        options.path.endsWith('/cancel')) {
      cancelEndpointCalls++;
      lastCancelBody = bodyMap;
      return ResponseBody.fromString(
        jsonEncode(
          cancelResponseJson ??
              {
                'status': 'CANCELLED',
                'cancelFee': 0,
                'cancelReason': bodyMap['reason'] ?? '',
              },
        ),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.method.toUpperCase() == 'GET' &&
        options.path.contains('/v1/deliveries/')) {
      detailsEndpointCalls++;
      return ResponseBody.fromString(
        jsonEncode(detailsResponseJson ?? orderResponseJson),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.path.contains('/v1/deliveries')) {
      lastOrderBody = bodyMap;
      return ResponseBody.fromString(
        jsonEncode(orderResponseJson),
        201,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

final Map<String, dynamic> _sampleQuoteJson = {
  'distanceM': 5019,
  'durationS': 783,
  'polyline':
      r'we{xAhbwiBrACJ?\aDfBRf@QVGj@WRHb@@hB@|AH`GLr@E|B[jALxEx@`@P_AhAURFRD\g@tC?ZNd@\d@z@z@PNGLABgWzK}A~@wAnAk@n@aAvAk@hA]v@_ExK[rAK~AA`AJnBIN@ReAjAsB~Ca@bA]|Am@jDm@|BQj@y@~AcA|AaAhA_EhDk@d@oGlFmAt@mAf@k@PO@M@GDEBmAR}QjA_CZMFi@NyJdD{Cv@yCd@uB\gAXw@\kGvCc@DU?E@OIS?C@g@I_@Qs@i@aCqB',
  'traffic': [
    {'from': 0, 'to': 55, 'speed': 'NORMAL'},
    {'from': 55, 'to': 62, 'speed': 'SLOW'},
    {'from': 62, 'to': 85, 'speed': 'NORMAL'},
  ],
  'pickup': {'lat': 14.7262, 'lng': -17.4905},
  'dropoff': {'lat': 14.7449, 'lng': -17.5107, 'address': 'Almadies'},
  'adjustments': [],
  'pickupZone': {
    'id': '06645592-ef98-408e-863f-aae3ab2bc28d',
    'code': 'DKR',
    'name': 'Dakar et banlieue',
    'type': 'SERVICE',
    'color': '#FF5F00',
  },
  'dropoffZone': {
    'id': '06645592-ef98-408e-863f-aae3ab2bc28d',
    'code': 'DKR',
    'name': 'Dakar et banlieue',
    'type': 'SERVICE',
    'color': '#FF5F00',
  },
  'expiresAt': '2030-12-03T12:01:24.034Z',
  'maxWeightKg': 10,
  'options': [
    {
      'quoteId': '58eb839f-a76f-4299-a01e-eb0b7b276cf1',
      'category': 'EXPRESS',
      'name': 'Express Moto',
      'courier': 'ANY',
      'fromPrice': 720,
      'currency': 'XOF',
      'pickupEtaS': null,
      'delays': [
        {
          'delay': 'ASAP',
          'label': 'Dès que possible',
          'price': 900,
          'pickupBy': '2026-12-03T12:11:25.476Z',
          'deliverBy': '2026-12-03T12:24:28.476Z',
        },
        {
          'delay': 'PLUS_30',
          'label': '30 minutes de plus',
          'price': 900,
          'pickupBy': '2026-12-03T12:41:25.476Z',
          'deliverBy': '2026-12-03T12:54:28.476Z',
        },
        {
          'delay': 'IN_2H',
          'label': 'Dans 2 heures',
          'price': 720,
          'pickupBy': '2026-12-03T13:43:22.476Z',
          'deliverBy': '2026-12-03T13:56:25.476Z',
        },
      ],
      'options': {
        'doorToDoorFee': 100,
        'insulatedBagFee': 200,
      },
      'surcharges': [],
    },
    {
      'quoteId': '10064b84-27e1-4cec-b8df-d7f26bf198bb',
      'category': 'EXPRESS_CAR',
      'name': 'Express Voiture',
      'courier': 'CAR',
      'fromPrice': 2340,
      'currency': 'XOF',
      'pickupEtaS': null,
      'delays': [
        {
          'delay': 'ASAP',
          'label': 'Dès que possible',
          'price': 2700,
          'pickupBy': '2026-12-03T12:11:25.476Z',
          'deliverBy': '2026-12-03T12:24:28.476Z',
        },
        {
          'delay': 'PLUS_30',
          'label': '30 minutes de plus',
          'price': 2520,
          'pickupBy': '2026-12-03T12:41:25.476Z',
          'deliverBy': '2026-12-03T12:54:28.476Z',
        },
        {
          'delay': 'IN_2H',
          'label': 'Dans 2 heures',
          'price': 2340,
          'pickupBy': '2026-12-03T13:43:22.476Z',
          'deliverBy': '2026-12-03T13:56:25.476Z',
        },
      ],
      'options': {
        'doorToDoorFee': 200,
        'insulatedBagFee': 200,
      },
      'surcharges': [],
    },
  ],
};

final Map<String, dynamic> _sampleOrderJson = {
  'route': null,
  'plannedPolyline': _sampleQuoteJson['polyline'],
  'plannedTraffic': _sampleQuoteJson['traffic'],
  'id': 'f89de672-737d-4808-8739-292f3702595a',
  'ref': 'SD-1711',
  'status': 'SEARCHING',
  'category': 'EXPRESS',
  'categoryName': 'Express Moto',
  'service': 'DELIVERY',
  'delivery': {
    'delay': 'IN_2H',
    'pickupBy': '2026-12-03T13:44:14.132+00:00',
    'deliverBy': '2026-12-03T13:57:17.132+00:00',
    'searchStartsAt': '2026-12-03T13:09:14.132Z',
    'handover': 'ENTRANCE',
    'insulatedBag': false,
    'courierNote': 'Colis fragile',
    'sender': {
      'entrance': 'Porte bleue',
      'apartment': 'B4',
      'floor': '2',
      'intercom': '24',
      'comment': 'Sonner deux fois',
      'contact': {'name': 'Awa', 'phone': '+221775556677'},
    },
    'recipient': {
      'entrance': 'Porte bleue',
      'apartment': 'B4',
      'floor': '2',
      'intercom': '24',
      'comment': 'Sonner deux fois',
      'contact': {'name': 'Awa', 'phone': '+221775556677'},
    },
    'code': '1579',
    'priceDetail': {
      'basePrice': 900,
      'delayDiscount': 300,
      'doorToDoorFee': 0,
      'insulatedBagFee': 0,
    },
    'deliveredAt': null,
  },
  'pickup': {
    'lat': 14.7262,
    'lng': -17.4905,
    'address': null,
    'note': 'En face de la pharmacie',
  },
  'dropoff': {'lat': 14.7449, 'lng': -17.5107, 'address': 'Almadies'},
  'distanceM': 5019,
  'durationS': 783,
  'price': 720,
  'currency': 'XOF',
  'payment': {
    'method': 'CASH',
    'status': 'TO_PAY_DRIVER',
    'amount': 720,
    'message':
        'Vous paierez 720 F en espèces au coursier quand il récupère le colis.',
  },
};

void main() {
  group('Delivery Models & Swagger Contract Tests', () {
    test('DeliveryQuoteModel parses full POST /v1/deliveries/quote payload accurately', () {
      final quote = DeliveryQuoteModel.fromJson(_sampleQuoteJson);

      expect(quote.distanceM, equals(5019));
      expect(quote.durationS, equals(783));
      expect(quote.maxWeightKg, equals(10));
      expect(quote.polylinePoints.length, greaterThan(20));
      expect(quote.traffic.length, equals(3));
      expect(quote.traffic[1].speed, equals(TrafficSpeed.slow));

      final moto = quote.motoOption!;
      expect(moto.quoteId, equals('58eb839f-a76f-4299-a01e-eb0b7b276cf1'));
      expect(moto.category, equals('EXPRESS'));
      expect(moto.fromPrice, equals(720));
      expect(moto.options.doorToDoorFee, equals(100));
      expect(moto.options.insulatedBagFee, equals(200));
      expect(moto.priceFor(delayCodeOrUiId: 'asap'), equals(900));
      expect(moto.priceFor(delayCodeOrUiId: '2hours', doorToDoor: true, insulatedBag: true), equals(1020));

      final car = quote.carOption!;
      expect(car.quoteId, equals('10064b84-27e1-4cec-b8df-d7f26bf198bb'));
      expect(car.category, equals('EXPRESS_CAR'));
      expect(car.fromPrice, equals(2340));
      expect(car.options.doorToDoorFee, equals(200));
      expect(car.options.insulatedBagFee, equals(200));
      expect(car.priceFor(delayCodeOrUiId: '30min', doorToDoor: true), equals(2720));
    });

    test('CreateDeliveryRequest serializes exact POST /v1/deliveries schema and omits contact when absent', () {
      const req = CreateDeliveryRequest(
        quoteId: '58eb839f-a76f-4299-a01e-eb0b7b276cf1',
        delay: 'IN_2H',
        handover: 'ENTRANCE',
        insulatedBag: false,
        courierNote: 'Colis fragile',
        sender: DeliveryPartyPayload(
          entrance: 'Porte bleue',
          apartment: 'B4',
          floor: '2',
          intercom: '24',
          comment: 'Sonner deux fois',
          contact: DeliveryContactPayload(name: 'Awa', phone: '+221 77 555 66 77'),
        ),
        recipient: DeliveryPartyPayload(
          entrance: 'Porte bleue',
          contact: null, // Ne pas lui communiquer
        ),
        paymentMethod: 'WAVE',
        phone: '+221 77 123 45 12',
      );

      final json = req.toJson();
      expect(json['quoteId'], equals('58eb839f-a76f-4299-a01e-eb0b7b276cf1'));
      expect(json['delay'], equals('IN_2H'));
      expect(json['handover'], equals('ENTRANCE'));
      expect(json['insulatedBag'], isFalse);
      expect(json['courierNote'], equals('Colis fragile'));
      expect(json['paymentMethod'], equals('WAVE'));
      expect((json['sender'] as Map)['contact'], isNotNull);
      expect((json['recipient'] as Map).containsKey('contact'), isFalse);
    });

    test('DeliveryOrderModel parses response including code, plannedPolyline, plannedTraffic and Wave paymentUrl', () {
      final waveOrderJson = {
        ..._sampleOrderJson,
        'status': 'PAYMENT_PENDING',
        'payment': {
          'method': 'WAVE',
          'status': 'PENDING',
          'amount': 720,
          'paymentUrl': 'https://pay.wave.com/c/cos-123456',
        },
      };

      final order = DeliveryOrderModel.fromJson(waveOrderJson);
      expect(order.id, equals('f89de672-737d-4808-8739-292f3702595a'));
      expect(order.ref, equals('SD-1711'));
      expect(order.code, equals('1579'));
      expect(order.price, equals(720));
      expect(order.plannedPolylinePoints.length, greaterThan(20));
      expect(order.plannedTraffic.length, equals(3));
      expect(order.payment.method, equals('WAVE'));
      expect(order.payment.paymentUrl, equals('https://pay.wave.com/c/cos-123456'));
    });
  });

  group('DeliveryBloc End-to-End Flow Tests', () {
    late _MockDeliveryHttpAdapter adapter;
    late DeliveryBloc bloc;

    setUp(() {
      adapter = _MockDeliveryHttpAdapter(
        quoteResponseJson: _sampleQuoteJson,
        orderResponseJson: _sampleOrderJson,
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final service = DeliveryService(dio: dio);
      final repo = DeliveryRepository(service: service);
      bloc = DeliveryBloc(repository: repo);
    });

    tearDown(() async {
      await bloc.close();
    });

    test('DeliveryQuoteRequested and DeliveryPickupNoteUpdated send pickupNote to POST /v1/deliveries/quote', () async {
      final done = bloc.stream.firstWhere((s) => s.quote != null);
      bloc.add(
        const DeliveryPickupNoteUpdated(
          note: 'En face de la pharmacie',
          pickup: LatLng(14.7262, -17.4905),
          dropoff: LatLng(14.7449, -17.5107),
          dropoffAddress: 'Almadies',
        ),
      );

      final finalState = await done;

      expect(adapter.lastQuoteBody, isNotNull);
      expect(adapter.lastQuoteBody!['pickupNote'], equals('En face de la pharmacie'));
      expect((adapter.lastQuoteBody!['dropoff'] as Map)['address'], equals('Almadies'));
      expect(finalState.quote, isNotNull);
      expect(finalState.activeOption?.fromPrice, equals(720));
    });

    test('DeliveryOrderSubmitted posts to /v1/deliveries and stores createdOrder', () async {
      final done = bloc.stream.firstWhere((s) => s.createdOrder != null);
      bloc.add(
        const DeliveryOrderSubmitted(
          CreateDeliveryRequest(
            quoteId: '58eb839f-a76f-4299-a01e-eb0b7b276cf1',
            delay: 'IN_2H',
            handover: 'ENTRANCE',
            insulatedBag: false,
            courierNote: 'Colis fragile',
            sender: DeliveryPartyPayload(entrance: 'Porte bleue'),
            recipient: DeliveryPartyPayload(entrance: 'Porte bleue'),
            paymentMethod: 'CASH',
            phone: '+221 77 123 45 12',
          ),
        ),
      );

      final finalState = await done;

      expect(adapter.lastOrderBody, isNotNull);
      expect(finalState.createdOrder, isNotNull);
      expect(finalState.createdOrder!.ref, equals('SD-1711'));
      expect(finalState.createdOrder!.code, equals('1579'));
    });

    test('DeliveryBloc maps OUT_OF_ZONE error cleanly without crashing', () async {
      adapter.nextStatusCode = 422;
      adapter.errorResponseJson = {
        'code': 'OUT_OF_ZONE',
        'message': 'Zone hors couverture',
      };

      final done = bloc.stream.firstWhere((s) => s.quoteError != null);
      bloc.add(
        const DeliveryQuoteRequested(
          pickup: LatLng(14.7262, -17.4905),
          dropoff: LatLng(16.0, -16.0),
          dropoffAddress: 'Hors zone',
        ),
      );

      final finalState = await done;

      expect(finalState.isLoadingQuote, isFalse);
      expect(finalState.quoteErrorCode, equals('OUT_OF_ZONE'));
      expect(finalState.quoteError, equals('Zone hors couverture'));
    });

    test('DeliveryCurrentRequested calls GET /v1/deliveries/current once, parses ride & updates via WebSocket', () async {
      adapter.currentResponseJson = {
        'ride': {
          ..._sampleOrderJson,
          'id': 'b7d70982-daf3-4fa1-840c-bac9138737d7',
          'ref': 'SD-1714',
          'status': 'SEARCHING',
          'price': 5760,
          'pickup': {'lat': 14.7968143, 'lng': -16.9127042, 'address': null, 'note': null},
          'dropoff': {'lat': 14.7552789, 'lng': -17.3008354, 'address': 'IUACS'},
        },
      };

      final restoredFuture = bloc.stream.firstWhere(
        (s) => !s.isLoadingCurrentDelivery && s.createdOrder != null,
      );
      bloc.add(const DeliveryCurrentRequested());
      final restoredState = await restoredFuture;

      expect(adapter.currentEndpointCalls, equals(1));
      expect(restoredState.createdOrder!.ref, equals('SD-1714'));
      expect(restoredState.createdOrder!.trackingStep, equals(1));
      expect(restoredState.createdOrder!.dropoffAddress, equals('IUACS'));
      expect(restoredState.createdOrder!.plannedPolylinePoints, isNotEmpty);

      // WebSocket courier accepted event (ZERO extra HTTP call)
      final acceptedFuture = bloc.stream.firstWhere(
        (s) => s.createdOrder?.status == 'ACCEPTED',
      );
      bloc.add(
        const DeliveryRealtimeStatusReceived(
          status: 'ACCEPTED',
          driver: DriverModel(
            id: 'drv_delivery_1',
            name: 'Moussa Diop',
            phone: '+221771112233',
            rating: 4.9,
            totalRides: 120,
            carModel: 'Express Moto',
            carColor: 'Noir',
            licensePlate: 'DK-999-AB',
            rideType: RideType.eco,
            currentLocation: LatLng(14.79, -16.91),
            etaMinutes: 5,
            distanceKm: 1.5,
          ),
        ),
      );
      final acceptedState = await acceptedFuture;
      expect(acceptedState.createdOrder!.trackingStep, equals(2));
      expect(acceptedState.createdOrder!.driver?.name, equals('Moussa Diop'));
      // Strict guarantee: GET /v1/deliveries/current was only ever called ONCE
      expect(adapter.currentEndpointCalls, equals(1));
    });

    test('DeliveryCurrentRequested handles {ride: null} cleanly', () async {
      adapter.currentResponseJson = {'ride': null};
      final done = bloc.stream.firstWhere((s) => !s.isLoadingCurrentDelivery);
      bloc.add(const DeliveryCurrentRequested());
      final st = await done;
      expect(st.createdOrder, isNull);
      expect(adapter.currentEndpointCalls, equals(1));
    });

    test('DeliveryDetailsRequested parses GET /v1/deliveries/{id} (SD-1711 NO_DRIVER) once and WebSocket drives all 5 steps with zero polling', () async {
      adapter.detailsResponseJson = {
        ..._sampleOrderJson,
        'id': 'f89de672-737d-4808-8739-292f3702595a',
        'ref': 'SD-1711',
        'status': 'NO_DRIVER',
        'cancelFee': 0,
        'cancelReason': null,
      };

      final done = bloc.stream.firstWhere(
        (s) => !s.isLoadingDeliveryDetails && s.createdOrder != null,
      );
      bloc.add(
        const DeliveryDetailsRequested('f89de672-737d-4808-8739-292f3702595a'),
      );
      final detailsState = await done;

      expect(adapter.detailsEndpointCalls, equals(1));
      expect(detailsState.createdOrder!.ref, equals('SD-1711'));
      expect(detailsState.createdOrder!.isNoDriver, isTrue);
      expect(detailsState.createdOrder!.isCancelled, isTrue);
      expect(detailsState.createdOrder!.code, equals('1579'));
      expect(detailsState.createdOrder!.plannedPolylinePoints, isNotEmpty);

      // Verify all 5 steps via WebSocket strictly without extra HTTP calls
      final expectedSteps = <String, int>{
        'SEARCHING': 1,
        'ACCEPTED': 2,
        'DRIVER_ARRIVED': 3,
        'IN_PROGRESS': 4,
        'COMPLETED': 5,
      };
      for (final entry in expectedSteps.entries) {
        final nextF = bloc.stream.firstWhere(
          (s) => s.createdOrder?.status == entry.key,
        );
        bloc.add(DeliveryRealtimeStatusReceived(status: entry.key));
        final st = await nextF;
        expect(st.createdOrder!.trackingStep, equals(entry.value));
      }
      expect(adapter.detailsEndpointCalls, equals(1));
      expect(adapter.currentEndpointCalls, equals(0));
    });

    test('DeliveryCancelRequested posts reason to POST /v1/deliveries/{id}/cancel and updates order + cancelFee', () async {
      // Seed active order first
      final createdF = bloc.stream.firstWhere((s) => s.createdOrder != null);
      bloc.add(
        const DeliveryOrderSubmitted(
          CreateDeliveryRequest(
            quoteId: '58eb839f-a76f-4299-a01e-eb0b7b276cf1',
            delay: 'IN_2H',
            handover: 'ENTRANCE',
            sender: DeliveryPartyPayload(entrance: 'Porte bleue'),
            recipient: DeliveryPartyPayload(entrance: 'Porte jaune'),
            paymentMethod: 'CASH',
          ),
        ),
      );
      await createdF;

      adapter.cancelResponseJson = {
        'status': 'CANCELLED',
        'cancelFee': 200,
        'cancelReason': 'Le chauffeur est trop loin',
        'refund': {'amount': 520},
      };

      final cancelledF = bloc.stream.firstWhere(
        (s) => !s.isCancellingDelivery && s.cancelResult != null,
      );
      bloc.add(
        const DeliveryCancelRequested(
          deliveryId: 'f89de672-737d-4808-8739-292f3702595a',
          reason: 'Le chauffeur est trop loin',
        ),
      );
      final st = await cancelledF;

      expect(adapter.cancelEndpointCalls, equals(1));
      expect(
        adapter.lastCancelBody!['reason'],
        equals('Le chauffeur est trop loin'),
      );
      expect(st.cancelResult!.cancelFee, equals(200));
      expect(st.cancelResult!.refundAmount, equals(520));
      expect(st.createdOrder!.isCancelled, isTrue);
      expect(st.createdOrder!.cancelFee, equals(200));
    });

    test('DeliveryNearbyDriversRequested fetches GET /v1/drivers/nearby/deliveries and maps MOTO/CAR vehicles by category', () async {
      adapter.nearbyDeliveriesResponseJson = {
        'radiusM': 3000,
        'categories': [
          {
            'category': 'EXPRESS',
            'name': 'Express Moto',
            'vehicleTypes': ['MOTO', 'CAR'],
            'count': 2,
            'etaS': 240,
            'vehicles': [
              {
                'id': 'drv_m1',
                'lat': 14.6690,
                'lng': -17.4320,
                'heading': 45,
                'vehicleType': 'MOTO',
              },
              {
                'id': 'drv_c1',
                'lat': 14.6710,
                'lng': -17.4350,
                'heading': 120,
                'vehicleType': 'CAR',
              },
            ],
          },
          {
            'category': 'EXPRESS_CAR',
            'name': 'Express Voiture',
            'vehicleTypes': ['CAR'],
            'count': 1,
            'etaS': 360,
            'vehicles': [
              {
                'id': 'drv_c1',
                'lat': 14.6710,
                'lng': -17.4350,
                'heading': 120,
                'vehicleType': 'CAR',
              },
            ],
          },
        ],
      };

      final loadedF = bloc.stream.firstWhere((s) => s.nearbyDrivers != null);
      bloc.add(
        const DeliveryNearbyDriversRequested(lat: 14.6681, lng: -17.4316),
      );
      final st = await loadedF;

      expect(adapter.nearbyDeliveriesCalls, equals(1));
      expect(adapter.lastNearbyQueryParams!['lat'], equals(14.6681));
      expect(adapter.lastNearbyQueryParams!['lng'], equals(-17.4316));

      final nearby = st.nearbyDrivers!;
      expect(nearby.radiusM, equals(3000));
      expect(nearby.vehiclesFor('moto').length, equals(2));
      expect(nearby.vehiclesFor('moto')[0].isMoto, isTrue);
      expect(nearby.vehiclesFor('moto')[1].isCar, isTrue);
      expect(nearby.vehiclesFor('cargo').length, equals(1));
      expect(nearby.vehiclesFor('cargo').first.isCar, isTrue);
      expect(nearby.categoryFor('moto')!.etaMinutes, equals(4));
      expect(nearby.categoryFor('cargo')!.etaMinutes, equals(6));

      // Also verify empty backend payload (count: 0, vehicles: [])
      final emptyParsed = NearbyDeliveryDriversResponseModel.fromJson({
        'radiusM': 3000,
        'categories': [
          {
            'category': 'EXPRESS',
            'name': 'Express Moto',
            'vehicleTypes': ['MOTO', 'CAR'],
            'count': 0,
            'etaS': null,
            'vehicles': [],
          },
          {
            'category': 'EXPRESS_CAR',
            'name': 'Express Voiture',
            'vehicleTypes': ['CAR'],
            'count': 0,
            'etaS': null,
            'vehicles': [],
          },
        ],
      });
      expect(emptyParsed.vehiclesFor('moto'), isEmpty);
      expect(emptyParsed.vehiclesFor('cargo'), isEmpty);
    });

    test('DeliveryOrderModel distinguishes live route.polyline from static plannedPolyline and WebSocket route updates mark hasLiveRoute', () async {
      // Static plannedPolyline only (route: null)
      final staticOrder = DeliveryOrderModel.fromJson(_sampleOrderJson);
      expect(staticOrder.hasLiveRoute, isFalse);
      expect(staticOrder.plannedPolylinePoints.length, greaterThan(2));

      // Live backend route.polyline present
      final liveOrder = DeliveryOrderModel.fromJson({
        ..._sampleOrderJson,
        'status': 'ACCEPTED',
        'route': {
          'polyline': _sampleOrderJson['plannedPolyline'],
          'traffic': [
            {'from': 0, 'to': 10, 'speed': 'NORMAL'},
          ],
        },
      });
      expect(liveOrder.hasLiveRoute, isTrue);
      expect(liveOrder.plannedPolylinePoints.length, greaterThan(2));

      // WebSocket ride.route update marks hasLiveRoute = true
      bloc.add(DeliveryActiveOrderSeeded(staticOrder));
      await bloc.stream.firstWhere((s) => s.createdOrder?.id == staticOrder.id);

      const livePts = [LatLng(14.7262, -17.4905), LatLng(14.7300, -17.4950)];
      final routeUpdatedF = bloc.stream.firstWhere(
        (s) => s.createdOrder?.hasLiveRoute == true,
      );
      bloc.add(
        const DeliveryRealtimeRouteReceived(
          points: livePts,
          traffic: [],
        ),
      );
      final updatedState = await routeUpdatedF;
      expect(updatedState.createdOrder!.hasLiveRoute, isTrue);
      expect(updatedState.createdOrder!.plannedPolylinePoints, equals(livePts));
    });

    test('Driver cancellation via WebSocket clears assigned driver on SEARCHING requeue and marks CANCELLED immediately', () async {
      final acceptedOrder = DeliveryOrderModel.fromJson({
        ..._sampleOrderJson,
        'status': 'ACCEPTED',
        'driver': {
          'id': 'drv-42',
          'firstName': 'Moussa',
          'lastName': 'Diop',
          'phone': '+221771112233',
          'rating': 4.8,
        },
      });
      expect(acceptedOrder.trackingStep, equals(2));
      expect(acceptedOrder.driver, isNotNull);

      bloc.add(DeliveryActiveOrderSeeded(acceptedOrder));
      await bloc.stream.firstWhere((s) => s.createdOrder?.status == 'ACCEPTED');

      // Case 1: Backend requeues delivery to SEARCHING after driver cancels
      final searchingF = bloc.stream.firstWhere(
        (s) => s.createdOrder?.status == 'SEARCHING',
      );
      bloc.add(
        const DeliveryRealtimeStatusReceived(
          status: 'SEARCHING',
          driver: null,
        ),
      );
      final searchingState = await searchingF;
      expect(searchingState.createdOrder!.driver, isNull);
      expect(searchingState.createdOrder!.trackingStep, equals(1));
      expect(searchingState.createdOrder!.isCancelled, isFalse);

      // Case 2: Backend cancels delivery directly (CANCELLED_BY_DRIVER)
      final cancelledF = bloc.stream.firstWhere(
        (s) => s.createdOrder?.isCancelled == true,
      );
      bloc.add(
        const DeliveryRealtimeStatusReceived(
          status: 'CANCELLED_BY_DRIVER',
          cancelReason: 'Le coursier a annulé',
        ),
      );
      final cancelledState = await cancelledF;
      expect(cancelledState.createdOrder!.isCancelled, isTrue);
      expect(cancelledState.createdOrder!.cancelReason, equals('Le coursier a annulé'));
    });

    test('DeliveryDriverRatingSubmitted posts {stars} (RateRideDto) to POST /v1/rides/{id}/rating', () async {
      bloc.add(
        const DeliveryDriverRatingSubmitted(
          deliveryId: 'f89de672-737d-4808-8739-292f3702595a',
          rating: 5,
          comment: 'Livreur ponctuel',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(adapter.ratingEndpointCalls, equals(1));
      expect(
        adapter.lastRequestPath,
        contains('/v1/rides/f89de672-737d-4808-8739-292f3702595a/rating'),
      );
      expect(adapter.lastRatingBody, isNotNull);
      expect(adapter.lastRatingBody!['stars'], equals(5));
      expect(adapter.lastRatingBody!.containsKey('rating'), isFalse);
      expect(adapter.lastRatingBody!['comment'], equals('Livreur ponctuel'));
    });

    test('EXPRESS_CAR delivery uses carmarker.svg asset, parses driver vehicleType CAR, and updates live WebSocket route', () async {
      expect(
        AppConstants.assetDeliveryCourierCarMarker,
        equals('assets/icons/carmarker.svg'),
      );

      final carDriver = DriverModel.fromRideJson({
        'id': 'ride-car-delivery-1',
        'category': 'EXPRESS_CAR',
        'driver': {
          'id': 'drv-car-1',
          'firstName': 'Cheikh',
          'lastName': 'Ndiaye',
          'phone': '+221771234567',
          'rating': 4.8,
          'vehicle': {
            'type': 'CAR',
            'make': 'Hyundai',
            'model': 'Accent',
            'color': 'Blanc',
            'plate': 'DK-5521-CA',
          },
          'position': {'lat': 14.7262, 'lng': -17.4905, 'heading': 142.0},
        },
      });
      expect(carDriver.vehicleType, equals('CAR'));
      expect(carDriver.heading, equals(142.0));

      final carOrder = DeliveryOrderModel.fromJson({
        ..._sampleOrderJson,
        'id': 'ride-car-delivery-1',
        'category': 'EXPRESS_CAR',
        'categoryName': 'Express Voiture',
        'status': 'ACCEPTED',
        'driver': {
          'id': 'drv-car-1',
          'firstName': 'Cheikh',
          'lastName': 'Ndiaye',
          'phone': '+221771234567',
          'vehicle': {'type': 'CAR', 'model': 'Hyundai Accent'},
        },
      });
      expect(carOrder.category, equals('EXPRESS_CAR'));
      expect(carOrder.driver?.vehicleType, equals('CAR'));

      bloc.add(DeliveryActiveOrderSeeded(carOrder));
      final routeFuture = bloc.stream.firstWhere(
        (s) => s.createdOrder?.hasLiveRoute == true,
      );
      bloc.add(
        const DeliveryRealtimeRouteReceived(
          points: [
            LatLng(14.7262, -17.4905),
            LatLng(14.7350, -17.5000),
            LatLng(14.7449, -17.5107),
          ],
          traffic: [TrafficSegmentModel(from: 0, to: 2, speed: TrafficSpeed.normal)],
        ),
      );
      final liveState = await routeFuture;
      expect(liveState.createdOrder!.hasLiveRoute, isTrue);
      expect(liveState.createdOrder!.plannedPolylinePoints.length, equals(3));
    });
  });
}

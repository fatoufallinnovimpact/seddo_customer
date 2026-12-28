import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/ride/data/models/chat_message_model.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/presentation/pages/driver_chat_page.dart';
import 'package:seddo/services/realtime_service.dart';
import '../test_helpers/test_localization_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestLocalization();
  });

  setUp(() {
    RealtimeService().resetForTesting();
  });

  group('RealtimeService Payload Normalization & Live Dispatch', () {
    test(
        'handles chat messages delivered as List, Map<dynamic,dynamic>, JSON String, or wrapped envelope',
        () async {
      final received = <ChatMessageModel>[];
      final sub = RealtimeService().chatMessageStream.listen(received.add);
      addTearDown(sub.cancel);

      // 1. Wrapped List payload (common from socket_io_client onAny / s.on)
      RealtimeService().emitMockEvent('ride.message', [
        <dynamic, dynamic>{
          'rideId': 'ride-123',
          'message': <dynamic, dynamic>{
            'id': 'm1',
            'body': 'Je suis devant le portail',
            'sender': 'driver',
          },
        },
      ]);

      // 2. JSON string payload
      RealtimeService().emitMockEvent(
        'chat.message',
        jsonEncode({
          'id': 'm2',
          'rideId': 'ride-123',
          'body': 'Ok',
          'sender': 'driver',
        }),
      );

      // 3. Unknown event name routed through _handleAnyEvent
      RealtimeService().emitMockEvent('ride.message_created', {
        'id': 'm3',
        'rideId': 'ride-123',
        'body': 'Ok',
        'sender': 'driver',
      });

      await pumpEventQueue();

      expect(received.length, 3);
      expect(received[0].id, 'm1');
      expect(received[0].rideId, 'ride-123');
      expect(received[0].text, 'Je suis devant le portail');
      expect(received[1].id, 'm2');
      expect(received[2].id, 'm3');
    });

    test('handles ride.eta, ride.route and payment.status as List or dynamic Map',
        () async {
      final etas = <RealtimeRideEtaEvent>[];
      final routes = <RealtimeRideRouteEvent>[];
      final payments = <RealtimePaymentStatusEvent>[];

      final s1 = RealtimeService().rideEtaStream.listen(etas.add);
      final s2 = RealtimeService().rideRouteStream.listen(routes.add);
      final s3 = RealtimeService().paymentStatusStream.listen(payments.add);
      addTearDown(() async {
        await s1.cancel();
        await s2.cancel();
        await s3.cancel();
      });

      RealtimeService().emitMockEvent('ride.eta', [
        <dynamic, dynamic>{'rideId': 'ride-1', 'etaS': 240, 'remainingM': 1200},
      ]);
      RealtimeService().emitMockEvent('ride.route.updated', [
        <dynamic, dynamic>{
          'rideId': 'ride-1',
          'points': [
            {'lat': 14.71, 'lng': -17.46},
            {'lat': 14.72, 'lng': -17.45},
          ],
        },
      ]);
      RealtimeService().emitMockEvent('payment.status', [
        <dynamic, dynamic>{'rideId': 'ride-1', 'status': 'PAID', 'amount': 2500},
      ]);

      await pumpEventQueue();

      expect(etas.length, 1);
      expect(etas.first.etaMinutes, 4);
      expect(routes.length, 1);
      expect(routes.first.points.length, 2);
      expect(payments.length, 1);
      expect(payments.first.status, 'PAID');
    });
  });

  group('DriverChatPage Real-Time Sync', () {
    testWidgets(
        'renders incoming WS messages immediately including repeated driver replies and preserves active ride room on dispose',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const driver = DriverModel(
        id: 'drv-1',
        name: 'Moussa Diop',
        rating: 4.9,
        totalRides: 120,
        carModel: 'Suzuki Swift',
        carColor: 'Blanc',
        licensePlate: 'DK-1234-AB',
        phone: '+221771234567',
        rideType: RideType.eco,
        currentLocation: LatLng(14.7167, -17.4677),
        etaMinutes: 4,
        distanceKm: 1.2,
      );

      RealtimeService().joinRide('ride-live-1');

      await tester.pumpWidget(
        wrapWithTestLocalization(
          child: const DriverChatPage(
            driver: driver,
            rideId: 'ride-live-1',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Driver sends "J'arrive" twice with distinct IDs -> both must appear!
      RealtimeService().emitMockEvent('ride.message', {
        'id': 'srv-1',
        'rideId': 'ride-live-1',
        'body': "J'arrive",
        'sender': 'driver',
        'createdAt': DateTime.now().toIso8601String(),
      });
      await tester.pumpAndSettle();
      expect(find.text("J'arrive"), findsOneWidget);

      RealtimeService().emitMockEvent('ride.message', {
        'id': 'srv-2',
        'rideId': 'ride-live-1',
        'body': "J'arrive",
        'sender': 'driver',
        'createdAt':
            DateTime.now().add(const Duration(seconds: 2)).toIso8601String(),
      });
      await tester.pumpAndSettle();
      expect(find.text("J'arrive"), findsNWidgets(2));

      // Closing DriverChatPage must NOT drop currentActiveRideId
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(RealtimeService().currentActiveRideId, 'ride-live-1');
    });
  });
}

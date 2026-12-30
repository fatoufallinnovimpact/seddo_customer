import 'package:flutter_test/flutter_test.dart';
import 'package:seddo/services/deep_link_service.dart';

void main() {
  setUp(() {
    DeepLinkService().resetForTest();
  });

  group('DeepLinkService Payment Return Links', () {
    test('recognizes HTTPS App Links / Universal Links for /v1/payments and /payment',
        () {
      final v1Uri = Uri.parse(
        'https://seddo-api.innov.sn/v1/payments/return?rideId=ride-123&status=success&ref=SD-42&method=WAVE',
      );
      final parsedV1 = DeepLinkService.parsePaymentReturnUri(v1Uri);
      expect(parsedV1, isNotNull);
      expect(parsedV1!.rideId, 'ride-123');
      expect(parsedV1.status, 'success');
      expect(parsedV1.reference, 'SD-42');
      expect(parsedV1.paymentMethod, 'WAVE');
      expect(parsedV1.isSuccess, isTrue);
      expect(parsedV1.isCancelledOrFailed, isFalse);

      final paymentUri = Uri.parse(
        'https://seddo-api.innov.sn/payment/callback?orderId=deliv-77&status=cancelled',
      );
      final parsedPay = DeepLinkService.parsePaymentReturnUri(paymentUri);
      expect(parsedPay, isNotNull);
      expect(parsedPay!.rideId, 'deliv-77');
      expect(parsedPay.isCancelledOrFailed, isTrue);

      final customScheme = Uri.parse(
        'seddo://payment/return?deliveryId=deliv-88&status=paid',
      );
      final parsedCustom = DeepLinkService.parsePaymentReturnUri(customScheme);
      expect(parsedCustom, isNotNull);
      expect(parsedCustom!.rideId, 'deliv-88');
      expect(parsedCustom.isSuccess, isTrue);

      final unrelated = Uri.parse('https://example.com/v1/payments/return');
      expect(DeepLinkService.isPaymentReturnUri(unrelated), isFalse);
      expect(DeepLinkService.parsePaymentReturnUri(unrelated), isNull);
    });

    test('emits on paymentReturnStream and buffers for cold-start consumption',
        () async {
      final service = DeepLinkService();
      final events = <PaymentDeepLinkEvent>[];
      final sub = service.paymentReturnStream.listen(events.add);
      addTearDown(sub.cancel);

      service.handleIncomingUri(
        Uri.parse('https://seddo-api.innov.sn/v1/payments/return?rideId=r-9&status=paid'),
      );
      await Future<void>.delayed(Duration.zero);

      expect(events.length, 1);
      expect(events.first.rideId, 'r-9');

      final consumed = service.consumeRecentPaymentEvent();
      expect(consumed, isNotNull);
      expect(consumed!.rideId, 'r-9');
      expect(service.consumeRecentPaymentEvent(), isNull);
    });
  });
}

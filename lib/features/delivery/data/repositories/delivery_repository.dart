import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';

/// Repository métier de la fonctionnalité Livraison Express.
/// Sert d'interface entre [DeliveryBloc] et [DeliveryService].
class DeliveryRepository {
  final DeliveryService _service;

  DeliveryRepository({DeliveryService? service})
      : _service = service ?? DeliveryService();

  Future<DeliveryQuoteModel> getQuote({
    required LatLng pickup,
    required LatLng dropoff,
    String? dropoffAddress,
    String? pickupNote,
  }) {
    return _service.requestQuote(
      pickup: pickup,
      dropoff: dropoff,
      dropoffAddress: dropoffAddress,
      pickupNote: pickupNote,
    );
  }

  Future<DeliveryOrderModel> createDelivery(CreateDeliveryRequest request) {
    return _service.createDelivery(request);
  }

  Future<DeliveryOrderModel?> getCurrentDelivery() {
    return _service.getCurrentDelivery();
  }

  Future<DeliveryOrderModel> getDeliveryDetails(String deliveryId) {
    return _service.getDeliveryDetails(deliveryId);
  }

  Future<DeliveryCancelResultModel> cancelDelivery({
    required String deliveryId,
    String reason = 'La livraison n\'est plus nécessaire',
  }) {
    return _service.cancelDelivery(
      deliveryId: deliveryId,
      reason: reason,
    );
  }
}

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/models/nearby_delivery_drivers_model.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/ride/data/models/ride_share_result_model.dart';

/// Repository métier de la fonctionnalité Livraison Express.
/// Sert d'interface entre [DeliveryBloc] et [DeliveryService].
class DeliveryRepository {
  final DeliveryService _service;

  DeliveryRepository({DeliveryService? service})
      : _service = service ?? DeliveryService();

  Future<DeliveryQuoteModel> getQuote({
    required LatLng pickup,
    required LatLng dropoff,
    String? pickupAddress,
    String? dropoffAddress,
    String? pickupNote,
    List<DeliveryStopPoint> stops = const [],
  }) {
    return _service.requestQuote(
      pickup: pickup,
      dropoff: dropoff,
      pickupAddress: pickupAddress,
      dropoffAddress: dropoffAddress,
      pickupNote: pickupNote,
      stops: stops,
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

  Future<NearbyDeliveryDriversResponseModel?> getNearbyDeliveryDrivers({
    required double lat,
    required double lng,
  }) {
    return _service.getNearbyDeliveryDrivers(lat: lat, lng: lng);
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

  Future<bool> submitDriverRating({
    required String deliveryId,
    required int rating,
    String? comment,
  }) {
    return _service.submitRating(
      deliveryId: deliveryId,
      rating: rating,
      comment: comment,
    );
  }

  Future<RideShareResultModel?> shareDelivery(
    String deliveryId, {
    String? contactName,
    String? contactPhone,
  }) {
    return _service.shareDelivery(
      deliveryId,
      contactName: contactName,
      contactPhone: contactPhone,
    );
  }
}

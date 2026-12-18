import 'package:equatable/equatable.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';

abstract class DeliveryEvent extends Equatable {
  const DeliveryEvent();

  @override
  List<Object?> get props => [];
}

/// Demande un devis de livraison via POST /v1/deliveries/quote
class DeliveryQuoteRequested extends DeliveryEvent {
  final LatLng pickup;
  final LatLng dropoff;
  final String? pickupAddress;
  final String? dropoffAddress;
  final String? pickupNote;

  const DeliveryQuoteRequested({
    required this.pickup,
    required this.dropoff,
    this.pickupAddress,
    this.dropoffAddress,
    this.pickupNote,
  });

  @override
  List<Object?> get props => [
        pickup,
        dropoff,
        pickupAddress,
        dropoffAddress,
        pickupNote,
      ];
}

/// Changement de catégorie ('moto' = EXPRESS | 'cargo' = EXPRESS_CAR)
class DeliveryCategorySelected extends DeliveryEvent {
  final String deliveryType;

  const DeliveryCategorySelected(this.deliveryType);

  @override
  List<Object?> get props => [deliveryType];
}

/// Changement de créneau ('ASAP' | 'PLUS_30' | 'IN_2H' ou 'asap' | '30min' | '2hours')
class DeliveryDelaySelected extends DeliveryEvent {
  final String delay;

  const DeliveryDelaySelected(this.delay);

  @override
  List<Object?> get props => [delay];
}

/// Activation / désactivation du sac isotherme (`insulatedBag`)
class DeliveryInsulatedBagToggled extends DeliveryEvent {
  final bool enabled;

  const DeliveryInsulatedBagToggled(this.enabled);

  @override
  List<Object?> get props => [enabled];
}

/// Mise à jour de la note / instructions pour le coursier (`pickupNote` / `courierNote`)
class DeliveryPickupNoteUpdated extends DeliveryEvent {
  final String note;
  final LatLng? pickup;
  final LatLng? dropoff;
  final String? dropoffAddress;

  const DeliveryPickupNoteUpdated({
    required this.note,
    this.pickup,
    this.dropoff,
    this.dropoffAddress,
  });

  @override
  List<Object?> get props => [note, pickup, dropoff, dropoffAddress];
}

/// Soumission finale de la commande via POST /v1/deliveries
class DeliveryOrderSubmitted extends DeliveryEvent {
  final CreateDeliveryRequest request;

  const DeliveryOrderSubmitted(this.request);

  @override
  List<Object?> get props => [request];
}

/// Réinitialise l'état de commande (après annulation ou nouvelle commande)
class DeliveryOrderReset extends DeliveryEvent {
  const DeliveryOrderReset();
}

/// Appel unique GET /v1/deliveries/current (restauration ou synchronisation initiale sans boucle)
class DeliveryCurrentRequested extends DeliveryEvent {
  const DeliveryCurrentRequested();
}

/// Injecte directement une livraison active déjà récupérée (ex: depuis l'accueil) sans rappel API
class DeliveryActiveOrderSeeded extends DeliveryEvent {
  final DeliveryOrderModel order;

  const DeliveryActiveOrderSeeded(this.order);

  @override
  List<Object?> get props => [order];
}

/// Appel ponctuel GET /v1/deliveries/{id} (étapes, coursier, paiement, code de remise) — jamais en boucle
class DeliveryDetailsRequested extends DeliveryEvent {
  final String deliveryId;

  const DeliveryDetailsRequested(this.deliveryId);

  @override
  List<Object?> get props => [deliveryId];
}

/// Annulation de la livraison via POST /v1/deliveries/{id}/cancel
class DeliveryCancelRequested extends DeliveryEvent {
  final String deliveryId;
  final String reason;

  const DeliveryCancelRequested({
    required this.deliveryId,
    required this.reason,
  });

  @override
  List<Object?> get props => [deliveryId, reason];
}

/// Demande les livreurs disponibles autour d'un point via GET /v1/drivers/nearby/deliveries
class DeliveryNearbyDriversRequested extends DeliveryEvent {
  final double lat;
  final double lng;

  const DeliveryNearbyDriversRequested({
    required this.lat,
    required this.lng,
  });

  @override
  List<Object?> get props => [lat, lng];
}

/// Mise à jour temps réel du statut / coursier reçue exclusivement via WebSocket
class DeliveryRealtimeStatusReceived extends DeliveryEvent {
  final String status;
  final DriverModel? driver;
  final String? cancelReason;

  const DeliveryRealtimeStatusReceived({
    required this.status,
    this.driver,
    this.cancelReason,
  });

  @override
  List<Object?> get props => [status, driver, cancelReason];
}

/// Mise à jour temps réel de la polyline / trafic reçue via WebSocket
class DeliveryRealtimeRouteReceived extends DeliveryEvent {
  final List<LatLng> points;
  final List<TrafficSegmentModel> traffic;

  const DeliveryRealtimeRouteReceived({
    required this.points,
    this.traffic = const [],
  });

  @override
  List<Object?> get props => [points, traffic];
}

/// Soumission de la notation (1..5 étoiles) du coursier via POST /v1/rides/{id}/rating
class DeliveryDriverRatingSubmitted extends DeliveryEvent {
  final String deliveryId;
  final int rating;
  final String? comment;

  const DeliveryDriverRatingSubmitted({
    required this.deliveryId,
    required this.rating,
    this.comment,
  });

  @override
  List<Object?> get props => [deliveryId, rating, comment];
}

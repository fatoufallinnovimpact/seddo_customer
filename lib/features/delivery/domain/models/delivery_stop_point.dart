import 'package:equatable/equatable.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';

/// Modèle représentant une adresse de livraison (destination / arrêt) dans un trajet
/// multi-arrêts (jusqu'à 3 adresses de livraison maximum, prêt pour le futur endpoint backend).
class DeliveryStopPoint extends Equatable {
  final String id;
  final String address;
  final LatLng location;
  final DeliveryAddressDetails? details;

  const DeliveryStopPoint({
    required this.id,
    required this.address,
    required this.location,
    this.details,
  });

  DeliveryStopPoint copyWith({
    String? id,
    String? address,
    LatLng? location,
    DeliveryAddressDetails? details,
  }) {
    return DeliveryStopPoint(
      id: id ?? this.id,
      address: address ?? this.address,
      location: location ?? this.location,
      details: details ?? this.details,
    );
  }

  @override
  List<Object?> get props => [
        id,
        address,
        location.latitude,
        location.longitude,
        details?.address,
        details?.entry,
        details?.apartment,
        details?.floor,
        details?.intercom,
        details?.comment,
        details?.contactName,
        details?.contactPhone,
        details?.attachments,
      ];
}

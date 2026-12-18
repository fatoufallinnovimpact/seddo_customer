import 'dart:math' as math;
import 'package:equatable/equatable.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Position approximative et anonyme d'un livreur en ligne renvoyée par
/// GET /v1/drivers/nearby/deliveries.
class NearbyDeliveryVehicleModel extends Equatable {
  final String id;
  final double lat;
  final double lng;
  final double heading;

  /// Type de véhicule de cette position : 'MOTO' ou 'CAR'
  final String vehicleType;

  const NearbyDeliveryVehicleModel({
    required this.id,
    required this.lat,
    required this.lng,
    this.heading = 0.0,
    this.vehicleType = 'MOTO',
  });

  LatLng get position => LatLng(lat, lng);

  bool get isCar => vehicleType.toUpperCase() == 'CAR';

  bool get isMoto => !isCar;

  NearbyDeliveryVehicleModel copyWith({
    String? id,
    double? lat,
    double? lng,
    double? heading,
    String? vehicleType,
  }) {
    return NearbyDeliveryVehicleModel(
      id: id ?? this.id,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      heading: heading ?? this.heading,
      vehicleType: vehicleType ?? this.vehicleType,
    );
  }

  static double _parseDouble(dynamic raw, [double fallback = 0.0]) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  factory NearbyDeliveryVehicleModel.fromJson(
    dynamic json, {
    String fallbackVehicleType = 'MOTO',
    int index = 0,
  }) {
    if (json is Map) {
      final map = Map<String, dynamic>.from(json);
      final nestedLoc = map['location'] is Map
          ? Map<String, dynamic>.from(map['location'] as Map)
          : (map['position'] is Map
              ? Map<String, dynamic>.from(map['position'] as Map)
              : null);
      final latVal = _parseDouble(
        map['lat'] ??
            map['latitude'] ??
            nestedLoc?['lat'] ??
            nestedLoc?['latitude'],
      );
      final lngVal = _parseDouble(
        map['lng'] ??
            map['longitude'] ??
            map['lon'] ??
            nestedLoc?['lng'] ??
            nestedLoc?['longitude'] ??
            nestedLoc?['lon'],
      );
      final headingVal = _parseDouble(
        map['heading'] ??
            map['bearing'] ??
            map['rotation'] ??
            nestedLoc?['heading'],
      );
      final rawType =
          (map['vehicleType'] ?? map['type'] ?? map['vehicle_type'] ?? '')
              .toString()
              .toUpperCase()
              .trim();
      final effectiveType =
          rawType.isNotEmpty ? rawType : fallbackVehicleType.toUpperCase();
      final rawId = (map['id'] ?? map['driverId'] ?? '').toString().trim();
      return NearbyDeliveryVehicleModel(
        id: rawId.isNotEmpty
            ? rawId
            : 'delivery_${effectiveType}_${index}_${latVal}_$lngVal',
        lat: latVal,
        lng: lngVal,
        heading: headingVal,
        vehicleType: effectiveType,
      );
    }
    return NearbyDeliveryVehicleModel(
      id: 'unknown_$index',
      lat: 0.0,
      lng: 0.0,
      vehicleType: fallbackVehicleType.toUpperCase(),
    );
  }

  /// Sépare légèrement les marqueurs trop proches pour éviter qu'ils ne se superposent.
  static List<NearbyDeliveryVehicleModel> separateOverlapping(
    List<NearbyDeliveryVehicleModel> rawVehicles, {
    double minSeparationDegrees = 0.00055,
  }) {
    final valid = rawVehicles
        .where((v) => v.lat != 0.0 && v.lng != 0.0)
        .toList(growable: false);
    if (valid.length <= 1) return valid;

    final placed = <NearbyDeliveryVehicleModel>[];
    final minDistSq = minSeparationDegrees * minSeparationDegrees;

    for (int i = 0; i < valid.length; i++) {
      final current = valid[i];
      double candidateLat = current.lat;
      double candidateLng = current.lng;
      double candidateHeading = current.heading;

      int attempt = 0;
      while (attempt < 16) {
        bool overlaps = false;
        for (final other in placed) {
          final dLat = candidateLat - other.lat;
          final dLng = candidateLng - other.lng;
          if ((dLat * dLat + dLng * dLng) < minDistSq) {
            overlaps = true;
            break;
          }
        }
        if (!overlaps) break;

        attempt++;
        final ring = ((attempt - 1) ~/ 6) + 1;
        final angle =
            (i * 1.0471975512) + (attempt * 2.399963229728653);
        final radius = minSeparationDegrees * 1.15 * ring;
        candidateLat = current.lat + radius * math.cos(angle);
        candidateLng = current.lng + radius * math.sin(angle);
        if (candidateHeading == 0.0) {
          candidateHeading = (angle * 180.0 / math.pi) % 360.0;
        }
      }

      placed.add(
        current.copyWith(
          lat: candidateLat,
          lng: candidateLng,
          heading: candidateHeading,
        ),
      );
    }

    return placed;
  }

  @override
  List<Object?> get props => [id, lat, lng, heading, vehicleType];
}

/// Catégorie de livraison dans GET /v1/drivers/nearby/deliveries
/// (ex: EXPRESS / Express Moto, EXPRESS_CAR / Express Voiture).
class NearbyDeliveryCategoryModel extends Equatable {
  final String category;
  final String name;
  final List<String> vehicleTypes;
  final int count;
  final int? etaS;
  final List<NearbyDeliveryVehicleModel> vehicles;

  const NearbyDeliveryCategoryModel({
    required this.category,
    required this.name,
    this.vehicleTypes = const [],
    this.count = 0,
    this.etaS,
    this.vehicles = const [],
  });

  int? get etaMinutes =>
      etaS != null ? (etaS! / 60.0).ceil().clamp(1, 90) : null;

  factory NearbyDeliveryCategoryModel.fromJson(Map<String, dynamic> json) {
    final category = (json['category'] ?? '').toString().toUpperCase().trim();
    final name = (json['name'] ?? '').toString().trim();
    final rawTypes = json['vehicleTypes'] as List<dynamic>? ?? const [];
    final vehicleTypes = rawTypes
        .map((e) => e.toString().toUpperCase().trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final fallbackType = category.contains('CAR')
        ? 'CAR'
        : (vehicleTypes.isNotEmpty ? vehicleTypes.first : 'MOTO');

    final rawVehicles =
        (json['vehicles'] ?? json['cars'] ?? json['drivers']) as List<dynamic>? ??
            const [];
    final parsedVehicles = <NearbyDeliveryVehicleModel>[];
    for (int i = 0; i < rawVehicles.length; i++) {
      final v = NearbyDeliveryVehicleModel.fromJson(
        rawVehicles[i],
        fallbackVehicleType: fallbackType,
        index: i,
      );
      if (v.lat != 0.0 && v.lng != 0.0) {
        parsedVehicles.add(v);
      }
    }

    return NearbyDeliveryCategoryModel(
      category: category,
      name: name,
      vehicleTypes: vehicleTypes,
      count: (json['count'] as num?)?.toInt() ?? parsedVehicles.length,
      etaS: (json['etaS'] as num?)?.round(),
      vehicles: NearbyDeliveryVehicleModel.separateOverlapping(parsedVehicles),
    );
  }

  @override
  List<Object?> get props => [category, name, vehicleTypes, count, etaS, vehicles];
}

/// Réponse complète de GET /v1/drivers/nearby/deliveries?lat=...&lng=...
class NearbyDeliveryDriversResponseModel extends Equatable {
  final int radiusM;
  final List<NearbyDeliveryCategoryModel> categories;

  const NearbyDeliveryDriversResponseModel({
    this.radiusM = 3000,
    this.categories = const [],
  });

  factory NearbyDeliveryDriversResponseModel.fromJson(Map<String, dynamic> json) {
    final rawCategories = json['categories'] as List<dynamic>? ?? const [];
    final categories = rawCategories
        .whereType<Map>()
        .map((e) => NearbyDeliveryCategoryModel.fromJson(
              Map<String, dynamic>.from(e),
            ))
        .toList();

    return NearbyDeliveryDriversResponseModel(
      radiusM: (json['radiusM'] as num?)?.toInt() ?? 3000,
      categories: categories,
    );
  }

  NearbyDeliveryCategoryModel? categoryFor(String deliveryType) {
    final normalized = deliveryType.toUpperCase().trim();
    final wantCar = normalized == 'CARGO' ||
        normalized == 'EXPRESS_CAR' ||
        normalized == 'CAR';
    for (final cat in categories) {
      if (wantCar && cat.category == 'EXPRESS_CAR') return cat;
      if (!wantCar && cat.category == 'EXPRESS') return cat;
    }
    return null;
  }

  List<NearbyDeliveryVehicleModel> vehiclesFor(String deliveryType) {
    final cat = categoryFor(deliveryType);
    if (cat == null || cat.count <= 0) return const [];
    return cat.vehicles;
  }

  @override
  List<Object?> get props => [radiusM, categories];
}

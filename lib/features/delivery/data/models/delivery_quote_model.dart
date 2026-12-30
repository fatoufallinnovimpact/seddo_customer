import 'package:equatable/equatable.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/services/route_service.dart';

/// Modèle représentant un créneau horaire renvoyé par POST /v1/deliveries/quote
/// (`ASAP`, `PLUS_30`, `IN_2H`).
class DeliveryDelayOptionModel extends Equatable {
  final String delay; // ASAP | PLUS_30 | IN_2H
  final String label;
  final int price;
  final DateTime? pickupBy;
  final DateTime? deliverBy;
  final DateTime? searchStartsAt;

  const DeliveryDelayOptionModel({
    required this.delay,
    required this.label,
    required this.price,
    this.pickupBy,
    this.deliverBy,
    this.searchStartsAt,
  });

  factory DeliveryDelayOptionModel.fromJson(Map<String, dynamic> json) {
    return DeliveryDelayOptionModel(
      delay: (json['delay'] as String? ?? '').toUpperCase().trim(),
      label: json['label'] as String? ?? '',
      price: (json['price'] as num?)?.round() ?? 0,
      pickupBy: _parseIsoDate(json['pickupBy']),
      deliverBy: _parseIsoDate(json['deliverBy']),
      searchStartsAt: _parseIsoDate(json['searchStartsAt']),
    );
  }

  String? get formattedPickupBy =>
      pickupBy != null ? DateFormat('HH:mm').format(pickupBy!.toLocal()) : null;

  String? get formattedDeliverBy =>
      deliverBy != null ? DateFormat('HH:mm').format(deliverBy!.toLocal()) : null;

  String? get formattedSearchStartsAt => searchStartsAt != null
      ? DateFormat('HH:mm').format(searchStartsAt!.toLocal())
      : null;

  static DateTime? _parseIsoDate(dynamic raw) {
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw);
    }
    return null;
  }

  /// Convertit l'ID UI ('asap' | '30min' | '2hours') vers le code API backend.
  static String apiDelayFromUiId(String uiId) {
    switch (uiId.toLowerCase()) {
      case 'asap':
        return 'ASAP';
      case '30min':
      case 'plus_30':
        return 'PLUS_30';
      case '2hours':
      case 'in_2h':
      default:
        return 'IN_2H';
    }
  }

  /// Convertit le code API backend vers l'ID UI ('asap' | '30min' | '2hours').
  static String uiIdFromApiDelay(String apiDelay) {
    switch (apiDelay.toUpperCase()) {
      case 'ASAP':
        return 'asap';
      case 'PLUS_30':
        return '30min';
      case 'IN_2H':
      default:
        return '2hours';
    }
  }

  @override
  List<Object?> get props => [
        delay,
        label,
        price,
        pickupBy,
        deliverBy,
        searchStartsAt,
      ];
}

/// Suppléments optionnels d'une catégorie de livraison (`doorToDoorFee`, `insulatedBagFee`).
class DeliveryOptionFeesModel extends Equatable {
  final int doorToDoorFee;
  final int insulatedBagFee;

  const DeliveryOptionFeesModel({
    this.doorToDoorFee = 0,
    this.insulatedBagFee = 0,
  });

  factory DeliveryOptionFeesModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const DeliveryOptionFeesModel();
    return DeliveryOptionFeesModel(
      doorToDoorFee: (json['doorToDoorFee'] as num?)?.round() ?? 0,
      insulatedBagFee: (json['insulatedBagFee'] as num?)?.round() ?? 0,
    );
  }

  @override
  List<Object?> get props => [doorToDoorFee, insulatedBagFee];
}

/// Une option de catégorie retournée dans `options[]` par POST /v1/deliveries/quote
/// (`EXPRESS` = Express Moto / `ANY`, `EXPRESS_CAR` = Express Voiture / `CAR`).
class DeliveryOptionModel extends Equatable {
  final String quoteId;
  final String category; // EXPRESS | EXPRESS_CAR
  final String name;
  final String courier; // ANY | CAR
  final int fromPrice;
  final String currency;
  final int? pickupEtaS;
  final List<DeliveryDelayOptionModel> delays;
  final DeliveryOptionFeesModel options;
  final List<dynamic> surcharges;

  const DeliveryOptionModel({
    required this.quoteId,
    required this.category,
    required this.name,
    required this.courier,
    required this.fromPrice,
    this.currency = 'XOF',
    this.pickupEtaS,
    this.delays = const [],
    this.options = const DeliveryOptionFeesModel(),
    this.surcharges = const [],
  });

  factory DeliveryOptionModel.fromJson(Map<String, dynamic> json) {
    final rawDelays = json['delays'] as List<dynamic>? ?? const [];
    final delays = rawDelays
        .whereType<Map>()
        .map((e) => DeliveryDelayOptionModel.fromJson(
              Map<String, dynamic>.from(e),
            ))
        .toList();

    final rawOptions = json['options'] is Map
        ? Map<String, dynamic>.from(json['options'] as Map)
        : null;

    return DeliveryOptionModel(
      quoteId: json['quoteId']?.toString() ?? '',
      category: (json['category'] as String? ?? '').toUpperCase().trim(),
      name: json['name'] as String? ?? '',
      courier: (json['courier'] as String? ?? 'ANY').toUpperCase().trim(),
      fromPrice: (json['fromPrice'] as num?)?.round() ?? 0,
      currency: json['currency'] as String? ?? 'XOF',
      pickupEtaS: (json['pickupEtaS'] as num?)?.round(),
      delays: delays,
      options: DeliveryOptionFeesModel.fromJson(rawOptions),
      surcharges: json['surcharges'] as List<dynamic>? ?? const [],
    );
  }

  bool get isCar =>
      category == 'EXPRESS_CAR' ||
      courier == 'CAR' ||
      name.toLowerCase().contains('voiture') ||
      name.toLowerCase().contains('car');

  bool get isMoto => !isCar;

  /// Renvoie le créneau correspondant au code API ('ASAP' | 'PLUS_30' | 'IN_2H')
  /// ou à l'ID UI ('asap' | '30min' | '2hours').
  DeliveryDelayOptionModel? delayFor(String codeOrUiId) {
    final apiCode = DeliveryDelayOptionModel.apiDelayFromUiId(codeOrUiId);
    for (final d in delays) {
      if (d.delay == apiCode) return d;
    }
    return delays.isNotEmpty ? delays.first : null;
  }

  /// Calcule le prix affiché pour un créneau donné + options (porte-à-porte / sac isotherme).
  int priceFor({
    required String delayCodeOrUiId,
    bool doorToDoor = false,
    bool insulatedBag = false,
  }) {
    final base = delayFor(delayCodeOrUiId)?.price ?? fromPrice;
    return base +
        (doorToDoor ? options.doorToDoorFee : 0) +
        (insulatedBag ? options.insulatedBagFee : 0);
  }

  @override
  List<Object?> get props => [
        quoteId,
        category,
        name,
        courier,
        fromPrice,
        currency,
        pickupEtaS,
        delays,
        options,
        surcharges,
      ];
}

/// Zone tarifaire de départ ou d'arrivée renvoyée par le backend.
class DeliveryZoneModel extends Equatable {
  final String id;
  final String code;
  final String name;
  final String type;
  final String? color;

  const DeliveryZoneModel({
    required this.id,
    required this.code,
    required this.name,
    required this.type,
    this.color,
  });

  factory DeliveryZoneModel.fromJson(Map<String, dynamic> json) {
    return DeliveryZoneModel(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      color: json['color']?.toString(),
    );
  }

  @override
  List<Object?> get props => [id, code, name, type, color];
}

/// Réponse complète de POST /v1/deliveries/quote.
class DeliveryQuoteModel extends Equatable {
  final int distanceM;
  final int durationS;
  final String polyline;
  final List<LatLng> polylinePoints;
  final List<TrafficSegmentModel> traffic;
  final LatLng? pickup;
  final LatLng? dropoff;
  final String? dropoffAddress;
  final List<RideStopQuoteModel> stops;
  final DeliveryZoneModel? pickupZone;
  final DeliveryZoneModel? dropoffZone;
  final DateTime? expiresAt;
  final int maxWeightKg;
  final List<DeliveryOptionModel> options;

  const DeliveryQuoteModel({
    required this.distanceM,
    required this.durationS,
    required this.polyline,
    required this.polylinePoints,
    this.traffic = const [],
    this.pickup,
    this.dropoff,
    this.dropoffAddress,
    this.stops = const [],
    this.pickupZone,
    this.dropoffZone,
    this.expiresAt,
    this.maxWeightKg = 10,
    this.options = const [],
  });

  factory DeliveryQuoteModel.fromJson(Map<String, dynamic> json) {
    final encodedPoly = json['polyline'] as String? ?? '';
    final decodedPoints = encodedPoly.isNotEmpty
        ? RouteService.decodePolyline(encodedPoly)
        : <LatLng>[];

    final rawTraffic = json['traffic'] as List<dynamic>? ?? const [];
    final traffic = rawTraffic
        .whereType<Map>()
        .map((e) => TrafficSegmentModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final rawOptions = json['options'] as List<dynamic>? ?? const [];
    final options = rawOptions
        .whereType<Map>()
        .map((e) => DeliveryOptionModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    LatLng? parseLatLng(dynamic raw) {
      if (raw is Map) {
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          return LatLng(lat, lng);
        }
      }
      return null;
    }

    final dropoffMap = json['dropoff'] is Map
        ? Map<String, dynamic>.from(json['dropoff'] as Map)
        : null;

    final rawStops = json['stops'] as List<dynamic>? ?? const [];
    final stops = rawStops
        .whereType<Map>()
        .map((e) => RideStopQuoteModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    return DeliveryQuoteModel(
      distanceM: (json['distanceM'] as num?)?.round() ?? 0,
      durationS: (json['durationS'] as num?)?.round() ?? 0,
      polyline: encodedPoly,
      polylinePoints: decodedPoints,
      traffic: traffic,
      pickup: parseLatLng(json['pickup']),
      dropoff: parseLatLng(json['dropoff']),
      dropoffAddress: dropoffMap?['address'] as String?,
      stops: stops,
      pickupZone: json['pickupZone'] is Map
          ? DeliveryZoneModel.fromJson(
              Map<String, dynamic>.from(json['pickupZone'] as Map),
            )
          : null,
      dropoffZone: json['dropoffZone'] is Map
          ? DeliveryZoneModel.fromJson(
              Map<String, dynamic>.from(json['dropoffZone'] as Map),
            )
          : null,
      expiresAt: json['expiresAt'] is String
          ? DateTime.tryParse(json['expiresAt'] as String)
          : null,
      maxWeightKg: (json['maxWeightKg'] as num?)?.round() ?? 10,
      options: options,
    );
  }

  /// Durée estimée du trajet en minutes (au moins 1 min).
  int get durationMinutes =>
      durationS > 0 ? (durationS / 60.0).ceil().clamp(1, 240) : 0;

  /// Option Express Moto (`EXPRESS` / `ANY`).
  DeliveryOptionModel? get motoOption {
    for (final opt in options) {
      if (opt.isMoto) return opt;
    }
    return options.isNotEmpty ? options.first : null;
  }

  /// Option Express Voiture (`EXPRESS_CAR` / `CAR`).
  DeliveryOptionModel? get carOption {
    for (final opt in options) {
      if (opt.isCar) return opt;
    }
    return options.length > 1 ? options.last : null;
  }

  /// Récupère l'option correspondant à un type UI ('moto'/'any' vs 'cargo'/'car').
  DeliveryOptionModel? optionFor(String typeOrCourier) {
    final normalized = typeOrCourier.toLowerCase().trim();
    if (normalized == 'cargo' ||
        normalized == 'car' ||
        normalized == 'express_car') {
      return carOption ?? motoOption;
    }
    return motoOption ?? carOption;
  }

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  @override
  List<Object?> get props => [
        distanceM,
        durationS,
        polyline,
        polylinePoints,
        traffic,
        pickup,
        dropoff,
        dropoffAddress,
        stops,
        pickupZone,
        dropoffZone,
        expiresAt,
        maxWeightKg,
        options,
      ];
}

import 'package:equatable/equatable.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/services/route_service.dart';

/// Contact d'expéditeur ou de destinataire dans POST /v1/deliveries.
/// Si absent ou null, signifie "Ne pas lui communiquer".
class DeliveryContactPayload extends Equatable {
  final String name;
  final String phone;

  const DeliveryContactPayload({
    required this.name,
    required this.phone,
  });

  factory DeliveryContactPayload.fromJson(Map<String, dynamic> json) {
    return DeliveryContactPayload(
      name: json['name']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        if (name.trim().isNotEmpty) 'name': name.trim(),
        'phone': phone.trim(),
      };

  @override
  List<Object?> get props => [name, phone];
}

/// Détails d'adresse expéditeur (`sender`) ou destinataire (`recipient`) pour POST /v1/deliveries.
class DeliveryPartyPayload extends Equatable {
  final String? entrance;
  final String? apartment;
  final String? floor;
  final String? intercom;
  final String? comment;
  final DeliveryContactPayload? contact;

  const DeliveryPartyPayload({
    this.entrance,
    this.apartment,
    this.floor,
    this.intercom,
    this.comment,
    this.contact,
  });

  factory DeliveryPartyPayload.fromJson(Map<String, dynamic> json) {
    return DeliveryPartyPayload(
      entrance: json['entrance']?.toString(),
      apartment: json['apartment']?.toString(),
      floor: json['floor']?.toString(),
      intercom: json['intercom']?.toString(),
      comment: json['comment']?.toString(),
      contact: json['contact'] is Map
          ? DeliveryContactPayload.fromJson(
              Map<String, dynamic>.from(json['contact'] as Map),
            )
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (entrance != null && entrance!.trim().isNotEmpty) {
      map['entrance'] = entrance!.trim();
    }
    if (apartment != null && apartment!.trim().isNotEmpty) {
      map['apartment'] = apartment!.trim();
    }
    if (floor != null && floor!.trim().isNotEmpty) {
      map['floor'] = floor!.trim();
    }
    if (intercom != null && intercom!.trim().isNotEmpty) {
      map['intercom'] = intercom!.trim();
    }
    if (comment != null && comment!.trim().isNotEmpty) {
      map['comment'] = comment!.trim();
    }
    if (contact != null && contact!.phone.trim().isNotEmpty) {
      map['contact'] = contact!.toJson();
    }
    return map;
  }

  @override
  List<Object?> get props =>
      [entrance, apartment, floor, intercom, comment, contact];
}

/// Corps de requête pour POST /v1/deliveries.
class CreateDeliveryRequest extends Equatable {
  final String quoteId;
  final String delay; // ASAP | PLUS_30 | IN_2H
  final String handover; // DOOR_TO_DOOR | ENTRANCE
  final bool insulatedBag;
  final String? courierNote;
  final DeliveryPartyPayload sender;
  final DeliveryPartyPayload recipient;
  final String paymentMethod; // CASH | WAVE | ORANGE_MONEY
  final String? phone;

  const CreateDeliveryRequest({
    required this.quoteId,
    required this.delay,
    required this.handover,
    this.insulatedBag = false,
    this.courierNote,
    required this.sender,
    required this.recipient,
    required this.paymentMethod,
    this.phone,
  });

  Map<String, dynamic> toJson() {
    final normalizedMethod = switch (paymentMethod.toUpperCase().trim()) {
      'WAVE' => 'WAVE',
      'ORANGE_MONEY' || 'OM' => 'ORANGE_MONEY',
      _ => 'CASH',
    };

    final normalizedHandover = switch (handover.toUpperCase().trim()) {
      'DOOR' || 'DOOR_TO_DOOR' => 'DOOR',
      _ => 'ENTRANCE',
    };

    return {
      'quoteId': quoteId,
      'delay': delay.toUpperCase().trim(),
      'handover': normalizedHandover,
      'insulatedBag': insulatedBag,
      if (courierNote != null && courierNote!.trim().isNotEmpty)
        'courierNote': courierNote!.trim(),
      'sender': sender.toJson(),
      'recipient': recipient.toJson(),
      'paymentMethod': normalizedMethod,
      if (phone != null && phone!.trim().isNotEmpty) 'phone': phone!.trim(),
    };
  }

  @override
  List<Object?> get props => [
        quoteId,
        delay,
        handover,
        insulatedBag,
        courierNote,
        sender,
        recipient,
        paymentMethod,
        phone,
      ];
}

/// Détail tarifaire figé côté serveur (`delivery.priceDetail`).
class DeliveryPriceDetailModel extends Equatable {
  final int basePrice;
  final int delayDiscount;
  final int doorToDoorFee;
  final int insulatedBagFee;

  const DeliveryPriceDetailModel({
    this.basePrice = 0,
    this.delayDiscount = 0,
    this.doorToDoorFee = 0,
    this.insulatedBagFee = 0,
  });

  factory DeliveryPriceDetailModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const DeliveryPriceDetailModel();
    return DeliveryPriceDetailModel(
      basePrice: (json['basePrice'] as num?)?.round() ?? 0,
      delayDiscount: (json['delayDiscount'] as num?)?.round() ?? 0,
      doorToDoorFee: (json['doorToDoorFee'] as num?)?.round() ?? 0,
      insulatedBagFee: (json['insulatedBagFee'] as num?)?.round() ?? 0,
    );
  }

  @override
  List<Object?> get props =>
      [basePrice, delayDiscount, doorToDoorFee, insulatedBagFee];
}

/// Informations de paiement retournées par POST /v1/deliveries (`payment`).
class DeliveryPaymentModel extends Equatable {
  final String method;
  final String status;
  final int amount;
  final String? message;
  final String? paymentUrl;
  final String? payToken;
  final String? orderId;

  const DeliveryPaymentModel({
    this.method = 'CASH',
    this.status = '',
    this.amount = 0,
    this.message,
    this.paymentUrl,
    this.payToken,
    this.orderId,
  });

  factory DeliveryPaymentModel.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const DeliveryPaymentModel();
    final url = (json['paymentUrl'] ??
            json['waveLaunchUrl'] ??
            json['checkoutUrl'] ??
            json['url'])
        ?.toString();
    return DeliveryPaymentModel(
      method: (json['method'] as String? ?? 'CASH').toUpperCase().trim(),
      status: (json['status'] as String? ?? '').toUpperCase().trim(),
      amount: (json['amount'] as num?)?.round() ?? 0,
      message: json['message']?.toString(),
      paymentUrl: (url != null && url.trim().isNotEmpty) ? url.trim() : null,
      payToken: json['payToken']?.toString(),
      orderId: json['orderId']?.toString(),
    );
  }

  @override
  List<Object?> get props =>
      [method, status, amount, message, paymentUrl, payToken, orderId];
}

/// Réponse complète de POST /v1/deliveries, GET /v1/deliveries/current et GET /v1/deliveries/{id}.
class DeliveryOrderModel extends Equatable {
  final String id;
  final String ref;
  final String status;
  final String category;
  final String categoryName;
  final String service;
  final String plannedPolyline;
  final List<LatLng> plannedPolylinePoints;
  final List<TrafficSegmentModel> plannedTraffic;
  final bool hasLiveRoute;
  final int distanceM;
  final int durationS;
  final int price;
  final String currency;
  final String delay;
  final DateTime? pickupBy;
  final DateTime? deliverBy;
  final DateTime? searchStartsAt;
  final DateTime? createdAt;
  final DateTime? paidAt;
  final DateTime? acceptedAt;
  final DateTime? arrivedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;
  final DateTime? deliveredAt;
  final int cancelFee;
  final String? cancelReason;
  final Map<String, dynamic>? refund;
  final String handover;
  final bool insulatedBag;
  final String? courierNote;
  final String? code; // Code à 4 chiffres à transmettre au destinataire
  final LatLng? pickupLocation;
  final String? pickupAddress;
  final String? pickupNote;
  final LatLng? dropoffLocation;
  final String? dropoffAddress;
  final List<RideStopQuoteModel> stops;
  final DeliveryPartyPayload? sender;
  final DeliveryPartyPayload? recipient;
  final DriverModel? driver;
  final DeliveryPriceDetailModel priceDetail;
  final DeliveryPaymentModel payment;
  final Map<String, dynamic> raw;

  const DeliveryOrderModel({
    required this.id,
    required this.ref,
    required this.status,
    required this.category,
    required this.categoryName,
    this.service = 'DELIVERY',
    this.plannedPolyline = '',
    this.plannedPolylinePoints = const [],
    this.plannedTraffic = const [],
    this.hasLiveRoute = false,
    this.distanceM = 0,
    this.durationS = 0,
    this.price = 0,
    this.currency = 'XOF',
    this.delay = 'IN_2H',
    this.pickupBy,
    this.deliverBy,
    this.searchStartsAt,
    this.createdAt,
    this.paidAt,
    this.acceptedAt,
    this.arrivedAt,
    this.startedAt,
    this.completedAt,
    this.cancelledAt,
    this.deliveredAt,
    this.cancelFee = 0,
    this.cancelReason,
    this.refund,
    this.handover = 'ENTRANCE',
    this.insulatedBag = false,
    this.courierNote,
    this.code,
    this.pickupLocation,
    this.pickupAddress,
    this.pickupNote,
    this.dropoffLocation,
    this.dropoffAddress,
    this.stops = const [],
    this.sender,
    this.recipient,
    this.driver,
    this.priceDetail = const DeliveryPriceDetailModel(),
    this.payment = const DeliveryPaymentModel(),
    this.raw = const {},
  });

  factory DeliveryOrderModel.fromJson(Map<String, dynamic> json) {
    final root = json['ride'] is Map
        ? Map<String, dynamic>.from(json['ride'] as Map)
        : json;
    final delivery = root['delivery'] is Map
        ? Map<String, dynamic>.from(root['delivery'] as Map)
        : const <String, dynamic>{};

    final routeObj = root['route'] is Map
        ? Map<String, dynamic>.from(root['route'] as Map)
        : (delivery['route'] is Map
            ? Map<String, dynamic>.from(delivery['route'] as Map)
            : null);

    final routePolyline =
        ((routeObj?['polyline'] ?? routeObj?['encodedPolyline']) as String?)
                ?.trim() ??
            '';
    final hasLiveRoute = routePolyline.isNotEmpty;
    final quoteObj = root['quote'] is Map
        ? Map<String, dynamic>.from(root['quote'] as Map)
        : null;
    final fallbackPoly = (root['plannedPolyline'] ??
            delivery['plannedPolyline'] ??
            root['polyline'] ??
            delivery['polyline'] ??
            quoteObj?['polyline'] ??
            json['plannedPolyline'] ??
            json['polyline'] ??
            '')
        .toString()
        .trim();
    final encodedPoly = hasLiveRoute ? routePolyline : fallbackPoly;
    final decodedPoints = encodedPoly.isNotEmpty
        ? RouteService.decodePolyline(encodedPoly)
        : <LatLng>[];

    final rawTraffic = (routeObj?['traffic'] ??
            root['plannedTraffic'] ??
            delivery['plannedTraffic'] ??
            json['plannedTraffic'] ??
            root['traffic'] ??
            delivery['traffic']) as List<dynamic>? ??
        const [];
    final traffic = rawTraffic
        .whereType<Map>()
        .map((e) => TrafficSegmentModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final rawPayment = root['payment'] is Map
        ? Map<String, dynamic>.from(root['payment'] as Map)
        : (json['payment'] is Map
            ? Map<String, dynamic>.from(json['payment'] as Map)
            : null);

    final pickupMap = root['pickup'] is Map
        ? Map<String, dynamic>.from(root['pickup'] as Map)
        : null;
    final dropoffMap = root['dropoff'] is Map
        ? Map<String, dynamic>.from(root['dropoff'] as Map)
        : null;

    LatLng? parseLatLng(Map<String, dynamic>? m) {
      if (m == null) return null;
      final lat = (m['lat'] as num?)?.toDouble();
      final lng = (m['lng'] as num?)?.toDouble();
      if (lat != null && lng != null) return LatLng(lat, lng);
      return null;
    }

    DriverModel? parsedDriver;
    if (root['driver'] is Map) {
      try {
        parsedDriver = DriverModel.fromRideJson(
          root,
          fallbackRating: 0.0,
        );
      } catch (_) {
        try {
          parsedDriver = DriverModel.fromJson(
            Map<String, dynamic>.from(root['driver'] as Map),
          );
        } catch (_) {}
      }
    }

    DateTime? parseDate(dynamic raw) =>
        raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;

    return DeliveryOrderModel(
      id: (root['id'] ?? root['_id'] ?? json['id'] ?? '').toString(),
      ref: (root['ref'] ?? json['ref'] ?? '').toString(),
      status: (root['status'] ?? json['status'] ?? '').toString().toUpperCase(),
      category: (root['category'] ?? '').toString().toUpperCase(),
      categoryName: (root['categoryName'] ?? '').toString(),
      service: (root['service'] ?? 'DELIVERY').toString().toUpperCase(),
      plannedPolyline: encodedPoly,
      plannedPolylinePoints: decodedPoints,
      plannedTraffic: traffic,
      hasLiveRoute: hasLiveRoute && decodedPoints.length >= 2,
      distanceM: (root['distanceM'] as num?)?.round() ?? 0,
      durationS: (root['durationS'] as num?)?.round() ?? 0,
      price: (root['price'] as num?)?.round() ?? 0,
      currency: (root['currency'] ?? 'XOF').toString(),
      delay: (delivery['delay'] ?? 'IN_2H').toString().toUpperCase(),
      pickupBy: parseDate(delivery['pickupBy']),
      deliverBy: parseDate(delivery['deliverBy']),
      searchStartsAt: parseDate(delivery['searchStartsAt']),
      createdAt: parseDate(root['createdAt']),
      paidAt: parseDate(root['paidAt']),
      acceptedAt: parseDate(root['acceptedAt']),
      arrivedAt: parseDate(root['arrivedAt']),
      startedAt: parseDate(root['startedAt']),
      completedAt: parseDate(root['completedAt']),
      cancelledAt: parseDate(root['cancelledAt']),
      deliveredAt: parseDate(delivery['deliveredAt']),
      cancelFee: (root['cancelFee'] as num?)?.round() ?? 0,
      cancelReason: root['cancelReason']?.toString(),
      refund: root['refund'] is Map
          ? Map<String, dynamic>.from(root['refund'] as Map)
          : null,
      handover: (delivery['handover'] ?? 'ENTRANCE').toString().toUpperCase(),
      insulatedBag: delivery['insulatedBag'] == true,
      courierNote: delivery['courierNote']?.toString(),
      code: delivery['code']?.toString(),
      pickupLocation: parseLatLng(pickupMap),
      pickupAddress: pickupMap?['address']?.toString(),
      pickupNote: pickupMap?['note']?.toString(),
      dropoffLocation: parseLatLng(dropoffMap),
      dropoffAddress: dropoffMap?['address']?.toString(),
      stops: _parseStops(root, json, delivery),
      sender: delivery['sender'] is Map
          ? DeliveryPartyPayload.fromJson(
              Map<String, dynamic>.from(delivery['sender'] as Map),
            )
          : null,
      recipient: delivery['recipient'] is Map
          ? DeliveryPartyPayload.fromJson(
              Map<String, dynamic>.from(delivery['recipient'] as Map),
            )
          : null,
      driver: parsedDriver,
      priceDetail: DeliveryPriceDetailModel.fromJson(
        delivery['priceDetail'] is Map
            ? Map<String, dynamic>.from(delivery['priceDetail'] as Map)
            : null,
      ),
      payment: DeliveryPaymentModel.fromJson(rawPayment),
      raw: json,
    );
  }

  static List<RideStopQuoteModel> _parseStops(
    Map<String, dynamic> root,
    Map<String, dynamic> json,
    Map<String, dynamic> delivery,
  ) {
    final candidates = <dynamic>[
      root['stops'],
      delivery['stops'],
      json['stops'],
      root['quote'] is Map ? (root['quote'] as Map)['stops'] : null,
      root['waypoints'],
    ];
    for (final candidate in candidates) {
      if (candidate is List && candidate.isNotEmpty) {
        return candidate
            .whereType<Map>()
            .map((e) =>
                RideStopQuoteModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    }
    return const [];
  }

  bool get isNoDriver => status.toUpperCase() == 'NO_DRIVER';

  bool get isCancelled {
    final s = status.toUpperCase().trim();
    return s == 'CANCELLED' ||
        s.contains('CANCEL') ||
        s.contains('REJECT') ||
        s.contains('DECLIN') ||
        s.contains('ABORT') ||
        s == 'NO_DRIVER' ||
        s == 'NO_SHOW' ||
        s == 'EXPIRED';
  }

  bool get isCompleted {
    final s = status.toUpperCase();
    return s == 'COMPLETED' || s == 'DELIVERED' || s == 'FINISHED';
  }

  bool get isActive => id.isNotEmpty && !isCancelled && !isCompleted;

  int get refundAmount {
    final rawAmt = refund?['amount'] ?? refund?['refundAmount'];
    if (rawAmt is num) return rawAmt.round();
    return 0;
  }

  /// Étape du stepper (1..5) déduite strictement du statut backend / WebSocket :
  /// 1: SEARCHING | 2: ACCEPTED | 3: DRIVER_ARRIVED | 4: IN_PROGRESS | 5: COMPLETED
  int get trackingStep {
    final s = status.toUpperCase().trim();
    if (isCompleted) return 5;
    if (s == 'SEARCHING' || s == 'PAYMENT_PENDING' || s == 'PENDING') {
      return 1;
    }
    if (s == 'IN_PROGRESS' ||
        s == 'STARTED' ||
        s == 'PICKED_UP' ||
        s == 'DELIVERING' ||
        s == 'EN_ROUTE_TO_DROPOFF') {
      return 4;
    }
    if (s == 'DRIVER_ARRIVED' || s == 'ARRIVED' || s == 'AT_PICKUP') {
      return 3;
    }
    if (s == 'ACCEPTED' ||
        s == 'DRIVER_ACCEPTED' ||
        s == 'DRIVER_ASSIGNED' ||
        s == 'ASSIGNED' ||
        s == 'APPROACHING' ||
        s == 'EN_ROUTE' ||
        s == 'DRIVER_ARRIVING') {
      return 2;
    }
    if (isCancelled) {
      if (isNoDriver || s == 'EXPIRED' || driver == null) {
        return 1;
      }
      if (startedAt != null) return 4;
      if (arrivedAt != null) return 3;
      if (acceptedAt != null || driver != null) return 2;
      return 1;
    }
    if (driver != null) return 2;
    return 1; // SEARCHING / PAYMENT_PENDING
  }

  DeliveryOrderModel copyWith({
    String? status,
    DriverModel? driver,
    bool clearDriver = false,
    String? plannedPolyline,
    List<LatLng>? plannedPolylinePoints,
    List<TrafficSegmentModel>? plannedTraffic,
    bool? hasLiveRoute,
    int? cancelFee,
    String? cancelReason,
    Map<String, dynamic>? refund,
    DateTime? cancelledAt,
    List<RideStopQuoteModel>? stops,
  }) {
    return DeliveryOrderModel(
      id: id,
      ref: ref,
      status: status ?? this.status,
      category: category,
      categoryName: categoryName,
      service: service,
      plannedPolyline: plannedPolyline ?? this.plannedPolyline,
      plannedPolylinePoints:
          plannedPolylinePoints ?? this.plannedPolylinePoints,
      plannedTraffic: plannedTraffic ?? this.plannedTraffic,
      hasLiveRoute: hasLiveRoute ?? this.hasLiveRoute,
      distanceM: distanceM,
      durationS: durationS,
      price: price,
      currency: currency,
      delay: delay,
      pickupBy: pickupBy,
      deliverBy: deliverBy,
      searchStartsAt: searchStartsAt,
      createdAt: createdAt,
      paidAt: paidAt,
      acceptedAt: acceptedAt,
      arrivedAt: arrivedAt,
      startedAt: startedAt,
      completedAt: completedAt,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      deliveredAt: deliveredAt,
      cancelFee: cancelFee ?? this.cancelFee,
      cancelReason: cancelReason ?? this.cancelReason,
      refund: refund ?? this.refund,
      handover: handover,
      insulatedBag: insulatedBag,
      courierNote: courierNote,
      code: code,
      pickupLocation: pickupLocation,
      pickupAddress: pickupAddress,
      pickupNote: pickupNote,
      dropoffLocation: dropoffLocation,
      dropoffAddress: dropoffAddress,
      stops: stops ?? this.stops,
      sender: sender,
      recipient: recipient,
      driver: clearDriver ? null : (driver ?? this.driver),
      priceDetail: priceDetail,
      payment: payment,
      raw: raw,
    );
  }

  @override
  List<Object?> get props => [
        id,
        ref,
        status,
        category,
        categoryName,
        service,
        plannedPolyline,
        plannedPolylinePoints,
        plannedTraffic,
        hasLiveRoute,
        distanceM,
        durationS,
        price,
        currency,
        delay,
        pickupBy,
        deliverBy,
        searchStartsAt,
        createdAt,
        paidAt,
        acceptedAt,
        arrivedAt,
        startedAt,
        completedAt,
        cancelledAt,
        deliveredAt,
        cancelFee,
        cancelReason,
        refund,
        handover,
        insulatedBag,
        courierNote,
        code,
        pickupLocation,
        pickupAddress,
        pickupNote,
        dropoffLocation,
        dropoffAddress,
        stops,
        sender,
        recipient,
        driver,
        priceDetail,
        payment,
      ];
}

/// Résultat renvoyé par POST /v1/deliveries/{id}/cancel.
class DeliveryCancelResultModel extends Equatable {
  final String status;
  final int cancelFee;
  final int refundAmount;
  final String reason;
  final String? message;
  final Map<String, dynamic>? refund;
  final DeliveryOrderModel? updatedOrder;
  final Map<String, dynamic> raw;

  const DeliveryCancelResultModel({
    this.status = 'CANCELLED',
    this.cancelFee = 0,
    this.refundAmount = 0,
    this.reason = '',
    this.message,
    this.refund,
    this.updatedOrder,
    this.raw = const {},
  });

  factory DeliveryCancelResultModel.fromJson(
    Map<String, dynamic> json, {
    String defaultReason = '',
  }) {
    final root = json['ride'] is Map
        ? Map<String, dynamic>.from(json['ride'] as Map)
        : json;

    final rawFee = root['cancelFee'] ?? root['fee'] ?? json['cancelFee'] ?? json['fee'];
    final fee = (rawFee as num?)?.round() ?? 0;

    final refundMap = root['refund'] is Map
        ? Map<String, dynamic>.from(root['refund'] as Map)
        : (json['refund'] is Map
            ? Map<String, dynamic>.from(json['refund'] as Map)
            : null);

    final rawRefundAmt = refundMap?['amount'] ??
        refundMap?['refundAmount'] ??
        root['refundAmount'] ??
        json['refundAmount'];
    final refundAmt = (rawRefundAmt as num?)?.round() ?? 0;

    final status =
        (root['status'] ?? json['status'] ?? 'CANCELLED').toString().toUpperCase();
    final reason = (root['cancelReason'] ??
            root['reason'] ??
            json['cancelReason'] ??
            json['reason'] ??
            defaultReason)
        .toString();
    final message = (root['message'] ?? json['message'])?.toString();

    DeliveryOrderModel? parsedOrder;
    if ((root['id'] ?? root['_id']) != null) {
      try {
        parsedOrder = DeliveryOrderModel.fromJson(json);
      } catch (_) {}
    }

    return DeliveryCancelResultModel(
      status: status.isNotEmpty ? status : 'CANCELLED',
      cancelFee: fee,
      refundAmount: refundAmt,
      reason: reason,
      message: message,
      refund: refundMap,
      updatedOrder: parsedOrder,
      raw: json,
    );
  }

  @override
  List<Object?> get props => [
        status,
        cancelFee,
        refundAmount,
        reason,
        message,
        refund,
        updatedOrder,
      ];
}

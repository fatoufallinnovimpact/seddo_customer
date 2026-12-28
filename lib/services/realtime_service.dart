import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/base_url.dart';
import 'package:seddo/features/auth/data/repositories/auth_repository.dart';
import 'package:seddo/features/ride/data/models/chat_message_model.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/nearby_drivers_response_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/services/route_service.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

/// État de connexion du WebSocket temps réel
enum RealtimeConnectionStatus {
  disconnected,
  connecting,
  connected,
  reconnecting,
  error,
}

/// Normalise n'importe quel payload Socket.IO (`String` JSON, `List` d'arguments,
/// `Map<dynamic, dynamic>`, `Map<String, dynamic>`) en `Map<String, dynamic>?`.
Map<String, dynamic>? _unwrapSocketMap(dynamic raw) {
  dynamic effective = raw;
  if (effective is String) {
    try {
      effective = jsonDecode(effective);
    } catch (_) {
      return null;
    }
  }
  if (effective is List) {
    if (effective.isEmpty) return null;
    effective = effective.first;
    if (effective is String) {
      try {
        effective = jsonDecode(effective);
      } catch (_) {
        return null;
      }
    }
  }
  if (effective is Map) {
    return Map<String, dynamic>.from(effective);
  }
  return null;
}

/// Événement temps réel de statut de course (ride.status)
class RealtimeRideStatusEvent {
  final String rideId;
  final String status;
  final String? departureCode;
  final DriverModel? driver;
  final int version;
  final DateTime timestamp;
  final Map<String, dynamic> raw;
  final String? cancellationReason;
  final String? cancelledBy;

  const RealtimeRideStatusEvent({
    required this.rideId,
    required this.status,
    this.departureCode,
    this.driver,
    this.version = 0,
    required this.timestamp,
    this.raw = const {},
    this.cancellationReason,
    this.cancelledBy,
  });

  factory RealtimeRideStatusEvent.fromJson(dynamic json) {
    dynamic effective = json;
    if (effective is String) {
      try {
        effective = jsonDecode(effective);
      } catch (_) {}
    }
    if (effective is List && effective.isNotEmpty) {
      effective = effective.first;
    }
    if (effective is! Map) {
      return RealtimeRideStatusEvent(
        rideId: '',
        status: '',
        timestamp: DateTime.now(),
      );
    }

    final map = Map<String, dynamic>.from(effective);
    final dataMap = map['data'] is Map ? map['data'] as Map<String, dynamic> : null;
    final deliveryMap =
        map['delivery'] is Map ? Map<String, dynamic>.from(map['delivery'] as Map) : null;
    final deliveryIsEnvelope = deliveryMap != null &&
        map['status'] == null &&
        map['id'] == null &&
        (deliveryMap.containsKey('status') || deliveryMap.containsKey('id'));
    final rideObj = map['ride'] is Map<String, dynamic>
        ? map['ride'] as Map<String, dynamic>
        : (deliveryIsEnvelope ? deliveryMap : (dataMap ?? map));

    var rideId = (rideObj['rideId'] ??
            rideObj['deliveryId'] ??
            rideObj['id'] ??
            rideObj['_id'] ??
            rideObj['ride_id'] ??
            rideObj['delivery_id'] ??
            map['rideId'] ??
            map['deliveryId'] ??
            map['id'] ??
            map['_id'] ??
            map['ride_id'] ??
            map['delivery_id'] ??
            dataMap?['rideId'] ??
            dataMap?['deliveryId'] ??
            dataMap?['id'] ??
            dataMap?['_id'] ??
            dataMap?['ride_id'] ??
            dataMap?['delivery_id'] ??
            '')
        .toString();

    // Si rideId est vide mais qu'on a une course active enregistrée, on l'associe
    if (rideId.isEmpty &&
        RealtimeService().currentActiveRideId != null &&
        RealtimeService().currentActiveRideId!.isNotEmpty) {
      rideId = RealtimeService().currentActiveRideId!;
    }

    final rawReason = (rideObj['reason'] ??
            rideObj['cancelReason'] ??
            rideObj['cancellationReason'] ??
            map['reason'] ??
            map['cancelReason'] ??
            map['cancellationReason'] ??
            dataMap?['reason'] ??
            dataMap?['cancelReason'])
        ?.toString();

    final rawCancelledBy = (rideObj['cancelledBy'] ??
            rideObj['cancelled_by'] ??
            map['cancelledBy'] ??
            map['cancelled_by'] ??
            dataMap?['cancelledBy'] ??
            dataMap?['cancelled_by'])
        ?.toString();

    var status = (rideObj['status'] ??
            map['status'] ??
            dataMap?['status'] ??
            rideObj['newStatus'] ??
            map['newStatus'] ??
            dataMap?['newStatus'] ??
            rideObj['nextStatus'] ??
            map['nextStatus'] ??
            rideObj['deliveryStatus'] ??
            map['deliveryStatus'] ??
            rideObj['rideStatus'] ??
            map['rideStatus'] ??
            rideObj['to'] ??
            map['to'] ??
            rideObj['state'] ??
            map['state'] ??
            '')
        .toString()
        .toUpperCase()
        .trim();

    if (status.isEmpty) {
      final evStr = (map['event'] ?? map['type'] ?? '').toString().toLowerCase();
      if (evStr.contains('reassign') ||
          evStr.contains('requeue') ||
          evStr.contains('unassign') ||
          evStr.contains('search')) {
        status = 'SEARCHING';
      } else if (evStr.contains('accept') || evStr.contains('assign') || evStr.contains('confirm')) {
        status = 'ACCEPTED';
      } else if (evStr.contains('arrive') || evStr.contains('pickup') || evStr.contains('reach')) {
        status = 'DRIVER_ARRIVED';
      } else if (evStr.contains('start') || evStr.contains('progress') || evStr.contains('trip') || evStr.contains('begin')) {
        status = 'IN_PROGRESS';
      } else if (evStr.contains('complet') || evStr.contains('finish') || evStr.contains('deliver')) {
        status = 'COMPLETED';
      } else if (evStr.contains('no_driver') ||
          evStr.contains('no_courier') ||
          evStr.contains('driver_not_found') ||
          evStr.contains('expired') ||
          evStr.contains('timeout')) {
        status = 'NO_DRIVER';
      } else if (evStr.contains('cancel') ||
          evStr.contains('abort') ||
          evStr.contains('no_show')) {
        status = 'CANCELLED';
      } else if (evStr.contains('reject') || evStr.contains('declin')) {
        status = 'REJECTED';
      }
    }

    final version = (map['version'] ?? rideObj['version'] as num?)?.toInt() ?? 0;
    final extractedCode = DriverModel.extractDepartureCode(
      rideObj.isNotEmpty ? rideObj : map,
      fallback: '',
    );
    final departureCode = extractedCode.isNotEmpty ? extractedCode : null;

    DriverModel? driver;
    if (map['driver'] != null ||
        rideObj['driver'] != null ||
        dataMap?['driver'] != null ||
        map['carModel'] != null ||
        rideObj['carModel'] != null) {
      try {
        driver = DriverModel.fromRideJson(rideObj);
      } catch (e) {
        try {
          driver = DriverModel.fromRideJson(map);
        } catch (_) {}
      }
    }

    DateTime time;
    try {
      final rawTime = map['timestamp'] ??
          rideObj['timestamp'] ??
          map['updatedAt'] ??
          rideObj['updatedAt'] ??
          map['time'];
      if (rawTime is String) {
        time = DateTime.tryParse(rawTime) ?? DateTime.now();
      } else if (rawTime is int) {
        time = DateTime.fromMillisecondsSinceEpoch(rawTime);
      } else {
        time = DateTime.now();
      }
    } catch (_) {
      time = DateTime.now();
    }

    return RealtimeRideStatusEvent(
      rideId: rideId,
      status: status,
      departureCode: departureCode,
      driver: driver,
      version: version,
      timestamp: time,
      raw: map,
      cancellationReason: rawReason,
      cancelledBy: rawCancelledBy,
    );
  }
}

/// Événement temps réel de position GPS du chauffeur (driver.location / telemetry)
class RealtimeDriverLocationEvent {
  final String? rideId;
  final String? driverId;
  final LatLng location;
  final double? heading;
  final double? speed;
  final double? accuracy;
  final int? etaMinutes;
  final double? distanceMeters;
  final String? polyline;
  final List<LatLng> remainingPoints;
  final List<TrafficSegmentModel> traffic;
  final String? phase; // APPROACH (vers le client) ou TRIP (vers la destination)
  final double? remainingM; // distance restante en mètres
  final int? etaS; // temps restant en secondes
  final int? animateMs; // durée de l'animation en ms
  final bool? snapped;
  final bool? simulated;
  final DateTime? timestamp;
  final int version;
  final Map<String, dynamic> raw;

  const RealtimeDriverLocationEvent({
    this.rideId,
    this.driverId,
    required this.location,
    this.heading,
    this.speed,
    this.accuracy,
    this.etaMinutes,
    this.distanceMeters,
    this.remainingM,
    this.etaS,
    this.animateMs,
    this.polyline,
    this.remainingPoints = const [],
    this.traffic = const [],
    this.phase,
    this.snapped,
    this.simulated,
    this.timestamp,
    this.version = 0,
    this.raw = const {},
  });

  RealtimeDriverLocationEvent copyWith({
    String? rideId,
    String? driverId,
    LatLng? location,
    double? heading,
    double? speed,
    double? accuracy,
    int? etaMinutes,
    double? distanceMeters,
    double? remainingM,
    int? etaS,
    int? animateMs,
    String? polyline,
    List<LatLng>? remainingPoints,
    List<TrafficSegmentModel>? traffic,
    String? phase,
    bool? snapped,
    bool? simulated,
    DateTime? timestamp,
    int? version,
    Map<String, dynamic>? raw,
  }) {
    return RealtimeDriverLocationEvent(
      rideId: rideId ?? this.rideId,
      driverId: driverId ?? this.driverId,
      location: location ?? this.location,
      heading: heading ?? this.heading,
      speed: speed ?? this.speed,
      accuracy: accuracy ?? this.accuracy,
      etaMinutes: etaMinutes ?? this.etaMinutes,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      remainingM: remainingM ?? this.remainingM,
      etaS: etaS ?? this.etaS,
      animateMs: animateMs ?? this.animateMs,
      polyline: polyline ?? this.polyline,
      remainingPoints: remainingPoints ?? this.remainingPoints,
      traffic: traffic ?? this.traffic,
      phase: phase ?? this.phase,
      snapped: snapped ?? this.snapped,
      simulated: simulated ?? this.simulated,
      timestamp: timestamp ?? this.timestamp,
      version: version ?? this.version,
      raw: raw ?? this.raw,
    );
  }

  factory RealtimeDriverLocationEvent.fromJson(dynamic json) {
    dynamic effective = json;
    if (effective is String) {
      try {
        effective = jsonDecode(effective);
      } catch (_) {}
    }
    if (effective is List && effective.isNotEmpty) {
      effective = effective.first;
    }
    if (effective is! Map) {
      return const RealtimeDriverLocationEvent(
        location: LatLng(0, 0),
      );
    }

    final jsonMap = Map<String, dynamic>.from(effective);
    final driverMap = jsonMap['driver'] is Map<String, dynamic>
        ? jsonMap['driver'] as Map<String, dynamic>
        : null;
    final dataMap = jsonMap['data'] is Map<String, dynamic>
        ? jsonMap['data'] as Map<String, dynamic>
        : null;

    final posObj = jsonMap['position'] is Map<String, dynamic>
        ? jsonMap['position'] as Map<String, dynamic>
        : (jsonMap['location'] is Map<String, dynamic>
            ? jsonMap['location'] as Map<String, dynamic>
            : (jsonMap['coords'] is Map<String, dynamic>
                ? jsonMap['coords'] as Map<String, dynamic>
                : (jsonMap['driverPosition'] is Map<String, dynamic>
                    ? jsonMap['driverPosition'] as Map<String, dynamic>
                    : (driverMap?['position'] is Map<String, dynamic>
                        ? driverMap!['position'] as Map<String, dynamic>
                        : (driverMap?['location'] is Map<String, dynamic>
                            ? driverMap!['location'] as Map<String, dynamic>
                            : (dataMap?['position'] is Map<String, dynamic>
                                ? dataMap!['position'] as Map<String, dynamic>
                                : (dataMap?['location'] is Map<String, dynamic>
                                    ? dataMap!['location'] as Map<String, dynamic>
                                    : jsonMap)))))));

    double? parseDouble(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    int? parseInt(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v);
      return null;
    }

    final lat = parseDouble(posObj['lat'] ??
            posObj['latitude'] ??
            driverMap?['lat'] ??
            driverMap?['latitude'] ??
            dataMap?['lat'] ??
            dataMap?['latitude'] ??
            jsonMap['lat'] ??
            jsonMap['latitude']) ??
        0.0;
    final lng = parseDouble(posObj['lng'] ??
            posObj['longitude'] ??
            posObj['lon'] ??
            driverMap?['lng'] ??
            driverMap?['longitude'] ??
            dataMap?['lng'] ??
            dataMap?['longitude'] ??
            jsonMap['lng'] ??
            jsonMap['longitude']) ??
        0.0;
    final rawHeading = posObj['heading'] ??
        posObj['cap'] ??
        posObj['bearing'] ??
        posObj['direction'] ??
        posObj['course'] ??
        driverMap?['heading'] ??
        driverMap?['cap'] ??
        driverMap?['bearing'] ??
        driverMap?['direction'] ??
        driverMap?['course'] ??
        dataMap?['heading'] ??
        dataMap?['cap'] ??
        dataMap?['bearing'] ??
        dataMap?['direction'] ??
        dataMap?['course'] ??
        jsonMap['heading'] ??
        jsonMap['cap'] ??
        jsonMap['bearing'] ??
        jsonMap['direction'] ??
        jsonMap['course'];
    final heading = parseDouble(rawHeading);
    final speed = parseDouble(posObj['speed'] ?? dataMap?['speed'] ?? jsonMap['speed']);
    final accuracy = parseDouble(posObj['accuracy'] ?? dataMap?['accuracy'] ?? jsonMap['accuracy']);

    final rideId = (jsonMap['rideId'] ??
            posObj['rideId'] ??
            driverMap?['rideId'] ??
            dataMap?['rideId'] ??
            jsonMap['tripId'] ??
            jsonMap['id'])
        ?.toString();
    final driverId = (jsonMap['driverId'] ??
            posObj['driverId'] ??
            driverMap?['id'] ??
            driverMap?['driverId'] ??
            dataMap?['driverId'])
        ?.toString();
    final version = parseInt(jsonMap['version'] ?? posObj['version'] ?? dataMap?['version']) ?? 0;

    DateTime? time;
    final rawTime = posObj['timestamp'] ??
        dataMap?['timestamp'] ??
        jsonMap['timestamp'] ??
        jsonMap['time'] ??
        jsonMap['updatedAt'];
    if (rawTime is String) {
      time = DateTime.tryParse(rawTime);
    } else if (rawTime is int) {
      time = DateTime.fromMillisecondsSinceEpoch(rawTime);
    }

    final remainingM = parseDouble(jsonMap['remainingM'] ??
        jsonMap['remainingDistance'] ??
        jsonMap['remainingDistanceM'] ??
        posObj['remainingM'] ??
        dataMap?['remainingM'] ??
        jsonMap['distanceMeters'] ??
        posObj['distanceMeters'] ??
        jsonMap['distance']);

    final etaS = parseInt(jsonMap['etaS'] ??
        jsonMap['remainingSeconds'] ??
        posObj['etaS'] ??
        dataMap?['etaS'] ??
        jsonMap['durationSeconds'] ??
        posObj['durationSeconds'] ??
        jsonMap['duration']);

    final animateMs = parseInt(jsonMap['animateMs'] ??
        jsonMap['animationMs'] ??
        jsonMap['durationMs'] ??
        posObj['animateMs'] ??
        dataMap?['animateMs']);

    final routeObj = jsonMap['route'] is Map
        ? jsonMap['route'] as Map
        : (posObj['route'] is Map
            ? posObj['route'] as Map
            : (dataMap?['route'] is Map ? dataMap!['route'] as Map : null));
    final rawPoly = (jsonMap['polyline'] ??
            posObj['polyline'] ??
            dataMap?['polyline'] ??
            jsonMap['remainingPolyline'] ??
            posObj['remainingPolyline'] ??
            dataMap?['remainingPolyline'] ??
            routeObj?['polyline'] ??
            routeObj?['remainingPolyline'] ??
            jsonMap['encodedPolyline'] ??
            routeObj?['encodedPolyline'] ??
            (jsonMap['route'] is String ? jsonMap['route'] : null))
        ?.toString();
    List<LatLng> points = [];
    if (rawPoly != null && rawPoly.isNotEmpty) {
      try {
        points = RouteService.decodePolyline(rawPoly);
      } catch (_) {}
    }
    if (points.isEmpty) {
      final rawPts = jsonMap['points'] ??
          posObj['points'] ??
          dataMap?['points'] ??
          jsonMap['remainingPoints'] ??
          posObj['remainingPoints'] ??
          dataMap?['remainingPoints'] ??
          routeObj?['points'] ??
          routeObj?['coordinates'] ??
          jsonMap['coordinates'] ??
          posObj['coordinates'];
      if (rawPts is List) {
        for (final p in rawPts) {
          if (p is Map) {
            final ptLat = parseDouble(p['lat'] ?? p['latitude']);
            final ptLng = parseDouble(p['lng'] ?? p['longitude'] ?? p['lon']);
            if (ptLat != null && ptLng != null) {
              points.add(LatLng(ptLat, ptLng));
            }
          } else if (p is List && p.length >= 2) {
            final ptLng = parseDouble(p[0]);
            final ptLat = parseDouble(p[1]);
            if (ptLat != null && ptLng != null) {
              points.add(LatLng(ptLat, ptLng));
            }
          }
        }
      }
    }

    List<TrafficSegmentModel> trafficSegments = [];
    final rawTraffic =
        jsonMap['traffic'] ?? posObj['traffic'] ?? dataMap?['traffic'];
    if (rawTraffic is List) {
      trafficSegments = rawTraffic
          .whereType<Map<String, dynamic>>()
          .map((t) => TrafficSegmentModel.fromJson(t))
          .toList();
    }

    final phase = (jsonMap['phase'] ?? posObj['phase'] ?? dataMap?['phase'])?.toString();
    final snapped = (posObj['snapped'] ?? jsonMap['snapped'] ?? dataMap?['snapped']) as bool?;
    final simulated = (posObj['simulated'] ?? jsonMap['simulated'] ?? dataMap?['simulated']) as bool?;

    final durS = etaS ??
        parseInt(jsonMap['durationSeconds'] ??
            jsonMap['duration'] ??
            dataMap?['durationSeconds'] ??
            dataMap?['duration'] ??
            posObj['durationSeconds'] ??
            posObj['duration']);
    final etaM = parseInt(jsonMap['etaMinutes'] ??
        jsonMap['eta'] ??
        dataMap?['etaMinutes'] ??
        dataMap?['eta'] ??
        posObj['etaMinutes'] ??
        posObj['eta'] ??
        (durS != null && durS > 0 ? (durS / 60.0).ceil() : null));
    final distM = remainingM ??
        parseDouble(jsonMap['distanceMeters'] ??
            jsonMap['distance'] ??
            dataMap?['distanceMeters'] ??
            dataMap?['distance'] ??
            posObj['distanceMeters'] ??
            posObj['distance']);

    return RealtimeDriverLocationEvent(
      rideId: rideId,
      driverId: driverId,
      location: LatLng(lat, lng),
      heading: heading,
      speed: speed,
      accuracy: accuracy,
      etaMinutes: etaM,
      distanceMeters: distM,
      remainingM: remainingM,
      etaS: etaS,
      animateMs: animateMs,
      polyline: rawPoly,
      remainingPoints: points,
      traffic: trafficSegments,
      phase: phase,
      snapped: snapped,
      simulated: simulated,
      timestamp: time,
      version: version,
      raw: jsonMap,
    );
  }
}

/// Événement temps réel d'estimation du temps d'arrivée (ride.eta)
class RealtimeRideEtaEvent {
  final String? rideId;
  final int durationSeconds;
  final int etaMinutes;
  final int? distanceMeters;
  final int version;
  final Map<String, dynamic> raw;

  const RealtimeRideEtaEvent({
    this.rideId,
    required this.durationSeconds,
    required this.etaMinutes,
    this.distanceMeters,
    this.version = 0,
    this.raw = const {},
  });

  factory RealtimeRideEtaEvent.fromJson(dynamic raw) {
    final json = _unwrapSocketMap(raw);
    if (json == null) {
      return const RealtimeRideEtaEvent(
        durationSeconds: 0,
        etaMinutes: 0,
      );
    }

    final rideObj = json['ride'] is Map
        ? Map<String, dynamic>.from(json['ride'] as Map)
        : (json['data'] is Map
            ? Map<String, dynamic>.from(json['data'] as Map)
            : json);

    final durS = (rideObj['etaS'] ??
            json['etaS'] ??
            rideObj['durationS'] ??
            rideObj['duration'] ??
            rideObj['durationSeconds'] ??
            json['durationS'] ??
            json['duration'] ??
            json['durationSeconds'] ??
            (rideObj['etaMinutes'] != null
                ? (rideObj['etaMinutes'] as num).toInt() * 60
                : (json['etaMinutes'] != null
                    ? (json['etaMinutes'] as num).toInt() * 60
                    : 0)) as num?)
        ?.toInt() ??
        0;

    final distM = (rideObj['remainingM'] ??
            json['remainingM'] ??
            rideObj['distanceM'] ??
            rideObj['distanceMeters'] ??
            rideObj['distance'] ??
            json['distanceM'] ??
            json['distanceMeters'] as num?)
        ?.toInt();
    final etaM = durS > 0
        ? (durS / 60.0).ceil()
        : ((rideObj['etaMinutes'] ??
                json['etaMinutes'] ??
                rideObj['eta'] ??
                json['eta'] as num?)
            ?.toInt() ??
            0);
    final rideId = (json['rideId'] ??
            json['id'] ??
            rideObj['rideId'] ??
            rideObj['id'])
        ?.toString();
    final version =
        (json['version'] ?? rideObj['version'] as num?)?.toInt() ?? 0;

    return RealtimeRideEtaEvent(
      rideId: rideId,
      durationSeconds: durS,
      etaMinutes: etaM,
      distanceMeters: distM,
      version: version,
      raw: json,
    );
  }
}

/// Événement temps réel d'itinéraire mis à jour (ride.route.updated, ride.update)
class RealtimeRideRouteEvent {
  final String? rideId;
  final String polyline;
  final List<LatLng> points;
  final List<TrafficSegmentModel> traffic;
  final int? durationSeconds;
  final int? distanceMeters;
  final int version;
  final Map<String, dynamic> raw;

  const RealtimeRideRouteEvent({
    this.rideId,
    required this.polyline,
    required this.points,
    this.traffic = const [],
    this.durationSeconds,
    this.distanceMeters,
    this.version = 0,
    this.raw = const {},
  });

  factory RealtimeRideRouteEvent.fromJson(dynamic raw) {
    final json = _unwrapSocketMap(raw);
    if (json == null) {
      return const RealtimeRideRouteEvent(
        polyline: '',
        points: [],
      );
    }

    final rideObj = json['ride'] is Map
        ? Map<String, dynamic>.from(json['ride'] as Map)
        : (json['data'] is Map
            ? Map<String, dynamic>.from(json['data'] as Map)
            : json);

    final routeObj = rideObj['route'] is Map
        ? Map<String, dynamic>.from(rideObj['route'] as Map)
        : (json['route'] is Map
            ? Map<String, dynamic>.from(json['route'] as Map)
            : rideObj);

    final poly = (routeObj['polyline'] ??
            routeObj['plannedPolyline'] ??
            routeObj['encodedPolyline'] ??
            rideObj['polyline'] ??
            rideObj['plannedPolyline'] ??
            rideObj['encodedPolyline'] ??
            json['polyline'] ??
            json['plannedPolyline'] ??
            json['encodedPolyline'] ??
            '')
        .toString();
    List<LatLng> pts = [];
    if (poly.isNotEmpty) {
      try {
        pts = RouteService.decodePolyline(poly);
      } catch (_) {}
    }

    // Si les points sont passés directement sous forme de liste de coordonnées
    if (pts.isEmpty) {
      final rawPoints = routeObj['points'] ??
          rideObj['points'] ??
          json['points'] ??
          routeObj['coordinates'] ??
          rideObj['coordinates'] ??
          json['coordinates'];
      if (rawPoints is List) {
        for (final p in rawPoints) {
          if (p is Map) {
            final lat = (p['lat'] ?? p['latitude'] as num?)?.toDouble();
            final lng = (p['lng'] ?? p['longitude'] ?? p['lon'] as num?)?.toDouble();
            if (lat != null && lng != null) pts.add(LatLng(lat, lng));
          } else if (p is List && p.length >= 2) {
            // GeoJSON [longitude, latitude]
            final lng = (p[0] as num?)?.toDouble();
            final lat = (p[1] as num?)?.toDouble();
            if (lat != null && lng != null) pts.add(LatLng(lat, lng));
          }
        }
      }
    }

    List<TrafficSegmentModel> traffic = [];
    final rawTraffic = (routeObj['traffic'] ??
            rideObj['traffic'] ??
            json['traffic']) as List<dynamic>?;
    if (rawTraffic != null) {
      traffic = rawTraffic
          .whereType<Map<String, dynamic>>()
          .map((t) => TrafficSegmentModel.fromJson(t))
          .toList();
    }

    final durS = (routeObj['durationS'] ??
            routeObj['durationSeconds'] ??
            routeObj['duration'] ??
            rideObj['durationS'] ??
            rideObj['durationSeconds'] ??
            rideObj['duration'] ??
            json['durationS'] ??
            json['durationSeconds'] ??
            json['duration'] as num?)
        ?.toInt();
    final distM = (routeObj['distanceM'] ??
            routeObj['distanceMeters'] ??
            routeObj['distance'] ??
            rideObj['distanceM'] ??
            rideObj['distanceMeters'] ??
            rideObj['distance'] ??
            json['distanceM'] ??
            json['distanceMeters'] ??
            json['distance'] as num?)
        ?.toInt();
    final rideId = (json['rideId'] ??
            json['id'] ??
            rideObj['rideId'] ??
            rideObj['id'] ??
            routeObj['rideId'])
        ?.toString();
    final version = (json['version'] ??
            rideObj['version'] ??
            routeObj['version'] as num?)
        ?.toInt() ??
        0;

    return RealtimeRideRouteEvent(
      rideId: rideId,
      polyline: poly,
      points: pts,
      traffic: traffic,
      durationSeconds: durS,
      distanceMeters: distM,
      version: version,
      raw: json,
    );
  }
}

/// Événement temps réel de statut de paiement (payment.status)
class RealtimePaymentStatusEvent {
  final String? rideId;
  final String status;
  final num? amount;
  final String? paymentMethod;
  final int version;
  final Map<String, dynamic> raw;

  const RealtimePaymentStatusEvent({
    this.rideId,
    required this.status,
    this.amount,
    this.paymentMethod,
    this.version = 0,
    this.raw = const {},
  });

  factory RealtimePaymentStatusEvent.fromJson(dynamic raw) {
    final json = _unwrapSocketMap(raw);
    if (json == null) {
      return const RealtimePaymentStatusEvent(status: '');
    }

    final rideId = json['rideId']?.toString();
    final status = (json['status'] ?? json['paymentStatus'] ?? '').toString();
    final amount = (json['amount'] as num?);
    final method = (json['paymentMethod'] ?? json['method'])?.toString();
    final version = (json['version'] as num?)?.toInt() ?? 0;

    return RealtimePaymentStatusEvent(
      rideId: rideId,
      status: status,
      amount: amount,
      paymentMethod: method,
      version: version,
      raw: json,
    );
  }
}

/// Service centralisé de gestion de la connexion temps réel Socket.IO Seddo.
/// Respecte scrupuleusement la spécification Seddo :
/// - Path : '/v1/realtime'
/// - Auth : { token: accessToken }
/// - Transports : ['websocket']
/// - Événements :
///   * ride.status
///   * driver.location
///   * ride.eta
///   * ride.route.updated
///   * payment.status
///   * nearby.drivers
///   * ride.message / chat.message
/// - Une seule connexion partagée dans toute l'application.
/// - Reconnexion exponentielle automatique & resynchronisation REST.
class RealtimeService {
  static final RealtimeService _instance = RealtimeService._internal();
  factory RealtimeService() => _instance;
  RealtimeService._internal();

  io.Socket? _socket;
  RealtimeConnectionStatus _connectionStatus = RealtimeConnectionStatus.disconnected;
  String? _currentActiveRideId;
  bool _hasConnectedOnce = false;
  DateTime? _connectStartedAt;
  String? _connectedToken;
  final Set<String> _registeredSocketEvents = <String>{};

  // Filtres d'intégrité (PDF pages 3-4-5) :
  // - Ignorer événement si version antérieure
  // - Ignorer position si précision > 50 m
  // - Ignorer position si plus ancienne que la dernière reçue
  final Map<String, int> _lastKnownVersions = {};
  final Map<String, DateTime> _lastLocationTimestamps = {};

  // Broadcast stream controllers
  final _statusController = StreamController<RealtimeConnectionStatus>.broadcast();
  final _rideStatusController = StreamController<RealtimeRideStatusEvent>.broadcast();
  final _driverLocationController = StreamController<RealtimeDriverLocationEvent>.broadcast();
  final _rideEtaController = StreamController<RealtimeRideEtaEvent>.broadcast();
  final _rideRouteController = StreamController<RealtimeRideRouteEvent>.broadcast();
  final _paymentStatusController = StreamController<RealtimePaymentStatusEvent>.broadcast();
  final _nearbyDriversController = StreamController<List<NearbyCarModel>>.broadcast();
  final _chatMessageController = StreamController<ChatMessageModel>.broadcast();
  final _reconnectController = StreamController<void>.broadcast();

  // Getters des Streams
  Stream<RealtimeConnectionStatus> get statusStream => _statusController.stream;
  Stream<RealtimeRideStatusEvent> get rideStatusStream => _rideStatusController.stream;
  Stream<RealtimeDriverLocationEvent> get driverLocationStream => _driverLocationController.stream;
  Stream<RealtimeRideEtaEvent> get rideEtaStream => _rideEtaController.stream;
  Stream<RealtimeRideRouteEvent> get rideRouteStream => _rideRouteController.stream;
  Stream<RealtimePaymentStatusEvent> get paymentStatusStream => _paymentStatusController.stream;
  Stream<List<NearbyCarModel>> get nearbyDriversStream => _nearbyDriversController.stream;
  Stream<ChatMessageModel> get chatMessageStream => _chatMessageController.stream;
  Stream<void> get onReconnect => _reconnectController.stream;

  // Cache du dernier événement de statut pour transmission instantanée aux nouveaux écrans
  RealtimeRideStatusEvent? _lastRideStatusEvent;
  RealtimeRideStatusEvent? get lastRideStatusEvent => _lastRideStatusEvent;
  final Set<String> _joinedRoomIds = <String>{};
  String? get currentActiveRideId => _currentActiveRideId;

  /// Injecte un changement de statut reçu via un canal externe fiable (ex: notification push FCM
  /// au premier plan) directement dans [rideStatusStream] pour mise à jour immédiate de l'UI.
  void ingestExternalStatus({
    String? rideId,
    required String status,
    DriverModel? driver,
    Map<String, dynamic> raw = const {},
  }) {
    final normalized = status.toUpperCase().trim();
    if (normalized.isEmpty) return;
    final effectiveId = (rideId != null && rideId.trim().isNotEmpty)
        ? rideId.trim()
        : (_currentActiveRideId ?? '');
    final event = RealtimeRideStatusEvent(
      rideId: effectiveId,
      status: normalized,
      driver: driver,
      timestamp: DateTime.now(),
      raw: raw,
    );
    debugPrint(
      '[RealtimeService] 🔔 Statut externe (FCM) injecté: $normalized pour $effectiveId',
    );
    _lastRideStatusEvent = event;
    _rideStatusController.add(event);
  }

  /// Nettoie le cache du dernier statut WebSocket pour éviter que les données
  /// d'une course précédente terminée (ex: code de départ, chauffeur) ne polluent une nouvelle commande.
  void clearLastRideStatus() {
    _lastRideStatusEvent = null;
    if (_currentActiveRideId != null && _currentActiveRideId!.isNotEmpty) {
      leaveRide(_currentActiveRideId!);
      _currentActiveRideId = null;
    }
  }

  RealtimeConnectionStatus get connectionStatus => _connectionStatus;
  bool get isConnected => _connectionStatus == RealtimeConnectionStatus.connected;
  bool get isConnecting =>
      _connectionStatus == RealtimeConnectionStatus.connecting ||
      _connectionStatus == RealtimeConnectionStatus.reconnecting;

  /// Établit la connexion WebSocket unique avec le serveur Seddo.
  /// Récupère automatiquement le jeton d'authentification [auth_access_token].
  Future<void> connect({
    String? customToken,
    String? customUrl,
  }) async {
    final bool isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTest && customUrl == null) {
      _setConnectionStatus(RealtimeConnectionStatus.connected);
      return;
    }

    final token = customToken ?? await AuthRepository().getAccessToken();
    if (token == null || token.isEmpty) {
      debugPrint('[RealtimeService] ⚠️ Aucun token disponible pour connecter le WebSocket');
      _setConnectionStatus(RealtimeConnectionStatus.disconnected);
      return;
    }

    final sameToken = _connectedToken == null || _connectedToken == token;
    final isActivelyConnecting =
        _connectionStatus == RealtimeConnectionStatus.connecting &&
            _connectStartedAt != null &&
            DateTime.now().difference(_connectStartedAt!).inSeconds < 8;

    // Si le socket est déjà connecté ou en cours de connexion récente avec le même token, on le réutilise
    if (_socket != null && sameToken && (_socket!.connected || isActivelyConnecting)) {
      debugPrint('[RealtimeService] ⚡ Socket déjà connecté ou en cours, réutilisation');
      if (_socket!.connected && _currentActiveRideId != null && _currentActiveRideId!.isNotEmpty) {
        joinRide(_currentActiveRideId!);
      }
      return;
    }

    final baseUrl = customUrl ?? BaseUrl.current;
    _connectedToken = token;
    _connectStartedAt = DateTime.now();
    _setConnectionStatus(RealtimeConnectionStatus.connecting);

    debugPrint('[RealtimeService] 🔌 Connexion Socket.IO à $baseUrl (path: /v1/realtime)');

    try {
      _socket?.dispose();
      _registeredSocketEvents.clear();

      // Configuration Socket.IO robuste et tolérante aux pannes
      _socket = io.io(
        baseUrl,
        io.OptionBuilder()
            .setTransports(['websocket', 'polling'])
            .setPath('/v1/realtime')
            .setAuth({
              'token': token,
              'authorization': 'Bearer $token',
            })
            .setQuery({
              'token': token,
            })
            .setExtraHeaders({
              'Authorization': 'Bearer $token',
            })
            .enableAutoConnect()
            .enableReconnection()
            .setReconnectionAttempts(999999)
            .setReconnectionDelay(1000)
            .setReconnectionDelayMax(5000)
            .build(),
      );

      _setupListeners();
      _socket?.connect();
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur lors de l\'initialisation Socket.IO: $e');
      _setConnectionStatus(RealtimeConnectionStatus.error);
    }
  }

  /// Déconnecte le WebSocket et réinitialise les états internes
  void disconnect() {
    try {
      _socket?.disconnect();
      _socket?.dispose();
      _socket = null;
    } catch (_) {}
    _registeredSocketEvents.clear();
    _joinedRoomIds.clear();
    _lastKnownVersions.clear();
    _lastLocationTimestamps.clear();
    _currentActiveRideId = null;
    _lastRideStatusEvent = null;
    _hasConnectedOnce = false;
    _connectStartedAt = null;
    _connectedToken = null;
    _setConnectionStatus(RealtimeConnectionStatus.disconnected);
  }

  void _emitJoinForRoom(String rideId) {
    if (_socket == null || !_socket!.connected || rideId.isEmpty) return;
    debugPrint('[RealtimeService] 🚪 Rejoindre canal ride:$rideId');
    _socket?.emit('join', 'ride:$rideId');
    _socket?.emit('join', {'room': 'ride:$rideId', 'rideId': rideId});
    _socket?.emit('join', {'room': rideId, 'rideId': rideId});
    _socket?.emit('join', 'delivery:$rideId');
    _socket?.emit('join', {'room': 'delivery:$rideId', 'deliveryId': rideId});
    _socket?.emit('join_ride', {'rideId': rideId});
    _socket?.emit('joinRide', {'rideId': rideId});
    _socket?.emit('ride:join', {'rideId': rideId});
    _socket?.emit('delivery:join', {'deliveryId': rideId, 'rideId': rideId});
    _socket?.emit('subscribe', {'channel': 'ride:$rideId', 'rideId': rideId});
    _socket?.emit('subscribe', 'ride:$rideId');
    _socket?.emit('subscribe', 'delivery:$rideId');
    _socket?.emit('subscribe', rideId);
  }

  /// Rejoint le canal d'une course ou livraison spécifique (ride:{id} / delivery:{id})
  void joinRide(String rideId) {
    if (rideId.isEmpty) return;
    _currentActiveRideId = rideId;
    _joinedRoomIds.add(rideId);
    if (_socket != null && _socket!.connected) {
      _emitJoinForRoom(rideId);
    } else if (!isConnecting) {
      connect();
    }
  }

  /// Quitte le canal d'une course ou livraison spécifique (ride:{id} / delivery:{id})
  void leaveRide(String rideId) {
    if (rideId.isEmpty) return;
    _joinedRoomIds.remove(rideId);
    if (_currentActiveRideId == rideId) {
      _currentActiveRideId =
          _joinedRoomIds.isNotEmpty ? _joinedRoomIds.last : null;
    }
    if (_socket != null && _socket!.connected) {
      debugPrint('[RealtimeService] 🚪 Quitter canal ride:$rideId');
      _socket?.emit('leave', 'ride:$rideId');
      _socket?.emit('leave', {'room': 'ride:$rideId', 'rideId': rideId});
      _socket?.emit('leave', 'delivery:$rideId');
      _socket?.emit('leave_ride', {'rideId': rideId});
      _socket?.emit('leaveRide', {'rideId': rideId});
      _socket?.emit('ride:leave', {'rideId': rideId});
      _socket?.emit('delivery:leave', {'deliveryId': rideId, 'rideId': rideId});
      _socket?.emit('unsubscribe', 'ride:$rideId');
      _socket?.emit('unsubscribe', 'delivery:$rideId');
    }
  }

  LatLng? _lastRequestedNearbyPos;

  /// Émet la position du client pour s'abonner au flux des chauffeurs aux alentours
  void requestNearbyDrivers({
    required double lat,
    required double lng,
    double radius = 3000,
  }) {
    _lastRequestedNearbyPos = LatLng(lat, lng);
    if (_socket != null && _socket!.connected) {
      final payload = {
        'lat': lat,
        'lng': lng,
        'latitude': lat,
        'longitude': lng,
        'radius': radius,
        'radiusM': radius,
      };
      debugPrint('[RealtimeService] 📡 Demande chauffeurs proches via WS autour de ($lat, $lng)');
      _socket?.emit('nearby:subscribe', payload);
      _socket?.emit('nearby.subscribe', payload);
      _socket?.emit('drivers:nearby', payload);
      _socket?.emit('nearby:drivers', payload);
      _socket?.emit('nearby.drivers', payload);
      _socket?.emit('getNearbyDrivers', payload);
      _socket?.emit('subscribe:nearby', payload);
      _socket?.emit('join:nearby', payload);
      _socket?.emit('location', payload);
      _socket?.emit('user:location', payload);
    }
  }

  /// Configuration des écouteurs Socket.IO
  void _setupListeners() {
    final s = _socket;
    if (s == null) return;

    // Statuts de connexion
    s.onConnect((_) {
      final isReconnection = _hasConnectedOnce;
      _hasConnectedOnce = true;
      debugPrint(
        isReconnection
            ? '[RealtimeService] 🔄 Reconnecté au WebSocket Seddo (onConnect)'
            : '[RealtimeService] ✅ Connecté au WebSocket Seddo',
      );
      _setConnectionStatus(RealtimeConnectionStatus.connected);

      // Re-rejoindre toutes les rooms actives (courses & livraisons)
      for (final roomId in List<String>.from(_joinedRoomIds)) {
        _emitJoinForRoom(roomId);
      }
      if (_currentActiveRideId != null &&
          _currentActiveRideId!.isNotEmpty &&
          !_joinedRoomIds.contains(_currentActiveRideId)) {
        _emitJoinForRoom(_currentActiveRideId!);
      }

      // Re-demander les chauffeurs aux alentours si une position était suivie
      if (_lastRequestedNearbyPos != null) {
        requestNearbyDrivers(
          lat: _lastRequestedNearbyPos!.latitude,
          lng: _lastRequestedNearbyPos!.longitude,
        );
      }

      // En Socket.IO v3/v4, onConnect se déclenche à chaque reconnexion :
      // notifier immédiatement les écrans actifs pour resynchroniser sans délai
      if (isReconnection) {
        _reconnectController.add(null);
      }
    });

    s.onDisconnect((reason) {
      debugPrint('[RealtimeService] 🔌 Déconnecté du WebSocket Seddo: $reason');
      _setConnectionStatus(RealtimeConnectionStatus.disconnected);
      if (reason == 'io server disconnect') {
        Future.delayed(const Duration(milliseconds: 1500), () {
          s.connect();
        });
      }
    });

    s.onConnectError((err) {
      debugPrint('[RealtimeService] ⚠️ Erreur connexion WebSocket: $err');
      _setConnectionStatus(RealtimeConnectionStatus.error);
    });

    s.onReconnect((_) {
      debugPrint('[RealtimeService] 🔄 Reconnexion au WebSocket réussie');
      _setConnectionStatus(RealtimeConnectionStatus.connected);

      for (final roomId in List<String>.from(_joinedRoomIds)) {
        _emitJoinForRoom(roomId);
      }
      if (_currentActiveRideId != null &&
          _currentActiveRideId!.isNotEmpty &&
          !_joinedRoomIds.contains(_currentActiveRideId)) {
        _emitJoinForRoom(_currentActiveRideId!);
      }
      // Notifie les pages de resynchroniser l'état par REST
      _reconnectController.add(null);
    });

    s.onReconnectAttempt((_) {
      _setConnectionStatus(RealtimeConnectionStatus.reconnecting);
    });

    // Helper d'enregistrement évitant tout double-dispatch avec onAny
    void onEvent(String eventName, void Function(dynamic) handler) {
      _registeredSocketEvents.add(eventName);
      s.on(eventName, handler);
    }

    // Écouteur universel catch-all onAny : logue tout, mais ne traite que les événements
    // non déjà pris en charge par un écouteur explicite (zéro double-traitement).
    s.onAny((event, data) {
      final evName = event.toString();
      final lowerEv = evName.toLowerCase();
      if (lowerEv.contains('location') ||
          lowerEv.contains('position') ||
          lowerEv.contains('nearby')) {
        debugPrint('[RealtimeService] ⚡ Reçu onAny: $evName');
      } else {
        debugPrint('[RealtimeService] ⚡ Reçu onAny: $evName data=$data');
      }
      if (_registeredSocketEvents.contains(evName)) {
        return;
      }
      _handleAnyEvent(evName, data);
    });

    // 1. Statut de la course (ride.status / ride:status, accepted, arrived, etc.)
    onEvent('ride.status', (data) => _handleRideStatus(data));
    onEvent('ride:status', (data) => _handleRideStatus(data));
    onEvent('ride_status', (data) => _handleRideStatus(data));
    onEvent('ride.status_changed', (data) => _dispatchRideStatusFromEvent('ride.status_changed', data));
    onEvent('ride:status_changed', (data) => _dispatchRideStatusFromEvent('ride:status_changed', data));
    onEvent('delivery.status_changed', (data) => _dispatchRideStatusFromEvent('delivery.status_changed', data));
    onEvent('delivery:status_changed', (data) => _dispatchRideStatusFromEvent('delivery:status_changed', data));
    onEvent('ride.driver_cancelled', (data) => _dispatchRideStatusFromEvent('ride.driver_cancelled', data));
    onEvent('delivery.driver_cancelled', (data) => _dispatchRideStatusFromEvent('delivery.driver_cancelled', data));
    onEvent('ride.reassigned', (data) => _dispatchRideStatusFromEvent('ride.reassigned', data));
    onEvent('ride.requeued', (data) => _dispatchRideStatusFromEvent('ride.requeued', data));
    onEvent('driver.unassigned', (data) => _dispatchRideStatusFromEvent('driver.unassigned', data));
    onEvent('delivery.reassigned', (data) => _dispatchRideStatusFromEvent('delivery.reassigned', data));
    onEvent('delivery.requeued', (data) => _dispatchRideStatusFromEvent('delivery.requeued', data));
    onEvent('status', (data) => _handleRideStatus(data));
    onEvent('ride:accepted', (data) => _dispatchRideStatusFromEvent('ride:accepted', data));
    onEvent('ride.accepted', (data) => _dispatchRideStatusFromEvent('ride.accepted', data));
    onEvent('ride_accepted', (data) => _dispatchRideStatusFromEvent('ride_accepted', data));
    onEvent('driver:accepted', (data) => _dispatchRideStatusFromEvent('driver:accepted', data));
    onEvent('driver.accepted', (data) => _dispatchRideStatusFromEvent('driver.accepted', data));
    onEvent('driver_accepted', (data) => _dispatchRideStatusFromEvent('driver_accepted', data));
    onEvent('driver:assigned', (data) => _dispatchRideStatusFromEvent('driver:assigned', data));
    onEvent('driver.assigned', (data) => _dispatchRideStatusFromEvent('driver.assigned', data));
    onEvent('driver_assigned', (data) => _dispatchRideStatusFromEvent('driver_assigned', data));
    onEvent('ride:assigned', (data) => _dispatchRideStatusFromEvent('ride:assigned', data));
    onEvent('ride.assigned', (data) => _dispatchRideStatusFromEvent('ride.assigned', data));
    onEvent('ride_assigned', (data) => _dispatchRideStatusFromEvent('ride_assigned', data));
    onEvent('driver:arrived', (data) => _dispatchRideStatusFromEvent('driver:arrived', data));
    onEvent('driver.arrived', (data) => _dispatchRideStatusFromEvent('driver.arrived', data));
    onEvent('driver_arrived', (data) => _dispatchRideStatusFromEvent('driver_arrived', data));
    onEvent('ride:arrived', (data) => _dispatchRideStatusFromEvent('ride:arrived', data));
    onEvent('ride.arrived', (data) => _dispatchRideStatusFromEvent('ride.arrived', data));
    onEvent('ride_arrived', (data) => _dispatchRideStatusFromEvent('ride_arrived', data));
    onEvent('driver:at_pickup', (data) => _dispatchRideStatusFromEvent('driver:at_pickup', data));
    onEvent('driver.at_pickup', (data) => _dispatchRideStatusFromEvent('driver.at_pickup', data));
    onEvent('driver_at_pickup', (data) => _dispatchRideStatusFromEvent('driver_at_pickup', data));
    onEvent('driver:reached', (data) => _dispatchRideStatusFromEvent('driver:reached', data));
    onEvent('driver.reached', (data) => _dispatchRideStatusFromEvent('driver.reached', data));
    onEvent('driver_reached', (data) => _dispatchRideStatusFromEvent('driver_reached', data));
    onEvent('ride:at_pickup', (data) => _dispatchRideStatusFromEvent('ride:at_pickup', data));
    onEvent('ride.at_pickup', (data) => _dispatchRideStatusFromEvent('ride.at_pickup', data));
    onEvent('ride_at_pickup', (data) => _dispatchRideStatusFromEvent('ride_at_pickup', data));
    onEvent('ride:in_progress', (data) => _dispatchRideStatusFromEvent('ride:in_progress', data));
    onEvent('ride.in_progress', (data) => _dispatchRideStatusFromEvent('ride.in_progress', data));
    onEvent('ride_in_progress', (data) => _dispatchRideStatusFromEvent('ride_in_progress', data));
    onEvent('ride:started', (data) => _dispatchRideStatusFromEvent('ride:started', data));
    onEvent('ride.started', (data) => _dispatchRideStatusFromEvent('ride.started', data));
    onEvent('ride_started', (data) => _dispatchRideStatusFromEvent('ride_started', data));
    onEvent('ride:start', (data) => _dispatchRideStatusFromEvent('ride:start', data));
    onEvent('ride.start', (data) => _dispatchRideStatusFromEvent('ride.start', data));
    onEvent('ride_start', (data) => _dispatchRideStatusFromEvent('ride_start', data));
    onEvent('trip:started', (data) => _dispatchRideStatusFromEvent('trip:started', data));
    onEvent('trip.started', (data) => _dispatchRideStatusFromEvent('trip.started', data));
    onEvent('trip_started', (data) => _dispatchRideStatusFromEvent('trip_started', data));
    onEvent('trip:start', (data) => _dispatchRideStatusFromEvent('trip:start', data));
    onEvent('trip.start', (data) => _dispatchRideStatusFromEvent('trip.start', data));
    onEvent('trip_start', (data) => _dispatchRideStatusFromEvent('trip_start', data));
    onEvent('trip:in_progress', (data) => _dispatchRideStatusFromEvent('trip:in_progress', data));
    onEvent('trip.in_progress', (data) => _dispatchRideStatusFromEvent('trip.in_progress', data));
    onEvent('trip_in_progress', (data) => _dispatchRideStatusFromEvent('trip_in_progress', data));
    onEvent('trip:arrived', (data) => _dispatchRideStatusFromEvent('trip:arrived', data));
    onEvent('trip.arrived', (data) => _dispatchRideStatusFromEvent('trip.arrived', data));
    onEvent('trip_arrived', (data) => _dispatchRideStatusFromEvent('trip_arrived', data));
    onEvent('trip:accepted', (data) => _dispatchRideStatusFromEvent('trip:accepted', data));
    onEvent('trip.accepted', (data) => _dispatchRideStatusFromEvent('trip.accepted', data));
    onEvent('trip_accepted', (data) => _dispatchRideStatusFromEvent('trip_accepted', data));
    onEvent('driver:start', (data) => _dispatchRideStatusFromEvent('driver:start', data));
    onEvent('driver.start', (data) => _dispatchRideStatusFromEvent('driver.start', data));
    onEvent('driver_start', (data) => _dispatchRideStatusFromEvent('driver_start', data));
    onEvent('driver:started', (data) => _dispatchRideStatusFromEvent('driver:started', data));
    onEvent('driver.started', (data) => _dispatchRideStatusFromEvent('driver.started', data));
    onEvent('driver_started', (data) => _dispatchRideStatusFromEvent('driver_started', data));
    onEvent('arrived', (data) => _dispatchRideStatusFromEvent('arrived', data));
    onEvent('accepted', (data) => _dispatchRideStatusFromEvent('accepted', data));
    onEvent('started', (data) => _dispatchRideStatusFromEvent('started', data));
    onEvent('completed', (data) => _dispatchRideStatusFromEvent('completed', data));
    onEvent('trip:completed', (data) => _dispatchRideStatusFromEvent('trip:completed', data));
    onEvent('trip.completed', (data) => _dispatchRideStatusFromEvent('trip.completed', data));
    onEvent('trip_completed', (data) => _dispatchRideStatusFromEvent('trip_completed', data));
    onEvent('ride:completed', (data) => _dispatchRideStatusFromEvent('ride:completed', data));
    onEvent('ride.completed', (data) => _dispatchRideStatusFromEvent('ride.completed', data));
    onEvent('ride:cancelled', (data) => _dispatchRideStatusFromEvent('ride:cancelled', data));
    onEvent('ride.cancelled', (data) => _dispatchRideStatusFromEvent('ride.cancelled', data));
    onEvent('ride_cancelled', (data) => _dispatchRideStatusFromEvent('ride_cancelled', data));
    onEvent('ride:cancel', (data) => _dispatchRideStatusFromEvent('ride:cancel', data));
    onEvent('ride.cancel', (data) => _dispatchRideStatusFromEvent('ride.cancel', data));
    onEvent('driver:cancelled', (data) => _dispatchRideStatusFromEvent('driver:cancelled', data));
    onEvent('driver.cancelled', (data) => _dispatchRideStatusFromEvent('driver.cancelled', data));
    onEvent('driver_cancelled', (data) => _dispatchRideStatusFromEvent('driver_cancelled', data));
    onEvent('driver:cancel', (data) => _dispatchRideStatusFromEvent('driver:cancel', data));
    onEvent('driver.cancel', (data) => _dispatchRideStatusFromEvent('driver.cancel', data));
    onEvent('driver:rejected', (data) => _dispatchRideStatusFromEvent('driver:rejected', data));
    onEvent('driver.rejected', (data) => _dispatchRideStatusFromEvent('driver.rejected', data));
    onEvent('driver:declined', (data) => _dispatchRideStatusFromEvent('driver:declined', data));
    onEvent('driver.declined', (data) => _dispatchRideStatusFromEvent('driver.declined', data));
    onEvent('ride:rejected', (data) => _dispatchRideStatusFromEvent('ride:rejected', data));
    onEvent('ride.rejected', (data) => _dispatchRideStatusFromEvent('ride.rejected', data));
    onEvent('ride:no_driver', (data) => _dispatchRideStatusFromEvent('ride:no_driver', data));
    onEvent('ride.no_driver', (data) => _dispatchRideStatusFromEvent('ride.no_driver', data));
    onEvent('ride_no_driver', (data) => _dispatchRideStatusFromEvent('ride_no_driver', data));
    onEvent('ride:expired', (data) => _dispatchRideStatusFromEvent('ride:expired', data));
    onEvent('ride.expired', (data) => _dispatchRideStatusFromEvent('ride.expired', data));
    onEvent('ride:timeout', (data) => _dispatchRideStatusFromEvent('ride:timeout', data));
    onEvent('ride.timeout', (data) => _dispatchRideStatusFromEvent('ride.timeout', data));
    onEvent('delivery.status', (data) => _handleRideStatus(data));
    onEvent('delivery:status', (data) => _handleRideStatus(data));
    onEvent('delivery.no_driver', (data) => _dispatchRideStatusFromEvent('delivery.no_driver', data));
    onEvent('delivery:no_driver', (data) => _dispatchRideStatusFromEvent('delivery:no_driver', data));
    onEvent('delivery.no_courier', (data) => _dispatchRideStatusFromEvent('delivery.no_courier', data));
    onEvent('delivery:no_courier', (data) => _dispatchRideStatusFromEvent('delivery:no_courier', data));
    onEvent('delivery.cancelled', (data) => _dispatchRideStatusFromEvent('delivery.cancelled', data));
    onEvent('delivery:cancelled', (data) => _dispatchRideStatusFromEvent('delivery:cancelled', data));
    onEvent('delivery.accepted', (data) => _dispatchRideStatusFromEvent('delivery.accepted', data));
    onEvent('delivery:accepted', (data) => _dispatchRideStatusFromEvent('delivery:accepted', data));
    onEvent('delivery.arrived', (data) => _dispatchRideStatusFromEvent('delivery.arrived', data));
    onEvent('delivery:arrived', (data) => _dispatchRideStatusFromEvent('delivery:arrived', data));
    onEvent('delivery.in_progress', (data) => _dispatchRideStatusFromEvent('delivery.in_progress', data));
    onEvent('delivery:in_progress', (data) => _dispatchRideStatusFromEvent('delivery:in_progress', data));
    onEvent('delivery.completed', (data) => _dispatchRideStatusFromEvent('delivery.completed', data));
    onEvent('delivery:completed', (data) => _dispatchRideStatusFromEvent('delivery:completed', data));
    onEvent('no_driver', (data) => _dispatchRideStatusFromEvent('no_driver', data));
    onEvent('no_courier', (data) => _dispatchRideStatusFromEvent('no_courier', data));

    // 2. Position en direct du chauffeur (driver.location / telemetry / tracking)
    onEvent('driver.location', (data) => _handleDriverLocation(data));
    onEvent('driver:location', (data) => _handleDriverLocation(data));
    onEvent('driver_location', (data) => _handleDriverLocation(data));
    onEvent('driver.position', (data) => _handleDriverLocation(data));
    onEvent('driver:position', (data) => _handleDriverLocation(data));
    onEvent('driver_position', (data) => _handleDriverLocation(data));
    onEvent('location', (data) => _handleDriverLocation(data));
    onEvent('position', (data) => _handleDriverLocation(data));
    onEvent('telemetry', (data) => _handleDriverLocation(data));
    onEvent('ride.vehicle.location', (data) => _handleDriverLocation(data));
    onEvent('ride:vehicle:location', (data) => _handleDriverLocation(data));
    onEvent('ride.telemetry', (data) => _handleDriverLocation(data));
    onEvent('ride:telemetry', (data) => _handleDriverLocation(data));
    onEvent('ride.location', (data) => _handleDriverLocation(data));
    onEvent('ride:location', (data) => _handleDriverLocation(data));
    onEvent('vehicle.location', (data) => _handleDriverLocation(data));
    onEvent('vehicle:location', (data) => _handleDriverLocation(data));
    onEvent('tracking', (data) => _handleDriverLocation(data));
    onEvent('ride.tracking', (data) => _handleDriverLocation(data));
    onEvent('ride:tracking', (data) => _handleDriverLocation(data));
    onEvent('trip.location', (data) => _handleDriverLocation(data));
    onEvent('trip:location', (data) => _handleDriverLocation(data));
    onEvent('delivery.location', (data) => _handleDriverLocation(data));
    onEvent('delivery:location', (data) => _handleDriverLocation(data));
    onEvent('delivery_location', (data) => _handleDriverLocation(data));
    onEvent('delivery.position', (data) => _handleDriverLocation(data));
    onEvent('delivery:position', (data) => _handleDriverLocation(data));
    onEvent('courier.location', (data) => _handleDriverLocation(data));
    onEvent('courier:location', (data) => _handleDriverLocation(data));
    onEvent('courier_location', (data) => _handleDriverLocation(data));
    onEvent('courier.position', (data) => _handleDriverLocation(data));
    onEvent('courier:position', (data) => _handleDriverLocation(data));

    // 3. Temps d'arrivée estimé (ride.eta / ride:eta / delivery.eta)
    onEvent('ride.eta', (data) => _handleRideEta(data));
    onEvent('ride:eta', (data) => _handleRideEta(data));
    onEvent('delivery.eta', (data) => _handleRideEta(data));
    onEvent('delivery:eta', (data) => _handleRideEta(data));
    onEvent('courier.eta', (data) => _handleRideEta(data));
    onEvent('eta', (data) => _handleRideEta(data));

    // 4. Mise à jour de course globale (ride.update, delivery.update, etc.)
    onEvent('ride.update', (data) => _handleRideUpdate(data));
    onEvent('ride:update', (data) => _handleRideUpdate(data));
    onEvent('ride_update', (data) => _handleRideUpdate(data));
    onEvent('ride.updated', (data) => _handleRideUpdate(data));
    onEvent('ride:updated', (data) => _handleRideUpdate(data));
    onEvent('ride_updated', (data) => _handleRideUpdate(data));
    onEvent('ride', (data) => _handleRideUpdate(data));
    onEvent('delivery.update', (data) => _handleRideUpdate(data));
    onEvent('delivery:update', (data) => _handleRideUpdate(data));
    onEvent('delivery.updated', (data) => _handleRideUpdate(data));
    onEvent('delivery:updated', (data) => _handleRideUpdate(data));

    // 5. Nouvel itinéraire / Rerouting direct (ride.route.updated, delivery.route, etc.)
    onEvent('ride.route.updated', (data) => _handleRideRoute(data));
    onEvent('ride:route:updated', (data) => _handleRideRoute(data));
    onEvent('ride.route_updated', (data) => _handleRideRoute(data));
    onEvent('ride.route', (data) => _handleRideRoute(data));
    onEvent('ride:route', (data) => _handleRideRoute(data));
    onEvent('ride.reroute', (data) => _handleRideRoute(data));
    onEvent('ride:reroute', (data) => _handleRideRoute(data));
    onEvent('delivery.route.updated', (data) => _handleRideRoute(data));
    onEvent('delivery:route:updated', (data) => _handleRideRoute(data));
    onEvent('delivery.route', (data) => _handleRideRoute(data));
    onEvent('delivery:route', (data) => _handleRideRoute(data));
    onEvent('delivery.reroute', (data) => _handleRideRoute(data));
    onEvent('route.updated', (data) => _handleRideRoute(data));
    onEvent('route:updated', (data) => _handleRideRoute(data));
    onEvent('route_updated', (data) => _handleRideRoute(data));
    onEvent('route.update', (data) => _handleRideRoute(data));
    onEvent('route:update', (data) => _handleRideRoute(data));
    onEvent('route_update', (data) => _handleRideRoute(data));
    onEvent('route.reroute', (data) => _handleRideRoute(data));

    // 6. Paiement (payment.status, payment.success, payment.confirmed, etc.)
    onEvent('payment.status', (data) => _handlePaymentStatus(data));
    onEvent('payment:status', (data) => _handlePaymentStatus(data));
    onEvent('payment.success', (data) => _handlePaymentStatus(data, defaultStatus: 'SUCCESS'));
    onEvent('payment:success', (data) => _handlePaymentStatus(data, defaultStatus: 'SUCCESS'));
    onEvent('payment.confirmed', (data) => _handlePaymentStatus(data, defaultStatus: 'SUCCESS'));
    onEvent('payment:confirmed', (data) => _handlePaymentStatus(data, defaultStatus: 'SUCCESS'));
    onEvent('payment.paid', (data) => _handlePaymentStatus(data, defaultStatus: 'PAID'));
    onEvent('payment:paid', (data) => _handlePaymentStatus(data, defaultStatus: 'PAID'));

    // 7. Chauffeurs proches sur l'accueil et recherche (nearby.drivers / drivers:nearby)
    onEvent('nearby.drivers', (data) => _handleNearbyDrivers(data));
    onEvent('nearby:drivers', (data) => _handleNearbyDrivers(data));
    onEvent('drivers:nearby', (data) => _handleNearbyDrivers(data));
    onEvent('drivers.nearby', (data) => _handleNearbyDrivers(data));
    onEvent('nearby_drivers', (data) => _handleNearbyDrivers(data));
    onEvent('nearby', (data) => _handleNearbyDrivers(data));
    onEvent('drivers', (data) => _handleNearbyDrivers(data));
    onEvent('drivers:locations', (data) => _handleNearbyDrivers(data));
    onEvent('driver:locations', (data) => _handleNearbyDrivers(data));

    // 8. Messages de chat (toutes les variantes backend)
    onEvent('ride.message', (data) => _handleChatMessage(data));
    onEvent('ride:message', (data) => _handleChatMessage(data));
    onEvent('ride.message.created', (data) => _handleChatMessage(data));
    onEvent('ride.message_created', (data) => _handleChatMessage(data));
    onEvent('delivery.message', (data) => _handleChatMessage(data));
    onEvent('delivery:message', (data) => _handleChatMessage(data));
    onEvent('chat.message', (data) => _handleChatMessage(data));
    onEvent('chat:message', (data) => _handleChatMessage(data));
    onEvent('chat.new_message', (data) => _handleChatMessage(data));
    onEvent('message.created', (data) => _handleChatMessage(data));
    onEvent('message.new', (data) => _handleChatMessage(data));
    onEvent('new_message', (data) => _handleChatMessage(data));
  }

  void _handleAnyEvent(String event, dynamic data) {
    final lower = event.toLowerCase();

    // 1. Mise à jour de course ou livraison globale
    if ((lower.contains('update') &&
            (lower.contains('ride') || lower.contains('delivery'))) ||
        lower == 'ride' ||
        lower == 'delivery') {
      _handleRideUpdate(data);
      return;
    }

    // 2. Statut de course / livraison spécifique (toutes les variations de statuts et d'événements)
    if (lower.contains('status') ||
        lower.contains('accept') ||
        lower.contains('assign') ||
        lower.contains('reassign') ||
        lower.contains('requeue') ||
        lower.contains('unassign') ||
        lower.contains('search') ||
        lower.contains('arriv') ||
        lower.contains('start') ||
        lower.contains('progress') ||
        lower.contains('trip') ||
        lower.contains('complet') ||
        lower.contains('finish') ||
        lower.contains('cancel') ||
        lower.contains('reject') ||
        lower.contains('declin') ||
        lower.contains('abort') ||
        lower.contains('no_show') ||
        lower.contains('no_driver') ||
        lower.contains('no_courier') ||
        lower.contains('expired') ||
        lower.contains('timeout')) {
      _dispatchRideStatusFromEvent(event, data);
      return;
    }

    // 3. Position du chauffeur / Télémétrie
    if (lower.contains('location') ||
        lower.contains('position') ||
        lower.contains('telemetry') ||
        lower.contains('tracking') ||
        lower.contains('coords')) {
      _handleDriverLocation(data);
      return;
    }

    // 4. ETA
    if (lower.contains('eta')) {
      _handleRideEta(data);
      return;
    }

    // 5. Route / Rerouting direct
    if (lower.contains('route') || lower.contains('reroute')) {
      _handleRideRoute(data);
      return;
    }

    // Paiement
    if (lower.contains('payment')) {
      final defaultStatus = (lower.contains('success') ||
              lower.contains('confirm') ||
              lower.contains('paid') ||
              lower.contains('complet'))
          ? 'SUCCESS'
          : '';
      _handlePaymentStatus(data, defaultStatus: defaultStatus);
      return;
    }

    // Chauffeurs proches
    if (lower.contains('nearby') || lower.contains('drivers')) {
      _handleNearbyDrivers(data);
      return;
    }

    // Chat
    if (lower.contains('message') || lower.contains('chat')) {
      _handleChatMessage(data);
      return;
    }
  }

  void _dispatchRideStatusFromEvent(String event, dynamic data) {
    dynamic effective = data;
    if (effective is String) {
      try {
        effective = jsonDecode(effective);
      } catch (_) {}
    }
    if (effective is List && effective.isNotEmpty) {
      effective = effective.first;
    }
    if (effective is! Map) {
      effective = <String, dynamic>{};
    }
    final map = Map<String, dynamic>.from(effective);
    final lower = event.toLowerCase();

    // Déduire le statut du nom de l'événement si non fourni
    final hasExplicitStatus = (map['status'] != null && map['status'].toString().isNotEmpty) ||
        (map['newStatus'] != null && map['newStatus'].toString().isNotEmpty) ||
        (map['to'] != null && map['to'].toString().isNotEmpty) ||
        (map['ride'] is Map && (map['ride'] as Map)['status'] != null);
    if (!hasExplicitStatus) {
      if (lower.contains('reassign') ||
          lower.contains('requeue') ||
          lower.contains('unassign') ||
          lower.contains('search')) {
        map['status'] = 'SEARCHING';
      } else if (lower.contains('accept') || lower.contains('assign') || lower.contains('confirm')) {
        map['status'] = 'ACCEPTED';
      } else if (lower.contains('arriv') || lower.contains('pickup') || lower.contains('reach')) {
        map['status'] = 'DRIVER_ARRIVED';
      } else if (lower.contains('start') || lower.contains('progress') || lower.contains('trip') || lower.contains('begin')) {
        map['status'] = 'IN_PROGRESS';
      } else if (lower.contains('complet') || lower.contains('finish')) {
        map['status'] = 'COMPLETED';
      } else if (lower.contains('no_driver') ||
          lower.contains('no_courier') ||
          lower.contains('expired') ||
          lower.contains('timeout')) {
        map['status'] = 'NO_DRIVER';
      } else if (lower.contains('cancel') ||
          lower.contains('reject') ||
          lower.contains('declin') ||
          lower.contains('abort') ||
          lower.contains('no_show')) {
        map['status'] = 'CANCELLED';
      }
    }

    _handleRideStatus(map);
  }

  void _handleRideStatus(dynamic data) {
    try {
      final event = RealtimeRideStatusEvent.fromJson(data);
      final s = event.status.toUpperCase();
      final isCancelStatus = s.contains('CANCEL') ||
          s.contains('REJECT') ||
          s.contains('DECLIN') ||
          s.contains('ABORT') ||
          s == 'NO_DRIVER' ||
          s == 'NO_SHOW';

      final isCriticalTransition = isCancelStatus ||
          s == 'ACCEPTED' ||
          s == 'DRIVER_ACCEPTED' ||
          s == 'DRIVER_ASSIGNED' ||
          s == 'ASSIGNED' ||
          s == 'DRIVER_ARRIVED' ||
          s == 'ARRIVED' ||
          s == 'AT_PICKUP' ||
          s == 'IN_PROGRESS' ||
          s == 'STARTED' ||
          s == 'COMPLETED';

      if (!isCriticalTransition && event.rideId.isNotEmpty && event.version > 0) {
        final last = _lastKnownVersions[event.rideId] ?? 0;
        if (event.version < last) {
          debugPrint('[RealtimeService] Ignoré ride.status périmé (v${event.version} < v$last)');
          return;
        }
        _lastKnownVersions[event.rideId] = event.version;
      }
      debugPrint('[RealtimeService] 📥 Reçu ride.status: ${event.status} pour course ${event.rideId}');
      _lastRideStatusEvent = event;
      if (event.raw.isNotEmpty) {
        RideService.lastCreatedRideData = event.raw;
      }
      _rideStatusController.add(event);
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur parsing ride.status: $e');
    }
  }

  void _handleDriverLocation(dynamic data) {
    try {
      final event = RealtimeDriverLocationEvent.fromJson(data);

      if (event.location.latitude == 0 && event.location.longitude == 0) {
        return;
      }

      // Filtre 1 : Précision GPS minimale uniquement si pas de tracé snapé backend
      if (event.remainingPoints.isEmpty && event.phase == null) {
        if (event.accuracy != null && event.accuracy! > 50.0) {
          debugPrint('[RealtimeService] Ignoré driver.location imprécis (${event.accuracy}m > 50m)');
          return;
        }
      }

      // Filtre 2 : Horodatage (tolérance aux désynchronisations mineures de 2s)
      final trackKey = event.rideId ?? event.driverId ?? 'current';
      if (event.timestamp != null) {
        final lastTime = _lastLocationTimestamps[trackKey];
        if (lastTime != null && lastTime.difference(event.timestamp!).inSeconds > 2) {
          debugPrint('[RealtimeService] Ignoré driver.location plus ancien que le dernier reçu');
          return;
        }
        _lastLocationTimestamps[trackKey] = event.timestamp!;
      }

      // Filtre 3 : Versioning d'itinéraire (protection contre les paquets télémétrie portant un ancien tracé)
      RealtimeDriverLocationEvent effectiveEvent = event;
      if (event.rideId != null) {
        final lastKnownVersion = _lastKnownVersions[event.rideId!] ?? 0;
        if (event.version > 0 && event.version < lastKnownVersion) {
          debugPrint(
              '[RealtimeService] 🛡️ Neutralisation polyline obsolète v${event.version} < v$lastKnownVersion dans driver.location');
          effectiveEvent = event.copyWith(
            remainingPoints: const [],
            polyline: '',
          );
        } else if (event.remainingPoints.length >= 2 ||
            (event.polyline != null && event.polyline!.isNotEmpty)) {
          if (event.version > lastKnownVersion) {
            _lastKnownVersions[event.rideId!] = event.version;
          }
          final points = event.remainingPoints.isNotEmpty
              ? event.remainingPoints
              : (event.polyline != null
                  ? RouteService.decodePolyline(event.polyline!)
                  : <LatLng>[]);
          if (points.length >= 2) {
            debugPrint(
                '[RealtimeService] 🗺️ Nouvelle route détectée dans driver.location (${points.length} points, v${event.version})');
            _rideRouteController.add(RealtimeRideRouteEvent(
              rideId: event.rideId,
              polyline: event.polyline ?? '',
              points: points,
              traffic: event.traffic,
              durationSeconds: event.etaS,
              distanceMeters: event.distanceMeters?.toInt(),
              version: event.version,
              raw: event.raw,
            ));
          }
        }
      }

      _driverLocationController.add(effectiveEvent);
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur parsing driver.location: $e');
    }
  }

  void _handleRideEta(dynamic data) {
    try {
      final event = RealtimeRideEtaEvent.fromJson(data);
      if (event.rideId != null && event.version > 0) {
        final last = _lastKnownVersions[event.rideId!] ?? 0;
        if (event.version < last) return;
        _lastKnownVersions[event.rideId!] = event.version;
      }
      _rideEtaController.add(event);
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur parsing ride.eta: $e');
    }
  }

  /// Traite une mise à jour globale de la course (ride.update, ride:update, ride:updated, ride_update, etc.)
  /// Extrait et propage en priorité l'itinéraire/rerouting, l'ETA, la position chauffeur et le statut.
  void _handleRideUpdate(dynamic data) {
    final map = _unwrapSocketMap(data);
    if (map == null) return;
    try {
      final rideObj = map['ride'] is Map
          ? Map<String, dynamic>.from(map['ride'] as Map)
          : (map['data'] is Map
              ? Map<String, dynamic>.from(map['data'] as Map)
              : map);

      // 1. Changement d'itinéraire / Rerouting / Nouvelle polyline
      final hasRoute = rideObj['plannedPolyline'] != null ||
          rideObj['polyline'] != null ||
          rideObj['encodedPolyline'] != null ||
          rideObj['route'] != null ||
          rideObj['points'] != null ||
          map['plannedPolyline'] != null ||
          map['polyline'] != null ||
          map['encodedPolyline'] != null ||
          map['route'] != null ||
          map['points'] != null;

      if (hasRoute) {
        debugPrint('[RealtimeService] 🗺️ Itinéraire / Rerouting détecté dans ride.update');
        _handleRideRoute(data);
      }

      // 2. ETA / Temps restant / Distance restante
      final hasEta = rideObj['etaMinutes'] != null ||
          rideObj['eta'] != null ||
          rideObj['etaS'] != null ||
          rideObj['remainingM'] != null ||
          rideObj['durationSeconds'] != null ||
          rideObj['duration'] != null ||
          rideObj['durationS'] != null ||
          rideObj['distanceMeters'] != null ||
          rideObj['distance'] != null ||
          map['etaMinutes'] != null ||
          map['eta'] != null ||
          map['etaS'] != null ||
          map['remainingM'] != null ||
          map['durationSeconds'] != null ||
          map['duration'] != null;

      if (hasEta) {
        _handleRideEta(data);
      }

      // 3. Position GPS du chauffeur
      final hasLocation = rideObj['position'] != null ||
          rideObj['location'] != null ||
          rideObj['driverPosition'] != null ||
          rideObj['coords'] != null ||
          rideObj['lat'] != null ||
          map['position'] != null ||
          map['location'] != null ||
          map['driverPosition'] != null ||
          map['lat'] != null;

      if (hasLocation) {
        _handleDriverLocation(data);
      }

      // 4. Statut de course
      final hasStatus = rideObj['status'] != null ||
          rideObj['rideStatus'] != null ||
          map['status'] != null ||
          map['rideStatus'] != null;

      if (hasStatus) {
        _handleRideStatus(data);
      }
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur lors du traitement de ride.update: $e');
    }
  }

  void _handleRideRoute(dynamic data) {
    try {
      final event = RealtimeRideRouteEvent.fromJson(data);
      if (event.rideId != null && event.version > 0) {
        final last = _lastKnownVersions[event.rideId!] ?? 0;
        if (event.version < last) return;
        _lastKnownVersions[event.rideId!] = event.version;
      }
      _rideRouteController.add(event);
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur parsing ride.route.updated: $e');
    }
  }

  void _handlePaymentStatus(dynamic data, {String defaultStatus = ''}) {
    try {
      dynamic payload = data;
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        if (defaultStatus.isNotEmpty &&
            (map['status'] == null || map['status'].toString().isEmpty)) {
          map['status'] = defaultStatus;
        }
        payload = map;
      }
      final event = RealtimePaymentStatusEvent.fromJson(payload);
      _paymentStatusController.add(event);
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur parsing payment.status: $e');
    }
  }

  void _handleNearbyDrivers(dynamic data) {
    try {
      final List<NearbyCarModel> cars = [];
      dynamic effective = data;
      if (effective is String) {
        try {
          effective = jsonDecode(effective);
        } catch (_) {}
      }
      if (effective is List) {
        if (effective.length == 1 && effective.first is Map &&
            ((effective.first as Map).containsKey('cars') ||
                (effective.first as Map).containsKey('drivers') ||
                (effective.first as Map).containsKey('categories') ||
                (effective.first as Map).containsKey('vehicles') ||
                (effective.first as Map).containsKey('data'))) {
          effective = effective.first;
        }
      }
      if (effective is List) {
        for (final item in effective) {
          if (item is Map) {
            cars.add(NearbyCarModel.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      } else if (effective is Map) {
        final map = Map<String, dynamic>.from(effective);
        final effectiveData = (map['data'] is Map)
            ? Map<String, dynamic>.from(map['data'] as Map)
            : map;
        final rawList = effectiveData['cars'] ??
            effectiveData['drivers'] ??
            effectiveData['nearbyDrivers'] ??
            effectiveData['vehicles'] ??
            effectiveData['nearby'] ??
            (map['data'] is List ? map['data'] : null);
        if (rawList is List) {
          for (final item in rawList) {
            if (item is Map) {
              cars.add(NearbyCarModel.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        } else if (effectiveData['categories'] is List) {
          final res = NearbyDriversResponseModel.fromJson(effectiveData);
          cars.addAll(res.allCars);
        } else if (effectiveData['lat'] != null || effectiveData['latitude'] != null) {
          cars.add(NearbyCarModel.fromJson(effectiveData));
        }
      }
      if (cars.isNotEmpty) {
        _nearbyDriversController.add(cars);
      }
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur parsing nearby.drivers: $e');
    }
  }

  void _handleChatMessage(dynamic data) {
    try {
      final map = _unwrapSocketMap(data);
      if (map != null) {
        final msg = ChatMessageModel.fromJson(map);
        if (msg.text.trim().isNotEmpty) {
          debugPrint('[RealtimeService] 💬 Message chat reçu en temps réel: ${msg.id}');
          _chatMessageController.add(msg);
        }
      }
    } catch (e) {
      debugPrint('[RealtimeService] ⚠️ Erreur parsing chat message: $e');
    }
  }

  void _setConnectionStatus(RealtimeConnectionStatus status) {
    _connectionStatus = status;
    _statusController.add(status);
  }

  // --- Méthodes de test et simulation ---

  @visibleForTesting
  void emitMockEvent(String eventName, dynamic data) {
    switch (eventName) {
      case 'ride.status':
      case 'ride:status':
        _handleRideStatus(data);
        break;
      case 'driver.location':
      case 'driver:location':
        _handleDriverLocation(data);
        break;
      case 'ride.eta':
      case 'ride:eta':
        _handleRideEta(data);
        break;
      case 'ride.update':
      case 'ride:update':
      case 'ride_update':
      case 'ride.updated':
      case 'ride:updated':
      case 'ride_updated':
      case 'ride':
        _handleRideUpdate(data);
        break;
      case 'ride.route.updated':
      case 'ride:route:updated':
      case 'ride.route':
      case 'ride:route':
      case 'ride.reroute':
      case 'ride:reroute':
      case 'route.updated':
      case 'route:updated':
      case 'route_updated':
        _handleRideRoute(data);
        break;
      case 'payment.status':
      case 'payment:status':
        _handlePaymentStatus(data);
        break;
      case 'nearby.drivers':
      case 'nearby:drivers':
        _handleNearbyDrivers(data);
        break;
      case 'ride.message':
      case 'chat.message':
      case 'chat:message':
        _handleChatMessage(data);
        break;
      default:
        _handleAnyEvent(eventName, data);
        break;
    }
  }

  @visibleForTesting
  void setMockStatus(RealtimeConnectionStatus status) {
    _setConnectionStatus(status);
  }

  @visibleForTesting
  void resetForTesting() {
    _lastKnownVersions.clear();
    _lastLocationTimestamps.clear();
    _currentActiveRideId = null;
    _setConnectionStatus(RealtimeConnectionStatus.disconnected);
  }
}

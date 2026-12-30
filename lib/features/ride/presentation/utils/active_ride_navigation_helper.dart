import 'package:flutter/widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/pages/active_ride_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_approaching_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_search_page.dart';
import 'package:seddo/services/route_service.dart';

/// Helper to reconstruct the active ride screen (DriverSearchPage,
/// DriverApproachingPage, or ActiveRidePage) from raw ride data.
class ActiveRideNavigationHelper {
  static double? _parseDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  /// Extrait la liste ordonnée des arrêts intermédiaires (`stops`) depuis un JSON
  /// de course backend (`GET /v1/rides/current`, `GET /v1/rides/{id}`, `POST /v1/rides`, WebSocket).
  static List<PlaceSearchResult> extractStopsFromRideJson(
    Map<String, dynamic>? ride,
  ) {
    if (ride == null || ride.isEmpty) return const [];
    final rideObj = ride['ride'] is Map
        ? Map<String, dynamic>.from(ride['ride'] as Map)
        : (ride['data'] is Map
            ? Map<String, dynamic>.from(ride['data'] as Map)
            : ride);
    final quoteObj = rideObj['quote'] is Map
        ? Map<String, dynamic>.from(rideObj['quote'] as Map)
        : (ride['quote'] is Map
            ? Map<String, dynamic>.from(ride['quote'] as Map)
            : null);
    final routeObj = rideObj['route'] is Map
        ? Map<String, dynamic>.from(rideObj['route'] as Map)
        : (ride['route'] is Map
            ? Map<String, dynamic>.from(ride['route'] as Map)
            : null);
    final deliveryObj = rideObj['delivery'] is Map
        ? Map<String, dynamic>.from(rideObj['delivery'] as Map)
        : (ride['delivery'] is Map
            ? Map<String, dynamic>.from(ride['delivery'] as Map)
            : null);

    List<dynamic>? rawList;
    final candidates = <dynamic>[
      rideObj['stops'],
      ride['stops'],
      deliveryObj?['stops'],
      quoteObj?['stops'],
      routeObj?['stops'],
      rideObj['rideStops'],
      ride['rideStops'],
      rideObj['intermediateStops'],
      ride['intermediateStops'],
      rideObj['waypoints'],
      ride['waypoints'],
    ];
    for (final candidate in candidates) {
      if (candidate is List && candidate.isNotEmpty) {
        rawList = candidate;
        break;
      }
    }
    if (rawList == null || rawList.isEmpty) return const [];

    final indexed = <({int sortKey, int originalIndex, PlaceSearchResult place})>[];
    for (int i = 0; i < rawList.length; i++) {
      final item = rawList[i];
      if (item is String) {
        final addr = item.trim();
        if (addr.isEmpty) continue;
        final main = addr.contains(',') ? addr.split(',').first.trim() : addr;
        indexed.add((
          sortKey: i,
          originalIndex: i,
          place: PlaceSearchResult(
            id: 'stop_$i',
            mainText: main.isNotEmpty ? main : 'Arrêt ${i + 1}',
            secondaryText: addr,
            fullAddress: addr,
            latitude: 0.0,
            longitude: 0.0,
          ),
        ));
        continue;
      }
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final nestedLoc = map['location'] is Map
          ? Map<String, dynamic>.from(map['location'] as Map)
          : (map['coords'] is Map
              ? Map<String, dynamic>.from(map['coords'] as Map)
              : (map['point'] is Map
                  ? Map<String, dynamic>.from(map['point'] as Map)
                  : null));
      final address = (map['address'] ??
              map['formattedAddress'] ??
              map['fullAddress'] ??
              map['label'] ??
              map['name'] ??
              map['mainText'] ??
              map['placeName'] ??
              map['title'] ??
              map['description'] ??
              map['street'] ??
              nestedLoc?['address'] ??
              '')
          .toString()
          .trim();
      final lat = _parseDouble(map['lat']) ??
          _parseDouble(map['latitude']) ??
          _parseDouble(nestedLoc?['lat']) ??
          _parseDouble(nestedLoc?['latitude']) ??
          0.0;
      final lng = _parseDouble(map['lng']) ??
          _parseDouble(map['longitude']) ??
          _parseDouble(map['lon']) ??
          _parseDouble(nestedLoc?['lng']) ??
          _parseDouble(nestedLoc?['longitude']) ??
          _parseDouble(nestedLoc?['lon']) ??
          0.0;
      if (address.isEmpty && lat == 0.0 && lng == 0.0) continue;
      final explicitMain = (map['mainText'] ?? map['name'] ?? map['title'] ?? '')
          .toString()
          .trim();
      final main = explicitMain.isNotEmpty
          ? explicitMain
          : (address.contains(',')
              ? address.split(',').first.trim()
              : (address.isNotEmpty ? address : 'Arrêt ${i + 1}'));
      final orderVal = _parseInt(
            map['order'] ??
                map['stopOrder'] ??
                map['index'] ??
                map['sequence'] ??
                map['position'],
          ) ??
          i;
      indexed.add((
        sortKey: orderVal,
        originalIndex: i,
        place: PlaceSearchResult(
          id: (map['id'] ?? 'stop_$i').toString(),
          mainText: main.isNotEmpty ? main : 'Arrêt ${i + 1}',
          secondaryText: address,
          fullAddress: address.isNotEmpty ? address : main,
          latitude: lat,
          longitude: lng,
        ),
      ));
    }
    indexed.sort((a, b) {
      final cmp = a.sortKey.compareTo(b.sortKey);
      return cmp != 0 ? cmp : a.originalIndex.compareTo(b.originalIndex);
    });
    return indexed.map((e) => e.place).toList();
  }

  /// Resolves the corresponding active ride screen according to the current ride status.
  /// Returns null if the ride is completed, cancelled or not active.
  static Widget? resolveActiveRidePage(
    Map<String, dynamic> ride, {
    RideService? rideService,
  }) {
    final status = (ride['status'] as String? ?? '').toUpperCase();
    final rideId = ride['id']?.toString();
    if (rideId != null &&
        RideService.lastCompletedRideId != null &&
        rideId == RideService.lastCompletedRideId) {
      return null;
    }
    if (status == 'COMPLETED' ||
        status.startsWith('CANCEL') ||
        status == 'NO_DRIVER' ||
        status == 'NO_SHOW' ||
        status.isEmpty) {
      return null;
    }

    final quoteObj = ride['quote'] as Map<String, dynamic>?;
    final pickupRaw = (ride['pickup'] is Map ? ride['pickup'] as Map<String, dynamic> : null) ??
        (quoteObj?['pickup'] is Map ? quoteObj!['pickup'] as Map<String, dynamic> : null) ??
        (ride['departure'] is Map ? ride['departure'] as Map<String, dynamic> : null) ??
        {};

    final dropoffRaw = (ride['dropoff'] is Map ? ride['dropoff'] as Map<String, dynamic> : null) ??
        (quoteObj?['dropoff'] is Map ? quoteObj!['dropoff'] as Map<String, dynamic> : null) ??
        (ride['destination'] is Map ? ride['destination'] as Map<String, dynamic> : null) ??
        {};

    final pickupAddress = (pickupRaw['address'] as String?) ??
        (ride['pickupAddress'] as String?) ??
        (quoteObj?['pickupAddress'] as String?) ??
        'Point de départ';

    final dropoffAddress = (dropoffRaw['address'] as String?) ??
        (ride['dropoffAddress'] as String?) ??
        (quoteObj?['dropoffAddress'] as String?) ??
        'Point d\'arrivée';

    final pickupLat = (pickupRaw['lat'] as num?)?.toDouble() ??
        (ride['pickupLat'] as num?)?.toDouble() ??
        (pickupRaw['latitude'] as num?)?.toDouble();
    final pickupLng = (pickupRaw['lng'] as num?)?.toDouble() ??
        (ride['pickupLng'] as num?)?.toDouble() ??
        (pickupRaw['longitude'] as num?)?.toDouble();

    final dropoffLat = (dropoffRaw['lat'] as num?)?.toDouble() ??
        (ride['dropoffLat'] as num?)?.toDouble() ??
        (dropoffRaw['latitude'] as num?)?.toDouble();
    final dropoffLng = (dropoffRaw['lng'] as num?)?.toDouble() ??
        (ride['dropoffLng'] as num?)?.toDouble() ??
        (dropoffRaw['longitude'] as num?)?.toDouble();

    if (pickupLat == null || pickupLng == null || dropoffLat == null || dropoffLng == null) {
      return null;
    }

    final departure = PlaceSearchResult(
      id: 'pickup',
      mainText: pickupAddress.split(',').first.trim().isNotEmpty
          ? pickupAddress.split(',').first.trim()
          : 'Départ',
      secondaryText: pickupAddress,
      fullAddress: pickupAddress,
      latitude: pickupLat,
      longitude: pickupLng,
    );

    final destination = PlaceSearchResult(
      id: 'dropoff',
      mainText: dropoffAddress.split(',').first.trim().isNotEmpty
          ? dropoffAddress.split(',').first.trim()
          : 'Destination',
      secondaryText: dropoffAddress,
      fullAddress: dropoffAddress,
      latitude: dropoffLat,
      longitude: dropoffLng,
    );

    final isConfort = (ride['category'] as String? ?? '').toUpperCase() == 'CONFORT';
    final rideType = isConfort ? RideType.confort : RideType.eco;

    final plannedTrafficRaw = (ride['plannedTraffic'] ?? ride['traffic']) as List<dynamic>?;
    final List<TrafficSegmentModel> plannedTraffic = plannedTrafficRaw != null
        ? plannedTrafficRaw
            .whereType<Map<String, dynamic>>()
            .map((item) => TrafficSegmentModel.fromJson(item))
            .toList()
        : const [];

    final rideOption = RideOptionModel(
      type: rideType,
      title: isConfort ? 'Seddo Confort' : 'Seddo Eco',
      subtitle: (ride['categoryName'] as String?) ??
          (isConfort ? 'Seddo Confort' : 'Seddo Eco'),
      price: (ride['finalPrice'] ?? ride['price'] ?? 2000) as int,
      capacity: 4,
      estimatedArrival: 'Dans 15 min',
      pickupDuration: '3 min',
      traffic: plannedTraffic,
    );

    final routeRaw = ride['route'] as Map<String, dynamic>?;
    List<LatLng> tripPolyline = [];
    final plannedPolylineStr = (ride['plannedPolyline'] ??
        ride['polyline'] ??
        routeRaw?['polyline'] ??
        routeRaw?['remainingPolyline'] ??
        ride['remainingPolyline']) as String?;
    if (plannedPolylineStr != null && plannedPolylineStr.isNotEmpty) {
      tripPolyline = RouteService.decodePolyline(plannedPolylineStr);
    }

    final stops = extractStopsFromRideJson(ride);

    if (status == 'SEARCHING' || status == 'PAYMENT_PENDING') {
      return DriverSearchPage(
        departure: departure,
        destination: destination,
        stops: stops,
        rideOption: rideOption,
        polylinePoints: tripPolyline,
        traffic: plannedTraffic,
        rideId: ride['id']?.toString(),
        rideService: rideService,
      );
    }

    final phase = (routeRaw?['phase'] as String? ?? '').toUpperCase();
    final startedAt = ride['startedAt'];

    final driver = DriverModel.fromRideJson(
      ride,
      defaultRideType: rideType,
    );

    final departureCode =
        DriverModel.extractDepartureCode(ride, fallback: '4821');

    final isTripUnderway = (status == 'IN_PROGRESS' ||
            phase == 'TRIP' ||
            (startedAt != null && startedAt.toString().isNotEmpty)) &&
        phase != 'APPROACH';

    if (isTripUnderway) {
      return ActiveRidePage(
        departure: departure,
        destination: destination,
        stops: stops,
        rideOption: rideOption,
        driver: driver,
        polylinePoints: tripPolyline,
        autoStartSimulation: true,
        rideId: rideId,
        rideService: rideService,
      );
    }

    return DriverApproachingPage(
      departure: departure,
      destination: destination,
      stops: stops,
      rideOption: rideOption,
      driver: driver,
      departureCode: departureCode,
      polylinePoints: tripPolyline,
      autoStartSimulation: false,
      rideId: rideId,
      rideService: rideService,
    );
  }
}

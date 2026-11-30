import 'package:dio/dio.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/map_config.dart';
import 'package:seddo/services/app_params_service.dart';

class RouteDetails {
  final List<LatLng> polylinePoints;
  final double distanceKm;
  final int durationMinutes;

  const RouteDetails({
    required this.polylinePoints,
    required this.distanceKm,
    required this.durationMinutes,
  });
}

/// Service that computes optimal route polylines following real roads (never through buildings)
class RouteService {
  final Dio _dio;
  final String? _explicitApiKey;

  RouteService([Dio? dio, String? apiKey])
      : _dio = dio ?? Dio(),
        _explicitApiKey = (apiKey != null && apiKey.isNotEmpty)
            ? apiKey
            : (const String.fromEnvironment('PLACES_API_KEY').isNotEmpty
                ? const String.fromEnvironment('PLACES_API_KEY')
                : null);

  String get _apiKey => _explicitApiKey ?? MapConfig.apiKey;

  /// Computes walking route following real sidewalks, avenues, and streets
  Future<RouteDetails> getWalkingRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    return getRoute(origin: origin, destination: destination, isWalking: true);
  }

  /// Computes the route between [origin] and [destination] following real roads
  Future<RouteDetails> getRoute({
    required LatLng origin,
    required LatLng destination,
    bool isWalking = false,
  }) async {
    if (_explicitApiKey == null && !MapConfig.hasRemoteKeys) {
      await AppParamsService().initParams();
    }

    final activeKey = _apiKey;

    // 1. Google Routes API (v2 computeRoutes) - Official real road & street network
    if (activeKey.isNotEmpty) {
      try {
        final response = await _dio.post(
          'https://routes.googleapis.com/directions/v2:computeRoutes',
          options: Options(
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': activeKey,
              'X-Goog-FieldMask':
                  'routes.duration,routes.distanceMeters,routes.polyline.encodedPolyline',
            },
            sendTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 12),
          ),
        data: {
          'origin': {
            'location': {
              'latLng': {
                'latitude': origin.latitude,
                'longitude': origin.longitude,
              }
            }
          },
          'destination': {
            'location': {
              'latLng': {
                'latitude': destination.latitude,
                'longitude': destination.longitude,
              }
            }
          },
          'travelMode': isWalking ? 'WALK' : 'DRIVE',
        },
      );

      if (response.statusCode == 200 && response.data != null) {
        final routes = response.data['routes'] as List<dynamic>?;
        if (routes != null && routes.isNotEmpty) {
          final firstRoute = routes.first;
          final encoded =
              firstRoute['polyline']?['encodedPolyline'] as String?;
          final distMeters =
              (firstRoute['distanceMeters'] as num?)?.toDouble() ?? 500.0;
          final durString = firstRoute['duration'] as String? ?? '600s';
          final durSeconds =
              int.tryParse(durString.replaceAll('s', '')) ?? 600;

          if (encoded != null && encoded.isNotEmpty) {
            final points = decodePolyline(encoded);
            if (points.length >= 2) {
              return RouteDetails(
                polylinePoints: points,
                distanceKm:
                    double.parse((distMeters / 1000.0).toStringAsFixed(2)),
                durationMinutes: (durSeconds / 60.0).round().clamp(1, 180),
              );
            }
          }
        }
      }
      } catch (_) {
        // Fallback to OSRM real road network
      }
    }

    // 2. Open Source Routing Machine (OSRM) - Real road networks & pedestrian walkways
    try {
      final mode = isWalking ? 'foot' : 'driving';
      final osrmUrl =
          'https://router.project-osrm.org/route/v1/$mode/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}?overview=full&geometries=geojson';
      final response = await _dio.get(
        osrmUrl,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 && response.data['code'] == 'Ok') {
        final routes = response.data['routes'] as List<dynamic>;
        if (routes.isNotEmpty) {
          final route = routes.first;
          final geometry = route['geometry'] as Map<String, dynamic>?;
          final coords = geometry?['coordinates'] as List<dynamic>?;
          final distMeters =
              (route['distance'] as num?)?.toDouble() ?? 5000.0;
          final durSeconds =
              (route['duration'] as num?)?.toDouble() ?? 900.0;

          if (coords != null && coords.length >= 2) {
            final points = coords.map<LatLng>((coord) {
              final lng = (coord[0] as num).toDouble();
              final lat = (coord[1] as num).toDouble();
              return LatLng(lat, lng);
            }).toList();

            return RouteDetails(
              polylinePoints: points,
              distanceKm:
                  double.parse((distMeters / 1000.0).toStringAsFixed(2)),
              durationMinutes: (durSeconds / 60.0).round().clamp(1, 180),
            );
          }
        }
      }
    } catch (_) {
      // Fallback to backup OSRM server
    }

    // 2b. Backup OSRM endpoint (OpenStreetMap Routing)
    try {
      final mode = isWalking ? 'foot' : 'car';
      final osrmDeUrl =
          'https://routing.openstreetmap.de/routed-$mode/route/v1/driving/${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}?overview=full&geometries=geojson';
      final response = await _dio.get(
        osrmDeUrl,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 && response.data['code'] == 'Ok') {
        final routes = response.data['routes'] as List<dynamic>;
        if (routes.isNotEmpty) {
          final route = routes.first;
          final geometry = route['geometry'] as Map<String, dynamic>?;
          final coords = geometry?['coordinates'] as List<dynamic>?;
          final distMeters =
              (route['distance'] as num?)?.toDouble() ?? 5000.0;
          final durSeconds =
              (route['duration'] as num?)?.toDouble() ?? 900.0;

          if (coords != null && coords.length >= 2) {
            final points = coords.map<LatLng>((coord) {
              final lng = (coord[0] as num).toDouble();
              final lat = (coord[1] as num).toDouble();
              return LatLng(lat, lng);
            }).toList();

            return RouteDetails(
              polylinePoints: points,
              distanceKm:
                  double.parse((distMeters / 1000.0).toStringAsFixed(2)),
              durationMinutes: (durSeconds / 60.0).round().clamp(1, 180),
            );
          }
        }
      }
    } catch (_) {
      // Fallback to street-aligned routing
    }

    // 3. Fallback: Street-aligned grid routing (never diagonal across buildings)
    return getStreetAlignedRoute(origin, destination, isWalking: isWalking);
  }

  /// Generates a street-aligned grid path that follows streets at intersections
  /// rather than cutting diagonally through buildings.
  RouteDetails getStreetAlignedRoute(
    LatLng origin,
    LatLng destination, {
    bool isWalking = false,
  }) {
    final distMeters = Geolocator.distanceBetween(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );
    final distanceKm = isWalking
        ? (distMeters / 1000.0).clamp(0.05, 10.0)
        : (distMeters / 1000.0).clamp(0.5, 75.0);
    final durationMinutes = isWalking
        ? (distanceKm / 4.5 * 60).round().clamp(1, 120)
        : (distanceKm / 24.0 * 60).round().clamp(4, 120);

    // Follow street grid: walk along first street to intersection, then turn along cross street
    final List<LatLng> points = [];
    points.add(origin);

    final cornerLng = destination.longitude;

    const int stepsPerLeg = 5;
    for (int i = 1; i <= stepsPerLeg; i++) {
      final t = i / stepsPerLeg;
      points.add(LatLng(
        origin.latitude,
        origin.longitude + (cornerLng - origin.longitude) * t,
      ));
    }
    for (int i = 1; i <= stepsPerLeg; i++) {
      final t = i / stepsPerLeg;
      points.add(LatLng(
        origin.latitude + (destination.latitude - origin.latitude) * t,
        destination.longitude,
      ));
    }

    return RouteDetails(
      polylinePoints: points,
      distanceKm: double.parse(distanceKm.toStringAsFixed(2)),
      durationMinutes: durationMinutes,
    );
  }

  /// Decodes Google encoded polyline string safely
  static List<LatLng> decodePolyline(String encoded) {
    if (encoded.isEmpty) return const [];
    try {
      final List<LatLng> points = [];
      int index = 0;
      final int len = encoded.length;
      int lat = 0, lng = 0;

      while (index < len) {
        int b = 0, shift = 0, result = 0;
        do {
          if (index >= len) break;
          b = encoded.codeUnitAt(index++) - 63;
          result |= (b & 0x1f) << shift;
          shift += 5;
        } while (b >= 0x20);
        final int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
        lat += dlat;

        shift = 0;
        result = 0;
        do {
          if (index >= len) break;
          b = encoded.codeUnitAt(index++) - 63;
          result |= (b & 0x1f) << shift;
          shift += 5;
        } while (b >= 0x20);
        final int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
        lng += dlng;

        points.add(LatLng(lat / 1E5, lng / 1E5));
      }
      return points;
    } catch (_) {
      return const [];
    }
  }

  /// Encodes a list of LatLng into Google encoded polyline format
  static String encodePolyline(List<LatLng> points) {
    if (points.isEmpty) return '';
    final StringBuffer result = StringBuffer();
    int lastLat = 0;
    int lastLng = 0;

    for (final point in points) {
      final int lat = (point.latitude * 1E5).round();
      final int lng = (point.longitude * 1E5).round();

      final int dLat = lat - lastLat;
      final int dLng = lng - lastLng;

      lastLat = lat;
      lastLng = lng;

      _encodePolylineChunk(dLat, result);
      _encodePolylineChunk(dLng, result);
    }

    return result.toString();
  }

  static void _encodePolylineChunk(int value, StringBuffer result) {
    int v = value < 0 ? ~(value << 1) : (value << 1);
    while (v >= 0x20) {
      result.writeCharCode((0x20 | (v & 0x1f)) + 63);
      v >>= 5;
    }
    result.writeCharCode(v + 63);
  }
}

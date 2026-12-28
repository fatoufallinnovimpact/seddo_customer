import 'package:equatable/equatable.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/presentation/utils/active_ride_navigation_helper.dart';
import 'package:seddo/services/places_service.dart';
import 'package:seddo/services/route_service.dart';

/// Type of icon displayed for past rides in Activity history.
enum ActivityRideIconType {
  car,
  airport,
  briefcase,
  deliveryMoto,
  deliveryCar,
}

/// Model representing a single ride entry in the user's Activity page.
class ActivityRideItem extends Equatable {
  final String id;
  final String title;
  final String subtitle;
  final int price;
  final String priceText;
  final String status;
  final String dateTag;
  final String dateText;
  final String departureTime;
  final String arrivalTime;
  final String durationText;
  final String distanceText;
  final PlaceSearchResult departure;
  final PlaceSearchResult destination;
  final List<PlaceSearchResult> stops;
  final DriverModel? driver;
  final String? driverInitials;
  final String orangeRef;
  final String category;
  final String service;
  final String? categoryName;
  final bool isRecentWithMap;
  final bool isCancelled;
  final bool isRefunded;
  final ActivityRideIconType iconType;
  final List<LatLng> polylinePoints;
  final List<TrafficSegmentModel> trafficSegments;
  final String? startCode;
  final String? paymentMethod;
  final String? paymentPhone;
  final String? paymentStatus;
  final DateTime? createdAt;

  const ActivityRideItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.price,
    required this.priceText,
    required this.status,
    required this.dateTag,
    required this.dateText,
    required this.departureTime,
    required this.arrivalTime,
    required this.durationText,
    required this.distanceText,
    required this.departure,
    required this.destination,
    this.stops = const [],
    this.driver,
    this.driverInitials,
    required this.orangeRef,
    this.category = 'ECO',
    this.service = 'RIDE',
    this.categoryName,
    this.isRecentWithMap = false,
    this.isCancelled = false,
    this.isRefunded = false,
    this.iconType = ActivityRideIconType.car,
    this.polylinePoints = const [],
    this.trafficSegments = const [],
    this.startCode,
    this.paymentMethod,
    this.paymentPhone,
    this.paymentStatus,
    this.createdAt,
  });

  /// True si l'entrée concerne une course de livraison (Moto ou Voiture).
  bool get isDelivery {
    final s = service.toUpperCase().trim();
    final cat = category.toUpperCase().trim();
    final catName = (categoryName ?? '').toLowerCase();
    return s == 'DELIVERY' ||
        cat.startsWith('EXPRESS') ||
        cat.contains('DELIVERY') ||
        catName.contains('express') ||
        catName.contains('livraison') ||
        iconType == ActivityRideIconType.deliveryMoto ||
        iconType == ActivityRideIconType.deliveryCar;
  }

  /// True si la livraison est effectuée en voiture (Express Voiture).
  bool get isDeliveryCar {
    if (!isDelivery) return false;
    final cat = category.toUpperCase().trim();
    final catName = (categoryName ?? '').toLowerCase();
    return cat.contains('CAR') ||
        catName.contains('voiture') ||
        catName.contains('car') ||
        iconType == ActivityRideIconType.deliveryCar;
  }

  /// True si la livraison est effectuée en moto (Express Moto).
  bool get isDeliveryMoto => isDelivery && !isDeliveryCar;

  /// Libellé court affiché dans la liste d'activité pour distinguer les livraisons.
  String get deliveryBadgeLabel =>
      isDeliveryCar ? 'Livraison voiture' : 'Livraison moto';

  String get categoryLabel {
    if (isDelivery) {
      if (categoryName != null && categoryName!.trim().isNotEmpty) {
        return categoryName!.trim();
      }
      return isDeliveryCar ? 'Express Voiture' : 'Express Moto';
    }
    return category.toUpperCase() == 'CONFORT' ? 'Seddo Confort' : 'Seddo Éco';
  }

  RideOptionModel toRideOptionModel() {
    final isConfort = category.toUpperCase() == 'CONFORT';
    return RideOptionModel(
      type: isConfort ? RideType.confort : RideType.eco,
      title: categoryLabel,
      subtitle: '$arrivalTime · à $durationText',
      capacity: 4,
      price: price,
      estimatedArrival: arrivalTime,
      pickupDuration: durationText,
    );
  }

  /// Format an integer price with spaces (e.g. 1750 -> '1 750 F')
  static String formatPrice(int amount) {
    final str = amount.toString();
    final buffer = StringBuffer();
    final len = str.length;
    for (int i = 0; i < len; i++) {
      if (i > 0 && (len - i) % 3 == 0) {
        buffer.write(' ');
      }
      buffer.write(str[i]);
    }
    return '${buffer.toString()} F';
  }

  static double _parseDriverRating(Map driverMap) {
    final raw = driverMap['rating'] ??
        driverMap['averageRating'] ??
        driverMap['ratingAvg'];
    if (raw is num) return raw.toDouble().clamp(0.0, 5.0);
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null) return parsed.clamp(0.0, 5.0);
    }
    return 0.0;
  }

  /// Parses an item returned by GET /v1/rides (RidesController_history)
  factory ActivityRideItem.fromBackendSummary(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final ref = (json['ref'] ?? 'SD-1000').toString();
    final rawStatus = (json['status'] ?? '').toString().toUpperCase();
    final category = (json['category'] ?? 'ECO').toString().toUpperCase();
    final categoryName = json['categoryName']?.toString().trim();
    final rawService = (json['service'] ?? '').toString().toUpperCase().trim();
    final hasDeliveryObj = json['delivery'] is Map;
    final isDelivery = rawService == 'DELIVERY' ||
        hasDeliveryObj ||
        category.startsWith('EXPRESS') ||
        category.contains('DELIVERY') ||
        (categoryName?.toLowerCase().contains('express') ?? false) ||
        (categoryName?.toLowerCase().contains('livraison') ?? false);
    final service = isDelivery
        ? 'DELIVERY'
        : (rawService.isNotEmpty ? rawService : 'RIDE');
    final isDeliveryCar = isDelivery &&
        (category.contains('CAR') ||
            (categoryName?.toLowerCase().contains('voiture') ?? false) ||
            (categoryName?.toLowerCase().contains('car') ?? false));
    final price = (json['price'] as num?)?.toInt() ?? 0;
    final distanceM = (json['distanceM'] as num?)?.toInt() ?? 0;

    final isCancelled = rawStatus.contains('CANCEL');
    final isRefunded = json['refund'] != null && json['refund'] != false;

    String statusText;
    if (rawStatus.contains('CANCEL')) {
      statusText = 'Annulée';
    } else if (rawStatus == 'NO_DRIVER') {
      statusText = isDelivery ? 'Sans coursier' : 'Sans chauffeur';
    } else if (rawStatus == 'PAYMENT_FAILED') {
      statusText = 'Échec';
    } else if (rawStatus == 'COMPLETED') {
      statusText = 'Terminée';
    } else if (rawStatus == 'IN_PROGRESS' || rawStatus == 'TRIP') {
      statusText = 'En cours';
    } else if (rawStatus == 'PENDING') {
      statusText = 'En attente';
    } else if (isRefunded) {
      statusText = 'Remboursée';
    } else {
      statusText = 'Terminée';
    }

    // Date & Time formatting
    DateTime? created;
    if (json['createdAt'] != null) {
      created = DateTime.tryParse(json['createdAt'].toString());
    }
    final now = DateTime.now();
    String dateText = 'Aujourd\'hui';
    String timeStr = '12:00';
    if (created != null) {
      final local = created.toLocal();
      final h = local.hour.toString().padLeft(2, '0');
      final m = local.minute.toString().padLeft(2, '0');
      timeStr = '$h:$m';

      final diffDays = DateTime(now.year, now.month, now.day)
          .difference(DateTime(local.year, local.month, local.day))
          .inDays;
      if (diffDays == 0) {
        dateText = 'Aujourd\'hui';
      } else if (diffDays == 1) {
        dateText = 'Hier';
      } else {
        const months = [
          'janv.',
          'févr.',
          'mars',
          'avr.',
          'mai',
          'juin',
          'juil.',
          'août',
          'sept.',
          'oct.',
          'nov.',
          'déc.'
        ];
        const days = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.'];
        final dayName = days[(local.weekday - 1) % 7];
        final monthName = months[(local.month - 1) % 12];
        dateText = '$dayName ${local.day} $monthName';
      }
    }
    final dateTag = '$dateText · $timeStr';

    // Distance and Duration text
    final distanceText = distanceM >= 1000
        ? '${(distanceM / 1000.0).toStringAsFixed(1).replaceAll('.', ',')} km'
        : '$distanceM m';
    final approxMinutes = (distanceM / 400).round().clamp(5, 60);
    final durationText = '$approxMinutes min';

    // Departure and Destination
    final pMap = json['pickup'] is Map ? json['pickup'] as Map : null;
    final dMap = json['dropoff'] is Map ? json['dropoff'] as Map : null;
    final pickupRaw =
        (json['pickupAddress'] ?? pMap?['address'] ?? 'Dakar, Sénégal')
            .toString();
    final dropoffRaw =
        (json['dropoffAddress'] ?? dMap?['address'] ?? 'Almadies').toString();
    final pLat = (pMap?['lat'] as num?)?.toDouble() ??
        (json['pickupLat'] as num?)?.toDouble() ??
        14.6937;
    final pLng = (pMap?['lng'] as num?)?.toDouble() ??
        (json['pickupLng'] as num?)?.toDouble() ??
        -17.4647;
    final dLat = (dMap?['lat'] as num?)?.toDouble() ??
        (json['dropoffLat'] as num?)?.toDouble() ??
        14.7431;
    final dLng = (dMap?['lng'] as num?)?.toDouble() ??
        (json['dropoffLng'] as num?)?.toDouble() ??
        -17.5186;

    final pickupHierarchy = PlacesService.sanitizePlaceHierarchy(
      pickupRaw,
      '',
      lat: pLat,
      lng: pLng,
    );
    final dropoffHierarchy = PlacesService.sanitizePlaceHierarchy(
      dropoffRaw,
      '',
      lat: dLat,
      lng: dLng,
    );

    final pickupMain = pickupHierarchy.title;
    final dropoffMain = dropoffHierarchy.title;

    final departure = PlaceSearchResult(
      id: 'pickup_$id',
      mainText: pickupMain.isNotEmpty ? pickupMain : 'Départ',
      secondaryText: pickupHierarchy.subtitle.isNotEmpty
          ? pickupHierarchy.subtitle
          : pickupRaw,
      fullAddress: pickupRaw,
      latitude: pLat,
      longitude: pLng,
    );
    final destination = PlaceSearchResult(
      id: 'dropoff_$id',
      mainText: dropoffMain.isNotEmpty ? dropoffMain : 'Destination',
      secondaryText: dropoffHierarchy.subtitle.isNotEmpty
          ? dropoffHierarchy.subtitle
          : dropoffRaw,
      fullAddress: dropoffRaw,
      latitude: dLat,
      longitude: dLng,
    );

    // Icon type (livraison moto / livraison voiture prioritaire sur les icônes VTC)
    ActivityRideIconType iconType = ActivityRideIconType.car;
    if (isDelivery) {
      iconType = isDeliveryCar
          ? ActivityRideIconType.deliveryCar
          : ActivityRideIconType.deliveryMoto;
    } else {
      final lowerDest = dropoffRaw.toLowerCase();
      if (lowerDest.contains('aéroport') || lowerDest.contains('aibd')) {
        iconType = ActivityRideIconType.airport;
      } else if (lowerDest.contains('plateau') ||
          lowerDest.contains('carnot') ||
          lowerDest.contains('bureau') ||
          lowerDest.contains('immeuble')) {
        iconType = ActivityRideIconType.briefcase;
      }
    }

    DriverModel? driver;
    String? driverInitials;
    if (json['driver'] is Map && json['driver'] != null) {
      final driverMap = json['driver'] as Map;
      final vehicleMap =
          driverMap['vehicle'] is Map ? driverMap['vehicle'] as Map : null;
      final firstName = (driverMap['firstName'] ?? '').toString().trim();
      final lastName = (driverMap['lastName'] ?? '').toString().trim();
      final dName = '$firstName $lastName'.trim();
      if (dName.isNotEmpty) {
        if (firstName.isNotEmpty) {
          final fChar = firstName[0].toUpperCase();
          final lChar = lastName.isNotEmpty ? lastName[0].toUpperCase() : '';
          driverInitials = '$fChar$lChar';
        }
        driver = DriverModel(
          id: 'driver_${json['id']}',
          name: dName,
          phone: (driverMap['phone'] ?? '').toString(),
          rating: _parseDriverRating(driverMap),
          totalRides: (driverMap['totalRides'] as num?)?.toInt() ?? 0,
          carModel: (vehicleMap?['model'] != null && vehicleMap?['make'] != null)
              ? '${vehicleMap!['make']} ${vehicleMap['model']}'
              : 'Toyota Corolla',
          carColor: (vehicleMap?['color'] ?? '').toString(),
          licensePlate: (vehicleMap?['plate'] ?? '').toString(),
          photoUrl: driverMap['photoUrl']?.toString(),
          rideType: category == 'CONFORT' ? RideType.confort : RideType.eco,
          currentLocation: const LatLng(14.6937, -17.4647),
          etaMinutes: 3,
          distanceKm: 1.2,
        );
      }
    }

    String subtitle;
    if (isCancelled) {
      subtitle = '$dateText · $timeStr · Annulée';
    } else if (rawStatus == 'NO_DRIVER') {
      subtitle =
          '$dateText · $timeStr · ${isDelivery ? 'Sans coursier' : 'Sans chauffeur'}';
    } else if (driver != null) {
      subtitle = '${driver.name} · $distanceText';
    } else {
      subtitle = '$dateText · $timeStr · $distanceText';
    }

    final polyStr = (json['plannedPolyline'] ??
        (json['route'] is Map ? json['route']['polyline'] : null)) as String?;
    final polylinePoints = (polyStr != null && polyStr.isNotEmpty)
        ? RouteService.decodePolyline(polyStr)
        : <LatLng>[];

    final startCode = json['startCode']?.toString();
    final paymentMap = json['payment'] is Map ? json['payment'] as Map : null;
    final paymentMethod =
        (paymentMap?['method'] ?? json['paymentMethod'])?.toString();
    final paymentPhone =
        (paymentMap?['phone'] ?? json['paymentPhone'])?.toString();
    final paymentStatus =
        (paymentMap?['status'] ?? json['paymentStatus'])?.toString();

    final depTime = created != null
        ? '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}'
        : timeStr;
    final arrTime = created != null
        ? '${created.add(Duration(minutes: approxMinutes)).hour.toString().padLeft(2, '0')}:${created.add(Duration(minutes: approxMinutes)).minute.toString().padLeft(2, '0')}'
        : timeStr;

    final stops = ActiveRideNavigationHelper.extractStopsFromRideJson(json);

    return ActivityRideItem(
      id: id,
      title: dropoffMain.isNotEmpty ? dropoffMain : 'Course Seddo',
      subtitle: subtitle,
      price: price,
      priceText: formatPrice(price),
      status: statusText,
      dateTag: dateTag,
      dateText: dateText,
      departureTime: depTime,
      arrivalTime: arrTime,
      durationText: durationText,
      distanceText: distanceText,
      departure: departure,
      destination: destination,
      stops: stops,
      driver: driver,
      driverInitials: driverInitials,
      orangeRef: ref,
      category: category,
      service: service,
      categoryName: categoryName,
      isCancelled: isCancelled,
      isRefunded: isRefunded,
      iconType: iconType,
      polylinePoints: polylinePoints,
      startCode: startCode,
      paymentMethod: paymentMethod,
      paymentPhone: paymentPhone,
      paymentStatus: paymentStatus,
      createdAt: created,
    );
  }

  /// Parses detailed ride returned by GET /v1/rides/{id} (RidesController_get)
  factory ActivityRideItem.fromBackendDetail(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final ref = (json['ref'] ?? 'SD-1000').toString();
    final rawStatus = (json['status'] ?? '').toString().toUpperCase();
    final category = (json['category'] ?? 'ECO').toString().toUpperCase();
    final categoryName = json['categoryName']?.toString().trim();
    final rawService = (json['service'] ?? '').toString().toUpperCase().trim();
    final hasDeliveryObj = json['delivery'] is Map;
    final isDelivery = rawService == 'DELIVERY' ||
        hasDeliveryObj ||
        category.startsWith('EXPRESS') ||
        category.contains('DELIVERY') ||
        (categoryName?.toLowerCase().contains('express') ?? false) ||
        (categoryName?.toLowerCase().contains('livraison') ?? false);
    final service = isDelivery
        ? 'DELIVERY'
        : (rawService.isNotEmpty ? rawService : 'RIDE');
    final isDeliveryCar = isDelivery &&
        (category.contains('CAR') ||
            (categoryName?.toLowerCase().contains('voiture') ?? false) ||
            (categoryName?.toLowerCase().contains('car') ?? false));
    final price = (json['price'] as num?)?.toInt() ?? 0;
    final distanceM = (json['distanceM'] as num?)?.toInt() ?? 0;
    final durationS = (json['durationS'] as num?)?.toInt() ?? 0;
    final startCode = json['startCode']?.toString();

    final isCancelled = rawStatus.contains('CANCEL');
    final isRefunded = json['refund'] != null && json['refund'] != false;

    String statusText;
    if (rawStatus.contains('CANCEL')) {
      statusText = 'Annulée';
    } else if (rawStatus == 'NO_DRIVER') {
      statusText = isDelivery ? 'Sans coursier' : 'Sans chauffeur';
    } else if (rawStatus == 'PAYMENT_FAILED') {
      statusText = 'Échec';
    } else if (rawStatus == 'COMPLETED') {
      statusText = 'Terminée';
    } else if (rawStatus == 'IN_PROGRESS' || rawStatus == 'TRIP') {
      statusText = 'En cours';
    } else if (rawStatus == 'PENDING') {
      statusText = 'En attente';
    } else if (isRefunded) {
      statusText = 'Remboursée';
    } else {
      statusText = 'Terminée';
    }

    // Parse pickup and dropoff with real coordinates
    final pickupMap = json['pickup'] is Map ? json['pickup'] as Map : null;
    final dropoffMap = json['dropoff'] is Map ? json['dropoff'] as Map : null;

    final pickupLat = (pickupMap?['lat'] as num?)?.toDouble() ?? 14.6788;
    final pickupLng = (pickupMap?['lng'] as num?)?.toDouble() ?? -17.4631;
    final pickupAddr = (pickupMap?['address'] ?? 'Dakar, Sénégal').toString();

    final dropoffLat = (dropoffMap?['lat'] as num?)?.toDouble() ?? 14.7449;
    final dropoffLng = (dropoffMap?['lng'] as num?)?.toDouble() ?? -17.5107;
    final dropoffAddr = (dropoffMap?['address'] ?? 'Almadies').toString();

    final pickupMain = pickupAddr.split(',').first.trim();
    final dropoffMain = dropoffAddr.split(',').first.trim();

    final departure = PlaceSearchResult(
      id: 'pickup_$id',
      mainText: pickupMain.isNotEmpty ? pickupMain : 'Départ',
      secondaryText: pickupAddr,
      fullAddress: pickupAddr,
      latitude: pickupLat,
      longitude: pickupLng,
    );
    final destination = PlaceSearchResult(
      id: 'dropoff_$id',
      mainText: dropoffMain.isNotEmpty ? dropoffMain : 'Destination',
      secondaryText: dropoffAddr,
      fullAddress: dropoffAddr,
      latitude: dropoffLat,
      longitude: dropoffLng,
    );

    // Parse Polyline & Traffic conditions
    final polylineStr = json['plannedPolyline'] as String? ??
        (json['route'] is Map ? (json['route']['polyline'] as String?) : null);
    List<LatLng> polylinePoints = const [];
    if (polylineStr != null && polylineStr.isNotEmpty) {
      polylinePoints = RouteService.decodePolyline(polylineStr);
    }

    final trafficRaw = json['plannedTraffic'] as List? ??
        (json['route'] is Map ? (json['route']['traffic'] as List?) : null);
    List<TrafficSegmentModel> trafficSegments = const [];
    if (trafficRaw != null && trafficRaw.isNotEmpty) {
      trafficSegments = trafficRaw
          .map((t) => TrafficSegmentModel.fromJson(Map<String, dynamic>.from(t as Map)))
          .toList();
    }

    // Parse Driver details
    DriverModel? driver;
    String? driverInitials;
    final driverMap = json['driver'] is Map ? json['driver'] as Map : null;
    if (driverMap != null) {
      final vehicleMap =
          driverMap['vehicle'] is Map ? driverMap['vehicle'] as Map : null;

      final firstName = (driverMap['firstName'] ?? '').toString().trim();
      final lastName = (driverMap['lastName'] ?? '').toString().trim();
      final dName = '$firstName $lastName'.trim();

      if (dName.isNotEmpty) {
        if (firstName.isNotEmpty) {
          final fChar = firstName[0].toUpperCase();
          final lChar = lastName.isNotEmpty ? lastName[0].toUpperCase() : '';
          driverInitials = '$fChar$lChar';
        }

        final carModel =
            (vehicleMap?['model'] != null && vehicleMap?['make'] != null)
                ? '${vehicleMap!['make']} ${vehicleMap['model']}'
                : 'Toyota Corolla';
        final carColor = (vehicleMap?['color'] ?? 'Gris argent').toString();
        final licensePlate = (vehicleMap?['plate'] ?? 'DK 3453 BC').toString();
        final rating = _parseDriverRating(driverMap);

        driver = DriverModel(
          id: 'driver_$id',
          name: dName,
          phone: (driverMap['phone'] ?? '').toString(),
          rating: rating,
          totalRides: (driverMap['totalRides'] as num?)?.toInt() ?? 0,
          carModel: carModel,
          carColor: carColor,
          licensePlate: licensePlate,
          photoUrl: driverMap['photoUrl']?.toString(),
          rideType: category == 'CONFORT' ? RideType.confort : RideType.eco,
          currentLocation: LatLng(pickupLat, pickupLng),
          etaMinutes: 3,
          distanceKm: 1.2,
        );
      }
    }

    // Date & Time formatting
    DateTime? created;
    if (json['createdAt'] != null) {
      created = DateTime.tryParse(json['createdAt'].toString());
    }
    final now = DateTime.now();
    String dateText = 'Aujourd\'hui';
    String timeStr = '18:19';
    if (created != null) {
      final local = created.toLocal();
      final h = local.hour.toString().padLeft(2, '0');
      final m = local.minute.toString().padLeft(2, '0');
      timeStr = '$h:$m';

      final diffDays = DateTime(now.year, now.month, now.day)
          .difference(DateTime(local.year, local.month, local.day))
          .inDays;
      if (diffDays == 0) {
        dateText = 'Aujourd\'hui';
      } else if (diffDays == 1) {
        dateText = 'Hier';
      } else {
        const months = [
          'janv.',
          'févr.',
          'mars',
          'avr.',
          'mai',
          'juin',
          'juil.',
          'août',
          'sept.',
          'oct.',
          'nov.',
          'déc.'
        ];
        const days = ['Lun.', 'Mar.', 'Mer.', 'Jeu.', 'Ven.', 'Sam.', 'Dim.'];
        final dayName = days[(local.weekday - 1) % 7];
        final monthName = months[(local.month - 1) % 12];
        dateText = '$dayName ${local.day} $monthName';
      }
    }
    final dateTag = '$dateText · $timeStr';

    final distanceText = distanceM >= 1000
        ? '${(distanceM / 1000.0).toStringAsFixed(1).replaceAll('.', ',')} km'
        : '$distanceM m';
    final durationMinutes = durationS > 0
        ? (durationS / 60).round()
        : (distanceM / 400).round().clamp(5, 60);
    final durationText = '$durationMinutes min';

    // Payment details
    final paymentMap = json['payment'] is Map ? json['payment'] as Map : null;
    final paymentMethod = paymentMap?['method']?.toString();
    final paymentStatus = paymentMap?['status']?.toString();

    String subtitle;
    if (driver != null) {
      subtitle = '${driver.name} · $distanceText';
    } else if (isCancelled) {
      subtitle = '$dateText · $timeStr · Annulée';
    } else if (rawStatus == 'NO_DRIVER') {
      subtitle =
          '$dateText · $timeStr · ${isDelivery ? 'Sans coursier' : 'Sans chauffeur'}';
    } else {
      subtitle = '$dateText · $timeStr · $distanceText';
    }

    final detailIconType = isDelivery
        ? (isDeliveryCar
            ? ActivityRideIconType.deliveryCar
            : ActivityRideIconType.deliveryMoto)
        : ActivityRideIconType.car;

    final depTime = created != null
        ? '${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}'
        : timeStr;
    final arrTime = created != null
        ? '${created.add(Duration(minutes: durationMinutes)).hour.toString().padLeft(2, '0')}:${created.add(Duration(minutes: durationMinutes)).minute.toString().padLeft(2, '0')}'
        : timeStr;

    final stops = ActiveRideNavigationHelper.extractStopsFromRideJson(json);

    return ActivityRideItem(
      id: id,
      title: dropoffMain.isNotEmpty ? dropoffMain : 'Almadies',
      subtitle: subtitle,
      price: price,
      priceText: formatPrice(price),
      status: statusText,
      dateTag: dateTag,
      dateText: dateText,
      departureTime: depTime,
      arrivalTime: arrTime,
      durationText: durationText,
      distanceText: distanceText,
      departure: departure,
      destination: destination,
      stops: stops,
      driver: driver,
      driverInitials: driverInitials,
      orangeRef: ref,
      category: category,
      service: service,
      categoryName: categoryName,
      isRecentWithMap: true,
      isCancelled: isCancelled,
      isRefunded: isRefunded,
      iconType: detailIconType,
      polylinePoints: polylinePoints,
      trafficSegments: trafficSegments,
      startCode: startCode,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      createdAt: created,
    );
  }

  @override
  List<Object?> get props => [
        id,
        title,
        subtitle,
        price,
        priceText,
        status,
        dateTag,
        dateText,
        departureTime,
        arrivalTime,
        durationText,
        distanceText,
        departure,
        destination,
        stops,
        driver,
        driverInitials,
        orangeRef,
        category,
        service,
        categoryName,
        isRecentWithMap,
        isCancelled,
        isRefunded,
        iconType,
        polylinePoints,
        trafficSegments,
        startCode,
        paymentMethod,
        paymentPhone,
        paymentStatus,
        createdAt,
      ];
}

/// Model representing a refund entry in the user's Activity page.
/// Connects to GET /v1/users/me/refunds (UsersController_refunds).
class ActivityRefundItem extends Equatable {
  final String id;
  final String title;
  final String subtitle;
  final String amountText;
  final String status;
  final bool isPending;
  final ActivityRideItem? associatedRide;
  final String? rideId;
  final String? rideRef;
  final String? providerRef;
  final String? paymentMethod;
  final int? amount;
  final String? reason;
  final DateTime? createdAt;
  final DateTime? paidAt;
  final bool isDelivery;
  final List<PlaceSearchResult> stops;

  /// Indique si ce remboursement concerne une livraison (moto ou voiture).
  bool get isDeliveryRefund => isDelivery || (associatedRide?.isDelivery ?? false);

  /// Arrêts intermédiaires associés à la course remboursée (si présents).
  List<PlaceSearchResult> get effectiveStops =>
      stops.isNotEmpty ? stops : (associatedRide?.stops ?? const []);

  const ActivityRefundItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.amountText,
    required this.status,
    this.isPending = false,
    this.associatedRide,
    this.rideId,
    this.rideRef,
    this.providerRef,
    this.paymentMethod,
    this.amount,
    this.reason,
    this.createdAt,
    this.paidAt,
    this.isDelivery = false,
    this.stops = const [],
  });

  /// Factory constructor parsing response from GET /v1/users/me/refunds
  factory ActivityRefundItem.fromBackend(
    Map<String, dynamic> json, {
    ActivityRideItem? associatedRide,
  }) {
    final id = json['id']?.toString() ?? '';
    final nestedRide = json['ride'] is Map ? json['ride'] as Map : null;
    final rawRideId = (json['rideId'] ??
            json['ride_id'] ??
            nestedRide?['id'] ??
            associatedRide?.id)
        ?.toString()
        .trim();
    final rideId = (rawRideId != null && rawRideId.isNotEmpty) ? rawRideId : null;
    final rideRef = (json['rideRef'] ?? nestedRide?['ref'] ?? '').toString();
    final amount = (json['amount'] as num?)?.toInt() ?? 0;
    final rawStatus = (json['status'] ?? 'SUCCESS').toString().toUpperCase();
    final isPending = rawStatus == 'PENDING' || rawStatus == 'PROCESSING';
    final providerRef = json['providerRef']?.toString();
    final rawPaymentMethod = (json['paymentMethod'] ??
            json['method'] ??
            json['provider'] ??
            associatedRide?.paymentMethod)
        ?.toString()
        .trim();
    final paymentMethod =
        (rawPaymentMethod != null && rawPaymentMethod.isNotEmpty)
            ? rawPaymentMethod.toUpperCase()
            : null;
    final reason = json['reason']?.toString() ?? '';
    final rawService = (json['service'] ??
            nestedRide?['service'] ??
            associatedRide?.service ??
            '')
        .toString()
        .toUpperCase()
        .trim();
    final rawCategory = (json['category'] ??
            nestedRide?['category'] ??
            associatedRide?.category ??
            '')
        .toString()
        .toUpperCase()
        .trim();
    final isDelivery = (associatedRide?.isDelivery ?? false) ||
        rawService == 'DELIVERY' ||
        rawCategory.startsWith('EXPRESS') ||
        json['delivery'] is Map ||
        nestedRide?['delivery'] is Map;

    DateTime? created;
    if (json['createdAt'] != null) {
      created = DateTime.tryParse(json['createdAt'].toString());
    }

    DateTime? paid;
    if (json['paidAt'] != null) {
      paid = DateTime.tryParse(json['paidAt'].toString());
    }

    String dateStr = '';
    if (created != null) {
      final local = created.toLocal();
      const months = [
        'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
        'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'
      ];
      final monthName = months[(local.month - 1) % 12];
      dateStr = '${local.day} $monthName';
    }

    // Title: use associated ride title if available, otherwise ride reference
    String title = 'Course remboursée';
    if (associatedRide != null && associatedRide.title.isNotEmpty) {
      title = associatedRide.title;
    } else if (rideRef.isNotEmpty) {
      title = 'Course $rideRef';
    }

    // Reason description
    String reasonLabel = 'Course annulée';
    switch (reason) {
      case 'CANCELLED_BY_CLIENT':
        reasonLabel = 'Annulée par vous';
        break;
      case 'NO_DRIVER':
        reasonLabel = 'Aucun chauffeur';
        break;
      case 'NO_SHOW':
        reasonLabel = 'Absence chauffeur';
        break;
      case 'NETWORK':
        reasonLabel = 'Incident réseau';
        break;
      case 'INTOUCH_DEPOSIT_NOT_CONFIGURED':
        reasonLabel = 'Dépôt en attente';
        break;
      default:
        reasonLabel = 'Course annulée';
    }

    // Subtitle includes date, reason, and Orange provider reference if present
    String subtitle;
    if (providerRef != null && providerRef.isNotEmpty) {
      subtitle = dateStr.isNotEmpty
          ? '$dateStr · $reasonLabel · Réf. $providerRef'
          : '$reasonLabel · Réf. $providerRef';
    } else {
      subtitle = dateStr.isNotEmpty ? '$dateStr · $reasonLabel' : reasonLabel;
    }

    String statusText;
    switch (rawStatus) {
      case 'SUCCESS':
        statusText = 'Remboursée';
        break;
      case 'FAILED':
        statusText = 'Échouée';
        break;
      case 'PENDING':
      case 'PROCESSING':
        statusText = 'En cours';
        break;
      default:
        statusText = rawStatus;
    }

    final extractedStops = ActiveRideNavigationHelper.extractStopsFromRideJson(json);
    final refundStops = extractedStops.isNotEmpty
        ? extractedStops
        : (associatedRide?.stops ?? const <PlaceSearchResult>[]);

    return ActivityRefundItem(
      id: id,
      title: title,
      subtitle: subtitle,
      amount: amount,
      amountText: '+${ActivityRideItem.formatPrice(amount)}',
      status: statusText,
      isPending: isPending,
      associatedRide: associatedRide,
      rideId: rideId,
      rideRef: rideRef,
      providerRef: providerRef,
      paymentMethod: paymentMethod,
      reason: reason,
      createdAt: created,
      paidAt: paid,
      isDelivery: isDelivery,
      stops: refundStops,
    );
  }

  @override
  List<Object?> get props => [
        id,
        title,
        subtitle,
        amountText,
        status,
        isPending,
        associatedRide,
        rideId,
        rideRef,
        providerRef,
        paymentMethod,
        amount,
        reason,
        createdAt,
        paidAt,
        isDelivery,
        stops,
      ];
}

/// Summary metrics model for the Activity page.
class ActivitySummary extends Equatable {
  final int paidRidesCount;
  final String totalSpentFormatted;
  final String totalRefundedFormatted;
  final String refundPaymentAccount;

  const ActivitySummary({
    required this.paidRidesCount,
    required this.totalSpentFormatted,
    required this.totalRefundedFormatted,
    required this.refundPaymentAccount,
  });

  @override
  List<Object?> get props => [
        paidRidesCount,
        totalSpentFormatted,
        totalRefundedFormatted,
        refundPaymentAccount,
      ];
}

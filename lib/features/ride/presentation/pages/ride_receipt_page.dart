import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/navigation/slide_page_route.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/activity/data/models/activity_item_model.dart';
import 'package:seddo/features/activity/presentation/utils/ride_status_style_helper.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_eta_calculator.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/utils/active_ride_navigation_helper.dart';
import 'package:seddo/features/home/presentation/pages/place_search_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_help_page.dart';
import 'package:seddo/services/map_style_service.dart';
import 'package:seddo/services/places_service.dart';
import 'package:seddo/services/receipt_pdf_service.dart';
import 'package:seddo/services/route_service.dart';
import 'package:seddo/features/home/presentation/widgets/map_marker_helper.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Écran affichant le reçu détaillé et l'itinéraire de la course :
/// - Top: Interactive & zoomable Google Map showing the traced route between departure & arrival
/// - Floating circular back button on top-left
/// - Draggable overlay bottom modal sheet:
///   - Date & time with green "✔ Payé" badge
///   - Price ("3 500 F") and ride type ("Seddo Eco · prix fixe")
///   - Route card with departure pin and arrival pin with DIFFERENT colors as requested
///   - Dotted intermediate line with distance & duration ("7,8 km · 22 min")
///   - Driver details (initials avatar, name, rating, license plate badge)
///   - Payment row (Orange Money badge and masked phone)
///   - Orange reference row with working copy-to-clipboard button
///   - "Reçu PDF" button with real working download/share feedback
///   - "Aide" button navigating to the RideHelpPage
///   - "Recommander ce trajet" button navigating to PlaceSearchPage with fields pre-filled
class RideReceiptPage extends StatefulWidget {
  final PlaceSearchResult? departure;
  final PlaceSearchResult? destination;
  final List<PlaceSearchResult> stops;
  final DriverModel? driver;
  final RideOptionModel? rideOption;
  final String departureTime;
  final String arrivalTime;
  final String durationText;
  final String distanceText;
  final String dateText;
  final String paymentPhone;
  final String? paymentMethod;
  final String orangeRef;
  final String? priceText;
  final String statusText;
  final bool isRefunded;
  final String? rideId;
  final RideService? rideService;
  final List<LatLng>? polylinePoints;
  final List<TrafficSegmentModel>? trafficSegments;
  final String? startCode;

  const RideReceiptPage({
    super.key,
    this.departure,
    this.destination,
    this.stops = const [],
    this.driver,
    this.rideOption,
    this.priceText,
    this.statusText = 'Payé',
    this.isRefunded = false,
    this.departureTime = '',
    this.arrivalTime = '',
    this.durationText = '',
    this.distanceText = '',
    this.dateText = '',
    this.paymentPhone = '',
    this.paymentMethod,
    this.orangeRef = '',
    this.rideId,
    this.rideService,
    this.polylinePoints,
    this.trafficSegments,
    this.startCode,
  });

  @override
  State<RideReceiptPage> createState() => _RideReceiptPageState();
}

class _RideReceiptPageState extends State<RideReceiptPage> {
  late final RideService _rideService;
  GoogleMapController? _mapController;
  List<LatLng> _polylinePoints = [];
  List<TrafficSegmentModel> _trafficSegments = [];
  BitmapDescriptor? _departurePinMarker;
  BitmapDescriptor? _destinationPinMarker;
  final Map<int, BitmapDescriptor> _stopMarkerIcons = {};

  PlaceSearchResult? _departure;
  PlaceSearchResult? _destination;
  List<PlaceSearchResult> _stops = [];
  DriverModel? _driver;
  String? _priceText;
  String _statusText = 'Payé';
  bool _isRefunded = false;
  String _departureTime = '';
  String _arrivalTime = '';
  String _durationText = '';
  String _distanceText = '';
  String _dateText = '';
  String _paymentPhone = '';
  String _paymentMethod = '';
  String _orangeRef = '';
  String _category = 'ECO';
  String? _startCode;
  Map<String, dynamic>? _backendRideData;
  bool _isDownloadingPdf = false;
  bool _resolvedMissingPickupAddress = false;

  Future<void> _resolveRealPickupAddressIfMissing(double lat, double lng) async {
    if (_resolvedMissingPickupAddress) return;
    _resolvedMissingPickupAddress = true;
    try {
      final resolved = await PlacesService().reverseGeocode(lat, lng);
      final title = resolved.mainText.trim();
      final full = resolved.fullAddress.trim();
      if (!mounted) return;
      if (title.isNotEmpty &&
          title.toLowerCase() != 'position actuelle' &&
          title.toLowerCase() != 'dakar') {
        setState(() {
          _departure = PlaceSearchResult(
            id: _departure?.id ?? 'pickup_resolved',
            mainText: title,
            secondaryText: resolved.secondaryText,
            fullAddress: full.isNotEmpty ? full : title,
            latitude: lat,
            longitude: lng,
          );
        });
      }
    } catch (_) {}
  }

  static const LatLng _defaultDepartureCoords = LatLng(14.7167, -17.4677); // Sacré-Cœur 3
  static const LatLng _defaultDestinationCoords = LatLng(14.7431, -17.5186); // Almadies

  @override
  void initState() {
    super.initState();
    _rideService = widget.rideService ?? RideService();
    _departure = widget.departure;
    _destination = widget.destination;
    _stops = List<PlaceSearchResult>.from(widget.stops);
    _driver = widget.driver;
    if (widget.driver != null &&
        (widget.driver!.name == 'Chauffeur Seddo' ||
            widget.statusText == 'Sans chauffeur')) {
      _driver = null;
    }
    _priceText = widget.priceText;
    _statusText = widget.statusText;
    _isRefunded = widget.isRefunded;
    _departureTime = widget.departureTime;
    _arrivalTime = widget.arrivalTime;
    _durationText = widget.durationText;
    _distanceText = widget.distanceText;
    _dateText = widget.dateText;
    _paymentPhone = widget.paymentPhone;
    if (widget.paymentMethod != null && widget.paymentMethod!.isNotEmpty) {
      _paymentMethod = widget.paymentMethod!.toUpperCase();
    }
    _orangeRef = widget.orangeRef;
    _startCode = widget.startCode;
    if (widget.polylinePoints != null && widget.polylinePoints!.isNotEmpty) {
      _polylinePoints = List.from(widget.polylinePoints!);
    }
    if (widget.trafficSegments != null && widget.trafficSegments!.isNotEmpty) {
      _trafficSegments = List.from(widget.trafficSegments!);
    }
    if (widget.rideOption != null) {
      if (widget.rideOption!.type == RideType.confort ||
          widget.rideOption!.title.toLowerCase().contains('confort')) {
        _category = 'CONFORT';
      }
    }
    // Application instantanée des données en cache pour fluidité maximale sans délai
    final hasCachedFullDetails = widget.rideId != null &&
        widget.rideId!.isNotEmpty &&
        RideService.hasFullCachedRideDetails(widget.rideId!);
    if (widget.rideId != null && widget.rideId!.isNotEmpty) {
      final cached = RideService.getCachedRideDetails(widget.rideId!);
      if (cached != null) {
        _applyBackendRideDetails(cached, isSync: true);
      }
    }
    if (_polylinePoints.isEmpty &&
        !hasCachedFullDetails &&
        (widget.rideId == null || widget.rideId!.isEmpty) &&
        _departure != null &&
        _destination != null) {
      _polylinePoints = [
        LatLng(_departure!.latitude, _departure!.longitude),
        LatLng(_destination!.latitude, _destination!.longitude),
      ];
    }
    _loadCustomMarkers();
    if (!hasCachedFullDetails) {
      _loadRoute();
    } else if (_polylinePoints.length <= 2) {
      _loadFallbackRoute();
    }
  }

  Future<void> _loadCustomMarkers() async {
    final pickup = await MapMarkerHelper.getDeparturePinMarker();
    final dest = await MapMarkerHelper.getDestinationPinMarker();
    final stopIcons = <int, BitmapDescriptor>{};
    for (int i = 1; i <= AppConstants.maxRideStops; i++) {
      stopIcons[i] = await MapMarkerHelper.getNumberedStopMarker(i);
    }
    if (mounted) {
      setState(() {
        _departurePinMarker = pickup;
        _destinationPinMarker = dest;
        _stopMarkerIcons
          ..clear()
          ..addAll(stopIcons);
      });
    }
  }

  Future<void> _loadRoute() async {
    // 1. Connect to GET /v1/rides/{id} if rideId is provided
    if (widget.rideId != null && widget.rideId!.isNotEmpty) {
      try {
        final data = await _rideService.getRideDetails(widget.rideId!);
        if (data != null && mounted) {
          _applyBackendRideDetails(data);
          // Si le backend n'a pas fourni de tracé complet (<= 2 points = vol d'oiseau),
          // calculer immédiatement l'itinéraire routier réel suivant les rues de Dakar
          if (_polylinePoints.length <= 2) {
            await _loadFallbackRoute();
          }
          return;
        }
      } catch (e) {
        debugPrint('[RideReceiptPage] ⚠️ Erreur getRideDetails(${widget.rideId}): $e');
      }
    }

    // 2. Fallback to route calculation
    await _loadFallbackRoute();
  }

  Future<void> _loadFallbackRoute() async {
    final origin = LatLng(
      _departure?.latitude ?? _defaultDepartureCoords.latitude,
      _departure?.longitude ?? _defaultDepartureCoords.longitude,
    );
    final destination = LatLng(
      _destination?.latitude ?? _defaultDestinationCoords.latitude,
      _destination?.longitude ?? _defaultDestinationCoords.longitude,
    );

    try {
      final waypoints = <LatLng>[
        origin,
        for (final stop in _stops)
          if (stop.latitude != 0.0 || stop.longitude != 0.0)
            LatLng(stop.latitude, stop.longitude),
        destination,
      ];
      if (waypoints.length > 2) {
        final routeSvc = RouteService();
        final legFutures = <Future<RouteDetails>>[
          for (int i = 0; i < waypoints.length - 1; i++)
            routeSvc.getRoute(
              origin: waypoints[i],
              destination: waypoints[i + 1],
            ),
        ];
        final legs = await Future.wait(legFutures);
        final combined = <LatLng>[];
        for (final leg in legs) {
          for (int i = 0; i < leg.polylinePoints.length; i++) {
            if (i == 0 && combined.isNotEmpty) continue;
            combined.add(leg.polylinePoints[i]);
          }
        }
        if (mounted && combined.length > 2) {
          setState(() {
            _polylinePoints = combined;
          });
          _fitBounds();
        }
        return;
      }

      final routeDetails = await RouteService().getRoute(
        origin: origin,
        destination: destination,
      );
      if (mounted && routeDetails.polylinePoints.length > 2) {
        setState(() {
          _polylinePoints = routeDetails.polylinePoints;
        });
        _fitBounds();
      }
    } catch (_) {}
  }

  void _applyBackendRideDetails(Map<String, dynamic> data, {bool isSync = false}) {
    _backendRideData = data;
    // Pickup & Dropoff coordinates and addresses
    final pickupMap = data['pickup'] is Map ? data['pickup'] as Map : null;
    final dropoffMap = data['dropoff'] is Map ? data['dropoff'] as Map : null;

    final pickupLat = (pickupMap?['lat'] as num?)?.toDouble() ??
        (data['pickupLat'] as num?)?.toDouble() ??
        widget.departure?.latitude ??
        _defaultDepartureCoords.latitude;
    final pickupLng = (pickupMap?['lng'] as num?)?.toDouble() ??
        (data['pickupLng'] as num?)?.toDouble() ??
        widget.departure?.longitude ??
        _defaultDepartureCoords.longitude;
    final rawBackendPickupAddr =
        (pickupMap?['address'] ?? data['pickupAddress'])?.toString().trim() ?? '';
    final pickupAddr = rawBackendPickupAddr.isNotEmpty
        ? rawBackendPickupAddr
        : (widget.departure?.fullAddress.trim().isNotEmpty == true
            ? widget.departure!.fullAddress.trim()
            : 'Dakar, Sénégal');

    // Si le backend n'a pas stocké d'adresse de départ (ex: livraison avec pickup.address == null),
    // on résout silencieusement la vraie adresse à partir des coordonnées GPS réelles.
    final hasBackendPickupCoords =
        (pickupMap?['lat'] is num && pickupMap?['lng'] is num) ||
            (data['pickupLat'] is num && data['pickupLng'] is num);
    if (rawBackendPickupAddr.isEmpty && hasBackendPickupCoords) {
      unawaited(_resolveRealPickupAddressIfMissing(pickupLat, pickupLng));
    }

    final dropoffLat = (dropoffMap?['lat'] as num?)?.toDouble() ??
        (data['dropoffLat'] as num?)?.toDouble() ??
        widget.destination?.latitude ??
        _defaultDestinationCoords.latitude;
    final dropoffLng = (dropoffMap?['lng'] as num?)?.toDouble() ??
        (data['dropoffLng'] as num?)?.toDouble() ??
        widget.destination?.longitude ??
        _defaultDestinationCoords.longitude;
    final dropoffAddr = (dropoffMap?['address'] ??
            data['dropoffAddress'] ??
            widget.destination?.fullAddress ??
            'Almadies')
        .toString();

    _departure = PlaceSearchResult(
      id: 'pickup_${data['id']}',
      mainText: pickupAddr.split(',').first.trim(),
      secondaryText: pickupAddr,
      fullAddress: pickupAddr,
      latitude: pickupLat,
      longitude: pickupLng,
    );

    _destination = PlaceSearchResult(
      id: 'dropoff_${data['id']}',
      mainText: dropoffAddr.split(',').first.trim(),
      secondaryText: dropoffAddr,
      fullAddress: dropoffAddr,
      latitude: dropoffLat,
      longitude: dropoffLng,
    );

    final extractedStops = ActiveRideNavigationHelper.extractStopsFromRideJson(data);
    if (extractedStops.isNotEmpty) {
      _stops = extractedStops;
    }

    // Polyline & Traffic condition segments (plannedTraffic or route.traffic)
    final polyStr = data['plannedPolyline'] as String? ??
        (data['route'] is Map ? (data['route']['polyline'] as String?) : null);
    if (polyStr != null && polyStr.isNotEmpty) {
      _polylinePoints = RouteService.decodePolyline(polyStr);
    } else {
      _polylinePoints = [
        LatLng(pickupLat, pickupLng),
        LatLng(dropoffLat, dropoffLng),
      ];
    }

    final trafficList = data['plannedTraffic'] as List? ??
        (data['route'] is Map ? (data['route']['traffic'] as List?) : null);
    if (trafficList != null && trafficList.isNotEmpty) {
      _trafficSegments = trafficList
          .map((t) => TrafficSegmentModel.fromJson(
              Map<String, dynamic>.from(t as Map)))
          .toList();
    } else {
      _trafficSegments = [];
    }

    // Driver information
    final rawStatus = (data['status'] ?? '').toString().toUpperCase();
    final driverMap = data['driver'] is Map ? data['driver'] as Map : null;
    if ((driverMap != null || data['vehicle'] != null) && rawStatus != 'NO_DRIVER') {
      try {
        final parsed = DriverModel.fromRideJson(
          data,
          fallbackCarColor: widget.driver?.carColor,
          fallbackName: widget.driver?.name,
          fallbackPhotoUrl: widget.driver?.photoUrl,
          fallbackRating: 0.0,
        );
        if (parsed.name.isNotEmpty && parsed.name != 'Chauffeur Seddo') {
          _driver = parsed;
        } else if (widget.driver != null &&
            widget.driver!.name.isNotEmpty &&
            widget.driver!.name != 'Chauffeur Seddo') {
          _driver = widget.driver;
        } else {
          _driver = null;
        }
      } catch (_) {
        if (widget.driver != null) {
          _driver = widget.driver;
        }
      }
    } else if (widget.driver != null &&
        widget.driver!.name.isNotEmpty &&
        widget.driver!.name != 'Chauffeur Seddo' &&
        rawStatus != 'NO_DRIVER') {
      _driver = widget.driver;
    } else {
      _driver = null;
    }

    // Price, Status, Ref & Code de départ
    if (data['price'] != null) {
      final p = (data['price'] as num).toInt();
      _priceText = ActivityRideItem.formatPrice(p);
    }
    _isRefunded = data['refund'] != null && data['refund'] != false;

    if (rawStatus.contains('CANCEL')) {
      _statusText = 'Annulée';
    } else if (rawStatus == 'NO_DRIVER') {
      _statusText = 'Sans chauffeur';
    } else if (rawStatus == 'PAYMENT_FAILED') {
      _statusText = 'Échec';
    } else if (rawStatus == 'COMPLETED') {
      _statusText = 'Terminée';
    } else if (rawStatus == 'IN_PROGRESS' || rawStatus == 'TRIP') {
      _statusText = 'En cours';
    } else if (rawStatus == 'PENDING') {
      _statusText = 'En attente';
    } else if (_isRefunded) {
      _statusText = 'Remboursée';
    } else {
      _statusText = 'Terminée';
    }

    if (data['category'] != null) {
      _category = data['category'].toString().toUpperCase();
    }

    if (data['ref'] != null) {
      _orangeRef = data['ref'].toString();
    }
    if (data['startCode'] != null) {
      _startCode = data['startCode'].toString();
    }

    // Distance & Duration
    final distM = (data['distanceM'] as num?)?.toInt();
    if (distM != null) {
      _distanceText = distM >= 1000
          ? '${(distM / 1000.0).toStringAsFixed(1).replaceAll('.', ',')} km'
          : '$distM m';
    }
    final durS = (data['durationS'] as num?)?.toInt();
    if (durS != null && durS > 0) {
      _durationText = '${(durS / 60).round()} min';
    }

    // Date & Time
    if (data['createdAt'] != null) {
      final created = DateTime.tryParse(data['createdAt'].toString());
      if (created != null) {
        final local = created.toLocal();
        _departureTime =
            '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
        final durationMinutes = (durS != null && durS > 0) ? (durS / 60).round() : 15;
        final arrival = local.add(Duration(minutes: durationMinutes));
        _arrivalTime =
            '${arrival.hour.toString().padLeft(2, '0')}:${arrival.minute.toString().padLeft(2, '0')}';

        final now = DateTime.now();
        final diffDays = DateTime(now.year, now.month, now.day)
            .difference(DateTime(local.year, local.month, local.day))
            .inDays;
        if (diffDays == 0) {
          _dateText = 'Aujourd\'hui';
        } else if (diffDays == 1) {
          _dateText = 'Hier';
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
          _dateText = '$dayName ${local.day} $monthName';
        }
      }
    }

    // Payment details
    final pMap = data['payment'] is Map ? data['payment'] as Map : null;
    final rawMethod = pMap?['method'] ??
        pMap?['paymentMethod'] ??
        data['paymentMethod'] ??
        data['payment_method'] ??
        data['method'];
    if (rawMethod != null && rawMethod.toString().isNotEmpty) {
      _paymentMethod = rawMethod.toString().toUpperCase();
    }
    if (pMap != null && pMap['phone'] != null) {
      _paymentPhone = pMap['phone'].toString();
    }

    if (!isSync && mounted) {
      setState(() {});
    }
    _fitBounds();
    if (_polylinePoints.length <= 2) {
      unawaited(_loadFallbackRoute());
    }
  }

  void _fitBounds() {
    if (_mapController == null) return;
    final allPoints = <LatLng>[
      ..._polylinePoints,
      if (_departure != null) LatLng(_departure!.latitude, _departure!.longitude),
      for (final stop in _stops)
        if (stop.latitude != 0.0 || stop.longitude != 0.0)
          LatLng(stop.latitude, stop.longitude),
      if (_destination != null)
        LatLng(_destination!.latitude, _destination!.longitude),
    ];
    if (allPoints.isEmpty) return;

    double minLat = allPoints.first.latitude;
    double maxLat = allPoints.first.latitude;
    double minLng = allPoints.first.longitude;
    double maxLng = allPoints.first.longitude;

    for (final point in allPoints) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        60,
      ),
    );
  }

  Set<Polyline> _buildPolylines() {
    if (_polylinePoints.isEmpty) return {};

    // If traffic conditions are provided, render colored route segments
    // (NORMAL: trafficNormal, SLOW: trafficSlow, TRAFFIC_JAM: trafficJam)
    if (_trafficSegments.isNotEmpty) {
      return RideEtaCalculator.buildTrafficPolylines(
        baseId: 'receipt_route',
        points: _polylinePoints,
        traffic: _trafficSegments,
        width: AppConstants.mapPolylineWidth.toInt(),
      );
    }

    return {
      Polyline(
        polylineId: const PolylineId('receipt_route'),
        points: _polylinePoints,
        color: AppColors.trafficNormal,
        width: AppConstants.mapPolylineWidth.toInt(),
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
    };
  }

  Set<Marker> _buildMarkers() {
    final origin = LatLng(
      _departure?.latitude ?? _defaultDepartureCoords.latitude,
      _departure?.longitude ?? _defaultDepartureCoords.longitude,
    );
    final destination = LatLng(
      _destination?.latitude ?? _defaultDestinationCoords.latitude,
      _destination?.longitude ?? _defaultDestinationCoords.longitude,
    );

    return {
      Marker(
        markerId: const MarkerId('receipt_departure'),
        position: origin,
        icon: _departurePinMarker ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        anchor: const Offset(0.5, 1.0),
        infoWindow: InfoWindow(
          title: _departure?.mainText ?? 'Sacré-Cœur 3',
        ),
      ),
      for (int i = 0; i < _stops.length; i++)
        if (_stops[i].latitude != 0.0 || _stops[i].longitude != 0.0)
          Marker(
            markerId: MarkerId('receipt_stop_${i + 1}'),
            position: LatLng(_stops[i].latitude, _stops[i].longitude),
            icon: _stopMarkerIcons[i + 1] ?? BitmapDescriptor.defaultMarker,
            anchor: const Offset(0.5, 0.5),
            zIndexInt: 12,
            infoWindow: InfoWindow(
              title: 'Arrêt ${i + 1}',
              snippet: _stops[i].mainText.isNotEmpty
                  ? _stops[i].mainText
                  : _stops[i].fullAddress,
            ),
          ),
      Marker(
        markerId: const MarkerId('receipt_destination'),
        position: destination,
        icon: _destinationPinMarker ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        anchor: const Offset(0.5, 1.0),
        infoWindow: InfoWindow(
          title: _destination?.mainText ?? 'Almadies',
        ),
      ),
    };
  }

  Future<void> _copyOrangeReference() async {
    await Clipboard.setData(ClipboardData(text: _orangeRef));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Référence copiée dans le presse-papier : $_orangeRef',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w600,
              color: AppColors.white,
            ),
          ),
          backgroundColor: AppColors.slateDark,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
          ),
        ),
      );
    }
  }

  String _resolvePaymentLabel() {
    switch (_resolvePaymentCode()) {
      case 'WAVE':
        return 'Wave';
      case 'ORANGE_MONEY':
        return 'Orange Money';
      case 'CASH':
      default:
        return 'Espèces';
    }
  }

  String _resolveRideTypeLabel() {
    final backendCategoryName =
        _backendRideData?['categoryName']?.toString().trim() ?? '';
    if (backendCategoryName.isNotEmpty) return backendCategoryName;
    if (widget.rideOption?.title.trim().isNotEmpty == true) {
      return widget.rideOption!.title.trim();
    }
    final cat = _category.toUpperCase();
    if (cat == 'CONFORT') return 'Seddo Confort';
    if (cat == 'EXPRESS_CAR') return 'Express Voiture';
    if (cat == 'EXPRESS') return 'Express Moto';
    return 'Seddo Éco';
  }

  Future<void> _downloadOrSharePdf() async {
    if (_isDownloadingPdf) return;
    setState(() => _isDownloadingPdf = true);

    try {
      final departureName =
          _departure?.mainText ?? widget.departure?.mainText ?? '';
      final arrivalName =
          _destination?.mainText ?? widget.destination?.mainText ?? '';
      final price = _priceText ??
          widget.priceText ??
          widget.rideOption?.formattedPrice ??
          '3 500 F';
      final hasDriver = _driver != null &&
          _driver!.name.isNotEmpty &&
          _driver!.name != 'Chauffeur Seddo' &&
          _statusText != 'Sans chauffeur' &&
          _statusText != 'Sans coursier';
      final driverName = hasDriver ? _driver!.name : '-';
      final carColor = hasDriver ? _driver!.carColor.trim() : '';
      final rawCarModel = hasDriver ? _driver!.carModel.trim() : '-';
      final carModel = carColor.isNotEmpty &&
              !rawCarModel.toLowerCase().contains(carColor.toLowerCase())
          ? '$rawCarModel $carColor'
          : rawCarModel;
      final plate =
          hasDriver ? _driver!.licensePlate.trim().replaceAll('-', ' ') : '-';
      final ratingVal = hasDriver ? _driver!.rating.clamp(0.0, 5.0) : 0.0;
      final rating = hasDriver
          ? ((ratingVal * 10 == (ratingVal * 10).roundToDouble())
              ? ratingVal.toStringAsFixed(1)
              : ratingVal.toStringAsFixed(2))
          : '-';
      final rideType = _resolveRideTypeLabel();
      final effectiveRef = _orangeRef.trim().isNotEmpty
          ? _orangeRef.trim()
          : (widget.orangeRef.trim().isNotEmpty
              ? widget.orangeRef.trim()
              : (widget.rideId ?? 'SEDDO'));

      final effectiveRideId = (widget.rideId?.trim().isNotEmpty == true)
          ? widget.rideId!.trim()
          : (_backendRideData?['id']?.toString().trim() ?? '');
      ReceiptSaveResult? saveResult;

      if (effectiveRideId.isNotEmpty) {
        final pdfBytes = await _rideService.downloadReceiptPdf(effectiveRideId);
        if (pdfBytes != null && pdfBytes.isNotEmpty) {
          saveResult = await ReceiptPdfService.saveBytesToDevice(
            bytes: pdfBytes,
            fileName: 'Recu_Seddo_$effectiveRideId.pdf',
          );
        } else {
          final linkData = await _rideService.getReceiptLink(effectiveRideId);
          if (linkData != null) {
            final token = linkData['token']?.toString();
            if (token != null && token.isNotEmpty) {
              final tokenBytes =
                  await _rideService.downloadReceiptByToken(token);
              if (tokenBytes != null && tokenBytes.isNotEmpty) {
                saveResult = await ReceiptPdfService.saveBytesToDevice(
                  bytes: tokenBytes,
                  fileName: 'Recu_Seddo_$token.pdf',
                );
              }
            }

            final url = linkData['url']?.toString();
            if ((saveResult == null || !saveResult.success) &&
                url != null &&
                url.isNotEmpty) {
              final uri = Uri.tryParse(url);
              if (uri != null && await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            }
          }
        }
      }

      if (saveResult == null || !saveResult.success) {
        saveResult = await ReceiptPdfService.saveReceiptToDevice(
          departureName: departureName,
          arrivalName: arrivalName,
          stopNames: _stops
              .map((s) => s.mainText.isNotEmpty ? s.mainText : s.fullAddress)
              .toList(),
          departureTime: _departureTime,
          arrivalTime: _arrivalTime,
          distanceText: _distanceText,
          durationText: _durationText,
          dateText: _dateText,
          priceText: price,
          rideType: rideType,
          driverName: driverName,
          driverCar: carModel,
          driverPlate: plate,
          driverRating: rating,
          paymentPhone: _paymentPhone,
          orangeRef: effectiveRef,
          paymentMethodLabel: _resolvePaymentLabel(),
        );
      }

      if (!mounted) return;

      if (saveResult.success) {
        final savedPath = saveResult.primaryPath;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Reçu PDF téléchargé avec succès dans vos Documents (${saveResult.fileName})',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: AppColors.white,
              ),
            ),
            backgroundColor: AppColors.slateDark,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
            ),
            action: savedPath.isNotEmpty
                ? SnackBarAction(
                    label: 'Partager',
                    textColor: AppColors.orangeAccent,
                    onPressed: () {
                      try {
                        SharePlus.instance.share(
                          ShareParams(
                            files: [XFile(savedPath)],
                            subject: 'Reçu Seddo - $effectiveRef',
                          ),
                        );
                      } catch (_) {}
                    },
                  )
                : null,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saveResult.errorMessage != null && saveResult.errorMessage!.trim().isNotEmpty
                  ? ApiErrorLocalizer.localizeMessage(
                      saveResult.errorMessage!,
                      fallbackFr: 'Erreur lors du téléchargement du reçu.',
                      fallbackEn: 'Error downloading receipt.',
                    )
                  : ApiErrorLocalizer.localize(
                      fallbackFr: 'Erreur lors du téléchargement du reçu.',
                      fallbackEn: 'Error downloading receipt.',
                    ),
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: AppColors.white,
              ),
            ),
            backgroundColor: AppColors.alert,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isDownloadingPdf = false);
      }
    }
  }

  void _openHelpPage() {
    final effectiveRideId = _backendRideData?['id']?.toString() ??
        widget.rideId ??
        RideService.lastCreatedRideId;
    final effectiveRideRef =
        _backendRideData?['ref']?.toString() ?? _orangeRef;
    final effectiveTime = _arrivalTime.isNotEmpty ? _arrivalTime : _departureTime;
    Navigator.of(context).push(
      SlideRightToLeftRoute(
        page: RideHelpPage(
          rideId: effectiveRideId,
          rideRef: effectiveRideRef,
          destination: widget.destination ??
              const PlaceSearchResult(
                id: 'almadies',
                mainText: 'Almadies',
                secondaryText: 'Dakar',
                fullAddress: 'Almadies, Dakar',
                latitude: 14.7431,
                longitude: -17.5186,
              ),
          priceText:
              widget.priceText ?? widget.rideOption?.formattedPrice ?? '3 500 F',
          dateText: widget.dateText,
          timeText: effectiveTime,
        ),
      ),
    );
  }

  void _reorderTrip() {
    final departureName = widget.departure?.mainText ?? 'Sacré-Cœur 3';
    final arrivalName = widget.destination?.mainText ?? 'Almadies';

    Navigator.of(context).pushAndRemoveUntil(
      SlideRightToLeftRoute(
        page: PlaceSearchPage(
          initialPickup: departureName,
          initialDestination: arrivalName,
        ),
      ),
      (route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    final departureCoord = LatLng(
      widget.departure?.latitude ?? _defaultDepartureCoords.latitude,
      widget.departure?.longitude ?? _defaultDepartureCoords.longitude,
    );

    return Scaffold(
      backgroundColor: AppColors.white,
      body: Stack(
        children: [
          // 1. Zoomable & Interactive Map in Background (clipped at bottom to remove Google logo)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: AppConstants.mapLogoClipOffset,
            child: GoogleMap(
              style: MapStyleService.style,
              initialCameraPosition: CameraPosition(
                target: departureCoord,
                zoom: 14.0,
              ),
              onMapCreated: (controller) {
                _mapController = controller;
                MapStyleService.applyStyle(controller);
                _fitBounds();
              },
              polylines: _buildPolylines(),
              markers: _buildMarkers(),
              zoomGesturesEnabled: true,
              scrollGesturesEnabled: true,
              rotateGesturesEnabled: true,
              tiltGesturesEnabled: true,
              buildingsEnabled: false,
              zoomControlsEnabled: false,
              myLocationButtonEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
            ),
          ),

          // 2. Floating Circular Back Button
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(
                left: AppConstants.spacingMd,
                top: AppConstants.spacingSm,
              ),
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: AppConstants.circularButtonSize,
                  height: AppConstants.circularButtonSize,
                  decoration: BoxDecoration(
                    color: AppColors.white,
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(
                        color: AppColors.shadowSubtleBlack,
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    color: AppColors.slateDark,
                    size: AppConstants.iconSizeMd,
                  ),
                ),
              ),
            ),
          ),

          // 3. Draggable Overlay Bottom Modal Sheet
          DraggableScrollableSheet(
            initialChildSize: 0.68,
            minChildSize: 0.32,
            maxChildSize: 0.94,
            builder: (context, scrollController) {
              return Container(
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppConstants.radiusSheet),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadowCardBlack,
                      blurRadius: 16,
                      offset: Offset(0, -4),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppConstants.spacingMd,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppConstants.spacingUnit),

                      // Drag Handle
                      Center(
                        child: Container(
                          width: AppConstants.handleWidth,
                          height: AppConstants.handleHeight,
                          decoration: BoxDecoration(
                            color: AppColors.dragHandle,
                            borderRadius: BorderRadius.circular(
                              AppConstants.radiusPill,
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: AppConstants.spacingMd),

                      // Date & Time + Status Pill Row
                      _buildHeaderRow(),

                      const SizedBox(height: AppConstants.spacingSm),

                      // Amount & Ride Category Subtitle
                      _buildAmountSection(),

                      const SizedBox(height: AppConstants.spacingUnitLg),

                      // Main Card: Route, Driver, Payment & Reference
                      _buildMainCard(),

                      const SizedBox(height: AppConstants.spacingUnitLg),

                      // Actions Row: "Reçu PDF" & "Aide"
                      _buildActionButtonsRow(),

                      const SizedBox(height: AppConstants.spacingUnitLg),

                      // Bottom Primary Button: "Recommander ce trajet"
                      _buildReorderButton(),

                      const SizedBox(height: AppConstants.spacingXl),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  String _resolvePaymentCode() {
    final method = (_paymentMethod.isNotEmpty
            ? _paymentMethod
            : (widget.paymentMethod ?? ''))
        .toUpperCase();
    if (method.contains('WAVE')) {
      return 'WAVE';
    } else if (method.contains('ORANGE') ||
        method.contains('OM') ||
        _orangeRef.startsWith('CI') ||
        widget.orangeRef.startsWith('CI')) {
      return 'ORANGE_MONEY';
    } else if (method.contains('CASH') ||
        method.contains('ESPECE') ||
        method.contains('ESPÈCE')) {
      return 'CASH';
    }
    if (_orangeRef.isNotEmpty) {
      return 'ORANGE_MONEY';
    }
    return 'CASH';
  }

  String _getPaymentAsset() {
    switch (_resolvePaymentCode()) {
      case 'WAVE':
        return AppConstants.assetWaveBrandLogo;
      case 'ORANGE_MONEY':
        return AppConstants.assetOrangeBrandLogo;
      case 'CASH':
      default:
        return AppConstants.assetCashLogo;
    }
  }

  Widget _buildHeaderRow() {
    final dateDisplay = _departureTime.isNotEmpty
        ? '$_dateText · $_departureTime'
        : _dateText;

    final statusStyle =
        RideStatusStyle.forStatus(_statusText, isRefunded: _isRefunded);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            dateDisplay,
            style: GoogleFonts.inter(
              fontSize: AppConstants.fontMd,
              fontWeight: FontWeight.w500,
              color: AppColors.textSecondary,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppConstants.spacingMd),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppConstants.spacingUnit,
            vertical: AppConstants.spacingXs,
          ),
          decoration: BoxDecoration(
            color: statusStyle.backgroundColor,
            borderRadius: BorderRadius.circular(AppConstants.radiusPill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                statusStyle.icon,
                size: AppConstants.iconSizeSm,
                color: statusStyle.textColor,
              ),
              const SizedBox(width: AppConstants.spacingXs),
              Text(
                _statusText,
                style: GoogleFonts.inter(
                  fontSize: AppConstants.fontSm,
                  fontWeight: FontWeight.w700,
                  color: statusStyle.textColor,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAmountSection() {
    final amountText =
        _priceText ?? widget.priceText ?? widget.rideOption?.formattedPrice ?? '3 500 F';
    final optionTitle = _resolveRideTypeLabel();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          amountText,
          style: GoogleFonts.inter(
            fontSize: AppConstants.fontHero,
            fontWeight: FontWeight.w900,
            color: AppColors.slateDark,
            letterSpacing: -1.0,
          ),
        ),
        const SizedBox(height: AppConstants.spacingXs),
        Text(
          '$optionTitle · prix fixe',
          style: GoogleFonts.inter(
            fontSize: AppConstants.fontBase,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildMainCard() {
    final departureName = _departure?.mainText ?? widget.departure?.mainText ?? '';
    final arrivalName = _destination?.mainText ?? widget.destination?.mainText ?? '';
    final hasDriver = _driver != null &&
        _driver!.name.isNotEmpty &&
        _driver!.name != 'Chauffeur Seddo' &&
        _statusText != 'Sans chauffeur' &&
        _statusText != 'Sans coursier';
    final driverName = hasDriver ? _driver!.name : '';
    final rawCarModel = hasDriver ? _driver!.carModel.trim() : '';
    final rawCarColor = hasDriver ? _driver!.carColor.trim() : '';
    final carModel = rawCarColor.isNotEmpty &&
            !rawCarModel.toLowerCase().contains(rawCarColor.toLowerCase())
        ? '$rawCarModel $rawCarColor'
        : rawCarModel;
    final plate = hasDriver ? _driver!.licensePlate.trim().replaceAll('-', ' ') : '';
    final ratingVal = hasDriver ? _driver!.rating.clamp(0.0, 5.0) : 0.0;
    final ratingDisplay = (ratingVal * 10 == (ratingVal * 10).roundToDouble())
        ? ratingVal.toStringAsFixed(1)
        : ratingVal.toStringAsFixed(2);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppConstants.radiusCard),
        border: Border.all(
          color: AppColors.grayBorderDivider,
          width: AppConstants.strokeWidthBorder,
        ),
      ),
      padding: const EdgeInsets.all(AppConstants.spacingMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Departure Point (Silhouette passager Icons.hail_rounded)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(
                Icons.hail_rounded,
                size: AppConstants.iconSizeMd,
                color: AppColors.textPrimary,
              ),
              const SizedBox(width: AppConstants.spacingUnit),
              Expanded(
                child: Text(
                  departureName,
                  style: GoogleFonts.inter(
                    fontSize: AppConstants.fontBase,
                    fontWeight: FontWeight.w700,
                    color: AppColors.slateDark,
                  ),
                ),
              ),
            ],
          ),

          // 2. Dotted vertical route connection & distance/time
          if (_stops.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 9, top: 4, bottom: 4),
              child: Row(
                children: [
                  Column(
                    children: List.generate(
                      3,
                      (index) => Container(
                        width: 2,
                        height: 4,
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.grayBorderMedium,
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppConstants.spacingUnitLg),
                  Text(
                    [
                      if (_distanceText.trim().isNotEmpty) _distanceText.trim(),
                      if (_durationText.trim().isNotEmpty) _durationText.trim(),
                    ].join(' · '),
                    style: GoogleFonts.inter(
                      fontSize: AppConstants.fontSm,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            // Connecteur vertical + stats entre Départ et Arrêt 1
            Padding(
              padding: const EdgeInsets.only(left: 9, top: 4, bottom: 4),
              child: Row(
                children: [
                  Column(
                    children: List.generate(
                      2,
                      (index) => Container(
                        width: 2,
                        height: 4,
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.grayBorderMedium,
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppConstants.spacingUnitLg),
                  Text(
                    [
                      if (_distanceText.trim().isNotEmpty) _distanceText.trim(),
                      if (_durationText.trim().isNotEmpty) _durationText.trim(),
                    ].join(' · '),
                    style: GoogleFonts.inter(
                      fontSize: AppConstants.fontSm,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            // Arrêts intermédiaires numérotés (1..3) entre Départ et Arrivée
            for (int i = 0; i < _stops.length; i++) ...[
              Row(
                key: Key('receipt_stop_$i'),
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: AppConstants.iconSizeMd,
                    height: AppConstants.iconSizeMd,
                    decoration: const BoxDecoration(
                      color: AppColors.slateCharcoal,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${i + 1}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: AppColors.white,
                        height: 1.0,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppConstants.spacingUnit),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Arrêt ${i + 1}',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Text(
                          _stops[i].mainText.isNotEmpty
                              ? _stops[i].mainText
                              : _stops[i].fullAddress,
                          style: GoogleFonts.inter(
                            fontSize: AppConstants.fontBase,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 9, top: 4, bottom: 4),
                child: Column(
                  children: List.generate(
                    2,
                    (index) => Container(
                      width: 2,
                      height: 4,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.grayBorderMedium,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],

          // 3. Arrival Point (Flag icon flag-svgrepo-com.svg - Orange Seddo)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SvgPicture.asset(
                AppConstants.assetFlagIcon,
                width: AppConstants.iconSizeMd,
                height: AppConstants.iconSizeMd,
                colorFilter: const ColorFilter.mode(
                  AppColors.primary,
                  BlendMode.srcIn,
                ),
              ),
              const SizedBox(width: AppConstants.spacingUnit),
              Expanded(
                child: Text(
                  arrivalName,
                  style: GoogleFonts.inter(
                    fontSize: AppConstants.fontBase,
                    fontWeight: FontWeight.w700,
                    color: AppColors.slateDark,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: AppConstants.spacingMd),

          // Horizontal Dashed Divider
          _buildDashedDivider(),

          const SizedBox(height: AppConstants.spacingMd),

          // 4. Driver Information Row (or No Driver assigned)
          if (hasDriver)
            Row(
              children: [
                DriverAvatarWidget(
                  photoUrl: _driver?.photoUrl,
                  rideId: widget.rideId,
                  name: driverName,
                  size: AppConstants.circularAvatarSize,
                  backgroundColor: AppColors.avatarBeige,
                  initialsColor: AppColors.slateDark,
                ),
                const SizedBox(width: AppConstants.spacingUnitLg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        driverName,
                        style: GoogleFonts.inter(
                          fontSize: AppConstants.fontBase,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppConstants.spacingXs),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              carModel,
                              style: GoogleFonts.inter(
                                fontSize: AppConstants.fontSm,
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            '·',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.star_rounded,
                            size: AppConstants.iconSizeSm,
                            color: AppColors.starGold,
                          ),
                          const SizedBox(width: 2),
                          Text(
                            ratingDisplay,
                            style: GoogleFonts.inter(
                              fontSize: AppConstants.fontSm,
                              fontWeight: FontWeight.w600,
                              color: AppColors.slateDark,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // License Plate Badge
                if (plate.isNotEmpty) ...[
                  const SizedBox(width: AppConstants.spacingUnitLg),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spacingUnit,
                      vertical: AppConstants.spacingS,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.licensePlateBg,
                      borderRadius:
                          BorderRadius.circular(AppConstants.radiusSm),
                    ),
                    child: Text(
                      plate,
                      style: GoogleFonts.inter(
                        fontSize: AppConstants.fontSm,
                        fontWeight: FontWeight.w800,
                        color: AppColors.white,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ],
            )
          else
            Row(
              children: [
                Container(
                  width: AppConstants.circularAvatarSize,
                  height: AppConstants.circularAvatarSize,
                  decoration: const BoxDecoration(
                    color: AppColors.grayBgLight,
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.person_off_outlined,
                      size: AppConstants.iconSizeMd,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppConstants.spacingUnitLg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Aucun chauffeur assigné',
                        style: GoogleFonts.inter(
                          fontSize: AppConstants.fontBase,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppConstants.spacingXs),
                      Text(
                        _statusText == 'Sans coursier'
                            ? 'Aucun coursier disponible lors de la commande'
                            : _statusText == 'Sans chauffeur'
                                ? 'Aucun chauffeur disponible lors de la commande'
                            : 'Course clôturée sans attribution de chauffeur',
                        style: GoogleFonts.inter(
                          fontSize: AppConstants.fontSm,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),

          // Optional: Start Code Row (Code de départ)
          if (_startCode != null && _startCode!.isNotEmpty) ...[
            const SizedBox(height: AppConstants.spacingMd),
            const Divider(
              height: 1,
              color: AppColors.grayBorderDivider,
            ),
            const SizedBox(height: AppConstants.spacingMd),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Code de départ',
                  style: GoogleFonts.inter(
                    fontSize: AppConstants.fontMd,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppConstants.spacingUnitLg,
                    vertical: AppConstants.spacingXxs,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.orangeLightBg,
                    borderRadius: BorderRadius.circular(AppConstants.radiusPill),
                    border: Border.all(
                      color: AppColors.peachBorder,
                      width: AppConstants.strokeWidthBorder,
                    ),
                  ),
                  child: Text(
                    _startCode!,
                    style: GoogleFonts.inter(
                      fontSize: AppConstants.fontBase,
                      fontWeight: FontWeight.w900,
                      color: AppColors.primary,
                      letterSpacing: 2.0,
                    ),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: AppConstants.spacingMd),
          const Divider(
            height: 1,
            color: AppColors.grayBorderDivider,
          ),
          const SizedBox(height: AppConstants.spacingMd),

          // 5. Payment Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Paiement',
                style: GoogleFonts.inter(
                  fontSize: AppConstants.fontMd,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary,
                ),
              ),
              Builder(
                builder: (context) {
                  final code = _resolvePaymentCode();
                  final isCash = code == 'CASH';
                  return Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.grayBgSubtle,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppColors.grayBorderDivider,
                        width: 0.8,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: Padding(
                        padding: isCash
                            ? const EdgeInsets.all(3.0)
                            : EdgeInsets.zero,
                        child: Image.asset(
                          _getPaymentAsset(),
                          width: 32,
                          height: 32,
                          fit: isCash ? BoxFit.contain : BoxFit.cover,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),

          if (_orangeRef.isNotEmpty) ...[
            const SizedBox(height: AppConstants.spacingMd),
            const Divider(
              height: 1,
              color: AppColors.grayBorderDivider,
            ),
            const SizedBox(height: AppConstants.spacingMd),

            // 6. Reference Row with Working Copy Button
            Row(
              children: [
                Text(
                  'Référence',
                  style: GoogleFonts.inter(
                    fontSize: AppConstants.fontMd,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: AppConstants.spacingSm),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: Text(
                          _orangeRef,
                          style: GoogleFonts.inter(
                            fontSize: AppConstants.fontMd,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppConstants.spacingSm),
                      GestureDetector(
                        onTap: _copyOrangeReference,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius:
                                BorderRadius.circular(AppConstants.radiusSm),
                            border: Border.all(
                              color: AppColors.grayBorderDivider,
                              width: AppConstants.strokeWidthBorder,
                            ),
                          ),
                          child: const Icon(
                            Icons.copy_rounded,
                            size: 15,
                            color: AppColors.slateDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDashedDivider() {
    return const SizedBox(
      height: 1.2,
      width: double.infinity,
      child: CustomPaint(
        painter: _DashedLinePainter(),
      ),
    );
  }

  Widget _buildActionButtonsRow() {
    return Row(
      children: [
        // "Reçu PDF" button
        Expanded(
          child: SizedBox(
            height: AppConstants.receiptActionBtnHeight,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.grayBgLight,
                foregroundColor: AppColors.slateDark,
                elevation: AppConstants.elevationNone,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingSm,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    AppConstants.radiusDefault,
                  ),
                ),
              ),
              onPressed: _isDownloadingPdf ? null : _downloadOrSharePdf,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isDownloadingPdf)
                    const SizedBox(
                      width: AppConstants.iconSizeMd,
                      height: AppConstants.iconSizeMd,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.slateDark,
                      ),
                    )
                  else
                    const Icon(
                      Icons.file_download_outlined,
                      size: AppConstants.iconSizeMd,
                      color: AppColors.slateDark,
                    ),
                  const SizedBox(width: AppConstants.spacingSm),
                  Flexible(
                    child: Text(
                      'Reçu PDF',
                      style: GoogleFonts.inter(
                        fontSize: AppConstants.fontBase,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slateDark,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: AppConstants.spacingUnitLg),
        // "Aide" button
        Expanded(
          child: SizedBox(
            height: AppConstants.receiptActionBtnHeight,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.grayBgLight,
                foregroundColor: AppColors.slateDark,
                elevation: AppConstants.elevationNone,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingSm,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    AppConstants.radiusDefault,
                  ),
                ),
              ),
              onPressed: _openHelpPage,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.help_outline_rounded,
                    size: AppConstants.iconSizeMd,
                    color: AppColors.slateDark,
                  ),
                  const SizedBox(width: AppConstants.spacingSm),
                  Text(
                    'Aide',
                    style: GoogleFonts.inter(
                      fontSize: AppConstants.fontBase,
                      fontWeight: FontWeight.w700,
                      color: AppColors.slateDark,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReorderButton() {
    return SizedBox(
      width: double.infinity,
      height: AppConstants.buttonHeight,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.white,
          elevation: AppConstants.elevationNone,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppConstants.radiusCard),
          ),
        ),
        onPressed: _reorderTrip,
        child: Text(
          'Recommander ce trajet',
          style: GoogleFonts.inter(
            fontSize: AppConstants.fontLg,
            fontWeight: FontWeight.w800,
            color: AppColors.white,
          ),
        ),
      ),
    );
  }
}

/// Custom painter for the horizontal dashed divider in the receipt details card
class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.grayBorderMedium
      ..strokeWidth = 1.2;

    const dashWidth = 5.0;
    const dashSpace = 4.0;
    double startX = 0;

    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, 0),
        Offset((startX + dashWidth).clamp(0, size.width), 0),
        paint,
      );
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}


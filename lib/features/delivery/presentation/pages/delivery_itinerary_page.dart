import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_bloc.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_destination_search_modal.dart';
import 'package:seddo/features/home/presentation/widgets/map_marker_helper.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_eta_calculator.dart';
import 'package:seddo/services/app_params_service.dart';
import 'package:seddo/services/map_style_service.dart';
import 'package:seddo/services/places_service.dart';
import 'package:seddo/services/route_service.dart';

/// Résultat retourné après modification de l'itinéraire (mono ou multi-arrêts)
class DeliveryItineraryResult {
  final String pickupAddress;
  final LatLng pickupLocation;
  final String destinationAddress;
  final LatLng destinationLocation;
  final List<DeliveryStopPoint> stops;

  const DeliveryItineraryResult({
    required this.pickupAddress,
    required this.pickupLocation,
    required this.destinationAddress,
    required this.destinationLocation,
    this.stops = const [],
  });
}

/// Page plein écran de l'Itinéraire de livraison (mono ou multi-arrêts jusqu'à 3 adresses) :
/// - Carte Google Map avec tracé vert (multi-étapes si > 1 adresse)
/// - Marqueur de départ : boîte colis noire
/// - Marqueurs numérotés 1, 2, 3 pour chaque destination/arrêt
/// - Modal inférieur « Itinéraire » : corbeille (supprimer), menu burger (modifier via recherche),
///   « + Ajouter un arrêt » (max 3 adresses) et bouton orange « Terminer »
class DeliveryItineraryPage extends StatefulWidget {
  final LatLng pickupLocation;
  final String pickupAddress;
  final LatLng destinationLocation;
  final String destinationAddress;
  final List<DeliveryStopPoint>? initialStops;
  final PlacesService? placesService;
  final List<LatLng>? backendPolylinePoints;
  final List<TrafficSegmentModel>? backendTraffic;
  final DeliveryBloc? deliveryBloc;

  const DeliveryItineraryPage({
    super.key,
    required this.pickupLocation,
    required this.pickupAddress,
    required this.destinationLocation,
    required this.destinationAddress,
    this.initialStops,
    this.placesService,
    this.backendPolylinePoints,
    this.backendTraffic,
    this.deliveryBloc,
  });

  static Future<DeliveryItineraryResult?> show(
    BuildContext context, {
    required LatLng pickupLocation,
    required String pickupAddress,
    required LatLng destinationLocation,
    required String destinationAddress,
    List<DeliveryStopPoint>? initialStops,
    PlacesService? placesService,
    List<LatLng>? backendPolylinePoints,
    List<TrafficSegmentModel>? backendTraffic,
    DeliveryBloc? deliveryBloc,
  }) {
    return Navigator.of(context).push<DeliveryItineraryResult>(
      MaterialPageRoute(
        builder: (ctx) => DeliveryItineraryPage(
          pickupLocation: pickupLocation,
          pickupAddress: pickupAddress,
          destinationLocation: destinationLocation,
          destinationAddress: destinationAddress,
          initialStops: initialStops,
          placesService: placesService,
          backendPolylinePoints: backendPolylinePoints,
          backendTraffic: backendTraffic,
          deliveryBloc: deliveryBloc,
        ),
      ),
    );
  }

  @override
  State<DeliveryItineraryPage> createState() => _DeliveryItineraryPageState();
}

class _DeliveryItineraryPageState extends State<DeliveryItineraryPage> {
  GoogleMapController? _mapController;
  late PlacesService _placesService;
  late final RouteService _routeService;

  late LatLng _pickupLocation;
  late String _pickupAddress;
  late List<DeliveryStopPoint> _stops;
  List<LatLng> _backendPolylinePoints = const [];
  List<TrafficSegmentModel> _backendTraffic = const [];

  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};

  BitmapDescriptor? _pickupMarkerIcon;
  BitmapDescriptor? _destinationFlagIcon;
  final Map<int, BitmapDescriptor> _stopMarkerIcons = {};
  int _routeSeq = 0;

  bool get _canAddMoreStops => _stops.length < AppConstants.maxDeliveryStops;

  @override
  void initState() {
    super.initState();
    AppParamsService().initParams();
    _placesService = widget.placesService ?? PlacesService();
    _routeService = RouteService();

    _pickupLocation = widget.pickupLocation;
    _pickupAddress = widget.pickupAddress;

    final seededStops = widget.initialStops;
    if (seededStops != null && seededStops.isNotEmpty) {
      _stops = List<DeliveryStopPoint>.from(
        seededStops.take(AppConstants.maxDeliveryStops),
      );
    } else {
      _stops = [
        DeliveryStopPoint(
          id: 'delivery_stop_0',
          address: widget.destinationAddress,
          location: widget.destinationLocation,
        ),
      ];
    }

    _backendPolylinePoints = widget.backendPolylinePoints ??
        widget.deliveryBloc?.state.quote?.polylinePoints ??
        const [];
    _backendTraffic = widget.backendTraffic ??
        widget.deliveryBloc?.state.quote?.traffic ??
        const [];

    _loadMarkerIcons();
    _updateMapData();
  }

  Future<void> _loadMarkerIcons() async {
    try {
      final pickupIcon = await MapMarkerHelper.getDeliveryRoutePickupMarker();
      BitmapDescriptor? flagIcon;
      try {
        flagIcon = await MapMarkerHelper.getSvgDestinationFlagMarker();
      } catch (_) {
        try {
          flagIcon = await MapMarkerHelper.getDestinationPinMarker();
        } catch (_) {}
      }
      final stopIcons = <int, BitmapDescriptor>{};
      for (int i = 1; i <= AppConstants.maxDeliveryIntermediateStops; i++) {
        stopIcons[i] =
            await MapMarkerHelper.getDeliveryRouteDestinationMarker(stopNumber: i);
      }

      if (mounted) {
        setState(() {
          _pickupMarkerIcon = pickupIcon;
          if (flagIcon != null) _destinationFlagIcon = flagIcon;
          _stopMarkerIcons
            ..clear()
            ..addAll(stopIcons);
        });
        _updateMapData();
      }
    } catch (_) {
      try {
        final fallbackPickup = await MapMarkerHelper.getDeparturePinMarker();
        final fallbackDest = await MapMarkerHelper.getDestinationPinMarker();
        if (mounted) {
          setState(() {
            _pickupMarkerIcon = fallbackPickup;
            _destinationFlagIcon = fallbackDest;
            for (int i = 1; i <= AppConstants.maxDeliveryIntermediateStops; i++) {
              _stopMarkerIcons[i] = fallbackDest;
            }
          });
          _updateMapData();
        }
      } catch (_) {}
    }
  }

  Future<void> _updateMapData() async {
    final seq = ++_routeSeq;
    final markers = <Marker>{};

    // Marqueur de départ
    markers.add(
      Marker(
        markerId: const MarkerId('itinerary_pickup_marker'),
        position: _pickupLocation,
        icon: _pickupMarkerIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        anchor: const Offset(0.5, 0.95),
        infoWindow: InfoWindow(
          title: 'Depuis',
          snippet: _pickupAddress,
        ),
      ),
    );

    // Marqueurs numérotés (1, 2, 3) pour les arrêts intermédiaires + drapeau pour la destination finale
    for (int i = 0; i < _stops.length; i++) {
      final stop = _stops[i];
      final isFinalDest = i == _stops.length - 1;
      if (isFinalDest) {
        markers.add(
          Marker(
            markerId: const MarkerId('itinerary_destination_marker'),
            position: stop.location,
            icon: _destinationFlagIcon ??
                BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            anchor: const Offset(0.5, 1.0),
            zIndexInt: 12,
            infoWindow: InfoWindow(
              title: 'Destination',
              snippet: stop.address,
            ),
          ),
        );
      } else {
        final number = i + 1;
        markers.add(
          Marker(
            markerId: MarkerId('itinerary_stop_marker_$number'),
            position: stop.location,
            icon: _stopMarkerIcons[number] ??
                BitmapDescriptor.defaultMarkerWithHue(
                  BitmapDescriptor.hueOrange,
                ),
            anchor: const Offset(0.5, 0.95),
            zIndexInt: 12,
            infoWindow: InfoWindow(
              title: 'Arrêt $number',
              snippet: stop.address,
            ),
          ),
        );
      }
    }

    List<LatLng> routePoints = [];
    List<TrafficSegmentModel> traffic = [];

    if (_stops.isNotEmpty) {
      // Priorité absolue au tracé officiel du backend (POST /v1/deliveries/quote)
      // aussi bien pour 1 destination que pour plusieurs arrêts (stops[] + dropoff).
      final primary = _stops.last;
      final intermediateStops = _stops.length > 1
          ? _stops.sublist(0, _stops.length - 1)
          : const <DeliveryStopPoint>[];

      if (_backendPolylinePoints.length >= 2) {
        routePoints = List<LatLng>.from(_backendPolylinePoints);
        traffic = List<TrafficSegmentModel>.from(_backendTraffic);
      } else {
        final bloc = widget.deliveryBloc;
        if (bloc != null) {
          try {
            final quote = await bloc.repository.getQuote(
              pickup: _pickupLocation,
              dropoff: primary.location,
              pickupAddress: _pickupAddress,
              dropoffAddress: primary.address,
              pickupNote: bloc.state.pickupNote,
              stops: intermediateStops,
            );
            if (!mounted || seq != _routeSeq) return;
            if (quote.polylinePoints.length >= 2) {
              routePoints = quote.polylinePoints;
              traffic = quote.traffic;
              _backendPolylinePoints = quote.polylinePoints;
              _backendTraffic = quote.traffic;
            }
          } catch (_) {}
        }

        // Fallback local uniquement si le backend n'a pas renvoyé de polyline
        if (routePoints.length < 2) {
          final waypoints = <LatLng>[
            _pickupLocation,
            ..._stops.map((s) => s.location),
          ];
          final legFutures = <Future<RouteDetails>>[];
          for (int i = 0; i < waypoints.length - 1; i++) {
            legFutures.add(
              _routeService.getRoute(
                origin: waypoints[i],
                destination: waypoints[i + 1],
              ),
            );
          }
          try {
            final legs = await Future.wait(legFutures);
            for (final leg in legs) {
              for (int idx = 0; idx < leg.polylinePoints.length; idx++) {
                if (idx == 0 && routePoints.isNotEmpty) continue;
                routePoints.add(leg.polylinePoints[idx]);
              }
            }
          } catch (_) {}
          if (routePoints.length < 2) {
            routePoints = waypoints;
          }
        }
      }
    }

    if (!mounted || seq != _routeSeq) return;

    final polylines = traffic.isNotEmpty
        ? RideEtaCalculator.buildTrafficPolylines(
            baseId: 'itinerary_polyline',
            points: routePoints,
            traffic: traffic,
            width: 5,
          )
        : routePoints.length >= 2
            ? <Polyline>{
                Polyline(
                  polylineId: const PolylineId('itinerary_polyline'),
                  points: routePoints,
                  color: AppColors.trafficNormal,
                  width: 5,
                  startCap: Cap.roundCap,
                  endCap: Cap.roundCap,
                  jointType: JointType.round,
                ),
              }
            : <Polyline>{};

    setState(() {
      _markers
        ..clear()
        ..addAll(markers);
      _polylines
        ..clear()
        ..addAll(polylines);
    });
    _fitBounds();
  }

  void _fitBounds() {
    if (_mapController == null) return;

    double south = _pickupLocation.latitude;
    double north = _pickupLocation.latitude;
    double west = _pickupLocation.longitude;
    double east = _pickupLocation.longitude;

    for (final stop in _stops) {
      if (stop.location.latitude < south) south = stop.location.latitude;
      if (stop.location.latitude > north) north = stop.location.latitude;
      if (stop.location.longitude < west) west = stop.location.longitude;
      if (stop.location.longitude > east) east = stop.location.longitude;
    }

    for (final poly in _polylines) {
      for (final p in poly.points) {
        if (p.latitude < south) south = p.latitude;
        if (p.latitude > north) north = p.latitude;
        if (p.longitude < west) west = p.longitude;
        if (p.longitude > east) east = p.longitude;
      }
    }

    final latSpan = north - south;
    final adjustedSouth =
        south - (latSpan > 0.0001 ? latSpan * 0.45 : 0.005);

    final bounds = LatLngBounds(
      southwest: LatLng(adjustedSouth, west),
      northeast: LatLng(north, east),
    );

    _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 60),
    );
  }

  List<DeliveryStopPoint> get _intermediateStops => _stops.length > 1
      ? _stops.sublist(0, _stops.length - 1)
      : const <DeliveryStopPoint>[];

  void _requestBackendQuoteForStops() {
    if (_stops.isEmpty) return;
    final primary = _stops.last;
    widget.deliveryBloc?.add(
      DeliveryQuoteRequested(
        pickup: _pickupLocation,
        dropoff: primary.location,
        pickupAddress: _pickupAddress,
        dropoffAddress: primary.address,
        stops: _intermediateStops,
      ),
    );
  }

  Future<void> _editPickupAddress() async {
    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: _placesService,
      pickupLocation: _pickupLocation,
      isPickup: true,
      title: 'Point de départ',
    );

    if (result != null && mounted) {
      setState(() {
        _pickupLocation = LatLng(result.latitude, result.longitude);
        _pickupAddress = result.mainText.isNotEmpty
            ? result.mainText
            : result.fullAddress;
        _backendPolylinePoints = const [];
        _backendTraffic = const [];
      });
      _requestBackendQuoteForStops();
      _updateMapData();
    }
  }

  Future<void> _editStopAddress(int index) async {
    if (index < 0 || index >= _stops.length) return;
    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: _placesService,
      pickupLocation: _pickupLocation,
      title: _stops.length > 1
          ? 'Modifier l\'arrêt ${index + 1}'
          : 'Adresse de livraison',
    );

    if (result != null && mounted) {
      final newLoc = LatLng(result.latitude, result.longitude);
      final newAddr = result.mainText.isNotEmpty
          ? result.mainText
          : result.fullAddress;
      setState(() {
        final existing = _stops[index];
        _stops[index] = existing.copyWith(
          address: newAddr,
          location: newLoc,
          details: existing.details?.copyWith(
            address: newAddr,
            location: newLoc,
          ),
        );
        _backendPolylinePoints = const [];
        _backendTraffic = const [];
      });
      widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
      _requestBackendQuoteForStops();
      _updateMapData();
    }
  }

  Future<void> _addStop() async {
    if (!_canAddMoreStops) return;
    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: _placesService,
      pickupLocation: _pickupLocation,
      title: 'Ajouter un arrêt',
    );

    if (result != null && mounted) {
      final newLoc = LatLng(result.latitude, result.longitude);
      final newAddr = result.mainText.isNotEmpty
          ? result.mainText
          : result.fullAddress;
      setState(() {
        final newStop = DeliveryStopPoint(
          id: 'delivery_stop_${DateTime.now().microsecondsSinceEpoch}',
          address: newAddr,
          location: newLoc,
        );
        if (_stops.isNotEmpty) {
          // Insérer l'arrêt intermédiaire AVANT la destination finale (comme en VTC)
          _stops.insert(_stops.length - 1, newStop);
        } else {
          _stops.add(newStop);
        }
        _backendPolylinePoints = const [];
        _backendTraffic = const [];
      });
      widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
      _requestBackendQuoteForStops();
      _updateMapData();
    }
  }

  void _removeStop(int index) {
    if (_stops.length <= 1 || index < 0 || index >= _stops.length) return;
    setState(() {
      _stops.removeAt(index);
      _backendPolylinePoints = const [];
      _backendTraffic = const [];
    });
    widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
    _requestBackendQuoteForStops();
    _updateMapData();
  }

  void _finishAndReturn() {
    widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
    final primary = _stops.last;
    Navigator.of(context).pop(
      DeliveryItineraryResult(
        pickupAddress: _pickupAddress,
        pickupLocation: _pickupLocation,
        destinationAddress: primary.address,
        destinationLocation: primary.location,
        stops: List<DeliveryStopPoint>.unmodifiable(_stops),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final safeTop =
        math.max(mediaQuery.padding.top, mediaQuery.viewPadding.top);

    return Scaffold(
      backgroundColor: AppColors.white,
      body: Stack(
        children: [
          // 1. Google Map en plein écran
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: AppConstants.mapLogoClipOffset,
            child: GoogleMap(
              initialCameraPosition: CameraPosition(
                target: _pickupLocation,
                zoom: 14.5,
              ),
              padding: EdgeInsets.only(top: safeTop + 60),
              onMapCreated: (ctrl) {
                _mapController = ctrl;
                MapStyleService.applyStyle(ctrl);
                _fitBounds();
              },
              markers: _markers,
              polylines: _polylines,
              zoomControlsEnabled: false,
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
            ),
          ),

          // 2. Bouton retour en haut à gauche
          Positioned(
            top: safeTop > 0 ? safeTop + 8 : 20,
            left: 16,
            child: Material(
              color: AppColors.white,
              shape: const CircleBorder(),
              elevation: 4,
              shadowColor: AppColors.pureBlack.withOpacity(0.18),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).pop(),
                child: const Padding(
                  padding: EdgeInsets.all(10.0),
                  child: Icon(
                    Icons.arrow_back,
                    color: AppColors.slateDark,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),

          // 3. Bouton flottant de recentrage au-dessus du modal
          Positioned(
            bottom: 290 + (_stops.length - 1) * 56.0,
            right: 16,
            child: Material(
              color: AppColors.white,
              shape: const CircleBorder(),
              elevation: 4,
              shadowColor: AppColors.pureBlack.withOpacity(0.18),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _fitBounds,
                child: const Padding(
                  padding: EdgeInsets.all(10.0),
                  child: Icon(
                    Icons.near_me,
                    color: AppColors.slateDark,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),

          // 4. Modal inférieur "Itinéraire"
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              key: const Key('delivery_itinerary_sheet'),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.pureBlack.withOpacity(0.12),
                    blurRadius: 16,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                mediaQuery.padding.bottom + 16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Itinéraire',
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.slateDark,
                    ),
                  ),
                  const SizedBox(height: 14),

                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Ligne 1 : Depuis (Départ)
                          _buildPickupRow(),

                          // Lignes Arrêts / Destinations numérotées (1..3)
                          for (int i = 0; i < _stops.length; i++) ...[
                            const Divider(
                              height: 12,
                              thickness: 0.8,
                              indent: 50,
                              color: AppColors.slateLightBg,
                            ),
                            _buildStopRow(i),
                          ],

                          const Divider(
                            height: 12,
                            thickness: 0.8,
                            color: AppColors.slateLightBg,
                          ),

                          // "+ Ajouter un arrêt" (max 3 adresses)
                          _buildAddStopRow(),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Bouton Terminer
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      key: const Key('delivery_itinerary_done_button'),
                      onPressed: _finishAndReturn,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        'Terminer',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPickupRow() {
    return InkWell(
      onTap: _editPickupAddress,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.slateLightBg,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.inventory_2_outlined,
                color: AppColors.slateDark,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Depuis',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.neutralPlaceholder,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _pickupAddress,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.slateDark,
                    ),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: _editPickupAddress,
              child: const Padding(
                padding: EdgeInsets.all(8.0),
                child: Icon(
                  Icons.menu,
                  color: AppColors.neutralPlaceholder,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStopRow(int index) {
    final stop = _stops[index];
    final isFinalDest = index == _stops.length - 1;
    final number = index + 1;
    final canDelete = _stops.length > 1;

    return InkWell(
      key: Key('delivery_itinerary_stop_row_$index'),
      onTap: () => _editStopAddress(index),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.slateLightBg,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: isFinalDest
                  ? SvgPicture.asset(
                      AppConstants.assetFlagIcon,
                      width: 20,
                      height: 20,
                      colorFilter: const ColorFilter.mode(
                        AppColors.slateDark,
                        BlendMode.srcIn,
                      ),
                    )
                  : Text(
                      '$number',
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.slateDark,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isFinalDest ? 'Destination' : 'Arrêt $number',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.neutralPlaceholder,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    stop.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.slateDark,
                    ),
                  ),
                ],
              ),
            ),
            // Corbeille pour supprimer l'arrêt (active si > 1 adresse)
            InkWell(
              key: Key('delivery_itinerary_delete_stop_$index'),
              onTap: canDelete ? () => _removeStop(index) : null,
              borderRadius: BorderRadius.circular(AppConstants.radiusPill),
              child: Padding(
                padding: const EdgeInsets.all(6.0),
                child: Icon(
                  Icons.delete_outline_rounded,
                  color: canDelete
                      ? AppColors.neutralPlaceholder
                      : AppColors.neutralPlaceholder.withValues(alpha: 0.35),
                  size: 22,
                ),
              ),
            ),
            const SizedBox(width: 2),
            // Menu burger à droite -> ouvre le modal de recherche d'arrêt
            InkWell(
              key: Key('delivery_itinerary_edit_stop_$index'),
              onTap: () => _editStopAddress(index),
              borderRadius: BorderRadius.circular(AppConstants.radiusPill),
              child: const Padding(
                padding: EdgeInsets.all(6.0),
                child: Icon(
                  Icons.menu_rounded,
                  color: AppColors.neutralPlaceholder,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddStopRow() {
    if (!_canAddMoreStops) {
      return Padding(
        key: const Key('delivery_itinerary_max_stops_notice'),
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const SizedBox(
              width: 38,
              child: Center(
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 20,
                  color: AppColors.slateMuted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Maximum ${AppConstants.maxDeliveryIntermediateStops} arrêts atteint',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppColors.slateMuted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      key: const Key('delivery_itinerary_add_stop_button'),
      onTap: _addStop,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const SizedBox(
              width: 38,
              child: Center(
                child: Icon(
                  Icons.add_rounded,
                  color: AppColors.slateDark,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Ajouter un arrêt',
                style: GoogleFonts.inter(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slateDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

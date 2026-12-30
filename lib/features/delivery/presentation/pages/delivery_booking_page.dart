import 'dart:async';
import 'dart:math' as math;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/map_config.dart';
import 'package:seddo/features/home/data/services/user_location_storage.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/repositories/delivery_repository.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/data/models/nearby_delivery_drivers_model.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_bloc.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_state.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_itinerary_page.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_destination_search_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_info_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_order_form_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_order_summary_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_tracking_sheet.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_vehicle_details_sheet.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/home/presentation/pages/pickup_map_location_picker_page.dart';
import 'package:seddo/features/home/presentation/widgets/map_marker_helper.dart';
import 'package:seddo/features/home/presentation/widgets/seddo_map_picker_pin.dart';
import 'package:seddo/features/payment/data/services/payment_methods_service.dart';
import 'package:seddo/features/payment/presentation/widgets/payment_method_modal.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_eta_calculator.dart';
import 'package:seddo/features/ride/presentation/widgets/active_ride_offline_banner.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/realtime_status_indicator.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_add_stop_card.dart';
import 'package:seddo/services/app_params_service.dart';
import 'package:seddo/services/map_style_service.dart';
import 'package:seddo/services/network_connectivity_service.dart';
import 'package:seddo/services/places_service.dart';
import 'package:seddo/services/realtime_service.dart';
import 'package:seddo/services/route_service.dart';

enum DeliveryCameraMode {
  tripOverview,
  destination,
  departure,
}

/// Page de réservation de livraison de colis (ENVOYER UN COLIS)
/// Conforme aux spécifications :
/// - Carte interactive avec marqueur signature de prise en charge animé (SeddoMapPickerPin)
/// - Modal coulissant "ENVOYER UN COLIS" avec hauteur par défaut ajustée pour que le bouton "Accéder au formulaire" soit bien visible
/// - Bouton circulaire blanc flottant directement AU-DESSUS du modal :
///   * Avant destination : flèche noire de navigation / recentrage GPS
///   * Après destination : cycle interactif (point de départ, drapeau destination, trajet overview) identique aux courses Seddo
/// - Glissement vers le haut du modal révélant dynamiquement la page détail :
///   * Plus on remonte le modal, plus l'illustration (express.png ou cargo.png) apparaît et grandit progressivement jusqu'à sa taille de base
///   * Affichage des détails (titre Livraison, tarif, cartes sans contours, À savoir, en-tête sécurisé tout en haut)
class DeliveryBookingPage extends StatefulWidget {
  final String? initialOrigin;
  final LatLng? initialOriginLocation;
  final PlacesService? placesService;
  final DeliveryBloc? deliveryBloc;
  final DeliveryRepository? deliveryRepository;
  final DeliveryOrderModel? initialActiveOrder;

  const DeliveryBookingPage({
    super.key,
    this.initialOrigin,
    this.initialOriginLocation,
    this.placesService,
    this.deliveryBloc,
    this.deliveryRepository,
    this.initialActiveOrder,
  });

  @override
  State<DeliveryBookingPage> createState() => _DeliveryBookingPageState();
}

class _DeliveryBookingPageState extends State<DeliveryBookingPage>
    with WidgetsBindingObserver {
  GoogleMapController? _mapController;
  late PlacesService _placesService;
  final RouteService _routeService = RouteService();
  late final DeliveryBloc _deliveryBloc;
  late final bool _ownsDeliveryBloc;
  StreamSubscription<DeliveryState>? _deliveryBlocSub;

  late LatLng _pickupLocation;
  late String _pickupAddress;

  LatLng? _destinationLocation;
  String? _destinationAddress;
  List<DeliveryStopPoint> _deliveryStops = [];
  List<LatLng> _multiStopPolylinePoints = const [];
  int _multiStopRouteVersion = 0;

  DeliveryAddressDetails? _pickupDetails;
  DeliveryAddressDetails? _destinationDetails;

  // Mode suivi de livraison en direct après commande (Images 1, 2 & 3)
  bool _isOrderTracking = false;
  bool _isTrackingCancelled = false;
  bool _isUserCancelling = false;
  DateTime? _lastDriverRequeueAt;
  DeliveryOrderModel? _createdOrder;
  DriverModel? _liveDriver;
  int? _liveEtaMinutes;
  LatLng? _courierLocation;
  double _courierHeading = 0.0;
  List<LatLng> _liveRoutePoints = const [];
  List<TrafficSegmentModel> _liveRouteTraffic = const [];
  bool _hasBackendLiveRoute = false;
  int _liveRouteVersion = 0;
  DateTime _lastLiveRouteUpdateTime = DateTime.fromMillisecondsSinceEpoch(0);
  BitmapDescriptor? _courierMarkerIcon;
  String? _subscribedDeliveryId;
  StreamSubscription<RealtimeRideStatusEvent>? _wsStatusSub;
  StreamSubscription<RealtimeDriverLocationEvent>? _wsLocationSub;
  StreamSubscription<RealtimeRideRouteEvent>? _wsRouteSub;
  StreamSubscription<RealtimeRideEtaEvent>? _wsEtaSub;
  StreamSubscription<void>? _wsReconnectSub;
  StreamSubscription<RealtimeConnectionStatus>? _wsConnectionStatusSub;
  Timer? _offlineMonitorTimer;
  bool _isOffline = false;
  bool _isCheckingConnectivity = false;
  int _consecutiveOfflineFailures = 0;
  DateTime? _lastLiveUpdateTime;

  // Options de livraison : 'moto' ou 'cargo'
  String _selectedDeliveryType = 'moto';

  // Tarifs estimés de base (en FCFA, remplacés dynamiquement par POST /v1/deliveries/quote)
  int _motoPrice = 500;
  int _cargoPrice = 2600;
  DeliveryQuoteModel? _activeQuote;

  // Marqueurs carte (utilisés quand la destination est sélectionnée)
  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};

  BitmapDescriptor? _pickupMarkerIcon;
  BitmapDescriptor? _destinationFlagIcon;
  BitmapDescriptor? _deliveryMotoMarkerIcon;
  BitmapDescriptor? _deliveryCarMarkerIcon;
  final Map<int, BitmapDescriptor> _stopMarkerIcons = {};

  /// Livreurs en ligne autour du point de départ renvoyés par GET /v1/drivers/nearby/deliveries.
  NearbyDeliveryDriversResponseModel? _nearbyDrivers;
  LatLng? _lastNearbyFetchOrigin;
  String? _lastRenderedPickupMarkerEta;

  // Suivi de l'animation et du déplacement de la carte
  LatLng? _currentCameraCenter;
  bool _isMapMoving = false;
  bool _userDraggedPickupMap = false;
  bool _isProgrammaticCameraMove = false;
  Timer? _geocodeDebounceTimer;
  int _pickupGeocodeSeq = 0;

  // Contrôleur du bottom sheet coulissant
  late final DraggableScrollableController _sheetController;
  double _currentSheetSize = 0.55;

  bool get _hasDestination =>
      _destinationLocation != null &&
      _destinationAddress != null &&
      _destinationAddress!.trim().isNotEmpty;

  double get _compactSheetSize => _hasDestination ? 0.62 : 0.55;

  // Mode de la caméra pour le bouton au-dessus du modal (identique aux courses Seddo)
  DeliveryCameraMode _cameraMode = DeliveryCameraMode.tripOverview;
  String? _hydratedCurrentDeliveryId;

  bool _isDefaultDakarCenter(LatLng loc) {
    return (loc.latitude - MapConfig.dakarCenterLat).abs() < 0.0002 &&
        (loc.longitude - MapConfig.dakarCenterLng).abs() < 0.0002;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppParamsService().initParams();
    _placesService = widget.placesService ?? PlacesService();

    final cachedUserLoc = UserLocationStorage.cached;
    final passedLoc = widget.initialOriginLocation;
    if (passedLoc != null && !_isDefaultDakarCenter(passedLoc)) {
      _pickupLocation = passedLoc;
    } else if (cachedUserLoc != null) {
      _pickupLocation = cachedUserLoc.location;
    } else {
      _pickupLocation = passedLoc ??
          const LatLng(MapConfig.dakarCenterLat, MapConfig.dakarCenterLng);
    }

    final passedOrigin = widget.initialOrigin?.trim() ?? '';
    if (passedOrigin.isNotEmpty &&
        UserLocationStorage.isStreetLevelAddress(passedOrigin)) {
      _pickupAddress = passedOrigin;
    } else if (cachedUserLoc != null &&
        cachedUserLoc.addressShort.trim().isNotEmpty) {
      _pickupAddress = cachedUserLoc.addressShort.trim();
    } else if (passedOrigin.isNotEmpty) {
      _pickupAddress = passedOrigin;
    } else {
      _pickupAddress = 'Position actuelle';
    }

    _ownsDeliveryBloc = widget.deliveryBloc == null;
    _deliveryBloc = widget.deliveryBloc ??
        DeliveryBloc(repository: widget.deliveryRepository);
    _deliveryBlocSub = _deliveryBloc.stream.listen(_onDeliveryBlocState);

    _sheetController = DraggableScrollableController();
    _sheetController.addListener(_onSheetSizeChanged);

    _loadMarkerIcons();

    if (widget.initialActiveOrder != null &&
        widget.initialActiveOrder!.id.isNotEmpty) {
      // Ouverture directe au suivi de livraison à l'étape exacte (depuis le card accueil) sans rappel API
      final order = widget.initialActiveOrder!;
      _createdOrder = order;
      _isOrderTracking = true;
      _isTrackingCancelled = order.isCancelled;
      final isCarOrder = order.category.toUpperCase().contains('CAR') ||
          order.categoryName.toLowerCase().contains('voiture');
      if (order.category.isNotEmpty || order.categoryName.isNotEmpty) {
        _selectedDeliveryType = isCarOrder ? 'cargo' : 'moto';
      }
      if (order.pickupLocation != null) {
        _pickupLocation = order.pickupLocation!;
      }
      if (order.pickupAddress?.trim().isNotEmpty == true) {
        _pickupAddress = order.pickupAddress!.trim();
      }
      if (order.dropoffLocation != null) {
        _destinationLocation = order.dropoffLocation;
      }
      if (order.dropoffAddress?.trim().isNotEmpty == true) {
        _destinationAddress = order.dropoffAddress!.trim();
      }
      _pickupDetails = _partyToAddressDetails(
        order.sender,
        _pickupAddress,
        _pickupLocation,
      );
      _destinationDetails = _partyToAddressDetails(
        order.recipient,
        _destinationAddress ?? '',
        _destinationLocation,
      );
      if (order.driver != null) {
        _liveDriver = _mergeLiveDriver(order.driver!, _liveDriver);
        if (order.driver!.etaMinutes > 0) {
          _liveEtaMinutes = order.driver!.etaMinutes;
        }
        final driverLoc = order.driver!.currentLocation;
        if (driverLoc.latitude != 0.0 && driverLoc.longitude != 0.0) {
          _courierLocation = driverLoc;
          if (order.driver!.heading != null) {
            _courierHeading = order.driver!.heading!;
          }
        }
      }
      if (order.plannedPolylinePoints.length >= 2) {
        if (order.hasLiveRoute) {
          _liveRoutePoints = List<LatLng>.from(order.plannedPolylinePoints);
          _liveRouteTraffic = order.plannedTraffic;
          _hasBackendLiveRoute = true;
        }
        _setRoutePolyline(order.plannedPolylinePoints, order.plannedTraffic);
      }
      _deliveryBloc.add(DeliveryActiveOrderSeeded(order));
      final isTestEnv =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (order.isActive &&
          (!isTestEnv ||
              widget.deliveryBloc != null ||
              widget.deliveryRepository != null)) {
        _hydratedCurrentDeliveryId = order.id;
        // Hydratation ponctuelle GET /v1/deliveries/current pour récupérer
        // la dernière polyline backend (route / plannedPolyline) et tous les arrêts.
        _deliveryBloc.add(const DeliveryCurrentRequested());
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (order.driver != null) {
          _loadCourierMarkerIconIfNeeded();
          unawaited(
            DriverAvatarHelper.preloadAndPrecache(
              mounted ? context : null,
              photoUrl: order.driver!.photoUrl,
              rideId: order.id,
            ),
          );
        }
        _updateMapMarkers();
        _fitMapToBounds();
        _subscribeToDeliveryWebSocket(order.id);
        if (order.driver == null) {
          _requestNearbyDeliveryDrivers(force: true);
        }
      });
    } else {
      // Appel UNIQUE GET /v1/deliveries/current + livreurs proches à l'ouverture (aucun polling en boucle)
      final isTestEnv =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!isTestEnv ||
          widget.deliveryBloc != null ||
          widget.deliveryRepository != null) {
        _deliveryBloc.add(const DeliveryCurrentRequested());
        _requestNearbyDeliveryDrivers(force: true);
      }
      final hasValidPassedOrigin = widget.initialOriginLocation != null &&
          !_isDefaultDakarCenter(widget.initialOriginLocation!) &&
          UserLocationStorage.isStreetLevelAddress(_pickupAddress);
      // Si l'accueil a déjà transmis la vraie position GPS et la vraie rue résolue,
      // on la conserve strictement à l'identique (évite qu'un nouveau fix GPS intérieur
      // à 15-30m ne bascule le point de prise en charge vers une rue voisine).
      if (!isTestEnv && !hasValidPassedOrigin) {
        unawaited(_syncInitialRealGpsLocation());
      }
    }
  }

  /// Synchronise la carte et le marqueur "Prise en charge" sur la vraie position GPS
  /// actuelle de l'utilisateur dès l'ouverture (avant la saisie d'une adresse de livraison).
  Future<void> _syncInitialRealGpsLocation() async {
    try {
      final currentPos = await _placesService.getCurrentCoordinates();
      if (!mounted ||
          currentPos == null ||
          _userDraggedPickupMap ||
          _destinationLocation != null ||
          _isOrderTracking) {
        return;
      }

      final movedMeters = Geolocator.distanceBetween(
        _pickupLocation.latitude,
        _pickupLocation.longitude,
        currentPos.latitude,
        currentPos.longitude,
      );
      final needsAddressRefresh =
          !UserLocationStorage.isStreetLevelAddress(_pickupAddress) ||
              movedMeters > 12.0;

      setState(() {
        _pickupLocation = currentPos;
      });
      _moveCameraProgrammatically(currentPos, zoom: 16.5);
      _updateMapMarkers();
      _requestNearbyDeliveryDrivers(force: movedMeters > 25.0);

      if (needsAddressRefresh) {
        final seq = ++_pickupGeocodeSeq;
        final result = await _placesService.reverseGeocode(
          currentPos.latitude,
          currentPos.longitude,
        );
        if (mounted &&
            seq == _pickupGeocodeSeq &&
            !_userDraggedPickupMap &&
            _destinationLocation == null) {
          final resolved = result.mainText.isNotEmpty
              ? result.mainText
              : result.fullAddress;
          if (resolved.isNotEmpty) {
            setState(() {
              _pickupAddress = resolved;
            });
            UserLocationStorage.saveLocation(
              addressShort: resolved,
              addressDetails: result.secondaryText.isNotEmpty
                  ? result.secondaryText
                  : 'Dakar, Sénégal',
              location: currentPos,
            );
          }
        }
      }
    } catch (_) {}
  }

  void _moveCameraProgrammatically(LatLng target, {double zoom = 16.5}) {
    final controller = _mapController;
    if (controller == null) return;
    _isProgrammaticCameraMove = true;
    controller
        .animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(target: target, zoom: zoom),
          ),
        )
        .whenComplete(() {
          Future.delayed(const Duration(milliseconds: 350), () {
            if (mounted) _isProgrammaticCameraMove = false;
          });
        });
  }

  void _onDeliveryBlocState(DeliveryState state) {
    if (!mounted) return;

    // 1. Restauration / synchronisation d'une livraison active (via GET /v1/deliveries/current ou WebSocket)
    if (state.createdOrder != null && state.createdOrder != _createdOrder) {
      final order = state.createdOrder!;
      if (order.isActive || _isOrderTracking) {
        _applyActiveOrder(order);
      }
    }

    // 1b. Mise à jour des livreurs disponibles autour du point de départ (GET /v1/drivers/nearby/deliveries)
    if (state.nearbyDrivers != null && state.nearbyDrivers != _nearbyDrivers) {
      setState(() {
        _nearbyDrivers = state.nearbyDrivers;
      });
      if (_courierLocation == null && _liveDriver == null) {
        _updateMapMarkers();
      }
      _refreshPickupMarkerEta();
    }

    // 2. Mise à jour du devis (POST /v1/deliveries/quote)
    if (state.quote != null && state.quote != _activeQuote) {
      final quote = state.quote!;
      setState(() {
        _activeQuote = quote;
        if (quote.motoOption != null && quote.motoOption!.fromPrice > 0) {
          _motoPrice = quote.motoOption!.fromPrice;
        }
        if (quote.carOption != null && quote.carOption!.fromPrice > 0) {
          _cargoPrice = quote.carOption!.fromPrice;
        }
        if (!_isOrderTracking && quote.polylinePoints.length >= 2) {
          _setRoutePolyline(quote.polylinePoints, quote.traffic);
        }
      });
      if (!_isOrderTracking) {
        if (quote.polylinePoints.length >= 2) {
          _fitMapToBounds();
        } else if (_deliveryStops.length > 1) {
          _fetchMultiStopPolyline();
        } else {
          _fetchRoutePolyline();
        }
      }
      _refreshPickupMarkerEta();
    } else if (state.quoteError != null &&
        state.quoteError!.isNotEmpty &&
        !state.isLoadingQuote) {
      final isTestEnv =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!isTestEnv) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ApiErrorLocalizer.localizeMessage(state.quoteError!),
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
            backgroundColor: AppColors.errorRed,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    }
  }

  void _setRoutePolyline(
    List<LatLng> points,
    List<TrafficSegmentModel> traffic,
  ) {
    if (points.length < 2) return;
    _polylines.clear();
    _polylines.addAll(
      traffic.isNotEmpty
          ? RideEtaCalculator.buildTrafficPolylines(
              baseId: 'delivery_route_line',
              points: points,
              traffic: traffic,
              width: 5,
            )
          : {
              Polyline(
                polylineId: const PolylineId('delivery_route_line'),
                points: points,
                color: AppColors.trafficNormal,
                width: 5,
                jointType: JointType.round,
                startCap: Cap.roundCap,
                endCap: Cap.roundCap,
              ),
            },
    );
  }

  DeliveryAddressDetails? _partyToAddressDetails(
    DeliveryPartyPayload? party,
    String fallbackAddress,
    LatLng? loc,
  ) {
    if (party == null) return null;
    return DeliveryAddressDetails(
      address: fallbackAddress,
      location: loc,
      entry: party.entrance ?? '',
      apartment: party.apartment ?? '',
      floor: party.floor ?? '',
      intercom: party.intercom ?? '',
      comment: party.comment ?? '',
      contactName: party.contact?.name ?? '',
      contactPhone: party.contact?.phone.isNotEmpty == true
          ? party.contact!.phone
          : 'Ne pas lui communiquer',
    );
  }

  void _applyActiveOrder(DeliveryOrderModel order) {
    final isNewOrderOrFirstTrack =
        !_isOrderTracking || _createdOrder?.id != order.id;
    final hadNoPolyline = _polylines.isEmpty;
    final nextPickupLoc = order.pickupLocation ?? _pickupLocation;
    final nextDropoffLoc = order.dropoffLocation ?? _destinationLocation;
    final nextPickupAddr = (order.pickupAddress?.trim().isNotEmpty == true)
        ? order.pickupAddress!.trim()
        : _pickupAddress;
    final nextDropoffAddr = (order.dropoffAddress?.trim().isNotEmpty == true)
        ? order.dropoffAddress!.trim()
        : (_destinationAddress ?? '');

    final now = DateTime.now();
    final isRecentReroute =
        now.difference(_lastLiveRouteUpdateTime).inSeconds < 8;

    setState(() {
      _createdOrder = order;
      _isOrderTracking = true;
      _isTrackingCancelled = order.isCancelled;
      final isCarOrder = order.category.toUpperCase().contains('CAR') ||
          order.categoryName.toLowerCase().contains('voiture');
      if (order.category.isNotEmpty || order.categoryName.isNotEmpty) {
        _selectedDeliveryType = isCarOrder ? 'cargo' : 'moto';
      }
      _pickupLocation = nextPickupLoc;
      _pickupAddress = nextPickupAddr;
      if (nextDropoffLoc != null) {
        _destinationLocation = nextDropoffLoc;
      }
      if (nextDropoffAddr.isNotEmpty) {
        _destinationAddress = nextDropoffAddr;
      }
      _pickupDetails = _partyToAddressDetails(
            order.sender,
            nextPickupAddr,
            nextPickupLoc,
          ) ??
          _pickupDetails;
      _destinationDetails = _partyToAddressDetails(
            order.recipient,
            nextDropoffAddr,
            nextDropoffLoc,
          ) ??
          _destinationDetails;
      final orderStatus = order.status.toUpperCase().trim();
      final isBackToSearching = order.driver == null &&
          (orderStatus == 'SEARCHING' ||
              orderStatus == 'PAYMENT_PENDING' ||
              orderStatus == 'PENDING' ||
              order.trackingStep == 1);
      final shouldForgetDriver = isBackToSearching ||
          order.isNoDriver ||
          orderStatus == 'EXPIRED' ||
          orderStatus == 'CANCELLED_BY_DRIVER' ||
          orderStatus == 'DRIVER_CANCELLED' ||
          (order.isCancelled && order.driver == null);
      if (shouldForgetDriver) {
        _liveDriver = null;
        _courierLocation = null;
        _courierHeading = 0.0;
        _liveEtaMinutes = null;
        _liveRoutePoints = const [];
        _liveRouteTraffic = const [];
        _hasBackendLiveRoute = false;
        _liveRouteVersion = 0;
      } else if (order.isCancelled) {
        // Annulation côté client avec coursier assigné : conserver _liveDriver pour la photo,
        // mais retirer son marqueur et le tracé live de la carte.
        _courierLocation = null;
        _liveRoutePoints = const [];
        _liveRouteTraffic = const [];
        _hasBackendLiveRoute = false;
      } else if (order.driver != null) {
        _liveDriver = _mergeLiveDriver(order.driver!, _liveDriver);
        if (order.driver!.etaMinutes > 0 && _liveEtaMinutes == null) {
          _liveEtaMinutes = order.driver!.etaMinutes;
        }
        final driverLoc = order.driver!.currentLocation;
        if (_courierLocation == null &&
            driverLoc.latitude != 0.0 &&
            driverLoc.longitude != 0.0) {
          _courierLocation = driverLoc;
          if (order.driver!.heading != null) {
            _courierHeading = order.driver!.heading!;
          }
        }
      }
      if (order.hasLiveRoute &&
          !order.isCancelled &&
          !isBackToSearching &&
          order.plannedPolylinePoints.length >= 2 &&
          !isRecentReroute) {
        _liveRoutePoints = List<LatLng>.from(order.plannedPolylinePoints);
        if (order.plannedTraffic.isNotEmpty) {
          _liveRouteTraffic = order.plannedTraffic;
        }
        _hasBackendLiveRoute = true;
        _setRoutePolyline(_liveRoutePoints, _liveRouteTraffic);
      } else if (!_hasBackendLiveRoute &&
          order.plannedPolylinePoints.length >= 2) {
        _setRoutePolyline(order.plannedPolylinePoints, order.plannedTraffic);
      }
    });

    if (order.driver != null && !order.isCancelled) {
      _loadCourierMarkerIconIfNeeded();
      unawaited(
        DriverAvatarHelper.preloadAndPrecache(
          mounted ? context : null,
          photoUrl: order.driver!.photoUrl,
          rideId: order.id,
        ),
      );
    } else if (!order.isCancelled &&
        (_nearbyDrivers == null || order.status.toUpperCase() == 'SEARCHING')) {
      _requestNearbyDeliveryDrivers(force: true);
    }
    _updateMapMarkers();
    if (isNewOrderOrFirstTrack ||
        (hadNoPolyline && order.plannedPolylinePoints.length >= 2)) {
      _fitMapToBounds();
    }
    _refreshPickupMarkerEta();

    // Garder DeliveryBloc synchronisé pour que les événements WebSocket soient toujours traités
    if (order.id.isNotEmpty &&
        (_deliveryBloc.state.createdOrder?.id != order.id ||
            _deliveryBloc.state.createdOrder?.status != order.status)) {
      _deliveryBloc.add(DeliveryActiveOrderSeeded(order));
    }

    // Connexion WebSocket exclusive pour les mises à jour temps réel (acceptation, position, annulation)
    if (order.isActive && order.id.isNotEmpty && _subscribedDeliveryId != order.id) {
      _subscribeToDeliveryWebSocket(order.id);
    } else if (!order.isActive) {
      _stopOfflineMonitor();
    }

    // Hydratation ponctuelle GET /v1/deliveries/current si la création (POST /v1/deliveries)
    // n'incluait pas encore plannedPolyline / route.polyline ou les arrêts (aucun polling en boucle).
    final isTestEnv =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    final needsCurrentHydration = order.isActive &&
        order.id.isNotEmpty &&
        _hydratedCurrentDeliveryId != order.id &&
        (order.plannedPolylinePoints.length < 2 ||
            (order.stops.isEmpty && _deliveryStops.length > 1));
    if (needsCurrentHydration &&
        (!isTestEnv ||
            widget.deliveryBloc != null ||
            widget.deliveryRepository != null)) {
      _hydratedCurrentDeliveryId = order.id;
      _deliveryBloc.add(const DeliveryCurrentRequested());
    }
  }

  bool _isPlaceholderDriver(DriverModel? driver) {
    if (driver == null) return true;
    final n = driver.name.trim().toLowerCase();
    return n.isEmpty || n == 'chauffeur seddo' || n == 'coursier seddo';
  }

  DriverModel _mergeLiveDriver(DriverModel incoming, DriverModel? existing) {
    if (existing == null) return incoming;
    final useExistingName =
        _isPlaceholderDriver(incoming) && !_isPlaceholderDriver(existing);
    final useExistingPhone = (incoming.phone.trim().isEmpty ||
            incoming.phone == '+221 77 123 45 67') &&
        existing.phone.trim().isNotEmpty &&
        existing.phone != '+221 77 123 45 67';
    return incoming.copyWith(
      name: useExistingName ? existing.name : incoming.name,
      phone: useExistingPhone ? existing.phone : incoming.phone,
      photoUrl: (incoming.photoUrl != null && incoming.photoUrl!.trim().isNotEmpty)
          ? incoming.photoUrl
          : existing.photoUrl,
      rating: useExistingName ? existing.rating : incoming.rating,
      vehicleType: (incoming.vehicleType != null &&
              incoming.vehicleType!.trim().isNotEmpty)
          ? incoming.vehicleType
          : existing.vehicleType,
    );
  }

  bool _matchesOrderId(String? incomingId, String orderId) {
    if (incomingId == null || incomingId.isEmpty) return true;
    return incomingId == orderId ||
        incomingId.endsWith(orderId) ||
        orderId.endsWith(incomingId);
  }

  bool _matchesLocationEvent(
    RealtimeDriverLocationEvent event,
    String orderId,
  ) {
    if (event.rideId != null && event.rideId!.isNotEmpty) {
      return _matchesOrderId(event.rideId, orderId);
    }
    if (event.driverId != null &&
        event.driverId!.isNotEmpty &&
        _liveDriver != null &&
        _liveDriver!.id.isNotEmpty) {
      final dId = _liveDriver!.id;
      return event.driverId == dId ||
          event.driverId!.endsWith(dId) ||
          dId.endsWith(event.driverId!);
    }
    return true;
  }

  /// Cap géométrique (0° = Nord, sens horaire) — formule identique aux courses VTC Seddo.
  double _calculateBearing(LatLng start, LatLng end) {
    final lat1 = start.latitude * (math.pi / 180.0);
    final lon1 = start.longitude * (math.pi / 180.0);
    final lat2 = end.latitude * (math.pi / 180.0);
    final lon2 = end.longitude * (math.pi / 180.0);
    final dLon = lon2 - lon1;

    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);

    final radians = math.atan2(y, x);
    return (radians * (180.0 / math.pi) + 360.0) % 360.0;
  }

  /// Position effective du livreur sur la carte (identique à ActiveRidePage) :
  /// Lorsque le backend renvoie le tracé routier restant (_hasBackendLiveRoute),
  /// la tête du tracé (_liveRoutePoints.first) est la projection exacte du véhicule
  /// sur la route. Si le GPS brut est à moins de 80m, le marqueur se cale directement
  /// sur cette tête de polyline pour avancer strictement sur le tracé sans dériver.
  LatLng? _getEffectiveCourierMarkerPosition() {
    final rawPos = _courierLocation;
    if (rawPos == null) return null;
    if (_hasBackendLiveRoute && _liveRoutePoints.length >= 2) {
      final roadHead = _liveRoutePoints.first;
      if (RideEtaCalculator.dist(rawPos, roadHead) < 80.0) {
        return roadHead;
      }
    }
    return rawPos;
  }

  /// Cap (rotation en degrés) du marqueur livreur (moto ou voiture) :
  /// Identique aux courses normales (DriverApproachingPage & ActiveRidePage) —
  /// le devant du sprite (0° = Nord) reste strictement aligné face à la polyline live
  /// renvoyée par le WebSocket, ou utilise directement le cap backend (_courierHeading).
  double _getCourierMarkerRotation(LatLng courierPos) {
    if (_hasBackendLiveRoute &&
        _liveRoutePoints.length >= 2 &&
        RideEtaCalculator.dist(courierPos, _liveRoutePoints.first) < 80.0) {
      LatLng nextPoint = _liveRoutePoints[1];
      if (_liveRoutePoints.length > 2 &&
          RideEtaCalculator.dist(courierPos, nextPoint) < 1.5) {
        nextPoint = _liveRoutePoints[2];
      }
      return _calculateBearing(courierPos, nextPoint);
    }
    return (_courierHeading % 360.0 + 360.0) % 360.0;
  }

  void _handleIncomingRealtimeStatus(
    String orderId,
    RealtimeRideStatusEvent event,
  ) {
    if (!mounted || !_matchesOrderId(event.rideId, orderId)) return;
    final normalizedStatus = event.status.toUpperCase().trim();
    if (normalizedStatus.isEmpty) return;
    final previousStatus = _createdOrder?.status.toUpperCase().trim() ?? '';
    final hadAssignedDriver = _liveDriver != null ||
        _createdOrder?.driver != null ||
        (_createdOrder?.trackingStep ?? 1) >= 2;

    final isCancelStatus = normalizedStatus.contains('CANCEL') ||
        normalizedStatus.contains('REJECT') ||
        normalizedStatus.contains('DECLIN') ||
        normalizedStatus.contains('ABORT') ||
        normalizedStatus == 'NO_DRIVER' ||
        normalizedStatus == 'NO_SHOW' ||
        normalizedStatus == 'EXPIRED';
    final isNoDriverOrExpired =
        normalizedStatus == 'NO_DRIVER' || normalizedStatus == 'EXPIRED';
    final isBackToSearching = normalizedStatus == 'SEARCHING' &&
        event.driver == null &&
        hadAssignedDriver;
    // Lorsqu'un chauffeur qui avait accepté annule depuis son app, le backend remet la livraison
    // en recherche (SEARCHING) : basculer directement et fluidement sur l'étape Recherche
    // sans flasher le modal "Commande annulée / Terminer".
    final isDriverCancelToSearch = isCancelStatus &&
        !isNoDriverOrExpired &&
        hadAssignedDriver &&
        !_isUserCancelling;

    debugPrint(
      '[DeliveryWS] 📥 Statut reçu pour $orderId: $normalizedStatus '
      '(prev=$previousStatus, driver=${event.driver?.name}, reason=${event.cancellationReason})',
    );

    // 1. Chauffeur a annulé -> retour fluide et immédiat sur l'étape Recherche (zéro flash annulé/terminé)
    if (isBackToSearching || isDriverCancelToSearch) {
      _lastDriverRequeueAt = DateTime.now();
      _deliveryBloc.add(
        const DeliveryRealtimeStatusReceived(
          status: 'SEARCHING',
          driver: null,
        ),
      );
      setState(() {
        _isTrackingCancelled = false;
        _liveDriver = null;
        _courierLocation = null;
        _courierHeading = 0.0;
        _liveEtaMinutes = null;
        _liveRoutePoints = const [];
        _liveRouteTraffic = const [];
        _hasBackendLiveRoute = false;
        _liveRouteVersion = 0;
        if (_createdOrder != null) {
          _createdOrder = _createdOrder!.copyWith(
            status: 'SEARCHING',
            clearDriver: true,
          );
        }
      });
      _updateMapMarkers();
      _refreshPickupMarkerEta();
      _requestNearbyDeliveryDrivers(force: true);
      // Une seule vérification ponctuelle GET /v1/deliveries/{id} pour confirmer l'état serveur
      _deliveryBloc.add(DeliveryDetailsRequested(orderId));
      if (previousStatus != 'SEARCHING') {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Le coursier a annulé. Recherche d\'un autre coursier en cours...',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600),
              ),
              backgroundColor: AppColors.slateDark,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          );
      }
      return;
    }

    // 2. Annulation reçue via WebSocket/FCM (hors NO_DRIVER/EXPIRED et hors annulation client) :
    // Si un chauffeur vient d'être désassigné (SEARCHING déjà appliqué juste avant que le push FCM
    // ou l'événement driver.cancelled n'arrive), on ignore ce doublon pour ne JAMAIS flasher
    // "Commande annulée" avant de revenir sur "Recherche".
    // Sinon, on vérifie ponctuellement auprès du serveur (GET /v1/deliveries/{id}) avant d'afficher
    // "Commande annulée".
    if (isCancelStatus && !isNoDriverOrExpired && !_isUserCancelling) {
      final isRecentDriverRequeue = _lastDriverRequeueAt != null &&
          DateTime.now().difference(_lastDriverRequeueAt!).inSeconds < 15;
      if (isRecentDriverRequeue) {
        debugPrint(
          '[DeliveryWS] ℹ️ Événement $normalizedStatus ignoré (retour en recherche suite à annulation chauffeur déjà appliqué)',
        );
        return;
      }
      _deliveryBloc.add(DeliveryDetailsRequested(orderId));
      return;
    }

    _deliveryBloc.add(
      DeliveryRealtimeStatusReceived(
        status: normalizedStatus,
        driver: event.driver,
        cancelReason: event.cancellationReason,
      ),
    );

    // 3. Annulation définitive (NO_DRIVER / EXPIRED / annulation client)
    if (isCancelStatus) {
      final clearPreviousDriver = isNoDriverOrExpired ||
          normalizedStatus == 'CANCELLED_BY_DRIVER' ||
          normalizedStatus == 'DRIVER_CANCELLED' ||
          event.cancelledBy?.toUpperCase() == 'DRIVER';
      setState(() {
        _isTrackingCancelled = true;
        if (clearPreviousDriver) {
          _liveDriver = null;
          _liveEtaMinutes = null;
          _courierHeading = 0.0;
        }
        _courierLocation = null;
        _liveRoutePoints = const [];
        _liveRouteTraffic = const [];
        _hasBackendLiveRoute = false;
        if (_createdOrder != null) {
          _createdOrder = _createdOrder!.copyWith(
            status: normalizedStatus,
            clearDriver: clearPreviousDriver,
            cancelReason: event.cancellationReason ?? _createdOrder!.cancelReason,
          );
        }
      });
      _updateMapMarkers();
      // Une seule hydratation ponctuelle GET /v1/deliveries/{id} (frais/remboursement/motif)
      _deliveryBloc.add(DeliveryDetailsRequested(orderId));
      return;
    }

    // Extraire un éventuel tracé live (route.polyline) attaché à l'événement statut
    Map<String, dynamic>? rawRoute;
    if (event.raw['route'] is Map) {
      rawRoute = Map<String, dynamic>.from(event.raw['route'] as Map);
    } else if (event.raw['ride'] is Map &&
        (event.raw['ride'] as Map)['route'] is Map) {
      rawRoute = Map<String, dynamic>.from(
        (event.raw['ride'] as Map)['route'] as Map,
      );
    }
    final statusPolylineStr = (rawRoute?['polyline'] as String?) ?? '';
    final statusRoutePts = statusPolylineStr.isNotEmpty
        ? RouteService.decodePolyline(statusPolylineStr)
        : const <LatLng>[];
    final statusTraffic = (rawRoute?['traffic'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => TrafficSegmentModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final isStartingDropoffPhase = (normalizedStatus == 'IN_PROGRESS' ||
            normalizedStatus == 'STARTED' ||
            normalizedStatus == 'PICKED_UP') &&
        previousStatus != normalizedStatus;

    if (statusRoutePts.length >= 2) {
      setState(() {
        _liveRouteVersion++;
        _lastLiveRouteUpdateTime = DateTime.now();
        _liveRoutePoints = statusRoutePts;
        if (statusTraffic.isNotEmpty) {
          _liveRouteTraffic = statusTraffic;
        }
        _hasBackendLiveRoute = true;
        _setRoutePolyline(_liveRoutePoints, _liveRouteTraffic);
      });
      _updateMapMarkers();
    } else if (isStartingDropoffPhase) {
      // Transition approche -> trajet vers destination : purger l'ancien tracé d'approche
      setState(() {
        _liveRoutePoints = const [];
        _liveRouteTraffic = const [];
        _hasBackendLiveRoute = false;
        _liveRouteVersion = 0;
      });
      _updateMapMarkers();
    }

    if (event.driver != null) {
      final driver = _mergeLiveDriver(event.driver!, _liveDriver);
      final hasCoords = driver.currentLocation.latitude != 0.0 &&
          driver.currentLocation.longitude != 0.0;
      setState(() {
        _liveDriver = driver;
        if (driver.etaMinutes > 0) {
          _liveEtaMinutes = driver.etaMinutes;
        }
        if (hasCoords) {
          _courierLocation = driver.currentLocation;
          if (driver.heading != null) {
            _courierHeading = driver.heading!;
          }
        }
      });
      _loadCourierMarkerIconIfNeeded();
      unawaited(
        DriverAvatarHelper.preloadAndPrecache(
          mounted ? context : null,
          photoUrl: driver.photoUrl,
          rideId: orderId,
        ),
      );
      if (hasCoords) {
        _updateMapMarkers();
      }
      _refreshPickupMarkerEta();
    }

    // Hydratation ponctuelle GET /v1/deliveries/current (ou /{id}) lors des transitions majeures
    // pour synchroniser la polyline officielle backend (APPROACH -> TRIP avec arrêts) et le coursier.
    final isAssignedStatus = normalizedStatus == 'ACCEPTED' ||
        normalizedStatus == 'DRIVER_ACCEPTED' ||
        normalizedStatus == 'DRIVER_ASSIGNED' ||
        normalizedStatus == 'DRIVER_ARRIVED' ||
        normalizedStatus == 'IN_PROGRESS';
    if (isAssignedStatus) {
      _deliveryBloc.add(const DeliveryCurrentRequested());
    } else if (normalizedStatus == 'COMPLETED') {
      _deliveryBloc.add(DeliveryDetailsRequested(orderId));
    }
  }

  void _subscribeToDeliveryWebSocket(String orderId) {
    _unsubscribeDeliveryWebSocket();
    _subscribedDeliveryId = orderId;

    final realtime = RealtimeService();
    realtime.connect();
    realtime.joinRide(orderId);

    // 1. Statuts temps réel (WebSocket + relai FCM foreground)
    _wsStatusSub = realtime.rideStatusStream.listen((event) {
      _handleIncomingRealtimeStatus(orderId, event);
    });

    // Rejouer immédiatement le dernier événement en cache s'il concerne déjà cette livraison
    // (ex: NO_DRIVER / ACCEPTED arrivé pendant le retour de navigation ou paiement Wave)
    final cachedEvent = realtime.lastRideStatusEvent;
    if (cachedEvent != null &&
        cachedEvent.rideId.isNotEmpty &&
        _matchesOrderId(cachedEvent.rideId, orderId) &&
        cachedEvent.status.isNotEmpty &&
        cachedEvent.status.toUpperCase() != _createdOrder?.status.toUpperCase()) {
      _handleIncomingRealtimeStatus(orderId, cachedEvent);
    }

    // 2. Position GPS temps réel du coursier + polyline restante + cap direct backend (zéro animation côté front)
    _wsLocationSub = realtime.driverLocationStream.listen((event) {
      if (!mounted || !_matchesLocationEvent(event, orderId)) return;
      final hasCoords =
          event.location.latitude != 0.0 && event.location.longitude != 0.0;
      if (!hasCoords &&
          event.remainingPoints.length < 2 &&
          event.etaS == null &&
          event.etaMinutes == null) {
        return;
      }

      final isOlderVersion =
          event.version > 0 && event.version < _liveRouteVersion;

      setState(() {
        _lastLiveUpdateTime = DateTime.now();
        if (hasCoords) {
          _courierLocation = event.location;
          // Cap backend conservé tel quel (sans remise à zéro si absent d'un paquet)
          _courierHeading = event.heading ?? _courierHeading;
        }
        if (event.etaS != null && event.etaS! > 0) {
          _liveEtaMinutes = (event.etaS! / 60.0).ceil();
        } else if (event.etaMinutes != null && event.etaMinutes! > 0) {
          _liveEtaMinutes = event.etaMinutes;
        }
        if (event.remainingPoints.length >= 2 && !isOlderVersion) {
          _liveRoutePoints = List<LatLng>.from(event.remainingPoints);
          _hasBackendLiveRoute = true;
          if (event.traffic.isNotEmpty) {
            _liveRouteTraffic = event.traffic;
          }
          _setRoutePolyline(_liveRoutePoints, _liveRouteTraffic);
        } else if (event.traffic.isNotEmpty) {
          _liveRouteTraffic = event.traffic;
          final activePts = _hasBackendLiveRoute && _liveRoutePoints.length >= 2
              ? _liveRoutePoints
              : (_createdOrder?.plannedPolylinePoints ?? const <LatLng>[]);
          if (activePts.length >= 2) {
            _setRoutePolyline(activePts, _liveRouteTraffic);
          }
        }
      });

      if (hasCoords || event.remainingPoints.length >= 2) {
        _loadCourierMarkerIconIfNeeded();
        _updateMapMarkers();
      }
      if ((event.etaS != null && event.etaS! > 0) ||
          (event.etaMinutes != null && event.etaMinutes! > 0)) {
        _refreshPickupMarkerEta();
      }
    });

    // 3. Mises à jour dynamiques de l'itinéraire et du trafic (recalcul backend)
    _wsRouteSub = realtime.rideRouteStream.listen((event) {
      if (!mounted || !_matchesOrderId(event.rideId, orderId)) return;
      if (event.points.length >= 2) {
        if (event.version > _liveRouteVersion) {
          _liveRouteVersion = event.version;
        }
        _lastLiveRouteUpdateTime = DateTime.now();
        _deliveryBloc.add(
          DeliveryRealtimeRouteReceived(
            points: event.points,
            traffic: event.traffic,
          ),
        );
        setState(() {
          _liveRoutePoints = List<LatLng>.from(event.points);
          if (event.traffic.isNotEmpty) {
            _liveRouteTraffic = event.traffic;
          }
          _hasBackendLiveRoute = true;
          _setRoutePolyline(_liveRoutePoints, _liveRouteTraffic);
        });
        _updateMapMarkers();
      }
    });

    // 4. Mises à jour ETA temps réel (ride.eta)
    _wsEtaSub = realtime.rideEtaStream.listen((event) {
      if (!mounted || !_matchesOrderId(event.rideId, orderId)) return;
      if (event.etaMinutes > 0) {
        setState(() {
          _liveEtaMinutes = event.etaMinutes;
        });
        _refreshPickupMarkerEta();
      }
    });

    // 5. Reconnexion WebSocket : une seule synchronisation ponctuelle (zéro polling)
    _wsReconnectSub = realtime.onReconnect.listen((_) {
      if (!mounted || _createdOrder == null || !_createdOrder!.isActive) return;
      _onNetworkRestored();
    });

    // 6. Surveillance connectivité réseau pendant la livraison active (identique aux courses VTC)
    _wsConnectionStatusSub = realtime.statusStream.listen((connStatus) {
      if (!mounted || _createdOrder == null || !_createdOrder!.isActive) return;
      if (connStatus == RealtimeConnectionStatus.connected) {
        if (_isOffline) {
          _onNetworkRestored();
        } else {
          _consecutiveOfflineFailures = 0;
        }
      } else if (connStatus == RealtimeConnectionStatus.disconnected ||
          connStatus == RealtimeConnectionStatus.error) {
        _checkDeliveryConnectivity(immediateOnDrop: true);
      }
    });
    _startOfflineMonitor();
  }

  void _startOfflineMonitor() {
    _offlineMonitorTimer?.cancel();
    _offlineMonitorTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _checkDeliveryConnectivity(),
    );
  }

  void _stopOfflineMonitor() {
    _offlineMonitorTimer?.cancel();
    _offlineMonitorTimer = null;
    _consecutiveOfflineFailures = 0;
    if (_isOffline && mounted) {
      setState(() => _isOffline = false);
    } else {
      _isOffline = false;
    }
  }

  Future<void> _checkDeliveryConnectivity({bool immediateOnDrop = false}) async {
    if (!mounted ||
        _isCheckingConnectivity ||
        !_isOrderTracking ||
        _createdOrder == null ||
        !_createdOrder!.isActive) {
      return;
    }
    _isCheckingConnectivity = true;
    try {
      final isSocketConnected = RealtimeService().isConnected;
      final online =
          isSocketConnected || await NetworkConnectivityService.isConnected;
      if (!mounted) return;
      if (!online) {
        _consecutiveOfflineFailures++;
        final threshold = immediateOnDrop ? 1 : 2;
        if (_consecutiveOfflineFailures >= threshold && !_isOffline) {
          setState(() => _isOffline = true);
        }
      } else {
        _consecutiveOfflineFailures = 0;
        if (_isOffline) {
          await _onNetworkRestored();
        }
      }
    } finally {
      _isCheckingConnectivity = false;
    }
  }

  Future<void> _onNetworkRestored() async {
    if (!mounted) return;
    _consecutiveOfflineFailures = 0;
    NetworkConnectivityService.markOnline();
    if (_isOffline) {
      setState(() => _isOffline = false);
    }
    final order = _createdOrder;
    if (order == null || !order.isActive) return;
    RealtimeService().connect();
    RealtimeService().joinRide(order.id);
    // Une seule resynchronisation ponctuelle GET /v1/deliveries/{id} au retour du réseau
    _deliveryBloc.add(DeliveryDetailsRequested(order.id));
  }

  /// Détermine si la livraison en cours est assurée en voiture (`assets/icons/carmarker.svg`)
  /// ou en moto (`assets/images/livreur.png`) à partir du véhicule du coursier, de la catégorie
  /// de la commande (`EXPRESS_CAR` / `Express Voiture`) ou de l'option sélectionnée.
  bool get _isCurrentDeliveryCar {
    final driverVehicleType =
        (_liveDriver?.vehicleType ?? _createdOrder?.driver?.vehicleType ?? '')
            .toUpperCase()
            .trim();
    if (driverVehicleType == 'CAR' || driverVehicleType.contains('VOITURE')) {
      return true;
    }
    if (driverVehicleType == 'MOTO' ||
        driverVehicleType == 'BIKE' ||
        driverVehicleType == 'SCOOTER') {
      return false;
    }
    final orderCategory = (_createdOrder?.category ?? '').toUpperCase().trim();
    final orderCategoryName =
        (_createdOrder?.categoryName ?? '').toLowerCase().trim();
    if (orderCategory.contains('CAR') ||
        orderCategoryName.contains('voiture') ||
        orderCategoryName.contains('car')) {
      return true;
    }
    if (orderCategory.isNotEmpty) {
      return false;
    }
    return _selectedDeliveryType == 'cargo';
  }

  Future<void> _loadCourierMarkerIconIfNeeded() async {
    final isCarOrder = _isCurrentDeliveryCar;
    final cached = isCarOrder ? _deliveryCarMarkerIcon : _deliveryMotoMarkerIcon;
    if (cached != null) {
      if (_courierMarkerIcon != cached && mounted) {
        setState(() => _courierMarkerIcon = cached);
        _updateMapMarkers();
      }
      return;
    }
    try {
      final icon = isCarOrder
          ? await MapMarkerHelper.getDeliveryCourierCarMarker()
          : await MapMarkerHelper.getDeliveryCourierMotoMarker();
      if (mounted) {
        setState(() {
          if (isCarOrder) {
            _deliveryCarMarkerIcon = icon;
          } else {
            _deliveryMotoMarkerIcon = icon;
          }
          _courierMarkerIcon = icon;
        });
        _updateMapMarkers();
      }
    } catch (_) {}
  }

  void _unsubscribeDeliveryWebSocket() {
    _wsStatusSub?.cancel();
    _wsLocationSub?.cancel();
    _wsRouteSub?.cancel();
    _wsEtaSub?.cancel();
    _wsReconnectSub?.cancel();
    _wsConnectionStatusSub?.cancel();
    _wsStatusSub = null;
    _wsLocationSub = null;
    _wsRouteSub = null;
    _wsEtaSub = null;
    _wsReconnectSub = null;
    _wsConnectionStatusSub = null;
    _subscribedDeliveryId = null;
    _stopOfflineMonitor();
  }

  /// Annule la livraison en cours via POST /v1/deliveries/{id}/cancel (via DeliveryBloc).
  Future<DeliveryCancelResultModel?> _cancelActiveDelivery(String reason) async {
    final orderId = _createdOrder?.id ?? '';
    if (orderId.isEmpty) return null;

    _isUserCancelling = true;
    try {
      final nextStateFuture = _deliveryBloc.stream.firstWhere(
        (s) =>
            !s.isCancellingDelivery &&
            (s.cancelResult != null || s.cancelError != null),
      );

      _deliveryBloc.add(
        DeliveryCancelRequested(
          deliveryId: orderId,
          reason: reason,
        ),
      );

      final resultState = await nextStateFuture.timeout(
        const Duration(seconds: 15),
      );

      if (resultState.cancelError != null &&
          resultState.cancelError!.isNotEmpty) {
        // Vérifie ponctuellement l'état réel sur le serveur : si la livraison est déjà
        // passée en NO_DRIVER / CANCELLED / COMPLETED, on synchronise le modal immédiatement.
        try {
          final refreshed =
              await _deliveryBloc.repository.getDeliveryDetails(orderId);
          if (refreshed.isCancelled || refreshed.isCompleted) {
            _deliveryBloc.add(DeliveryActiveOrderSeeded(refreshed));
            _unsubscribeDeliveryWebSocket();
            return DeliveryCancelResultModel(
              status: refreshed.status,
              cancelFee: refreshed.cancelFee,
              refundAmount: refreshed.refundAmount,
              reason: refreshed.cancelReason ?? reason,
              updatedOrder: refreshed,
            );
          }
        } catch (_) {}

        throw DeliveryApiException(
          code: 'CANCEL_FAILED',
          message: resultState.cancelError!,
        );
      }

      _unsubscribeDeliveryWebSocket();
      return resultState.cancelResult;
    } finally {
      _isUserCancelling = false;
    }
  }

  void _requestNearbyDeliveryDrivers({bool force = false}) {
    // Tant qu'aucun coursier n'est assigné (avant destination, devis ou recherche), on charge les livreurs en ligne
    if (_courierLocation != null || _liveDriver != null) return;
    if (!force &&
        _lastNearbyFetchOrigin != null &&
        (_lastNearbyFetchOrigin!.latitude - _pickupLocation.latitude).abs() <
            0.0012 &&
        (_lastNearbyFetchOrigin!.longitude - _pickupLocation.longitude).abs() <
            0.0012) {
      return;
    }
    _lastNearbyFetchOrigin = _pickupLocation;
    _deliveryBloc.add(
      DeliveryNearbyDriversRequested(
        lat: _pickupLocation.latitude,
        lng: _pickupLocation.longitude,
      ),
    );
  }

  void _requestDeliveryQuote() {
    if (_destinationLocation == null) return;
    final intermediateStops = _deliveryStops.length > 1
        ? _deliveryStops.sublist(0, _deliveryStops.length - 1)
        : const <DeliveryStopPoint>[];
    _deliveryBloc.add(
      DeliveryQuoteRequested(
        pickup: _pickupLocation,
        dropoff: _destinationLocation!,
        pickupAddress: _pickupAddress,
        dropoffAddress: _destinationAddress,
        stops: intermediateStops,
      ),
    );
    _requestNearbyDeliveryDrivers();
  }

  /// Vraie durée estimée en minutes renvoyée par le backend (WebSocket / devis / livreurs proches / commande).
  /// Retourne null tant qu'aucune donnée backend n'est disponible (jamais un faux "~9 min").
  int? get _resolvedPickupEtaMinutes {
    if (_liveEtaMinutes != null && _liveEtaMinutes! > 0) {
      return _liveEtaMinutes;
    }
    if (_liveDriver != null && _liveDriver!.etaMinutes > 0) {
      return _liveDriver!.etaMinutes;
    }
    final activeOpt = _activeQuote?.optionFor(_selectedDeliveryType);
    if (activeOpt?.pickupEtaS != null && activeOpt!.pickupEtaS! > 0) {
      return (activeOpt.pickupEtaS! / 60.0).ceil();
    }
    final nearbyEtaS = _nearbyDrivers?.categoryFor(_selectedDeliveryType)?.etaS;
    if (nearbyEtaS != null && nearbyEtaS > 0) {
      return (nearbyEtaS / 60.0).ceil();
    }
    final orderDurationS = _createdOrder?.durationS ?? 0;
    if (orderDurationS > 0) {
      return (orderDurationS / 60.0).ceil().clamp(1, 240);
    }
    final quoteMin = _activeQuote?.durationMinutes ?? 0;
    if (quoteMin > 0) {
      return quoteMin;
    }
    return null;
  }

  String get _pickupMarkerEtaText {
    final etaMin = _resolvedPickupEtaMinutes;
    return (etaMin != null && etaMin > 0) ? '~$etaMin min' : '';
  }

  Future<void> _refreshPickupMarkerEta() async {
    final nextEtaText = _pickupMarkerEtaText;
    if (nextEtaText == _lastRenderedPickupMarkerEta) return;
    _lastRenderedPickupMarkerEta = nextEtaText;
    try {
      final pickupIcon = await MapMarkerHelper.getDeliveryPickupMarker(
        eta: nextEtaText,
      );
      if (mounted) {
        setState(() {
          _pickupMarkerIcon = pickupIcon;
        });
        _updateMapMarkers();
      }
    } catch (_) {}
  }

  String _formatOptionDuration(
    DeliveryOptionModel? option,
    String deliveryType,
    String fallback,
  ) {
    final etaS = option?.pickupEtaS;
    if (etaS != null && etaS > 0) {
      return '${(etaS / 60.0).ceil()} min.';
    }
    final nearbyEtaS = _nearbyDrivers?.categoryFor(deliveryType)?.etaS;
    if (nearbyEtaS != null && nearbyEtaS > 0) {
      return '${(nearbyEtaS / 60.0).ceil()} min.';
    }
    final durMin = _activeQuote?.durationMinutes ?? 0;
    if (durMin > 0) {
      return '$durMin min.';
    }
    return fallback;
  }

  String _formatPaymentLabel(String? method) {
    switch (method?.toUpperCase().trim()) {
      case 'WAVE':
        return 'Wave';
      case 'ORANGE_MONEY':
      case 'OM':
        return 'Orange Money';
      case 'CASH':
      default:
        return 'Espèces';
    }
  }

  void _onSheetSizeChanged() {
    if (!mounted || !_sheetController.isAttached) return;
    final size = _sheetController.size;
    if ((size - _currentSheetSize).abs() <= 0.005) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _currentSheetSize = size;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {
        _currentSheetSize = size;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed &&
        mounted &&
        _isOrderTracking &&
        _createdOrder != null &&
        _createdOrder!.isActive) {
      final orderId = _createdOrder!.id;
      NetworkConnectivityService.isConnected.then((online) {
        if (!mounted) return;
        if (online) {
          _onNetworkRestored();
        } else {
          setState(() => _isOffline = true);
        }
      });
      RealtimeService().connect();
      RealtimeService().joinRide(orderId);
      // Synchronisation ponctuelle au retour d'arrière-plan (aucun polling)
      _deliveryBloc.add(DeliveryDetailsRequested(orderId));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unsubscribeDeliveryWebSocket();
    _deliveryBlocSub?.cancel();
    if (_ownsDeliveryBloc) {
      _deliveryBloc.close();
    }
    _sheetController.removeListener(_onSheetSizeChanged);
    _sheetController.dispose();
    _geocodeDebounceTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadMarkerIcons() async {
    BitmapDescriptor? pickupIcon;
    BitmapDescriptor? flagIcon;
    BitmapDescriptor? motoIcon;
    BitmapDescriptor? carIcon;

    try {
      final initialEta = _pickupMarkerEtaText;
      _lastRenderedPickupMarkerEta = initialEta;
      pickupIcon = await MapMarkerHelper.getDeliveryPickupMarker(eta: initialEta);
    } catch (_) {
      try {
        pickupIcon = await MapMarkerHelper.getDeparturePinMarker();
      } catch (_) {}
    }

    try {
      flagIcon = await MapMarkerHelper.getSvgDestinationFlagMarker();
    } catch (_) {
      try {
        flagIcon = await MapMarkerHelper.getDestinationPinMarker();
      } catch (_) {}
    }

    try {
      motoIcon = await MapMarkerHelper.getDeliveryCourierMotoMarker();
    } catch (_) {}

    try {
      carIcon = await MapMarkerHelper.getDeliveryCourierCarMarker();
    } catch (_) {}

    final stopIcons = <int, BitmapDescriptor>{};
    for (int i = 1; i <= 5; i++) {
      try {
        stopIcons[i] =
            await MapMarkerHelper.getDeliveryRouteDestinationMarker(stopNumber: i);
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        if (pickupIcon != null) _pickupMarkerIcon = pickupIcon;
        if (flagIcon != null) _destinationFlagIcon = flagIcon;
        if (motoIcon != null) _deliveryMotoMarkerIcon = motoIcon;
        if (carIcon != null) _deliveryCarMarkerIcon = carIcon;
        if (stopIcons.isNotEmpty) {
          _stopMarkerIcons
            ..clear()
            ..addAll(stopIcons);
        }
        final preferred = _isCurrentDeliveryCar
            ? (_deliveryCarMarkerIcon ?? carIcon)
            : (_deliveryMotoMarkerIcon ?? motoIcon);
        if (preferred != null) _courierMarkerIcon = preferred;
      });
      _updateMapMarkers();
    }
  }

  void _updateMapMarkers({bool refitCamera = false}) {
    final newMarkers = <Marker>{};

    // Livreurs en ligne réels autour du point de départ (GET /v1/drivers/nearby/deliveries)
    // Visibles avant le choix de destination, pendant le devis ET pendant la recherche tant qu'aucun coursier n'est assigné.
    // Aucun faux marqueur n'est affiché si l'API renvoie 0 livreur (count: 0).
    if (_courierLocation == null && _liveDriver == null) {
      final nearbyVehicles =
          _nearbyDrivers?.vehiclesFor(_selectedDeliveryType) ?? const [];
      for (final vehicle in nearbyVehicles) {
        final markerIcon = vehicle.isCar
            ? _deliveryCarMarkerIcon
            : _deliveryMotoMarkerIcon;
        if (markerIcon == null) continue;
        newMarkers.add(
          Marker(
            markerId: MarkerId(
              'delivery_nearby_${vehicle.vehicleType.toLowerCase()}_${vehicle.id}',
            ),
            position: vehicle.position,
            icon: markerIcon,
            rotation: vehicle.heading,
            anchor: const Offset(0.5, 0.5),
            flat: true,
            zIndexInt: 6,
          ),
        );
      }
    }

    if (_destinationLocation != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('delivery_pickup_marker'),
          position: _pickupLocation,
          icon: _pickupMarkerIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          anchor: const Offset(0.5, 1.0),
          zIndexInt: 12,
          infoWindow: InfoWindow(
            title: 'Prise en charge',
            snippet: _pickupAddress,
          ),
        ),
      );

      if (_isOrderTracking) {
        final trackingStops = _effectiveTrackingStops;
        for (int i = 0; i < trackingStops.length; i++) {
          final stop = trackingStops[i];
          if (stop.lat == 0 && stop.lng == 0) continue;
          final number = i + 1;
          newMarkers.add(
            Marker(
              markerId: MarkerId('delivery_stop_marker_$number'),
              position: LatLng(stop.lat, stop.lng),
              icon: _stopMarkerIcons[number] ??
                  BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueOrange,
                  ),
              anchor: const Offset(0.5, 0.95),
              zIndexInt: 15,
              infoWindow: InfoWindow(
                title: 'Arrêt $number',
                snippet: stop.address,
              ),
            ),
          );
        }
        newMarkers.add(
          Marker(
            markerId: const MarkerId('delivery_destination_marker'),
            position: _destinationLocation!,
            icon: _destinationFlagIcon ??
                BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            anchor: const Offset(0.5, 1.0),
            zIndexInt: 12,
            infoWindow: InfoWindow(
              title: 'Adresse de livraison',
              snippet: _destinationAddress ?? '',
            ),
          ),
        );
      } else if (_deliveryStops.length > 1) {
        final intermediateCount = _deliveryStops.length - 1;
        for (int i = 0; i < intermediateCount; i++) {
          final stop = _deliveryStops[i];
          final number = i + 1;
          newMarkers.add(
            Marker(
              markerId: MarkerId('delivery_stop_marker_$number'),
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
        final finalDest = _deliveryStops.last;
        newMarkers.add(
          Marker(
            markerId: const MarkerId('delivery_destination_marker'),
            position: finalDest.location,
            icon: _destinationFlagIcon ??
                BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            anchor: const Offset(0.5, 1.0),
            zIndexInt: 12,
            infoWindow: InfoWindow(
              title: 'Adresse de livraison',
              snippet: finalDest.address,
            ),
          ),
        );
      } else {
        newMarkers.add(
          Marker(
            markerId: const MarkerId('delivery_destination_marker'),
            position: _destinationLocation!,
            icon: _destinationFlagIcon ??
                BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            anchor: const Offset(0.5, 1.0),
            zIndexInt: 12,
            infoWindow: InfoWindow(
              title: 'Adresse de livraison',
              snippet: _destinationAddress ?? '',
            ),
          ),
        );
      }

      final effectiveCourierPos = _getEffectiveCourierMarkerPosition();
      if (effectiveCourierPos != null) {
        final preferredCourierIcon = _isCurrentDeliveryCar
            ? _deliveryCarMarkerIcon
            : _deliveryMotoMarkerIcon;
        final effectiveCourierIcon = preferredCourierIcon ??
            _courierMarkerIcon ??
            BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure);
        newMarkers.add(
          Marker(
            markerId: const MarkerId('delivery_courier_marker'),
            position: effectiveCourierPos,
            icon: effectiveCourierIcon,
            rotation: _getCourierMarkerRotation(effectiveCourierPos),
            anchor: const Offset(0.5, 0.5),
            flat: true,
            zIndexInt: 10,
          ),
        );
      }

      // Priorité absolue au tracé officiel renvoyé par le backend :
      // 1. WebSocket live (driver.location / ride.route)
      // 2. Commande créée (plannedPolyline incluant les arrêts)
      // 3. Devis officiel POST /v1/deliveries/quote (polyline incluant les arrêts)
      // 4. Fallback local multi-arrêts uniquement si le backend n'a pas encore renvoyé de polyline
      if (_hasBackendLiveRoute && _liveRoutePoints.length >= 2) {
        _setRoutePolyline(_liveRoutePoints, _liveRouteTraffic);
      } else if (_createdOrder != null &&
          _createdOrder!.plannedPolylinePoints.length >= 2) {
        _setRoutePolyline(
          _createdOrder!.plannedPolylinePoints,
          _createdOrder!.plannedTraffic,
        );
      } else if (_activeQuote != null &&
          _activeQuote!.polylinePoints.length >= 2) {
        _setRoutePolyline(_activeQuote!.polylinePoints, _activeQuote!.traffic);
      } else if (_deliveryStops.length > 1 &&
          _multiStopPolylinePoints.length >= 2) {
        _setRoutePolyline(_multiStopPolylinePoints, const []);
      } else {
        // Ne jamais tracer de ligne droite à vol d'oiseau : on attend le vrai polyline du backend (POST /v1/deliveries/quote)
        _polylines.clear();
      }
      if (refitCamera) {
        _fitMapToBounds();
      }
    } else {
      _polylines.clear();
    }

    setState(() {
      _markers.clear();
      _markers.addAll(newMarkers);
    });
  }

  Future<void> _fetchRoutePolyline() async {
    if (_destinationLocation == null) return;
    final origin = _pickupLocation;
    final destination = _destinationLocation!;

    try {
      final route = await _routeService.getRoute(
        origin: origin,
        destination: destination,
      );
      if (route.polylinePoints.isNotEmpty && mounted) {
        // Ne pas écraser une polyline officielle renvoyée par le backend (POST /v1/deliveries/quote)
        if (_activeQuote != null && _activeQuote!.polylinePoints.length >= 2) {
          return;
        }
        if (_destinationLocation == destination && _pickupLocation == origin) {
          setState(() {
            _polylines.clear();
            _polylines.add(
              Polyline(
                polylineId: const PolylineId('delivery_route_line'),
                points: route.polylinePoints,
                color: AppColors.greenVibrant, // Vert suivant les vraies routes
                width: 5,
                jointType: JointType.round,
                startCap: Cap.roundCap,
                endCap: Cap.roundCap,
              ),
            );
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _updatePickupLocation(LatLng newPos) async {
    setState(() {
      _pickupLocation = newPos;
    });
    _updateMapMarkers();
    _requestNearbyDeliveryDrivers();

    _geocodeDebounceTimer?.cancel();
    final seq = ++_pickupGeocodeSeq;
    _geocodeDebounceTimer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final result = await _placesService.reverseGeocode(
          newPos.latitude,
          newPos.longitude,
        );
        if (mounted && seq == _pickupGeocodeSeq) {
          setState(() {
            _pickupAddress = result.mainText.isNotEmpty
                ? result.mainText
                : result.fullAddress;
          });
          _updateMapMarkers();
        }
      } catch (_) {}
    });
  }

  void _fitMapToBounds() {
    if (_destinationLocation == null || _mapController == null) return;

    double south =
        math.min(_pickupLocation.latitude, _destinationLocation!.latitude);
    double north =
        math.max(_pickupLocation.latitude, _destinationLocation!.latitude);
    double west =
        math.min(_pickupLocation.longitude, _destinationLocation!.longitude);
    double east =
        math.max(_pickupLocation.longitude, _destinationLocation!.longitude);

    if (_courierLocation != null) {
      if (_courierLocation!.latitude < south) south = _courierLocation!.latitude;
      if (_courierLocation!.latitude > north) north = _courierLocation!.latitude;
      if (_courierLocation!.longitude < west) west = _courierLocation!.longitude;
      if (_courierLocation!.longitude > east) east = _courierLocation!.longitude;
    }

    for (final stop in _deliveryStops) {
      if (stop.location.latitude < south) south = stop.location.latitude;
      if (stop.location.latitude > north) north = stop.location.latitude;
      if (stop.location.longitude < west) west = stop.location.longitude;
      if (stop.location.longitude > east) east = stop.location.longitude;
    }

    for (final stop in _effectiveTrackingStops) {
      if (stop.lat == 0 && stop.lng == 0) continue;
      if (stop.lat < south) south = stop.lat;
      if (stop.lat > north) north = stop.lat;
      if (stop.lng < west) west = stop.lng;
      if (stop.lng > east) east = stop.lng;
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
    // Compenser la hauteur du modal (55% de l'écran) pour que le tracé soit bien visible en haut
    final adjustedSouth = south - (latSpan > 0.0001 ? latSpan * 1.0 : 0.008);

    final bounds = LatLngBounds(
      southwest: LatLng(adjustedSouth, west),
      northeast: LatLng(north + (latSpan > 0.0001 ? latSpan * 0.15 : 0.002), east),
    );

    _mapController?.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 60),
    );
  }

  Future<void> _recenterOnUser() async {
    _userDraggedPickupMap = false;
    try {
      final currentPos = await _placesService.getCurrentCoordinates();
      if (currentPos != null && mounted) {
        await _updatePickupLocation(currentPos);
        _moveCameraProgrammatically(currentPos, zoom: 16.5);
      } else {
        _moveCameraProgrammatically(_pickupLocation, zoom: 16.5);
      }
    } catch (_) {
      _moveCameraProgrammatically(_pickupLocation, zoom: 16.5);
    }
  }

  /// Gestion du bouton flottant circulaire au-dessus du modal (identique aux courses Seddo)
  void _onFloatingCircularButtonTap() {
    if (_destinationLocation == null) {
      _recenterOnUser();
      return;
    }

    final nextMode = switch (_cameraMode) {
      DeliveryCameraMode.tripOverview => DeliveryCameraMode.destination,
      DeliveryCameraMode.destination => DeliveryCameraMode.departure,
      DeliveryCameraMode.departure => DeliveryCameraMode.tripOverview,
    };

    setState(() {
      _cameraMode = nextMode;
    });

    final controller = _mapController;
    if (controller == null) return;

    switch (nextMode) {
      case DeliveryCameraMode.destination:
        controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(target: _destinationLocation!, zoom: 16.5),
          ),
        );
        break;
      case DeliveryCameraMode.departure:
        controller.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(target: _pickupLocation, zoom: 16.5),
          ),
        );
        break;
      case DeliveryCameraMode.tripOverview:
        _fitMapToBounds();
        break;
    }
  }

  Widget _buildFloatingCircularIcon() {
    if (_destinationLocation == null) {
      // Pas de destination : flèche noire de navigation / recentrage GPS
      return const Icon(
        Icons.navigation_rounded,
        color: AppColors.darkMarker,
        size: 22,
      );
    }

    switch (_cameraMode) {
      case DeliveryCameraMode.tripOverview:
        // Affiche la vue globale -> le bouton propose d'aller à la destination (flag)
        return SvgPicture.asset(
          AppConstants.assetFlagIcon,
          width: 22,
          height: 22,
          colorFilter: const ColorFilter.mode(
            AppColors.darkMarker,
            BlendMode.srcIn,
          ),
        );
      case DeliveryCameraMode.destination:
        // Affiche la destination -> le bouton propose d'aller au départ
        return const Icon(
          Icons.hail_rounded,
          color: AppColors.darkMarker,
          size: 24,
        );
      case DeliveryCameraMode.departure:
        // Affiche le départ -> le bouton propose d'afficher tout le trajet
        return SvgPicture.asset(
          AppConstants.assetTripIcon,
          width: 24,
          height: 24,
          colorFilter: const ColorFilter.mode(
            AppColors.darkMarker,
            BlendMode.srcIn,
          ),
        );
    }
  }

  void _expandSheet() {
    if (_sheetController.isAttached) {
      _sheetController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _collapseSheet() {
    if (_sheetController.isAttached) {
      _sheetController.animateTo(
        _compactSheetSize,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _syncSheetHeightToDestination() {
    final target = _compactSheetSize;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_sheetController.isAttached &&
          (_currentSheetSize - target).abs() > 0.01 &&
          _currentSheetSize < 0.8) {
        _sheetController.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _fetchMultiStopPolyline() async {
    if (_deliveryStops.length <= 1) {
      if (_multiStopPolylinePoints.isNotEmpty) {
        setState(() => _multiStopPolylinePoints = const []);
        _updateMapMarkers();
      }
      return;
    }
    final version = ++_multiStopRouteVersion;
    final waypoints = <LatLng>[
      _pickupLocation,
      ..._deliveryStops.map((s) => s.location),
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
      if (!mounted || version != _multiStopRouteVersion) return;
      final combined = <LatLng>[];
      for (final leg in legs) {
        for (int idx = 0; idx < leg.polylinePoints.length; idx++) {
          if (idx == 0 && combined.isNotEmpty) continue;
          combined.add(leg.polylinePoints[idx]);
        }
      }
      if (combined.length >= 2) {
        // Ne jamais écraser le polyline officiel renvoyé par le backend (POST /v1/deliveries/quote)
        if (_activeQuote != null && _activeQuote!.polylinePoints.length >= 2) {
          return;
        }
        setState(() => _multiStopPolylinePoints = combined);
        _updateMapMarkers(refitCamera: true);
      }
    } catch (_) {}
  }

  void _syncStopsLocallyAndBloc(List<DeliveryStopPoint> stops) {
    final capped = stops.take(AppConstants.maxDeliveryStops).toList();
    setState(() {
      _deliveryStops = capped;
      _multiStopPolylinePoints = const [];
      _activeQuote = null;
      if (capped.isNotEmpty) {
        _destinationAddress = capped.last.address;
        _destinationLocation = capped.last.location;
        _destinationDetails = capped.last.details;
      }
    });
    _deliveryBloc.add(DeliveryStopsSynced(capped));
    _updateMapMarkers(refitCamera: true);
    _syncSheetHeightToDestination();
    _requestDeliveryQuote();
  }

  Future<void> _openDeliveryItineraryFromBooking() async {
    if (_destinationLocation == null || _destinationAddress == null) return;
    final initialStops = _deliveryStops.isNotEmpty
        ? _deliveryStops
        : [
            DeliveryStopPoint(
              id: 'delivery_stop_0',
              address: _destinationAddress!,
              location: _destinationLocation!,
              details: _destinationDetails,
            ),
          ];

    final result = await DeliveryItineraryPage.show(
      context,
      pickupLocation: _pickupLocation,
      pickupAddress: _pickupAddress,
      destinationLocation: _destinationLocation!,
      destinationAddress: _destinationAddress!,
      initialStops: initialStops,
      placesService: _placesService,
      backendPolylinePoints: _activeQuote?.polylinePoints,
      backendTraffic: _activeQuote?.traffic,
      deliveryBloc: _deliveryBloc,
    );

    if (result != null && mounted) {
      setState(() {
        _pickupAddress = result.pickupAddress;
        _pickupLocation = result.pickupLocation;
        _activeQuote = null;
      });
      final updatedStops = result.stops.isNotEmpty
          ? result.stops
          : [
              DeliveryStopPoint(
                id: 'delivery_stop_0',
                address: result.destinationAddress,
                location: result.destinationLocation,
              ),
            ];
      _syncStopsLocallyAndBloc(updatedStops);
    }
  }

  Future<void> _onAddStopCardTap({bool forceAdd = false}) async {
    // Si plusieurs arrêts existent déjà et qu'on touche la carte, ouvrir directement Itinéraire
    if (!forceAdd && _deliveryStops.length > 1) {
      await _openDeliveryItineraryFromBooking();
      return;
    }

    // Si la limite de 3 arrêts intermédiaires (+ destination finale) est atteinte, ouvrir Itinéraire
    if (_deliveryStops.length >= AppConstants.maxDeliveryStops) {
      await _openDeliveryItineraryFromBooking();
      return;
    }

    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: _placesService,
      pickupLocation: _pickupLocation,
      title: 'Ajouter un arrêt',
    );

    if (result == null || !mounted) return;
    final newLoc = LatLng(result.latitude, result.longitude);
    final newAddr =
        result.mainText.isNotEmpty ? result.mainText : result.fullAddress;
    final newStop = DeliveryStopPoint(
      id: 'delivery_stop_${DateTime.now().microsecondsSinceEpoch}',
      address: newAddr,
      location: newLoc,
    );

    final nextStops = List<DeliveryStopPoint>.from(_deliveryStops);
    if (nextStops.isEmpty &&
        _destinationLocation != null &&
        _destinationAddress != null) {
      nextStops.add(
        DeliveryStopPoint(
          id: 'delivery_stop_0',
          address: _destinationAddress!,
          location: _destinationLocation!,
          details: _destinationDetails,
        ),
      );
    }
    if (nextStops.length < AppConstants.maxDeliveryStops) {
      if (nextStops.isNotEmpty) {
        // Insérer l'arrêt intermédiaire AVANT la destination finale (entre départ et arrivée)
        nextStops.insert(nextStops.length - 1, newStop);
      } else {
        nextStops.add(newStop);
      }
    }

    _syncStopsLocallyAndBloc(nextStops);
    await _openDeliveryItineraryFromBooking();
  }

  Future<void> _chooseDestination() async {
    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: _placesService,
      pickupLocation: _pickupLocation,
    );

    if (result != null && mounted) {
      final loc = LatLng(result.latitude, result.longitude);
      final addr =
          result.mainText.isNotEmpty ? result.mainText : result.fullAddress;
      final updatedStops = List<DeliveryStopPoint>.from(_deliveryStops);
      if (updatedStops.isEmpty) {
        updatedStops.add(
          DeliveryStopPoint(
            id: 'delivery_stop_0',
            address: addr,
            location: loc,
          ),
        );
      } else {
        updatedStops[updatedStops.length - 1] = updatedStops.last.copyWith(
          address: addr,
          location: loc,
        );
      }
      setState(() {
        _destinationLocation = loc;
        _destinationAddress = addr;
        _deliveryStops = updatedStops;
        _multiStopPolylinePoints = const [];
        _activeQuote = null;
      });
      _deliveryBloc.add(DeliveryStopsSynced(updatedStops));
      _updateMapMarkers(refitCamera: true);
      _syncSheetHeightToDestination();
      _requestDeliveryQuote();
    }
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
      _userDraggedPickupMap = true;
      setState(() {
        _pickupLocation = LatLng(result.latitude, result.longitude);
        _pickupAddress = result.mainText.isNotEmpty
            ? result.mainText
            : result.fullAddress;
        _activeQuote = null;
      });
      if (_destinationLocation == null) {
        _moveCameraProgrammatically(_pickupLocation, zoom: 16.5);
        _requestNearbyDeliveryDrivers(force: true);
      }
      _updateMapMarkers(refitCamera: true);
      _requestDeliveryQuote();
    }
  }

  Future<void> _openOrderForm() async {
    if (_destinationAddress == null || _destinationLocation == null) {
      await _chooseDestination();
      if (_destinationAddress == null) return;
    }

    if (!mounted) return;

    if (_activeQuote == null && !_deliveryBloc.state.isLoadingQuote) {
      _requestDeliveryQuote();
    }

    _deliveryBloc.add(DeliveryCategorySelected(_selectedDeliveryType));

    final estimatedPrice =
        _selectedDeliveryType == 'cargo' ? _cargoPrice : _motoPrice;

    final result = await DeliveryOrderFormModal.show(
      context,
      pickupAddress: _pickupAddress,
      destinationAddress: _destinationAddress!,
      pickupLocation: _pickupLocation,
      destinationLocation: _destinationLocation,
      initialPickupDetails: _pickupDetails,
      initialDestinationDetails: _destinationDetails,
      initialStops: _deliveryStops.isNotEmpty
          ? _deliveryStops
          : [
              DeliveryStopPoint(
                id: 'delivery_stop_0',
                address: _destinationAddress!,
                location: _destinationLocation!,
                details: _destinationDetails,
              ),
            ],
      placesService: _placesService,
      deliveryType: _selectedDeliveryType,
      estimatedPrice: estimatedPrice,
      deliveryBloc: _deliveryBloc,
      initialQuote: _activeQuote,
      onEditPickup: _editPickupAddress,
      onEditDestination: _chooseDestination,
      onAddressesUpdated: (pickup, pickupLoc, dest, destLoc) {
        if (!mounted) return;
        setState(() {
          _pickupAddress = pickup;
          if (pickupLoc != null) _pickupLocation = pickupLoc;
          _destinationAddress = dest;
          if (destLoc != null) _destinationLocation = destLoc;
          _activeQuote = null;
        });
        _updateMapMarkers();
        _requestDeliveryQuote();
      },
      onStopsUpdated: (updatedStops) {
        if (!mounted) return;
        _syncStopsLocallyAndBloc(updatedStops);
      },
      onDetailsUpdated: (pickupDet, destDet) {
        if (!mounted) return;
        setState(() {
          _pickupDetails = pickupDet;
          _destinationDetails = destDet;
        });
      },
    );

    if (result == true && mounted) {
      final order = _deliveryBloc.state.createdOrder ??
          DeliveryService.lastCreatedOrder;
      if (order != null) {
        _applyActiveOrder(order);
      } else {
        setState(() {
          _isOrderTracking = true;
        });
        _fitMapToBounds();
        // Appel unique GET /v1/deliveries/current si la commande n'est pas encore en mémoire (aucun polling)
        _deliveryBloc.add(const DeliveryCurrentRequested());
      }
    }
  }

  Future<void> _openPickupDetailsFromTracking() async {
    final result = await DeliveryAddressDetailsModal.show(
      context,
      address: _pickupAddress,
      location: _pickupLocation,
      isPickup: true,
      initialDetails: _pickupDetails,
      placesService: _placesService,
    );
    if (result != null && mounted) {
      setState(() {
        _pickupDetails = result;
      });
    }
  }

  List<RideStopQuoteModel> get _effectiveTrackingStops {
    if (_createdOrder != null && _createdOrder!.stops.isNotEmpty) {
      return _createdOrder!.stops;
    }
    if (_activeQuote != null && _activeQuote!.stops.isNotEmpty) {
      return _activeQuote!.stops;
    }
    if (_deliveryStops.length > 1) {
      return _deliveryStops
          .sublist(0, _deliveryStops.length - 1)
          .map(
            (s) => RideStopQuoteModel(
              lat: s.location.latitude,
              lng: s.location.longitude,
              address: s.address,
            ),
          )
          .toList();
    }
    return const [];
  }

  Widget _buildDeliveryTrackingSheet() {
    return DeliveryTrackingSheet(
      pickupAddress: _pickupAddress,
      destinationAddress: _destinationAddress ?? '',
      stops: _effectiveTrackingStops,
      pickupPhone: _pickupDetails?.contactPhone ?? '',
      destinationPhone: _destinationDetails?.contactPhone ?? '',
      pickupDetails: _pickupDetails,
      destinationDetails: _destinationDetails,
      isCar: _selectedDeliveryType == 'cargo',
      order: _createdOrder,
      liveDriver: _liveDriver,
      liveEtaMinutes: _liveEtaMinutes,
      price: _createdOrder?.price ??
          (_selectedDeliveryType == 'cargo' ? _cargoPrice : _motoPrice),
      paymentMethod: _formatPaymentLabel(
        _createdOrder?.payment.method ??
            PaymentMethodsService().selectedCodeNotifier.value,
      ),
      onDetailsUpdated: (pickup, destination) {
        setState(() {
          _pickupDetails = pickup;
          _destinationDetails = destination;
        });
      },
      onOpenOrderDetails: () {
        final id = _createdOrder?.id ?? '';
        if (id.isNotEmpty) {
          _deliveryBloc.add(DeliveryDetailsRequested(id));
        }
      },
      onConfirmCancel: _cancelActiveDelivery,
      onCancelledChanged: (cancelled) {
        if (mounted && _isTrackingCancelled != cancelled) {
          setState(() => _isTrackingCancelled = cancelled);
        }
      },
      onShare: () {},
      onShareOrder: ({String? contactName, String? contactPhone}) {
        final id = _createdOrder?.id ?? '';
        if (id.isEmpty) return Future.value(null);
        return _deliveryBloc.repository.shareDelivery(
          id,
          contactName: contactName,
          contactPhone: contactPhone,
        );
      },
      onRateDriver: (rating) {
        final id = _createdOrder?.id ?? '';
        if (id.isNotEmpty) {
          _deliveryBloc.add(
            DeliveryDriverRatingSubmitted(
              deliveryId: id,
              rating: rating,
            ),
          );
        }
      },
      onCancelOrder: () {
        _unsubscribeDeliveryWebSocket();
        _deliveryBloc.add(const DeliveryOrderReset());
        setState(() {
          _isOrderTracking = false;
          _isTrackingCancelled = false;
          _isUserCancelling = false;
          _lastDriverRequeueAt = null;
          _createdOrder = null;
          _liveDriver = null;
          _liveEtaMinutes = null;
          _courierLocation = null;
          _courierHeading = 0.0;
          _liveRoutePoints = const [];
          _liveRouteTraffic = const [];
          _hasBackendLiveRoute = false;
          _liveRouteVersion = 0;
        });
        _updateMapMarkers();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final isMoto = _selectedDeliveryType == 'moto';

    // Progression de l'agrandissement du modal vers la page de détails (de _compactSheetSize à 1.0)
    final double compactSize = _compactSheetSize;
    final double t =
        ((_currentSheetSize - compactSize) / (1.0 - compactSize)).clamp(0.0, 1.0);

    // Calcul de la position du bouton flottant au-dessus du modal
    final double floatingButtonBottom =
        math.min(screenHeight * _currentSheetSize + 14, screenHeight - 90);
    final double floatingButtonOpacity =
        (1.0 - t * 2.2).clamp(0.0, 1.0);

    // Calcul de la zone sécurisée en haut pour les encoches et caméras
    final safeTop = math.max(mediaQuery.padding.top, mediaQuery.viewPadding.top);
    final topBarPadding = safeTop > 0 ? safeTop + 8 : 16.0;

    // Calcul de la zone visible au-dessus du modal :
    // Appliquer ce padding bas sur GoogleMap pour que son centre optique (target = _pickupLocation)
    // tombe EXACTEMENT sous la pointe du marqueur "Prise en charge" (zéro décalage de rue).
    final double mapHeight = screenHeight - AppConstants.mapLogoClipOffset;
    final double visibleMapHeight =
        (screenHeight * (1.0 - _currentSheetSize)).clamp(120.0, screenHeight);
    final double mapBottomPadding = (_destinationLocation == null)
        ? (mapHeight - visibleMapHeight).clamp(0.0, mapHeight * 0.85)
        : 0.0;

    return BlocProvider<DeliveryBloc>.value(
      value: _deliveryBloc,
      child: Scaffold(
      backgroundColor: AppColors.white,
      body: Stack(
        children: [
          // 1. CARTE EN PLEIN ÉCRAN (clipped vers le bas pour masquer le logo Google sur Android)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: AppConstants.mapLogoClipOffset,
            child: GoogleMap(
              initialCameraPosition: CameraPosition(
                target: _pickupLocation,
                zoom: 16.5,
              ),
              padding: EdgeInsets.only(bottom: mapBottomPadding),
              onMapCreated: (controller) {
                _mapController = controller;
                MapStyleService.applyStyle(controller);
                if (_destinationLocation != null) {
                  _fitMapToBounds();
                } else {
                  // Recaler immédiatement la caméra avec le padding actif sur la vraie position GPS
                  Future.microtask(() {
                    if (mounted && _destinationLocation == null) {
                      _moveCameraProgrammatically(_pickupLocation, zoom: 16.5);
                    }
                  });
                }
              },
              onCameraMoveStarted: () {
                if (!_isProgrammaticCameraMove && _destinationLocation == null) {
                  _userDraggedPickupMap = true;
                  if (!_isMapMoving) {
                    setState(() => _isMapMoving = true);
                  }
                }
              },
              onCameraMove: (position) {
                _currentCameraCenter = position.target;
              },
              onCameraIdle: () {
                if (_isMapMoving) {
                  setState(() => _isMapMoving = false);
                }
                if (_isProgrammaticCameraMove) {
                  _isProgrammaticCameraMove = false;
                  return;
                }
                if (_userDraggedPickupMap &&
                    _currentCameraCenter != null &&
                    _destinationLocation == null) {
                  _updatePickupLocation(_currentCameraCenter!);
                }
              },
              markers: Set<Marker>.of(_markers),
              polylines: Set<Polyline>.of(_polylines),
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
            ),
          ),

          // 2. Marqueur interactif animé au centre EXACT de la zone visible de la carte (calé sur la vraie position GPS)
          if (_destinationLocation == null && floatingButtonOpacity > 0.05)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: visibleMapHeight,
              child: Opacity(
                opacity: floatingButtonOpacity,
                child: Center(
                  child: IgnorePointer(
                    child: SeddoMapPickerPin(
                      isMoving: _isMapMoving,
                      yAnchorOffset: 45.0,
                      customPinIcon: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.pureBlack.withOpacity(0.12),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Text(
                              _pickupMarkerEtaText.isNotEmpty
                                  ? 'Prise en charge $_pickupMarkerEtaText'
                                  : 'Prise en charge',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.darkMarker,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  AppColors.primary,
                                  AppColors.mapPickerPinOrange,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withOpacity(0.38),
                                  blurRadius: 10,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.hail_rounded,
                              color: AppColors.white,
                              size: 25,
                            ),
                          ),
                          Container(
                            width: 2.8,
                            height: 16,
                            decoration: BoxDecoration(
                              color: AppColors.darkMarker,
                              borderRadius: BorderRadius.circular(1.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // Bouton Retour circulaire en haut à gauche
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 16,
            child: Material(
              color: AppColors.white,
              shape: const CircleBorder(),
              elevation: 4,
              shadowColor: AppColors.pureBlack.withOpacity(0.18),
              child: InkWell(
                onTap: () {
                  if (_isOrderTracking &&
                      (_createdOrder == null || !_createdOrder!.isActive)) {
                    setState(() => _isOrderTracking = false);
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                customBorder: const CircleBorder(),
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.arrow_back,
                    color: AppColors.darkMarker,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),

          // 3. Bouton circulaire blanc flottant directement AU-DESSUS du modal
          // Affiche la flèche de navigation ou cycle entre point de départ, flag et trajet (comme dans les courses Seddo)
          if (!_isOrderTracking && floatingButtonOpacity > 0.05)
            Positioned(
              bottom: floatingButtonBottom,
              right: 16,
              child: Opacity(
                opacity: floatingButtonOpacity,
                child: Material(
                  color: AppColors.white,
                  shape: const CircleBorder(),
                  elevation: 5,
                  shadowColor: AppColors.pureBlack.withOpacity(0.20),
                  child: InkWell(
                    onTap: _onFloatingCircularButtonTap,
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Center(
                        child: _buildFloatingCircularIcon(),
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 4. MODAL INFÉRIEUR COULISSANT : SUIVI DE COMMANDE OU SÉLECTION VÉHICULE
          if (_isOrderTracking &&
              (_isTrackingCancelled || _createdOrder?.isCancelled == true))
            Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: screenHeight * 0.85),
                child: Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: AppColors.white,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.shadowMarker,
                        blurRadius: 16,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(24)),
                    child: SingleChildScrollView(
                      physics: const ClampingScrollPhysics(),
                      child: _buildDeliveryTrackingSheet(),
                    ),
                  ),
                ),
              ),
            )
          else if (_isOrderTracking)
            DraggableScrollableSheet(
              initialChildSize: 0.60,
              minChildSize: 0.38,
              maxChildSize: 0.94,
              snap: true,
              snapSizes: const [0.38, 0.60, 0.94],
              builder: (context, trackingScrollController) {
                return Container(
                  decoration: const BoxDecoration(
                    color: AppColors.white,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.shadowMarker,
                        blurRadius: 16,
                        offset: Offset(0, -4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(24)),
                    child: SingleChildScrollView(
                      controller: trackingScrollController,
                      physics: const ClampingScrollPhysics(),
                      child: _buildDeliveryTrackingSheet(),
                    ),
                  ),
                );
              },
            )
          else
            DraggableScrollableSheet(
              controller: _sheetController,
              initialChildSize: compactSize, // Position de base adaptative (0.55 sans destination, 0.62 avec destination)
              minChildSize: compactSize, // Verrouillé à la position de base : pas d'espace vide inutile
              maxChildSize: 1.0,
              snap: true,
              snapSizes: [compactSize, 1.0],
            builder: (context, scrollController) {
              final bottomPadding = MediaQuery.of(context).padding.bottom;

              return Container(
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.shadowMarker,
                      blurRadius: 18,
                      offset: Offset(0, -4),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    // Contenu défilable
                    SingleChildScrollView(
                      controller: scrollController,
                      physics: const ClampingScrollPhysics(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Barre supérieure en mode pleine page (fades in quand t > 0.3)
                          if (t > 0.1)
                            Opacity(
                              opacity: t,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(16, topBarPadding, 16, 4),
                                child: Row(
                                  children: [
                                    Material(
                                      color: AppColors.slateLightBg,
                                      shape: const CircleBorder(),
                                      child: InkWell(
                                        onTap: _collapseSheet,
                                        customBorder: const CircleBorder(),
                                        child: const SizedBox(
                                          width: 40,
                                          height: 40,
                                          child: Icon(
                                            Icons.arrow_back,
                                            color: AppColors.licensePlateBg,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10),
                                        child: Text(
                                          _pickupAddress,
                                          textAlign: TextAlign.center,
                                          style: GoogleFonts.inter(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.slateDark,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    Material(
                                      color: AppColors.transparent,
                                      shape: const CircleBorder(),
                                      child: IconButton(
                                        icon: const Icon(
                                          Icons.info_outline_rounded,
                                          color: AppColors.neutralIconGrey,
                                          size: 22,
                                        ),
                                        onPressed: () {
                                          DeliveryInfoModal.show(
                                            context,
                                            deliveryType: _selectedDeliveryType,
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // Poignée de glissement (drag handle) quand le modal est en bas
                          if (t <= 0.3)
                            Center(
                              child: Container(
                                margin: const EdgeInsets.only(top: 10, bottom: 6),
                                width: 40,
                                height: 4.5,
                                decoration: BoxDecoration(
                                  color: AppColors.slateBorder,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),

                          // 2. Photo dans le détail qui grandit au fur et à mesure que l'on remonte le modal
                          if (t > 0.05)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Center(
                                child: SizedBox(
                                  height: 165 * t, // Grandit progressivement de 0 à sa taille normale
                                  child: Opacity(
                                    opacity: t,
                                    child: Image.asset(
                                      isMoto
                                          ? 'assets/images/motosansdim.png'
                                          : AppConstants.assetDeliveryCar,
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // Grand titre "Livraison" + Tarifs de la page détail
                          if (t > 0.1)
                            Opacity(
                              opacity: t,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Livraison',
                                      style: GoogleFonts.inter(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.slateDark,
                                        letterSpacing: -0.5,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      isMoto
                                          ? 'Pour les petits colis et documents'
                                          : 'Transportez de gros volumes en voiture',
                                      style: GoogleFonts.inter(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.neutralIconGrey,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      isMoto
                                          ? 'à partir de $_motoPrice F · ${_formatOptionDuration(_activeQuote?.motoOption, 'moto', '13 min.')} >'
                                          : 'à partir de $_cargoPrice F · ${_formatOptionDuration(_activeQuote?.carOption, 'cargo', '5 min.')} >',
                                      style: GoogleFonts.inter(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.slateDark,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                  ],
                                ),
                              ),
                            ),

                          // Titre "ENVOYER UN COLIS" en mode compact
                          if (t <= 0.3)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                              child: Text(
                                'ENVOYER UN COLIS',
                                style: GoogleFonts.inter(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.darkMarker,
                                  letterSpacing: -0.6,
                                ),
                              ),
                            ),

                          // Boîte des adresses (Départ & Arrivée) en mode compact
                          if (t <= 0.3)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 18),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppColors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                      color: AppColors.grayBgLight, width: 1.2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.pureBlack.withOpacity(0.04),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  children: [
                                    InkWell(
                                      onTap: _editPickupAddress,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(16),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 12,
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 36,
                                              height: 36,
                                              decoration: BoxDecoration(
                                                color: AppColors.darkMarker,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              alignment: Alignment.center,
                                              child: const Icon(
                                                Icons.hail_rounded,
                                                color: AppColors.white,
                                                size: 21,
                                              ),
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Text(
                                                _pickupAddress,
                                                style: GoogleFonts.inter(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: AppColors.darkMarker,
                                                  letterSpacing: -0.2,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const Divider(
                                      height: 1,
                                      thickness: 0.8,
                                      indent: 64,
                                      endIndent: 16,
                                      color: AppColors.slateLightBg,
                                    ),
                                    InkWell(
                                      onTap: _chooseDestination,
                                      borderRadius: const BorderRadius.vertical(
                                        bottom: Radius.circular(16),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 12,
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 36,
                                              height: 36,
                                              child: Center(
                                                child: SvgPicture.asset(
                                                  AppConstants.assetFlagIcon,
                                                  width: 22,
                                                  height: 22,
                                                  colorFilter: const ColorFilter.mode(
                                                    AppColors.darkMarker,
                                                    BlendMode.srcIn,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Text(
                                                _destinationAddress ??
                                                    'Adresse de livraison',
                                                style: GoogleFonts.inter(
                                                  fontSize: 15,
                                                  fontWeight:
                                                      _destinationAddress != null
                                                          ? FontWeight.w600
                                                          : FontWeight.w400,
                                                  color: _destinationAddress != null
                                                      ? AppColors.darkMarker
                                                      : AppColors.neutralPlaceholder,
                                                  letterSpacing: -0.2,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          const SizedBox(height: 14),

                          // 3. Cartes de choix de véhicules : "Express Moto" & "Express Cargo"
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _buildVehicleCard(
                                    title: _activeQuote?.motoOption?.name
                                                .isNotEmpty ==
                                            true
                                        ? _activeQuote!.motoOption!.name
                                        : 'Express Moto',
                                    timeBadge: _formatOptionDuration(
                                      _activeQuote?.motoOption,
                                      'moto',
                                      '9 min.',
                                    ),
                                    price: 'à partir de $_motoPrice F',
                                    imagePath: AppConstants.assetDeliveryBike,
                                    isSelected: isMoto,
                                    onTap: () {
                                      setState(
                                          () => _selectedDeliveryType = 'moto');
                                      _deliveryBloc.add(
                                        const DeliveryCategorySelected('moto'),
                                      );
                                      _updateMapMarkers();
                                      _refreshPickupMarkerEta();
                                    },
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _buildVehicleCard(
                                    title: _activeQuote?.carOption?.name
                                                .isNotEmpty ==
                                            true
                                        ? _activeQuote!.carOption!.name
                                        : 'Express Voiture',
                                    timeBadge: _formatOptionDuration(
                                      _activeQuote?.carOption,
                                      'cargo',
                                      '5 min.',
                                    ),
                                    price: 'à partir de $_cargoPrice F',
                                    imagePath: AppConstants.assetDeliveryExpressCar,
                                    isSelected: !isMoto,
                                    onTap: () {
                                      setState(
                                          () => _selectedDeliveryType = 'cargo');
                                      _deliveryBloc.add(
                                        const DeliveryCategorySelected('cargo'),
                                      );
                                      _updateMapMarkers();
                                      _refreshPickupMarkerEta();
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // 3b. Carte "Ajouter un arrêt" dans ENVOYER UN COLIS (visible uniquement après choix de la destination)
                          if (t <= 0.3 &&
                              _destinationLocation != null &&
                              _destinationAddress != null &&
                              _destinationAddress!.trim().isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 18),
                              child: RideAddStopCard(
                                stops: _deliveryStops.length > 1
                                    ? _deliveryStops
                                        .sublist(0, _deliveryStops.length - 1)
                                        .map(
                                          (s) => PlaceSearchResult(
                                            id: s.id,
                                            mainText: s.address,
                                            secondaryText: '',
                                            fullAddress: s.address,
                                            latitude: s.location.latitude,
                                            longitude: s.location.longitude,
                                          ),
                                        )
                                        .toList()
                                    : const [],
                                onTap: () => _onAddStopCardTap(forceAdd: false),
                                onPlusTap: () =>
                                    _onAddStopCardTap(forceAdd: true),
                              ),
                            ),
                          ],

                          // 4. Section "À savoir" visible quand le modal monte
                          if (t > 0.2) ...[
                            const SizedBox(height: 20),
                            Opacity(
                              opacity: t,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'À savoir',
                                      style: GoogleFonts.inter(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.neutralIconGrey,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 14,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.neutralInputBg,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Column(
                                        children: [
                                          _buildStepRow(
                                            stepNumber: '1',
                                            title:
                                                'Appuyez sur « Ouvrir le formulaire de commande »',
                                            subtitle:
                                                'Bouton situé en bas de cet écran',
                                          ),
                                          const Padding(
                                            padding: EdgeInsets.symmetric(vertical: 12),
                                            child: Divider(
                                              height: 1,
                                              thickness: 0.8,
                                              color: AppColors.slateBorder,
                                            ),
                                          ),
                                          _buildStepRow(
                                            stepNumber: '2',
                                            title: 'Sélectionnez les options requises',
                                            subtitle: isMoto
                                                ? 'Jusqu\'à la porte, jusqu\'au porche, ou dans l\'intervalle de temps'
                                                : 'Volume, déménageurs, itinéraire et vitesse de prise en charge',
                                          ),
                                          const Padding(
                                            padding: EdgeInsets.symmetric(vertical: 12),
                                            child: Divider(
                                              height: 1,
                                              thickness: 0.8,
                                              color: AppColors.slateBorder,
                                            ),
                                          ),
                                          _buildStepRow(
                                            stepNumber: '3',
                                            title: 'Sélectionnez le mode paiement',
                                            subtitle:
                                                'Tout est prêt, passez votre commande',
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],

                          // Espace pour ne pas être masqué par la barre d'action inférieure
                          SizedBox(height: bottomPadding + 88),
                        ],
                      ),
                    ),

                    // Barre d'actions inférieure fixée en bas du modal
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: EdgeInsets.fromLTRB(18, 10, 18, bottomPadding + 12),
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.pureBlack.withOpacity(0.05),
                              blurRadius: 10,
                              offset: const Offset(0, -2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            // 1. Mode de paiement à gauche (SANS contours)
                            ValueListenableBuilder<String>(
                              valueListenable:
                                  PaymentMethodsService().selectedCodeNotifier,
                              builder: (context, code, _) {
                                final assetPath =
                                    PaymentMethodsService.getAssetForCode(code);
                                final isCash =
                                    code.toUpperCase().trim() == 'CASH';

                                return Material(
                                  color: AppColors.transparent,
                                  borderRadius: BorderRadius.circular(14),
                                  child: InkWell(
                                    onTap: () =>
                                        PaymentMethodModal.show(context),
                                    borderRadius: BorderRadius.circular(14),
                                    child: SizedBox(
                                      width: 48,
                                      height: 52,
                                      child: Center(
                                        child: isCash
                                            ? Image.asset(
                                                assetPath,
                                                width: 40,
                                                height: 28,
                                                fit: BoxFit.contain,
                                              )
                                            : ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                child: Image.asset(
                                                  assetPath,
                                                  width: 32,
                                                  height: 32,
                                                  fit: BoxFit.cover,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),

                            const SizedBox(width: 8),

                            // 2. Bouton central orange/rouge "Accéder au formulaire de commande"
                            Expanded(
                              child: SizedBox(
                                height: 52,
                                child: ElevatedButton(
                                  onPressed: _openOrderForm,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.primary,
                                    foregroundColor: AppColors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                  child: Text(
                                    'Accéder au formulaire\nde commande',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.inter(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.white,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(width: 8),

                            // 3. Bouton à droite : tune (ouvre le détail) ou flèche vers le bas (replie le modal) - SANS card
                            Material(
                              color: AppColors.transparent,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                onTap: t >= 0.5 ? _collapseSheet : _expandSheet,
                                borderRadius: BorderRadius.circular(14),
                                child: SizedBox(
                                  width: 44,
                                  height: 52,
                                  child: Center(
                                    child: Icon(
                                      t >= 0.5
                                          ? Icons.keyboard_arrow_down_rounded
                                          : Icons.tune_rounded,
                                      color: AppColors.darkMarker,
                                      size: 28,
                                    ),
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
            },
          ),

          // 5. Indicateur de reconnexion WebSocket & bannière hors-ligne pendant une livraison en cours (comme les courses VTC)
          if (_isOrderTracking &&
              _createdOrder != null &&
              _createdOrder!.isActive &&
              !_isOffline)
            const SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: RealtimeStatusIndicator(),
              ),
            ),

          if (_isOrderTracking &&
              _createdOrder != null &&
              _createdOrder!.isActive)
            ActiveRideOfflineBanner(
              isOffline: _isOffline,
              lastUpdateTime: _lastLiveUpdateTime,
              message: () {
                final translated = 'ride.delivery_offline_banner'.tr();
                return translated == 'ride.delivery_offline_banner'
                    ? 'Pas de réseau. Votre livraison continue et tout se rétablira automatiquement au retour de la connexion.'
                    : translated;
              }(),
              onRetry: _onNetworkRestored,
            ),
        ],
      ),
      ),
    );
  }

  /// Carte de sélection sans contour (border: null) avec photo de véhicule bien proportionnée
  Widget _buildVehicleCard({
    required String title,
    required String timeBadge,
    required String price,
    required String imagePath,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final isCargo = imagePath.contains('expresscar');

    return Material(
      color: isSelected ? AppColors.slateLightBg : AppColors.surfaceOffWhite,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(6),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.pureBlack.withOpacity(0.04),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Text(
                      timeBadge,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppColors.slateTextSecondary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Image.asset(
                    imagePath,
                    width: isCargo ? 76 : 54,
                    height: isCargo ? 44 : 36,
                    fit: BoxFit.contain,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: isSelected
                      ? AppColors.slateDark
                      : AppColors.neutralIconGrey,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                price,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected
                      ? AppColors.slateDark
                      : AppColors.neutralPlaceholder,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepRow({
    required String stepNumber,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: AppColors.slateDark,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            stepNumber,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.white,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.slateDark,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralIconGrey,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

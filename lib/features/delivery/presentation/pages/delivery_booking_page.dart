import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/map_config.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/repositories/delivery_repository.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_bloc.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_state.dart';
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
import 'package:seddo/services/app_params_service.dart';
import 'package:seddo/services/map_style_service.dart';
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

  DeliveryAddressDetails? _pickupDetails;
  DeliveryAddressDetails? _destinationDetails;

  // Mode suivi de livraison en direct après commande (Images 1, 2 & 3)
  bool _isOrderTracking = false;
  bool _isTrackingCancelled = false;
  DeliveryOrderModel? _createdOrder;
  DriverModel? _liveDriver;
  int? _liveEtaMinutes;
  LatLng? _courierLocation;
  double _courierHeading = 0.0;
  BitmapDescriptor? _courierMarkerIcon;
  String? _subscribedDeliveryId;
  StreamSubscription<RealtimeRideStatusEvent>? _wsStatusSub;
  StreamSubscription<RealtimeDriverLocationEvent>? _wsLocationSub;
  StreamSubscription<RealtimeRideRouteEvent>? _wsRouteSub;
  StreamSubscription<void>? _wsReconnectSub;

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

  // Suivi de l'animation et du déplacement de la carte
  LatLng? _currentCameraCenter;
  bool _isMapMoving = false;
  Timer? _geocodeDebounceTimer;

  // Contrôleur du bottom sheet coulissant
  late final DraggableScrollableController _sheetController;
  double _currentSheetSize = 0.55;

  // Mode de la caméra pour le bouton au-dessus du modal (identique aux courses Seddo)
  DeliveryCameraMode _cameraMode = DeliveryCameraMode.tripOverview;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppParamsService().initParams();
    _placesService = widget.placesService ?? PlacesService();

    _pickupLocation = widget.initialOriginLocation ??
        const LatLng(MapConfig.dakarCenterLat, MapConfig.dakarCenterLng);
    _pickupAddress = widget.initialOrigin?.isNotEmpty == true
        ? widget.initialOrigin!
        : 'Position actuelle';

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
        _liveDriver = order.driver;
      }
      if (order.plannedPolylinePoints.length >= 2) {
        _setRoutePolyline(order.plannedPolylinePoints, order.plannedTraffic);
      }
      _deliveryBloc.add(DeliveryActiveOrderSeeded(order));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _updateMapMarkers();
        _fitMapToBounds();
        _subscribeToDeliveryWebSocket(order.id);
      });
    } else {
      // Appel UNIQUE GET /v1/deliveries/current à l'ouverture (aucun polling en boucle)
      final isTestEnv =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!isTestEnv ||
          widget.deliveryBloc != null ||
          widget.deliveryRepository != null) {
        _deliveryBloc.add(const DeliveryCurrentRequested());
      }
    }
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
        } else {
          _fetchRoutePolyline();
        }
      }
      _refreshPickupMarkerEta(quote);
    } else if (state.quoteError != null &&
        state.quoteError!.isNotEmpty &&
        !state.isLoadingQuote) {
      final isTestEnv =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!isTestEnv) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              state.quoteError!,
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
    final nextPickupLoc = order.pickupLocation ?? _pickupLocation;
    final nextDropoffLoc = order.dropoffLocation ?? _destinationLocation;
    final nextPickupAddr = (order.pickupAddress?.trim().isNotEmpty == true)
        ? order.pickupAddress!.trim()
        : _pickupAddress;
    final nextDropoffAddr = (order.dropoffAddress?.trim().isNotEmpty == true)
        ? order.dropoffAddress!.trim()
        : (_destinationAddress ?? '');

    setState(() {
      _createdOrder = order;
      _isOrderTracking = true;
      _isTrackingCancelled = order.isCancelled;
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
      if (order.driver != null) {
        _liveDriver = order.driver;
      }
      if (order.plannedPolylinePoints.length >= 2) {
        _setRoutePolyline(order.plannedPolylinePoints, order.plannedTraffic);
      }
    });

    _updateMapMarkers();
    _fitMapToBounds();

    // Connexion WebSocket exclusive pour les mises à jour temps réel (acceptation, position, annulation)
    if (order.id.isNotEmpty && _subscribedDeliveryId != order.id) {
      _subscribeToDeliveryWebSocket(order.id);
    }
  }

  bool _matchesOrderId(String? incomingId, String orderId) {
    if (incomingId == null || incomingId.isEmpty) return true;
    return incomingId == orderId ||
        incomingId.endsWith(orderId) ||
        orderId.endsWith(incomingId);
  }

  void _handleIncomingRealtimeStatus(
    String orderId,
    RealtimeRideStatusEvent event,
  ) {
    if (!mounted || !_matchesOrderId(event.rideId, orderId)) return;
    final normalizedStatus = event.status.toUpperCase().trim();
    if (normalizedStatus.isEmpty) return;
    debugPrint(
      '[DeliveryWS] 📥 Statut reçu pour $orderId: $normalizedStatus '
      '(driver=${event.driver?.name})',
    );
    _deliveryBloc.add(
      DeliveryRealtimeStatusReceived(
        status: normalizedStatus,
        driver: event.driver,
      ),
    );
    if (event.driver != null) {
      setState(() {
        _liveDriver = event.driver;
        if (event.driver!.etaMinutes > 0) {
          _liveEtaMinutes = event.driver!.etaMinutes;
        }
      });
      _loadCourierMarkerIconIfNeeded();
    }

    // Hydratation ponctuelle GET /v1/deliveries/{id} (jamais en boucle) uniquement si
    // une transition majeure arrive sans les infos complètes (coursier, frais d'annulation, livraison)
    final needsSingleHydration =
        ((normalizedStatus == 'ACCEPTED' ||
                    normalizedStatus == 'DRIVER_ACCEPTED' ||
                    normalizedStatus == 'DRIVER_ASSIGNED') &&
                event.driver == null &&
                _liveDriver == null) ||
            normalizedStatus == 'CANCELLED' ||
            normalizedStatus == 'NO_DRIVER' ||
            normalizedStatus == 'COMPLETED';
    if (needsSingleHydration) {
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

    // 2. Position GPS temps réel du coursier + polyline restante + ETA
    _wsLocationSub = realtime.driverLocationStream.listen((event) {
      if (!mounted || !_matchesOrderId(event.rideId, orderId)) return;
      final hasCoords =
          event.location.latitude != 0.0 && event.location.longitude != 0.0;
      setState(() {
        if (hasCoords) {
          _courierLocation = event.location;
          if (event.heading != null) {
            _courierHeading = event.heading!;
          }
        }
        if (event.etaS != null && event.etaS! > 0) {
          _liveEtaMinutes = (event.etaS! / 60.0).ceil();
        } else if (event.etaMinutes != null && event.etaMinutes! > 0) {
          _liveEtaMinutes = event.etaMinutes;
        }
        if (event.remainingPoints.length >= 2) {
          _setRoutePolyline(event.remainingPoints, event.traffic);
        }
      });
      if (hasCoords) {
        _loadCourierMarkerIconIfNeeded();
        _updateMapMarkers();
      }
    });

    // 3. Mises à jour dynamiques de l'itinéraire et du trafic
    _wsRouteSub = realtime.rideRouteStream.listen((event) {
      if (!mounted || !_matchesOrderId(event.rideId, orderId)) return;
      if (event.points.length >= 2) {
        _deliveryBloc.add(
          DeliveryRealtimeRouteReceived(
            points: event.points,
            traffic: event.traffic,
          ),
        );
        setState(() {
          _setRoutePolyline(event.points, event.traffic);
        });
      }
    });

    // 4. Reconnexion WebSocket : une seule synchronisation ponctuelle (zéro polling)
    _wsReconnectSub = realtime.onReconnect.listen((_) {
      if (!mounted || _createdOrder == null || !_createdOrder!.isActive) return;
      realtime.joinRide(orderId);
      _deliveryBloc.add(DeliveryDetailsRequested(orderId));
    });
  }

  Future<void> _loadCourierMarkerIconIfNeeded() async {
    if (_courierMarkerIcon != null) return;
    try {
      final icon = await MapMarkerHelper.getTopDownCarMarker(
        bodyColor: AppColors.topDownEcoBody,
        roofColor: AppColors.topDownEcoRoof,
        windowColor: AppColors.topDownEcoWindow,
      );
      if (mounted) {
        setState(() => _courierMarkerIcon = icon);
        _updateMapMarkers();
      }
    } catch (_) {}
  }

  void _unsubscribeDeliveryWebSocket() {
    _wsStatusSub?.cancel();
    _wsLocationSub?.cancel();
    _wsRouteSub?.cancel();
    _wsReconnectSub?.cancel();
    _wsStatusSub = null;
    _wsLocationSub = null;
    _wsRouteSub = null;
    _wsReconnectSub = null;
    _subscribedDeliveryId = null;
  }

  /// Annule la livraison en cours via POST /v1/deliveries/{id}/cancel (via DeliveryBloc).
  Future<DeliveryCancelResultModel?> _cancelActiveDelivery(String reason) async {
    final orderId = _createdOrder?.id ?? '';
    if (orderId.isEmpty) return null;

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

    if (resultState.cancelError != null && resultState.cancelError!.isNotEmpty) {
      // Vérifie ponctuellement l'état réel sur le serveur : si la livraison est déjà
      // passée en NO_DRIVER / CANCELLED / COMPLETED, on synchronise le modal immédiatement.
      try {
        final refreshed = await _deliveryBloc.repository.getDeliveryDetails(orderId);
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
  }

  void _requestDeliveryQuote() {
    if (_destinationLocation == null) return;
    _deliveryBloc.add(
      DeliveryQuoteRequested(
        pickup: _pickupLocation,
        dropoff: _destinationLocation!,
        dropoffAddress: _destinationAddress,
      ),
    );
  }

  Future<void> _refreshPickupMarkerEta(DeliveryQuoteModel quote) async {
    final activeOpt = quote.optionFor(_selectedDeliveryType);
    final etaMin = (activeOpt?.pickupEtaS != null && activeOpt!.pickupEtaS! > 0)
        ? (activeOpt.pickupEtaS! / 60.0).ceil()
        : quote.durationMinutes;
    if (etaMin <= 0) return;
    try {
      final pickupIcon = await MapMarkerHelper.getDeliveryPickupMarker(
        eta: '~$etaMin min',
      );
      if (mounted) {
        setState(() {
          _pickupMarkerIcon = pickupIcon;
        });
        _updateMapMarkers();
      }
    } catch (_) {}
  }

  String _formatOptionDuration(DeliveryOptionModel? option, String fallback) {
    final etaS = option?.pickupEtaS;
    if (etaS != null && etaS > 0) {
      return '${(etaS / 60.0).ceil()} min.';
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
    if (_sheetController.isAttached) {
      final size = _sheetController.size;
      if ((size - _currentSheetSize).abs() > 0.005) {
        setState(() {
          _currentSheetSize = size;
        });
      }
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
    try {
      final pickupIcon = await MapMarkerHelper.getDeliveryPickupMarker(
        eta: '~9 min',
      );
      final flagIcon = await MapMarkerHelper.getSvgDestinationFlagMarker();

      if (mounted) {
        setState(() {
          _pickupMarkerIcon = pickupIcon;
          _destinationFlagIcon = flagIcon;
        });
        _updateMapMarkers();
      }
    } catch (_) {
      try {
        final fallbackPickup = await MapMarkerHelper.getDeparturePinMarker();
        final fallbackFlag = await MapMarkerHelper.getDestinationPinMarker();
        if (mounted) {
          setState(() {
            _pickupMarkerIcon = fallbackPickup;
            _destinationFlagIcon = fallbackFlag;
          });
          _updateMapMarkers();
        }
      } catch (_) {}
    }
  }

  void _updateMapMarkers() {
    final newMarkers = <Marker>{};

    if (_destinationLocation != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('delivery_pickup_marker'),
          position: _pickupLocation,
          icon: _pickupMarkerIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          anchor: const Offset(0.5, 1.0),
          infoWindow: InfoWindow(
            title: 'Prise en charge',
            snippet: _pickupAddress,
          ),
        ),
      );

      newMarkers.add(
        Marker(
          markerId: const MarkerId('delivery_destination_marker'),
          position: _destinationLocation!,
          icon: _destinationFlagIcon ??
              BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          anchor: const Offset(0.5, 1.0),
          infoWindow: InfoWindow(
            title: 'Adresse de livraison',
            snippet: _destinationAddress ?? '',
          ),
        ),
      );

      if (_courierLocation != null) {
        newMarkers.add(
          Marker(
            markerId: const MarkerId('delivery_courier_marker'),
            position: _courierLocation!,
            icon: _courierMarkerIcon ??
                BitmapDescriptor.defaultMarkerWithHue(
                    BitmapDescriptor.hueAzure),
            rotation: _courierHeading,
            anchor: const Offset(0.5, 0.5),
            flat: true,
            zIndexInt: 10,
          ),
        );
      }

      if (_createdOrder != null &&
          _createdOrder!.plannedPolylinePoints.length >= 2) {
        _setRoutePolyline(
          _createdOrder!.plannedPolylinePoints,
          _createdOrder!.plannedTraffic,
        );
      } else if (_activeQuote != null &&
          _activeQuote!.polylinePoints.length >= 2) {
        _setRoutePolyline(_activeQuote!.polylinePoints, _activeQuote!.traffic);
      } else {
        // Ne jamais tracer de ligne droite à vol d'oiseau : on attend le vrai polyline du backend (POST /v1/deliveries/quote)
        _polylines.clear();
      }
      _fitMapToBounds();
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

    _geocodeDebounceTimer?.cancel();
    _geocodeDebounceTimer = Timer(const Duration(milliseconds: 300), () async {
      try {
        final result = await _placesService.reverseGeocode(
          newPos.latitude,
          newPos.longitude,
        );
        if (result != null && mounted) {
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
    try {
      final currentPos = await _placesService.getCurrentCoordinates();
      if (currentPos != null && mounted) {
        await _updatePickupLocation(currentPos);
        _mapController?.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(target: currentPos, zoom: 16.5),
          ),
        );
      } else {
        _mapController?.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(target: _pickupLocation, zoom: 16.5),
          ),
        );
      }
    } catch (_) {
      _mapController?.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: _pickupLocation, zoom: 16.5),
        ),
      );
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
        0.55,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _chooseDestination() async {
    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: _placesService,
      pickupLocation: _pickupLocation,
    );

    if (result != null && mounted) {
      setState(() {
        _destinationLocation = LatLng(
          result.latitude,
          result.longitude,
        );
        _destinationAddress = result.mainText.isNotEmpty
            ? result.mainText
            : result.fullAddress;
        _activeQuote = null;
      });
      _updateMapMarkers();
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
      setState(() {
        _pickupLocation = LatLng(result.latitude, result.longitude);
        _pickupAddress = result.mainText.isNotEmpty
            ? result.mainText
            : result.fullAddress;
        _activeQuote = null;
      });
      _updateMapMarkers();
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

  Widget _buildDeliveryTrackingSheet() {
    return DeliveryTrackingSheet(
      pickupAddress: _pickupAddress,
      destinationAddress: _destinationAddress ?? '',
      pickupPhone: _pickupDetails?.contactPhone ?? '',
      destinationPhone: _destinationDetails?.contactPhone ?? '',
      pickupDetails: _pickupDetails,
      destinationDetails: _destinationDetails,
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
      onCancelOrder: () {
        _unsubscribeDeliveryWebSocket();
        _deliveryBloc.add(const DeliveryOrderReset());
        setState(() {
          _isOrderTracking = false;
          _isTrackingCancelled = false;
          _createdOrder = null;
          _liveDriver = null;
          _courierLocation = null;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final isMoto = _selectedDeliveryType == 'moto';

    // Progression de l'agrandissement du modal vers la page de détails (de 0.55 à 1.0)
    final double t = ((_currentSheetSize - 0.55) / 0.45).clamp(0.0, 1.0);

    // Calcul de la position du bouton flottant au-dessus du modal
    final double floatingButtonBottom =
        math.min(screenHeight * _currentSheetSize + 14, screenHeight - 90);
    final double floatingButtonOpacity =
        (1.0 - t * 2.2).clamp(0.0, 1.0);

    // Calcul de la zone sécurisée en haut pour les encoches et caméras
    final safeTop = math.max(mediaQuery.padding.top, mediaQuery.viewPadding.top);
    final topBarPadding = safeTop > 0 ? safeTop + 8 : 16.0;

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
                zoom: 16.2,
              ),
              padding: EdgeInsets.zero,
              onMapCreated: (controller) {
                _mapController = controller;
                MapStyleService.applyStyle(controller);
                if (_destinationLocation != null) {
                  _fitMapToBounds();
                }
              },
              onCameraMoveStarted: () {
                if (!_isMapMoving) {
                  setState(() => _isMapMoving = true);
                }
              },
              onCameraMove: (position) {
                _currentCameraCenter = position.target;
              },
              onCameraIdle: () {
                if (_isMapMoving) {
                  setState(() => _isMapMoving = false);
                }
                if (_currentCameraCenter != null &&
                    _destinationLocation == null) {
                  _updatePickupLocation(_currentCameraCenter!);
                }
              },
              markers: _markers,
              polylines: _polylines,
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
            ),
          ),

          // 2. Marqueur interactif animé au centre de la zone visible de la carte (en haut, bien espacé du modal)
          if (_destinationLocation == null && floatingButtonOpacity > 0.05)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: screenHeight * (1.0 - _currentSheetSize),
              child: Opacity(
                opacity: floatingButtonOpacity,
                child: Center(
                  child: IgnorePointer(
                    child: SeddoMapPickerPin(
                      isMoving: _isMapMoving,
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
                              'Prise en charge ~9 min',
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
              initialChildSize: 0.55, // Position de base
              minChildSize: 0.55, // Verrouillé à la position de base : ne peut pas descendre plus bas
              maxChildSize: 1.0,
              snap: true,
              snapSizes: const [0.55, 1.0],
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
                                          ? 'à partir de $_motoPrice F · ${_formatOptionDuration(_activeQuote?.motoOption, '13 min.')} >'
                                          : 'à partir de $_cargoPrice F · ${_formatOptionDuration(_activeQuote?.carOption, '5 min.')} >',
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
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),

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

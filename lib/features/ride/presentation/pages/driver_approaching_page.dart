import 'dart:async';
import 'dart:math' as math;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/services/notification_service.dart';
import 'package:seddo/core/navigation/slide_page_route.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/ride_cancel_result_model.dart';
import 'package:seddo/features/ride/data/models/ride_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/data/services/active_ride_offline_storage.dart';
import 'package:seddo/features/ride/presentation/widgets/active_ride_offline_banner.dart';
import 'package:seddo/services/network_connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:seddo/features/ride/presentation/pages/active_ride_page.dart';
import 'package:seddo/features/ride/presentation/pages/driver_chat_page.dart';
import 'package:seddo/features/ride/presentation/pages/in_app_call_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_booking_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_cancelled_page.dart';
import 'package:seddo/features/ride/presentation/utils/active_ride_navigation_helper.dart';
import 'package:seddo/features/ride/presentation/pages/ride_rating_page.dart';
import 'package:seddo/features/ride/presentation/pages/shared_ride_tracking_page.dart';
import 'package:seddo/features/ride/presentation/widgets/cancel_ride_reason_sheet.dart';
import 'package:seddo/features/home/presentation/widgets/map_marker_helper.dart';
import 'package:seddo/features/ride/data/services/ride_eta_calculator.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/realtime_status_indicator.dart';
import 'package:seddo/features/safety/presentation/widgets/safety_modal_widget.dart';
import 'package:seddo/services/map_style_service.dart';
import 'package:seddo/services/realtime_service.dart';
import 'package:seddo/services/route_service.dart';
import 'package:seddo/features/ride/presentation/utils/vehicle_color_helper.dart';
import 'package:seddo/features/ride/data/services/ride_live_update_service_impl.dart';
import 'package:seddo/features/ride/domain/models/ride_live_update_data.dart';
import 'package:seddo/features/ride/domain/bloc/ride_live_update_bloc.dart';
import 'package:share_plus/share_plus.dart';

/// Écran affiché lorsque le chauffeur est en approche vers le point de départ :
/// - Fullscreen interactive map with:
///   - Pickup pin with floating white badge "Rendez-vous ici" + glowing orange halo
///   - Approaching 3D car with translucent orange halo
///   - Dashed orange route connecting car to pickup + "4 min" pill badge
///   - Back button and recenter button
/// - Bottom sheet:
///   - Header: "Rendez-vous au point de départ" + orange clock pill "4 min"
///   - Card 1: 3D Vehicle image, "MS" avatar, [DK 4521 AB] plate, "Toyota Corolla grise", Moussa • ★ 4,9
///   - Card 2: Code de départ (À donner au chauffeur) + 4 dark boxes [ 4 ] [ 8 ] [ 2 ] [ 1 ]
///   - Card 3: Quick message field "Envoyer un message..." + circular call button
///   - Card 4: 3 action buttons [ Partager ] [ Sécurité ] [ Annuler ]
class DriverApproachingPage extends StatefulWidget {
  final PlaceSearchResult departure;
  final PlaceSearchResult destination;
  final List<PlaceSearchResult> stops;
  final RideOptionModel rideOption;
  final DriverModel driver;
  final List<LatLng> polylinePoints;
  final String departureCode;
  final bool autoStartSimulation;
  final String? rideId;
  final RideService? rideService;
  final String? paymentMethod;
  final String? paymentPhone;

  const DriverApproachingPage({
    super.key,
    required this.departure,
    required this.destination,
    this.stops = const [],
    required this.rideOption,
    required this.driver,
    this.polylinePoints = const [],
    this.departureCode = '4821',
    this.autoStartSimulation = false,
    this.rideId,
    this.rideService,
    this.paymentMethod,
    this.paymentPhone,
  });

  @override
  State<DriverApproachingPage> createState() => _DriverApproachingPageState();
}

class _DriverApproachingPageState extends State<DriverApproachingPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  GoogleMapController? _mapController;
  BitmapDescriptor? _carMarkerIcon;
  BitmapDescriptor? _rendezVousIciMarkerIcon;
  BitmapDescriptor? _etaPillMarkerIcon;

  // Approach Animation State
  AnimationController? _approachController;
  late LatLng _pickupPosition;
  late LatLng _driverInitialPosition;
  late LatLng _currentCarPosition;
  double _currentCarHeading = 0.0;

  List<PlaceSearchResult> _stops = [];

  List<PlaceSearchResult> get _effectiveStops {
    if (_stops.isNotEmpty) return _stops;
    if (widget.stops.isNotEmpty) return widget.stops;
    return ActiveRideNavigationHelper.extractStopsFromRideJson(
      RideService.lastCreatedRideData,
    );
  }

  bool _sameStopList(List<PlaceSearchResult> a, List<PlaceSearchResult> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].fullAddress != b[i].fullAddress ||
          a[i].mainText != b[i].mainText ||
          a[i].latitude != b[i].latitude ||
          a[i].longitude != b[i].longitude) {
        return false;
      }
    }
    return true;
  }

  void _mergeStopsFromPayload(Map<String, dynamic>? payload) {
    final extracted =
        ActiveRideNavigationHelper.extractStopsFromRideJson(payload);
    if (extracted.isEmpty || _sameStopList(_stops, extracted)) return;
    if (mounted) {
      setState(() {
        _stops = extracted;
      });
      _detailsModalSetState?.call(() {});
      _persistLocalState();
    } else {
      _stops = extracted;
    }
  }

  Future<void> _fetchCurrentRideStops() async {
    try {
      final currentRes = await _rideService.getCurrentRide();
      if (!mounted || currentRes == null) return;
      _mergeStopsFromPayload(currentRes);
    } catch (e) {
      debugPrint('[DriverApproachingPage] ⚠️ Erreur getCurrentRide (stops): $e');
    }
  }
  int _remainingEtaMinutes = 4;
  bool _driverArrived = false;
  bool _followCar = true;
  int _lastTickMs = 0;

  // Real road approach route and ETA calculation state (Seddo Note technique)
  List<LatLng> _approachRoutePoints = [];
  List<TrafficSegmentModel> _approachTraffic = [];
  List<LatLng> _tripPolylinePoints = [];
  List<TrafficSegmentModel> _tripTraffic = [];
  int _totalApproachM = 0;
  int _totalApproachS = 0;
  double _remainingDistanceM = 0.0;
  int _currentApproachIndex = 0;
  String _currentEtaLabel = '4 min';

  // Live Ride & Driver State synchronisés avec GET /v1/rides/{id}
  late DriverModel _currentDriver;
  late String _departureCode;
  late RideService _rideService;
  Timer? _ridePollTimer;
  void Function(void Function())? _detailsModalSetState;

  // Realtime Socket.IO streams
  AnimationController? _smoothCarController;

  StreamSubscription<RealtimeRideStatusEvent>? _realtimeStatusSub;
  StreamSubscription<RealtimeDriverLocationEvent>? _realtimeLocationSub;
  StreamSubscription<RealtimeRideEtaEvent>? _realtimeEtaSub;
  StreamSubscription<RealtimeRideRouteEvent>? _realtimeRouteSub;
  StreamSubscription<void>? _realtimeReconnectSub;
  RideLiveUpdateBloc? _liveUpdateBloc;

  DateTime _lastDriverLocationTime = DateTime.now();
  bool _hasReceivedRealtimeGps = false;
  bool _hasBackendRemainingPoints = false;
  bool _useExactRemainingHead = false;
  int _approachRouteVersion = 0;
  DateTime _lastRouteUpdateTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastLiveUpdateSync = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _stalePositionCheckTimer;
  bool _isPositionUpdating = false;

  bool _isOffline = false;
  Timer? _offlineMonitorTimer;
  int _consecutiveOfflineFailures = 0;
  bool _isCheckingConnectivity = false;

  late final AnimationController _sheetAnimationController;
  BitmapDescriptor? _destinationMarkerIcon;
  bool _isNavigatingToActiveRide = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _currentDriver = widget.driver;
    final initialRideId = widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (widget.stops.isNotEmpty) {
      _stops = List<PlaceSearchResult>.from(widget.stops);
    } else {
      final initialStops = ActiveRideNavigationHelper.extractStopsFromRideJson(
        RideService.lastCreatedRideData,
      );
      if (initialStops.isNotEmpty) {
        _stops = initialStops;
      } else {
        final wsStops = ActiveRideNavigationHelper.extractStopsFromRideJson(
          RealtimeService().lastRideStatusEvent?.raw,
        );
        if (wsStops.isNotEmpty) {
          _stops = wsStops;
        } else if (initialRideId.isNotEmpty) {
          final cachedDetailStops =
              ActiveRideNavigationHelper.extractStopsFromRideJson(
            RideService.getCachedRideDetails(initialRideId),
          );
          if (cachedDetailStops.isNotEmpty) {
            _stops = cachedDetailStops;
          }
        }
      }
    }
    // Résolution immédiate de la vraie photo et couleur depuis le cache pour éviter tout délai ou flash
    final cachedRaw = RealtimeService().lastRideStatusEvent?.raw ??
        RideService.lastCreatedRideData;
    if (cachedRaw != null && cachedRaw.isNotEmpty) {
      final parsed = DriverModel.fromRideJson(
        cachedRaw,
        defaultRideType: widget.rideOption.type,
        fallbackPhotoUrl: _currentDriver.photoUrl,
      );
      _currentDriver = _currentDriver.copyWith(
        photoUrl: parsed.photoUrl ?? _currentDriver.photoUrl,
        carColor: parsed.carColor.isNotEmpty &&
                !parsed.carColor.toLowerCase().contains('gris')
            ? parsed.carColor
            : _currentDriver.carColor,
        carModel: parsed.carModel.isNotEmpty
            ? parsed.carModel
            : _currentDriver.carModel,
      );
    }
    _departureCode = widget.departureCode;
    _rideService = widget.rideService ?? RideService();
    _tripPolylinePoints = List.from(widget.polylinePoints);
    _tripTraffic = List.from(widget.rideOption.traffic);
    _approachTraffic = List.from(_currentDriver.approachTraffic);
    _sheetAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );

    final parsedPickupMinutes = int.tryParse(
        widget.rideOption.pickupDuration.replaceAll(RegExp(r'\D'), ''));
    final initialEtaS = _currentDriver.approachDurationS ??
        widget.rideOption.pickupEtaS ??
        (parsedPickupMinutes != null && parsedPickupMinutes > 0
            ? parsedPickupMinutes * 60
            : null) ??
        (_currentDriver.etaMinutes > 0
            ? _currentDriver.etaMinutes * 60
            : null) ??
        240;
    _totalApproachS = initialEtaS;
    _remainingEtaMinutes = (initialEtaS / 60.0).ceil();
    _currentEtaLabel = '$_remainingEtaMinutes min';

    _pickupPosition =
        LatLng(widget.departure.latitude, widget.departure.longitude);

    // Initial position of approaching driver
    _driverInitialPosition = _currentDriver.currentLocation.latitude != 0
        ? _currentDriver.currentLocation
        : LatLng(
            _pickupPosition.latitude + 0.0065,
            _pickupPosition.longitude + 0.0055,
          );

    _currentCarPosition = _driverInitialPosition;
    _currentCarHeading = _currentDriver.heading ??
        _calculateBearing(_driverInitialPosition, _pickupPosition);

    _persistLocalState();
    _startOfflineMonitor();

    NetworkConnectivityService.isConnected.then((online) {
      if (mounted && online && _isOffline) {
        _onNetworkRestored();
      }
    });

    // Initialisation immédiate de l'itinéraire routier d'approche s'il est déjà fourni
    if (_currentDriver.approachPolyline != null &&
        _currentDriver.approachPolyline!.isNotEmpty) {
      final decoded =
          RouteService.decodePolyline(_currentDriver.approachPolyline!);
      if (decoded.length >= 2) {
        _approachRoutePoints = decoded;
        if (_currentDriver.approachDistanceM != null &&
            _currentDriver.approachDistanceM! > 0) {
          _totalApproachM = _currentDriver.approachDistanceM!;
        }
      }
    }

    _loadCustomMarkers();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadApproachRoute();
      }
    });

    final bool isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');

    _approachController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )
      ..addListener(_onApproachTick)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          // Tant que le chauffeur n'a pas cliqué sur "Je suis arrivé"
          // (statut DRIVER_ARRIVED/ARRIVED via WebSocket ou API), le modal ne doit pas afficher "Arrivé".
        }
      });

    // Contrôleur conservé pour cycle de vie sans animation artificielle
    _smoothCarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );

    if (widget.autoStartSimulation && !isTest) {
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) {
          _approachController?.forward();
        }
      });
    }

    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'seddo_active_ride';
    if (effectiveRideId.isNotEmpty) {
      // 1. Appel REST initial pour obtenir l'état complet
      _fetchRideDetails(effectiveRideId);
      if (_stops.isEmpty) {
        _fetchCurrentRideStops();
      }

      // 2. Connexion WebSocket unique et adhésion au canal ride:{id}
      RealtimeService().connect();
      RealtimeService().joinRide(effectiveRideId);

      // 3. Initialisation du suivi sur écran verrouillé (Live Activity iOS / Live Update Android)
      _liveUpdateBloc = RideLiveUpdateBloc(service: RideLiveUpdateServiceImpl());
      _liveUpdateBloc?.add(InitializeLiveUpdateEvent(
        rideId: effectiveRideId,
        driver: widget.driver,
        departure: widget.departure,
        destination: widget.destination,
        initialStatus: RideStatus.driverAssigned,
      ));

      // Déclenchement direct immédiat pour garantir l'affichage sans délai
      _syncLiveUpdate(progress: 0.05, etaMinutes: _remainingEtaMinutes);

      // Traiter immédiatement le dernier statut en mémoire WebSocket
      final cachedStatus = RealtimeService().lastRideStatusEvent;
      if (cachedStatus != null && effectiveRideId.isNotEmpty) {
        final matchesRide = cachedStatus.rideId.isNotEmpty &&
            (cachedStatus.rideId == effectiveRideId ||
                cachedStatus.rideId.endsWith(effectiveRideId) ||
                effectiveRideId.endsWith(cachedStatus.rideId));
        if (matchesRide) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _handleRealtimeRideStatus(cachedStatus);
            }
          });
        }
      }

      // Écoute du statut de la course (ride.status)
      _realtimeStatusSub = RealtimeService().rideStatusStream.listen((event) {
        if (!mounted) return;
        final matchesRide = event.rideId.isEmpty ||
            event.rideId == effectiveRideId ||
            event.rideId.endsWith(effectiveRideId) ||
            effectiveRideId.endsWith(event.rideId);
        if (matchesRide) {
          _handleRealtimeRideStatus(event);
        }
      });

      // Écoute de la position GPS du chauffeur (driver.location)
      _realtimeLocationSub = RealtimeService().driverLocationStream.listen((event) {
        if (!mounted) return;
        final matchesRide = event.rideId == null ||
            event.rideId!.isEmpty ||
            event.rideId == effectiveRideId ||
            event.rideId!.endsWith(effectiveRideId) ||
            effectiveRideId.endsWith(event.rideId!);
        if (matchesRide) {
          _handleRealtimeDriverLocation(event);
        }
      });

      // Écoute du temps restant estimé (ride.eta)
      _realtimeEtaSub = RealtimeService().rideEtaStream.listen((event) {
        if (!mounted) return;
        final matchesRide = event.rideId == null ||
            event.rideId!.isEmpty ||
            event.rideId == effectiveRideId ||
            event.rideId!.endsWith(effectiveRideId) ||
            effectiveRideId.endsWith(event.rideId!);
        if (matchesRide) {
          _handleRealtimeEta(event);
        }
      });

      // Écoute des mises à jour d'itinéraire (ride.route.updated)
      _realtimeRouteSub = RealtimeService().rideRouteStream.listen((event) {
        if (!mounted) return;
        final matchesRide = event.rideId == null ||
            event.rideId!.isEmpty ||
            event.rideId == effectiveRideId ||
            event.rideId!.endsWith(effectiveRideId) ||
            effectiveRideId.endsWith(event.rideId!);
        if (matchesRide) {
          _handleRealtimeRoute(event);
        }
      });

      // Resynchronisation REST dès reconnexion (PDF page 7 & 8)
      _realtimeReconnectSub = RealtimeService().onReconnect.listen((_) {
        if (mounted) {
          _fetchRideDetails(effectiveRideId);
        }
      });

      // Filet de sécurité actif : rafraîchissement périodique (toutes les 6s) pour garantir la synchronisation
      if (!isTest) {
        _ridePollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
          if (mounted && !_driverArrived) {
            _fetchRideDetails(effectiveRideId);
          }
        });
      }
    }

    // Détection d'absence de position > 30s (PDF page 8 & 9)
    _stalePositionCheckTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && !_driverArrived) {
        final elapsed =
            DateTime.now().difference(_lastDriverLocationTime).inSeconds;
        if (elapsed >= 30 && !_isPositionUpdating) {
          setState(() {
            _isPositionUpdating = true;
          });
        } else if (elapsed < 30 && _isPositionUpdating) {
          setState(() {
            _isPositionUpdating = false;
          });
        }
      }
    });
  }

  bool _isCancelledHandling = false;

  void _onDriverCancelled(RealtimeRideStatusEvent event) {
    if (_isCancelledHandling || !mounted) return;
    _isCancelledHandling = true;

    _cleanupTimersAndSubs();
    _approachController?.stop();
    HapticFeedback.heavyImpact();

    // Notification locale en avant-plan et arrière-plan
    NotificationService().showDriverCancelledNotification(
      reason: event.cancellationReason ?? 'Le chauffeur a annulé la course en cours de route.',
    );

    // Mettre à jour l'affichage sur la carte
    setState(() {
      _remainingEtaMinutes = 0;
      _driverArrived = false;
    });

    final reasonText = event.cancellationReason ??
        (event.raw['reason'] as String?) ??
        (event.raw['cancelReason'] as String?) ??
        'Annulée par le chauffeur en cours de route';

    // Fermer tout dialogue, modal ou sheet actuellement ouvert
    Navigator.of(context, rootNavigator: true)
        .popUntil((route) => route.isFirst || route is! PopupRoute);

    // Alerte modale rouge impossible à rater "à l'œil nu"
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => PopScope(
        canPop: false,
        child: Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: AppColors.white,
          insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(
                    color: AppColors.cancelLightBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.cancel_rounded,
                    size: 38,
                    color: AppColors.cancelRed,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Course annulée par le chauffeur',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppColors.slateDark,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Le chauffeur a annulé la prise en charge alors qu\'il était en route. Aucun frais ne vous est facturé et votre remboursement intégral à 100% est validé.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: AppColors.neutralIconGrey,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(dialogCtx).pop();
                      Navigator.of(context).pushReplacement(
                        SlideRightToLeftRoute(
                          page: RideBookingPage(
                            departure: widget.departure,
                            destination: widget.destination,
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      'Commander un autre chauffeur',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: TextButton(
                    onPressed: () {
                      Navigator.of(dialogCtx).pop();
                      Navigator.of(context).pushReplacement(
                        SlideRightToLeftRoute(
                          page: RideCancelledPage(
                            rideOption: widget.rideOption,
                            departure: widget.departure,
                            destination: widget.destination,
                            refundAmount: widget.rideOption.price,
                            cancellationFee: 0,
                            reason: reasonText,
                          ),
                        ),
                      );
                    },
                    child: Text(
                      'Voir le remboursement',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.neutralIconGrey,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _handleRealtimeRideStatus(RealtimeRideStatusEvent event) {
    final s = event.status.toUpperCase();
    final isCancelled = s.contains('CANCEL') ||
        s.contains('REJECT') ||
        s.contains('DECLIN') ||
        s.contains('ABORT') ||
        s == 'NO_DRIVER' ||
        s == 'NO_SHOW';

    if (isCancelled) {
      _onDriverCancelled(event);
      return;
    }

    if (s == 'IN_PROGRESS' ||
        s == 'STARTED' ||
        s == 'RIDE_STARTED' ||
        s == 'TRIP' ||
        s == 'ON_TRIP' ||
        s == 'INPROGRESS' ||
        s.contains('START') ||
        s.contains('PROGRESS') ||
        s == 'ONGOING') {
      _cleanupTimersAndSubs();
      startRide();
      return;
    }

    // Déclencher "Arrivé" UNIQUEMENT lorsque le chauffeur a explicitement cliqué sur "Je suis arrivé"
    // (ne jamais matcher DRIVER_ARRIVING / ARRIVING / PICKUP).
    if (s == 'DRIVER_ARRIVED' ||
        s == 'ARRIVED' ||
        s == 'DRIVER_AT_PICKUP' ||
        s == 'AT_PICKUP') {
      _onDriverReachedPickup();
    }

    if (event.departureCode != null && event.departureCode!.isNotEmpty) {
      setState(() {
        _departureCode = event.departureCode!;
      });
    }

    if (event.driver != null) {
      final previousColor = _currentDriver.carColor;
      final previousName = _currentDriver.name;
      final previousPhoto = _currentDriver.photoUrl;
      final resolvedDriver = event.raw.isNotEmpty
          ? DriverModel.fromRideJson(
              event.raw,
              defaultRideType: widget.rideOption.type,
              fallbackCarColor: previousColor,
              fallbackName: previousName,
              fallbackPhotoUrl: previousPhoto,
            )
          : event.driver!;
      setState(() {
        _currentDriver = resolvedDriver;
      });
      if (_currentDriver.carColor != previousColor) {
        _updateCarMarkerColor(_currentDriver.carColor);
      }
    }

    // Mise à jour de la polyline et des arrêts si renvoyés dans le statut
    final raw = event.raw;
    _mergeStopsFromPayload(raw);
    final rideObj = raw['ride'] is Map<String, dynamic>
        ? raw['ride'] as Map<String, dynamic>
        : (raw['data'] is Map<String, dynamic>
            ? raw['data'] as Map<String, dynamic>
            : raw);
    final plannedPoly = rideObj['plannedPolyline'] as String? ??
        (rideObj['route'] is Map ? rideObj['route']['polyline'] as String? : null);
    if (plannedPoly != null && plannedPoly.isNotEmpty) {
      final now = DateTime.now();
      final isRecentReroute =
          now.difference(_lastRouteUpdateTime).inSeconds < 8;
      if (!isRecentReroute) {
        final tripPts = RouteService.decodePolyline(plannedPoly);
        if (tripPts.length >= 2) {
          _tripPolylinePoints = tripPts;
        }
      }
    }
  }

  void _handleRealtimeDriverLocation(RealtimeDriverLocationEvent event) {
    if (event.location.latitude == 0 && event.location.longitude == 0) return;

    _lastDriverLocationTime = DateTime.now();
    _hasReceivedRealtimeGps = true;
    if (_isPositionUpdating) {
      setState(() {
        _isPositionUpdating = false;
      });
    }

    final heading = event.heading ?? _currentCarHeading;

    // 1. polyline : mise à jour temps réel immédiate (filtre uniquement les versions obsolètes)
    final isOlderVersion =
        event.version > 0 && event.version < _approachRouteVersion;

    if (event.remainingPoints.length >= 2 && !isOlderVersion) {
      setState(() {
        _hasBackendRemainingPoints = true;
        _useExactRemainingHead = true;
        _approachRoutePoints = List<LatLng>.from(event.remainingPoints);
        _currentApproachIndex = 0;
        if (event.traffic.isNotEmpty) {
          _approachTraffic = event.traffic;
        }
      });
    } else {
      _useExactRemainingHead = false;
      if (event.traffic.isNotEmpty) {
        setState(() {
          _approachTraffic = event.traffic;
        });
      }
    }

    // 2. remainingM, etaS : distance et temps restants, barre de progression, Live Activity
    final effectiveRemainingM = event.remainingM ?? event.distanceMeters;
    if (effectiveRemainingM != null && effectiveRemainingM > 0) {
      if (_totalApproachM <= 0) {
        _totalApproachM = effectiveRemainingM.round();
      } else if (effectiveRemainingM > _totalApproachM) {
        _totalApproachM = effectiveRemainingM.round();
      }
      setState(() {
        _remainingDistanceM = effectiveRemainingM;
      });
    } else if (_approachRoutePoints.length >= 2) {
      final nearestIdx = RideEtaCalculator.nearestIndex(
        _approachRoutePoints,
        event.location,
        _currentApproachIndex,
      );
      _currentApproachIndex = nearestIdx;
      final calcRemM = RideEtaCalculator.remainingMeters(
        _approachRoutePoints,
        nearestIdx,
        event.location,
      );
      if (_totalApproachM <= 0 || calcRemM > _totalApproachM) {
        _totalApproachM = calcRemM.round();
      }
      setState(() {
        _remainingDistanceM = calcRemM;
      });
    }

    final effectiveEtaS = event.etaS;
    if (!_driverArrived) {
      if (effectiveEtaS != null &&
          effectiveEtaS > 0 &&
          !(effectiveEtaS <= 15 && _totalApproachS > 60)) {
        final mins = (effectiveEtaS / 60.0).ceil();
        _setEtaLabel('$mins min', mins);
        _syncLiveUpdate(etaMinutes: mins);
      } else if (event.etaMinutes != null &&
          event.etaMinutes! > 0 &&
          !(event.etaMinutes == 1 && _totalApproachS > 120)) {
        _setEtaLabel('${event.etaMinutes} min', event.etaMinutes!);
        _syncLiveUpdate(etaMinutes: event.etaMinutes!);
      } else {
        _syncLiveUpdate(etaMinutes: _remainingEtaMinutes);
      }
    }

    // 3. phase : APPROACH (vers le client) ou TRIP (vers la destination)
    if (event.phase != null) {
      final p = event.phase!.toUpperCase();
      if ((p == 'TRIP' || p == 'IN_PROGRESS' || p == 'STARTED') && !_isNavigatingToActiveRide) {
        _cleanupTimersAndSubs();
        startRide();
        return;
      }
    }

    // Ne JAMAIS passer en état "Arrivé" automatiquement par proximité GPS (<= 25m) :
    // le modal ne doit afficher "Arrivé" qu'une fois que le chauffeur a cliqué sur "Je suis arrivé"
    // (statut officiel DRIVER_ARRIVED / ARRIVED reçu via WebSocket ou API).

    // 4. animateMs, lat, lng, heading : mise à jour voiture et caméra
    final hasFreshRemaining = event.remainingPoints.length >= 2 && !isOlderVersion;
    updateDriverGpsLocation(
      event.location,
      heading: heading,
      animateMs: event.animateMs,
      preserveRouteHead: hasFreshRemaining,
    );
  }

  void _handleRealtimeEta(RealtimeRideEtaEvent event) {
    if (_driverArrived) return;
    if (event.etaMinutes > 0) {
      _setEtaLabel('${event.etaMinutes} min', event.etaMinutes);
    }
    if (event.distanceMeters != null && event.distanceMeters! > 0) {
      setState(() {
        _remainingDistanceM = event.distanceMeters!.toDouble();
      });
    }
  }

  void _handleRealtimeRoute(RealtimeRideRouteEvent event) {
    if (event.points.length >= 2) {
      final raw = event.raw;
      final phase = (raw['phase'] ?? raw['routeType'] ?? raw['type'])?.toString().toUpperCase();
      final now = DateTime.now();
      _approachRouteVersion =
          event.version > 0 ? event.version : (_approachRouteVersion + 1);
      _lastRouteUpdateTime = now;

      setState(() {
        if (phase == 'TRIP' || phase == 'DESTINATION') {
          _tripPolylinePoints = event.points;
          if (event.traffic.isNotEmpty) {
            _tripTraffic = event.traffic;
          }
        } else {
          _hasBackendRemainingPoints = true;
          _approachRoutePoints = event.points;
          _currentApproachIndex = 0;
          if (event.traffic.isNotEmpty) {
            _approachTraffic = event.traffic;
          }
        }
      });
      if (phase != 'TRIP' &&
          phase != 'DESTINATION' &&
          !_driverArrived &&
          event.durationSeconds != null &&
          event.durationSeconds! > 0) {
        final mins = (event.durationSeconds! / 60.0).ceil();
        _setEtaLabel('$mins min', mins);
      }
    }
  }

  void _cleanupTimersAndSubs() {
    _offlineMonitorTimer?.cancel();
    _ridePollTimer?.cancel();
    _stalePositionCheckTimer?.cancel();
    _approachController?.stop();
    _smoothCarController?.stop();
    _realtimeStatusSub?.cancel();
    _realtimeLocationSub?.cancel();
    _realtimeEtaSub?.cancel();
    _realtimeRouteSub?.cancel();
    _realtimeReconnectSub?.cancel();
    _liveUpdateBloc?.close();
    _liveUpdateBloc = null;
  }

  void _persistLocalState() {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'current';
    ActiveRideOfflineStorage.saveActiveRide(
      rideId: effectiveRideId,
      status: _driverArrived ? 'ARRIVED' : 'EN_ROUTE',
      departure: widget.departure,
      destination: widget.destination,
      stops: _effectiveStops,
      driver: _currentDriver,
      rideOption: widget.rideOption,
      departureCode: _departureCode,
      polylinePoints: _tripPolylinePoints,
      lastDriverLocation: _currentCarPosition,
      lastDriverHeading: _currentCarHeading,
      lastDriverLocationTime: _lastDriverLocationTime,
    );
  }

  void _startOfflineMonitor() {
    _offlineMonitorTimer?.cancel();
    _offlineMonitorTimer =
        Timer.periodic(const Duration(seconds: 4), (_) async {
      if (!mounted || _isCheckingConnectivity) return;
      _isCheckingConnectivity = true;
      try {
        final isSocketConnected = RealtimeService().isConnected;
        final online = isSocketConnected || await NetworkConnectivityService.isConnected;
        if (!mounted) return;
        if (!online) {
          _consecutiveOfflineFailures++;
          if (_consecutiveOfflineFailures >= 3 && !_isOffline) {
            setState(() {
              _isOffline = true;
            });
            _approachController?.stop();
            _smoothCarController?.stop();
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
    });
  }

  Future<void> _onNetworkRestored() async {
    debugPrint(
        '[DriverApproachingPage] 🌐 Réseau rétabli ! Démarrage de la séquence automatique...');
    _consecutiveOfflineFailures = 0;
    NetworkConnectivityService.markOnline();

    // 1. Retrait immédiat de la bannière et reprise de l'animation
    if (mounted) {
      setState(() {
        _isOffline = false;
      });
      if (_approachController != null &&
          !_approachController!.isAnimating &&
          !_driverArrived) {
        _approachController!.forward();
      }
    }

    // 2. Reconnexion WebSocket automatique
    RealtimeService().connect();
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (effectiveRideId.isNotEmpty) {
      RealtimeService().joinRide(effectiveRideId);
      _fetchRideDetails(effectiveRideId);
    }

    // 3. Appel GET /v1/rides/current pour récupérer l'état réel
    try {
      final currentRes = await _rideService.getCurrentRide();
      if (!mounted) return;
      final ride = currentRes?['ride'] as Map<String, dynamic>?;
      if (ride != null) {
        final status = (ride['status'] as String? ?? '').toUpperCase();
        if (status == 'COMPLETED' ||
            status.startsWith('CANCEL') ||
            status == 'NO_DRIVER' ||
            status == 'NO_SHOW') {
          await ActiveRideOfflineStorage.clearActiveRide();
          if (!mounted) return;
          if (status == 'COMPLETED') {
            _syncLiveUpdate(progress: 1.0, etaMinutes: 0, statusLabel: 'Course terminée');
            if (effectiveRideId.isNotEmpty) {
              RideService.lastCompletedRideId = effectiveRideId;
              SharedPreferences.getInstance().then((prefs) {
                prefs.setString('seddo_last_completed_ride_id', effectiveRideId);
              });
            }
            Navigator.of(context).pushReplacement(
              SlideRightToLeftRoute(
                page: RideRatingPage(
                  departure: widget.departure,
                  destination: widget.destination,
                  driver: _currentDriver,
                  rideOption: widget.rideOption,
                  arrivalTime: widget.rideOption.estimatedArrival,
                  rideId: effectiveRideId,
                  rideService: _rideService,
                ),
              ),
            );
          } else {
            Navigator.of(context).pushReplacement(
              SlideRightToLeftRoute(
                page: RideCancelledPage(
                  rideOption: widget.rideOption,
                  departure: widget.departure,
                  destination: widget.destination,
                ),
              ),
            );
          }
          return;
        } else {
          _applyRideDetails(ride);
        }
      }
    } catch (_) {}

    // 4. Envoi de la file d'attente
    try {
      await ActiveRideOfflineStorage.flushQueue(_rideService);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _consecutiveOfflineFailures = 0;
      NetworkConnectivityService.isConnected.then((online) {
        if (mounted && online && _isOffline) {
          _onNetworkRestored();
        }
      });
      final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
      if (effectiveRideId != null && effectiveRideId.isNotEmpty) {
        if (!RealtimeService().isConnected) {
          RealtimeService().connect();
          RealtimeService().joinRide(effectiveRideId);
        }
        _fetchRideDetails(effectiveRideId);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cleanupTimersAndSubs();
    final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
    if (!_isNavigatingToActiveRide &&
        effectiveRideId != null &&
        effectiveRideId.isNotEmpty) {
      RealtimeService().leaveRide(effectiveRideId);
    }
    _approachController?.dispose();
    _smoothCarController?.dispose();
    _sheetAnimationController.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  /// Interroge GET /v1/rides/{id} : vue client (chauffeur, code de départ, paiement)
  Future<void> _fetchRideDetails(String id) async {
    try {
      final data = await _rideService.getRideDetails(id);
      if (data != null && mounted) {
        _applyRideDetails(data);
      }
    } catch (e) {
      debugPrint('[DriverApproachingPage] ⚠️ Erreur getRideDetails: $e');
    }
  }

  /// Applique les données retournées par GET /v1/rides/{id} dans le modal et l'écran
  void _applyRideDetails(Map<String, dynamic> data) {
    if (!mounted) return;

    _mergeStopsFromPayload(data);

    final rideObj = data['ride'] is Map<String, dynamic>
        ? data['ride'] as Map<String, dynamic>
        : data;

    final status = (rideObj['status'] as String? ?? '').toUpperCase();
    final routeObj = rideObj['route'] is Map
        ? Map<String, dynamic>.from(rideObj['route'] as Map)
        : (data['route'] is Map
            ? Map<String, dynamic>.from(data['route'] as Map)
            : null);
    final phase = (routeObj?['phase'] as String? ?? '').toUpperCase();
    final startedAt = rideObj['startedAt'];
    final arrivedAt = rideObj['arrivedAt'];

    // 1. Course annulée
    final isCancelled = status.contains('CANCEL') ||
        status.contains('REJECT') ||
        status.contains('DECLIN') ||
        status.contains('ABORT') ||
        status == 'NO_DRIVER' ||
        status == 'NO_SHOW';

    if (isCancelled) {
      _onDriverCancelled(RealtimeRideStatusEvent(
        rideId: widget.rideId ?? '',
        status: status,
        timestamp: DateTime.now(),
        cancellationReason: (rideObj['cancelReason'] ?? rideObj['reason'])?.toString() ??
            'Annulée par le chauffeur en cours de route',
        raw: rideObj,
      ));
      return;
    }

    // 2. Chauffeur a validé le code client et démarré la course
    // Uniquement quand status == 'IN_PROGRESS' ou phase == 'TRIP' ou startedAt non nul
    final isTripStarted = (status == 'IN_PROGRESS' ||
            phase == 'TRIP' ||
            (startedAt != null && startedAt.toString().isNotEmpty)) &&
        phase != 'APPROACH';

    if (isTripStarted) {
      _ridePollTimer?.cancel();
      _approachController?.stop();
      startRide();
      return;
    }

    // 3. Extraction du vrai code de départ retourné par l'API
    final newCode =
        DriverModel.extractDepartureCode(data, fallback: _departureCode);

    // 4. Extraction du vrai chauffeur retourné par l'API (avec position, heading et infos véhicule)
    final hasDriver = rideObj['driver'] != null ||
        rideObj['carModel'] != null ||
        rideObj['vehicle'] != null;
    final previousColor = _currentDriver.carColor;
    final previousName = _currentDriver.name;
    final previousPhoto = _currentDriver.photoUrl;
    DriverModel updatedDriver = _currentDriver;
    if (hasDriver) {
      updatedDriver = DriverModel.fromRideJson(
        data,
        defaultRideType: widget.rideOption.type,
        fallbackCarColor: previousColor,
        fallbackName: previousName,
        fallbackPhotoUrl: previousPhoto,
      );
    }

    // 5. Statut d'arrivée du chauffeur :
    // Uniquement lorsque le chauffeur a cliqué sur "Je suis arrivé" (statut officiel arrivé),
    // jamais tant que la course est encore en approche (ACCEPTED / DRIVER_ASSIGNED / EN_ROUTE / DRIVER_ARRIVING).
    final isExplicitlyApproaching = status == 'ACCEPTED' ||
        status == 'DRIVER_ASSIGNED' ||
        status == 'ASSIGNED' ||
        status == 'EN_ROUTE' ||
        status == 'DRIVER_EN_ROUTE' ||
        status == 'APPROACHING' ||
        status == 'DRIVER_ARRIVING' ||
        status == 'ARRIVING';
    final arrivedAtStr = arrivedAt?.toString().trim() ?? '';
    final isArrived = !isExplicitlyApproaching &&
        (status == 'DRIVER_ARRIVED' ||
            status == 'ARRIVED' ||
            status == 'DRIVER_AT_PICKUP' ||
            status == 'AT_PICKUP' ||
            (arrivedAtStr.isNotEmpty && arrivedAtStr.toLowerCase() != 'null'));
    if (routeObj != null) {
      final polylineStr = routeObj['polyline'] as String?;
      // Ne jamais écraser un tracé temps réel WebSocket avec un polyline REST potentiellement en cache
      if (polylineStr != null &&
          polylineStr.isNotEmpty &&
          (!_hasBackendRemainingPoints || _approachRoutePoints.length < 2)) {
        final pts = RouteService.decodePolyline(polylineStr);
        if (pts.length >= 2) {
          _approachRoutePoints = pts;
          _currentApproachIndex = 0;
        }
      }
      final durS = (routeObj['durationS'] as num?)?.toInt();
      if (durS != null && durS > 0) {
        _totalApproachS = durS;
      }
      final distM = (routeObj['distanceM'] as num?)?.toInt();
      if (distM != null && distM > 0) {
        _totalApproachM = distM;
      }
      final rawTraffic = routeObj['traffic'] as List<dynamic>?;
      if (rawTraffic != null &&
          (!_hasBackendRemainingPoints || _approachTraffic.isEmpty)) {
        _approachTraffic = rawTraffic
            .whereType<Map<String, dynamic>>()
            .map((item) => TrafficSegmentModel.fromJson(item))
            .toList();
      }
    }

    // 7. Polyline et trafic de la course prévus (plannedPolyline & plannedTraffic)
    final plannedPolyStr = rideObj['plannedPolyline'] as String?;
    if (plannedPolyStr != null && plannedPolyStr.isNotEmpty) {
      final tripPts = RouteService.decodePolyline(plannedPolyStr);
      if (tripPts.length >= 2) {
        _tripPolylinePoints = tripPts;
      }
    }
    final rawPlannedTraffic = rideObj['plannedTraffic'] as List<dynamic>?;
    if (rawPlannedTraffic != null) {
      _tripTraffic = rawPlannedTraffic
          .whereType<Map<String, dynamic>>()
          .map((item) => TrafficSegmentModel.fromJson(item))
          .toList();
    }

    // 8. Temps d'approche restant (ETA réel renvoyé par l'API, y compris durationS: 688)
    int? parseSec(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toInt();
      if (v is String) return num.tryParse(v)?.toInt();
      return null;
    }

    final driverMap = rideObj['driver'] is Map
        ? Map<String, dynamic>.from(rideObj['driver'] as Map)
        : null;
    final routeDurS = parseSec(routeObj?['durationS'] ??
        routeObj?['etaS'] ??
        routeObj?['durationSeconds']);
    final rideDurS = parseSec(rideObj['pickupEtaS'] ??
        rideObj['etaS'] ??
        rideObj['durationS'] ??
        rideObj['durationSeconds'] ??
        data['durationS'] ??
        (parseSec(rideObj['etaMinutes']) != null
            ? parseSec(rideObj['etaMinutes'])! * 60
            : null) ??
        (parseSec(driverMap?['etaMinutes']) != null
            ? parseSec(driverMap?['etaMinutes'])! * 60
            : null) ??
        driverMap?['etaS']);

    final int? etaSecondsFromApi = (routeDurS != null && routeDurS > 15)
        ? routeDurS
        : (rideDurS ?? routeDurS);

    if (etaSecondsFromApi != null && etaSecondsFromApi > 0) {
      _totalApproachS = etaSecondsFromApi;
    }

    final etaFromApi = etaSecondsFromApi != null && etaSecondsFromApi > 0
        ? (etaSecondsFromApi / 60.0).ceil()
        : null;

    setState(() {
      _departureCode = newCode;
      _currentDriver = updatedDriver;
    });
    _detailsModalSetState?.call(() {});
    if (updatedDriver.carColor != previousColor) {
      _updateCarMarkerColor(updatedDriver.carColor);
    }

    if (isArrived && !_driverArrived) {
      _onDriverReachedPickup();
    } else if (!_driverArrived && etaFromApi != null && etaFromApi > 0) {
      _setEtaLabel('$etaFromApi min', etaFromApi);
      _syncLiveUpdate(etaMinutes: etaFromApi);
    } else if (!_driverArrived) {
      _syncLiveUpdate(etaMinutes: _remainingEtaMinutes);
    }

    // Synchronisation de la position GPS REST uniquement si aucun signal WebSocket récent
    // (évite que le polling REST en cache fasse sauter la voiture en arrière ou hors route).
    final hasRecentRealtimeGps = _hasReceivedRealtimeGps &&
        DateTime.now().difference(_lastDriverLocationTime).inSeconds < 15;
    if (!hasRecentRealtimeGps &&
        updatedDriver.currentLocation.latitude != 0 &&
        updatedDriver.currentLocation.longitude != 0 &&
        (updatedDriver.currentLocation.latitude !=
                _currentCarPosition.latitude ||
            updatedDriver.currentLocation.longitude !=
                _currentCarPosition.longitude)) {
      final heading = updatedDriver.heading ??
          _calculateBearing(
              _currentCarPosition, updatedDriver.currentLocation);
      _currentCarPosition = updatedDriver.currentLocation;
      _currentCarHeading = heading;
      if (etaSecondsFromApi == null) {
        _updateEtaAndDistance(updatedDriver.currentLocation);
      }

      // Si aucun polyline backend n'est fourni et qu'on n'a pas encore de tracé, charger la route
      if (_approachRoutePoints.isEmpty) {
        _loadApproachRoute();
      }
    }
  }

  /// Charge l'itinéraire routier réel entre la position du chauffeur et le point de départ
  Future<void> _loadApproachRoute() async {
    // Si l'itinéraire routier réel a déjà été initialisé (ex. depuis l'API backend), ne pas l'écraser
    if (_approachRoutePoints.length >= 2) return;

    final bool isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isTest && widget.rideService == null) {
      _setupFallbackApproachRoute();
      return;
    }

    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (effectiveRideId.isNotEmpty) {
      // Pour une course réelle connectée au backend, le client ne recalcule JAMAIS la route lui-même.
      // L'itinéraire provient EXCLUSIVEMENT du backend via WebSocket (ride.route.updated) ou REST.
      _fetchRideDetails(effectiveRideId);
      return;
    }

    if (isTest) {
      _setupFallbackApproachRoute();
      return;
    }
    try {
      final routeDetails = await RouteService().getRoute(
        origin: _currentCarPosition,
        destination: _pickupPosition,
      );
      if (routeDetails.polylinePoints.length >= 2 && mounted) {
        final totalMeters = (routeDetails.distanceKm * 1000).round();
        final calculatedMeters = RideEtaCalculator.remainingMeters(
          routeDetails.polylinePoints,
          0,
          _currentCarPosition,
        ).round();

        setState(() {
          _approachRoutePoints = routeDetails.polylinePoints;
          _totalApproachM = totalMeters > 0 ? totalMeters : calculatedMeters;
          if (_totalApproachS <= 0) {
            _totalApproachS = routeDetails.durationMinutes * 60;
          }
        });
        _updateEtaAndDistance(_currentCarPosition);
        return;
      }
    } catch (e) {
      debugPrint('[DriverApproachingPage] ⚠️ Erreur getRoute approach: $e');
    }

    if (mounted) {
      _setupFallbackApproachRoute();
    }
  }

  void _setupFallbackApproachRoute() {
    // Suit impérativement les axes routiers en grille (ne coupe jamais en diagonale à travers les bâtiments)
    final streetRoute = RouteService().getStreetAlignedRoute(
      _currentCarPosition,
      _pickupPosition,
    );
    final points = streetRoute.polylinePoints;
    final calculatedMeters = RideEtaCalculator.remainingMeters(
      points,
      0,
      _currentCarPosition,
    ).round();

    setState(() {
      _approachRoutePoints = points;
      _totalApproachM = calculatedMeters > 0 ? calculatedMeters : 1500;
      if (_totalApproachS <= 0) {
        _totalApproachS = streetRoute.durationMinutes * 60;
      }
    });
    _updateEtaAndDistance(_currentCarPosition);
  }

  /// Calcule en temps réel la distance restante et l'ETA le long de la ligne
  /// selon les formules de la note technique Seddo (Pages 2-4)
  void _updateEtaAndDistance(LatLng carPos, {int? overrideEtaSeconds}) {
    if (_approachRoutePoints.isEmpty) return;

    final idx = RideEtaCalculator.nearestIndex(
      _approachRoutePoints,
      carPos,
      _currentApproachIndex,
    );
    _currentApproachIndex = idx;

    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (effectiveRideId.isNotEmpty && overrideEtaSeconds == null) {
      // Pour une course réelle connectée au backend, toutes les valeurs d'ETA et de distance
      // proviennent EXCLUSIVEMENT du backend via WebSocket (ride.eta, driver.location) ou REST.
      // Aucun recalcul local côté front !
      return;
    }

    final remM = RideEtaCalculator.remainingMeters(
      _approachRoutePoints,
      idx,
      carPos,
    );
    _remainingDistanceM = remM;

    final int remS;
    if (overrideEtaSeconds != null && overrideEtaSeconds > 0) {
      remS = overrideEtaSeconds;
    } else if (_totalApproachS > 0 && _totalApproachM > 0) {
      final ratio = (remM / _totalApproachM).clamp(0.0, 1.0);
      remS = (_totalApproachS * ratio).round();
    } else if (_approachTraffic.isNotEmpty) {
      remS = RideEtaCalculator.weightedRemainingSeconds(
        pts: _approachRoutePoints,
        fromIndex: idx,
        driver: carPos,
        traffic: _approachTraffic,
        totalS: _totalApproachS > 0 ? _totalApproachS : 240,
        totalM: _totalApproachM > 0 ? _totalApproachM : remM.round(),
      );
    } else if (_tripTraffic.isNotEmpty) {
      remS = RideEtaCalculator.weightedRemainingSeconds(
        pts: _approachRoutePoints,
        fromIndex: idx,
        driver: carPos,
        traffic: _tripTraffic,
        totalS: _totalApproachS > 0 ? _totalApproachS : 240,
        totalM: _totalApproachM > 0 ? _totalApproachM : remM.round(),
      );
    } else if (widget.rideOption.traffic.isNotEmpty) {
      remS = RideEtaCalculator.weightedRemainingSeconds(
        pts: _approachRoutePoints,
        fromIndex: idx,
        driver: carPos,
        traffic: widget.rideOption.traffic,
        totalS: _totalApproachS > 0 ? _totalApproachS : 240,
        totalM: _totalApproachM > 0 ? _totalApproachM : remM.round(),
      );
    } else {
      remS = RideEtaCalculator.remainingSeconds(
        remainingM: remM,
        totalM: _totalApproachM > 0 ? _totalApproachM : remM.round(),
        totalS: _totalApproachS > 0 ? _totalApproachS : 240,
      );
    }

    final label = RideEtaCalculator.etaLabel(
      remS,
      remM,
      isDriverArrived: _driverArrived,
    );
    final remainingMinutes = (remS / 60.0).ceil();

    _setEtaLabel(
      _driverArrived ? 'ride.arrived'.tr() : label,
      remainingMinutes,
    );

    // Tant que le chauffeur n'a pas cliqué sur "Je suis arrivé" sur son téléphone,
    // le statut d'arrivée reste strictement false et le modal n'affiche jamais "Arrivé".
  }

  void _syncLiveUpdate({double? progress, int? etaMinutes, String? statusLabel}) {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'seddo_active_ride';

    final effEta = etaMinutes ?? _remainingEtaMinutes;
    // Progression continue de gauche (départ: 0.05) vers la droite (arrivé: 1.0)
    final double computedProgress;
    if (_driverArrived) {
      computedProgress = 1.0;
    } else if (progress != null) {
      computedProgress = progress;
    } else if (_approachController != null && _approachController!.isAnimating) {
      computedProgress = _approachController!.value.clamp(0.05, 1.0);
    } else if (_totalApproachM > 0) {
      final ratio =
          (1.0 - (_remainingDistanceM / _totalApproachM)).clamp(0.05, 0.98);
      computedProgress = ratio;
    } else {
      computedProgress = 0.05;
    }

    final effLabel = statusLabel ??
        (_driverArrived ? 'Votre chauffeur est arrivé' : 'Chauffeur en approche');

    try {
      RideLiveUpdateServiceImpl().updateLiveUpdate(
        RideLiveUpdateData(
          rideId: effectiveRideId,
          driverName: _currentDriver.name,
          carModel: _currentDriver.carModel,
          carColor: _currentDriver.carColor,
          licensePlate: _currentDriver.licensePlate,
          departureText: widget.departure.mainText,
          destinationText: widget.destination.mainText,
          statusLabel: effLabel,
          phase: _driverArrived
              ? RideLiveUpdatePhase.driverArrived
              : RideLiveUpdatePhase.driverApproaching,
          etaMinutes: effEta,
          progress: computedProgress.clamp(0.0, 1.0),
          updatedAtTimestamp: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } catch (_) {}
  }

  /// Met à jour de façon strictement synchrone le libellé ETA du modal et le marqueur visuel sur la carte
  void _setEtaLabel(String newLabel, int remainingMinutes) {
    if (!mounted) return;
    final bool changed = _currentEtaLabel != newLabel ||
        _remainingEtaMinutes != remainingMinutes ||
        _etaPillMarkerIcon == null;

    setState(() {
      _currentEtaLabel = newLabel;
      _remainingEtaMinutes = remainingMinutes;
    });

    if (changed) {
      _syncLiveUpdate(etaMinutes: remainingMinutes);
      MapMarkerHelper.getEtaPillMarker(newLabel).then((markerIcon) {
        if (mounted) {
          setState(() {
            _etaPillMarkerIcon = markerIcon;
          });
        }
      });
    }
  }

  Future<void> _updateCarMarkerColor(String colorStr) async {
    final carColor = VehicleColorHelper.parseColor(colorStr);
    final car = await MapMarkerHelper.get3DCarMarker(color: carColor);
    if (mounted) {
      setState(() {
        _carMarkerIcon = car;
      });
    }
  }

  Future<void> _loadCustomMarkers() async {
    final carColor = VehicleColorHelper.parseColor(_currentDriver.carColor);
    final car = await MapMarkerHelper.get3DCarMarker(color: carColor);
    final pickup = await MapMarkerHelper.getRendezVousIciMarker();
    final eta = await MapMarkerHelper.getEtaPillMarker(_currentEtaLabel);
    final dest = await MapMarkerHelper.getDestinationPinMarker();

    if (mounted) {
      setState(() {
        _carMarkerIcon = car;
        _rendezVousIciMarkerIcon = pickup;
        _etaPillMarkerIcon = eta;
        _destinationMarkerIcon = dest;
      });
    }
  }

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

  void _onApproachTick() {
    if (!mounted || _approachController == null) return;
    final t = _approachController!.value;

    final now = DateTime.now().millisecondsSinceEpoch;
    // Throttle UI rebuilds to ~20fps (every 50ms) to avoid lagging native Google Map PlatformView
    if (now - _lastTickMs < 50 && t < 1.0) return;
    _lastTickMs = now;

    final progress = Curves.easeInOut.transform(t);

    final LatLng newPos;
    final double heading;

    if (_approachRoutePoints.length >= 2) {
      final totalSegments = _approachRoutePoints.length - 1;
      final floatIndex = progress * totalSegments;
      final lowerIndex = floatIndex.floor().clamp(0, totalSegments - 1);
      final segT = floatIndex - lowerIndex;
      final p1 = _approachRoutePoints[lowerIndex];
      final p2 = _approachRoutePoints[lowerIndex + 1];

      final lat = p1.latitude + (p2.latitude - p1.latitude) * segT;
      final lng = p1.longitude + (p2.longitude - p1.longitude) * segT;
      newPos = LatLng(lat, lng);
      heading = _calculateBearing(p1, p2);
    } else {
      newPos = _currentCarPosition;
      heading = _currentCarHeading;
    }

    setState(() {
      _currentCarPosition = newPos;
      _currentCarHeading = heading;
    });

    _updateEtaAndDistance(newPos);
  }

  void _onDriverReachedPickup() {
    if (!mounted) return;
    _setEtaLabel('ride.arrived'.tr(), 0);
    _syncLiveUpdate(progress: 1.0, etaMinutes: 0, statusLabel: 'Votre chauffeur est arrivé');
    setState(() {
      _driverArrived = true;
      _totalApproachS = 0;
    });

    final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (effectiveRideId.isNotEmpty) {
      _fetchRideDetails(effectiveRideId);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: AppColors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'ride.driver_arrived_at_pickup'
                        .tr(args: [_currentDriver.name.split(' ').first]),
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ),
            backgroundColor: AppColors.success,
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    });
  }

  /// Méthode publique prête pour connecter l'API backend / WebSocket en direct :
  /// Appelée lorsque le chauffeur accepte et se déplace vers le point de départ
  void updateDriverGpsLocation(
    LatLng position, {
    double? heading,
    int? animateMs,
    bool preserveRouteHead = false,
  }) {
    if (_isOffline) return;
    if (_approachController != null && _approachController!.isAnimating) {
      _approachController!.stop();
    }
    _smoothCarController?.stop();

    // Supprimer toute animation côté front : le backend calcule et envoie déjà le cap / heading exact
    final targetHeading = heading ?? _currentCarHeading;

    setState(() {
      _currentCarPosition = position;
      _currentCarHeading = targetHeading;
    });
    if (!preserveRouteHead) {
      _updateEtaAndDistance(position);
    }

    final now = DateTime.now();
    if (now.difference(_lastLiveUpdateSync).inMilliseconds > 2000) {
      _lastLiveUpdateSync = now;
      _syncLiveUpdate();
    }

    // Animation de la caméra pour suivre la position effective (calée sur la route)
    if (_mapController != null) {
      _mapController?.animateCamera(
        CameraUpdate.newLatLng(_getEffectiveCarMarkerPosition()),
      );
    }
  }

  /// Démarre la course vers la destination (transition vers ActiveRidePage)
  void startRide() {
    _cleanupTimersAndSubs();
    _isNavigatingToActiveRide = true;
    final effectiveTripOption = _tripTraffic.isNotEmpty
        ? widget.rideOption.copyWith(traffic: _tripTraffic)
        : widget.rideOption;
    final effectivePolyline = _tripPolylinePoints.isNotEmpty
        ? _tripPolylinePoints
        : widget.polylinePoints;

    final initialTripHeading = effectivePolyline.length >= 2
        ? _calculateBearing(effectivePolyline[0], effectivePolyline[1])
        : _currentCarHeading;

    Navigator.of(context).pushReplacement(
      SlideRightToLeftRoute(
        page: ActiveRidePage(
          departure: widget.departure,
          destination: widget.destination,
          stops: _effectiveStops,
          rideOption: effectiveTripOption,
          driver: _currentDriver.copyWith(
            currentLocation: _currentCarPosition,
            heading: initialTripHeading,
          ),
          polylinePoints: effectivePolyline,
          autoStartSimulation: false,
          rideId: widget.rideId ?? RideService.lastCreatedRideId,
          rideService: _rideService,
          paymentMethod: widget.paymentMethod,
          paymentPhone: widget.paymentPhone,
        ),
      ),
    );
  }

  Future<void> _onCancelRide() async {
    if (_isOffline) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Annulation hors-ligne',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Le chauffeur peut encore se présenter tant que le réseau n’est pas revenu.\n\nVotre demande d\'annulation sera enregistrée et envoyée dès le retour du réseau.',
            style: GoogleFonts.inter(fontSize: 14, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Conserver la course',
                style: GoogleFonts.inter(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.errorRed,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                'Enregistrer l\'annulation',
                style: GoogleFonts.inter(
                  color: AppColors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );

      if (confirm == true && mounted) {
        final effectiveRideId =
            widget.rideId ?? RideService.lastCreatedRideId ?? 'current';
        await ActiveRideOfflineStorage.queueCancelRide(
          rideId: effectiveRideId,
          reason: 'Annulation demandée hors-ligne en cours d\'approche',
          originalPrice: widget.rideOption.price,
        );
        await ActiveRideOfflineStorage.clearActiveRide();
        if (mounted) {
          Navigator.of(context).pushReplacement(
            SlideRightToLeftRoute(
              page: RideCancelledPage(
                rideOption: widget.rideOption,
                departure: widget.departure,
                destination: widget.destination,
                reason: 'Annulation enregistrée (en attente réseau)',
              ),
            ),
          );
        }
      }
      return;
    }

    final selectedReason = await CancelRideReasonSheet.show(
      context,
      isDriverAssigned: true,
    );

    if (selectedReason == null || !mounted) return;

    _ridePollTimer?.cancel();
    _approachController?.stop();
    _liveUpdateBloc?.add(const DismissLiveUpdateEvent(reason: 'Course annulée par le client'));

    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
    );

    final service = widget.rideService ?? RideService();
    final cancelResult = effectiveRideId != null && effectiveRideId.isNotEmpty
        ? await service.cancelRide(
            rideId: effectiveRideId,
            reason: selectedReason,
            originalPrice: widget.rideOption.price,
          )
        : RideCancelResultModel.fallback(
            originalPrice: widget.rideOption.price,
            reason: selectedReason,
          );

    if (mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      await ActiveRideOfflineStorage.clearActiveRide();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        SlideRightToLeftRoute(
          page: RideCancelledPage(
            rideOption: widget.rideOption,
            departure: widget.departure,
            destination: widget.destination,
            cancellationFee: cancelResult.fee,
            refundAmount: cancelResult.refundAmount,
            reason: cancelResult.reason,
          ),
        ),
      );
    }
  }

  void _openChat() {
    if (_isOffline) {
      _sendSmsDriver();
      return;
    }
    Navigator.of(context).push(
      SlideRightToLeftRoute(
        page: DriverChatPage(
          driver: _currentDriver,
          rideId: widget.rideId,
          rideService: widget.rideService,
          leaveRoomOnDispose: false,
        ),
      ),
    );
  }

  Future<void> _callDriver() async {
    if (_isOffline) {
      final phone = _currentDriver.phoneNumber;
      final uri =
          Uri.parse('tel:${phone.isNotEmpty ? phone : "+221770000000"}');
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
      return;
    }
    await InAppCallPage.show(context, driver: _currentDriver, rideId: widget.rideId);
  }

  Future<void> _sendSmsDriver() async {
    final phone = _currentDriver.phoneNumber;
    final uri = Uri.parse(
      'sms:${phone.isNotEmpty ? phone : ""}?body=${Uri.encodeComponent("Bonjour, je vous attends au point de départ.")}',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openShare() async {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'current';

    if (_isOffline) {
      final text =
          'Suis mon trajet Seddo en direct vers ${widget.destination.mainText} avec ${_currentDriver.name} (${_currentDriver.carModel} ${_currentDriver.licensePlate})';
      final uri = Uri.parse('sms:?body=${Uri.encodeComponent(text)}');
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }

    final effectivePolyline = _tripPolylinePoints.isNotEmpty
        ? _tripPolylinePoints
        : widget.polylinePoints;

    // Open SharedRideTrackingPage immediately
    Navigator.of(context).push(
      SlideRightToLeftRoute(
        page: SharedRideTrackingPage(
          departure: widget.departure,
          destination: widget.destination,
          driver: _currentDriver,
          polylinePoints: effectivePolyline,
          etaText: '$_remainingEtaMinutes min',
          rideId: effectiveRideId,
          rideService: _rideService,
        ),
      ),
    );

    // Call POST /v1/rides/{id}/share and trigger native share sheet
    try {
      final result = await _rideService.shareRide(effectiveRideId);
      final shareUrl = (result != null && result.url.isNotEmpty)
          ? result.url
          : 'https://suivi.seddo.sn/t/8K02F';
      final shareText =
          'Suis mon trajet Seddo en direct vers ${widget.destination.mainText} avec ${_currentDriver.name} (${_currentDriver.carModel} ${_currentDriver.licensePlate}) : $shareUrl';
      await SharePlus.instance.share(
        ShareParams(
          text: shareText,
          subject: 'Mon trajet Seddo en direct',
        ),
      );
    } catch (_) {}
  }

  void _openSafety() {
    final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
    SafetyModalWidget.show(
      context,
      destination: widget.destination,
      driver: _currentDriver,
      rideId: effectiveRideId,
      currentPosition: _pickupPosition,
    );
  }

  void _fitMapBounds() {
    if (_mapController == null) return;
    try {
      double minLat = math.min(
          _pickupPosition.latitude, _currentCarPosition.latitude);
      double maxLat = math.max(
          _pickupPosition.latitude, _currentCarPosition.latitude);
      double minLng = math.min(
          _pickupPosition.longitude, _currentCarPosition.longitude);
      double maxLng = math.max(
          _pickupPosition.longitude, _currentCarPosition.longitude);

      if (_approachRoutePoints.length >= 2) {
        for (final p in _approachRoutePoints) {
          if (p.latitude < minLat) minLat = p.latitude;
          if (p.latitude > maxLat) maxLat = p.latitude;
          if (p.longitude < minLng) minLng = p.longitude;
          if (p.longitude > maxLng) maxLng = p.longitude;
        }
      }

      final deltaLat = (maxLat - minLat).abs();
      final deltaLng = (maxLng - minLng).abs();

      if (deltaLat < 0.0005 && deltaLng < 0.0005) {
        _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(_pickupPosition, 16.0),
        );
        return;
      }

      _mapController?.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat - 0.0015, minLng - 0.0015),
            northeast: LatLng(maxLat + 0.0015, maxLng + 0.0015),
          ),
          45.0,
        ),
      );
    } catch (_) {
      try {
        _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(_pickupPosition, 15.2),
        );
      } catch (_) {}
    }
  }

  Set<Marker> _buildMarkers() {
    final markers = <Marker>{};

    // 1. Pickup location marker with "Rendez-vous ici" badge
    if (_rendezVousIciMarkerIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('pickup_rendez_vous_ici'),
          position: _pickupPosition,
          icon: _rendezVousIciMarkerIcon!,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: 5,
        ),
      );
    }

    // 2. Approaching Car Marker snapped cleanly to the active approach road polyline
    final effectiveCarPos = _getEffectiveCarMarkerPosition();
    if (_carMarkerIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('approaching_car'),
          position: effectiveCarPos,
          icon: _carMarkerIcon!,
          rotation: _getCarMarkerRotation(),
          anchor: const Offset(0.5, 0.5),
          flat: true,
          zIndexInt: 10,
        ),
      );
    }

    // 3. Floating "4 min" pill marker along the real road approach line
    if (_etaPillMarkerIcon != null && !_driverArrived) {
      final LatLng markerPos;
      if (_approachRoutePoints.length >= 2) {
        final midIdx =
            (_currentApproachIndex + _approachRoutePoints.length) ~/ 2;
        markerPos = _approachRoutePoints[
            midIdx.clamp(0, _approachRoutePoints.length - 1)];
      } else {
        final midLat =
            (_currentCarPosition.latitude + _pickupPosition.latitude) / 2;
        final midLng =
            (_currentCarPosition.longitude + _pickupPosition.longitude) / 2;
        markerPos = LatLng(midLat, midLng);
      }
      markers.add(
        Marker(
          markerId: const MarkerId('approach_eta_pill'),
          position: markerPos,
          icon: _etaPillMarkerIcon!,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 6,
        ),
      );
    }

    // 4. Destination Pin Marker (Arrivée)
    if (_destinationMarkerIcon != null &&
        widget.destination.latitude != 0 &&
        widget.destination.longitude != 0) {
      markers.add(
        Marker(
          markerId: const MarkerId('trip_destination_pin'),
          position: LatLng(
            widget.destination.latitude,
            widget.destination.longitude,
          ),
          icon: _destinationMarkerIcon!,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: 4,
        ),
      );
    }

    return markers;
  }

  /// Projette un point GPS brut sur le segment le plus proche de la polyline d'approche
  /// afin que la voiture reste collée à la chaussée et ne se décale pas sur les bâtiments
  /// lors d'une dérive GPS mineure (< 80 m).
  ({LatLng point, int segmentIndex, double distanceMeters}) _projectOntoApproachRoute(
    LatLng rawPos,
  ) {
    final startIdx =
        (_currentApproachIndex > 0 ? _currentApproachIndex - 1 : 0)
            .clamp(0, _approachRoutePoints.length - 2);
    LatLng bestPoint = _approachRoutePoints[startIdx];
    int bestSegIdx = startIdx;
    double bestDistM = RideEtaCalculator.dist(rawPos, bestPoint);

    for (int i = startIdx; i < _approachRoutePoints.length - 1; i++) {
      final a = _approachRoutePoints[i];
      final b = _approachRoutePoints[i + 1];
      final abLat = b.latitude - a.latitude;
      final abLng = b.longitude - a.longitude;
      final abLenSq = abLat * abLat + abLng * abLng;
      final LatLng candidate;
      if (abLenSq <= 1e-12) {
        candidate = a;
      } else {
        final t = (((rawPos.latitude - a.latitude) * abLat) +
                ((rawPos.longitude - a.longitude) * abLng)) /
            abLenSq;
        final clampedT = t.clamp(0.0, 1.0);
        candidate = LatLng(
          a.latitude + abLat * clampedT,
          a.longitude + abLng * clampedT,
        );
      }
      final d = RideEtaCalculator.dist(rawPos, candidate);
      if (d < bestDistM) {
        bestDistM = d;
        bestPoint = candidate;
        bestSegIdx = i;
      }
    }
    return (point: bestPoint, segmentIndex: bestSegIdx, distanceMeters: bestDistM);
  }

  /// Position effective du véhicule sur la carte :
  /// Lorsque le tracé d'approche existe et que le GPS brut est à proximité de la route (< 80 m),
  /// le marqueur est calé sur la chaussée (tête du tracé temps réel ou projection sur segment)
  /// exactement comme dans ActiveRidePage.
  LatLng _getEffectiveCarMarkerPosition() {
    if (_approachRoutePoints.length >= 2) {
      if (_useExactRemainingHead && _hasBackendRemainingPoints) {
        final roadHead = _approachRoutePoints.first;
        if (RideEtaCalculator.dist(_currentCarPosition, roadHead) < 80.0) {
          return roadHead;
        }
      }
      final projected = _projectOntoApproachRoute(_currentCarPosition);
      if (projected.distanceMeters < 80.0) {
        return projected.point;
      }
    }
    return _currentCarPosition;
  }

  double _getCarMarkerRotation() {
    if (_approachRoutePoints.length < 2) {
      return _currentCarHeading;
    }

    final carPos = _getEffectiveCarMarkerPosition();
    int segIdx = 0;
    if (!_useExactRemainingHead ||
        !_hasBackendRemainingPoints ||
        RideEtaCalculator.dist(_currentCarPosition, _approachRoutePoints.first) >=
            80.0) {
      final projected = _projectOntoApproachRoute(_currentCarPosition);
      if (projected.distanceMeters < 80.0) {
        segIdx = projected.segmentIndex;
      }
    }

    LatLng nextPoint = _approachRoutePoints[segIdx + 1];
    for (int i = segIdx + 1; i < _approachRoutePoints.length; i++) {
      if (RideEtaCalculator.dist(carPos, _approachRoutePoints[i]) >= 1.5) {
        nextPoint = _approachRoutePoints[i];
        break;
      }
    }

    // Le devant de la voiture est STRICTEMENT aligné sur l'axe de la route
    return _calculateBearing(carPos, nextPoint);
  }

  Set<Circle> _buildCircles() {
    final effectiveCarPos = _getEffectiveCarMarkerPosition();
    return {
      // Orange glowing halo around pickup location
      Circle(
        circleId: const CircleId('pickup_halo'),
        center: _pickupPosition,
        radius: 45,
        fillColor: AppColors.primary.withAlpha(35),
        strokeColor: AppColors.primary.withAlpha(90),
        strokeWidth: 2,
      ),
      // Orange glowing halo around approaching vehicle
      Circle(
        circleId: const CircleId('car_halo'),
        center: effectiveCarPos,
        radius: 35,
        fillColor: AppColors.primary.withAlpha(30),
        strokeColor: AppColors.primary.withAlpha(80),
        strokeWidth: 1,
      ),
    };
  }

  Set<Polyline> _buildPolylines() {
    final polylines = <Polyline>{};

    // 1. Tracé routier réel de l'approche du chauffeur vers le point de départ
    // Ligne continue (non en pointillé) aux couleurs du trafic réel (route.traffic) :
    // - Vert (#00C853) pour trafic fluide NORMAL
    // - Jaune ambre (#F59E0B) pour trafic ralenti SLOW
    // - Rouge (#DC2626) pour bouchon JAM
    // Pendant la phase d'approche, on affiche EXCLUSIVEMENT ce tracé sur les vraies routes.
    // Le tracé vers la destination finale ne sera affiché que lors du démarrage effectif de la course (ActiveRidePage).
    if (_approachRoutePoints.length >= 2) {
      final trafficPolylines = RideEtaCalculator.buildTrafficPolylines(
        baseId: 'approach_traffic_route',
        points: _approachRoutePoints,
        traffic: _approachTraffic,
        startIndex: _currentApproachIndex,
        width: 5,
        zIndexBase: 4,
      );
      polylines.addAll(trafficPolylines);
    }

    return polylines;
  }

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    final systemBottom = MediaQuery.of(context).padding.bottom;
    final licensePlateText =
        _currentDriver.licensePlate.replaceAll('-', ' ');
    final hasCarColor = _currentDriver.carColor.trim().isNotEmpty &&
        _currentDriver.carColor.trim().toLowerCase() != 'gris' &&
        _currentDriver.carColor.trim().toLowerCase() != 'grise';
    final carDescription = _currentDriver.carModel.isNotEmpty
        ? (hasCarColor
            ? '${_currentDriver.carModel} · ${_currentDriver.carColor.trim()}'
            : _currentDriver.carModel)
        : (hasCarColor
            ? 'Toyota Corolla · ${_currentDriver.carColor.trim()}'
            : 'Toyota Corolla');

    final ratingValue =
        _currentDriver.rating > 0 ? _currentDriver.rating : 4.9;
    final ratingDisplay = (ratingValue * 10 == (ratingValue * 10).roundToDouble())
        ? ratingValue.toStringAsFixed(1)
        : ratingValue.toStringAsFixed(2);

    final etaDisplay = _driverArrived
        ? 'ride.arrived'.tr()
        : _currentEtaLabel;

    final collapsedHeightPx = 100.0 + (systemBottom > 0 ? systemBottom : 12.0);
    final expandedHeightPx = 255.0 + (systemBottom > 0 ? systemBottom : 16.0);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        // Course en cours / chauffeur en approche : retour désactivé
      },
      child: Scaffold(
        backgroundColor: AppColors.white,
      body: Stack(
        children: [
          // Indicateur discret de reconnexion WebSocket (PDF page 7)
          const SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: RealtimeStatusIndicator(),
            ),
          ),

          // Bannière hors-ligne : "Connexion perdue, dernière mise à jour il y a X min"
          ActiveRideOfflineBanner(
            isOffline: _isOffline,
            lastUpdateTime: _lastDriverLocationTime,
            onRetry: _onNetworkRestored,
          ),

          // 1. Fullscreen Google Map with multi-touch gestures enabled (clipped to remove Google logo)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: AppConstants.mapLogoClipOffset,
            child: Listener(
            onPointerDown: (_) {
              if (_followCar) {
                setState(() {
                  _followCar = false;
                });
              }
            },
            child: GoogleMap(
              key: const ValueKey('approaching_google_map'),
              style: MapStyleService.style,
              initialCameraPosition: CameraPosition(
                target: LatLng(
                  (_pickupPosition.latitude + _driverInitialPosition.latitude) /
                      2,
                  (_pickupPosition.longitude +
                          _driverInitialPosition.longitude) /
                      2,
                ),
                zoom: 15.2,
              ),
              padding: const EdgeInsets.only(
                top: 70,
                left: 16,
                right: 16,
              ),
              buildingsEnabled: false,
              onMapCreated: (ctrl) {
                _mapController = ctrl;
                MapStyleService.applyStyle(ctrl);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  Future.delayed(const Duration(milliseconds: 300), () {
                    if (mounted) {
                      _fitMapBounds();
                    }
                  });
                });
              },
              markers: _buildMarkers(),
              circles: _buildCircles(),
              polylines: _buildPolylines(),
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              zoomGesturesEnabled: true,
              scrollGesturesEnabled: true,
              rotateGesturesEnabled: true,
              tiltGesturesEnabled: true,
              compassEnabled: false,
              mapToolbarEnabled: false,
              mapType: MapType.normal,
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                Factory<OneSequenceGestureRecognizer>(
                  () => EagerGestureRecognizer(),
                ),
              },
            ),
          ),
        ),

          // 2. Bottom Sheet Draggable & Collapsible : glissement direct ultra-fluide
          Align(
            alignment: Alignment.bottomCenter,
            child: AnimatedBuilder(
              animation: _sheetAnimationController,
              builder: (context, _) {
                final t = _sheetAnimationController.value;
                final isCollapsed = t < 0.45;
                final currentHeight = collapsedHeightPx +
                    (expandedHeightPx - collapsedHeightPx) * t;

                final titleText = _driverArrived
                    ? 'ride.arrived'.tr()
                    : (isCollapsed
                        ? 'Arrive dans $etaDisplay'
                        : 'Votre chauffeur arrive dans');

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (details) {
                    final totalDelta = expandedHeightPx - collapsedHeightPx;
                    if (totalDelta > 0) {
                      final delta = details.primaryDelta ?? 0.0;
                      _sheetAnimationController.value =
                          (_sheetAnimationController.value -
                                  (delta / totalDelta))
                              .clamp(0.0, 1.0);
                    }
                  },
                  onVerticalDragEnd: (details) {
                    final velocity = details.primaryVelocity ?? 0.0;
                    if (velocity > 250) {
                      // Glissement rapide vers le bas -> replier
                      _sheetAnimationController.animateTo(
                        0.0,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOutCubic,
                      );
                    } else if (velocity < -250) {
                      // Glissement rapide vers le haut -> déplier
                      _sheetAnimationController.animateTo(
                        1.0,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOutCubic,
                      );
                    } else {
                      // Rapprochement automatique vers l'état le plus proche
                      if (_sheetAnimationController.value < 0.5) {
                        _sheetAnimationController.animateTo(
                          0.0,
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOutCubic,
                        );
                      } else {
                        _sheetAnimationController.animateTo(
                          1.0,
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    }
                  },
                  child: Container(
                    width: double.infinity,
                    height: currentHeight,
                    clipBehavior: Clip.hardEdge,
                    decoration: const BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(32),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.shadowDarkBlack,
                          blurRadius: 28,
                          offset: Offset(0, -6),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            AppConstants.spacingLg,
                            12,
                            AppConstants.spacingLg,
                            systemBottom > 0 ? 8 : 16,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // 1. Drag Handle + En-tête : Clic pour basculer replié/déplié
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (_sheetAnimationController.value > 0.5) {
                                    _sheetAnimationController.animateTo(
                                      0.0,
                                      duration: const Duration(milliseconds: 280),
                                      curve: Curves.easeOutCubic,
                                    );
                                  } else {
                                    _sheetAnimationController.animateTo(
                                      1.0,
                                      duration: const Duration(milliseconds: 280),
                                      curve: Curves.easeOutCubic,
                                    );
                                  }
                                },
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Center(
                                      child: Container(
                                        width: 44,
                                        height: 4.5,
                                        decoration: BoxDecoration(
                                          color: AppColors.dragHandle,
                                          borderRadius: BorderRadius.circular(2),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),

                                    // Header: Title & Remaining Time Pill (sans sous-texte de distance)
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            titleText,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 17.5,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.textPrimary,
                                              letterSpacing: -0.3,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),

                                        // Pill: 4 min avec icône horloge
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 7.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _isOffline
                                                ? AppColors.grayLight
                                                : (_driverArrived
                                                    ? AppColors.success
                                                    : AppColors.primary),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.access_time_rounded,
                                                color: _isOffline
                                                    ? AppColors.grayText
                                                    : AppColors.white,
                                                size: 15,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                _isOffline
                                                    ? 'Estimation non actualisée'
                                                    : etaDisplay,
                                                style: GoogleFonts.inter(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: _isOffline
                                                      ? AppColors.grayText
                                                      : AppColors.white,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),

                              // 2. Card 1: Véhicule & Chauffeur (Sans bordure : Avatar cercle gris + note ★ en bas, Nom complet + Modèle · Couleur au centre, Voiture colorée + Plaque à droite)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.grayBgSubtle,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    // Côté gauche : Cercle gris avec photo ou initiales noires + badge note ★ en bas
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        alignment: Alignment.bottomCenter,
                                        children: [
                                          DriverAvatarWidget(
                                            photoUrl: _currentDriver.photoUrl,
                                            rideId: widget.rideId,
                                            name: _currentDriver.name,
                                            size: 52,
                                          ),
                                          Positioned(
                                            bottom: -7,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 1.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppColors.white,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                boxShadow: const [
                                                  BoxShadow(
                                                    color: AppColors
                                                        .shadowSubtleBlack,
                                                    blurRadius: 4,
                                                    offset: Offset(0, 1),
                                                  ),
                                                ],
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    ratingDisplay,
                                                    style: GoogleFonts.inter(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color:
                                                          AppColors.textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 2),
                                                  const Icon(
                                                    Icons.star_rounded,
                                                    size: 12,
                                                    color:
                                                        AppColors.amberRating,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),

                                    // Centre & Droite : Ligne 1 (Nom complet + Voiture colorée) et Ligne 2 (Modèle · Couleur aligné avec la plaque en bas de la voiture, sans se toucher)
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          // Ligne 1 : Nom complet du chauffeur à gauche + Voiture colorée à droite
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.center,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  _currentDriver.name,
                                                  style: GoogleFonts.inter(
                                                    fontSize: 16.5,
                                                    fontWeight: FontWeight.w800,
                                                    color:
                                                        AppColors.textPrimary,
                                                    letterSpacing: -0.2,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Builder(
                                                builder: (context) {
                                                  final colorFilter =
                                                      VehicleColorHelper
                                                          .getColorFilter(
                                                              _currentDriver
                                                                  .carColor);
                                                  final carImg = SizedBox(
                                                    width: 86,
                                                    height: 40,
                                                    child: Transform.scale(
                                                      scale: 1.38,
                                                      child: SvgPicture.asset(
                                                        AppConstants.assetVectorEcoIcon,
                                                        width: 86,
                                                        height: 40,
                                                        fit: BoxFit.contain,
                                                      ),
                                                    ),
                                                  );
                                                  final renderedCar = colorFilter != null
                                                      ? ColorFiltered(
                                                          colorFilter: colorFilter,
                                                          child: carImg,
                                                        )
                                                      : carImg;
                                                  return AnimatedSwitcher(
                                                    duration: const Duration(milliseconds: 300),
                                                    transitionBuilder: (child, animation) => FadeTransition(
                                                      opacity: animation,
                                                      child: child,
                                                    ),
                                                    child: KeyedSubtree(
                                                      key: ValueKey('car_tint_${_currentDriver.carColor}'),
                                                      child: renderedCar,
                                                    ),
                                                  );
                                                },
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 4),

                                          // Ligne 2 : Modèle · Couleur à gauche + Plaque compacte en bas de la voiture à droite (alignés sur la même ligne sans se toucher)
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.center,
                                            children: [
                                              Expanded(
                                                child: AnimatedSwitcher(
                                                  duration: const Duration(milliseconds: 300),
                                                  transitionBuilder: (child, animation) => FadeTransition(
                                                    opacity: animation,
                                                    child: child,
                                                  ),
                                                  child: Text(
                                                    carDescription,
                                                    key: ValueKey('car_desc_$carDescription'),
                                                    style: GoogleFonts.inter(
                                                      fontSize: 13,
                                                      color:
                                                          AppColors.textSecondary,
                                                      fontWeight: FontWeight.w500,
                                                    ),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.white,
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                  border: Border.all(
                                                    color: AppColors.slateDark,
                                                    width: 1.1,
                                                  ),
                                                ),
                                                child: Text(
                                                  licensePlateText,
                                                  style: GoogleFonts.inter(
                                                    fontSize: 11.0,
                                                    fontWeight: FontWeight.w800,
                                                    color: AppColors.slateDark,
                                                    letterSpacing: 0.4,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),

                              // 3. Rangée horizontale des boutons d'action (Appeler, Discussion, Détails, Partager, Sécurité)
                              _buildActionButtonsRow(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
  }

  /// Rangée horizontale des boutons d'action (Appeler, Discussion, Détails, Partager, Sécurité)
  Widget _buildActionButtonsRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          // 1. Bouton Appeler (Vert comme sur la capture)
          Material(
            color: AppColors.greenVibrant,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              key: const ValueKey('approaching_btn_call'),
              onTap: _callDriver,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.phone_rounded,
                      color: AppColors.white,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Appeler',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // 2. Bouton Discussion (Gris clair)
          _buildPillButton(
            key: const ValueKey('approaching_btn_discussion'),
            svgAsset: AppConstants.assetChatIcon,
            label: 'Discussion',
            onTap: _openChat,
          ),
          const SizedBox(width: 8),

          // 3. Bouton Détails (Gris clair avec icône 4 carrés)
          _buildPillButton(
            key: const ValueKey('approaching_btn_details'),
            icon: Icons.grid_view_rounded,
            label: 'Détails',
            onTap: _openRideDetailsModal,
          ),
          const SizedBox(width: 8),

          // 4. Bouton Partager (Gris clair)
          _buildPillButton(
            key: const ValueKey('approaching_btn_share'),
            icon: Icons.share_rounded,
            label: 'Partager',
            onTap: _openShare,
          ),
          const SizedBox(width: 8),

          // 5. Bouton Sécurité (Gris clair)
          _buildPillButton(
            key: const ValueKey('approaching_btn_safety'),
            icon: Icons.shield_outlined,
            label: 'Sécurité',
            onTap: _openSafety,
          ),
        ],
      ),
    );
  }

  Widget _buildPillButton({
    Key? key,
    IconData? icon,
    String? svgAsset,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: AppColors.slateLightBg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (svgAsset != null)
                SvgPicture.asset(
                  svgAsset,
                  width: 18,
                  height: 18,
                  colorFilter: const ColorFilter.mode(
                    AppColors.slateDark,
                    BlendMode.srcIn,
                  ),
                )
              else if (icon != null)
                Icon(
                  icon,
                  color: AppColors.slateDark,
                  size: 18,
                ),
              const SizedBox(width: 8),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slateDark,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatEstimatedPickupTime() {
    final mins = _remainingEtaMinutes > 0 ? _remainingEtaMinutes : 4;
    final now = DateTime.now().add(Duration(minutes: mins));
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String _getPaymentMethodDisplay() {
    final m = (widget.paymentMethod ?? 'ESPECES').toUpperCase();
    if (m.contains('ORANGE')) return 'Orange Money';
    if (m.contains('WAVE')) return 'Wave';
    return 'Espèces';
  }

  /// Modal complet des détails de la course (Design moderne style Dribbble / Figma : cards blanches sans contour sur fond gris doux, Code de départ en tuiles modernes, Timeline Prise en charge -> Destination, Paiement & Tarif, Annuler)
  void _openRideDetailsModal() {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (effectiveRideId.isNotEmpty) {
      _fetchRideDetails(effectiveRideId);
    }
    if (_effectiveStops.isEmpty) {
      _fetchCurrentRideStops();
    }
    final estTime = _formatEstimatedPickupTime();
    final paymentLabel = _getPaymentMethodDisplay();
    final priceText = '${widget.rideOption.price} F CFA';
    final methodUpper = (widget.paymentMethod ?? 'ESPECES').toUpperCase();
    final String paymentAsset = methodUpper.contains('WAVE')
        ? AppConstants.assetWaveLogo
        : (methodUpper.contains('ORANGE')
            ? AppConstants.assetOrangeMoneyLogo
            : AppConstants.assetCashLogo);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      enableDrag: true,
      isDismissible: true,
      backgroundColor: AppColors.transparent,
      barrierColor: AppColors.pureBlack.withValues(alpha: 0.5),
      builder: (modalCtx) {
        final systemBottom = MediaQuery.of(modalCtx).padding.bottom;
        return StatefulBuilder(
          builder: (context, setModalState) {
            _detailsModalSetState = setModalState;
            final digits = _departureCode.padRight(4, '0').split('');
            return DraggableScrollableSheet(
          initialChildSize: 0.76,
          minChildSize: 0.40,
          maxChildSize: 0.92,
          expand: false,
          builder: (context, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: AppColors.accountScaffoldBg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.shadowHeavy,
                    blurRadius: 28,
                    offset: Offset(0, -6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 44,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: AppColors.dragHandle,
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Détails de la course',
                                style: GoogleFonts.inter(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.textPrimary,
                                  letterSpacing: -0.4,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Récapitulatif et code de sécurité',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            color: AppColors.white,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.shadowSubtleBlack,
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: AppColors.textPrimary,
                            ),
                            onPressed: () => Navigator.pop(modalCtx),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      padding: EdgeInsets.fromLTRB(
                        18,
                        4,
                        18,
                        systemBottom > 0 ? systemBottom + 24 : 32,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. Card Code de départ (Style Dribbble / Figma : card blanche sans contour + 4 tuiles modernes)
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: const [
                                BoxShadow(
                                  color: AppColors.shadowSubtleBlack,
                                  blurRadius: 14,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: const BoxDecoration(
                                    color: AppColors.orangeLightBg,
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: const Icon(
                                    Icons.key_rounded,
                                    color: AppColors.primary,
                                    size: 21,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Code de départ',
                                        style: GoogleFonts.inter(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Donnez ce code au chauffeur à la montée',
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          color: AppColors.textSecondary,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: digits.map((digit) {
                                    return Container(
                                      width: 32,
                                      height: 38,
                                      margin: const EdgeInsets.only(left: 5),
                                      decoration: BoxDecoration(
                                        color: AppColors.orangeLightBg,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        digit,
                                        style: GoogleFonts.inter(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w900,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          // 2. Card Trajet (Timeline moderne sans contour : Prise en charge -> Destination)
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: const [
                                BoxShadow(
                                  color: AppColors.shadowSubtleBlack,
                                  blurRadius: 14,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Prise en charge
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: const BoxDecoration(
                                        color: AppColors.accountIconGreenBg,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        Icons.hail_rounded,
                                        color: AppColors.accountIconGreen,
                                        size: 19,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Prise en charge à ≈$estTime',
                                            style: GoogleFonts.inter(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.accountIconGreen,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            widget.departure.mainText.isNotEmpty
                                                ? widget.departure.mainText
                                                : widget.departure.fullAddress,
                                            style: GoogleFonts.inter(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                // Trait de liaison vertical et séparateur subtil
                                Row(
                                  children: [
                                    SizedBox(
                                      width: 34,
                                      child: Center(
                                        child: Container(
                                          width: 2,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            color: AppColors.grayBorderLight,
                                            borderRadius:
                                                BorderRadius.circular(1),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    const Expanded(
                                      child: Divider(
                                        height: 1,
                                        color: AppColors.subtleDivider,
                                      ),
                                    ),
                                  ],
                                ),
                                // Arrêts intermédiaires (1..3) entre Prise en charge et Destination
                                for (int i = 0; i < _effectiveStops.length; i++) ...[
                                  Row(
                                    key: Key('approaching_details_stop_$i'),
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 34,
                                        height: 34,
                                        decoration: const BoxDecoration(
                                          color: AppColors.slateCharcoal,
                                          shape: BoxShape.circle,
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          '${i + 1}',
                                          style: GoogleFonts.inter(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Arrêt ${i + 1}',
                                              style: GoogleFonts.inter(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.slateMuted,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              _effectiveStops[i].mainText.isNotEmpty
                                                  ? _effectiveStops[i].mainText
                                                  : _effectiveStops[i].fullAddress,
                                              style: GoogleFonts.inter(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      SizedBox(
                                        width: 34,
                                        child: Center(
                                          child: Container(
                                            width: 2,
                                            height: 24,
                                            decoration: BoxDecoration(
                                              color: AppColors.grayBorderLight,
                                              borderRadius:
                                                  BorderRadius.circular(1),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      const Expanded(
                                        child: Divider(
                                          height: 1,
                                          color: AppColors.subtleDivider,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                // Destination
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: const BoxDecoration(
                                        color: AppColors.orangeLightBg,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: SvgPicture.asset(
                                        AppConstants.assetFlagIcon,
                                        width: 17,
                                        height: 17,
                                        colorFilter: const ColorFilter.mode(
                                          AppColors.primary,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Destination',
                                            style: GoogleFonts.inter(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            widget.destination.mainText
                                                    .isNotEmpty
                                                ? widget.destination.mainText
                                                : widget
                                                    .destination.fullAddress,
                                            style: GoogleFonts.inter(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),

                          // 3. Card Moyen de paiement & Montant (Sans contour, avec icône réelle du mode de paiement et prix mis en valeur)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: const [
                                BoxShadow(
                                  color: AppColors.shadowSubtleBlack,
                                  blurRadius: 14,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  padding: const EdgeInsets.all(7),
                                  decoration: BoxDecoration(
                                    color: AppColors.accountScaffoldBg,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  alignment: Alignment.center,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.asset(
                                      paymentAsset,
                                      width: 30,
                                      height: 30,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.payments_rounded,
                                        color: AppColors.accountIconGreen,
                                        size: 22,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        paymentLabel,
                                        style: GoogleFonts.inter(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Tarif garanti · Fixe',
                                        style: GoogleFonts.inter(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.orangeLightBg,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    priceText,
                                    style: GoogleFonts.inter(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),

                          // 4. Bouton Annuler la commande (Style Dribbble doux sans bordure agressive)
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accountIconRedBg,
                                foregroundColor: AppColors.accountIconRed,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              icon: const Icon(Icons.close_rounded, size: 20),
                              label: Text(
                                'Annuler la commande',
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              onPressed: () {
                                Navigator.pop(modalCtx);
                                _onCancelRide();
                              },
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
        );
      },
    );
  },
).whenComplete(() {
  _detailsModalSetState = null;
});
  }
}

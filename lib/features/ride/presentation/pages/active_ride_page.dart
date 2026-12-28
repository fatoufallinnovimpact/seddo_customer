import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/navigation/slide_page_route.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/home/presentation/pages/home_page.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_eta_calculator.dart';
import 'package:seddo/features/ride/presentation/pages/driver_chat_page.dart';
import 'package:seddo/features/ride/presentation/pages/in_app_call_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_booking_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_help_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_rating_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_cancelled_page.dart';
import 'package:seddo/features/ride/presentation/pages/shared_ride_tracking_page.dart';
import 'package:seddo/features/payment/presentation/widgets/payment_method_modal.dart';
import 'package:seddo/features/safety/data/models/safety_contact_model.dart';
import 'package:seddo/features/safety/data/services/safety_service.dart';
import 'package:seddo/features/ride/data/services/active_ride_offline_storage.dart';
import 'package:seddo/features/ride/presentation/widgets/active_ride_offline_banner.dart';
import 'package:seddo/services/network_connectivity_service.dart';
import 'package:seddo/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/widgets/realtime_status_indicator.dart';
import 'package:seddo/services/map_style_service.dart';
import 'package:seddo/services/realtime_service.dart';
import 'package:seddo/services/route_service.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:seddo/features/ride/presentation/utils/vehicle_color_helper.dart';
import 'package:seddo/features/ride/presentation/widgets/active_driver_card_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_action_buttons_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_map_camera_toggle_button.dart';
import 'package:seddo/features/home/presentation/widgets/map_marker_helper.dart';
import 'package:seddo/features/ride/presentation/widgets/offline_emergency_sheet.dart';
import 'package:seddo/features/safety/presentation/widgets/safety_modal_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_sos_bottom_sheet.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_share_modal.dart';
import 'package:seddo/features/ride/data/services/ride_live_update_service_impl.dart';
import 'package:seddo/features/ride/domain/models/ride_live_update_data.dart';
import 'package:seddo/features/ride/presentation/utils/active_ride_navigation_helper.dart';

/// Écran de suivi du trajet en cours avec chauffeur :
/// - Floating top bar with back button, center status, and red safety siren button
/// - Interactive map showing driver's car approaching or on route
/// - Header: "En route vers [Destination]" + ETA and distance
/// - Driver card with initials avatar, Moussa, ★ 4.9, car model, plate and "✓ Payé" badge
/// - Message & Appeler direct communication actions
/// - "Partager le trajet" with native share_plus sheet and web preview option
/// - "Sécurité" with 24/7 emergency dialer and location sharing
/// - "Annuler la course" with automatic Orange Money refund
/// - "Simuler : arrivée" shortcut opening RideRatingPage
class ActiveRidePage extends StatefulWidget {
  final PlaceSearchResult departure;
  final PlaceSearchResult destination;
  final List<PlaceSearchResult> stops;
  final RideOptionModel rideOption;
  final DriverModel driver;
  final List<LatLng> polylinePoints;
  final bool autoStartSimulation;
  final bool isOffline;
  final String? rideId;
  final RideService? rideService;
  final String? paymentMethod;
  final String? paymentPhone;

  const ActiveRidePage({
    super.key,
    required this.departure,
    required this.destination,
    this.stops = const [],
    required this.rideOption,
    required this.driver,
    this.polylinePoints = const [],
    this.autoStartSimulation = false,
    this.isOffline = false,
    this.rideId,
    this.rideService,
    this.paymentMethod,
    this.paymentPhone,
  });

  @override
  State<ActiveRidePage> createState() => _ActiveRidePageState();
}

class _ActiveRidePageState extends State<ActiveRidePage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final RideService _rideService;
  late DriverModel _currentDriver;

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
      debugPrint('[ActiveRidePage] ⚠️ Erreur getCurrentRide (stops): $e');
    }
  }
  GoogleMapController? _mapController;
  BitmapDescriptor? _carMarkerIcon;
  BitmapDescriptor? _pickupBadgeIcon;
  BitmapDescriptor? _destBadgeIcon;
  final Map<int, BitmapDescriptor> _stopMarkerIcons = {};

  bool _isCancelledHandling = false;

  void _onDriverCancelled(RealtimeRideStatusEvent? event) {
    if (_isCancelledHandling || !mounted) return;
    _isCancelledHandling = true;

    _cleanupRealtime();
    HapticFeedback.heavyImpact();

    NotificationService().showDriverCancelledNotification(
      reason: event?.cancellationReason ?? 'Le chauffeur a annulé la course.',
    );

    final reasonText = event?.cancellationReason ??
        (event?.raw['reason'] as String?) ??
        (event?.raw['cancelReason'] as String?) ??
        'Annulée par le chauffeur en cours de route';

    // Fermer tout dialogue ou sheet actuellement ouvert
    Navigator.of(context, rootNavigator: true)
        .popUntil((route) => route.isFirst || route is! PopupRoute);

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
                  'Le chauffeur a annulé la course. Vous êtes intégralement remboursé sur Orange Money sans aucun frais.',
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

  // Route & Realtime Tracking State
  AnimationController? _smoothCarController;
  LatLng? _animStartPos;
  LatLng? _animEndPos;
  double? _animStartHeading;
  double? _animEndHeading;
  bool _hasReceivedRealGps = false;
  bool _hasBackendRemainingPoints = false;
  late List<LatLng> _effectiveRoute;
  late LatLng _currentCarPosition;
  double _currentCarHeading = 0.0;
  List<LatLng> _traveledPoints = [];
  List<LatLng> _remainingPoints = [];
  List<TrafficSegmentModel> _traffic = [];
  late double _remainingDistanceKm;
  late int _remainingEtaMinutes;

  @visibleForTesting
  int get remainingEtaMinutes => _remainingEtaMinutes;

  @visibleForTesting
  double get remainingDistanceKm => _remainingDistanceKm;

  @visibleForTesting
  LatLng get currentCarPosition => _currentCarPosition;

  @visibleForTesting
  bool get isOffline => _isOffline;

  @visibleForTesting
  bool get hasReceivedRealGps => _hasReceivedRealGps;

  @visibleForTesting
  double get progressRatio => _progressRatio;

  @visibleForTesting
  double get currentCarHeading => _currentCarHeading;

  @visibleForTesting
  List<LatLng> get remainingPoints => _remainingPoints;

  @visibleForTesting
  bool get hasBackendRemainingPoints => _hasBackendRemainingPoints;

  @visibleForTesting
  double get totalTripDistanceMeters => _totalTripDistanceMeters;

  @visibleForTesting
  double get liveNotificationProgress => _computeLiveTripProgress();

  double _progressRatio = 0.05;
  double _totalTripDistanceMeters = 0.0;
  double? _telemetryRemainingMeters;

  /// Progression de la notification live (iOS Live Activity / Android Live Update)
  /// calculée EXCLUSIVEMENT à partir des distances restantes reçues par WebSocket :
  /// la référence (100 %) est la première distance restante reçue au démarrage du trajet,
  /// la voiture part donc toujours du début de la ligne et n'avance qu'au rythme
  /// des mises à jour réelles du chauffeur (aucun saut lié au tracé planifié).
  /// Conservée par course pour survivre à une reconstruction de la page.
  static final Map<String, double> _liveTripBaselineByRide = {};
  double _liveTripBaselineM = 0.0;
  double? _liveTripRemainingM;
  bool _liveTripHasTelemetry = false;
  int _lastNearestRouteIndex = 0;
  final bool _isStopped = false;
  bool _driverArrivedAtDestination = false;
  final String _stopReason = 'Arrêt temporaire';
  bool _followCar = true;
  bool _isProgrammaticCameraMove = false;
  double _currentSheetExtent = 0.38;
  DateTime _lastCameraUpdateTime = DateTime.fromMillisecondsSinceEpoch(0);
  late bool _isOffline;
  Timer? _offlineMonitorTimer;
  int _consecutiveOfflineFailures = 0;
  bool _isCheckingConnectivity = false;
  String? _paymentMethod;
  String? _paymentPhone;
  bool _shareLocationWithDriver = true;
  bool _isRideShared = false;
  String? _sharedRideUrl;
  String? _sharedRideToken;
  final List<String> _sharedContactNames = [];
  final Set<String> _sharedContactPhones = {};
  List<SafetyContactModel> _trustedContacts = const [];
  late final DateTime _rideStartedAt;
  DateTime _lastLiveUpdateSync = DateTime.fromMillisecondsSinceEpoch(0);

  // Realtime Socket.IO streams & stale location tracking (PDF Seddo)
  StreamSubscription<RealtimeRideStatusEvent>? _realtimeStatusSub;
  StreamSubscription<RealtimeDriverLocationEvent>? _realtimeLocationSub;
  StreamSubscription<RealtimeRideEtaEvent>? _realtimeEtaSub;
  StreamSubscription<RealtimeRideRouteEvent>? _realtimeRouteSub;
  StreamSubscription<void>? _realtimeReconnectSub;

  DateTime _lastDriverLocationTime = DateTime.now();
  DateTime _lastRerouteFetchTime = DateTime.fromMillisecondsSinceEpoch(0);
  int _currentRouteVersion = 0;
  Timer? _stalePositionCheckTimer;
  Timer? _pollTimer;
  bool _isPositionUpdating = false;

  /// Whether to display the simulation toggle button in the bottom sheet.
  /// Kept in code for later use as requested by the user.
  static const bool _showNetworkSimulationControls = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _rideService = widget.rideService ?? RideService();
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
    _isOffline = widget.isOffline;
    _paymentMethod = widget.paymentMethod;
    _paymentPhone = widget.paymentPhone;
    _rideStartedAt = DateTime.now();
    _traffic = List<TrafficSegmentModel>.from(widget.rideOption.traffic);
    _currentSheetExtent = _isOffline ? 0.25 : 0.38;
    _initRoute();
    _liveTripBaselineByRide.remove(_liveTripRideKey);
    _liveTripBaselineM = 0.0;
    _liveTripRemainingM = null;
    _liveTripHasTelemetry = false;
    _persistLocalState();
    _startOfflineMonitor();
    _loadCustomMarkers();
    _startOrSyncLiveUpdate();

    final bool isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');

    if (!isTest || !widget.isOffline) {
      NetworkConnectivityService.isConnected.then((online) {
        if (mounted && online && _isOffline) {
          _onNetworkRestored();
        }
      });
    }

    if (!isTest) {
      SafetyService().fetchEmergencyContacts().then((contacts) {
        if (mounted && contacts.isNotEmpty) {
          setState(() {
            _trustedContacts = contacts;
          });
        }
      }).catchError((_) {});
    }

    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';

    // Contrôleur de déplacement fluide du marqueur voiture et rotation selon le cap backend
    _smoothCarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..addListener(() {
        if (!mounted || _isOffline) return;
        final t = _smoothCarController!.value;
        if (_animStartPos != null && _animEndPos != null) {
          final lat = _animStartPos!.latitude +
              (_animEndPos!.latitude - _animStartPos!.latitude) * t;
          final lng = _animStartPos!.longitude +
              (_animEndPos!.longitude - _animStartPos!.longitude) * t;

          double curHead = _currentCarHeading;
          if (_animStartHeading != null && _animEndHeading != null) {
            final diff = (_animEndHeading! - _animStartHeading! + 180) % 360 - 180;
            final uncur = (_animStartHeading! + diff * t) % 360;
            curHead = uncur < 0 ? uncur + 360 : uncur;
          }

          setState(() {
            _currentCarPosition = LatLng(lat, lng);
            _currentCarHeading = curHead;
          });
        }
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          if (_animEndPos != null && mounted && !_isOffline) {
            setState(() {
              _currentCarPosition = _animEndPos!;
              if (_animEndHeading != null) {
                _currentCarHeading = _animEndHeading!;
              }
            });
          }
        }
      });

    // Connexion WebSocket en direct pour suivre la course (PDF Seddo)
    if (!RealtimeService().isConnected) {
      RealtimeService().connect();
    }
    if (effectiveRideId.isNotEmpty) {
      RealtimeService().joinRide(effectiveRideId);
    }

    // Appliquer immédiatement le dernier statut en mémoire WebSocket
    final cachedStatus = RealtimeService().lastRideStatusEvent;
    if (cachedStatus != null) {
      final matchesRide = effectiveRideId.isEmpty ||
          cachedStatus.rideId.isEmpty ||
          cachedStatus.rideId == effectiveRideId ||
          cachedStatus.rideId.endsWith(effectiveRideId) ||
          effectiveRideId.endsWith(cachedStatus.rideId);
      if (matchesRide) {
        final s = cachedStatus.status.toUpperCase();
        if (s == 'COMPLETED' ||
            s == 'FINISHED' ||
            s == 'DONE' ||
            s == 'RIDE_COMPLETED' ||
            s.contains('COMPLET') ||
            s.contains('FINISH')) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _cleanupRealtime();
              _onTripCompleted();
            }
          });
        }
      }
    }

    _realtimeStatusSub =
        RealtimeService().rideStatusStream.listen((event) {
      if (!mounted) return;
      final curRideId = widget.rideId ?? RideService.lastCreatedRideId ?? effectiveRideId;
      final matchesRide = curRideId.isEmpty ||
          event.rideId.isEmpty ||
          event.rideId == curRideId ||
          event.rideId.endsWith(curRideId) ||
          curRideId.endsWith(event.rideId);
      if (matchesRide) {
        // Si l'événement statut ou mise à jour de course inclut un nouvel itinéraire ou des arrêts
        final raw = event.raw;
        _mergeStopsFromPayload(raw);
        final rideObj = raw['ride'] is Map<String, dynamic>
            ? raw['ride'] as Map<String, dynamic>
            : (raw['data'] is Map<String, dynamic>
                ? raw['data'] as Map<String, dynamic>
                : raw);
        // Prioriser les tracés dynamiques recalculés par rapport au plannedPolyline initial
        final rawPoly = (rideObj['polyline'] as String?) ??
            (rideObj['activePolyline'] as String?) ??
            (rideObj['currentPolyline'] as String?) ??
            (rideObj['route'] is Map ? (rideObj['route']['polyline'] as String?) : null) ??
            (_effectiveRoute.isEmpty ? (rideObj['plannedPolyline'] as String?) : null);
        final statusVer = (rideObj['routeVersion'] ??
                rideObj['version'] ??
                (rideObj['route'] is Map ? rideObj['route']['version'] : null) as num?)
            ?.toInt() ?? 0;
        if (rawPoly is String && rawPoly.isNotEmpty) {
          final pts = RouteService.decodePolyline(rawPoly);
          if (pts.length >= 2 && pts != _effectiveRoute) {
            debugPrint('[ActiveRide] 🔄 Nouvel itinéraire reçu dans le statut/raw: ${pts.length} pts (v$statusVer)');
            _setNewRoute(pts, version: statusVer);
          }
        }

        final s = event.status.toUpperCase();
        if (s == 'ARRIVED' ||
            s == 'DRIVER_ARRIVED' ||
            s == 'DRIVER_AT_DESTINATION') {
          setState(() {
            _driverArrivedAtDestination = true;
          });
        } else if (s == 'COMPLETED' ||
            s == 'FINISHED' ||
            s == 'DONE' ||
            s == 'RIDE_COMPLETED' ||
            s.contains('COMPLET') ||
            s.contains('FINISH')) {
          _cleanupRealtime();
          _onTripCompleted();
        } else if (s.contains('CANCEL') ||
            s.contains('REJECT') ||
            s.contains('DECLIN') ||
            s.contains('ABORT') ||
            s == 'NO_DRIVER' ||
            s == 'NO_SHOW') {
          _onDriverCancelled(event);
          return;
        }
      }
    });

      _realtimeLocationSub =
          RealtimeService().driverLocationStream.listen((event) {
        if (!mounted) return;
        final matchesRide = effectiveRideId.isEmpty ||
            event.rideId == null ||
            event.rideId!.isEmpty ||
            event.rideId == effectiveRideId ||
            event.rideId!.endsWith(effectiveRideId) ||
            effectiveRideId.endsWith(event.rideId!) ||
            (event.driverId != null &&
                event.driverId!.isNotEmpty &&
                (event.driverId == widget.driver.id ||
                    widget.driver.id.endsWith(event.driverId!) ||
                    event.driverId!.endsWith(widget.driver.id)));
        if (matchesRide) {
          _lastDriverLocationTime = DateTime.now();
          if (_isPositionUpdating) {
            setState(() {
              _isPositionUpdating = false;
            });
          }

          // 1. polyline : tracé restant envoyé en direct par le chauffeur (reroutage backend)
          final isOlderVersion =
              event.version > 0 && event.version < _currentRouteVersion;

          if (event.remainingPoints.length >= 2 && !isOlderVersion) {
            final remainingDistM = event.remainingM ??
                event.distanceMeters ??
                _calculatePolylineDistanceMeters(event.remainingPoints);
            setState(() {
              _hasBackendRemainingPoints = true;
              _remainingPoints = List<LatLng>.from(event.remainingPoints);
              _effectiveRoute = List<LatLng>.from(event.remainingPoints);
              _lastNearestRouteIndex = 0;
              _traveledPoints = []; // Pas de ligne artificielle
              if (event.traffic.isNotEmpty) {
                _traffic = event.traffic;
              }
              _recordLiveTripRemaining(remainingDistM, fromTelemetry: true);
              _progressRatio = _computeRouteProgress(remainingDistM);
              _remainingDistanceKm = remainingDistM / 1000.0;
            });
          } else if (event.traffic.isNotEmpty) {
            setState(() {
              _traffic = event.traffic;
            });
          }

          // 2. remainingM, etaS : distance et temps restants, barre de progression, Live Activity
          // Écoute directe de ce qui reste du trajet le long du tracé réel (comme l'application chauffeur)
          final remainingMFromPoints = event.remainingPoints.length >= 2
              ? _calculatePolylineDistanceMeters(event.remainingPoints)
              : null;
          final effectiveRemainingM = event.remainingM ??
              event.distanceMeters ??
              remainingMFromPoints;

          if (effectiveRemainingM != null && effectiveRemainingM > 0) {
            _telemetryRemainingMeters = effectiveRemainingM;
            _recordLiveTripRemaining(effectiveRemainingM, fromTelemetry: true);
            final progressFromRemaining = _computeRouteProgress(effectiveRemainingM);
            setState(() {
              _progressRatio = progressFromRemaining;
              _remainingDistanceKm = effectiveRemainingM > 100
                  ? effectiveRemainingM / 1000.0
                  : effectiveRemainingM;
            });
          }

          final effectiveEtaS = event.etaS;
          if (effectiveEtaS != null && effectiveEtaS > 0) {
            final mins = (effectiveEtaS / 60.0).ceil();
            setState(() {
              _remainingEtaMinutes = mins;
            });
            _syncLiveUpdate(progress: _progressRatio, etaMinutes: mins);
          } else if (event.etaMinutes != null && event.etaMinutes! > 0) {
            setState(() {
              _remainingEtaMinutes = event.etaMinutes!;
            });
            _syncLiveUpdate(
                progress: _progressRatio, etaMinutes: event.etaMinutes!);
          } else {
            _syncLiveUpdate(
                progress: _progressRatio, etaMinutes: _remainingEtaMinutes);
          }

          // 3. animateMs, lat, lng, heading : position posée sur la route et cap direct backend
          if (event.location.latitude != 0 && event.location.longitude != 0) {
            updateCarLocation(
              event.location,
              heading: event.heading,
              animateMs: event.animateMs,
            );
          }
        }
      });

      _realtimeEtaSub = RealtimeService().rideEtaStream.listen((event) {
        if (!mounted) return;
        final matchesRide = event.rideId == null ||
            event.rideId!.isEmpty ||
            event.rideId == effectiveRideId ||
            event.rideId!.endsWith(effectiveRideId) ||
            effectiveRideId.endsWith(event.rideId!);
        if (matchesRide) {
          if (event.distanceMeters != null && event.distanceMeters! > 0) {
            final distM = event.distanceMeters!.toDouble();
            _telemetryRemainingMeters = distM;
            _recordLiveTripRemaining(distM, fromTelemetry: false);
            _progressRatio = _computeRouteProgress(distM);
            setState(() {
              _remainingDistanceKm = distM / 1000.0;
            });
          }
          if (event.etaMinutes > 0) {
            setState(() {
              _remainingEtaMinutes = event.etaMinutes;
            });
            _syncLiveUpdate(
                progress: _progressRatio, etaMinutes: event.etaMinutes);
          }
        }
      });

      _realtimeRouteSub = RealtimeService().rideRouteStream.listen((event) {
        if (!mounted) return;
        final matchesRide = event.rideId == null ||
            event.rideId!.isEmpty ||
            event.rideId == effectiveRideId ||
            event.rideId!.endsWith(effectiveRideId) ||
            effectiveRideId.endsWith(event.rideId!);
        if (matchesRide) {
          if (event.points.length >= 2) {
            debugPrint(
                '[ActiveRide] 🗺️ Nouvel itinéraire reçu via rideRouteStream (${event.points.length} points, v${event.version})');
            final newVer = event.version > 0
                ? event.version
                : (_currentRouteVersion + 1);
            _setNewRoute(event.points, version: newVer, force: true);
            if (event.traffic.isNotEmpty) {
              setState(() {
                _traffic = event.traffic;
              });
            }
            if (event.distanceMeters != null && event.distanceMeters! > 0) {
              setState(() {
                _remainingDistanceKm = event.distanceMeters! / 1000.0;
              });
            }
            if (event.durationSeconds != null && event.durationSeconds! > 0) {
              setState(() {
                _remainingEtaMinutes = (event.durationSeconds! / 60.0).ceil();
              });
            }
          }
        }
      });

      _stalePositionCheckTimer =
          Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted && _progressRatio < 0.99) {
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

      // Synchronisation initiale et resynchronisation dès reconnexion
      _fetchRideDetails(effectiveRideId);
      if (_stops.isEmpty) {
        _fetchCurrentRideStops();
      }

      _realtimeReconnectSub = RealtimeService().onReconnect.listen((_) {
        if (mounted) {
          RealtimeService().joinRide(effectiveRideId);
          _fetchRideDetails(effectiveRideId);
        }
      });

      // Filet de sécurité actif : vérification périodique (toutes les 6s)
      if (!isTest && effectiveRideId.isNotEmpty) {
        _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
          if (mounted) {
            _fetchRideDetails(effectiveRideId);
          }
        });
      }
  }

  /// Récupère l'état actuel de la course via REST pour garantir l'actualisation en temps réel
  Future<void> _fetchRideDetails(String id) async {
    try {
      final data = await _rideService.getRideDetails(id);
      if (data != null && mounted) {
        _applyRideDetails(data);
      }
    } catch (e) {
      debugPrint('[ActiveRidePage] ⚠️ Erreur getRideDetails: $e');
    }
  }

  /// Applique les données retournées par GET /v1/rides/{id}
  void _applyRideDetails(Map<String, dynamic> data) {
    if (!mounted || _isOffline) return;

    _mergeStopsFromPayload(data);

    final rideObj = data['ride'] is Map<String, dynamic>
        ? data['ride'] as Map<String, dynamic>
        : data;

    final status = (rideObj['status'] as String? ?? '').toUpperCase();

    // 1. Course arrivée ou terminée
    if (status == 'ARRIVED' || status == 'DRIVER_ARRIVED' || status == 'DRIVER_AT_DESTINATION') {
      setState(() {
        _driverArrivedAtDestination = true;
      });
    } else if (status == 'COMPLETED' ||
        status == 'FINISHED' ||
        status == 'DONE' ||
        status == 'RIDE_COMPLETED') {
      _cleanupRealtime();
      _onTripCompleted();
      return;
    }

    // Récupérer la méthode de paiement si transmise par le serveur
    final pMap = rideObj['payment'] is Map<String, dynamic>
        ? rideObj['payment'] as Map<String, dynamic>
        : null;
    if (pMap != null) {
      if (pMap['method'] != null) {
        _paymentMethod = pMap['method'].toString().toUpperCase();
      }
      if (pMap['phone'] != null) {
        _paymentPhone = pMap['phone'].toString();
      }
    }

    // 2. Course annulée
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

    // 3. Mise à jour de la polyline réelle si fournie par l'API (priorité aux tracés dynamiques recalculés)
    final routeObj = rideObj['route'] is Map<String, dynamic>
        ? rideObj['route'] as Map<String, dynamic>
        : null;
    final activePolyStr = (routeObj?['polyline'] as String?) ??
        (routeObj?['currentPolyline'] as String?) ??
        (routeObj?['activePolyline'] as String?) ??
        (rideObj['activePolyline'] as String?) ??
        (rideObj['currentPolyline'] as String?) ??
        (rideObj['polyline'] as String?) ??
        (rideObj['encodedPolyline'] as String?) ??
        (routeObj?['encodedPolyline'] as String?) ??
        // Le plannedPolyline statique initial ne sert qu'au tout premier affichage s'il n'y a aucun tracé
        (_effectiveRoute.isEmpty
            ? ((rideObj['plannedPolyline'] as String?) ??
                (routeObj?['plannedPolyline'] as String?))
            : null);
    final restVersion = (rideObj['routeVersion'] ??
            rideObj['version'] ??
            routeObj?['version'] as num?)
        ?.toInt() ?? 0;
    if (activePolyStr != null && activePolyStr.isNotEmpty) {
      final tripPts = RouteService.decodePolyline(activePolyStr);
      // Ne remplacer la route que si les points correspondent à un vrai tracé routier (>= 2 points)
      // et ne JAMAIS forcer l'écrasement d'un itinéraire direct WebSocket avec un tracé REST non-versionné (v0)
      if (tripPts.length >= 2 && tripPts != _effectiveRoute) {
        _setNewRoute(tripPts, version: restVersion, force: false);
      }
    }

    // 4. Mise à jour de la position GPS du chauffeur si retournée
    final driverObj = rideObj['driver'] is Map<String, dynamic>
        ? rideObj['driver'] as Map<String, dynamic>
        : null;

    if (driverObj != null) {
      final previousColor = _currentDriver.carColor;
      final parsedDriver = DriverModel.fromRideJson(
        data,
        defaultRideType: widget.rideOption.type,
        fallbackCarColor: previousColor,
        fallbackName: _currentDriver.name,
      );
      setState(() {
        _currentDriver = _currentDriver.copyWith(
          name: parsedDriver.name,
          licensePlate: parsedDriver.licensePlate,
          carModel: parsedDriver.carModel,
          carColor: parsedDriver.carColor,
          phone: parsedDriver.phone,
          photoUrl: parsedDriver.photoUrl ?? _currentDriver.photoUrl,
          rating: parsedDriver.rating,
        );
      });
      if (_currentDriver.carColor != previousColor) {
        _loadCustomMarkers();
      }
    }
    final posObj = driverObj?['position'] is Map<String, dynamic>
        ? driverObj!['position'] as Map<String, dynamic>
        : (driverObj?['location'] is Map<String, dynamic>
            ? driverObj!['location'] as Map<String, dynamic>
            : (rideObj['driverPosition'] is Map<String, dynamic>
                ? rideObj['driverPosition'] as Map<String, dynamic>
                : (rideObj['position'] is Map<String, dynamic>
                    ? rideObj['position'] as Map<String, dynamic>
                    : null)));

    final lat = (posObj?['lat'] ??
            posObj?['latitude'] ??
            driverObj?['lat'] ??
            driverObj?['latitude'] ??
            rideObj['lat'] ??
            rideObj['latitude'] as num?)
        ?.toDouble();
    final lng = (posObj?['lng'] ??
            posObj?['longitude'] ??
            driverObj?['lng'] ??
            driverObj?['longitude'] ??
            rideObj['lng'] ??
            rideObj['longitude'] as num?)
        ?.toDouble();
    final heading = (posObj?['heading'] ??
            posObj?['cap'] ??
            posObj?['bearing'] ??
            posObj?['direction'] ??
            posObj?['course'] ??
            driverObj?['heading'] ??
            driverObj?['cap'] ??
            driverObj?['bearing'] ??
            driverObj?['direction'] ??
            driverObj?['course'] ??
            rideObj['heading'] ??
            rideObj['cap'] as num?)
        ?.toDouble();

    final durS = (rideObj['durationSeconds'] ??
            rideObj['duration'] ??
            routeObj?['durationSeconds'] ??
            routeObj?['duration'] as num?)
        ?.toInt();
    final etaM = (rideObj['etaMinutes'] ??
            rideObj['eta'] ??
            (durS != null && durS > 0 ? (durS / 60.0).ceil() : null) as num?)
        ?.toInt();
    final distM = (rideObj['distanceMeters'] ??
            rideObj['distance'] ??
            routeObj?['distanceMeters'] ??
            routeObj?['distance'] as num?)
        ?.toDouble();

    if (etaM != null && etaM > 0) {
      _remainingEtaMinutes = etaM;
    }
    if (distM != null && distM > 0) {
      final effDistM = distM > 100 ? distM : distM * 1000.0;
      _remainingDistanceKm = effDistM / 1000.0;
      if (_totalTripDistanceMeters <= 0) {
        _totalTripDistanceMeters =
            _calculatePolylineDistanceMeters(_effectiveRoute);
      }
      if (_totalTripDistanceMeters > 0) {
        if (effDistM > _totalTripDistanceMeters) {
          _totalTripDistanceMeters = effDistM;
        }
        _progressRatio =
            (1.0 - (effDistM / _totalTripDistanceMeters)).clamp(0.05, 0.98);
      }
    }

    // Ne jamais écraser un suivi GPS WebSocket actif avec une position REST potentiellement en cache
    final hasRecentRealtimeGps = _hasReceivedRealGps &&
        DateTime.now().difference(_lastDriverLocationTime).inSeconds < 15;
    if (!hasRecentRealtimeGps &&
        lat != null &&
        lng != null &&
        lat != 0.0 &&
        lng != 0.0) {
      _lastDriverLocationTime = DateTime.now();
      if (_isPositionUpdating) {
        setState(() {
          _isPositionUpdating = false;
        });
      }
      updateCarLocation(LatLng(lat, lng), heading: heading);
    }
  }

  void _persistLocalState() {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'current';
    ActiveRideOfflineStorage.saveActiveRide(
      rideId: effectiveRideId,
      status: 'IN_PROGRESS',
      departure: widget.departure,
      destination: widget.destination,
      stops: _effectiveStops,
      driver: widget.driver,
      rideOption: widget.rideOption,
      departureCode: '4821',
      polylinePoints: _effectiveRoute,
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
        '[ActiveRidePage] 🌐 Réseau rétabli ! Resynchronisation automatique...');
    _consecutiveOfflineFailures = 0;
    NetworkConnectivityService.markOnline();

    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';

    // 1. Débloquer immédiatement l'interface utilisateur et masquer la bannière
    if (mounted) {
      setState(() {
        _isOffline = false;
        _currentSheetExtent = 0.38;
      });
      if (_effectiveRoute.length < 2) {
        _loadRoadRoute();
      }
    }

    // 2. Reconnexion WebSocket en tâche de fond
    RealtimeService().connect();
    if (effectiveRideId.isNotEmpty) {
      RealtimeService().joinRide(effectiveRideId);
      _fetchRideDetails(effectiveRideId);
    }

    // 3. Resynchronisation du statut réel avec le serveur
    try {
      final res = await _rideService.getCurrentRide();
      if (!mounted) return;
      _mergeStopsFromPayload(res);
      final ride = res?['ride'] as Map<String, dynamic>?;
      if (ride != null) {
        final status = (ride['status'] as String? ?? '').toUpperCase();
        if (status == 'COMPLETED') {
          await ActiveRideOfflineStorage.clearActiveRide();
          if (!mounted) return;
          _onTripCompleted();
          return;
        } else if (status.contains('CANCEL') ||
            status.contains('REJECT') ||
            status.contains('DECLIN') ||
            status.contains('ABORT') ||
            status == 'NO_DRIVER' ||
            status == 'NO_SHOW') {
          await ActiveRideOfflineStorage.clearActiveRide();
          if (!mounted) return;
          _onDriverCancelled(RealtimeRideStatusEvent(
            rideId: widget.rideId ?? '',
            status: status,
            timestamp: DateTime.now(),
            cancellationReason: 'Annulée par le chauffeur en cours de route',
          ));
          return;
        }
      }
    } catch (_) {}

    // 4. Vidage de la file d'attente hors-ligne
    try {
      await ActiveRideOfflineStorage.flushQueue(_rideService);
    } catch (_) {}
  }

  void _cleanupRealtime() {
    _offlineMonitorTimer?.cancel();
    _pollTimer?.cancel();
    _stalePositionCheckTimer?.cancel();
    _realtimeStatusSub?.cancel();
    _realtimeLocationSub?.cancel();
    _realtimeEtaSub?.cancel();
    _realtimeRouteSub?.cancel();
    _realtimeReconnectSub?.cancel();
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
      final effectiveRideId =
          widget.rideId ?? RideService.lastCreatedRideId ?? '';
      if (effectiveRideId.isNotEmpty) {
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
    _cleanupRealtime();
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (effectiveRideId.isNotEmpty) {
      RealtimeService().leaveRide(effectiveRideId);
    }
    _smoothCarController?.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  /// Calcule la distance cumulée réelle en mètres le long d'un polyline
  double _calculatePolylineDistanceMeters(List<LatLng> points) {
    if (points.length < 2) return 0.0;
    double total = 0.0;
    for (int i = 0; i < points.length - 1; i++) {
      total += _haversineMeters(points[i], points[i + 1]);
    }
    return total;
  }

  void _initRoute() {
    // Prioriser la polyline passée en paramètre si elle contient un tracé routier valide
    if (widget.polylinePoints.length >= 2) {
      _effectiveRoute = List<LatLng>.from(widget.polylinePoints);
    } else {
      // Ne JAMAIS tracer de vol d'oiseau artificiel (lignes droites entre départ et destination)
      _effectiveRoute = [];
    }

    _totalTripDistanceMeters = _calculatePolylineDistanceMeters(_effectiveRoute);
    if (_totalTripDistanceMeters <= 0 &&
        widget.rideOption.distanceM != null &&
        widget.rideOption.distanceM! > 0) {
      _totalTripDistanceMeters = widget.rideOption.distanceM!.toDouble();
    }

    // Position et cap initiaux du véhicule :
    // Priorité absolue aux données fournies par le backend (position et cap) sans aucun recalcul front
    if (_effectiveRoute.isNotEmpty) {
      _currentCarPosition = _effectiveRoute.first;
    } else if (widget.driver.currentLocation.latitude != 0 &&
        widget.driver.currentLocation.longitude != 0 &&
        widget.driver.currentLocation.latitude != 14.6937) {
      _currentCarPosition = widget.driver.currentLocation;
    } else {
      _currentCarPosition =
          LatLng(widget.departure.latitude, widget.departure.longitude);
    }

    final initialRouteBearing = _effectiveRoute.length >= 2
        ? _calculateBearing(_effectiveRoute[0], _effectiveRoute[1])
        : null;

    if (_effectiveRoute.length >= 2) {
      if (widget.driver.heading != null && widget.driver.heading != 0.0) {
        final diff =
            (widget.driver.heading! - initialRouteBearing!).abs() % 360.0;
        final angleDiff = diff > 180.0 ? 360.0 - diff : diff;
        // Si le cap transmis est en sens inverse (> 100°, ex: cap d'approche résiduel à 180°),
        // orienter immédiatement l'avant de la voiture face à la polyline de course
        if (angleDiff > 100.0) {
          _currentCarHeading = initialRouteBearing;
        } else {
          _currentCarHeading = widget.driver.heading!;
        }
      } else {
        _currentCarHeading = initialRouteBearing!;
      }
    } else if (widget.driver.heading != null) {
      _currentCarHeading = widget.driver.heading!;
    } else {
      _currentCarHeading = 0.0;
    }

    final optDistKm = (widget.rideOption.distanceM != null &&
            widget.rideOption.distanceM! > 0)
        ? widget.rideOption.distanceM! / 1000.0
        : 5.0;
    _remainingDistanceKm = widget.driver.distanceKm > 0
        ? widget.driver.distanceKm
        : (_totalTripDistanceMeters > 0
            ? _totalTripDistanceMeters / 1000.0
            : optDistKm);
    if (widget.driver.distanceKm > 0 &&
        _totalTripDistanceMeters < widget.driver.distanceKm * 1000.0) {
      _totalTripDistanceMeters = widget.driver.distanceKm * 1000.0;
    }

    final optEtaMin = (widget.rideOption.durationS != null &&
            widget.rideOption.durationS! > 0)
        ? (widget.rideOption.durationS! / 60).ceil()
        : 12;
    _remainingEtaMinutes = widget.driver.etaMinutes > 0
        ? widget.driver.etaMinutes
        : optEtaMin;

    _traveledPoints = [];
    _remainingPoints = List<LatLng>.from(_effectiveRoute);
    _lastNearestRouteIndex = 0;
    _progressRatio = 0.05;

    // Si pas de route routière valide, charger les vraies routes
    if (_effectiveRoute.length < 2) {
      _loadRoadRoute();
    }
  }

  void _setNewRoute(List<LatLng> newRoute,
      {int version = 0, bool force = false}) {
    if (newRoute.length < 2) return;

    // Protection 1 : Rejet des versions de route strictement antérieures
    if (!force && version > 0 && version < _currentRouteVersion) {
      debugPrint(
          '[ActiveRide] 🛡️ Ignoré itinéraire obsolète v$version (version courante v$_currentRouteVersion)');
      return;
    }

    // Protection 2 : Verrou anti-écrasement permanent : si un itinéraire dynamique versionné est déjà actif
    // (reçu en direct via WebSocket), rejeter les tracés non-versionnés (v0) provenant du polling REST
    // ou du plannedPolyline statique initial pour empêcher que le tracé ne disparaisse ou ne revienne à l'ancien départ.
    if (!force && version == 0 && _currentRouteVersion > 0) {
      debugPrint(
          '[ActiveRide] 🛡️ Tracé REST non versionné (v0) ignoré car itinéraire dynamique v$_currentRouteVersion déjà actif');
      return;
    }

    if (version > _currentRouteVersion) {
      _currentRouteVersion = version;
    }

    setState(() {
      _hasBackendRemainingPoints = true;
      _effectiveRoute = List<LatLng>.from(newRoute);
      _remainingPoints = List<LatLng>.from(newRoute);
      _traveledPoints = [];
      _totalTripDistanceMeters =
          _calculatePolylineDistanceMeters(_effectiveRoute);
      _lastNearestRouteIndex = 0;
      // Si aucun GPS réel n'a encore été reçu, positionner le véhicule au début
      if (!_hasReceivedRealGps) {
        if (widget.driver.currentLocation.latitude != 0 &&
            widget.driver.currentLocation.longitude != 0 &&
            widget.driver.currentLocation.latitude != 14.6937) {
          _currentCarPosition = widget.driver.currentLocation;
        } else {
          _currentCarPosition = _effectiveRoute.first;
        }
        if (_effectiveRoute.length >= 2) {
          final routeBearing =
              _calculateBearing(_effectiveRoute[0], _effectiveRoute[1]);
          if (widget.driver.heading != null && widget.driver.heading != 0.0) {
            final diff = (widget.driver.heading! - routeBearing).abs() % 360.0;
            final angleDiff = diff > 180.0 ? 360.0 - diff : diff;
            if (angleDiff > 100.0) {
              _currentCarHeading = routeBearing;
            } else {
              _currentCarHeading = widget.driver.heading!;
            }
          } else {
            _currentCarHeading = routeBearing;
          }
        } else if (widget.driver.heading != null) {
          _currentCarHeading = widget.driver.heading!;
        }
      }
    });
  }

  int _findNearestRouteIndex(LatLng point) {
    if (_effectiveRoute.isEmpty) return 0;

    // Recherche d'abord dans une fenêtre progressive autour de la dernière position connue pour
    // éviter tout saut artificiel vers l'avant sur un tracé qui boucle ou croise une autre voie
    final startIndex = math.max(0, _lastNearestRouteIndex - 5);
    final endIndex =
        math.min(_effectiveRoute.length, _lastNearestRouteIndex + 60);

    int bestIdx = _lastNearestRouteIndex.clamp(0, _effectiveRoute.length - 1);
    double minDistance = double.infinity;

    for (int i = startIndex; i < endIndex; i++) {
      final p = _effectiveRoute[i];
      final dLat = p.latitude - point.latitude;
      final dLon = p.longitude - point.longitude;
      final distSq = dLat * dLat + dLon * dLon;
      if (distSq < minDistance) {
        minDistance = distSq;
        bestIdx = i;
      }
    }

    // Si le point est trouvé à une distance raisonnable (< 200m environ), on valide
    if (minDistance < 0.000004 || startIndex == 0) {
      _lastNearestRouteIndex = bestIdx;
      return bestIdx;
    }

    // Fallback recherche globale si la voiture s'est écartée ou lors du démarrage
    minDistance = double.infinity;
    for (int i = 0; i < _effectiveRoute.length; i++) {
      final p = _effectiveRoute[i];
      final dLat = p.latitude - point.latitude;
      final dLon = p.longitude - point.longitude;
      final distSq = dLat * dLat + dLon * dLon;
      if (distSq < minDistance) {
        minDistance = distSq;
        bestIdx = i;
      }
    }
    _lastNearestRouteIndex = bestIdx;
    return bestIdx;
  }

  /// Découpe la route réelle en tronçon parcouru et tronçon restant basé sur
  /// la vraie position du chauffeur reçue en direct sans jamais déplacer ou contraindre la voiture
  /// et SANS JAMAIS tracer de ligne artificielle en vol d'oiseau vers la voiture.
  void _updateRouteProgressForCar(LatLng curPos) {
    if (_hasBackendRemainingPoints) {
      // Le backend gère déjà l'intégralité du tracé restant (déjà coupé à la voiture)
      // Aucun calcul côté front ne doit découper ou modifier ce tracé.
      return;
    }
    if (_effectiveRoute.length < 2) {
      _traveledPoints = [];
      _remainingPoints = [];
      return;
    }

    final nearestIdx = _findNearestRouteIndex(curPos);
    _lastNearestRouteIndex = nearestIdx;
    final nearestPt = _effectiveRoute[nearestIdx];
    final distToRoute = _haversineMeters(curPos, nearestPt);

    final isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';

    // Si la voiture s'est écartée de l'itinéraire (> 120m), le chauffeur a pris une autre route
    // et le backend recalcule : NE JAMAIS découper artificiellement l'ancien tracé !
    if (distToRoute > 120.0) {
      if (effectiveRideId.isNotEmpty &&
          mounted &&
          !isTest &&
          !_isOffline &&
          DateTime.now().difference(_lastRerouteFetchTime).inSeconds > 5) {
        _lastRerouteFetchTime = DateTime.now();
        _fetchRideDetails(effectiveRideId);
      }
      return;
    }

    // Découper les points dépassés au fur et à mesure que le véhicule avance le long de l'itinéraire
    final traveled = <LatLng>[];
    for (int i = 0; i <= nearestIdx && i < _effectiveRoute.length; i++) {
      traveled.add(_effectiveRoute[i]);
    }

    final remaining = <LatLng>[];
    for (int i = nearestIdx; i < _effectiveRoute.length; i++) {
      remaining.add(_effectiveRoute[i]);
    }

    _traveledPoints = traveled;
    if (remaining.length >= 2) {
      _remainingPoints = remaining;
    }

    // Calcul de la progression physique exacte selon la distance métrique restant à parcourir
    // (exactement comme le fait l'application chauffeur sur sa ligne horizontale)
    final remainingM = _calculatePolylineDistanceMeters(_remainingPoints);
    final traveledM = _calculatePolylineDistanceMeters(_traveledPoints);
    final totalM = traveledM + remainingM;

    if (totalM > 0) {
      if (totalM > _totalTripDistanceMeters) {
        _totalTripDistanceMeters = totalM;
      }
      if (_telemetryRemainingMeters != null &&
          _telemetryRemainingMeters! > 0) {
        _progressRatio = _computeRouteProgress(_telemetryRemainingMeters);
      } else {
        final calculatedRatio = (traveledM / totalM).clamp(0.0, 0.98);
        _progressRatio = calculatedRatio;
      }
      if (effectiveRideId.isEmpty && widget.driver.distanceKm <= 0) {
        _remainingDistanceKm = remainingM / 1000.0;
      }
    }

    // SUPPRESSION STRICTE DE TOUT CALCUL CÔTÉ FRONT DU TRAJET :
    // Dès qu'une course est active côté backend ou qu'un signal GPS réel est reçu,
    // toutes les métriques (ETA, distance restante) proviennent EXCLUSIVEMENT du backend (WebSocket / REST).
    // Aucun recalcul local n'est effectué pour garantir une concordance 100% avec le chauffeur.

    final now = DateTime.now();
    if (now.difference(_lastLiveUpdateSync).inMilliseconds > 2000) {
      _lastLiveUpdateSync = now;
      _syncLiveUpdate();
    }

    if (_followCar && _mapController != null) {
      if (now.difference(_lastCameraUpdateTime).inMilliseconds > 1000) {
        _lastCameraUpdateTime = now;
        _isProgrammaticCameraMove = true;
        _mapController?.animateCamera(
          CameraUpdate.newLatLng(curPos),
        );
      }
    }
  }

  Future<void> _loadRoadRoute() async {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? '';
    // Pour une course réelle connectée au backend, le client ne calcule JAMAIS la route lui-même.
    // L'itinéraire provient EXCLUSIVEMENT du backend (plannedPolyline / ride.route.updated).
    if (effectiveRideId.isNotEmpty) {
      _fetchRideDetails(effectiveRideId);
      return;
    }

    try {
      final origin =
          LatLng(widget.departure.latitude, widget.departure.longitude);
      final dest =
          LatLng(widget.destination.latitude, widget.destination.longitude);
      final details =
          await RouteService().getRoute(origin: origin, destination: dest);
      if (details.polylinePoints.length >= 2 && mounted) {
        _setNewRoute(details.polylinePoints);
        if (!_hasReceivedRealGps) {
          if (details.distanceKm > 0) {
            setState(() {
              _remainingDistanceKm = details.distanceKm;
            });
          }
          if (details.durationMinutes > 0) {
            setState(() {
              _remainingEtaMinutes = details.durationMinutes;
            });
          }
        }
      }
    } catch (e) {
      debugPrint('[ActiveRidePage] Note route loading fallback: $e');
    }
  }

  double _haversineMeters(LatLng p1, LatLng p2) {
    const r = 6371000.0;
    final dLat = (p2.latitude - p1.latitude) * (math.pi / 180.0);
    final dLon = (p2.longitude - p1.longitude) * (math.pi / 180.0);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(p1.latitude * (math.pi / 180.0)) *
            math.cos(p2.latitude * (math.pi / 180.0)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return r * c;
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

  void _startOrSyncLiveUpdate() {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'seddo_active_ride';
    final data = RideLiveUpdateData(
      rideId: effectiveRideId,
      driverName: _currentDriver.name,
      carModel: _currentDriver.carModel,
      carColor: _currentDriver.carColor,
      licensePlate: _currentDriver.licensePlate,
      departureText: widget.departure.mainText,
      destinationText: widget.destination.mainText,
      statusLabel: 'En route vers ${widget.destination.mainText}',
      phase: RideLiveUpdatePhase.inProgress,
      etaMinutes: _remainingEtaMinutes,
      progress: 0.0,
      updatedAtTimestamp: DateTime.now().millisecondsSinceEpoch,
    );
    try {
      RideLiveUpdateServiceImpl().startLiveUpdate(data);
    } catch (_) {
      RideLiveUpdateServiceImpl().updateLiveUpdate(data);
    }
  }

  /// Enregistre une distance restante reçue par WebSocket pour la notification live.
  /// - La première valeur GPS reçue sert STRICTEMENT de référence initiale (début de la ligne horizontale à 0.0).
  /// - Totalement découplée de `_totalTripDistanceMeters` (estimation pré-course / polyline planifiée) afin que
  ///   la ligne ne soit jamais pré-remplie avant que la voiture ne commence réellement à avancer.
  /// - Si un nouvel itinéraire rallonge le trajet, la référence est agrandie pour garder une progression fluide.
  void _recordLiveTripRemaining(double remainingM, {required bool fromTelemetry}) {
    if (remainingM <= 0) return;
    if (!fromTelemetry && _liveTripHasTelemetry) return;

    final rideKey = _liveTripRideKey;
    if (fromTelemetry && !_liveTripHasTelemetry) {
      // Premier paquet GPS réel du trajet : ancrer strictement la ligne à 0% (aucun saut initial)
      _liveTripHasTelemetry = true;
      _liveTripBaselineM = remainingM;
    } else if (_liveTripBaselineM <= 0 || remainingM > _liveTripBaselineM) {
      _liveTripBaselineM = remainingM;
    }

    if (_totalTripDistanceMeters <= 0 || remainingM > _totalTripDistanceMeters) {
      _totalTripDistanceMeters = remainingM;
    }
    _liveTripBaselineByRide[rideKey] = _liveTripBaselineM;
    _liveTripRemainingM = remainingM;
  }

  String get _liveTripRideKey =>
      widget.rideId ?? RideService.lastCreatedRideId ?? 'seddo_active_ride';

  /// Progression 0.0 → 0.98 de la notification live, basée strictement sur le déplacement réel WebSocket :
  /// Au démarrage de la course, la voiture part toujours du tout début (0.0),
  /// et n'avance qu'au rythme réel de la distance restante reçue par WebSocket.
  double _computeLiveTripProgress() {
    final baseline = _liveTripBaselineM;
    final remaining = _liveTripRemainingM ?? _telemetryRemainingMeters;
    if (remaining == null || baseline <= 0) {
      return 0.0;
    }
    return (1.0 - (remaining / baseline)).clamp(0.0, 0.98);
  }

  /// Progression 0.0 → 0.98 par rapport à la distance totale planifiée du trajet (affichage carte/page).
  double _computeRouteProgress(double? remainingM) {
    if (remainingM == null || _totalTripDistanceMeters <= 0) {
      return 0.0;
    }
    return (1.0 - (remainingM / _totalTripDistanceMeters)).clamp(0.0, 0.98);
  }

  void _syncLiveUpdate({double? progress, int? etaMinutes, String? statusLabel}) {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'seddo_active_ride';

    final isDone = statusLabel != null && statusLabel.contains('terminée');
    // La position de la voiture sur la ligne horizontale suit strictement le WebSocket
    // (distance restante réelle), et non le ratio calculé sur le tracé planifié.
    final effProgress = isDone ? 1.0 : _computeLiveTripProgress();
    final effEta = etaMinutes ?? _remainingEtaMinutes;
    final effLabel = statusLabel ??
        (_driverArrivedAtDestination
            ? 'Arrivé à destination'
            : 'En route vers ${widget.destination.mainText}');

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
          phase: isDone ? RideLiveUpdatePhase.completed : RideLiveUpdatePhase.inProgress,
          etaMinutes: isDone ? 0 : effEta,
          progress: effProgress,
          updatedAtTimestamp: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } catch (_) {}
  }

  /// Méthode appelée lorsque le serveur envoie une mise à jour GPS du chauffeur (via WebSocket driverLocationStream).
  /// Positionne le véhicule exactement là où se trouve le chauffeur en utilisant le cap (heading) exact géré par le backend.
  void updateCarLocation(
    LatLng newPosition, {
    double? heading,
    int? animateMs,
  }) {
    if (_isOffline) {
      // Hors-ligne: conserver strictement la dernière position connue sur la carte
      return;
    }

    _hasReceivedRealGps = true;

    // Cap/heading : connecté directement au cap renvoyé par le backend (déjà aligné dans le sens de la route)
    // Conservé sans remise à zéro si le paquet suivant ne contient pas de cap explicite
    final targetHeading = heading ?? _currentCarHeading;

    // Supprimer toute interpolation 2D linéaire en vol d'oiseau qui dévie le véhicule de la route :
    // Le backend positionne déjà la voiture sur la route et fournit la rotation exacte (heading).
    _smoothCarController?.stop();

    setState(() {
      _currentCarPosition = newPosition;
      _currentCarHeading = targetHeading;
      if (!_hasBackendRemainingPoints) {
        _updateRouteProgressForCar(newPosition);
      }
    });

    final now = DateTime.now();
    if (now.difference(_lastLiveUpdateSync).inMilliseconds > 2000) {
      _lastLiveUpdateSync = now;
      _syncLiveUpdate();
    }

    // Suivi de caméra fluide avec la position reçue
    if (_followCar && _mapController != null) {
      final now = DateTime.now();
      if (now.difference(_lastCameraUpdateTime).inMilliseconds > 1000) {
        _lastCameraUpdateTime = now;
        _isProgrammaticCameraMove = true;
        _mapController?.animateCamera(
          CameraUpdate.newLatLng(newPosition),
        );
      }
    }
  }

  @visibleForTesting
  void applyExternalGpsLocation(LatLng newPosition, {double? heading}) {
    if (!mounted) return;
    final targetHeading = heading ?? _currentCarHeading;
    _smoothCarController?.stop();
    setState(() {
      _currentCarPosition = newPosition;
      _currentCarHeading = targetHeading;
      if (!_hasBackendRemainingPoints) {
        _updateRouteProgressForCar(newPosition);
      }
    });
  }

  void _fitRouteBounds() {
    if (_mapController == null || _effectiveRoute.isEmpty) return;
    try {
      double minLat = _effectiveRoute.first.latitude;
      double maxLat = _effectiveRoute.first.latitude;
      double minLng = _effectiveRoute.first.longitude;
      double maxLng = _effectiveRoute.first.longitude;

      for (final p in _effectiveRoute) {
        if (p.latitude < minLat) minLat = p.latitude;
        if (p.latitude > maxLat) maxLat = p.latitude;
        if (p.longitude < minLng) minLng = p.longitude;
        if (p.longitude > maxLng) maxLng = p.longitude;
      }

      final deltaLat = (maxLat - minLat).abs();
      final deltaLng = (maxLng - minLng).abs();

      if (deltaLat < 0.0005 && deltaLng < 0.0005) {
        _isProgrammaticCameraMove = true;
        _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(_effectiveRoute.first, 15.5),
        );
        return;
      }

      _isProgrammaticCameraMove = true;
      _mapController?.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat - 0.001, minLng - 0.001),
            northeast: LatLng(maxLat + 0.001, maxLng + 0.001),
          ),
          50.0,
        ),
      );
    } catch (_) {
      try {
        _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(_currentCarPosition, 15.0),
        );
      } catch (_) {}
    }
  }

  Future<void> _loadCustomMarkers() async {
    final carColor = VehicleColorHelper.parseColor(_currentDriver.carColor);
    final car = await MapMarkerHelper.get3DCarMarker(color: carColor);
    final pickup = await MapMarkerHelper.getDeparturePinMarker();
    final dest = await MapMarkerHelper.getDestinationPinMarker();
    final stopIcons = <int, BitmapDescriptor>{};
    for (int i = 1; i <= AppConstants.maxRideStops; i++) {
      stopIcons[i] = await MapMarkerHelper.getNumberedStopMarker(i);
    }

    if (mounted) {
      setState(() {
        _carMarkerIcon = car;
        _pickupBadgeIcon = pickup;
        _destBadgeIcon = dest;
        _stopMarkerIcons
          ..clear()
          ..addAll(stopIcons);
      });
    }
  }

  Future<void> _launchPhoneDialer() async {
    final rawPhone = _currentDriver.phoneNumber.isNotEmpty
        ? _currentDriver.phoneNumber
        : '+221770000000';
    final cleanPhone = rawPhone.replaceAll(' ', '');
    final uri = Uri.parse('tel:$cleanPhone');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Impossible d\'ouvrir le numéroteur : $rawPhone'),
          ),
        );
      }
    }
  }

  Future<void> _callDriver() async {
    if (_isOffline) {
      await _launchPhoneDialer();
      return;
    }

    final displayPhone = _currentDriver.phoneNumber.isNotEmpty
        ? _currentDriver.phoneNumber
        : '+221 77 000 00 00';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (modalCtx) => Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(modalCtx).padding.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4.5,
                decoration: BoxDecoration(
                  color: AppColors.slateBorder,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Appeler le conducteur',
              style: GoogleFonts.inter(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.slateDark,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${_currentDriver.name} · $displayPhone',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
                color: AppColors.neutralIconGrey,
              ),
            ),
            const SizedBox(height: 20),

            // Option 1 : Appeler dans l'application (VoIP)
            InkWell(
              onTap: () {
                Navigator.of(modalCtx).pop();
                InAppCallPage.show(
                  context,
                  driver: _currentDriver,
                  rideId: widget.rideId,
                );
              },
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.neutralInputBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.slateBorder,
                    width: 1.2,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(
                        color: AppColors.primary,
                        shape: BoxShape.circle,
                      ),
                      padding: const EdgeInsets.all(12),
                      child: SvgPicture.asset(
                        AppConstants.assetCallIcon,
                        colorFilter: const ColorFilter.mode(
                          AppColors.white,
                          BlendMode.srcIn,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Appeler dans l\'application',
                          maxLines: 1,
                          softWrap: false,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.greenSoftBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Gratuit',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.greenSuccess,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Option 2 : Appeler par téléphone (vrai téléphone)
            InkWell(
              onTap: () {
                Navigator.of(modalCtx).pop();
                _launchPhoneDialer();
              },
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.neutralInputBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.slateBorder,
                    width: 1.2,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(
                        color: AppColors.slateDark,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.phone_iphone_rounded,
                        color: AppColors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Appeler par téléphone',
                          maxLines: 1,
                          softWrap: false,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                          ),
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.neutralPlaceholder,
                      size: 22,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _sendSmsDriver() async {
    final phone = widget.driver.phoneNumber;
    final uri = Uri.parse(
      'sms:${phone.isNotEmpty ? phone : ""}?body=${Uri.encodeComponent("Bonjour, je suis dans votre véhicule.")}',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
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
          driver: widget.driver,
          rideId: widget.rideId,
          leaveRoomOnDispose: false,
        ),
      ),
    );
  }

  Future<void> _shareRide() async {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'current';

    if (_isOffline) {
      final text =
          'Suis mon trajet Seddo en direct vers ${widget.destination.mainText} avec ${widget.driver.name} (${widget.driver.carModel} ${widget.driver.licensePlate})';
      final uri = Uri.parse('sms:?body=${Uri.encodeComponent(text)}');
      if (await canLaunchUrl(uri)) {
        final launched =
            await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (launched && mounted) {
          setState(() => _isRideShared = true);
        }
      }
      return;
    }

    String shareUrl = _sharedRideUrl ?? 'https://suivi.seddo.sn/t/8K02F';
    String? token = _sharedRideToken;

    try {
      final result = await _rideService.shareRide(effectiveRideId);
      if (result != null && result.url.isNotEmpty) {
        shareUrl = result.url;
        token = result.token;
      }
    } catch (_) {}

    if (!mounted) return;
    await _showShareOptionsSheet(shareUrl, token: token);
  }

  Future<void> _showShareOptionsSheet(String shareUrl, {String? token}) async {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'current';
    final shareText =
        'Suis mon trajet Seddo en direct vers ${widget.destination.mainText} avec ${_currentDriver.name} (${_currentDriver.carModel} ${_currentDriver.licensePlate}) : $shareUrl';

    final outcome = await RideShareModal.show(
      context,
      shareUrl: shareUrl,
      shareText: shareText,
      trustedContacts: _trustedContacts,
      alreadySharedPhones: _sharedContactPhones,
      onShareToContactsInBackground: (names, phones) async {
        // Appel backend POST /v1/rides/{id}/share en arrière-plan
        _rideService
            .shareRide(
              effectiveRideId,
              contactName: names.join(', '),
              contactPhone: phones.join(', '),
            )
            .then((res) {
          if (res != null && res.url.isNotEmpty && mounted) {
            setState(() {
              _sharedRideUrl = res.url;
              _sharedRideToken = res.token;
            });
          }
        }).catchError((_) {});
      },
      onPreviewWeb: () {
        if (!mounted) return;
        Navigator.of(context).push(
          SlideRightToLeftRoute(
            page: SharedRideTrackingPage(
              departure: widget.departure,
              destination: widget.destination,
              driver: widget.driver,
              polylinePoints: widget.polylinePoints,
              etaText: widget.rideOption.estimatedArrival,
              shareUrl: shareUrl,
              token: token,
              rideService: _rideService,
            ),
          ),
        );
      },
    );

    if (outcome != null && outcome.shared && mounted) {
      setState(() {
        _isRideShared = true;
        _sharedRideUrl = shareUrl;
        _sharedRideToken = token;
        // Cumuler les nouveaux contacts sans jamais supprimer ceux déjà sélectionnés
        for (final name in outcome.contactNames) {
          final clean = name.trim();
          if (clean.isNotEmpty && !_sharedContactNames.contains(clean)) {
            _sharedContactNames.add(clean);
          }
        }
        for (final phone in outcome.contactPhones) {
          final clean = phone.trim();
          if (clean.isNotEmpty) {
            _sharedContactPhones.add(clean);
          }
        }
      });
    }
  }

  void _openOfflineEmergency() {
    OfflineEmergencySheet.show(
      context,
      destination: widget.destination,
      driver: widget.driver,
      currentPosition: _currentCarPosition,
      currentAddress: widget.departure.fullAddress.isNotEmpty
          ? widget.departure.fullAddress
          : widget.departure.mainText,
      etaText: widget.rideOption.estimatedArrival,
    );
  }

  void _toggleOfflineMode() {
    setState(() {
      _isOffline = !_isOffline;
    });
    if (_isOffline) {
      _smoothCarController?.stop();
    } else {
      _onNetworkRestored();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isOffline
              ? 'ride.offline_mode_active'.tr()
              : 'ride.offline_mode_restored'.tr(),
        ),
        duration: const Duration(seconds: 2),
        backgroundColor:
            _isOffline ? AppColors.offlineDark : AppColors.success,
      ),
    );
  }

  bool _isSosActive = false;

  void _openSosAlertSheet() {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'current';
    RideSosBottomSheet.show(
      context,
      rideId: effectiveRideId,
      currentPosition: _currentCarPosition,
      destination: widget.destination,
      driver: widget.driver,
      onSosTriggered: () {
        if (mounted) {
          setState(() {
            _isSosActive = true;
          });
        }
      },
    );
  }

  void _openSafetyModal() {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId ?? 'current';
    SafetyModalWidget.show(
      context,
      destination: widget.destination,
      driver: widget.driver,
      rideId: effectiveRideId,
      currentPosition: _currentCarPosition,
    );
  }

  void _onTripCompleted() {
    _syncLiveUpdate(progress: 1.0, etaMinutes: 0, statusLabel: 'Course terminée');
    final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
    if (effectiveRideId != null && effectiveRideId.isNotEmpty) {
      RideService.lastCompletedRideId = effectiveRideId;
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString('seddo_last_completed_ride_id', effectiveRideId);
      });
    }
    ActiveRideOfflineStorage.clearActiveRide();
    RideService.clearActiveRideData();
    RealtimeService().clearLastRideStatus();
    Navigator.of(context).pushReplacement(
      SlideRightToLeftRoute(
        page: RideRatingPage(
          departure: widget.departure,
          destination: widget.destination,
          driver: widget.driver,
          rideOption: widget.rideOption,
          arrivalTime: widget.rideOption.estimatedArrival,
          paymentPhone: _paymentPhone ?? widget.paymentPhone ?? '77 ••• 45 12',
          paymentMethod: _paymentMethod ?? widget.paymentMethod,
          rideId: effectiveRideId,
          rideService: _rideService,
        ),
      ),
    );
  }

  Set<Marker> _buildMarkers() {
    final markers = <Marker>{};

    // 1. Pickup departure location pin
    if (_pickupBadgeIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('pickup_marker'),
          position: LatLng(
            widget.departure.latitude,
            widget.departure.longitude,
          ),
          icon: _pickupBadgeIcon!,
          anchor: const Offset(0.5, 1.0),
        ),
      );
    }

    // 1b. Numbered intermediate stop markers (1, 2, 3)
    final stops = _effectiveStops;
    for (int i = 0; i < stops.length; i++) {
      final stop = stops[i];
      final number = i + 1;
      final icon = _stopMarkerIcons[number];
      if (icon != null) {
        markers.add(
          Marker(
            markerId: MarkerId('active_ride_stop_marker_$number'),
            position: LatLng(stop.latitude, stop.longitude),
            icon: icon,
            anchor: const Offset(0.5, 0.5),
            zIndexInt: 12,
            infoWindow: InfoWindow(
              title: 'Arrêt $number',
              snippet: stop.mainText,
            ),
          ),
        );
      }
    }

    // 2. Destination arrival location pin
    if (_destBadgeIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('dest_badge_marker'),
          position: LatLng(
            widget.destination.latitude,
            widget.destination.longitude,
          ),
          icon: _destBadgeIcon!,
          anchor: const Offset(0.5, 1.0),
        ),
      );
    }

    // 3. Driver car marker moving along route from departure to destination
    if (_carMarkerIcon != null) {
      final carPos = _getEffectiveCarMarkerPosition();
      markers.add(
        Marker(
          markerId: const MarkerId('driver_car_marker'),
          position: carPos,
          icon: _carMarkerIcon!,
          anchor: const Offset(0.5, 0.5),
          rotation: _getCarMarkerRotation(),
          flat: true,
        ),
      );
    }

    return markers;
  }

  /// Position effective du véhicule sur la carte :
  /// Lorsque le backend renvoie le tracé routier restant (_hasBackendRemainingPoints),
  /// la tête du tracé (basePts.first) correspond exactement à la projection du véhicule
  /// sur le réseau routier réel. Si le GPS brut est à proximité (< 80m),
  /// le marqueur se cale directement sur cette tête de route, évitant ainsi que la
  /// voiture flotte sur les trottoirs/bâtiments tout en restant parfaitement alignée.
  LatLng _getEffectiveCarMarkerPosition() {
    final basePts = _remainingPoints.length >= 2
        ? _remainingPoints
        : _effectiveRoute;
    if (basePts.length >= 2) {
      if (_hasBackendRemainingPoints) {
        final roadHead = basePts.first;
        if (_haversineMeters(_currentCarPosition, roadHead) < 80.0) {
          return roadHead;
        }
      }
      // Projection orthogonale sur le segment routier le plus proche si dérive GPS < 80m
      LatLng bestPoint = basePts.first;
      double bestDistM = _haversineMeters(_currentCarPosition, bestPoint);
      for (int i = 0; i < basePts.length - 1; i++) {
        final a = basePts[i];
        final b = basePts[i + 1];
        final abLat = b.latitude - a.latitude;
        final abLng = b.longitude - a.longitude;
        final abLenSq = abLat * abLat + abLng * abLng;
        final LatLng candidate;
        if (abLenSq <= 1e-12) {
          candidate = a;
        } else {
          final t = (((_currentCarPosition.latitude - a.latitude) * abLat) +
                  ((_currentCarPosition.longitude - a.longitude) * abLng)) /
              abLenSq;
          final clampedT = t.clamp(0.0, 1.0);
          candidate = LatLng(
            a.latitude + abLat * clampedT,
            a.longitude + abLng * clampedT,
          );
        }
        final d = _haversineMeters(_currentCarPosition, candidate);
        if (d < bestDistM) {
          bestDistM = d;
          bestPoint = candidate;
        }
      }
      if (bestDistM < 80.0) {
        return bestPoint;
      }
    }
    return _currentCarPosition;
  }

  double _getCarMarkerRotation() {
    final basePts = _remainingPoints.length >= 2
        ? _remainingPoints
        : _effectiveRoute;

    if (basePts.length < 2) {
      return _currentCarHeading;
    }

    final carPos = _getEffectiveCarMarkerPosition();

    // Prochain point devant le véhicule sur la polyline
    LatLng nextPoint = basePts[1];
    if (basePts.length > 2 &&
        _haversineMeters(carPos, nextPoint) < 1.5) {
      nextPoint = basePts[2];
    }

    // Le devant de la voiture est STRICTEMENT face à la polyline
    return _calculateBearing(carPos, nextPoint);
  }

  Set<Polyline> _buildPolylines() {
    final basePts = _remainingPoints.length >= 2
        ? _remainingPoints
        : _effectiveRoute;

    if (basePts.length < 2) return {};

    // Le tracé actif suit STRICTEMENT l'itinéraire routier officiel renvoyé par le backend.
    // AUCUN point GPS brut n'est préfixé à vol d'oiseau pour relier artificiellement
    // la voiture décalée, exactement comme dans l'application chauffeur.
    final activePts = basePts;

    final polylines = <Polyline>{};

    // Distance restante avec couleurs dynamiques de trafic (Vert fluide, ambre ralenti, rouge bouchon)
    final activePolylines = RideEtaCalculator.buildTrafficPolylines(
      baseId: 'active_route',
      points: activePts,
      traffic: _traffic.isNotEmpty ? _traffic : widget.rideOption.traffic,
      width: 4,
    );
    polylines.addAll(activePolylines);

    return polylines;
  }



  void _handleBackNavigation() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushAndRemoveUntil(
        SlideRightToLeftRoute(page: const HomePage()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;
    final systemBottom = MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackNavigation();
        }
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

          // 1. Fullscreen Google Map avec pinch-to-zoom et contrôle gestuel fluide (clipped to remove Google logo)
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
              key: const ValueKey('active_ride_map_view'),
              style: MapStyleService.style,
              initialCameraPosition: CameraPosition(
                target: LatLng(
                  (widget.departure.latitude + widget.destination.latitude) / 2,
                  (widget.departure.longitude + widget.destination.longitude) / 2,
                ),
                zoom: 13.8,
              ),
              padding: const EdgeInsets.only(
                top: 70,
                left: 16,
                right: 16,
              ),
              mapType: MapType.normal,
              buildingsEnabled: false,
              onMapCreated: (ctrl) {
                _mapController = ctrl;
                MapStyleService.applyStyle(ctrl);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  Future.delayed(const Duration(milliseconds: 300), () {
                    if (mounted) {
                      _fitRouteBounds();
                    }
                  });
                });
              },
              onCameraMoveStarted: () {
                if (!_isProgrammaticCameraMove && _followCar) {
                  setState(() {
                    _followCar = false;
                  });
                }
                _isProgrammaticCameraMove = false;
              },
              markers: _buildMarkers(),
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
              gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                Factory<OneSequenceGestureRecognizer>(
                  () => EagerGestureRecognizer(),
                ),
              },
            ),
          ),
        ),

          // Bannière hors-ligne : "Connexion perdue, dernière mise à jour il y a X min"
          ActiveRideOfflineBanner(
            isOffline: _isOffline,
            lastUpdateTime: _lastDriverLocationTime,
            onRetry: _onNetworkRestored,
          ),

          // Sur iOS, si la page est racine (lancée depuis SplashPage), permettre le swipe bord gauche vers l'accueil
          if (Platform.isIOS && !Navigator.of(context).canPop())
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 24,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0) > 200) {
                    _handleBackNavigation();
                  }
                },
              ),
            ),

          if (!_isOffline)
            // Floating Top Bar with Siren Button on right
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppConstants.spacingMd,
                  vertical: AppConstants.spacingSm,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Bouton retour (Android uniquement)
                    if (Platform.isAndroid)
                      Container(
                        width: AppConstants.circularButtonSize,
                        height: AppConstants.circularButtonSize,
                        decoration: const BoxDecoration(
                          color: AppColors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.shadowMarker,
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                          ],
                        ),
                        child: IconButton(
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: AppColors.licensePlateBg,
                            size: 20,
                          ),
                          onPressed: _handleBackNavigation,
                        ),
                      )
                    else
                      const SizedBox(width: AppConstants.circularButtonSize),
                    // Bouton rouge flottant d'appel d'urgence / sécurité
                    Container(
                      width: AppConstants.circularButtonSize,
                      height: AppConstants.circularButtonSize,
                      decoration: const BoxDecoration(
                        color: AppColors.sirenRed,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.shadowMarker,
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: IconButton(
                        icon: Icon(
                          _isSosActive
                              ? Icons.crisis_alert_rounded
                              : Icons.notifications_active_rounded,
                          color: AppColors.white,
                          size: 20,
                        ),
                        onPressed: _openSosAlertSheet,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 2.bis Floating Active SOS Alert Banner
          if (_isSosActive)
            Positioned(
              top: MediaQuery.of(context).padding.top + 70,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.sirenRed,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.shadowMarker,
                      blurRadius: 14,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.crisis_alert_rounded,
                      color: AppColors.white,
                      size: 22,
                    ),
                    const SizedBox(width: AppConstants.spacingSm),
                    Expanded(
                      child: Text(
                        'safety.sos_active_banner'.tr(),
                        style: GoogleFonts.inter(
                          color: AppColors.white,
                          fontSize: AppConstants.fontSm,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _isSosActive = false),
                      child: const Icon(
                        Icons.close_rounded,
                        color: AppColors.white,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 3. Floating Camera Mode Toggle Button (Ma position / Destination / Vue Trajet)
          Positioned(
            right: 16,
            bottom: MediaQuery.of(context).size.height * _currentSheetExtent +
                12,
            child: RideMapCameraToggleButton(
              mapControllerGetter: () => _mapController,
              departureLocation: _currentCarPosition,
              destinationLocation: LatLng(
                widget.destination.latitude,
                widget.destination.longitude,
              ),
              polylinePoints: widget.polylinePoints,
              initialMode: RideMapCameraMode.tripOverview,
              onModeChanged: (mode) {
                if (mode == RideMapCameraMode.departure) {
                  setState(() => _followCar = true);
                } else {
                  setState(() => _followCar = false);
                }
              },
            ),
          ),

          // 4. Draggable Bottom Sheet with Driver Information & Communication
          NotificationListener<DraggableScrollableNotification>(
            onNotification: (notification) {
              if ((_currentSheetExtent - notification.extent).abs() > 0.005) {
                setState(() {
                  _currentSheetExtent = notification.extent;
                });
              }
              return false;
            },
            child: DraggableScrollableSheet(
              initialChildSize: _isOffline ? 0.25 : 0.38,
              minChildSize: 0.14,
              maxChildSize: _isOffline ? 0.78 : 0.86,
              snap: true,
              snapSizes: _isOffline
                  ? const [0.14, 0.25, 0.78]
                  : const [0.14, 0.38, 0.86],
              builder: (context, scrollController) {
              return Container(
                decoration: BoxDecoration(
                  color: _isOffline
                      ? AppColors.white
                      : AppColors.grayBgLight,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppConstants.radiusSheet),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.shadowCardBlack,
                      blurRadius: 24,
                      offset: Offset(0, -6),
                    ),
                  ],
                ),
                child: ListView(
                  controller: scrollController,
                  padding: _isOffline
                      ? EdgeInsets.fromLTRB(
                          AppConstants.spacingLg,
                          10,
                          AppConstants.spacingLg,
                          systemBottom + 16,
                        )
                      : EdgeInsets.only(bottom: systemBottom + 20),
                  children: [
                    if (_isOffline) ...[
                      // Drag handle
                      Center(
                        child: Container(
                          width: AppConstants.circularIconContainerSize,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.dragHandle,
                            borderRadius: BorderRadius.circular(
                              AppConstants.radiusXs,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Vue détaillée en mode hors-ligne :
                      Text(
                        'Dernière position il y a 40 s',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${widget.destination.mainText} · arrivée ${widget.rideOption.estimatedArrival}',
                        style: GoogleFonts.inter(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Tuile d'urgence par SMS (sans connexion internet)
                      InkWell(
                        onTap: _openOfflineEmergency,
                        borderRadius: BorderRadius.circular(
                          AppConstants.radiusDefault,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: const BoxDecoration(
                                  color: AppColors.errorLightBg,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: SvgPicture.asset(
                                  AppConstants.assetCautionIcon,
                                  width: 22,
                                  height: 22,
                                  colorFilter: const ColorFilter.mode(
                                    AppColors.errorRed,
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
                                      'ride.sms_emergency'.tr(),
                                      style: GoogleFonts.inter(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'ride.sms_emergency_desc'.tr(),
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        color: AppColors.textSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: AppColors.textSecondary,
                                size: 22,
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 12),
                      const Divider(height: 1, color: AppColors.divider),
                      const SizedBox(height: 14),

                      // Driver Summary Card even when offline
                      ActiveDriverCardWidget(
                        driver: _currentDriver,
                        rideId: widget.rideId,
                        isPaid: false, // Badge "Payé" masqué une fois la course démarrée
                        isOffline: true,
                        vehicleImagePath: AppConstants.assetVectorEcoIcon,
                      ),

                      const SizedBox(height: 10),

                      // Quick Communication Row (GSM phone call and SMS work offline)
                      DriverActionButtonsWidget(
                        onMessagePressed: _openChat,
                        onCallPressed: _callDriver,
                      ),

                      // Toggle network button for simulation & testing (preserved in code for testing / debugging)
                      if (_showNetworkSimulationControls) ...[
                        const SizedBox(height: 14),
                        Center(
                          child: TextButton.icon(
                            onPressed: _toggleOfflineMode,
                            icon: const Icon(
                              Icons.wifi_rounded,
                              size: 16,
                              color: AppColors.primary,
                            ),
                            label: Text(
                              'Simuler le retour de connexion',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ] else ...[
                      // Carte supérieure blanche : poignée, en-tête live, carte chauffeur et 3 boutons d'action
                      Container(
                        decoration: const BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(AppConstants.radiusSheet),
                            bottom: Radius.circular(22),
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(
                          AppConstants.spacingLg,
                          10,
                          AppConstants.spacingLg,
                          16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Drag handle
                            Center(
                              child: Container(
                                width: AppConstants.circularIconContainerSize,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: AppColors.dragHandle,
                                  borderRadius: BorderRadius.circular(
                                    AppConstants.radiusXs,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Header: "En route vers [Destination]" with Yango-style live badge & progress
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _isStopped
                                        ? AppColors.peachContainer
                                        : AppColors.liveStatusBg,
                                    borderRadius: BorderRadius.circular(
                                      AppConstants.radiusPill,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: _isStopped
                                              ? AppColors.orangeMoneyOrange
                                              : (_driverArrivedAtDestination
                                                  ? AppColors.success
                                                  : AppColors.yangoRouteGreen),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        _driverArrivedAtDestination
                                            ? 'ride.arrived'.tr()
                                            : (_isStopped
                                                ? _stopReason
                                                : 'En direct'),
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: _isStopped
                                              ? AppColors.primaryDark
                                              : AppColors.liveStatusText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  widget.rideOption.formattedPrice,
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'En route vers ${widget.destination.mainText}',
                              style: GoogleFonts.inter(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                color: AppColors.textPrimary,
                                letterSpacing: -0.4,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            if (!_driverArrivedAtDestination)
                              Text(
                                'Arrivée prévue ${widget.rideOption.estimatedArrival} · ${_remainingDistanceKm.toStringAsFixed(1)} km restants',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),

                            const SizedBox(height: 14),

                            // Driver Summary Card with initials avatar and 3D vehicle
                            ActiveDriverCardWidget(
                              driver: _currentDriver,
                              rideId: widget.rideId,
                              isPaid: false,
                              isOffline: _isOffline,
                              vehicleImagePath: AppConstants.assetVectorEcoIcon,
                            ),

                            const SizedBox(height: 14),

                            // Rangée défilable d'actions : Appeler (vert), Discussion, Partager, Sécurité
                            _buildActiveActionButtonsRow(),
                          ],
                        ),
                      ),

                      // Carte 1 : Contacts de confiance / Partage de la course
                      // Affichée uniquement après avoir cliqué sur "Partager" et partagé le trajet
                      if (_isRideShared) ...[
                        const SizedBox(height: 8),
                        _buildModalSectionCard(
                          child: InkWell(
                            onTap: () {
                              if (_sharedRideUrl != null) {
                                _showShareOptionsSheet(
                                  _sharedRideUrl!,
                                  token: _sharedRideToken,
                                );
                              } else {
                                _openSafetyModal();
                              }
                            },
                            borderRadius: BorderRadius.circular(20),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  const SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: Center(
                                      child: Icon(
                                        Icons.people_alt_rounded,
                                        color: AppColors.darkMarker,
                                        size: 22,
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
                                          'Contacts de confiance',
                                          style: GoogleFonts.inter(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.neutralCoolGrey,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _sharedContactNames.isNotEmpty
                                              ? 'Partage de la course · ${_sharedContactNames.join(', ')}'
                                              : (_trustedContacts.isNotEmpty
                                                  ? 'Partage de la course · ${_trustedContacts.first.name}'
                                                  : 'Partage de la course'),
                                          style: GoogleFonts.inter(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.darkMarker,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  _buildInlinePillBadge(
                                    label: 'Détails',
                                    onTap: () {
                                      if (_sharedRideUrl != null) {
                                        _showShareOptionsSheet(
                                          _sharedRideUrl!,
                                          token: _sharedRideToken,
                                        );
                                      } else {
                                        _openSafetyModal();
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 8),

                      // Carte 2 : Itinéraire (Prise en charge & Destination)
                      _buildModalSectionCard(
                        child: Column(
                          children: [
                            // Point de départ (même icône point de départ que dans livraison)
                            InkWell(
                              onTap: () => _focusOnLocation(
                                LatLng(
                                  widget.departure.latitude,
                                  widget.departure.longitude,
                                ),
                              ),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: AppColors.primary,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        Icons.hail_rounded,
                                        color: AppColors.white,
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
                                            'Prise en charge à ≈${_formatPickupTime()}',
                                            style: GoogleFonts.inter(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.neutralCoolGrey,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            widget.departure.mainText.isNotEmpty
                                                ? widget.departure.mainText
                                                : widget.departure.fullAddress,
                                            style: GoogleFonts.inter(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.darkMarker,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppColors.neutralIconGrey,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            const Divider(
                              height: 1,
                              thickness: 0.8,
                              indent: 62,
                              endIndent: 16,
                              color: AppColors.slateLightBg,
                            ),

                            // Arrêts intermédiaires (1..3) entre Prise en charge et Destination
                            for (int i = 0; i < _effectiveStops.length; i++) ...[
                              InkWell(
                                key: Key('active_ride_details_stop_$i'),
                                onTap: () => _focusOnLocation(
                                  LatLng(
                                    _effectiveStops[i].latitude,
                                    _effectiveStops[i].longitude,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 36,
                                        height: 36,
                                        child: Center(
                                          child: Container(
                                            width: 28,
                                            height: 28,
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
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Arrêt ${i + 1}',
                                              style: GoogleFonts.inter(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w500,
                                                color: AppColors.neutralCoolGrey,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              _effectiveStops[i]
                                                      .mainText
                                                      .isNotEmpty
                                                  ? _effectiveStops[i].mainText
                                                  : _effectiveStops[i]
                                                      .fullAddress,
                                              style: GoogleFonts.inter(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.darkMarker,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: AppColors.neutralIconGrey,
                                        size: 20,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const Divider(
                                height: 1,
                                thickness: 0.8,
                                indent: 62,
                                endIndent: 16,
                                color: AppColors.slateLightBg,
                              ),
                            ],

                            // Point d'arrivée (même icône flag que dans livraison)
                            InkWell(
                              onTap: () => _focusOnLocation(
                                LatLng(
                                  widget.destination.latitude,
                                  widget.destination.longitude,
                                ),
                              ),
                              borderRadius: const BorderRadius.vertical(
                                bottom: Radius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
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
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Destination',
                                            style: GoogleFonts.inter(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.neutralCoolGrey,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            widget.destination.mainText
                                                    .isNotEmpty
                                                ? widget.destination.mainText
                                                : widget
                                                    .destination.fullAddress,
                                            style: GoogleFonts.inter(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.darkMarker,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppColors.neutralIconGrey,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 8),

                      // Carte 3 : Problème, Paiement, Partage position, Transporteur
                      _buildModalSectionCard(
                        child: Column(
                          children: [
                            // 1. J'ai un problème avec cette course
                            InkWell(
                              onTap: _openRideHelp,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    const SizedBox(
                                      width: 36,
                                      height: 36,
                                      child: Center(
                                        child: Icon(
                                          Icons.headset_mic_outlined,
                                          color: AppColors.darkMarker,
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        'J\'ai un problème avec cette course',
                                        style: GoogleFonts.inter(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.darkMarker,
                                        ),
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppColors.neutralIconGrey,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            const Divider(
                              height: 1,
                              thickness: 0.8,
                              indent: 62,
                              endIndent: 16,
                              color: AppColors.slateLightBg,
                            ),

                            // 2. Moyen de paiement et tarif + bouton Modifier
                            InkWell(
                              onTap: _openPaymentMethodModal,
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
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: Image.asset(
                                            _getPaymentAsset(),
                                            width: 28,
                                            height: 28,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, _, _) =>
                                                const Icon(
                                              Icons.payments_rounded,
                                              color: AppColors.callGreen,
                                              size: 24,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        '${_getPaymentMethodDisplay()}: ${widget.rideOption.price} F',
                                        style: GoogleFonts.inter(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.darkMarker,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    _buildInlinePillBadge(
                                      label: 'Modifier',
                                      onTap: _openPaymentMethodModal,
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            const Divider(
                              height: 1,
                              thickness: 0.8,
                              indent: 62,
                              endIndent: 16,
                              color: AppColors.slateLightBg,
                            ),

                            // 3. Montrer ma position au conducteur (Switch)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  const SizedBox(
                                    width: 36,
                                    height: 36,
                                    child: Center(
                                      child: Icon(
                                        Icons.near_me_outlined,
                                        color: AppColors.darkMarker,
                                        size: 22,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'Montrer ma position au conducteur',
                                      style: GoogleFonts.inter(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.darkMarker,
                                      ),
                                    ),
                                  ),
                                  Switch.adaptive(
                                    value: _shareLocationWithDriver,
                                    activeTrackColor: AppColors.primary,
                                    activeThumbColor: AppColors.white,
                                    onChanged: (val) {
                                      setState(() {
                                        _shareLocationWithDriver = val;
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),

                            const Divider(
                              height: 1,
                              thickness: 0.8,
                              indent: 62,
                              endIndent: 16,
                              color: AppColors.slateLightBg,
                            ),

                            // 4. Transporteur et coordonnées
                            InkWell(
                              onTap: _showCarrierDetailsSheet,
                              borderRadius: const BorderRadius.vertical(
                                bottom: Radius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    const SizedBox(
                                      width: 36,
                                      height: 36,
                                      child: Center(
                                        child: Icon(
                                          Icons.info_outline_rounded,
                                          color: AppColors.darkMarker,
                                          size: 22,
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
                                            'Transporteur et coordonnées',
                                            style: GoogleFonts.inter(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.darkMarker,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'SEDDO · ${_currentDriver.name}',
                                            style: GoogleFonts.inter(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.neutralCoolGrey,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppColors.neutralIconGrey,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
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

  /// Rangée horizontale défilable des boutons d'action : Appeler (vert), Discussion, Partager, Sécurité
  Widget _buildActiveActionButtonsRow() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          // 1. Bouton Appeler (Vert)
          Material(
            color: AppColors.callGreen,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: const ValueKey('active_btn_call'),
              onTap: _callDriver,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.phone_rounded,
                      color: AppColors.white,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Appeler',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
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
          _buildActionPillButton(
            key: const ValueKey('active_btn_discussion'),
            svgAsset: AppConstants.assetChatIcon,
            label: 'Discussion',
            onTap: _openChat,
          ),
          const SizedBox(width: 8),

          // 3. Bouton Partager (Gris clair - même icône que dans DriverApproachingPage)
          _buildActionPillButton(
            key: const ValueKey('active_btn_share'),
            icon: Icons.share_rounded,
            label: 'Partager',
            onTap: _shareRide,
          ),
          const SizedBox(width: 8),

          // 4. Bouton Sécurité (Gris clair, aligné sur DriverApproachingPage)
          _buildActionPillButton(
            key: const ValueKey('active_btn_safety'),
            icon: Icons.shield_outlined,
            label: 'drawer.safety'.tr(),
            onTap: _openSafetyModal,
          ),
        ],
      ),
    );
  }

  Widget _buildActionPillButton({
    Key? key,
    IconData? icon,
    String? svgAsset,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: AppColors.rideCardUnselectedTint,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (svgAsset != null)
                SvgPicture.asset(
                  svgAsset,
                  width: 18,
                  height: 18,
                  colorFilter: const ColorFilter.mode(
                    AppColors.darkMarker,
                    BlendMode.srcIn,
                  ),
                )
              else if (icon != null)
                Icon(
                  icon,
                  color: AppColors.darkMarker,
                  size: 19,
                ),
              const SizedBox(width: 8),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.darkMarker,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModalSectionCard({required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
  }

  Widget _buildInlinePillBadge({
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.rideCardUnselectedTint,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.darkMarker,
            ),
          ),
        ),
      ),
    );
  }

  String _formatPickupTime() {
    final hh = _rideStartedAt.hour.toString().padLeft(2, '0');
    final mm = _rideStartedAt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String _getPaymentMethodDisplay() {
    final m = (_paymentMethod ?? widget.paymentMethod ?? 'CASH').toUpperCase();
    if (m.contains('ORANGE')) return 'Orange Money';
    if (m.contains('WAVE')) return 'Wave';
    return 'Espèces';
  }

  String _getPaymentAsset() {
    final m = (_paymentMethod ?? widget.paymentMethod ?? 'CASH').toUpperCase();
    if (m.contains('WAVE')) return AppConstants.assetWaveLogo;
    if (m.contains('ORANGE')) return AppConstants.assetOrangeMoneyLogo;
    return AppConstants.assetCashLogo;
  }

  void _focusOnLocation(LatLng target) {
    setState(() => _followCar = false);
    _isProgrammaticCameraMove = true;
    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(target, 16.0),
    );
  }

  void _openRideHelp() {
    final effectiveRideId =
        widget.rideId ?? RideService.lastCreatedRideId;
    Navigator.of(context).push(
      SlideRightToLeftRoute(
        page: RideHelpPage(
          rideId: effectiveRideId,
          destination: widget.destination,
          priceText: widget.rideOption.formattedPrice,
          dateText: 'Course en cours',
        ),
      ),
    );
  }

  Future<void> _openPaymentMethodModal() async {
    final selected = await PaymentMethodModal.show(context);
    if (selected != null && selected.isNotEmpty && mounted) {
      setState(() {
        _paymentMethod = selected;
      });
    }
  }

  void _showCarrierDetailsSheet() {
    final ratingValue =
        _currentDriver.rating > 0 ? _currentDriver.rating : 4.9;
    final ratingDisplay =
        (ratingValue * 10 == (ratingValue * 10).roundToDouble())
            ? ratingValue.toStringAsFixed(1)
            : ratingValue.toStringAsFixed(2);
    final plateDisplay =
        _currentDriver.licensePlate.trim().replaceAll('-', ' ');
    final vehicleDisplay = _currentDriver.carColor.trim().isNotEmpty
        ? '${_currentDriver.carModel} · ${_currentDriver.carColor}'
        : _currentDriver.carModel;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(28),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(ctx).padding.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Poignée supérieure
              Center(
                child: Container(
                  width: 40,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: AppColors.slateBorder,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Photo du chauffeur dans un cercle avec pastille de note
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.slateBorder,
                        width: 2,
                      ),
                    ),
                    child: DriverAvatarWidget(
                      photoUrl: _currentDriver.photoUrl,
                      rideId: widget.rideId,
                      name: _currentDriver.name,
                      size: 78,
                    ),
                  ),
                  Positioned(
                    bottom: -8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.slateBorder,
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ratingDisplay,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.slateDark,
                            ),
                          ),
                          const SizedBox(width: 3),
                          const Icon(
                            Icons.star_rounded,
                            size: 13,
                            color: AppColors.slateDark,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Nom complet du chauffeur (intégral, sans troncature)
              Text(
                _currentDriver.name,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.slateDark,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),

              // Sous-titre simple en gris (intégral, sans troncature)
              Text(
                'Transporteur partenaire · SEDDO',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.neutralIconGrey,
                ),
              ),
              const SizedBox(height: 20),

              // Liste simple et épurée (noir, blanc, gris - tous les textes en intégralité)
              Container(
                decoration: BoxDecoration(
                  color: AppColors.neutralInputBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.slateBorder,
                    width: 1,
                  ),
                ),
                child: Column(
                  children: [
                    _buildCarrierDetailTile(
                      icon: Icons.business_rounded,
                      label: 'Partenaire',
                      value: 'SEDDO',
                    ),
                    const Divider(
                      height: 1,
                      indent: 60,
                      endIndent: 16,
                      color: AppColors.slateBorder,
                    ),
                    _buildCarrierDetailTile(
                      icon: Icons.directions_car_rounded,
                      label: 'Véhicule',
                      value: vehicleDisplay,
                    ),
                    const Divider(
                      height: 1,
                      indent: 60,
                      endIndent: 16,
                      color: AppColors.slateBorder,
                    ),
                    _buildCarrierDetailTile(
                      icon: Icons.confirmation_number_outlined,
                      label: 'Immatriculation',
                      value: plateDisplay,
                    ),
                    if (_currentDriver.phoneNumber.isNotEmpty) ...[
                      const Divider(
                        height: 1,
                        indent: 60,
                        endIndent: 16,
                        color: AppColors.slateBorder,
                      ),
                      _buildCarrierDetailTile(
                        icon: Icons.phone_outlined,
                        label: 'Téléphone',
                        value: _currentDriver.phoneNumber,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCarrierDetailTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.surfaceCoolDivider,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: AppColors.slateDark, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppColors.neutralIconGrey,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    color: AppColors.slateDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

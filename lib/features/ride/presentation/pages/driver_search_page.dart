import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/navigation/slide_page_route.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/home/presentation/pages/home_page.dart';
import 'package:seddo/features/ride/data/models/nearby_drivers_response_model.dart';
import 'package:seddo/features/ride/data/models/ride_cancel_result_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/pages/driver_approaching_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_booking_page.dart';
import 'package:seddo/features/ride/presentation/pages/ride_cancelled_page.dart';
import 'package:seddo/features/ride/presentation/widgets/cancel_ride_reason_sheet.dart';
import 'package:seddo/features/ride/presentation/widgets/orange_money_payment_sheet.dart';
import 'package:seddo/features/home/presentation/widgets/map_marker_helper.dart';
import 'package:seddo/features/ride/presentation/widgets/no_driver_found_sheet.dart';
import 'package:seddo/features/ride/presentation/widgets/realtime_status_indicator.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_map_camera_toggle_button.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/services/ride_eta_calculator.dart';
import 'package:seddo/services/map_style_service.dart';
import 'package:seddo/services/realtime_service.dart';
import 'package:app_links/app_links.dart';
import 'package:seddo/services/route_service.dart';

/// Screen displayed while searching for nearby drivers:
/// - Interactive map with pickup marker, silky smooth GPU-rendered radar waves, real nearby cars
/// - Bottom sheet:
///   - "Recherche d'un chauffeur" + animated progress bar
///   - "Paiement reçu · [Price] F" / "Remboursé si aucun chauffeur n'accepte"
///   - "X chauffeurs [Eco/Confort] autour de vous"
///   - "Annuler la course"
class DriverSearchPage extends StatefulWidget {
  final PlaceSearchResult departure;
  final PlaceSearchResult destination;
  final List<PlaceSearchResult> stops;
  final RideOptionModel rideOption;
  final List<LatLng> polylinePoints;
  final List<TrafficSegmentModel> traffic;
  final String? pickupLandmark;
  final bool? autoMatchDriver;
  final String? rideId;
  final RideService? rideService;
  final PaymentMethodType? paymentMethod;
  final String? departureCode;

  const DriverSearchPage({
    super.key,
    required this.departure,
    required this.destination,
    this.stops = const [],
    required this.rideOption,
    this.polylinePoints = const [],
    this.traffic = const [],
    this.pickupLandmark,
    this.autoMatchDriver,
    this.rideId,
    this.rideService,
    this.paymentMethod,
    this.departureCode,
  });

  @override
  State<DriverSearchPage> createState() => _DriverSearchPageState();
}

class _DriverSearchPageState extends State<DriverSearchPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final RideService _rideService;
  late String _departureCode;
  GoogleMapController? _mapController;
  Timer? _autoMatchTimer;
  Timer? _nearbyPollTimer;
  Timer? _rideStatusPollTimer;
  late AnimationController _radarController;
  late AnimationController _sheetAnimationController;
  late CameraPosition _currentCameraPosition;
  final ValueNotifier<Offset?> _departureScreenOffsetNotifier =
      ValueNotifier<Offset?>(null);

  StreamSubscription<RealtimeRideStatusEvent>? _realtimeStatusSub;
  StreamSubscription<RealtimePaymentStatusEvent>? _realtimePaymentSub;
  StreamSubscription<List<NearbyCarModel>>? _realtimeNearbySub;
  StreamSubscription<RealtimeDriverLocationEvent>? _realtimeDriverLocationSub;
  StreamSubscription<void>? _realtimeReconnectSub;
  AppLinks? _appLinks;
  StreamSubscription<Uri>? _appLinksSub;

  BitmapDescriptor? _destPinIcon;
  BitmapDescriptor? _pickupPinIcon;
  BitmapDescriptor? _carMarkerIcon;

  List<NearbyCarModel> _nearbyCars = [];
  int? _nearbyDriversCount;
  late List<LatLng> _polylinePoints = List<LatLng>.from(widget.polylinePoints);
  late List<TrafficSegmentModel> _traffic;
  String? _paymentMessage;
  String _paymentStatus = 'PENDING';
  String _currentRideStatus = 'PAYMENT_PENDING';
  bool _isTransitioningToApproaching = false;
  bool _hasHandledNoDriver = false;

  bool get _isPaymentConfirmed {
    if (widget.paymentMethod == PaymentMethodType.cash) return true;
    final p = _paymentStatus.toUpperCase();
    final r = _currentRideStatus.toUpperCase();
    return p == 'SUCCESS' ||
        p == 'PAID' ||
        p == 'COMPLETED' ||
        r == 'SEARCHING' ||
        r == 'ACCEPTED' ||
        r == 'DRIVER_ACCEPTED' ||
        r == 'DRIVER_ASSIGNED' ||
        r == 'ASSIGNED' ||
        r == 'CONFIRMED' ||
        r == 'APPROACHING' ||
        r == 'EN_ROUTE' ||
        r == 'DRIVER_ARRIVED' ||
        r == 'IN_PROGRESS';
  }

  final GlobalKey _bottomSheetKey = GlobalKey();
  double _bottomSheetHeight = 410.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _rideService = widget.rideService ?? RideService();
    _departureCode = widget.departureCode ??
        DriverModel.extractDepartureCode(
          RideService.lastCreatedRideData ?? {},
        );

    _traffic = widget.traffic.isNotEmpty
        ? List<TrafficSegmentModel>.from(widget.traffic)
        : List<TrafficSegmentModel>.from(widget.rideOption.traffic);

    final rawPlannedTraffic = (RideService.lastCreatedRideData?['plannedTraffic'] ??
        RideService.lastCreatedRideData?['traffic']) as List<dynamic>?;
    if (rawPlannedTraffic != null && rawPlannedTraffic.isNotEmpty) {
      final parsed = rawPlannedTraffic
          .whereType<Map<String, dynamic>>()
          .map((item) => TrafficSegmentModel.fromJson(item))
          .toList();
      if (parsed.isNotEmpty) {
        _traffic = parsed;
      }
    }

    final initialPayment =
        RideService.lastCreatedRideData?['payment'] as Map<String, dynamic>?;
    _paymentMessage = initialPayment?['message'] as String?;
    final initialPStatus = initialPayment?['status'] as String?;
    final initialRideData = RideService.lastCreatedRideData;
    final initialRideStatus =
        (initialRideData?['status'] as String? ?? '').toUpperCase();
    if (initialRideStatus.isNotEmpty) {
      _currentRideStatus = initialRideStatus;
    }

    final hasDriver = initialRideData?['driver'] != null;
    final isAccepted = initialRideStatus == 'ACCEPTED' ||
        initialRideStatus == 'DRIVER_ACCEPTED' ||
        initialRideStatus == 'DRIVER_ASSIGNED' ||
        initialRideStatus == 'ASSIGNED' ||
        initialRideStatus == 'CONFIRMED' ||
        initialRideStatus == 'APPROACHING' ||
        initialRideStatus == 'EN_ROUTE' ||
        initialRideStatus == 'DRIVER_ARRIVED' ||
        initialRideStatus == 'IN_PROGRESS';

    if (initialPStatus != null && initialPStatus.isNotEmpty) {
      _paymentStatus = initialPStatus.toUpperCase();
    } else if (widget.paymentMethod == PaymentMethodType.cash ||
        initialRideStatus == 'SEARCHING' ||
        isAccepted) {
      _paymentStatus = 'SUCCESS';
    }

    if ((hasDriver || isAccepted) && initialRideData != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isTransitioningToApproaching) {
          final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
          final driver = DriverModel.fromRideJson(
            initialRideData,
            defaultRideType: widget.rideOption.type,
          );
          final code = DriverModel.extractDepartureCode(initialRideData);
          onDriverFound(driver, code, effectiveRideId);
        }
      });
    }

    _currentCameraPosition = CameraPosition(
      target: LatLng(
        widget.departure.latitude,
        widget.departure.longitude,
      ),
      zoom: 17.2,
    );

    // Contrôleur pour le modal rétractable (1.0 = étendu, 0.0 = réduit)
    _sheetAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );
    _sheetAnimationController.addListener(() {
      _updateDepartureScreenOffset(_currentCameraPosition);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureBottomSheet();
    });

    final bool isTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');

    if (!isTest &&
        widget.paymentMethod == PaymentMethodType.cash &&
        _paymentMessage != null &&
        _paymentMessage!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.payments_outlined,
                      color: AppColors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _paymentMessage!,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.white,
                      ),
                    ),
                  ),
                ],
              ),
              backgroundColor: AppColors.greenSuccess,
              duration: const Duration(seconds: 4),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusMd),
              ),
            ),
          );
        }
      });
    }

    // Écoute des liens profonds (retour de paiement Wave / return URL)
    try {
      _appLinks = AppLinks();
      _appLinksSub = _appLinks?.uriLinkStream.listen((uri) {
        debugPrint('[DriverSearchPage] 🔗 Deep link reçu: $uri');
        final uriStr = uri.toString().toLowerCase();
        if (uriStr.contains('payment') ||
            uriStr.contains('return') ||
            uriStr.contains('seddo')) {
          _onPaymentConfirmed();
          final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
          if (effectiveRideId != null && effectiveRideId.isNotEmpty) {
            _checkRideStatus(effectiveRideId);
          }
        }
      });
    } catch (e) {
      debugPrint('[DriverSearchPage] ⚠️ Erreur init AppLinks: $e');
    }

    // Radar pulsatile actif immédiatement dès l'arrivée sur l'écran de recherche
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (!isTest) {
      _radarController.repeat();
    }

    _loadCustomMarkers();
    _loadNearbyDrivers();
    if (_polylinePoints.isEmpty) {
      _loadFallbackPolyline();
    }

    // La recherche / matching démarre dès la commande
    final bool shouldAutoMatch = widget.autoMatchDriver ?? isTest;
    if (shouldAutoMatch) {
      _autoMatchTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) {
          onDriverFound();
        }
      });
    }

    // Connexion WebSocket immédiate et requête proactive des chauffeurs à proximité
    RealtimeService().connect();
    RealtimeService().requestNearbyDrivers(
      lat: widget.departure.latitude,
      lng: widget.departure.longitude,
    );

    // Écoute temps réel des chauffeurs proches via WebSocket (nearby.drivers / drivers:nearby)
    _realtimeNearbySub = RealtimeService().nearbyDriversStream.listen((cars) {
      if (mounted && cars.isNotEmpty) {
        setState(() {
          final map = <String, NearbyCarModel>{
            for (var c in _nearbyCars)
              (c.id.isNotEmpty ? c.id : '${c.lat}_${c.lng}'): c
          };
          for (var c in cars) {
            final key = c.id.isNotEmpty ? c.id : '${c.lat}_${c.lng}';
            map[key] = c;
          }
          _nearbyCars = map.values.toList();
          _nearbyDriversCount = _nearbyCars.length;
        });
      }
    });

    // Écoute temps réel des déplacements GPS individuels des chauffeurs (driver.location)
    _realtimeDriverLocationSub =
        RealtimeService().driverLocationStream.listen((event) {
      if (!mounted) return;
      if (event.location.latitude == 0.0 && event.location.longitude == 0.0) {
        return;
      }

      setState(() {
        final driverKey = event.driverId != null && event.driverId!.isNotEmpty
            ? event.driverId!
            : 'driver_${event.location.latitude}_${event.location.longitude}';

        final updatedCar = NearbyCarModel(
          id: driverKey,
          lat: event.location.latitude,
          lng: event.location.longitude,
          heading: event.heading ?? 0.0,
        );

        final index = _nearbyCars.indexWhere((c) => c.id == driverKey);
        if (index >= 0) {
          _nearbyCars[index] = updatedCar;
        } else {
          _nearbyCars.add(updatedCar);
        }
        _nearbyDriversCount = _nearbyCars.length;
      });
    });

    // Poll passif / rafraîchissement des chauffeurs à proximité (toutes les 15s)
    _nearbyPollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) {
        if (!RealtimeService().isConnected) {
          _loadNearbyDrivers();
        } else {
          RealtimeService().requestNearbyDrivers(
            lat: widget.departure.latitude,
            lng: widget.departure.longitude,
          );
        }
      },
    );

    // Initialisation et écoute temps réel de l'acceptation de la course par WebSocket
    final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId ?? '';
    if (!RealtimeService().isConnected) {
      RealtimeService().connect();
    }
    if (effectiveRideId.isNotEmpty) {
      RealtimeService().joinRide(effectiveRideId);
    }

    // Vérifier et appliquer immédiatement le dernier statut en mémoire WebSocket sans attendre
    final cachedEvent = RealtimeService().lastRideStatusEvent;
    if (cachedEvent != null) {
      final matchesCached = effectiveRideId.isEmpty ||
          cachedEvent.rideId.isEmpty ||
          cachedEvent.rideId == effectiveRideId ||
          cachedEvent.rideId.endsWith(effectiveRideId) ||
          effectiveRideId.endsWith(cachedEvent.rideId);
      if (matchesCached) {
        final s = cachedEvent.status.toUpperCase();
        final isAcceptedCached = s == 'ACCEPTED' ||
            s == 'DRIVER_ACCEPTED' ||
            s == 'DRIVER_ASSIGNED' ||
            s == 'ASSIGNED' ||
            s == 'CONFIRMED' ||
            s == 'APPROACHING' ||
            s == 'EN_ROUTE' ||
            s == 'DRIVER_ARRIVED' ||
            s == 'IN_PROGRESS' ||
            s.contains('ACCEPT') ||
            s.contains('ASSIGN') ||
            cachedEvent.driver != null;
        if (isAcceptedCached) {
          _onPaymentConfirmed();
          final driver = cachedEvent.driver ??
              DriverModel.fromRideJson(
                cachedEvent.raw,
                defaultRideType: widget.rideOption.type,
              );
          final code = cachedEvent.departureCode ??
              DriverModel.extractDepartureCode(cachedEvent.raw, fallback: _departureCode);
          final targetRideId = cachedEvent.rideId.isNotEmpty ? cachedEvent.rideId : effectiveRideId;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_isTransitioningToApproaching) {
              onDriverFound(driver, code, targetRideId);
            }
          });
        }
      }
    }

    // Filet de sécurité espacé : polling toutes les 8s (au lieu de 3s) uniquement si le WebSocket n'a pas encore notifié
    if (effectiveRideId.isNotEmpty) {
      _rideStatusPollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
        if (mounted &&
            !_isTransitioningToApproaching &&
            !_hasHandledNoDriver) {
          final curId = widget.rideId ?? RideService.lastCreatedRideId ?? effectiveRideId;
          if (curId.isNotEmpty) {
            _checkRideStatus(curId);
          }
        }
      });
    }

    _realtimeStatusSub = RealtimeService().rideStatusStream.listen((event) {
      if (!mounted ||
          _isTransitioningToApproaching ||
          _hasHandledNoDriver) {
        return;
      }
      final curId = widget.rideId ?? RideService.lastCreatedRideId ?? effectiveRideId;
      final matchesRide = curId.isEmpty ||
          event.rideId.isEmpty ||
          event.rideId == curId ||
          event.rideId.endsWith(curId) ||
          curId.endsWith(event.rideId);
      if (matchesRide) {
        final s = event.status.toUpperCase();
        if (s == 'SEARCHING') {
          // Confirmation du paiement reçue du backend : début de la recherche
          _onPaymentConfirmed();
        } else if (s == 'ACCEPTED' ||
            s == 'DRIVER_ACCEPTED' ||
            s == 'DRIVER_ASSIGNED' ||
            s == 'ASSIGNED' ||
            s == 'CONFIRMED' ||
            s == 'APPROACHING' ||
            s == 'EN_ROUTE' ||
            s == 'DRIVER_ARRIVED' ||
            s == 'IN_PROGRESS' ||
            s.contains('ACCEPT') ||
            s.contains('ASSIGN') ||
            event.driver != null) {
          _onPaymentConfirmed();
          final driver = event.driver ??
              DriverModel.fromRideJson(
                event.raw,
                defaultRideType: widget.rideOption.type,
              );
          final code = event.departureCode ??
              DriverModel.extractDepartureCode(event.raw, fallback: _departureCode);
          final targetRideId = event.rideId.isNotEmpty ? event.rideId : curId;
          onDriverFound(driver, code, targetRideId);
        } else if (s.contains('CANCEL') ||
            s == 'NO_DRIVER' ||
            s.contains('REJECT')) {
          onNoDriverAvailable();
        }
      }
    });

    // Écoute des événements de statut de paiement via WebSocket
    _realtimePaymentSub = RealtimeService().paymentStatusStream.listen((event) {
      if (!mounted) return;
      final curId = widget.rideId ?? RideService.lastCreatedRideId ?? effectiveRideId;
      if (curId.isEmpty || event.rideId == null || event.rideId!.isEmpty || event.rideId == curId) {
        final pStatus = event.status.toUpperCase();
        if (pStatus == 'SUCCESS' || pStatus == 'PAID' || pStatus == 'COMPLETED') {
          _onPaymentConfirmed();
        } else if (pStatus.isNotEmpty) {
          setState(() {
            _paymentStatus = pStatus;
          });
        }
      }
    });

    // Resynchronisation REST et WebSocket dès la reconnexion
    _realtimeReconnectSub = RealtimeService().onReconnect.listen((_) {
      if (mounted) {
        if (effectiveRideId != null && effectiveRideId.isNotEmpty) {
          _checkRideStatus(effectiveRideId);
          RealtimeService().joinRide(effectiveRideId);
        }
        _loadNearbyDrivers();
        RealtimeService().requestNearbyDrivers(
          lat: widget.departure.latitude,
          lng: widget.departure.longitude,
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed &&
        !_isTransitioningToApproaching &&
        !_hasHandledNoDriver) {
      // Au retour d'une application externe (Wave / navigateur), interroger l'API pour vérifier si le paiement a réellement abouti
      final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
      if (effectiveRideId != null && effectiveRideId.isNotEmpty) {
        if (!RealtimeService().isConnected) {
          RealtimeService().connect();
          RealtimeService().joinRide(effectiveRideId);
        }
        _checkRideStatus(effectiveRideId);
      }
    }
  }

  void _onPaymentConfirmed() {
    if (!mounted) return;
    final wasConfirmed = _isPaymentConfirmed;
    setState(() {
      _paymentStatus = 'SUCCESS';
      _currentRideStatus = 'SEARCHING';
    });

    if (!wasConfirmed) {
      final bool isTest =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!isTest && !_radarController.isAnimating) {
        _radarController.repeat();
      }

      final bool shouldAutoMatch = widget.autoMatchDriver ?? isTest;
      if (shouldAutoMatch &&
          (_autoMatchTimer == null || !_autoMatchTimer!.isActive)) {
        _autoMatchTimer = Timer(const Duration(seconds: 5), () {
          if (mounted) {
            onDriverFound();
          }
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _appLinksSub?.cancel();
    _realtimeStatusSub?.cancel();
    _realtimePaymentSub?.cancel();
    _realtimeNearbySub?.cancel();
    _realtimeDriverLocationSub?.cancel();
    _realtimeReconnectSub?.cancel();
    final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
    if (!_isTransitioningToApproaching &&
        effectiveRideId != null &&
        effectiveRideId.isNotEmpty) {
      RealtimeService().leaveRide(effectiveRideId);
    }
    _autoMatchTimer?.cancel();
    _nearbyPollTimer?.cancel();
    _rideStatusPollTimer?.cancel();
    _departureScreenOffsetNotifier.dispose();
    _sheetAnimationController.dispose();
    _radarController.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  void _measureBottomSheet() {
    final renderBox =
        _bottomSheetKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize && mounted) {
      final h = renderBox.size.height;
      if ((_bottomSheetHeight - h).abs() > 3) {
        setState(() {
          _bottomSheetHeight = h;
        });
        _updateDepartureScreenOffset(_currentCameraPosition);
      }
    }
  }

  /// Vérifie le statut de la course via GET /v1/rides/{id}
  Future<void> _checkRideStatus(String rideId) async {
    if (_hasHandledNoDriver || _isTransitioningToApproaching) return;
    try {
      final data = await _rideService.getRideDetails(rideId);
      if (data != null && mounted) {
        final rideObj = data['ride'] is Map<String, dynamic>
            ? data['ride'] as Map<String, dynamic>
            : data;
        final status = (rideObj['status'] as String? ?? data['status'] as String? ?? '').toUpperCase();
        final payment = (rideObj['payment'] is Map<String, dynamic>
                ? rideObj['payment']
                : data['payment']) as Map<String, dynamic>?;
        final pStatus = (payment?['status'] as String? ??
                rideObj['paymentStatus'] as String? ??
                data['paymentStatus'] as String? ??
                '')
            .toUpperCase();
        final isPaidFlag = rideObj['isPaid'] == true ||
            data['isPaid'] == true ||
            payment?['paid'] == true ||
            payment?['isPaid'] == true;

        if (status == 'ACCEPTED' ||
            status == 'DRIVER_ACCEPTED' ||
            status == 'DRIVER_ASSIGNED' ||
            status == 'ASSIGNED' ||
            status == 'CONFIRMED' ||
            status == 'APPROACHING' ||
            status == 'EN_ROUTE' ||
            status == 'DRIVER_ARRIVED' ||
            status == 'IN_PROGRESS' ||
            data['driver'] != null ||
            rideObj['driver'] != null) {
          _onPaymentConfirmed();
          final driver = DriverModel.fromRideJson(
            data,
            defaultRideType: widget.rideOption.type,
          );
          final code = DriverModel.extractDepartureCode(data, fallback: _departureCode);
          _departureCode = code;
          List<LatLng>? updatedTripPolyline;
          final plannedPolyStr = rideObj['plannedPolyline'] as String?;
          if (plannedPolyStr != null && plannedPolyStr.isNotEmpty) {
            final decoded = RouteService.decodePolyline(plannedPolyStr);
            if (decoded.length >= 2) {
              updatedTripPolyline = decoded;
              if (mounted) {
                setState(() {
                  _polylinePoints = decoded;
                });
              }
            }
          }

          final rawPlannedTraffic =
              (rideObj['plannedTraffic'] ?? rideObj['traffic']) as List<dynamic>?;
          if (rawPlannedTraffic != null && rawPlannedTraffic.isNotEmpty && mounted) {
            final parsed = rawPlannedTraffic
                .whereType<Map<String, dynamic>>()
                .map((item) => TrafficSegmentModel.fromJson(item))
                .toList();
            if (parsed.isNotEmpty) {
              setState(() {
                _traffic = parsed;
              });
            }
          }

          onDriverFound(
            driver,
            code,
            rideId,
            updatedTripPolyline,
          );
        } else if (status == 'SEARCHING' ||
            status == 'PAID' ||
            pStatus == 'SUCCESS' ||
            pStatus == 'PAID' ||
            pStatus == 'COMPLETED' ||
            pStatus == 'SUCCEEDED' ||
            isPaidFlag) {
          _onPaymentConfirmed();
        } else if (status == 'PAYMENT_PENDING' || status == 'PENDING') {
          if (mounted) {
            setState(() {
              _paymentStatus = 'PENDING';
              _currentRideStatus = status;
            });
          }
        } else if (status.startsWith('CANCELLED') || status == 'NO_DRIVER') {
          if (!_hasHandledNoDriver) {
            onNoDriverAvailable();
          }
          return;
        }

        if (payment != null) {
          if (pStatus.isNotEmpty && mounted) {
            if (pStatus == 'SUCCESS' ||
                pStatus == 'PAID' ||
                pStatus == 'COMPLETED' ||
                pStatus == 'SUCCEEDED') {
              _onPaymentConfirmed();
            } else {
              setState(() {
                _paymentStatus = pStatus;
              });
            }
          }
          final pMessage = payment['message'] as String?;
          if (pMessage != null && pMessage.isNotEmpty && mounted) {
            setState(() {
              _paymentMessage = pMessage;
            });
          }
        }
      }
    } catch (e) {
      debugPrint('[DriverSearchPage] ⚠️ Erreur polling statut course: $e');
    }
  }

  /// Charge le polyline décodé suivant les vraies routes si non fourni
  Future<void> _loadFallbackPolyline() async {
    try {
      final route = await RouteService().getRoute(
        origin: LatLng(widget.departure.latitude, widget.departure.longitude),
        destination: LatLng(widget.destination.latitude, widget.destination.longitude),
      );
      if (mounted && route.polylinePoints.isNotEmpty) {
        setState(() {
          _polylinePoints = route.polylinePoints;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadCustomMarkers() async {
    final pickup = await MapMarkerHelper.getDeparturePinMarker();
    final dest = await MapMarkerHelper.getDestinationPinMarker();
    final car = await MapMarkerHelper.get3DCarMarker();

    if (mounted) {
      setState(() {
        _destPinIcon = dest;
        _pickupPinIcon = pickup;
        _carMarkerIcon = car;
      });
    }
  }

  /// Récupère les vraies voitures disponibles autour du point de départ via GET /v1/drivers/nearby
  Future<void> _loadNearbyDrivers() async {
    try {
      if (_carMarkerIcon == null) {
        final icon = await MapMarkerHelper.get3DCarMarker();
        if (mounted) {
          _carMarkerIcon = icon;
        }
      }
      final result = await _rideService.getNearbyDrivers(
        lat: widget.departure.latitude,
        lng: widget.departure.longitude,
      );

      if (result != null && mounted) {
        final isEco = widget.rideOption.type == RideType.eco;
        final categoryCars = isEco ? result.ecoCars : result.confortCars;
        final categoryCount = isEco ? result.ecoCount : result.confortCount;

        setState(() {
          // Afficher toutes les voitures autour du point de départ (toutes catégories confondues)
          // pour que le client voie l'ensemble des véhicules réels qui l'entourent sur la carte
          final carsToShow =
              result.allCars.isNotEmpty ? result.allCars : categoryCars;
          if (carsToShow.isNotEmpty) {
            final map = <String, NearbyCarModel>{
              for (var c in _nearbyCars)
                (c.id.isNotEmpty ? c.id : '${c.lat}_${c.lng}'): c
            };
            for (var c in carsToShow) {
              final key = c.id.isNotEmpty ? c.id : '${c.lat}_${c.lng}';
              map[key] = c;
            }
            _nearbyCars = map.values.toList();
          }
          _nearbyDriversCount = result.allCars.isNotEmpty
              ? result.allCars.length
              : (categoryCount > 0 ? categoryCount : _nearbyCars.length);
        });
      }
    } catch (_) {}
  }

  void onDriverFound([
    DriverModel? matchedDriver,
    String? code,
    String? rideId,
    List<LatLng>? tripPolyline,
  ]) {
    _autoMatchTimer?.cancel();
    DriverModel driver = matchedDriver ??
        DriverModel.mockDakarDriver(
          rideType: widget.rideOption.type,
          location: LatLng(
            widget.departure.latitude + 0.0035,
            widget.departure.longitude + 0.0030,
          ),
        );

    // Extraction proactive et immédiate des infos du chauffeur (couleur véhicule et photoUrl) depuis les caches
    final cachedRaw = RealtimeService().lastRideStatusEvent?.raw ??
        RideService.lastCreatedRideData;
    if (cachedRaw != null && cachedRaw.isNotEmpty) {
      final parsed = DriverModel.fromRideJson(
        cachedRaw,
        defaultRideType: widget.rideOption.type,
        fallbackPhotoUrl: driver.photoUrl,
      );
      driver = driver.copyWith(
        photoUrl: parsed.photoUrl ?? driver.photoUrl,
        carColor: parsed.carColor.isNotEmpty && !parsed.carColor.toLowerCase().contains('gris')
            ? parsed.carColor
            : driver.carColor,
        carModel: parsed.carModel.isNotEmpty ? parsed.carModel : driver.carModel,
      );
    }

    final effectiveRideId =
        rideId ?? widget.rideId ?? RideService.lastCreatedRideId;

    _isTransitioningToApproaching = true;

    Navigator.of(context).pushReplacement(
      SlideRightToLeftRoute(
        page: DriverApproachingPage(
          departure: widget.departure,
          destination: widget.destination,
          stops: widget.stops,
          rideOption: widget.rideOption,
          driver: driver,
          polylinePoints: tripPolyline ?? widget.polylinePoints,
          departureCode: (code != null && code.isNotEmpty)
              ? code
              : (_departureCode.isNotEmpty ? _departureCode : '4821'),
          rideId: effectiveRideId,
          rideService: widget.rideService,
          autoStartSimulation: false,
        ),
      ),
    );
  }

  Future<void> _onCancelRide() async {
    final selectedReason = await CancelRideReasonSheet.show(
      context,
      isDriverAssigned: false,
    );

    if (selectedReason == null || !mounted) return;

    _autoMatchTimer?.cancel();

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

  /// Prêt pour l'API : appelé lorsque le backend signale qu'aucun chauffeur n'est disponible
  @visibleForTesting
  Future<void> onNoDriverAvailable() async {
    if (_hasHandledNoDriver || !mounted) return;
    _hasHandledNoDriver = true;

    _autoMatchTimer?.cancel();
    _rideStatusPollTimer?.cancel();
    _nearbyPollTimer?.cancel();
    _realtimeStatusSub?.cancel();
    _realtimePaymentSub?.cancel();
    _realtimeNearbySub?.cancel();
    _realtimeDriverLocationSub?.cancel();
    _realtimeReconnectSub?.cancel();
    _radarController.stop();

    final effectiveRideId = widget.rideId ?? RideService.lastCreatedRideId;
    if (effectiveRideId != null && effectiveRideId.isNotEmpty) {
      RealtimeService().leaveRide(effectiveRideId);
    }

    final action = await NoDriverFoundSheet.show(
      context,
      departure: widget.departure,
      destination: widget.destination,
      rideOption: widget.rideOption,
      paymentMethod: widget.paymentMethod,
    );

    if (!mounted) return;

    if (action == NoDriverFoundAction.retry) {
      Navigator.of(context).pushAndRemoveUntil(
        SlideRightToLeftRoute(
          page: RideBookingPage(
            departure: widget.departure,
            destination: widget.destination,
          ),
          settings: const RouteSettings(name: 'RideBookingPage'),
        ),
        (route) => route.isFirst,
      );
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  static Offset _getDepartureScreenPosition({
    required LatLng departure,
    required CameraPosition cameraPosition,
    required Size screenSize,
    required double bottomPadding,
  }) {
    final double centerX = screenSize.width / 2.0;
    final double centerY = (screenSize.height - bottomPadding) / 2.0;
    final double scale = 256.0 * math.pow(2.0, cameraPosition.zoom);

    double xWorld(double lng) => (lng + 180.0) / 360.0 * scale;

    double yWorld(double lat) {
      final double sinLat =
          math.sin(lat * math.pi / 180.0).clamp(-0.9999, 0.9999);
      return (0.5 -
              math.log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * math.pi)) *
          scale;
    }

    final double dx = xWorld(departure.longitude) -
        xWorld(cameraPosition.target.longitude);
    final double dy =
        yWorld(departure.latitude) - yWorld(cameraPosition.target.latitude);

    if (cameraPosition.bearing != 0.0) {
      final double rad = -cameraPosition.bearing * math.pi / 180.0;
      final double cosB = math.cos(rad);
      final double sinB = math.sin(rad);
      final double rotX = dx * cosB - dy * sinB;
      final double rotY = dx * sinB + dy * cosB;
      return Offset(centerX + rotX, centerY + rotY);
    }

    return Offset(centerX + dx, centerY + dy);
  }

  void _updateDepartureScreenOffset(CameraPosition position) {
    if (!mounted) return;
    _currentCameraPosition = position;
    final size = MediaQuery.sizeOf(context);
    final systemBottom = MediaQuery.of(context).padding.bottom;
    final collapsedH = 112.0 + systemBottom;
    final currentBottomPadding = collapsedH +
        (_bottomSheetHeight - collapsedH) * _sheetAnimationController.value;
    final offset = _getDepartureScreenPosition(
      departure: LatLng(widget.departure.latitude, widget.departure.longitude),
      cameraPosition: position,
      screenSize: size,
      bottomPadding: currentBottomPadding,
    );
    _departureScreenOffsetNotifier.value = offset;
  }

  Future<void> _syncDepartureScreenOffsetFromController() async {
    if (_mapController == null || !mounted) return;
    try {
      final screenCoord = await _mapController!.getScreenCoordinate(
        LatLng(widget.departure.latitude, widget.departure.longitude),
      );
      if (!mounted) return;
      final pixelRatio = MediaQuery.devicePixelRatioOf(context);
      _departureScreenOffsetNotifier.value = Offset(
        screenCoord.x / pixelRatio,
        screenCoord.y / pixelRatio,
      );
    } catch (_) {}
  }

  Set<Marker> _buildMarkers() {
    final markers = <Marker>{};

    // 1. Pickup departure location pin
    if (_pickupPinIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('pickup_center'),
          position: LatLng(
            widget.departure.latitude,
            widget.departure.longitude,
          ),
          icon: _pickupPinIcon!,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: 10,
        ),
      );
    } else {
      markers.add(
        Marker(
          markerId: const MarkerId('pickup_center'),
          position: LatLng(
            widget.departure.latitude,
            widget.departure.longitude,
          ),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
          zIndexInt: 10,
        ),
      );
    }

    // 2. Destination arrival location pin
    if (_destPinIcon != null) {
      markers.add(
        Marker(
          markerId: const MarkerId('dest_square'),
          position: LatLng(
            widget.destination.latitude,
            widget.destination.longitude,
          ),
          icon: _destPinIcon!,
          anchor: const Offset(0.5, 1.0),
          zIndexInt: 10,
        ),
      );
    }

    // 3. Real nearby cars from GET /v1/drivers/nearby and WebSocket (waiting for driver acceptance)
    if (_nearbyCars.isNotEmpty) {
      final separatedCars = NearbyCarModel.separateOverlappingCars(_nearbyCars);
      final carIcon = _carMarkerIcon ??
          BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange);
      for (int i = 0; i < separatedCars.length; i++) {
        final car = separatedCars[i];
        if (car.lat == 0.0 && car.lng == 0.0) continue;
        final markerId = car.id.isNotEmpty && car.id != 'unknown'
            ? 'nearby_car_${car.id}'
            : 'nearby_car_${car.lat}_${car.lng}_$i';
        markers.add(
          Marker(
            markerId: MarkerId(markerId),
            position: LatLng(car.lat, car.lng),
            icon: carIcon,
            rotation: car.heading,
            anchor: const Offset(0.5, 0.5),
            flat: true,
            zIndexInt: 5,
          ),
        );
      }
    }

    return markers;
  }

  Set<Polyline> _buildPolylines() {
    final effectivePoints = _polylinePoints.isNotEmpty
        ? _polylinePoints
        : widget.polylinePoints;
    if (effectivePoints.isEmpty) return {};

    final effectiveTraffic = _traffic.isNotEmpty
        ? _traffic
        : (widget.traffic.isNotEmpty ? widget.traffic : widget.rideOption.traffic);

    return RideEtaCalculator.buildTrafficPolylines(
      baseId: 'route_polyline',
      points: effectivePoints,
      traffic: effectiveTraffic,
      width: 5,
    );
  }

  double get _collapsedSheetHeight {
    final systemBottom = MediaQuery.of(context).padding.bottom;
    return 112.0 + systemBottom;
  }

  double get _expandedSheetHeight => _bottomSheetHeight;

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    final range = _expandedSheetHeight - _collapsedSheetHeight;
    if (range <= 0) return;
    final delta = details.primaryDelta! / range;
    _sheetAnimationController.value =
        (_sheetAnimationController.value - delta).clamp(0.0, 1.0);
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity > 300) {
      _sheetAnimationController.animateTo(0.0, curve: Curves.easeOutCubic);
    } else if (velocity < -300) {
      _sheetAnimationController.animateTo(1.0, curve: Curves.easeOutCubic);
    } else {
      if (_sheetAnimationController.value >= 0.5) {
        _sheetAnimationController.animateTo(1.0, curve: Curves.easeOutCubic);
      } else {
        _sheetAnimationController.animateTo(0.0, curve: Curves.easeOutCubic);
      }
    }
  }

  void _toggleSheet() {
    if (_sheetAnimationController.value > 0.5) {
      _sheetAnimationController.animateTo(0.0, curve: Curves.easeInOutCubic);
    } else {
      _sheetAnimationController.animateTo(1.0, curve: Curves.easeInOutCubic);
    }
  }

  Widget _buildChevronButton({required bool isExpanded}) {
    return Container(
      width: 30,
      height: 30,
      decoration: const BoxDecoration(
        color: AppColors.accountScaffoldBg,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        isExpanded
            ? Icons.keyboard_arrow_down_rounded
            : Icons.keyboard_arrow_up_rounded,
        color: AppColors.textPrimary,
        size: 20,
      ),
    );
  }

  Widget _buildVehicleImage({required double width, required double height}) {
    final isConfort = widget.rideOption.type == RideType.confort;
    if (isConfort) {
      return Image.asset(
        AppConstants.assetVectorClass,
        key: const Key('driver_search_confort_vehicle_image'),
        width: width,
        height: height,
        fit: BoxFit.contain,
      );
    }
    return SizedBox(
      width: width,
      height: height,
      child: Transform.scale(
        scale: 1.24,
        child: SvgPicture.asset(
          AppConstants.assetVectorEcoIcon,
          key: const Key('driver_search_eco_vehicle_image'),
          width: width,
          height: height,
          fit: BoxFit.contain,
        ),
      ),
    );
  }

  Widget _buildProgressBar() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppConstants.radiusPill),
      child: const LinearProgressIndicator(
        color: AppColors.primary,
        backgroundColor: AppColors.peachLight,
        minHeight: 5.0,
      ),
    );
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
    final rideTypeLabel =
        widget.rideOption.type == RideType.eco ? 'Eco' : 'Confort';

    final collapsedH = 112.0 + systemBottom;
    final expandedH = _bottomSheetHeight;

    return PopScope(
      canPop: Navigator.of(context).canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackNavigation();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.white,
      body: AnimatedBuilder(
        animation: _sheetAnimationController,
        builder: (context, _) {
          final isExpanded = _sheetAnimationController.value > 0.5;
          final currentSheetHeight = collapsedH +
              (expandedH - collapsedH) * _sheetAnimationController.value;

          return Stack(
            children: [
              // 1. Google Map interactif (clipped at bottom to remove Google logo)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                bottom: AppConstants.mapLogoClipOffset,
                child: GoogleMap(
                  style: MapStyleService.style,
                  initialCameraPosition: _currentCameraPosition,
                  buildingsEnabled: false,
                  onMapCreated: (ctrl) {
                    _mapController = ctrl;
                    MapStyleService.applyStyle(ctrl);
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _syncDepartureScreenOffsetFromController();
                    });
                  },
                  onCameraMove: (position) {
                    _updateDepartureScreenOffset(position);
                  },
                  onCameraIdle: () {
                    _syncDepartureScreenOffsetFromController();
                  },
                  markers: _buildMarkers(),
                  polylines: _buildPolylines(),
                  scrollGesturesEnabled: true,
                  zoomGesturesEnabled: true,
                  rotateGesturesEnabled: true,
                  tiltGesturesEnabled: true,
                  myLocationEnabled: false,
                  myLocationButtonEnabled: false,
                  zoomControlsEnabled: false,
                  compassEnabled: false,
                  mapToolbarEnabled: false,
                  gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
                    Factory<OneSequenceGestureRecognizer>(
                      () => EagerGestureRecognizer(),
                    ),
                  },
                ),
              ),

              // 2. Ondes radar pulsantes ultra-fluides centrées sur le point de départ
              ValueListenableBuilder<Offset?>(
                valueListenable: _departureScreenOffsetNotifier,
                builder: (context, departureOffset, _) {
                  final size = MediaQuery.sizeOf(context);
                  final effectiveOffset = departureOffset ??
                      Offset(
                        size.width / 2.0,
                        (size.height - currentSheetHeight) / 2.0,
                      );
                  return IgnorePointer(
                    ignoring: true,
                    child: AnimatedBuilder(
                      animation: _radarController,
                      builder: (context, _) {
                        if (!_isPaymentConfirmed) {
                          return const SizedBox.shrink();
                        }
                        return CustomPaint(
                          painter: _RadarWavePainter(
                            progress: _radarController.value,
                            center: effectiveOffset,
                          ),
                          size: Size.infinite,
                        );
                      },
                    ),
                  );
                },
              ),

              // 3. Indicateur discret de reconnexion WebSocket (PDF page 7)
              const SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: RealtimeStatusIndicator(),
                ),
              ),

              // 4. Floating Top Back Button (Android uniquement ; sur iOS, balayage bord gauche)
              if (Platform.isAndroid)
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spacingMd,
                      vertical: AppConstants.spacingSm,
                    ),
                    child: Container(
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
                          color: AppColors.textPrimary,
                          size: 22,
                        ),
                        onPressed: _handleBackNavigation,
                      ),
                    ),
                  ),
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

              // 5. Bouton flottant de caméra cyclique (Départ / Arrivée / Trajet complet)
              Positioned(
                right: 16,
                bottom: currentSheetHeight + 14,
                child: RideMapCameraToggleButton(
                  mapControllerGetter: () => _mapController,
                  departureLocation: LatLng(
                    widget.departure.latitude,
                    widget.departure.longitude,
                  ),
                  destinationLocation: LatLng(
                    widget.destination.latitude,
                    widget.destination.longitude,
                  ),
                  polylinePoints: _polylinePoints.isNotEmpty
                      ? _polylinePoints
                      : widget.polylinePoints,
                  initialMode: RideMapCameraMode.departure,
                  bottomPadding: currentSheetHeight + 20,
                ),
              ),

              // 6. Bottom Sheet Modal glissant ("Recherche d'un chauffeur")
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  onVerticalDragUpdate: _onVerticalDragUpdate,
                  onVerticalDragEnd: _onVerticalDragEnd,
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(AppConstants.radiusSheet),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.shadowCardBlack,
                          blurRadius: 24,
                          offset: Offset(0, -6),
                        ),
                      ],
                    ),
                    padding: EdgeInsets.fromLTRB(
                      AppConstants.spacingLg,
                      10,
                      AppConstants.spacingLg,
                      systemBottom + AppConstants.spacingMd,
                    ),
                    child: Column(
                      key: _bottomSheetKey,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Drag Handle
                        GestureDetector(
                          onTap: _toggleSheet,
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Center(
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
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Search Header (Dribbble-inspired modern header with live pill, single-line title & vehicle pedestal)
                        GestureDetector(
                          onTap: _toggleSheet,
                          behavior: HitTestBehavior.opaque,
                          child: isExpanded
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                alignment: Alignment.centerLeft,
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 9,
                                                    vertical: 3.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        AppColors.orangeLightBg,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      AppConstants.radiusPill,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Container(
                                                        width: 6.5,
                                                        height: 6.5,
                                                        decoration:
                                                            const BoxDecoration(
                                                          color:
                                                              AppColors.primary,
                                                          shape: BoxShape.circle,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Text(
                                                        'Seddo $rideTypeLabel · ${widget.rideOption.capacity} places',
                                                        style: GoogleFonts.inter(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color:
                                                              AppColors.primary,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              FittedBox(
                                                fit: BoxFit.scaleDown,
                                                alignment: Alignment.centerLeft,
                                                child: Text(
                                                  _isPaymentConfirmed
                                                      ? 'ride.searching'.tr()
                                                      : 'En attente du paiement...',
                                                  maxLines: 1,
                                                  style: GoogleFonts.inter(
                                                    fontSize:
                                                        AppConstants.fontXl,
                                                    fontWeight: FontWeight.w900,
                                                    color:
                                                        AppColors.textPrimary,
                                                    letterSpacing: -0.4,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(
                                            width: AppConstants.spacingSm),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.accountScaffoldBg,
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                          child: _buildVehicleImage(
                                            width: 72,
                                            height: 44,
                                          ),
                                        ),
                                        const SizedBox(
                                            width: AppConstants.spacingXs),
                                        _buildChevronButton(isExpanded: true),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    _buildProgressBar(),
                                  ],
                                )
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.centerLeft,
                                            child: Text(
                                              _isPaymentConfirmed
                                                  ? 'ride.searching'.tr()
                                                  : 'En attente du paiement...',
                                              maxLines: 1,
                                              style: GoogleFonts.inter(
                                                fontSize: AppConstants.fontBase,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(
                                            width: AppConstants.spacingSm),
                                        _buildVehicleImage(
                                            width: 56, height: 34),
                                        const SizedBox(
                                            width: AppConstants.spacingSm),
                                        _buildChevronButton(
                                            isExpanded: false),
                                      ],
                                    ),
                                    const SizedBox(
                                        height: AppConstants.spacingUnit),
                                    _buildProgressBar(),
                                  ],
                                ),
                        ),

                        // Expandable Content: Route + Fare Card, Payment & Nearby Drivers Card, and Cancel Button
                        ClipRect(
                          child: Align(
                            alignment: Alignment.topCenter,
                            heightFactor:
                                _sheetAnimationController.value.clamp(0.0, 1.0),
                            child: Opacity(
                              opacity: _sheetAnimationController.value
                                  .clamp(0.0, 1.0),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(height: 14),

                                  // Card 1 (Dribbble-style): Résumé du trajet (Départ -> Destination) + Tarif mis en exergue
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.accountScaffoldBg,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Row(
                                      children: [
                                        Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: const BoxDecoration(
                                                color:
                                                    AppColors.yangoRouteGreen,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                            Container(
                                              width: 1.5,
                                              height: 14,
                                              margin:
                                                  const EdgeInsets.symmetric(
                                                vertical: 2,
                                              ),
                                              color: AppColors.grayBorderMedium,
                                            ),
                                            Container(
                                              width: 8,
                                              height: 8,
                                              decoration: const BoxDecoration(
                                                color: AppColors.primary,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                widget.departure.mainText,
                                                style: GoogleFonts.inter(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.textPrimary,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                widget.destination.mainText,
                                                style: GoogleFonts.inter(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 7,
                                          ),
                                          decoration: BoxDecoration(
                                            color: AppColors.white,
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            boxShadow: const [
                                              BoxShadow(
                                                color:
                                                    AppColors.shadowSubtleBlack,
                                                blurRadius: 6,
                                                offset: Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: Text(
                                            widget.rideOption.formattedPrice,
                                            style: GoogleFonts.inter(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w900,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 10),

                                  // Card 2 (Dribbble-style): Chauffeurs à proximité sans bordure
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: AppColors.accountScaffoldBg,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: const BoxDecoration(
                                            color: AppColors.peachContainer,
                                            shape: BoxShape.circle,
                                          ),
                                          alignment: Alignment.center,
                                          child: SvgPicture.asset(
                                            widget.rideOption.type ==
                                                    RideType.eco
                                                ? 'assets/icons/ecocar.svg'
                                                : AppConstants.assetConfortCarIcon,
                                            width: 21,
                                            height: 21,
                                            colorFilter:
                                                const ColorFilter.mode(
                                              AppColors.primary,
                                              BlendMode.srcIn,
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
                                                _nearbyDriversCount != null
                                                    ? (_nearbyDriversCount! > 0
                                                        ? 'ride.drivers_around_count'
                                                            .tr(args: [
                                                            '$_nearbyDriversCount',
                                                            rideTypeLabel
                                                          ])
                                                        : 'ride.searching_drivers_type'
                                                            .tr(args: [
                                                            rideTypeLabel
                                                          ]))
                                                    : 'ride.drivers_around_type'
                                                        .tr(args: [
                                                        rideTypeLabel
                                                      ]),
                                                style: GoogleFonts.inter(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'ride.offer_closest_first'.tr(),
                                                style: GoogleFonts.inter(
                                                  fontSize: 12,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 16),

                                  // Button: Annuler la course
                                  SizedBox(
                                    width: double.infinity,
                                    height: AppConstants.buttonHeight,
                                    child: ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            AppColors.cancelSecondaryBtnBg,
                                        foregroundColor: AppColors.textPrimary,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            AppConstants.radiusLg,
                                          ),
                                        ),
                                      ),
                                      onPressed: _onCancelRide,
                                      child: Text(
                                        'ride.cancel_ride'.tr(),
                                        style: GoogleFonts.inter(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}

/// Peintre personnalisé haute performance pour l'onde radar pulsatile.
/// Rendu GPU natif Flutter (Impeller/Skia) à 60/120 FPS sans recharger la carte.
class _RadarWavePainter extends CustomPainter {
  final double progress;
  final Offset center;

  _RadarWavePainter({
    required this.progress,
    required this.center,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (center.dx < -200 ||
        center.dx > size.width + 200 ||
        center.dy < -200 ||
        center.dy > size.height + 200) {
      return;
    }

    // 1. Halo lumineux central
    final corePaint = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.35)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, 12.0, corePaint);

    final coreDot = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, 4.0, coreDot);

    // 2. Trois ondes concentriques en expansion continue
    const int waveCount = 3;
    for (int i = 0; i < waveCount; i++) {
      final waveProgress = (progress + (i / waveCount)) % 1.0;
      final curved = Curves.easeOutCubic.transform(waveProgress);
      final radius = 14.0 + (curved * 125.0);
      final alpha = (1.0 - curved) * 0.38;

      final fillPaint = Paint()
        ..color = AppColors.primary.withValues(alpha: alpha * 0.22)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, radius, fillPaint);

      final strokePaint = Paint()
        ..color = AppColors.primary.withValues(alpha: alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;
      canvas.drawCircle(center, radius, strokePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarWavePainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.center != center;
  }
}

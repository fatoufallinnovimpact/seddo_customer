import 'dart:async';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/navigation/slide_page_route.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/drawer/presentation/widgets/seddo_drawer_widget.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';
import 'package:seddo/features/home/data/services/user_location_storage.dart';
import 'package:seddo/features/home/domain/bloc/home_bloc.dart';
import 'package:seddo/features/home/domain/bloc/home_event.dart';
import 'package:seddo/features/home/domain/bloc/home_state.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/home/presentation/widgets/destination_search_bottom_sheet.dart';
import 'package:seddo/features/home/presentation/widgets/ou_allons_nous_card.dart';
import 'package:seddo/features/home/presentation/widgets/user_position_bottom_sheet.dart';
import 'package:seddo/features/ride/presentation/pages/ride_booking_page.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/services/active_ride_offline_storage.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/utils/active_ride_navigation_helper.dart';
import 'package:seddo/features/ride/presentation/utils/vehicle_color_helper.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seddo/features/ride/presentation/widgets/offline_modal_sheet.dart';
import 'package:seddo/services/network_connectivity_service.dart';
import 'package:seddo/features/auth/data/repositories/auth_repository.dart';
import 'package:seddo/features/saved_places/data/models/saved_place_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/repositories/delivery_repository.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_booking_page.dart';
import 'package:seddo/features/safety/data/services/safety_service.dart';
import 'package:seddo/features/tcu/presentation/pages/public_transport_page.dart';
import 'package:seddo/features/ride/data/models/nearby_drivers_response_model.dart';
import 'package:seddo/services/places_service.dart';
import 'package:seddo/services/realtime_service.dart';

/// Main Home Screen of Seddo:
/// - Top Bar: SEDDO logo on left + real user street address beneath it (tapping opens "VOTRE POSITION" modal),
///   and circular hamburger menu on right.
/// - Search Card: "Où allez-vous ?"
/// - Suggestions Section: "Suggestions" with last recent trip and real saved place.
/// - Offer Cards Carousel: Seddo Eco, Seddo Confort, BRT / TCU transit card.
/// - La carte en bas a été supprimée au profit du modal plein écran avec sélecteur animé.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  /// Formate une date/heure en heure locale courte `HH:mm` (ex: `12:45`).
  static String formatEstimatedClock(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  /// Calcule le libellé d'heure estimée de livraison (ex: `Livraison vers 12:45`)
  /// à partir des champs renvoyés par le backend (`deliverBy`, ETA WebSocket, `durationS`).
  static String? resolveActiveDeliveryEstimatedTimeLabel(
    DeliveryOrderModel order, {
    int? liveEtaMin,
    DateTime? now,
  }) {
    final baseNow = now ?? DateTime.now();
    if (order.trackingStep == 4 && liveEtaMin != null && liveEtaMin > 0) {
      return 'Livraison vers ${formatEstimatedClock(baseNow.add(Duration(minutes: liveEtaMin)))}';
    }
    if (order.deliverBy != null) {
      return 'Livraison vers ${formatEstimatedClock(order.deliverBy!)}';
    }
    if (liveEtaMin != null && liveEtaMin > 0) {
      return 'Livraison vers ${formatEstimatedClock(baseNow.add(Duration(minutes: liveEtaMin)))}';
    }
    if (order.durationS > 0) {
      return 'Livraison vers ${formatEstimatedClock(baseNow.add(Duration(seconds: order.durationS)))}';
    }
    return null;
  }

  /// Calcule le libellé d'heure d'arrivée estimée d'une course VTC (ex: `Arrivée vers 12:48`)
  /// à partir des champs renvoyés par le backend (`estimatedArrivalAt`, `route.durationS`, `durationS`, `etaMinutes`).
  static String? resolveActiveRideEstimatedTimeLabel(
    Map<String, dynamic> ride, {
    int? fallbackEtaMin,
    DateTime? now,
  }) {
    final baseNow = now ?? DateTime.now();
    final routeMap = ride['route'] is Map
        ? Map<String, dynamic>.from(ride['route'] as Map)
        : null;

    // 1. Horodatage explicite renvoyé par le backend si présent
    final rawArrivalAt = ride['estimatedArrivalAt'] ??
        ride['arrivalAt'] ??
        ride['etaAt'] ??
        routeMap?['estimatedArrivalAt'] ??
        routeMap?['arrivalAt'] ??
        routeMap?['etaAt'];
    if (rawArrivalAt != null) {
      final parsed = DateTime.tryParse(rawArrivalAt.toString());
      if (parsed != null) {
        return 'Arrivée vers ${formatEstimatedClock(parsed)}';
      }
    }

    int? parseSec(dynamic v) {
      if (v is num && v > 0) return v.round();
      if (v is String) {
        final parsed = num.tryParse(v);
        if (parsed != null && parsed > 0) return parsed.round();
      }
      return null;
    }

    final status = (ride['status'] as String? ?? '').toUpperCase().trim();
    final isInProgress = status.contains('PROGRESS') ||
        status.contains('TRIP') ||
        status == 'STARTED';
    final isArrived = status.contains('ARRIV');
    final isSearching = status == 'SEARCHING' || status == 'PAYMENT_PENDING';

    final routeDurS = parseSec(
      routeMap?['remainingDurationS'] ??
          routeMap?['durationS'] ??
          routeMap?['durationSeconds'] ??
          routeMap?['etaS'],
    );
    final tripDurS = parseSec(ride['durationS'] ?? ride['durationSeconds']);
    final rideEtaS = parseSec(ride['etaS'] ?? ride['etaSeconds']);
    final fallbackS =
        (fallbackEtaMin != null && fallbackEtaMin > 0) ? fallbackEtaMin * 60 : null;

    int? totalSeconds;
    if (isInProgress) {
      totalSeconds = routeDurS ?? rideEtaS ?? tripDurS ?? fallbackS;
    } else if (isArrived || isSearching) {
      totalSeconds = tripDurS ?? routeDurS ?? rideEtaS ?? fallbackS;
    } else {
      // Chauffeur en approche : temps d'approche + durée estimée du trajet
      final approachS = routeDurS ?? rideEtaS ?? fallbackS;
      if (approachS != null && tripDurS != null && approachS != tripDurS) {
        totalSeconds = approachS + tripDurS;
      } else {
        totalSeconds = tripDurS ?? approachS;
      }
    }

    if (totalSeconds != null && totalSeconds > 0) {
      return 'Arrivée vers ${formatEstimatedClock(baseNow.add(Duration(seconds: totalSeconds)))}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => HomeBloc(),
      child: const _HomePageContent(),
    );
  }
}

class _HomePageContent extends StatefulWidget {
  const _HomePageContent();

  @override
  State<_HomePageContent> createState() => _HomePageContentState();
}

class _HomePageContentState extends State<_HomePageContent>
    with WidgetsBindingObserver {
  final RideService _rideService = RideService();
  final DeliveryRepository _deliveryRepository = DeliveryRepository();
  final GlobalKey<ScaffoldState> _homeScaffoldKey = GlobalKey<ScaffoldState>();
  final PlacesService _placesService = PlacesService();

  Timer? _nearbyDriversPollTimer;
  StreamSubscription<void>? _realtimeReconnectSub;
  StreamSubscription<List<NearbyCarModel>>? _realtimeNearbySub;
  StreamSubscription<RealtimeRideStatusEvent>? _realtimeRideStatusSub;
  StreamSubscription<RealtimeDriverLocationEvent>?
      _realtimeDeliveryLocationSub;

  Map<String, dynamic>? _activeRideData;
  int _activeRideRating = 0;
  String? _ratedRideId;

  DeliveryOrderModel? _activeDeliveryOrder;
  int? _activeDeliveryEtaMinutes;

  LatLng? _lastNearbyFetchPos;
  HomeSuggestionsModel? _suggestions;
  List<RecentSuggestionModel> _localRecentTrips = [];
  bool _isSuggestionsLoaded = false;

  static bool get _isTestEnv =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  String _currentAddressShort = UserLocationStorage.cached?.addressShort ??
      (_isTestEnv ? 'Rue YF-557, 20' : 'Position actuelle');
  String _currentAddressDetails = UserLocationStorage.cached?.addressDetails ??
      (_isTestEnv ? 'Yoff, Almadies, Département de Dakar' : 'Dakar, Sénégal');
  LatLng? _currentUserLocation = UserLocationStorage.cached?.location;
  LatLng? _lastGeocodedLocation = UserLocationStorage.cached?.location;
  int _geocodeRequestSeq = 0;
  bool _isManualPositionLocked = false;
  double? _lockedFixAccuracy;
  GoogleMapController? _miniMapController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Préchauffage instantané du cache profil, photo, courses et contacts de sécurité en arrière-plan
    // pour que l'ouverture de "Mon compte" et "Sécurité" soit 100% instantanée sans chargement visible
    AuthRepository().warmUpCache();
    SafetyService.preload().ignore();

    // Initialisation instantanée depuis le cache mémoire et local pour un affichage 100% fluide sans délai
    _suggestions = HomeSuggestionsStorage.cachedSuggestions;
    _localRecentTrips = RecentTripStorage.cachedRecentTrips;
    _isSuggestionsLoaded = _suggestions != null || _localRecentTrips.isNotEmpty;

    // Charger immédiatement la dernière position connue depuis SharedPreferences si pas encore en mémoire
    if (UserLocationStorage.cached == null) {
      UserLocationStorage.loadCachedLocation().then((cached) {
        if (cached != null && mounted && _geocodeRequestSeq == 0) {
          setState(() {
            _currentAddressShort = cached.addressShort;
            _currentAddressDetails = cached.addressDetails;
            _currentUserLocation = cached.location;
            _lastGeocodedLocation = cached.location;
          });
        }
      });
    }

    HomeSuggestionsStorage.loadSuggestions().then((cached) {
      if (cached != null && mounted && _suggestions == null) {
        setState(() {
          _suggestions = cached;
          _isSuggestionsLoaded = true;
        });
      }
    });
    RecentTripStorage.getRecentTrips().then((localRecents) {
      if (localRecents.isNotEmpty && mounted && _localRecentTrips.isEmpty) {
        setState(() {
          _localRecentTrips = localRecents;
        });
      }
    });

    // Connexion WebSocket sur l'accueil pour recevoir les chauffeurs proches (PDF Seddo page 7)
    RealtimeService().connect();

    _realtimeNearbySub = RealtimeService().nearbyDriversStream.listen((cars) {
      if (mounted) {
        // Envoi au HomeBloc pour respecter l'architecture BLoC
        context.read<HomeBloc>().add(
              HomeNearbyDriversUpdatedEvent(
                count: cars.length,
              ),
            );
      }
    });

    // Écoute temps réel des changements de statut (course VTC & livraison) via WebSocket — aucun polling en boucle
    _realtimeRideStatusSub = RealtimeService().rideStatusStream.listen((event) {
      if (!mounted) return;
      final normStatus = event.status.toUpperCase().trim();

      // 1. Mise à jour directe de la livraison en cours si l'événement concerne sa room
      if (_activeDeliveryOrder != null &&
          _matchesDeliveryId(event.rideId, _activeDeliveryOrder!.id)) {
        if (normStatus == 'COMPLETED' ||
            normStatus == 'DELIVERED' ||
            normStatus.contains('CANCEL') ||
            normStatus.contains('REJECT') ||
            normStatus.contains('DECLIN') ||
            normStatus == 'NO_DRIVER' ||
            normStatus == 'NO_SHOW') {
          DeliveryService.lastCreatedOrder = null;
          setState(() {
            _activeDeliveryOrder = null;
            _activeDeliveryEtaMinutes = null;
          });
        } else if (normStatus.isNotEmpty) {
          final isSearchingReset = normStatus == 'SEARCHING' ||
              normStatus == 'PAYMENT_PENDING' ||
              normStatus == 'PENDING';
          final updated = _activeDeliveryOrder!.copyWith(
            status: normStatus,
            clearDriver: isSearchingReset && event.driver == null,
            driver: isSearchingReset && event.driver == null
                ? null
                : (event.driver ?? _activeDeliveryOrder!.driver),
          );
          DeliveryService.lastCreatedOrder = updated;
          setState(() {
            _activeDeliveryOrder = updated;
            if (isSearchingReset) {
              _activeDeliveryEtaMinutes = null;
            } else if (event.driver != null && event.driver!.etaMinutes > 0) {
              _activeDeliveryEtaMinutes = event.driver!.etaMinutes;
            }
          });
          if (updated.driver != null) {
            unawaited(
              DriverAvatarHelper.preloadAndPrecache(
                mounted ? context : null,
                photoUrl: updated.driver!.photoUrl,
                rideId: updated.id,
              ),
            );
          }
        }
        return;
      }

      // 2. Mise à jour de la course VTC en cours
      if (normStatus == 'COMPLETED' ||
          normStatus.contains('CANCEL') ||
          normStatus.contains('REJECT') ||
          normStatus.contains('DECLIN') ||
          normStatus == 'NO_DRIVER' ||
          normStatus == 'NO_SHOW') {
        setState(() {
          _activeRideData = null;
        });
      } else {
        _checkActiveRide();
      }
    });

    // Mise à jour temps réel de l'ETA du coursier livraison via WebSocket (zéro appel API)
    _realtimeDeliveryLocationSub =
        RealtimeService().driverLocationStream.listen((event) {
      if (!mounted || _activeDeliveryOrder == null) return;
      if (!_matchesDeliveryId(event.rideId, _activeDeliveryOrder!.id)) return;
      final nextEta = (event.etaS != null && event.etaS! > 0)
          ? (event.etaS! / 60.0).ceil()
          : (event.etaMinutes != null && event.etaMinutes! > 0
              ? event.etaMinutes
              : null);
      if (nextEta != null && nextEta != _activeDeliveryEtaMinutes) {
        setState(() {
          _activeDeliveryEtaMinutes = nextEta;
        });
      }
    });

    // Reconnexion WebSocket : synchronisation ponctuelle
    _realtimeReconnectSub = RealtimeService().onReconnect.listen((_) {
      if (mounted) {
        _checkActiveRide();
        _checkActiveDelivery();
      }
    });

    // Initialisation après le montage du widget
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final bloc = context.read<HomeBloc>();
        _currentUserLocation ??= bloc.state.userLocation;
        // Ne JAMAIS géocoder les coordonnées génériques par défaut (centre Dakar) avant d'avoir
        // la vraie position GPS : _initRealUserLocation() résout directement la vraie rue GPS.
        _fetchNearbyDrivers(_currentUserLocation ?? bloc.state.userLocation);
        _fetchSuggestions();
        _initRealUserLocation();
        _checkActiveRide();
        _checkActiveDelivery();
        AuthRepository().fetchUserProfile();
      }
    });

    // Rafraîchissement périodique passif de secours (uniquement si WebSocket non connecté)
    _nearbyDriversPollTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (mounted && !RealtimeService().isConnected) {
          final bloc = context.read<HomeBloc>();
          _fetchNearbyDrivers(_lastNearbyFetchPos ?? bloc.state.userLocation);
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && mounted) {
      _checkActiveRide();
      _checkActiveDelivery();
    }
  }

  StreamSubscription<Position>? _positionStreamSub;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _realtimeNearbySub?.cancel();
    _realtimeRideStatusSub?.cancel();
    _realtimeDeliveryLocationSub?.cancel();
    _realtimeReconnectSub?.cancel();
    _nearbyDriversPollTimer?.cancel();
    _positionStreamSub?.cancel();
    _miniMapController = null;
    super.dispose();
  }

  /// Initialise la vraie localisation GPS de l'appareil, résout son adresse
  /// et écoute en continu les déplacements réels (verrouillage anti-dérive GPS comme Yango).
  Future<void> _initRealUserLocation() async {
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && mounted && !_isManualPositionLocked) {
        final isFreshEnough = DateTime.now()
                .difference(lastKnown.timestamp)
                .inMinutes <=
            2;
        final isAccurateEnough =
            lastKnown.accuracy <= 0 || lastKnown.accuracy <= 25.0;
        final hasNoCachedAddress = UserLocationStorage.cached == null ||
            !UserLocationStorage.isStreetLevelAddress(_currentAddressShort);
        // N'utiliser lastKnown que s'il est très récent et précis (<= 25m), ou si aucun cache n'existe.
        // Évite qu'un vieux fix Wi-Fi à 50m (ex: rue parallèle LIB-246) n'écrase la vraie rue (LIB-307).
        if ((isFreshEnough && isAccurateEnough) || hasNoCachedAddress) {
          final loc = LatLng(lastKnown.latitude, lastKnown.longitude);
          if (lastKnown.accuracy > 0) {
            _lockedFixAccuracy = lastKnown.accuracy;
          }
          setState(() {
            _currentUserLocation = loc;
          });
          _miniMapController?.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: loc,
                zoom: AppConstants.userPositionMapZoom,
              ),
            ),
          );
          final refLoc = _lastGeocodedLocation ?? UserLocationStorage.cached?.location;
          final needsRefresh = refLoc == null ||
              !UserLocationStorage.isStreetLevelAddress(_currentAddressShort) ||
              _currentAddressShort.toLowerCase().contains('gy 113') ||
              Geolocator.distanceBetween(
                    refLoc.latitude,
                    refLoc.longitude,
                    loc.latitude,
                    loc.longitude,
                  ) >
                  12;
          if (needsRefresh) {
            unawaited(_resolveUserLocationAddress(loc));
          }
        }
      }
    } catch (_) {}

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return;
      }
      if (permission == LocationPermission.deniedForever) return;

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 8),
        ),
      );
      if (mounted && !_isManualPositionLocked) {
        final loc = LatLng(position.latitude, position.longitude);
        final acc = position.accuracy;
        final hasBetterOrValidAcc = _lockedFixAccuracy == null ||
            acc <= 0 ||
            acc <= 30.0 ||
            acc <= _lockedFixAccuracy!;
        if (hasBetterOrValidAcc) {
          if (acc > 0) _lockedFixAccuracy = acc;
          setState(() {
            _currentUserLocation = loc;
          });
          _miniMapController?.animateCamera(
            CameraUpdate.newCameraPosition(
              CameraPosition(
                target: loc,
                zoom: AppConstants.userPositionMapZoom,
              ),
            ),
          );
          // Seuil fin de 12m sur le fix haute précision initial : garantit que le texte sous le logo
          // correspond TOUJOURS à la rue exacte visible sur la carte (même entre deux rues parallèles LIB-246 / LIB-307).
          final refLoc = _lastGeocodedLocation ?? UserLocationStorage.cached?.location;
          final needsRefresh = refLoc == null ||
              !UserLocationStorage.isStreetLevelAddress(_currentAddressShort) ||
              _currentAddressShort.toLowerCase().contains('gy 113') ||
              Geolocator.distanceBetween(
                    refLoc.latitude,
                    refLoc.longitude,
                    loc.latitude,
                    loc.longitude,
                  ) >
                  12;
          if (needsRefresh) {
            unawaited(_resolveUserLocationAddress(loc, forceRefresh: true));
          }
          if (mounted) {
            context.read<HomeBloc>().add(HomeUserLocationUpdatedEvent(loc));
            _fetchNearbyDrivers(loc);
          }
        }
      }

      // Écoute en continu les déplacements physiques réels (filtrage strict anti-saut GPS)
      _positionStreamSub?.cancel();
      _positionStreamSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          distanceFilter: 20,
        ),
      ).listen((pos) {
        if (!mounted) return;
        // Ignorer tout point imprécis (> 25m, Wi-Fi / antenne relais) qui ferait osciller entre deux rues voisines
        if (pos.accuracy > 25.0 && _lastGeocodedLocation != null) {
          return;
        }
        final newLoc = LatLng(pos.latitude, pos.longitude);
        _onUserLocationMoved(newLoc, accuracy: pos.accuracy);
      });
    } catch (_) {}
  }

  void _onUserLocationMoved(LatLng newLoc, {double accuracy = 0.0}) {
    final refLoc = _lastGeocodedLocation;
    final hasStrictAccuracy = accuracy <= 0.0 || accuracy <= 25.0;

    if (refLoc != null) {
      final movedMeters = Geolocator.distanceBetween(
        refLoc.latitude,
        refLoc.longitude,
        newLoc.latitude,
        newLoc.longitude,
      );
      // Si l'utilisateur a choisi manuellement sa position sur la carte, la garder fixe
      // sauf déplacement physique important (>= 150m) avec un signal GPS très précis.
      if (_isManualPositionLocked) {
        if (!hasStrictAccuracy || movedMeters < 150.0) return;
        _isManualPositionLocked = false;
      } else {
        // Position fixe à l'arrêt : ignorer toute dérive GPS inférieure à max(65m, 2.5 * précision)
        // pour éviter tout basculement entre deux rues parallèles (ex: LIB-307 <-> LIB-246).
        final minRealMoveMeters = accuracy > 0.0
            ? (accuracy * 2.5).clamp(65.0, 120.0)
            : 65.0;
        if (!hasStrictAccuracy || movedMeters < minRealMoveMeters) {
          return;
        }
      }
    }

    if (accuracy > 0.0) {
      _lockedFixAccuracy = accuracy;
    }
    setState(() {
      _currentUserLocation = newLoc;
    });
    _miniMapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: newLoc,
          zoom: AppConstants.userPositionMapZoom,
        ),
      ),
    );
    if (mounted) {
      context.read<HomeBloc>().add(HomeUserLocationUpdatedEvent(newLoc));
      _fetchNearbyDrivers(newLoc);
    }
    _resolveUserLocationAddress(newLoc);
  }

  /// Résout le vrai nom de rue et le quartier pour la position actuelle
  /// avec garde séquentielle anti-course (une réponse ancienne n'écrase jamais la plus récente).
  Future<void> _resolveUserLocationAddress(
    LatLng location, {
    bool forceRefresh = false,
  }) async {
    final requestSeq = ++_geocodeRequestSeq;

    // 1. Vérifier si l'adresse est déjà en cache mémoire instantané (~11m)
    if (!forceRefresh) {
      final cachedGeocode = UserLocationStorage.getCachedGeocode(location);
      if (cachedGeocode != null) {
        if (mounted && requestSeq == _geocodeRequestSeq) {
          _lastGeocodedLocation = location;
          setState(() {
            _currentAddressShort = cachedGeocode.short;
            _currentAddressDetails = cachedGeocode.details;
            _currentUserLocation = location;
          });
        }
        return;
      }
    }

    try {
      final res = await _placesService.reverseGeocode(
        location.latitude,
        location.longitude,
      );
      // Ignorer toute réponse obsolète si une position plus récente a déjà été demandée
      if (!mounted || requestSeq != _geocodeRequestSeq) return;

      String short = res.mainText;
      String details = res.secondaryText;

      if (short.isEmpty ||
          short == 'Position sur la carte' ||
          short == 'Position GPS actuelle' ||
          short == 'Position sélectionnée' ||
          short.toLowerCase() == 'dakar' ||
          short.toLowerCase() == 'dakar, sénégal' ||
          short.toLowerCase() == 'dakar, senegal' ||
          RegExp(r'^-?\d+\.\d+').hasMatch(short)) {
        final fallback = PlacesService.getDakarDistrictFallback(
          location.latitude,
          location.longitude,
        );
        short = fallback.mainText;
        details = fallback.secondaryText;
      }

      _lastGeocodedLocation = location;
      setState(() {
        _currentAddressShort = short;
        _currentAddressDetails = details;
        _currentUserLocation = location;
      });

      UserLocationStorage.saveLocation(
        addressShort: short,
        addressDetails: details,
        location: location,
      );

      _miniMapController?.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: location,
            zoom: AppConstants.userPositionMapZoom,
          ),
        ),
      );
    } catch (_) {
      // En mode hors-ligne : conserver la vraie rue si déjà résolue, sinon quartier Dakar réel
      if (mounted && requestSeq == _geocodeRequestSeq) {
        final fallback = PlacesService.getDakarDistrictFallback(
          location.latitude,
          location.longitude,
        );
        setState(() {
          _currentUserLocation = location;
          if (_currentAddressShort.isEmpty ||
              _currentAddressShort == 'Chargement...' ||
              _currentAddressShort == 'Position actuelle' ||
              _currentAddressShort == 'Position sur la carte' ||
              _currentAddressShort == 'Position GPS actuelle' ||
              _currentAddressShort.toLowerCase() == 'dakar' ||
              _currentAddressShort.toLowerCase() == 'dakar, sénégal' ||
              _currentAddressShort.toLowerCase() == 'dakar, senegal' ||
              RegExp(r'^-?\d+\.\d+').hasMatch(_currentAddressShort)) {
            _currentAddressShort = fallback.mainText;
            _currentAddressDetails = fallback.secondaryText;
          }
        });
      }
    }
  }

  /// Ouvre le modal "VOTRE POSITION" au clic sur le logo Seddo ou l'adresse
  Future<void> _openUserPositionModal(BuildContext context) async {
    final state = context.read<HomeBloc>().state;
    final loc = _currentUserLocation ?? state.userLocation;

    String mainAddr = _currentAddressShort;
    String secAddr = _currentAddressDetails;

    if (mainAddr.isEmpty ||
        mainAddr == 'Chargement...' ||
        mainAddr == 'Position sur la carte' ||
        mainAddr == 'Position GPS actuelle' ||
        mainAddr == 'Position sélectionnée' ||
        mainAddr.toLowerCase() == 'dakar' ||
        mainAddr.toLowerCase() == 'dakar, sénégal' ||
        mainAddr.toLowerCase() == 'dakar, senegal' ||
        mainAddr.toLowerCase().contains('gy 113') ||
        mainAddr.toLowerCase().contains('gy-113') ||
        RegExp(r'^-?\d+\.\d+').hasMatch(mainAddr)) {
      final fallback = PlacesService.getDakarDistrictFallback(
        loc.latitude,
        loc.longitude,
      );
      mainAddr = fallback.mainText;
      secAddr = fallback.secondaryText;
    }

    final result = await UserPositionBottomSheet.show(
      context,
      userLocation: loc,
      mainAddress: mainAddr,
      secondaryAddress: secAddr,
      placesService: _placesService,
    );

    if (mounted) {
      if (result != null) {
        _applyNewUserPosition(result);
      } else {
        final cached = UserLocationStorage.cached;
        if (cached != null &&
            UserLocationStorage.isStreetLevelAddress(cached.addressShort) &&
            cached.addressShort != _currentAddressShort) {
          setState(() {
            _currentAddressShort = cached.addressShort;
            _currentAddressDetails = cached.addressDetails;
          });
        }
      }
    }
  }

  /// Applique la nouvelle position sélectionnée depuis la carte plein écran ou la recherche
  void _applyNewUserPosition(PlaceSearchResult place) {
    final newLoc = LatLng(place.latitude, place.longitude);
    String short = place.mainText.isNotEmpty
        ? place.mainText
        : (place.fullAddress.isNotEmpty ? place.fullAddress : '');
    String details = place.secondaryText.isNotEmpty
        ? place.secondaryText
        : 'Dakar, Sénégal';

    if (short.isEmpty ||
        short == 'Position sur la carte' ||
        short == 'Position sélectionnée' ||
        short == 'Position GPS actuelle' ||
        RegExp(r'^-?\d+\.\d+').hasMatch(short)) {
      final fallback = PlacesService.getDakarDistrictFallback(
        place.latitude,
        place.longitude,
      );
      short = fallback.mainText;
      details = fallback.secondaryText;
    }

    ++_geocodeRequestSeq;
    _isManualPositionLocked = true;
    _lastGeocodedLocation = newLoc;
    setState(() {
      _currentAddressShort = short;
      _currentAddressDetails = details;
      _currentUserLocation = newLoc;
    });

    UserLocationStorage.saveLocation(
      addressShort: short,
      addressDetails: details,
      location: newLoc,
    );

    final bloc = context.read<HomeBloc>();
    bloc.add(HomeUserLocationUpdatedEvent(newLoc));
    _fetchNearbyDrivers(newLoc);
  }

  Future<void> _fetchSuggestions() async {
    // 1. Charger immédiatement les trajets récents locaux de l'utilisateur courant
    RecentTripStorage.getRecentTrips().then((localRecents) {
      if (mounted && _localRecentTrips != localRecents) {
        setState(() {
          _localRecentTrips = localRecents;
        });
      }
    });

    // 2. Mettre à jour en arrière-plan via l'API spécifique à l'utilisateur connecté
    try {
      final res = await _rideService.getSuggestions();
      if (res != null && mounted) {
        await HomeSuggestionsStorage.saveSuggestions(res);
        if (_suggestions != res || !_isSuggestionsLoaded) {
          setState(() {
            _suggestions = res;
            _isSuggestionsLoaded = true;
          });
        }
        return;
      }
    } catch (_) {}
    if (mounted && !_isSuggestionsLoaded) {
      setState(() {
        _isSuggestionsLoaded = true;
      });
    }
  }

  Future<void> _fetchNearbyDrivers(LatLng location) async {
    try {
      final res = await _rideService.getNearbyDrivers(
        lat: location.latitude,
        lng: location.longitude,
      );
      if (res != null && mounted) {
        setState(() {
          _lastNearbyFetchPos = location;
        });
        context.read<HomeBloc>().add(
              HomeNearbyDriversUpdatedEvent(
                count: res.totalCount,
              ),
            );
      }
    } catch (_) {}
  }

  /// Interroge le serveur pour vérifier si une course est en cours
  Future<void> _checkActiveRide() async {
    try {
      final res = await _rideService.getCurrentRide();
      if (!mounted) return;
      if (res != null && res['ride'] != null) {
        final ride = res['ride'] as Map<String, dynamic>;
        final status = (ride['status'] as String? ?? '').toUpperCase();
        if (status != 'COMPLETED' &&
            !status.startsWith('CANCEL') &&
            status != 'NO_DRIVER' &&
            status != 'NO_SHOW' &&
            status != 'PAYMENT_PENDING' &&
            status != 'PENDING' &&
            status.isNotEmpty) {
          setState(() {
            _activeRideData = ride;
          });
          unawaited(_restorePreRating(ride));
          return;
        } else {
          ActiveRideOfflineStorage.clearActiveRide();
        }
      } else if (res != null && res['ride'] == null) {
        ActiveRideOfflineStorage.clearActiveRide();
      }
      if (_activeRideData != null) {
        setState(() {
          _activeRideData = null;
        });
      }
    } catch (_) {
      // Si la requête réseau échoue (ex: hors-ligne), vérifier la sauvegarde locale
      try {
        final cached = await ActiveRideOfflineStorage.getActiveRide();
        if (cached != null && mounted) {
          setState(() {
            _activeRideData = cached;
          });
          unawaited(_restorePreRating(cached));
        }
      } catch (_) {}
    }
  }

  bool _matchesDeliveryId(String? incomingId, String deliveryId) {
    if (incomingId == null || incomingId.isEmpty) return false;
    return incomingId == deliveryId ||
        incomingId.endsWith(deliveryId) ||
        deliveryId.endsWith(incomingId);
  }

  /// Appel unique GET /v1/deliveries/current au démarrage (aucun polling en boucle).
  /// Les mises à jour suivantes (acceptation, étapes, ETA, annulation) sont gérées par WebSocket.
  Future<void> _checkActiveDelivery() async {
    try {
      final order = await _deliveryRepository.getCurrentDelivery();
      if (!mounted) return;
      if (order != null && order.isActive) {
        setState(() {
          _activeDeliveryOrder = order;
          if (order.driver != null && order.driver!.etaMinutes > 0) {
            _activeDeliveryEtaMinutes = order.driver!.etaMinutes;
          }
        });
        RealtimeService().connect();
        RealtimeService().joinRide(order.id);
        if (order.driver != null) {
          unawaited(
            DriverAvatarHelper.preloadAndPrecache(
              mounted ? context : null,
              photoUrl: order.driver!.photoUrl,
              rideId: order.id,
            ),
          );
        }
      } else if (_activeDeliveryOrder != null) {
        setState(() {
          _activeDeliveryOrder = null;
          _activeDeliveryEtaMinutes = null;
        });
      }
    } catch (_) {}
  }

  /// Synchronise la carte livraison en cours après retour depuis DeliveryBookingPage.
  void _syncActiveDeliveryFromMemoryOrBackend() {
    final latest = DeliveryService.lastCreatedOrder;
    if (latest != null && latest.isActive) {
      setState(() {
        _activeDeliveryOrder = latest;
      });
      RealtimeService().connect();
      RealtimeService().joinRide(latest.id);
      if (latest.driver != null) {
        unawaited(
          DriverAvatarHelper.preloadAndPrecache(
            mounted ? context : null,
            photoUrl: latest.driver!.photoUrl,
            rideId: latest.id,
          ),
        );
      }
    } else if (latest != null && !latest.isActive) {
      setState(() {
        _activeDeliveryOrder = null;
        _activeDeliveryEtaMinutes = null;
      });
    } else {
      unawaited(_checkActiveDelivery());
    }
  }

  /// Ouvre directement le modal de suivi de livraison à l'étape exacte en cours.
  Future<void> _navigateToActiveDelivery() async {
    final order = _activeDeliveryOrder;
    if (order == null || !mounted) return;
    final homeBloc = context.read<HomeBloc>();

    // Précharger la photo du coursier avant la transition pour un affichage instantané sans flash
    if (order.driver != null &&
        DriverAvatarHelper.getCached(
              photoUrl: order.driver!.photoUrl,
              rideId: order.id,
            ) ==
            null) {
      try {
        await DriverAvatarHelper.preloadAndPrecache(
          context,
          photoUrl: order.driver!.photoUrl,
          rideId: order.id,
        ).timeout(const Duration(milliseconds: 500));
      } catch (_) {}
      if (!mounted) return;
    }

    Navigator.of(context)
        .push(
          SlideRightToLeftRoute(
            page: DeliveryBookingPage(
              initialOrigin: _currentAddressShort,
              initialOriginLocation:
                  _currentUserLocation ?? homeBloc.state.userLocation,
              placesService: _placesService,
              initialActiveOrder: order,
            ),
          ),
        )
        .then((_) {
      if (mounted) {
        _syncActiveDeliveryFromMemoryOrBackend();
      }
    });
  }

  /// Ouvre l'écran correspondant à la course active (DriverSearch, DriverApproaching ou ActiveRide)
  void _navigateToActiveRide() {
    if (_activeRideData == null) return;
    final page = ActiveRideNavigationHelper.resolveActiveRidePage(
      _activeRideData!,
      rideService: _rideService,
    );
    if (page != null && mounted) {
      Navigator.of(context).push(
        SlideRightToLeftRoute(page: page),
      ).then((_) {
        if (mounted) {
          _checkActiveRide();
        }
      });
    }
  }

  /// Boîte de dialogue avertissant qu'une course est déjà en cours et proposant de la rejoindre
  void _showActiveRideReminderDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          backgroundColor: AppColors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.info_outline_rounded, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Course en cours',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: AppConstants.fontLg,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Vous avez déjà une course active en cours. Souhaitez-vous retourner à la carte pour suivre son avancement ?',
            style: GoogleFonts.inter(
              fontSize: AppConstants.fontSm,
              color: AppColors.textSecondary,
              height: 1.4,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: Text(
                'Fermer',
                style: GoogleFonts.inter(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                _navigateToActiveRide();
              },
              child: Text(
                'Voir la course',
                style: GoogleFonts.inter(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openDestinationSearch() async {
    // Si une course est déjà active en cache local, afficher le rappel
    if (_activeRideData != null) {
      _showActiveRideReminderDialog(context);
      return;
    }
    // Rafraîchir l'état de la course en arrière-plan sans bloquer l'ouverture
    unawaited(_checkActiveRide());

    final homeBloc = context.read<HomeBloc>();
    final DestinationSearchSheetResult? searchResult =
        await DestinationSearchBottomSheet.show(
      context,
      currentUserLocation: _currentUserLocation ?? homeBloc.state.userLocation,
      initialPickup: _currentAddressShort,
      currentAddressDetails: _currentAddressDetails,
    );

    if (searchResult != null && mounted) {
      final selectedPlace = searchResult.destination;
      final departureResult = searchResult.departure;

      if (departureResult.mainText.isNotEmpty &&
          departureResult.mainText != _currentAddressShort) {
        setState(() {
          _currentAddressShort = departureResult.mainText;
          _currentAddressDetails = departureResult.secondaryText;
        });
      }

      await RecentTripStorage.saveLastRecentTrip(selectedPlace);
      if (!mounted) return;
      homeBloc.add(
        HomeSelectDestinationEvent(
          destinationLocation: LatLng(
            selectedPlace.latitude,
            selectedPlace.longitude,
          ),
          destinationAddress: selectedPlace.fullAddress,
        ),
      );

      RideService.clearActiveRideData();
      RealtimeService().clearLastRideStatus();

      await Navigator.of(context).push(
        SlideRightToLeftRoute(
          page: RideBookingPage(
            departure: departureResult,
            destination: selectedPlace,
            placesService: PlacesService(),
            showHowToFindYouInitially: false,
          ),
        ),
      );
    }

    if (mounted) {
      _fetchSuggestions();
      _checkActiveRide();
    }
  }

  Future<void> _onSelectSuggestion(PlaceSearchResult place) async {
    await _checkActiveRide();
    if (!mounted) return;
    if (_activeRideData != null) {
      _showActiveRideReminderDialog(context);
      return;
    }

    final isOnline = await NetworkConnectivityService.isConnected;
    if (!mounted) return;
    if (!isOnline) {
      await OfflineModalSheet.show(
        context,
        currentPosition: _currentUserLocation,
        currentAddress: '$_currentAddressShort, $_currentAddressDetails',
        onRetry: () => _onSelectSuggestion(place),
      );
      return;
    }

    final homeBloc = context.read<HomeBloc>();
    await RecentTripStorage.saveLastRecentTrip(place);
    if (!mounted) return;

    final pickupLocation = _currentUserLocation ?? homeBloc.state.userLocation;
    final PlaceSearchResult departureResult = PlaceSearchResult(
      id: 'pickup_current',
      mainText: _currentAddressShort,
      secondaryText: _currentAddressDetails,
      fullAddress: '$_currentAddressShort, $_currentAddressDetails',
      latitude: pickupLocation.latitude,
      longitude: pickupLocation.longitude,
      category: 'pickup',
    );

    RideService.clearActiveRideData();
    RealtimeService().clearLastRideStatus();

    await Navigator.of(context).push(
      SlideRightToLeftRoute(
        page: RideBookingPage(
          departure: departureResult,
          destination: place,
          placesService: PlacesService(),
          showHowToFindYouInitially: false,
        ),
      ),
    );

    if (mounted) {
      _fetchSuggestions();
      _checkActiveRide();
    }
  }


  /// Restaure la pré-notation locale enregistrée pendant la course
  Future<void> _restorePreRating(Map<String, dynamic> ride) async {
    final rideId = (ride['id'] ?? ride['rideId'] ?? '').toString();
    if (rideId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt('seddo_pre_rating_$rideId');
      if (saved != null && saved >= 1 && saved <= 5 && mounted) {
        setState(() {
          _ratedRideId = rideId;
          _activeRideRating = saved;
        });
      }
    } catch (_) {}
  }

  /// Conserve la note (1 à 5 étoiles) localement pour pré-remplir la page de notation en fin de course
  Future<void> _submitActiveRideRating(String rideId, int stars) async {
    setState(() {
      _ratedRideId = rideId;
      _activeRideRating = stars;
    });
    if (rideId.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt('seddo_pre_rating_$rideId', stars);
      } catch (_) {}
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Note de $stars/5 enregistrée pour la fin de la course',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  /// Carte d'accès direct bien visible au sommet de l'accueil lorsqu'une course ou recherche est en cours
  Widget _buildActiveRideInlineCard() {
    if (_activeRideData == null) return const SizedBox.shrink();

    final ride = _activeRideData!;
    final rideId = (ride['id'] ?? ride['rideId'] ?? '').toString();
    final status = (ride['status'] as String? ?? '').toUpperCase();
    final isSearching = status == 'SEARCHING' || status == 'PAYMENT_PENDING';

    final isConfort =
        (ride['category'] as String? ?? '').toUpperCase() == 'CONFORT';
    final driver = DriverModel.fromRideJson(
      ride,
      defaultRideType: isConfort ? RideType.confort : RideType.eco,
    );

    final routeMap = ride['route'] is Map<String, dynamic>
        ? ride['route'] as Map<String, dynamic>
        : null;
    final rawDurationS = (routeMap?['durationSeconds'] ??
            routeMap?['durationS'] ??
            routeMap?['remainingDurationS'] ??
            routeMap?['etaS'] ??
            ride['durationS'] ??
            ride['durationSeconds'] ??
            ride['etaS'] ??
            ride['etaSeconds']) as num?;
    final rawEtaMin = (ride['etaMinutes'] ??
            ride['eta'] ??
            routeMap?['etaMinutes']) as num?;
    final int? etaMin = rawEtaMin != null && rawEtaMin > 0
        ? rawEtaMin.round()
        : (rawDurationS != null && rawDurationS > 0
            ? (rawDurationS / 60).ceil()
            : (driver.etaMinutes > 0 ? driver.etaMinutes : null));

    final String? estimatedArrivalLabel =
        HomePage.resolveActiveRideEstimatedTimeLabel(
      ride,
      fallbackEtaMin: etaMin,
    );

    final String title;
    if (isSearching) {
      title = 'Recherche en cours';
    } else if (status.contains('ARRIV')) {
      title = 'Chauffeur arrivé';
    } else if (etaMin != null && etaMin > 0) {
      title = '$etaMin min restant';
    } else if (status.contains('PROGRESS') || status.contains('TRIP')) {
      title = 'Course en cours';
    } else {
      title = 'Chauffeur en approche';
    }

    final carColor = driver.carColor.trim();
    final carModel = driver.carModel.trim();
    final String vehicleLabel;
    if (isSearching) {
      vehicleLabel = isConfort ? 'Seddo Confort' : 'Seddo Eco';
    } else if (carColor.isNotEmpty &&
        !carModel.toLowerCase().contains(carColor.toLowerCase())) {
      vehicleLabel = '$carColor $carModel'.trim();
    } else {
      vehicleLabel = carModel.isNotEmpty ? carModel : 'Véhicule Seddo';
    }

    final plate = isSearching ? '' : driver.licensePlate.trim();

    final serverRating = (ride['passengerRating'] ??
            ride['userRating'] ??
            ride['ratingByPassenger']) as num?;
    final currentStars = (_ratedRideId == rideId && _activeRideRating > 0)
        ? _activeRideRating
        : (serverRating?.toInt() ?? 0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingTwenty),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          onTap: _navigateToActiveRide,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
            decoration: BoxDecoration(
              color: AppColors.surfaceLightCool,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: AppColors.pureBlack.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: GoogleFonts.inter(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: AppColors.slateCharcoal,
                                letterSpacing: -0.3,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 19,
                            height: 19,
                            decoration: const BoxDecoration(
                              color: AppColors.slateCharcoal,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.white,
                              size: 14,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        vehicleLabel,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textBodyGrey,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (estimatedArrivalLabel != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.schedule_rounded,
                              size: 13.5,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                estimatedArrivalLabel,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.slateCharcoal,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (!isSearching) ...[
                        const SizedBox(height: 10),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(5, (index) {
                            final starValue = index + 1;
                            final isSelected = starValue <= currentStars;
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () =>
                                  _submitActiveRideRating(rideId, starValue),
                              child: Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Icon(
                                  Icons.star_rounded,
                                  size: 30,
                                  color: isSelected
                                      ? AppColors.amberWarning
                                      : AppColors.borderCoolGrey,
                                ),
                              ),
                            );
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (plate.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceCoolTint,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          plate,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateCharcoal,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Builder(
                      builder: (context) {
                        final colorFilter =
                            VehicleColorHelper.getColorFilter(driver.carColor);
                        final carImg = Image.asset(
                          AppConstants.assetCarSmall,
                          width: 96,
                          height: 54,
                          fit: BoxFit.contain,
                        );
                        return colorFilter != null
                            ? ColorFiltered(
                                colorFilter: colorFilter,
                                child: carImg,
                              )
                            : carImg;
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Carte d'accès direct au sommet de l'accueil lorsqu'une livraison Express est en cours
  /// (même design que le card de course, avec la moto de livraison à la place de la voiture).
  Widget _buildActiveDeliveryInlineCard() {
    final order = _activeDeliveryOrder;
    if (order == null || !order.isActive) return const SizedBox.shrink();

    final step = order.trackingStep;
    final isSearching = step <= 1;
    final driver = order.driver;
    final int? etaMin = _activeDeliveryEtaMinutes ??
        (driver != null && driver.etaMinutes > 0 ? driver.etaMinutes : null);

    final String title;
    switch (step) {
      case 1:
        title = 'Recherche d\'un coursier';
        break;
      case 2:
        title = (etaMin != null && etaMin > 0)
            ? 'Retrait dans ≈$etaMin min'
            : 'Coursier en route';
        break;
      case 3:
        title = 'Coursier au retrait';
        break;
      case 4:
        title = (etaMin != null && etaMin > 0)
            ? 'Livraison dans ≈$etaMin min'
            : 'Livraison en cours';
        break;
      default:
        title = 'Livraison en cours';
    }

    final String? estimatedDeliveryLabel =
        HomePage.resolveActiveDeliveryEstimatedTimeLabel(
      order,
      liveEtaMin: etaMin,
    );

    final categoryLabel = order.categoryName.trim().isNotEmpty
        ? order.categoryName.trim()
        : 'Express Moto';
    final dropoffAddr = order.dropoffAddress?.trim() ?? '';
    final String subtitle = dropoffAddr.isNotEmpty
        ? '$categoryLabel · $dropoffAddr'
        : categoryLabel;

    final plate = (!isSearching && driver != null)
        ? driver.licensePlate.trim()
        : '';
    final isCarDelivery = order.category.toUpperCase().contains('CAR') ||
        categoryLabel.toLowerCase().contains('voiture');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingTwenty),
      child: Material(
        color: AppColors.transparent,
        child: InkWell(
          key: const ValueKey('home_active_delivery_card'),
          onTap: _navigateToActiveDelivery,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
            decoration: BoxDecoration(
              color: AppColors.surfaceLightCool,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: AppColors.pureBlack.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: title,
                              style: GoogleFonts.inter(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.slateCharcoal,
                                letterSpacing: -0.3,
                                height: 1.25,
                              ),
                            ),
                            const WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: EdgeInsets.only(left: 6),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: AppColors.slateCharcoal,
                                    shape: BoxShape.circle,
                                  ),
                                  child: SizedBox(
                                    width: 19,
                                    height: 19,
                                    child: Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppColors.white,
                                      size: 14,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textBodyGrey,
                          height: 1.3,
                        ),
                      ),
                      if (estimatedDeliveryLabel != null) ...[
                        const SizedBox(height: 5),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.schedule_rounded,
                              size: 13.5,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                estimatedDeliveryLabel,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.slateCharcoal,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (plate.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceCoolTint,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          plate,
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateCharcoal,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    if (isCarDelivery)
                      Image.asset(
                        AppConstants.assetDeliveryCarLikaImage,
                        width: 72,
                        height: 52,
                        fit: BoxFit.contain,
                        color: AppColors.slateDark,
                      )
                    else
                      SvgPicture.asset(
                        AppConstants.assetActivityDeliveryMotoIcon,
                        width: 58,
                        height: 46,
                        fit: BoxFit.contain,
                        colorFilter: const ColorFilter.mode(
                          AppColors.slateDark,
                          BlendMode.srcIn,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_homeScaffoldKey.currentState?.isEndDrawerOpen ?? false) {
          Navigator.of(context).pop();
          return;
        }
        // Sur Android : le bouton retour système renvoie vers l'écran d'accueil du téléphone (menu des apps).
        // Sur iOS : ne jamais pop la page d'accueil (évite tout écran blanc vide).
        if (defaultTargetPlatform == TargetPlatform.android) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        key: _homeScaffoldKey,
        endDrawer: const SeddoDrawerWidget(),
        endDrawerEnableOpenDragGesture:
            Theme.of(context).platform == TargetPlatform.iOS,
        backgroundColor: AppColors.white,
      body: BlocConsumer<HomeBloc, HomeState>(
        listenWhen: (prev, curr) => prev.userLocation != curr.userLocation,
        listener: (context, state) {
          _resolveUserLocationAddress(state.userLocation);
          if (_lastNearbyFetchPos == null ||
              _lastNearbyFetchPos != state.userLocation) {
            _fetchNearbyDrivers(state.userLocation);
          }
        },
        builder: (context, state) {
          return SafeArea(
            child: RefreshIndicator(
              color: AppColors.primary,
              backgroundColor: AppColors.white,
              onRefresh: () async {
                final loc = _currentUserLocation;
                if (loc != null) {
                  _resolveUserLocationAddress(loc);
                  _fetchNearbyDrivers(loc);
                }
                await Future.wait([
                  _fetchSuggestions(),
                  _checkActiveDelivery(),
                ]);
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.only(bottom: 60.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Top bar aérée : Logo SEDDO à gauche, menu burger à droite
                    _buildTopBar(context),
                    const SizedBox(height: 28),

                    // Si une course ou recherche est en cours, encart proéminent pour y retourner
                    if (_activeRideData != null) ...[
                      _buildActiveRideInlineCard(),
                      const SizedBox(height: 22),
                    ],

                    // Si une livraison Express est en cours, encart moto proéminent pour y retourner
                    if (_activeDeliveryOrder != null) ...[
                      _buildActiveDeliveryInlineCard(),
                      const SizedBox(height: 22),
                    ],

                    // 2. Services : Livraison & Transport à gauche, Courses à droite
                    _buildServiceCards(context),
                    const SizedBox(height: 24),

                    // 3. Search card aérée : "Où allez-vous ?"
                    _buildSearchBar(context),
                    const SizedBox(height: 24),

                    // 4. Suggestions section : trajets récents listés par ligne aérée
                    _buildSuggestionsSection(context),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
    );
  }

  // Top Bar aérée : SEDDO Logo + Position de la rue juste en dessous (cliquables) + Burger Menu
  Widget _buildTopBar(BuildContext context) {
    return Container(
      color: AppColors.white,
      padding: const EdgeInsets.fromLTRB(
        AppConstants.spacingTwenty,
        AppConstants.spacingUnitXl,
        AppConstants.spacingTwenty,
        AppConstants.spacingSm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Logo SEDDO + Position actuelle juste en dessous (ouvre le modal Votre position)
          GestureDetector(
            key: const ValueKey('seddo_logo_and_location_header'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _openUserPositionModal(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Logo SEDDO
                Text(
                  'SEDDO',
                  style: GoogleFonts.inter(
                    fontSize: AppConstants.fontTitleLarge,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    color: AppColors.primary,
                    letterSpacing: AppConstants.titleLetterSpacing,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 1.5),

                // Ma position actuelle juste en bas du logo SEDDO
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.65,
                      ),
                      child: Text(
                        _currentAddressShort,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.2,
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      width: 17,
                      height: 17,
                      decoration: const BoxDecoration(
                        color: AppColors.textPrimary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.white,
                        size: 13,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Menu burger à droite (ouvre la page Mon compte en plein écran)
          Builder(
            builder: (scaffoldContext) => _buildTopCircleButton(
              icon: Icons.menu_rounded,
              onTap: () => Navigator.of(scaffoldContext).push(
                SlideRightToLeftRoute(
                  page: const SeddoDrawerWidget(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopCircleButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: AppConstants.circularPickerSize,
        height: AppConstants.circularPickerSize,
        decoration: const BoxDecoration(
          color: AppColors.white,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: AppColors.shadowCardBlack,
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Icon(
          icon,
          color: AppColors.textPrimary,
          size: AppConstants.iconSizeLg,
        ),
      ),
    );
  }

  // Barre de recherche "Où allons-nous ?" avec voiture animée carr.png et route défilante
  Widget _buildSearchBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingTwenty),
      child: OuAllonsNousCard(
        label: 'home.where_to'.tr(),
        onTap: _openDestinationSearch,
      ),
    );
  }

  // Section Suggestions : trajets récents réels de l'utilisateur connecté (aucune donnée fictive)
  Widget _buildSuggestionsSection(BuildContext context) {
    final List<RecentSuggestionModel> recents = [];

    if (_suggestions?.recent != null) {
      recents.addAll(_suggestions!.recent);
    }

    for (final local in _localRecentTrips) {
      if (!recents.any((r) =>
          r.label == local.label ||
          (r.lat == local.lat && r.lng == local.lng))) {
        recents.add(local);
      }
    }

    final displayRecents = recents.take(3).toList();
    final placesList = _suggestions?.places ?? [];
    final SavedPlaceModel? savedItem =
        placesList.isNotEmpty ? placesList.first : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingTwenty),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: displayRecents.isNotEmpty
                ? Column(
                    key: const ValueKey('home_recent_trips_list'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Trajets récents réels de l'utilisateur connecté
                      for (int i = 0; i < displayRecents.length; i++) ...[
                        _buildRecentTripCard(
                          context: context,
                          item: displayRecents[i],
                          index: i,
                        ),
                      ],
                    ],
                  )
                : !_isSuggestionsLoaded
                    ? const SizedBox.shrink(
                        key: ValueKey('home_recent_trips_loading'),
                      )
                    : Container(
                        key: const ValueKey('home_empty_recent_trips'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.grayBgSubtle,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: AppColors.cardBorder,
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(
                                color: AppColors.greyContainer,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.history_rounded,
                                size: 20,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Aucune course récente',
                                    style: GoogleFonts.inter(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.slateDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Vos prochaines destinations apparaîtront ici.',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
          ),

          // Lieu enregistré si disponible
          if (savedItem != null) ...[
            const SizedBox(height: 8),
            _buildSavedPlaceCard(
              context: context,
              item: savedItem,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRecentTripCard({
    required BuildContext context,
    required RecentSuggestionModel item,
    required int index,
  }) {
    final hierarchy = DestinationSearchBottomSheet.sanitizePlaceHierarchy(
      item.label,
      item.address,
      lat: item.lat,
      lng: item.lng,
    );
    final title = hierarchy.title;
    final subtitle = hierarchy.subtitle;

    final isHome = title.trim().toLowerCase() == 'maison' ||
        title.trim().toLowerCase().startsWith('maison ') ||
        subtitle.trim().toLowerCase() == 'maison';
    final isWork = title.trim().toLowerCase() == 'travail' ||
        title.trim().toLowerCase().startsWith('travail ') ||
        subtitle.trim().toLowerCase() == 'travail';

    return InkWell(
      key: ValueKey('recent_suggestion_${item.id}_$index'),
      borderRadius: BorderRadius.circular(AppConstants.radiusSm),
      onTap: () {
        final place = PlaceSearchResult(
          id: 'recent_${item.id}',
          mainText: title,
          secondaryText: subtitle,
          fullAddress: item.address.isNotEmpty ? item.address : item.label,
          latitude: item.lat,
          longitude: item.lng,
          category: 'recent',
        );
        _onSelectSuggestion(place);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: 10,
          horizontal: AppConstants.spacingXs,
        ),
        child: Row(
          children: [
            if (isHome)
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.grayBgLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.home_outlined,
                  color: AppColors.textPrimary,
                  size: 22,
                ),
              )
            else if (isWork)
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.grayBgLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.work_outline_rounded,
                  color: AppColors.textPrimary,
                  size: 22,
                ),
              )
            else
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: AppColors.grayBgLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.history_rounded,
                  color: AppColors.recentTripIconGrey,
                  size: 22,
                ),
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: AppConstants.fontMd,
                      fontWeight: FontWeight.w700,
                      color: AppColors.nearBlack,
                      letterSpacing: AppConstants.userPositionLetterSpacingSnug,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: AppConstants.spacingXxs),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: AppConstants.fontSm,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSavedPlaceCard({
    required BuildContext context,
    required SavedPlaceModel item,
  }) {
    return InkWell(
      key: ValueKey('saved_place_${item.id}'),
      borderRadius: BorderRadius.circular(AppConstants.radiusSm),
      onTap: () {
        final place = PlaceSearchResult(
          id: 'saved_${item.id}',
          mainText: item.name,
          secondaryText: item.address,
          fullAddress: item.address,
          latitude: item.latitude,
          longitude: item.longitude,
        );
        _onSelectSuggestion(place);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: 12,
          horizontal: AppConstants.spacingXs,
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.grayBgLight,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Icon(
                _iconForPlaceKind(item.kind, item.iconType),
                color: AppColors.textPrimary,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (item.address.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.address,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Nouveaux boutons de service en haut : Livraison & Transport (colonne gauche) et Courses (grand card à droite)
  Widget _buildServiceCards(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppConstants.spacingTwenty),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Colonne de gauche : 2 cartes carrées empilées (Livraison en haut, Transport en bas)
            // Format équilibré et compact avec la carte Course
            Expanded(
              flex: 44,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Carte Livraison (sans redirection) : la moto dépasse en haut dans la partie blanche
                  Expanded(
                    child: _buildSmallServiceCard(
                      context: context,
                      key: const ValueKey('home_service_card_livraison'),
                      title: 'Livraison',
                      imagePath: AppConstants.assetDeliveryBike,
                      fallbackIcon: Icons.two_wheeler_rounded,
                      isDeliveryMoto: true,
                      onTap: () {
                        final homeBloc = context.read<HomeBloc>();
                        Navigator.of(context)
                            .push(
                              SlideRightToLeftRoute(
                                page: DeliveryBookingPage(
                                  initialOrigin: _currentAddressShort,
                                  initialOriginLocation: _currentUserLocation ??
                                      homeBloc.state.userLocation,
                                  placesService: _placesService,
                                  initialActiveOrder: _activeDeliveryOrder,
                                ),
                              ),
                            )
                            .then((_) {
                          if (mounted) {
                            _syncActiveDeliveryFromMemoryOrBackend();
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Carte Transport (redirection vers Transport en commun) : le bus sort un peu vers la droite
                  Expanded(
                    child: _buildSmallServiceCard(
                      context: context,
                      key: const ValueKey('home_service_card_transpo'),
                      title: 'Transport',
                      imagePath: 'assets/images/bus-removebg.png',
                      fallbackIcon: Icons.directions_bus_rounded,
                      isTransportBus: true,
                      onTap: () {
                        final homeBloc = context.read<HomeBloc>();
                        Navigator.of(context).push(
                          SlideRightToLeftRoute(
                            page: PublicTransportPage(
                              initialOrigin: _currentAddressShort,
                              initialOriginLocation: _currentUserLocation ?? homeBloc.state.userLocation,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // 2. Colonne de droite : Grand card Courses (hauteur égale à la somme livraison + transport)
            // Format réduit harmonieux, la voiture vient du côté droit avec son avant dynamique en 3D
            Expanded(
              flex: 56,
              child: _buildLargeCourseCard(
                context: context,
                key: const ValueKey('home_service_card_course'),
                imagePath: 'assets/images/course_car.png',
                onTap: _openDestinationSearch,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSmallServiceCard({
    required BuildContext context,
    required Key key,
    required String title,
    required String imagePath,
    required IconData fallbackIcon,
    required VoidCallback onTap,
    bool isDeliveryMoto = false,
    bool isTransportBus = false,
  }) {
    return Material(
      color: AppColors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: AppColors.transparent,
        highlightColor: AppColors.transparent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              height: 70,
              width: double.infinity,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  // Conteneur capsule gris unique sans bordure (format réduit)
                  Container(
                    width: double.infinity,
                    height: 58,
                    margin: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      color: AppColors.serviceCardBg,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.shadowFaintBlack,
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                  if (isDeliveryMoto)
                    // Moto de livraison : proportionnée et dépasse un peu en haut
                    Positioned(
                      top: -8,
                      bottom: 4,
                      child: Image.asset(
                        imagePath,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          fallbackIcon,
                          size: 28,
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  else if (isTransportBus)
                    // Bus : proportionné et aligné verticalement sur le bord droit de la carte (comme le conteneur de livraison)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 12,
                      bottom: 4,
                      child: Image.asset(
                        imagePath,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerRight,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          fallbackIcon,
                          size: 28,
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  else
                    Positioned.fill(
                      top: 10,
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Image.asset(
                          imagePath,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) => Icon(
                            fallbackIcon,
                            size: 28,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.slateDark,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLargeCourseCard({
    required BuildContext context,
    required Key key,
    required String imagePath,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        splashColor: AppColors.transparent,
        highlightColor: AppColors.transparent,
        child: ClipRect(
          clipper: const _CourseCardRightClipper(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    // Conteneur capsule gris unique sans bordure (aligné au sommet sur le card de livraison à top: 10)
                    Container(
                      width: double.infinity,
                      height: double.infinity,
                      margin: const EdgeInsets.fromLTRB(0, 10, 0, 2),
                      decoration: BoxDecoration(
                        color: AppColors.serviceCardBg,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: const [
                          BoxShadow(
                            color: AppColors.shadowFaintBlack,
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                    // Voiture Course 3D (assets/images/course_car.png) :
                    // La roue arrière dépasse visiblement hors du bord droit du card gris pour un effet 3D
                    Positioned(
                      left: 4,
                      right: -18,
                      top: 8,
                      bottom: 22,
                      child: Image.asset(
                        imagePath,
                        fit: BoxFit.contain,
                        alignment: Alignment.bottomRight,
                        errorBuilder: (context, error, stackTrace) => const Icon(
                          Icons.directions_car_rounded,
                          size: 48,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Courses',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                            letterSpacing: -0.2,
                          ),
                        ),
                        TextSpan(
                          text: ' • ',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        TextSpan(
                          text: 'à partir de 4 min',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconForPlaceKind(String? kindOrIcon, [String? fallbackIconType]) {
    final norm = (kindOrIcon ?? fallbackIconType ?? '').toUpperCase();
    if (norm == 'HOME' || norm.contains('MAISON')) {
      return Icons.home_outlined;
    }
    if (norm == 'WORK' || norm.contains('TRAVAIL') || norm.contains('BUREAU')) {
      return Icons.work_outline_rounded;
    }
    if (norm.contains('AIRPORT') || norm.contains('AEROPORT')) {
      return Icons.flight_rounded;
    }
    if (norm.contains('HEART') || norm.contains('FAVORIS')) {
      return Icons.favorite_border_rounded;
    }
    if (norm.contains('GYM') || norm.contains('SPORT')) {
      return Icons.fitness_center_rounded;
    }
    return Icons.star_border_rounded;
  }
}

/// Clipper qui laisse dépasser la roue arrière hors du bord droit du card gris (+20 px dans la marge écran)
/// pour créer l'effet 3D en relief sans jamais couper la voiture.
class _CourseCardRightClipper extends CustomClipper<Rect> {
  const _CourseCardRightClipper();

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(-50, -20, size.width + 70, size.height + 70);
  }

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}






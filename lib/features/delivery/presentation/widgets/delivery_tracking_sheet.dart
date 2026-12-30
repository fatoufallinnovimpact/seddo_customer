import 'dart:async';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:seddo/core/navigation/slide_page_route.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_call_courier_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_order_summary_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_update_order_modal.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/models/ride_share_result_model.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/features/ride/presentation/pages/driver_chat_page.dart';
import 'package:seddo/features/ride/presentation/pages/shared_ride_tracking_page.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';
import 'package:seddo/features/ride/presentation/widgets/ride_share_modal.dart';
import 'package:seddo/features/safety/data/services/safety_service.dart';
import 'package:seddo/core/utils/app_constants.dart';

/// Modal / Feuille inférieure de suivi en direct de la livraison (Images 1, 2 & 3)
class DeliveryTrackingSheet extends StatefulWidget {
  final String pickupAddress;
  final String destinationAddress;
  final List<RideStopQuoteModel> stops;
  final String pickupPhone;
  final String destinationPhone;
  final DeliveryAddressDetails? pickupDetails;
  final DeliveryAddressDetails? destinationDetails;
  final int price;
  final String paymentMethod;
  final int initialStep; // 1: Recherche / assignation, 2: Prise en charge en route, etc.
  final bool? isCar;
  final DeliveryOrderModel? order;
  final DriverModel? liveDriver;
  final int? liveEtaMinutes;
  final VoidCallback? onEditAddressDetails;
  final VoidCallback? onShare;
  final Future<RideShareResultModel?> Function({
    String? contactName,
    String? contactPhone,
  })? onShareOrder;
  final VoidCallback? onCallDriver;
  final VoidCallback? onChatDriver;
  final ValueChanged<int>? onRateDriver;
  final VoidCallback? onCancelOrder;
  final Future<DeliveryCancelResultModel?> Function(String reason)?
      onConfirmCancel;
  final VoidCallback? onOpenOrderDetails;
  final ValueChanged<bool>? onCancelledChanged;
  final void Function(
    DeliveryAddressDetails pickup,
    DeliveryAddressDetails destination,
  )? onDetailsUpdated;

  const DeliveryTrackingSheet({
    super.key,
    required this.pickupAddress,
    required this.destinationAddress,
    this.stops = const [],
    required this.pickupPhone,
    required this.destinationPhone,
    this.pickupDetails,
    this.destinationDetails,
    required this.price,
    this.paymentMethod = 'Espèces',
    this.initialStep = 1,
    this.isCar,
    this.order,
    this.liveDriver,
    this.liveEtaMinutes,
    this.onEditAddressDetails,
    this.onShare,
    this.onShareOrder,
    this.onCallDriver,
    this.onChatDriver,
    this.onRateDriver,
    this.onCancelOrder,
    this.onConfirmCancel,
    this.onOpenOrderDetails,
    this.onCancelledChanged,
    this.onDetailsUpdated,
  });

  @override
  State<DeliveryTrackingSheet> createState() => _DeliveryTrackingSheetState();
}

class _DeliveryTrackingSheetState extends State<DeliveryTrackingSheet>
    with TickerProviderStateMixin {
  late int _currentStep;
  bool _showMyPosition = true;
  Timer? _stepSimulationTimer;
  late final AnimationController _radarPulseController;
  late final Animation<double> _radarPulseAnimation;
  late final AnimationController _activePingController;

  // État d'annulation de la commande (Images 1, 2 & 3)
  bool _isCancelled = false;
  int _cancelledAtStep = 1;
  DeliveryCancelResultModel? _cancelResult;

  // État du partage de trajet en direct (POST /v1/rides/{id}/share)
  String? _sharedDeliveryUrl;
  String? _sharedDeliveryToken;
  final Set<String> _sharedContactPhones = {};
  bool _isGeneratingShareLink = false;
  String? _selectedCancelReason;
  final TextEditingController _problemDescriptionController =
      TextEditingController();
  bool _hasProblemText = false;
  int _driverRatingSelected = 0;

  static const List<String> _cancelReasons = [
    'Le coursier a demandé d\'annuler la commande',
    'Impossible de joindre le coursier',
    'Attente trop longue',
    'Le coursier s\'est montré impoli',
    'Le coursier ne se déplaçait pas dans ma direction',
    'La cargaison ne rentre pas dans le véhicule',
    'La livraison n\'est plus nécessaire',
  ];

  late DeliveryAddressDetails _currentPickupDetails;
  late DeliveryAddressDetails _currentDestinationDetails;

  // Compteur de recherche de coursier
  int _searchElapsedSeconds = 0;
  Timer? _searchCounterTimer;

  // Données du coursier par défaut (fallback uniquement en mode démo sans commande backend)
  static const DriverModel _fallbackCourierDriver = DriverModel(
    id: 'courier_seddo',
    name: 'Coursier Seddo',
    phone: '',
    rating: 0.0,
    totalRides: 0,
    carModel: 'Express Moto',
    carColor: '',
    licensePlate: '',
    rideType: RideType.eco,
    currentLocation: LatLng(14.7167, -17.4677),
    etaMinutes: 4,
    distanceKm: 1.2,
  );

  DriverModel get _courierDriver =>
      widget.liveDriver ?? widget.order?.driver ?? _fallbackCourierDriver;

  String get _driverName {
    final raw = _courierDriver.name.trim();
    if (raw.isEmpty || raw.toLowerCase() == 'chauffeur seddo') {
      return 'Coursier Seddo';
    }
    return raw;
  }

  String get _driverSubtitle {
    final plate = _courierDriver.licensePlate.trim();
    if (plate.isNotEmpty && plate != 'DK-4582-AB') {
      return plate;
    }
    final catName = widget.order?.categoryName.trim() ?? '';
    if (catName.isNotEmpty) return catName;
    return _isCarDelivery ? 'Express Voiture' : 'Express Moto';
  }

  double get _driverRating => _courierDriver.rating.clamp(0.0, 5.0);

  String _ratingLabelFor(double rating) {
    if (rating <= 0) return 'Nouveau';
    if (rating >= 4.5) return 'Excellent';
    if (rating >= 3.8) return 'Très bien';
    if (rating >= 2.8) return 'Bien';
    if (rating >= 1.8) return 'Passable';
    return 'Décevant';
  }

  @override
  void initState() {
    super.initState();
    _syncFromOrder(initial: true);

    _radarPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _radarPulseAnimation = Tween<double>(begin: 1.0, end: 0.35).animate(
      CurvedAnimation(
        parent: _radarPulseController,
        curve: Curves.easeInOut,
      ),
    );
    _activePingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
    final isTestEnv = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
    if (!isTestEnv) {
      _radarPulseController.repeat(reverse: true);
      _activePingController.repeat();
    }

    _currentPickupDetails = widget.pickupDetails ??
        DeliveryAddressDetails(
          address: widget.pickupAddress,
          contactPhone: widget.pickupPhone,
        );

    _currentDestinationDetails = widget.destinationDetails ??
        DeliveryAddressDetails(
          address: widget.destinationAddress,
          contactPhone: widget.destinationPhone,
        );

    // En mode connecté au backend (widget.order != null) : AUCUNE simulation locale,
    // le passage d'étape (acceptation, arrivée, livraison, annulation) est géré 100 % par WebSocket.
    if (_currentStep == 1 && !_isCancelled) {
      _startSearchStopwatch();
      if (widget.order == null) {
        _stepSimulationTimer = Timer(const Duration(seconds: 4), () {
          if (mounted) {
            _searchCounterTimer?.cancel();
            setState(() {
              _currentStep = 2;
            });
          }
        });
      }
    }
  }

  void _startSearchStopwatch() {
    _searchCounterTimer?.cancel();
    if (widget.order?.createdAt != null) {
      final elapsed =
          DateTime.now().difference(widget.order!.createdAt!).inSeconds;
      _searchElapsedSeconds = elapsed > 0 ? elapsed : 0;
    }
    _searchCounterTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted && _currentStep == 1 && !_isCancelled) {
        setState(() {
          _searchElapsedSeconds++;
        });
      } else {
        timer.cancel();
      }
    });
  }

  void _syncFromOrder({bool initial = false}) {
    final order = widget.order;
    if (order == null) {
      if (initial) {
        _currentStep = widget.initialStep;
      }
      return;
    }
    final nextStep = order.trackingStep;
    final nextCancelled = order.isCancelled;
    final isNoDriverOrCleared = order.isNoDriver ||
        order.status.toUpperCase().trim() == 'EXPIRED' ||
        order.driver == null;
    if (initial) {
      _currentStep = nextStep;
      _isCancelled = nextCancelled;
      if (nextCancelled) {
        _cancelledAtStep = isNoDriverOrCleared ? 1 : nextStep;
      }
    } else if (nextStep != _currentStep || nextCancelled != _isCancelled) {
      final becameCancelled = nextCancelled && !_isCancelled;
      setState(() {
        if (becameCancelled) {
          _cancelledAtStep = isNoDriverOrCleared ? 1 : _currentStep;
        } else if (!nextCancelled) {
          _cancelledAtStep = 1;
        }
        _currentStep = nextStep;
        _isCancelled = nextCancelled;
      });
      if (becameCancelled) {
        widget.onCancelledChanged?.call(true);
      } else if (!nextCancelled) {
        widget.onCancelledChanged?.call(false);
      }
      if (_currentStep >= 2 || _isCancelled) {
        _searchCounterTimer?.cancel();
        _stepSimulationTimer?.cancel();
      } else if (_currentStep == 1 && !_isCancelled) {
        _startSearchStopwatch();
      }
    }
  }

  @override
  void didUpdateWidget(covariant DeliveryTrackingSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.order != oldWidget.order ||
        widget.liveDriver != oldWidget.liveDriver) {
      _syncFromOrder();
    }
    if (widget.pickupDetails != null &&
        widget.pickupDetails != oldWidget.pickupDetails) {
      _currentPickupDetails = widget.pickupDetails!;
    }
    if (widget.destinationDetails != null &&
        widget.destinationDetails != oldWidget.destinationDetails) {
      _currentDestinationDetails = widget.destinationDetails!;
    }
  }

  @override
  void dispose() {
    _radarPulseController.dispose();
    _activePingController.dispose();
    _stepSimulationTimer?.cancel();
    _searchCounterTimer?.cancel();
    _problemDescriptionController.dispose();
    super.dispose();
  }

  /// Détermine si la commande de livraison concerne une voiture (Express Voiture) ou une moto.
  bool get _isCarDelivery {
    final order = widget.order;
    if (order != null) {
      final cat = order.category.toUpperCase();
      final catName = order.categoryName.toLowerCase();
      if (cat.contains('CAR') ||
          catName.contains('voiture') ||
          catName.contains('car')) {
        return true;
      }
      if (cat.isNotEmpty || catName.isNotEmpty) {
        return false;
      }
    }
    return widget.isCar ?? false;
  }

  /// Convertit l'étape métier (`_currentStep`: 1..5) vers l'étape visuelle du stepper :
  /// 1: Validé | 2: Recherche | 3: Collecte | 4: En route | 5: Livré
  int _visualStepFor(int trackingStep) {
    if (trackingStep <= 1) return 2; // Commande validée -> Recherche active (25%)
    if (trackingStep <= 3) return 3; // Coursier assigné / arrivé -> Collecte active (50%)
    if (trackingStep == 4) return 4; // Colis récupéré -> En route active (75%)
    return 5; // Livré (100%)
  }

  String _formatElapsed(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String get _pickupLimitTime {
    final backendPickupBy = widget.order?.pickupBy;
    if (backendPickupBy != null) {
      return DateFormat('HH:mm').format(backendPickupBy.toLocal());
    }
    final now = DateTime.now();
    final limit = now.add(const Duration(minutes: 30));
    return DateFormat('HH:mm').format(limit);
  }

  int get _effectiveCancelFee =>
      _cancelResult?.cancelFee ?? widget.order?.cancelFee ?? 0;

  int get _effectiveOrderPrice =>
      (widget.order?.price ?? 0) > 0 ? widget.order!.price : widget.price;

  String get _effectiveServiceClass {
    final name = widget.order?.categoryName.trim() ?? '';
    return name.isNotEmpty ? name : 'Express Moto';
  }

  Widget _buildPaymentMethodIcon() {
    final raw = '${widget.order?.payment.method ?? ''} ${widget.paymentMethod}'
        .toUpperCase();
    if (raw.contains('WAVE')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          AppConstants.assetWaveLogo,
          width: 32,
          height: 32,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(
            Icons.account_balance_wallet_outlined,
            color: AppColors.slateDark,
            size: 26,
          ),
        ),
      );
    }
    if (raw.contains('ORANGE') || raw.contains('OM')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          AppConstants.assetOrangeMoneyLogo,
          width: 32,
          height: 32,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(
            Icons.account_balance_wallet_outlined,
            color: AppColors.slateDark,
            size: 26,
          ),
        ),
      );
    }
    return Image.asset(
      AppConstants.assetCashLogo,
      width: 32,
      height: 24,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const Icon(
        Icons.payments_outlined,
        color: AppColors.greenVibrant,
        size: 26,
      ),
    );
  }

  String get _liveStatusHeadline {
    final eta = widget.liveEtaMinutes ??
        (_courierDriver.etaMinutes > 0 ? _courierDriver.etaMinutes : 4);
    switch (_currentStep) {
      case 1:
        return 'Recherche d\'un coursier';
      case 2:
        return 'Prise en charge dans ≈$eta min';
      case 3:
        return 'Le coursier est arrivé au retrait';
      case 4:
        return 'Colis récupéré · livraison ≈$eta min';
      case 5:
        return 'Livraison terminée';
      default:
        return 'Recherche d\'un coursier';
    }
  }

  List<RideStopQuoteModel> get _effectiveStops {
    if (widget.order != null && widget.order!.stops.isNotEmpty) {
      return widget.order!.stops;
    }
    return widget.stops;
  }

  void _openOrderSummary() {
    widget.onOpenOrderDetails?.call();
    DeliveryOrderSummaryModal.show(
      context,
      price: _effectiveOrderPrice,
      paymentMethod: widget.paymentMethod,
      serviceClass: _effectiveServiceClass,
      orderDate: widget.order?.createdAt?.toLocal() ?? DateTime.now(),
      order: widget.order,
      stops: _effectiveStops,
      pickupAddress: _currentPickupDetails.address.isNotEmpty
          ? _currentPickupDetails.address
          : widget.pickupAddress,
      destinationAddress: _currentDestinationDetails.address.isNotEmpty
          ? _currentDestinationDetails.address
          : widget.destinationAddress,
    );
  }

  Future<void> _openUpdateOrderModal() async {
    widget.onEditAddressDetails?.call();
    final result = await DeliveryUpdateOrderModal.show(
      context,
      pickupAddress: widget.pickupAddress,
      destinationAddress: widget.destinationAddress,
      stops: _effectiveStops,
      initialPickupDetails: _currentPickupDetails,
      initialDestinationDetails: _currentDestinationDetails,
    );

    if (result != null && mounted) {
      setState(() {
        _currentPickupDetails = result.pickupDetails;
        _currentDestinationDetails = result.destinationDetails;
      });
      widget.onDetailsUpdated?.call(
        result.pickupDetails,
        result.destinationDetails,
      );
    }
  }

  String get _effectiveOrderId {
    final widgetId = widget.order?.id.trim() ?? '';
    if (widgetId.isNotEmpty) return widgetId;
    return DeliveryService.lastCreatedOrder?.id.trim() ?? '';
  }

  void _handleCallCourier() {
    widget.onCallDriver?.call();
    DeliveryCallCourierModal.show(
      context,
      driver: _courierDriver,
      rideId: _effectiveOrderId.isNotEmpty ? _effectiveOrderId : null,
    );
  }

  void _handleChatCourier() {
    widget.onChatDriver?.call();
    final orderId = _effectiveOrderId;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DriverChatPage(
          driver: _courierDriver,
          rideId: orderId.isNotEmpty ? orderId : null,
          leaveRoomOnDispose: false,
        ),
      ),
    );
  }

  void _handleCancelOrder() {
    // Capturer l'étape courante au moment où l'utilisateur ouvre le modal
    final stepAtOpen = _currentStep;
    bool isSubmittingCancel = false;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          decoration: const BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).padding.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Annuler',
                style: GoogleFonts.inter(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: AppColors.slateDark,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Voulez-vous vraiment annuler ?',
                style: GoogleFonts.inter(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralIconGrey,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton(
                  onPressed: isSubmittingCancel
                      ? null
                      : () async {
                          final reason = _selectedCancelReason ??
                              'La livraison n\'est plus nécessaire';
                          if (widget.onConfirmCancel != null &&
                              widget.order?.id.isNotEmpty == true) {
                            setModalState(() => isSubmittingCancel = true);
                            try {
                              final cancelRes =
                                  await widget.onConfirmCancel!(reason);
                              if (ctx.mounted) {
                                Navigator.of(ctx).pop();
                              }
                              _stepSimulationTimer?.cancel();
                              _searchCounterTimer?.cancel();
                              if (mounted) {
                                setState(() {
                                  _cancelResult = cancelRes;
                                  _isCancelled = true;
                                  _cancelledAtStep = stepAtOpen;
                                });
                                widget.onCancelledChanged?.call(true);
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                Navigator.of(ctx).pop();
                              }
                              if (mounted) {
                                final msg = ApiErrorLocalizer.localizeMessage(
                                  e.toString(),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      msg.isNotEmpty
                                          ? msg
                                          : 'Impossible d\'annuler la livraison.',
                                      style: GoogleFonts.inter(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    backgroundColor: AppColors.errorRed,
                                    behavior: SnackBarBehavior.floating,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                );
                              }
                            }
                            return;
                          }

                          Navigator.of(ctx).pop();
                          _stepSimulationTimer?.cancel();
                          _searchCounterTimer?.cancel();
                          setState(() {
                            _isCancelled = true;
                            _cancelledAtStep = stepAtOpen;
                          });
                          widget.onCancelledChanged?.call(true);
                        },
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(
                      color: AppColors.slateBorder,
                      width: 1.2,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: isSubmittingCancel
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColors.slateDark,
                          ),
                        )
                      : Text(
                          'Annuler la commande',
                          style: GoogleFonts.inter(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed:
                      isSubmittingCancel ? null : () => Navigator.of(ctx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    'Fermer',
                    style: GoogleFonts.inter(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleShare() async {
    if (_isGeneratingShareLink) return;
    widget.onShare?.call();

    final orderId = _effectiveOrderId;
    if (orderId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Impossible de générer le lien de suivi pour cette livraison.',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600),
            ),
            backgroundColor: AppColors.errorRed,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    setState(() => _isGeneratingShareLink = true);

    String? shareUrl = _sharedDeliveryUrl;
    String? token = _sharedDeliveryToken;

    try {
      final result = widget.onShareOrder != null
          ? await widget.onShareOrder!()
          : await RideService().shareRide(orderId);
      if (result != null && result.url.isNotEmpty) {
        shareUrl = result.url;
        token = result.token;
        _sharedDeliveryUrl = shareUrl;
        _sharedDeliveryToken = token;
      }
    } catch (_) {} finally {
      if (mounted) {
        setState(() => _isGeneratingShareLink = false);
      }
    }

    if (!mounted) return;

    if (shareUrl == null || shareUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Impossible de générer le lien de suivi. Vérifiez votre connexion et réessayez.',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          backgroundColor: AppColors.errorRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final resolvedShareUrl = shareUrl;
    final resolvedToken = token;
    final isDriverAssigned = _currentStep >= 2;
    final shareText = isDriverAssigned
        ? 'Suis ma livraison Seddo en direct vers ${widget.destinationAddress} avec $_driverName : $resolvedShareUrl'
        : 'Suis ma livraison Seddo en direct (${widget.pickupAddress} → ${widget.destinationAddress}) : $resolvedShareUrl';

    final trustedContacts = SafetyService.memoryCachedContacts ?? const [];
    final pickupLoc = widget.order?.pickupLocation ??
        _currentPickupDetails.location ??
        const LatLng(14.7167, -17.4677);
    final dropoffLoc = widget.order?.dropoffLocation ??
        _currentDestinationDetails.location ??
        const LatLng(14.7449, -17.5107);
    final eta = widget.liveEtaMinutes ??
        (_courierDriver.etaMinutes > 0 ? _courierDriver.etaMinutes : 10);

    final outcome = await RideShareModal.show(
      context,
      shareUrl: resolvedShareUrl,
      shareText: shareText,
      trustedContacts: trustedContacts,
      alreadySharedPhones: _sharedContactPhones,
      onShareToContactsInBackground: (names, phones) async {
        try {
          final res = widget.onShareOrder != null
              ? await widget.onShareOrder!(
                  contactName: names.join(', '),
                  contactPhone: phones.join(', '),
                )
              : await RideService().shareRide(
                  orderId,
                  contactName: names.join(', '),
                  contactPhone: phones.join(', '),
                );
          if (res != null && res.url.isNotEmpty && mounted) {
            setState(() {
              _sharedDeliveryUrl = res.url;
              _sharedDeliveryToken = res.token;
            });
          }
        } catch (_) {}
      },
      onPreviewWeb: () {
        if (!mounted) return;
        Navigator.of(context).push(
          SlideRightToLeftRoute(
            page: SharedRideTrackingPage(
              departure: PlaceSearchResult(
                id: 'delivery_pickup_$orderId',
                mainText: widget.pickupAddress,
                secondaryText: '',
                fullAddress: widget.pickupAddress,
                latitude: pickupLoc.latitude,
                longitude: pickupLoc.longitude,
              ),
              destination: PlaceSearchResult(
                id: 'delivery_dropoff_$orderId',
                mainText: widget.destinationAddress,
                secondaryText: '',
                fullAddress: widget.destinationAddress,
                latitude: dropoffLoc.latitude,
                longitude: dropoffLoc.longitude,
              ),
              driver: _courierDriver,
              polylinePoints: widget.order?.plannedPolylinePoints ?? const [],
              etaText: '$eta min',
              rideId: orderId,
              shareUrl: resolvedShareUrl,
              token: resolvedToken,
            ),
          ),
        );
      },
    );

    if (outcome != null && outcome.shared && mounted) {
      setState(() {
        for (final phone in outcome.contactPhones) {
          final clean = phone.trim();
          if (clean.isNotEmpty) {
            _sharedContactPhones.add(clean);
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isCancelled) {
      return _buildCancelledOrderView(context);
    }

    final isDriverAssigned = _currentStep >= 2;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.32, 1.0],
          colors: [
            AppColors.white,
            AppColors.safetyScaffoldBg,
            AppColors.safetyScaffoldBg,
          ],
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowMarker,
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Poignée supérieure de glissement
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 10),
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: AppColors.slateBorder,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),

          // 1. EN-TÊTE & CHRONO (design palette #FB5B00)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        _liveStatusHeadline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    if (!isDriverAssigned) ...[
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppColors.deliveryTrackerGradientStart,
                              AppColors.primary,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: const [
                            BoxShadow(
                              color: AppColors.primaryGlow25,
                              blurRadius: 12,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SvgPicture.asset(
                              AppConstants.assetDeliveryTrackerTimerIcon,
                              width: 15,
                              height: 15,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _formatElapsed(_searchElapsedSeconds),
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.white,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                if (!isDriverAssigned) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          'Nous recherchons un coursier à proximité',
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                            color: AppColors.slateMuted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FadeTransition(
                        opacity: _radarPulseAnimation,
                        child: SvgPicture.asset(
                          AppConstants.assetDeliveryTrackerRadarIcon,
                          width: 18,
                          height: 18,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          // 2. BARRE DE PROGRESSION (5 ÉTAPES : Validé, Recherche, Collecte, En route, Livré)
          _buildDeliveryStepper(),

          const SizedBox(height: 22),

          // 3. BOUTONS D'ACTION (Détails & Partager en recherche, ou carte Chauffeur + actions + étoiles)
          if (!isDriverAssigned)
            _buildInitialActionButtons()
          else
            _buildDriverActionButtons(),

          const SizedBox(height: 16),

          // Carte blanche regroupant localisation, paiement, résumé et adresses
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppColors.deliveryTrackerActionBorder,
                width: 1,
              ),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.shadowVerySoftBlack,
                  blurRadius: 10,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Switch "Montrer au coursier où je me trouve"
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.near_me_rounded,
                        color: AppColors.privacyLocationBlueIcon,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Montrer au coursier où je me trouve',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      CupertinoSwitch(
                        value: _showMyPosition,
                        activeTrackColor: AppColors.privacyLocationBlueIcon,
                        onChanged: (val) {
                          setState(() => _showMyPosition = val);
                        },
                      ),
                    ],
                  ),
                ),

                const Divider(
                  height: 1,
                  thickness: 0.8,
                  color: AppColors.slateLightBg,
                ),

                // Modalité de paiement
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      _buildPaymentMethodIcon(),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.paymentMethod,
                              style: GoogleFonts.inter(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Modalité de paiement',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w400,
                                color: AppColors.slateMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '$_effectiveOrderPrice F',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),

                const Divider(
                  height: 1,
                  thickness: 0.8,
                  color: AppColors.slateLightBg,
                ),

                // Ligne "Détails de la commande" (Image 3)
                InkWell(
                  onTap: _openOrderSummary,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: AppColors.slateMuted,
                          size: 22,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Détails de la commande',
                                style: GoogleFonts.inter(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.order?.code != null &&
                                        widget.order!.code!.trim().isNotEmpty
                                    ? '$_effectiveServiceClass · $_effectiveOrderPrice F · Code ${widget.order!.code!.trim()}'
                                    : '$_effectiveServiceClass · $_effectiveOrderPrice F',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w400,
                                  color: AppColors.slateMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          color: AppColors.neutralPlaceholder,
                          size: 22,
                        ),
                      ],
                    ),
                  ),
                ),

                // Section Expéditeur
                _buildAddressSection(
                  sectionTitle: 'Expéditeur',
                  phone: _currentPickupDetails.contactPhone.isNotEmpty
                      ? _currentPickupDetails.contactPhone
                      : widget.pickupPhone,
                  address: _currentPickupDetails.address.isNotEmpty
                      ? _currentPickupDetails.address
                      : widget.pickupAddress,
                  isPickup: true,
                ),

                // Arrêts intermédiaires (entre Expéditeur et Destinataire)
                if (_effectiveStops.isNotEmpty)
                  _buildIntermediateStopsSection(
                    stops: _effectiveStops,
                    keyPrefix: 'delivery_tracking_stop',
                  ),

                // Section Destinataire
                _buildAddressSection(
                  sectionTitle: 'Destinataire',
                  phone: _currentDestinationDetails.contactPhone.isNotEmpty
                      ? _currentDestinationDetails.contactPhone
                      : widget.destinationPhone,
                  address: _currentDestinationDetails.address.isNotEmpty
                      ? _currentDestinationDetails.address
                      : widget.destinationAddress,
                  isPickup: false,
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // Bouton Annuler (masqué une fois le colis récupéré / IN_PROGRESS) ou Terminer si livré
          if (_currentStep == 4)
            SizedBox(height: MediaQuery.of(context).padding.bottom + 16)
          else
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                MediaQuery.of(context).padding.bottom + 16,
              ),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: _currentStep >= 5
                    ? ElevatedButton(
                        onPressed: () => widget.onCancelOrder?.call(),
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
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.white,
                          ),
                        ),
                      )
                    : OutlinedButton(
                        onPressed: _handleCancelOrder,
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(
                              color: AppColors.slateBorder, width: 1.2),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: Text(
                          'Annuler la commande',
                          style: GoogleFonts.inter(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.carTaillight,
                          ),
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  // --- WIDGET STEPPER 5 ÉTAPES (PALETTE #FB5B00 · MOTO & VOITURE) ---
  Widget _buildDeliveryStepper({
    int? overrideStep,
    bool animateActive = true,
  }) {
    final activeVisualStep = _visualStepFor(overrideStep ?? _currentStep);
    final double progressFactor = ((activeVisualStep - 1) / 4.0).clamp(0.0, 1.0);
    final bool isCar = _isCarDelivery;

    final steps = <({String label, String assetPath, double iconSize})>[
      (
        label: 'Validé',
        assetPath: AppConstants.assetDeliveryTrackerCheckIcon,
        iconSize: 22,
      ),
      (
        label: 'Recherche',
        assetPath: isCar
            ? AppConstants.assetDeliveryTrackerCarIcon
            : AppConstants.assetDeliveryTrackerMotoIcon,
        iconSize: isCar ? 30 : 28,
      ),
      (
        label: 'Collecte',
        assetPath: AppConstants.assetDeliveryTrackerParcelIcon,
        iconSize: 26,
      ),
      (
        label: 'En route',
        assetPath: isCar
            ? AppConstants.assetDeliveryTrackerCarMovingIcon
            : AppConstants.assetDeliveryTrackerMotoMovingIcon,
        iconSize: 30,
      ),
      (
        label: 'Livré',
        assetPath: AppConstants.assetDeliveryTrackerDeliveredIcon,
        iconSize: 26,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Ligne de progression arrière (centrée sur les cercles 48px -> top: 22.5)
          Positioned(
            top: 22.5,
            left: 34,
            right: 34,
            child: Container(
              height: 3,
              decoration: BoxDecoration(
                color: AppColors.grayBorderDivider,
                borderRadius: BorderRadius.circular(3),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                  widthFactor: progressFactor,
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 5 étapes alignées équitablement
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: List.generate(steps.length, (index) {
              final stepNumber = index + 1;
              final item = steps[index];
              final isFullyDelivered = overrideStep == null &&
                  !_isCancelled &&
                  (_currentStep >= 5 || (widget.order?.isCompleted ?? false));
              final isCompleted =
                  isFullyDelivered || stepNumber < activeVisualStep;
              final isActive =
                  !isFullyDelivered && stepNumber == activeVisualStep;
              final shouldPing =
                  animateActive && isActive && activeVisualStep < 5;

              return Expanded(
                child: _buildTrackerStepItem(
                  label: item.label,
                  assetPath: item.assetPath,
                  iconSize: item.iconSize,
                  isCompleted: isCompleted,
                  isActive: isActive,
                  shouldPing: shouldPing,
                  emphasizeLabel: isActive || (isFullyDelivered && stepNumber == 5),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackerStepItem({
    required String label,
    required String assetPath,
    required double iconSize,
    required bool isCompleted,
    required bool isActive,
    required bool shouldPing,
    bool emphasizeLabel = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // Anneau pulse animé autour de l'étape active (.dt-step.active ::after)
              if (shouldPing)
                AnimatedBuilder(
                  animation: _activePingController,
                  builder: (context, _) {
                    final t = _activePingController.value;
                    final eased = Curves.easeOutCubic.transform(
                      (t / 0.75).clamp(0.0, 1.0),
                    );
                    final scale = 0.95 + (1.18 - 0.95) * eased;
                    final opacity = (1.0 - eased) * 0.55;
                    return Transform.scale(
                      scale: scale,
                      child: Opacity(
                        opacity: opacity,
                        child: Container(
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppColors.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),

              // Cercle principal (48x48)
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: isCompleted
                      ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            AppColors.deliveryTrackerGradientStart,
                            AppColors.primary,
                          ],
                        )
                      : null,
                  color: isCompleted
                      ? null
                      : isActive
                          ? AppColors.white
                          : AppColors.grayBgLight,
                  border: isActive
                      ? Border.all(
                          color: AppColors.primary,
                          width: 2.5,
                        )
                      : null,
                  boxShadow: isCompleted
                      ? const [
                          BoxShadow(
                            color: AppColors.primaryGlow25,
                            blurRadius: 10,
                            offset: Offset(0, 4),
                          ),
                        ]
                      : isActive
                          ? const [
                              BoxShadow(
                                color: AppColors.peachContainer,
                                spreadRadius: 5,
                                blurRadius: 0,
                              ),
                            ]
                          : const [
                              BoxShadow(
                                color: AppColors.shadowVerySoftBlack,
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                ),
                alignment: Alignment.center,
                child: SvgPicture.asset(
                  isCompleted
                      ? AppConstants.assetDeliveryTrackerCheckIcon
                      : assetPath,
                  width: isCompleted ? 22 : iconSize,
                  height: isCompleted ? 22 : iconSize,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: (isActive || emphasizeLabel)
                ? FontWeight.w700
                : FontWeight.w500,
            color: (isActive || emphasizeLabel)
                ? AppColors.textPrimary
                : AppColors.slateMuted,
            height: 1.2,
          ),
        ),
      ],
    );
  }

  // --- BOUTONS D'ACTION INITIALE (Cartes blanches Détails & Partager) ---
  Widget _buildInitialActionButtons() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Expanded(
            child: _buildTrackerActionCard(
              assetPath: AppConstants.assetDeliveryTrackerDetailsIcon,
              label: 'Détails',
              onTap: _openUpdateOrderModal,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildTrackerActionCard(
              assetPath: AppConstants.assetDeliveryTrackerShareIcon,
              label: 'Partager',
              onTap: _handleShare,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrackerActionCard({
    required String assetPath,
    required String label,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.deliveryTrackerActionBorder,
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowVerySoftBlack,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: AppColors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.peachContainer,
                  ),
                  alignment: Alignment.center,
                  child: SvgPicture.asset(
                    assetPath,
                    width: 18,
                    height: 18,
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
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

  // --- CARTE CHAUFFEUR + ACTIONS + NOTATION (ÉTOILES EN FIN DE LIVRAISON) ---
  Widget _buildDriverActionButtons() {
    final isDeliveryCompleted =
        _currentStep >= 5 || (widget.order?.isCompleted ?? false);
    final selectedRatingValue = _driverRatingSelected.toDouble();

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: EdgeInsets.fromLTRB(
        16,
        20,
        16,
        isDeliveryCompleted ? 16 : 18,
      ),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.deliveryDriverCardBorder,
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.deliveryDriverCardShadow,
            blurRadius: 20,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 1. PROFIL CHAUFFEUR & 3 ACTIONS
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Chauffeur (avatar réel + badge note + vrai nom)
              Expanded(
                flex: 115,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 56,
                      height: 56,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          DriverAvatarWidget(
                            photoUrl: _courierDriver.photoUrl,
                            rideId: widget.order?.id,
                            name: _driverName,
                            size: 56,
                            backgroundColor: AppColors.deliveryDriverCardBorder,
                            initialsColor: AppColors.slateCharcoal,
                            border: Border.all(
                              color: AppColors.white,
                              width: 2,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: AppColors.shadowBlack10,
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          Positioned(
                            top: -4,
                            right: -12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: AppColors.deliveryTrackerActionBorder,
                                  width: 1,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: AppColors.shadowVerySoftBlack,
                                    blurRadius: 6,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SvgPicture.asset(
                                    AppConstants.assetDeliveryDriverStarFilledIcon,
                                    width: 10,
                                    height: 10,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    _driverRating.toStringAsFixed(1),
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.slateCharcoal,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _driverName,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slateCharcoal,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _driverSubtitle,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        color: AppColors.slateMuted,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 6),

              // 2. Appeler le coursier
              Expanded(
                flex: 100,
                child: _buildDriverCircleAction(
                  iconAsset: AppConstants.assetDeliveryDriverCallIcon,
                  iconSize: 24,
                  backgroundColor: AppColors.deliveryDriverCallBg,
                  borderColor: AppColors.deliveryDriverCallBorder,
                  label: 'Appeler\nle coursier',
                  onTap: _handleCallCourier,
                ),
              ),

              const SizedBox(width: 6),

              // 3. Chat avec le coursier (+ pastille verte en ligne)
              Expanded(
                flex: 100,
                child: _buildDriverCircleAction(
                  iconAsset: AppConstants.assetDeliveryDriverChatIcon,
                  iconSize: 24,
                  backgroundColor: AppColors.white,
                  borderColor: AppColors.deliveryTrackerActionBorder,
                  showOnlineDot: true,
                  label: 'Chat avec\nle coursier',
                  onTap: _handleChatCourier,
                ),
              ),

              const SizedBox(width: 6),

              // 4. Partager
              Expanded(
                flex: 100,
                child: _buildDriverCircleAction(
                  iconAsset: AppConstants.assetDeliveryDriverShareIcon,
                  iconSize: 23,
                  backgroundColor: AppColors.white,
                  borderColor: AppColors.deliveryTrackerActionBorder,
                  label: 'Partager',
                  onTap: _handleShare,
                ),
              ),
            ],
          ),

          // 2. NOTATION PAR ÉTOILES + BADGE (uniquement une fois la livraison terminée, avant de cliquer sur Terminer)
          if (isDeliveryCompleted) ...[
            const Padding(
              padding: EdgeInsets.only(top: 18, bottom: 14),
              child: Divider(
                height: 1,
                thickness: 1,
                color: AppColors.deliveryDriverCardBorder,
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(5, (index) {
                    return Padding(
                      padding: EdgeInsets.only(right: index < 4 ? 8 : 0),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          final selected = index + 1;
                          setState(() => _driverRatingSelected = selected);
                          widget.onRateDriver?.call(selected);
                        },
                        child: _buildDriverRatingStar(
                          starIndex: index,
                          ratingValue: selectedRatingValue,
                        ),
                      ),
                    );
                  }),
                ),
                if (_driverRatingSelected > 0) ...[
                  const SizedBox(width: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.deliveryDriverRatingBadgeBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      _ratingLabelFor(selectedRatingValue),
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.deliveryDriverRatingBadgeText,
                        height: 1.0,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDriverCircleAction({
    required String iconAsset,
    required double iconSize,
    required Color backgroundColor,
    required Color borderColor,
    required String label,
    bool showOnlineDot = false,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: backgroundColor,
              shape: BoxShape.circle,
              border: Border.all(
                color: borderColor,
                width: 1.5,
              ),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.shadowVerySoftBlack,
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                SvgPicture.asset(
                  iconAsset,
                  width: iconSize,
                  height: iconSize,
                ),
                if (showOnlineDot)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: AppColors.deliveryDriverOnlineGreen,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.white,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: AppColors.slateCharcoal,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDriverRatingStar({
    required int starIndex,
    required double ratingValue,
  }) {
    final fullThreshold = starIndex + 0.85;
    final halfThreshold = starIndex + 0.25;

    if (ratingValue >= fullThreshold) {
      return SvgPicture.asset(
        AppConstants.assetDeliveryDriverStarFilledIcon,
        width: 28,
        height: 28,
      );
    }

    if (ratingValue >= halfThreshold) {
      return SizedBox(
        width: 28,
        height: 28,
        child: Stack(
          children: [
            SvgPicture.asset(
              AppConstants.assetDeliveryDriverStarEmptyIcon,
              width: 28,
              height: 28,
            ),
            ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 0.5,
                child: SvgPicture.asset(
                  AppConstants.assetDeliveryDriverStarFilledIcon,
                  width: 28,
                  height: 28,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return SvgPicture.asset(
      AppConstants.assetDeliveryDriverStarEmptyIcon,
      width: 28,
      height: 28,
    );
  }

  Widget _buildCircularActionButton({
    Widget? iconWidget,
    IconData? icon,
    required String label,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: AppColors.slateLightBg,
            shape: const CircleBorder(),
            child: InkWell(
              onTap: onTap,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 52,
                height: 52,
                child: Center(
                  child: iconWidget ??
                      Icon(
                        icon ?? Icons.help_outline,
                        color: AppColors.slateDark,
                        size: 22,
                      ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 76,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: AppColors.slateTextSecondary,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- SECTION EXPÉDITEUR / DESTINATAIRE ---
  /// Section affichant les arrêts intermédiaires ordonnés (1..5) entre Expéditeur et Destinataire.
  Widget _buildIntermediateStopsSection({
    required List<RideStopQuoteModel> stops,
    required String keyPrefix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          color: AppColors.neutralInputBg,
          child: Text(
            stops.length > 1 ? 'Arrêts intermédiaires' : 'Arrêt intermédiaire',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.neutralIconGrey,
            ),
          ),
        ),
        for (int i = 0; i < stops.length; i++) ...[
          Padding(
            key: Key('${keyPrefix}_$i'),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: const BoxDecoration(
                    color: AppColors.slateCharcoal,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${i + 1}',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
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
                        'Arrêt ${i + 1}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.neutralIconGrey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        stops[i].address.trim().isNotEmpty
                            ? stops[i].address.trim()
                            : 'Arrêt ${i + 1}',
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (i < stops.length - 1)
            const Padding(
              padding: EdgeInsets.only(left: 56, right: 20),
              child: Divider(
                height: 1,
                thickness: 0.8,
                color: AppColors.slateLightBg,
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildAddressSection({
    required String sectionTitle,
    required String phone,
    required String address,
    required bool isPickup,
    bool isClickable = true,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // En-tête bandeau gris
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
          color: AppColors.neutralInputBg,
          child: Text(
            sectionTitle,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.neutralIconGrey,
            ),
          ),
        ),

        // Ligne Téléphone - Cliquer ouvre le modal de mise à jour (désactivé lors de l'annulation)
        InkWell(
          onTap: isClickable ? _openUpdateOrderModal : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                const Icon(
                  Icons.phone_outlined,
                  color: AppColors.slateDark,
                  size: 20,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Numéro de téléphone',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: AppColors.neutralIconGrey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        phone.isNotEmpty ? phone : 'Non renseigné',
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.slateDark,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  color: AppColors.neutralPlaceholder,
                  size: 20,
                ),
              ],
            ),
          ),
        ),

        const Padding(
          padding: EdgeInsets.only(left: 54, right: 20),
          child: Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),
        ),

        // Ligne Adresse - Cliquer ouvre le modal de mise à jour (désactivé lors de l'annulation)
        InkWell(
          onTap: isClickable ? _openUpdateOrderModal : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isPickup ? AppColors.primary : AppColors.slateDark,
                      width: 3.5,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Text(
                    address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.slateDark,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right,
                  color: AppColors.neutralPlaceholder,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // --- COMPOSANTS VUE COMMANDE ANNULÉE (Images 1, 2 & 3) ---

  Widget _buildCancelReasonItem(String reason) {
    final isSelected = _selectedCancelReason == reason;
    return InkWell(
      onTap: () {
        setState(() {
          if (_selectedCancelReason == reason) {
            _selectedCancelReason = null;
          } else {
            _selectedCancelReason = reason;
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(
                reason,
                style: GoogleFonts.inter(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.slateDark,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: isSelected
                    ? AppColors.primary
                    : AppColors.slateLightBg,
                borderRadius: BorderRadius.circular(6),
              ),
              alignment: Alignment.center,
              child: isSelected
                  ? const Icon(
                      Icons.check,
                      size: 16,
                      color: AppColors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCancelledOrderView(BuildContext context) {
    final isNoDriver = widget.order?.isNoDriver == true ||
        widget.order?.status.toUpperCase().trim() == 'EXPIRED';
    final hasAssignedDriver =
        widget.order?.driver != null || widget.liveDriver != null;
    final hasDriver = !isNoDriver &&
        _cancelledAtStep >= 2 &&
        (widget.order == null || hasAssignedDriver);
    final cancelFee = _effectiveCancelFee;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      behavior: HitTestBehavior.translucent,
      child: Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowMarker,
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Poignée supérieure de glissement
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: AppColors.slateBorder,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),

          // Titre "Commande annulée" ou "Aucun coursier disponible"
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 4),
            child: Text(
              isNoDriver ? 'Aucun coursier disponible' : 'Commande annulée',
              style: GoogleFonts.inter(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: AppColors.slateDark,
                letterSpacing: -0.4,
              ),
            ),
          ),

          // Si pas de chauffeur (Image 3) : sous-titre
          if (!hasDriver) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
              child: Text(
                isNoDriver
                    ? 'Aucun coursier n\'a pu accepter votre livraison. Veuillez recommander.'
                    : 'Veuillez recommander si vous avez annulé par accident',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralIconGrey,
                ),
              ),
            ),
            const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),
          ],

          // Si chauffeur assigné (Images 1 & 2) : Stepper figé, Profil chauffeur, Raisons d'annulation, Champ problème
          if (hasDriver) ...[
            const SizedBox(height: 10),
            _buildDeliveryStepper(
              overrideStep: _cancelledAtStep,
              animateActive: false,
            ),
            const SizedBox(height: 18),

            // Profil du coursier
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        DriverAvatarWidget(
                          photoUrl: _courierDriver.photoUrl,
                          rideId: _effectiveOrderId.isNotEmpty
                              ? _effectiveOrderId
                              : null,
                          name: _driverName,
                          size: 56,
                          backgroundColor: AppColors.deliveryDriverCardBorder,
                          initialsColor: AppColors.slateCharcoal,
                          border: Border.all(
                            color: AppColors.white,
                            width: 2,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: AppColors.shadowBlack10,
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        Positioned(
                          top: -4,
                          right: -12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppColors.deliveryTrackerActionBorder,
                                width: 1,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: AppColors.shadowVerySoftBlack,
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SvgPicture.asset(
                                  AppConstants.assetDeliveryDriverStarFilledIcon,
                                  width: 10,
                                  height: 10,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  _driverRating.toStringAsFixed(1),
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.slateCharcoal,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: 140,
                    child: Text(
                      _driverName,
                      textAlign: TextAlign.center,
                      maxLines: 4,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.slateTextSecondary,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),
            const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

            // Liste des raisons d'annulation
            ..._cancelReasons.map((reason) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildCancelReasonItem(reason),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 20),
                      child: Divider(
                        height: 1,
                        thickness: 0.8,
                        color: AppColors.slateLightBg,
                      ),
                    ),
                  ],
                )),

            // Champ de texte "Pouvez-vous décrire le problème ?" (Image 2)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.neutralInputBg,
                  borderRadius: BorderRadius.circular(16),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // La question est TOUJOURS visible en haut
                    Text(
                      'Pouvez-vous décrire le problème ?',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.slateDark,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _problemDescriptionController,
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        color: AppColors.slateDark,
                      ),
                      maxLines: null,
                      onChanged: (val) {
                        setState(() => _hasProblemText = val.trim().isNotEmpty);
                      },
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Décrivez ici...',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 14.5,
                          color: AppColors.slateBorderLight,
                        ),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // Modalité de paiement
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: [
                _buildPaymentMethodIcon(),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.paymentMethod,
                        style: GoogleFonts.inter(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        cancelFee > 0
                            ? 'Modalité de paiement · Frais $cancelFee F'
                            : 'Modalité de paiement',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w400,
                          color: AppColors.neutralIconGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '$_effectiveOrderPrice F',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.slateDark,
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne "Détails de la commande" (Image 2 & 3)
          InkWell(
            onTap: () {
              DeliveryOrderSummaryModal.show(
                context,
                price: _effectiveOrderPrice,
                paymentMethod: widget.paymentMethod,
                serviceClass: _effectiveServiceClass,
                orderDate: widget.order?.createdAt?.toLocal() ?? DateTime.now(),
                order: widget.order,
                stops: _effectiveStops,
                pickupAddress: _currentPickupDetails.address.isNotEmpty
                    ? _currentPickupDetails.address
                    : widget.pickupAddress,
                destinationAddress:
                    _currentDestinationDetails.address.isNotEmpty
                        ? _currentDestinationDetails.address
                        : widget.destinationAddress,
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.neutralIconGrey,
                    size: 22,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Détails de la commande',
                          style: GoogleFonts.inter(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$_effectiveServiceClass · $_effectiveOrderPrice F',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: AppColors.neutralIconGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    color: AppColors.neutralPlaceholder,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),

          // Section Expéditeur (non cliquable lors de l'annulation)
          _buildAddressSection(
            sectionTitle: 'Expéditeur',
            phone: _currentPickupDetails.contactPhone.isNotEmpty
                ? _currentPickupDetails.contactPhone
                : widget.pickupPhone,
            address: _currentPickupDetails.address.isNotEmpty
                ? _currentPickupDetails.address
                : widget.pickupAddress,
            isPickup: true,
            isClickable: false,
          ),

          // Arrêts intermédiaires (entre Expéditeur et Destinataire)
          if (_effectiveStops.isNotEmpty)
            _buildIntermediateStopsSection(
              stops: _effectiveStops,
              keyPrefix: 'delivery_cancelled_stop',
            ),

          // Section Destinataire (non cliquable lors de l'annulation)
          _buildAddressSection(
            sectionTitle: 'Destinataire',
            phone: _currentDestinationDetails.contactPhone.isNotEmpty
                ? _currentDestinationDetails.contactPhone
                : widget.destinationPhone,
            address: _currentDestinationDetails.address.isNotEmpty
                ? _currentDestinationDetails.address
                : widget.destinationAddress,
            isPickup: false,
            isClickable: false,
          ),

          const SizedBox(height: 16),

          // Bouton Terminer orange tout en bas
          Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.of(context).padding.bottom + 16,
            ),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: () {
                  widget.onCancelOrder?.call();
                },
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
                    color: AppColors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

// --- MODAL DE PARTAGE DE LIVRAISON ---
class _ShareDeliveryModal extends StatefulWidget {
  final String deliveryLink;
  final String shareText;
  final String pickupAddress;
  final String destinationAddress;

  const _ShareDeliveryModal({
    required this.deliveryLink,
    required this.shareText,
    required this.pickupAddress,
    required this.destinationAddress,
  });

  @override
  State<_ShareDeliveryModal> createState() => _ShareDeliveryModalState();
}

class _ShareDeliveryModalState extends State<_ShareDeliveryModal> {
  List<Contact> _contacts = [];
  bool _loadingContacts = false;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    setState(() => _loadingContacts = true);
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status == PermissionStatus.granted) {
        final contacts = await FlutterContacts.getAll(
          properties: {ContactProperty.phone, ContactProperty.name},
          
        );
        if (mounted) {
          setState(() {
            _contacts = contacts.take(10).toList();
            _loadingContacts = false;
          });
        }
      } else {
        if (mounted) setState(() => _loadingContacts = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingContacts = false);
    }
  }

  void _shareViaApp() {
    Navigator.of(context).pop();
    SharePlus.instance.share(
      ShareParams(
        text: widget.shareText,
        subject: 'Livraison Seddo',
      ),
    );
  }

  void _copyLink() {
    Clipboard.setData(ClipboardData(text: widget.deliveryLink));
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Lien copié !',
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
        backgroundColor: AppColors.green700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _shareToContact(Contact contact) {
    final name = contact.displayName;
    Navigator.of(context).pop();
    SharePlus.instance.share(
      ShareParams(
        text: 'Bonjour $name,\n\n${widget.shareText}',
        subject: 'Livraison Seddo',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Poignée
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: AppColors.slateBorder,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Text(
              'Partager la livraison',
              style: GoogleFonts.inter(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.slateDark,
                letterSpacing: -0.4,
              ),
            ),
          ),

          // Lien Seddo
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.neutralInputBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.slateBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: SvgPicture.asset(
                      AppConstants.assetSeddoLogoOrange,
                      width: 22,
                      height: 22,
                      colorFilter: ColorFilter.mode(
                        AppColors.primary,
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Lien de suivi Seddo',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.slateDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.deliveryLink,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppColors.neutralIconGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _copyLink,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.slateDark,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Copier',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Bouton partager via les apps
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _shareViaApp,
                icon: const Icon(Icons.share_rounded, size: 20),
                label: Text(
                  'Partager via les applications',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Contacts
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Envoyer à un contact',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.neutralIconGrey,
              ),
            ),
          ),

          const SizedBox(height: 12),

          if (_loadingContacts)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_contacts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                'Aucun contact disponible',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: AppColors.neutralPlaceholder,
                ),
              ),
            )
          else
            SizedBox(
              height: 90,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _contacts.length,
                separatorBuilder: (_, __) => const SizedBox(width: 16),
                itemBuilder: (ctx, i) {
                  final contact = _contacts[i];
                  final name = contact.displayName ?? '';
                  final initials = name.isNotEmpty
                      ? name[0].toUpperCase()
                      : '?';
                  return GestureDetector(
                    onTap: () => _shareToContact(contact),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: AppColors.slateLightBg,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials,
                            style: GoogleFonts.inter(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.slateDark,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: 60,
                          child: Text(
                            name.split(' ').first,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.slateTextSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

          SizedBox(height: bottomPadding + 20),
        ],
      ),
    );
  }
}

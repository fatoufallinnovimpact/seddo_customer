import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_call_courier_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_order_summary_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_update_order_modal.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/presentation/pages/driver_chat_page.dart';
import 'package:seddo/core/utils/app_constants.dart';

/// Modal / Feuille inférieure de suivi en direct de la livraison (Images 1, 2 & 3)
class DeliveryTrackingSheet extends StatefulWidget {
  final String pickupAddress;
  final String destinationAddress;
  final String pickupPhone;
  final String destinationPhone;
  final DeliveryAddressDetails? pickupDetails;
  final DeliveryAddressDetails? destinationDetails;
  final int price;
  final String paymentMethod;
  final int initialStep; // 1: Recherche / assignation, 2: Prise en charge en route, etc.
  final DeliveryOrderModel? order;
  final DriverModel? liveDriver;
  final int? liveEtaMinutes;
  final VoidCallback? onEditAddressDetails;
  final VoidCallback? onShare;
  final VoidCallback? onCallDriver;
  final VoidCallback? onChatDriver;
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
    required this.pickupPhone,
    required this.destinationPhone,
    this.pickupDetails,
    this.destinationDetails,
    required this.price,
    this.paymentMethod = 'Espèces',
    this.initialStep = 1,
    this.order,
    this.liveDriver,
    this.liveEtaMinutes,
    this.onEditAddressDetails,
    this.onShare,
    this.onCallDriver,
    this.onChatDriver,
    this.onCancelOrder,
    this.onConfirmCancel,
    this.onOpenOrderDetails,
    this.onCancelledChanged,
    this.onDetailsUpdated,
  });

  @override
  State<DeliveryTrackingSheet> createState() => _DeliveryTrackingSheetState();
}

class _DeliveryTrackingSheetState extends State<DeliveryTrackingSheet> {
  late int _currentStep;
  bool _showMyPosition = true;
  Timer? _stepSimulationTimer;

  // État d'annulation de la commande (Images 1, 2 & 3)
  bool _isCancelled = false;
  int _cancelledAtStep = 1;
  DeliveryCancelResultModel? _cancelResult;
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
    rating: 5.0,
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

  String get _driverName => _courierDriver.name.isNotEmpty
      ? _courierDriver.name
      : 'Coursier Seddo';
  double get _driverRating =>
      _courierDriver.rating > 0 ? _courierDriver.rating : 5.0;

  @override
  void initState() {
    super.initState();
    _syncFromOrder(initial: true);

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
    if (initial) {
      _currentStep = nextStep;
      _isCancelled = nextCancelled;
      if (nextCancelled) _cancelledAtStep = nextStep;
    } else if (nextStep != _currentStep || nextCancelled != _isCancelled) {
      setState(() {
        if (nextCancelled && !_isCancelled) {
          _cancelledAtStep = _currentStep;
        }
        _currentStep = nextStep;
        _isCancelled = nextCancelled;
      });
      if (_currentStep >= 2 || _isCancelled) {
        _searchCounterTimer?.cancel();
        _stepSimulationTimer?.cancel();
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
    _stepSimulationTimer?.cancel();
    _searchCounterTimer?.cancel();
    _problemDescriptionController.dispose();
    super.dispose();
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

  void _openOrderSummary() {
    widget.onOpenOrderDetails?.call();
    DeliveryOrderSummaryModal.show(
      context,
      price: _effectiveOrderPrice,
      paymentMethod: widget.paymentMethod,
      serviceClass: _effectiveServiceClass,
      orderDate: widget.order?.createdAt?.toLocal() ?? DateTime.now(),
      order: widget.order,
    );
  }

  Future<void> _openUpdateOrderModal() async {
    widget.onEditAddressDetails?.call();
    final result = await DeliveryUpdateOrderModal.show(
      context,
      pickupAddress: widget.pickupAddress,
      destinationAddress: widget.destinationAddress,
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

  void _handleCallCourier() {
    widget.onCallDriver?.call();
    DeliveryCallCourierModal.show(context, driver: _courierDriver);
  }

  void _handleChatCourier() {
    widget.onChatDriver?.call();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DriverChatPage(
          driver: _courierDriver,
          rideId: widget.order?.id.isNotEmpty == true
              ? widget.order!.id
              : 'delivery_order',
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
                                final msg = e
                                    .toString()
                                    .replaceFirst('Exception: ', '')
                                    .trim();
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

  void _handleShare() {
    final deliveryLink =
        'https://seddo.app/delivery/track/${DateTime.now().millisecondsSinceEpoch}';
    final shareText =
        'Ma livraison Seddo en direct \n\n'
        'De : ${widget.pickupAddress}\n'
        'Vers : ${widget.destinationAddress}\n\n'
        'Suivez en temps réel : $deliveryLink';
    SharePlus.instance.share(
      ShareParams(
        text: shareText,
        subject: 'Ma livraison Seddo en direct',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isCancelled) {
      return _buildCancelledOrderView(context);
    }

    final isDriverAssigned = _currentStep >= 2;

    return Container(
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

          // Badge noir flottant en étape 2 (Image 2)
          if (isDriverAssigned)
            Container(
              margin: const EdgeInsets.fromLTRB(16, 2, 16, 10),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.slateDark,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'Livraison d\'autres commandes\nen route dans votre direction',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  color: AppColors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ),

          // En-tête statut
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _liveStatusHeadline,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppColors.slateDark,
                          letterSpacing: -0.4,
                        ),
                      ),
                      if (!isDriverAssigned) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Nous recherchons un coursier à proximité',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: AppColors.neutralIconGrey,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!isDriverAssigned) ...[
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.slateLightBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _formatElapsed(_searchElapsedSeconds),
                      style: GoogleFonts.inter(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.slateDark,
                        fontFeatures: [const FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Stepper de progression (5 étapes reliées par des lignes)
          _buildDeliveryStepper(),

          const SizedBox(height: 18),

          // Ligne d'actions circulaires (Image 1 vs Image 2)
          if (!isDriverAssigned)
            _buildInitialActionButtons()
          else
            _buildDriverActionButtons(),

          const SizedBox(height: 14),

          // Étoiles de notation (Image 2)
          if (isDriverAssigned) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  5,
                  (index) => GestureDetector(
                    onTap: () {
                      setState(() => _driverRatingSelected = index + 1);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(
                        Icons.star_rounded,
                        size: 40,
                        color: index < _driverRatingSelected
                            ? AppColors.primary
                            : AppColors.slateBorder,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_driverRatingSelected > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Center(
                  child: Text(
                    _driverRatingSelected == 5
                        ? 'Excellent !'
                        : _driverRatingSelected == 4
                            ? 'Très bien'
                            : _driverRatingSelected == 3
                                ? 'Bien'
                                : _driverRatingSelected == 2
                                    ? 'Passable'
                                    : 'Décevant',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],

          // Switch "Montrer au coursier où je me trouve"
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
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
                      color: AppColors.slateDark,
                    ),
                  ),
                ),
                CupertinoSwitch(
                  value: _showMyPosition,
                  activeColor: AppColors.privacyLocationBlueIcon,
                  onChanged: (val) {
                    setState(() => _showMyPosition = val);
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),
          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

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
                        'Modalité de paiement',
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

          // Ligne "Détails de la commande" (Image 3)
          InkWell(
            onTap: _openOrderSummary,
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
                          widget.order?.code != null &&
                                  widget.order!.code!.trim().isNotEmpty
                              ? '$_effectiveServiceClass · $_effectiveOrderPrice F · Code ${widget.order!.code!.trim()}'
                              : '$_effectiveServiceClass · $_effectiveOrderPrice F',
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

          const SizedBox(height: 16),

          // Bouton Annuler (ou Terminer si livré) tout en bas du modal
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

  // --- WIDGET STEPPER 5 ÉTAPES ---
  Widget _buildDeliveryStepper({int? overrideStep}) {
    final step = overrideStep ?? _currentStep;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Étape 1 : Commande passée / confirmée
          _buildStepNode(
            stepIndex: 1,
            icon: Icons.check,
            isActive: step >= 1,
            isCurrent: step == 1,
          ),
          _buildStepLine(isActive: step >= 2),

          // Étape 2 : En route pour récupération
          _buildStepNode(
            stepIndex: 2,
            icon: Icons.directions_car_rounded,
            isActive: step >= 2,
            isCurrent: step == 2,
          ),
          _buildStepLine(isActive: step >= 3),

          // Étape 3 : Colis récupéré
          _buildStepNode(
            stepIndex: 3,
            icon: Icons.inventory_2_outlined,
            isActive: step >= 3,
            isCurrent: step == 3,
          ),
          _buildStepLine(isActive: step >= 4),

          // Étape 4 : En route vers le destinataire
          _buildStepNode(
            stepIndex: 4,
            icon: Icons.directions_car_rounded,
            isActive: step >= 4,
            isCurrent: step == 4,
          ),
          _buildStepLine(isActive: step >= 5),

          // Étape 5 : Colis livré
          _buildStepNode(
            stepIndex: 5,
            icon: Icons.flag_outlined,
            isActive: step >= 5,
            isCurrent: step == 5,
          ),
        ],
      ),
    );
  }

  Widget _buildStepNode({
    required int stepIndex,
    required IconData icon,
    required bool isActive,
    required bool isCurrent,
  }) {
    final bgColor = isActive ? AppColors.primary : AppColors.slateLightBg;
    final iconColor = isActive ? AppColors.white : AppColors.neutralIconGrey;

    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: bgColor,
        shape: BoxShape.circle,
        boxShadow: isActive
            ? [
                BoxShadow(
                  color: AppColors.primary.withOpacity(0.3),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Icon(
        icon,
        color: iconColor,
        size: 20,
      ),
    );
  }

  Widget _buildStepLine({required bool isActive}) {
    return Expanded(
      child: Container(
        height: 2.5,
        color: isActive ? AppColors.primary : AppColors.slateBorder,
      ),
    );
  }

  // --- BOUTONS D'ACTION INITIALE (Image 1) ---
  Widget _buildInitialActionButtons() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildCircularActionButton(
          iconWidget: SvgPicture.asset(
            AppConstants.assetEditPencilIcon,
            width: 22,
            height: 22,
            colorFilter: const ColorFilter.mode(
              AppColors.slateDark,
              BlendMode.srcIn,
            ),
          ),
          label: 'Détails',
          onTap: _openUpdateOrderModal,
        ),
        const SizedBox(width: 48),
        _buildCircularActionButton(
          iconWidget: SvgPicture.asset(
            AppConstants.assetShareIcon,
            width: 22,
            height: 22,
            colorFilter: const ColorFilter.mode(
              AppColors.slateDark,
              BlendMode.srcIn,
            ),
          ),
          label: 'Partager',
          onTap: _handleShare,
        ),
      ],
    );
  }

  // --- BOUTONS D'ACTION AVEC COURSIER ASSIGNÉ (Image 2) ---
  Widget _buildDriverActionButtons() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Profil du coursier
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.slateBorderLight,
                    ),
                    child: ClipOval(
                      child: Image.asset(
                        AppConstants.assetDriverProfilePlaceholder,
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Center(
                          child: Icon(
                            Icons.person,
                            size: 32,
                            color: AppColors.slateTextSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.pureBlack.withOpacity(0.12),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$_driverRating',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppColors.slateDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: 78,
                child: Text(
                  _driverName,
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.slateDark,
                    height: 1.15,
                  ),
                ),
              ),
            ],
          ),

          // 2. Appeler le coursier
          _buildCircularActionButton(
            iconWidget: SvgPicture.asset(
              AppConstants.assetCallIcon,
              width: 22,
              height: 22,
              colorFilter: const ColorFilter.mode(
                AppColors.slateDark,
                BlendMode.srcIn,
              ),
            ),
            label: 'Appeler\nle coursier',
            onTap: _handleCallCourier,
          ),

          // 3. Chat avec le coursier
          _buildCircularActionButton(
            iconWidget: SvgPicture.asset(
              AppConstants.assetChatIcon,
              width: 22,
              height: 22,
              colorFilter: const ColorFilter.mode(
                AppColors.slateDark,
                BlendMode.srcIn,
              ),
            ),
            label: 'Chat avec\nle coursier',
            onTap: _handleChatCourier,
          ),

          // 4. Partager
          _buildCircularActionButton(
            iconWidget: SvgPicture.asset(
              AppConstants.assetShareIcon,
              width: 22,
              height: 22,
              colorFilter: const ColorFilter.mode(
                AppColors.slateDark,
                BlendMode.srcIn,
              ),
            ),
            label: 'Partager',
            onTap: _handleShare,
          ),
        ],
      ),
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
    final hasDriver = _cancelledAtStep >= 2;
    final isNoDriver = widget.order?.isNoDriver == true;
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
            _buildDeliveryStepper(overrideStep: _cancelledAtStep),
            const SizedBox(height: 18),

            // Profil du coursier
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.slateBorderLight,
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            AppConstants.assetDriverProfilePlaceholder,
                            width: 52,
                            height: 52,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Center(
                              child: Icon(
                                Icons.person,
                                size: 32,
                                color: AppColors.slateTextSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: -4,
                        right: -4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.pureBlack.withOpacity(0.12),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Text(
                            '$_driverRating',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppColors.slateDark,
                            ),
                          ),
                        ),
                      ),
                    ],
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

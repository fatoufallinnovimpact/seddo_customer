import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/map_config.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_bloc.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_state.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_itinerary_page.dart';
import 'package:seddo/features/delivery/presentation/pages/delivery_order_details_page.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_destination_search_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_scheduled_search_banner.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_time_option_info_modal.dart';
import 'package:seddo/features/payment/data/services/payment_methods_service.dart';
import 'package:seddo/features/payment/presentation/widgets/payment_method_modal.dart';
import 'package:seddo/services/places_service.dart';
import 'package:seddo/core/utils/app_constants.dart';

/// Modal / Page Formulaire de commande Express (Express Moto & Express Cargo)
/// Conforme aux spécifications et maquettes :
/// 1. Carte supérieure Adresse : icône box.jpg, titre Express, croix de fermeture X, Point de départ, Destination, + Adresse, Itinéraire
///    Lorsque l'on fait défiler vers le bas, la carte se replie pour ne laisser visible que la barre Express avec la croix (et les boutons d'action).
/// 2. Carte principale du véhicule : illustration avec dimensions (Unknown.webp), poids max 10 kg, créneaux de livraison radio
/// 3. Carte Coursier séparée (seule avec son propre espacement)
/// 4. Carte Options séparée (seule avec son propre espacement)
/// 5. Textes intégraux sans coupure ("...")
/// 6. Barre d'action inférieure fixe
class DeliveryOrderFormModal extends StatefulWidget {
  final String pickupAddress;
  final String destinationAddress;
  final LatLng? pickupLocation;
  final LatLng? destinationLocation;
  final DeliveryAddressDetails? initialPickupDetails;
  final DeliveryAddressDetails? initialDestinationDetails;
  final List<DeliveryStopPoint>? initialStops;
  final PlacesService? placesService;
  final String deliveryType; // 'moto' | 'cargo'
  final int estimatedPrice;
  final DeliveryBloc? deliveryBloc;
  final DeliveryQuoteModel? initialQuote;
  final VoidCallback? onEditPickup;
  final VoidCallback? onEditDestination;
  final Function(String pickup, LatLng? pickupLoc, String dest, LatLng? destLoc)?
      onAddressesUpdated;
  final ValueChanged<List<DeliveryStopPoint>>? onStopsUpdated;
  final Function(DeliveryAddressDetails? pickupDetails, DeliveryAddressDetails? destinationDetails)?
      onDetailsUpdated;

  const DeliveryOrderFormModal({
    super.key,
    required this.pickupAddress,
    required this.destinationAddress,
    this.pickupLocation,
    this.destinationLocation,
    this.initialPickupDetails,
    this.initialDestinationDetails,
    this.initialStops,
    this.placesService,
    required this.deliveryType,
    required this.estimatedPrice,
    this.deliveryBloc,
    this.initialQuote,
    this.onEditPickup,
    this.onEditDestination,
    this.onAddressesUpdated,
    this.onStopsUpdated,
    this.onDetailsUpdated,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String pickupAddress,
    required String destinationAddress,
    LatLng? pickupLocation,
    LatLng? destinationLocation,
    DeliveryAddressDetails? initialPickupDetails,
    DeliveryAddressDetails? initialDestinationDetails,
    List<DeliveryStopPoint>? initialStops,
    PlacesService? placesService,
    required String deliveryType,
    required int estimatedPrice,
    DeliveryBloc? deliveryBloc,
    DeliveryQuoteModel? initialQuote,
    VoidCallback? onEditPickup,
    VoidCallback? onEditDestination,
    Function(String pickup, LatLng? pickupLoc, String dest, LatLng? destLoc)?
        onAddressesUpdated,
    ValueChanged<List<DeliveryStopPoint>>? onStopsUpdated,
    Function(DeliveryAddressDetails? pickupDetails, DeliveryAddressDetails? destinationDetails)?
        onDetailsUpdated,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      enableDrag: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => DeliveryOrderFormModal(
        pickupAddress: pickupAddress,
        destinationAddress: destinationAddress,
        pickupLocation: pickupLocation,
        destinationLocation: destinationLocation,
        initialPickupDetails: initialPickupDetails,
        initialDestinationDetails: initialDestinationDetails,
        initialStops: initialStops,
        placesService: placesService,
        deliveryType: deliveryType,
        estimatedPrice: estimatedPrice,
        deliveryBloc: deliveryBloc,
        initialQuote: initialQuote,
        onEditPickup: onEditPickup,
        onEditDestination: onEditDestination,
        onAddressesUpdated: onAddressesUpdated,
        onStopsUpdated: onStopsUpdated,
        onDetailsUpdated: onDetailsUpdated,
      ),
    );
  }

  @override
  State<DeliveryOrderFormModal> createState() => _DeliveryOrderFormModalState();
}

class _DeliveryOrderFormModalState extends State<DeliveryOrderFormModal> {
  // Option horaire sélectionnée : 'asap' | '30min' | '2hours'
  String _selectedTimeOption = 'asap';

  // Préférence du coursier : 'any' (N'importe quel coursier) | 'car' (Coursier en voiture)
  String _courierChoice = 'any';

  // Options supplémentaires
  bool _isThermalBagEnabled = false;
  String _courierInstructions = '';

  late String _pickupAddress;
  late String _destinationAddress;
  late LatLng _pickupLocation;
  late LatLng _destinationLocation;
  late List<DeliveryStopPoint> _stops;

  DeliveryAddressDetails? _pickupDetails;
  DeliveryAddressDetails? _destinationDetails;
  DeliveryQuoteModel? _currentQuote;
  StreamSubscription<DeliveryState>? _blocSub;

  late final ScrollController _scrollController;

  bool get _canAddMoreStops => _stops.length < AppConstants.maxDeliveryStops;

  @override
  void initState() {
    super.initState();
    _pickupAddress = widget.pickupAddress;
    _destinationAddress = widget.destinationAddress;
    _pickupLocation = widget.pickupLocation ??
        const LatLng(MapConfig.dakarCenterLat, MapConfig.dakarCenterLng);
    _destinationLocation = widget.destinationLocation ??
        const LatLng(14.6937, -17.4441);
    _pickupDetails = widget.initialPickupDetails;
    _destinationDetails = widget.initialDestinationDetails;

    final seededStops = widget.initialStops ?? widget.deliveryBloc?.state.stops;
    if (seededStops != null && seededStops.isNotEmpty) {
      _stops = List<DeliveryStopPoint>.from(
        seededStops.take(AppConstants.maxDeliveryStops),
      );
      _destinationAddress = _stops.last.address;
      _destinationLocation = _stops.last.location;
      _destinationDetails = _stops.last.details ?? _destinationDetails;
    } else {
      _stops = [
        DeliveryStopPoint(
          id: 'delivery_stop_0',
          address: _destinationAddress,
          location: _destinationLocation,
          details: _destinationDetails,
        ),
      ];
    }
    _courierChoice = widget.deliveryType.toLowerCase() == 'cargo' ? 'car' : 'any';
    _currentQuote = widget.initialQuote ?? widget.deliveryBloc?.state.quote;
    if (widget.deliveryBloc != null) {
      _isThermalBagEnabled = widget.deliveryBloc!.state.insulatedBag;
      _courierInstructions = widget.deliveryBloc!.state.pickupNote;
      _selectedTimeOption = DeliveryDelayOptionModel.uiIdFromApiDelay(
        widget.deliveryBloc!.state.selectedDelay,
      );
      _blocSub = widget.deliveryBloc!.stream.listen((state) {
        if (!mounted) return;
        if (state.quote != _currentQuote) {
          setState(() {
            _currentQuote = state.quote;
          });
        }
      });
    }
    _scrollController = ScrollController();
  }

  @override
  void dispose() {
    _blocSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  /// Option active du devis backend correspondant au choix de coursier ('any' -> EXPRESS, 'car' -> EXPRESS_CAR)
  DeliveryOptionModel? get _activeOption =>
      _currentQuote?.optionFor(_courierChoice);

  DeliveryDelayOptionModel? _delayModelFor(String uiId) =>
      _activeOption?.delayFor(uiId);

  int _slotPriceFor(String uiId) {
    final model = _delayModelFor(uiId);
    if (model != null) return model.price;
    final base = _activeOption?.fromPrice ?? widget.estimatedPrice;
    switch (uiId) {
      case 'asap':
        return base + 300;
      case '30min':
        return base + 200;
      case '2hours':
      default:
        return base;
    }
  }

  int get _insulatedBagFee => _activeOption?.options.insulatedBagFee ?? 0;

  int get _currentPrice {
    return _slotPriceFor(_selectedTimeOption) +
        (_isThermalBagEnabled ? _insulatedBagFee : 0);
  }

  String get _currentPickupEta {
    final delay = _delayModelFor(_selectedTimeOption);
    if (delay?.formattedPickupBy != null) {
      return 'Prise en charge avant ${delay!.formattedPickupBy}';
    }
    switch (_selectedTimeOption) {
      case 'asap':
        return 'Prise en charge ~9 min';
      case '30min':
        return 'Prise en charge dans 39 min';
      case '2hours':
      default:
        return 'Prise en charge dans 1 h 11 min';
    }
  }

  String get _currentDeliveryEta {
    final delay = _delayModelFor(_selectedTimeOption);
    if (delay?.formattedDeliverBy != null) {
      return 'Livraison avant ${delay!.formattedDeliverBy}';
    }
    switch (_selectedTimeOption) {
      case 'asap':
        return 'Livraison ~22 min';
      case '30min':
        return 'Livraison dans 52 min';
      case '2hours':
      default:
        return 'Livraison dans 1 h 33 min';
    }
  }

  String get _actionButtonText {
    return 'Saisissez les détails';
  }

  // --- MODAL 1 : OPTIONS (Image 3) ---
  void _openOptionsModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          decoration: const BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.of(ctx).padding.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              const SizedBox(height: 18),
              Text(
                'Options',
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.slateDark,
                ),
              ),
              const SizedBox(height: 16),
              // Sac de livraison isotherme + Switch
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sac de livraison isotherme',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.slateDark,
                          ),
                        ),
                        if (_insulatedBagFee > 0) ...[
                          const SizedBox(height: 2),
                          Text(
                            '+$_insulatedBagFee F',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.neutralIconGrey,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  CupertinoSwitch(
                    value: _isThermalBagEnabled,
                    activeColor: AppColors.primary,
                    trackColor: AppColors.grayBorderMedium,
                    onChanged: (val) {
                      setModalState(() => _isThermalBagEnabled = val);
                      setState(() => _isThermalBagEnabled = val);
                      widget.deliveryBloc?.add(DeliveryInsulatedBagToggled(val));
                    },
                  ),
                ],
              ),
              const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),
              const SizedBox(height: 4),

              // Instructions du Coursier >
              InkWell(
                onTap: () {
                  _openInstructionsModal();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Instructions du Coursier',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppColors.slateDark,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        color: AppColors.slateDark,
                        size: 24,
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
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
                      fontSize: 16,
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

  // --- MODAL 2 : INSTRUCTIONS DU COURSIER (Image 4) ---
  void _openInstructionsModal() {
    final controller = TextEditingController(text: _courierInstructions);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          final bottomPadding = MediaQuery.of(ctx).padding.bottom;

          return Container(
            decoration: const BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              bottomInset + bottomPadding + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                  const SizedBox(height: 18),
                  Text(
                    'Instructions du Coursier',
                    style: GoogleFonts.inter(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: AppColors.slateDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Expliquez précisément ce dont vous avez besoin afin que le coursier puisse traiter votre demande dans les meilleures conditions.',
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w400,
                      color: AppColors.slateDarkSecondary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.slateLightBg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        TextField(
                          controller: controller,
                          maxLines: 5,
                          maxLength: 4000,
                          onChanged: (_) => setModalState(() {}),
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            color: AppColors.slateDark,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Saisissez les instructions...',
                            hintStyle: GoogleFonts.inter(
                              fontSize: 15,
                              color: AppColors.neutralPlaceholder,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            counterText: '',
                          ),
                        ),
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Text(
                            '${controller.text.length}/4000',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: AppColors.neutralPlaceholder,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.neutralInputBg,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Assistant will help out',
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.slateDark,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'If you need to pick up an order or run an errand',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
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
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: () {
                        final note = controller.text.trim();
                        setState(() {
                          _courierInstructions = note;
                        });
                        // Connecté au champ "pickupNote" de POST /v1/deliveries/quote (et courierNote à la commande)
                        widget.deliveryBloc?.add(
                          DeliveryPickupNoteUpdated(
                            note: note,
                            pickup: _pickupLocation,
                            dropoff: _destinationLocation,
                            dropoffAddress: _destinationAddress,
                          ),
                        );
                        Navigator.of(ctx).pop();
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
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // --- MODAL 3 : COURSIER (Image 5) ---
  void _openCourierModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          decoration: const BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.of(ctx).padding.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
              const SizedBox(height: 18),
              Text(
                'Coursier',
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.slateDark,
                ),
              ),
              const SizedBox(height: 18),
              // Option 1: N'importe quel coursier à proximité
              InkWell(
                onTap: () {
                  setModalState(() => _courierChoice = 'any');
                  setState(() => _courierChoice = 'any');
                  widget.deliveryBloc?.add(const DeliveryCategorySelected('moto'));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'N\'importe quel coursier à proximité',
                                style: GoogleFonts.inter(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.slateDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: AppColors.neutralPlaceholder,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _courierChoice == 'any'
                              ? AppColors.primary
                              : AppColors.slateLightBg,
                        ),
                        child: _courierChoice == 'any'
                            ? const Icon(
                                Icons.check,
                                color: AppColors.white,
                                size: 16,
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

              // Option 2: Coursier en voiture
              InkWell(
                onTap: () {
                  setModalState(() => _courierChoice = 'car');
                  setState(() => _courierChoice = 'car');
                  widget.deliveryBloc?.add(const DeliveryCategorySelected('cargo'));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Coursier en voiture',
                          style: GoogleFonts.inter(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.slateDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _courierChoice == 'car'
                              ? AppColors.primary
                              : AppColors.slateLightBg,
                        ),
                        child: _courierChoice == 'car'
                            ? const Icon(
                                Icons.check,
                                color: AppColors.white,
                                size: 16,
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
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
            ],
          ),
        ),
      ),
    );
  }

  void _submitOrder() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (ctx) => DeliveryOrderDetailsPage(
          pickupAddress: _pickupAddress,
          destinationAddress: _destinationAddress,
          pickupLocation: _pickupLocation,
          destinationLocation: _destinationLocation,
          pickupDetails: _pickupDetails,
          destinationDetails: _destinationDetails,
          initialStops: List<DeliveryStopPoint>.unmodifiable(_stops),
          selectedTimeOption: _selectedTimeOption,
          courierChoice: _courierChoice,
          estimatedPrice: _activeOption?.fromPrice ?? widget.estimatedPrice,
          insulatedBag: _isThermalBagEnabled,
          courierNote: _courierInstructions,
          quote: _currentQuote,
          selectedOption: _activeOption,
          deliveryBloc: widget.deliveryBloc,
          placesService: widget.placesService,
          onAddressesUpdated: (pickup, pickupLoc, dest, destLoc) {
            setState(() {
              _pickupAddress = pickup;
              if (pickupLoc != null) _pickupLocation = pickupLoc;
              _destinationAddress = dest;
              if (destLoc != null) _destinationLocation = destLoc;
            });
            widget.onAddressesUpdated?.call(
              pickup,
              pickupLoc,
              dest,
              destLoc,
            );
          },
          onStopsUpdated: (updatedStops) {
            if (!mounted || updatedStops.isEmpty) return;
            setState(() {
              _stops = List<DeliveryStopPoint>.from(
                updatedStops.take(AppConstants.maxDeliveryStops),
              );
              _destinationAddress = _stops.last.address;
              _destinationLocation = _stops.last.location;
              _destinationDetails = _stops.last.details;
            });
            widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
            widget.onStopsUpdated?.call(_stops);
          },
          onDetailsUpdated: (pickupDet, destDet) {
            setState(() {
              _pickupDetails = pickupDet;
              _destinationDetails = destDet;
            });
            widget.onDetailsUpdated?.call(pickupDet, destDet);
          },
        ),
      ),
    );

    if (result == true && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _openPickupDetails() async {
    final result = await DeliveryAddressDetailsModal.show(
      context,
      address: _pickupAddress,
      location: _pickupLocation,
      isPickup: true,
      initialDetails: _pickupDetails,
      placesService: widget.placesService ?? PlacesService(),
      onEditAddress: _editPickupAddressDirectly,
      onSave: (details) {
        if (!mounted) return;
        setState(() {
          _pickupDetails = details;
          if (details.address.isNotEmpty) {
            _pickupAddress = details.address;
          }
          if (details.location != null) {
            _pickupLocation = details.location!;
          }
        });
        widget.onAddressesUpdated?.call(
          _pickupAddress,
          _pickupLocation,
          _destinationAddress,
          _destinationLocation,
        );
        widget.onDetailsUpdated?.call(
          _pickupDetails,
          _destinationDetails,
        );
      },
    );
    if (result != null && mounted) {
      setState(() {
        _pickupDetails = result;
        if (result.address.isNotEmpty) {
          _pickupAddress = result.address;
        }
        if (result.location != null) {
          _pickupLocation = result.location!;
        }
      });
      widget.onAddressesUpdated?.call(
        _pickupAddress,
        _pickupLocation,
        _destinationAddress,
        _destinationLocation,
      );
      widget.onDetailsUpdated?.call(
        _pickupDetails,
        _destinationDetails,
      );
    }
  }

  Future<void> _editPickupAddressDirectly() async {
    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: widget.placesService ?? PlacesService(),
      pickupLocation: _pickupLocation,
      isPickup: true,
      title: 'Point de départ',
    );
    if (result != null && mounted) {
      final newLoc = LatLng(result.latitude, result.longitude);
      final newAddr = result.mainText.isNotEmpty
          ? result.mainText
          : result.fullAddress;
      setState(() {
        _pickupAddress = newAddr;
        _pickupLocation = newLoc;
      });
      widget.onAddressesUpdated?.call(
        _pickupAddress,
        _pickupLocation,
        _destinationAddress,
        _destinationLocation,
      );
    }
  }

  Future<void> _openStopDetails(int index) async {
    if (index < 0 || index >= _stops.length) return;
    final stop = _stops[index];

    void applyDetails(DeliveryAddressDetails details) {
      if (!mounted) return;
      final newAddr =
          details.address.isNotEmpty ? details.address : stop.address;
      final newLoc = details.location ?? stop.location;
      setState(() {
        _stops[index] = stop.copyWith(
          address: newAddr,
          location: newLoc,
          details: details,
        );
        _destinationAddress = _stops.last.address;
        _destinationLocation = _stops.last.location;
        _destinationDetails = _stops.last.details;
      });
      widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
      widget.onStopsUpdated?.call(_stops);
      widget.onAddressesUpdated?.call(
        _pickupAddress,
        _pickupLocation,
        _destinationAddress,
        _destinationLocation,
      );
      widget.onDetailsUpdated?.call(
        _pickupDetails,
        _destinationDetails,
      );
    }

    final result = await DeliveryAddressDetailsModal.show(
      context,
      address: stop.address,
      location: stop.location,
      isPickup: false,
      initialDetails: stop.details,
      placesService: widget.placesService ?? PlacesService(),
      onEditAddress: () => _editStopAddressDirectly(index),
      onSave: applyDetails,
    );
    if (result != null && mounted) {
      applyDetails(result);
    }
  }

  Future<void> _editStopAddressDirectly(int index) async {
    if (index < 0 || index >= _stops.length) return;
    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: widget.placesService ?? PlacesService(),
      pickupLocation: _pickupLocation,
      isPickup: false,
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
        _destinationAddress = _stops.last.address;
        _destinationLocation = _stops.last.location;
      });
      widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
      widget.onStopsUpdated?.call(_stops);
      widget.onAddressesUpdated?.call(
        _pickupAddress,
        _pickupLocation,
        _destinationAddress,
        _destinationLocation,
      );
    }
  }

  Future<void> _addStopAddress() async {
    if (!_canAddMoreStops) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Maximum ${AppConstants.maxDeliveryIntermediateStops} arrêts intermédiaires atteint.',
            style: GoogleFonts.inter(fontWeight: FontWeight.w600),
          ),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
      return;
    }

    final result = await DeliveryDestinationSearchModal.show(
      context,
      placesService: widget.placesService ?? PlacesService(),
      pickupLocation: _pickupLocation,
      isPickup: false,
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
          // Insérer l'arrêt intermédiaire AVANT la destination finale (entre départ et arrivée)
          _stops.insert(_stops.length - 1, newStop);
        } else {
          _stops.add(newStop);
        }
        _destinationAddress = _stops.last.address;
        _destinationLocation = _stops.last.location;
      });
      widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
      widget.onStopsUpdated?.call(_stops);
    }
  }

  Future<void> _openItinerary() async {
    final result = await DeliveryItineraryPage.show(
      context,
      pickupLocation: _pickupLocation,
      pickupAddress: _pickupAddress,
      destinationLocation: _destinationLocation,
      destinationAddress: _destinationAddress,
      initialStops: List<DeliveryStopPoint>.unmodifiable(_stops),
      placesService: widget.placesService ?? PlacesService(),
      backendPolylinePoints: _currentQuote?.polylinePoints,
      backendTraffic: _currentQuote?.traffic,
      deliveryBloc: widget.deliveryBloc,
    );

    if (result != null && mounted) {
      final updatedStops = result.stops.isNotEmpty
          ? result.stops
          : [
              DeliveryStopPoint(
                id: 'delivery_stop_0',
                address: result.destinationAddress,
                location: result.destinationLocation,
              ),
            ];
      setState(() {
        _pickupAddress = result.pickupAddress;
        _pickupLocation = result.pickupLocation;
        _stops = List<DeliveryStopPoint>.from(
          updatedStops.take(AppConstants.maxDeliveryStops),
        );
        _destinationAddress = _stops.last.address;
        _destinationLocation = _stops.last.location;
        _destinationDetails = _stops.last.details;
      });
      widget.deliveryBloc?.add(DeliveryStopsSynced(_stops));
      widget.onStopsUpdated?.call(_stops);
      widget.onAddressesUpdated?.call(
        result.pickupAddress,
        result.pickupLocation,
        _destinationAddress,
        _destinationLocation,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isMoto = widget.deliveryType.toLowerCase() == 'moto';
    final bottomPadding = mediaQuery.padding.bottom;

    return Container(
      height: mediaQuery.size.height * 0.94,
      decoration: const BoxDecoration(
        color: AppColors.slateLightBg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Contenu défilable avec en-tête d'adresses collapsible synchronisé
          Expanded(
            child: CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _AddressCardHeaderDelegate(
                    pickupAddress: _pickupAddress,
                    stops: List<DeliveryStopPoint>.unmodifiable(_stops),
                    canAddMoreStops: _canAddMoreStops,
                    onOpenPickupDetails: _openPickupDetails,
                    onOpenStopDetails: _openStopDetails,
                    onOpenItinerary: _openItinerary,
                    onAddAddress: _addStopAddress,
                    onEditPickup: _openPickupDetails,
                    onClose: () => Navigator.of(context).pop(),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      children: [
                        // 2. CARTE PRINCIPALE : Véhicule, Poids max, Créneaux horaires
                        _buildVehicleAndOptionsCard(isMoto),

                        const SizedBox(height: 10),

                        // 3. CARTE COURSIER SÉPARÉE (seule)
                        _buildCourierCard(),

                        const SizedBox(height: 10),

                        // 4. CARTE OPTIONS SÉPARÉE (seule)
                        _buildOptionsCard(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 5. BARRE INFÉRIEURE FIXE (Images 1 & 2)
          _buildBottomBar(bottomPadding),
        ],
      ),
    );
  }

  // --- WIDGET 2 : CARTE DU VÉHICULE & CRÉNEAUX HORAIRES ---
  Widget _buildVehicleAndOptionsCard(bool isMoto) {
    final effectiveIsMoto = _courierChoice != 'car';
    final maxWeightKg = _currentQuote?.maxWeightKg ?? 10;
    final asapLabel = _delayModelFor('asap')?.label.isNotEmpty == true
        ? _delayModelFor('asap')!.label
        : 'Dès que possible';
    final plus30Label = _delayModelFor('30min')?.label.isNotEmpty == true
        ? _delayModelFor('30min')!.label
        : '30 minutes de plus';
    final in2hLabel = _delayModelFor('2hours')?.label.isNotEmpty == true
        ? _delayModelFor('2hours')!.label
        : 'Dans 2 heures';

    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.pureBlack.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Illustration avec dimensions du colis (Unknown.webp)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 8),
              child: Image.asset(
                effectiveIsMoto
                    ? 'assets/images/motodim.webp'
                    : 'assets/images/livrcar.png',
                height: 148,
                fit: BoxFit.contain,
              ),
            ),
          ),

          // Poids maximal et description complète sans coupure
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                children: [
                  Text(
                    effectiveIsMoto
                        ? 'Poids maximal : $maxWeightKg kg'
                        : 'Poids maximal : 500 kg',
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.slateDark,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    effectiveIsMoto
                        ? 'Livré par coursiers à pied à proximité, en voiture ou en deux-roues'
                        : 'Transportez de gros volumes en toute sérénité',
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: AppColors.neutralIconGrey,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),
          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // 1. Créneau : Dès que possible (ASAP)
          _buildTimeOptionTile(
            id: 'asap',
            title: asapLabel,
            price: 'à partir de ${_slotPriceFor('asap')} F',
            hasInfo: false,
          ),
          const Divider(
            height: 1,
            thickness: 0.8,
            indent: 16,
            endIndent: 16,
            color: AppColors.slateLightBg,
          ),

          // 2. Créneau : 30 minutes de plus (PLUS_30)
          _buildTimeOptionTile(
            id: '30min',
            title: plus30Label,
            price: 'à partir de ${_slotPriceFor('30min')} F',
            hasInfo: true,
          ),
          const Divider(
            height: 1,
            thickness: 0.8,
            indent: 16,
            endIndent: 16,
            color: AppColors.slateLightBg,
          ),

          // 3. Créneau : Dans 2 heures (IN_2H)
          _buildTimeOptionTile(
            id: '2hours',
            title: in2hLabel,
            price: 'à partir de ${_slotPriceFor('2hours')} F',
            hasInfo: true,
          ),

          // 4. Information claire si créneau différé (30 min ou 2 heures)
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: DeliveryScheduledSearchBanner.isScheduledDelay(
              _selectedTimeOption,
            )
                ? DeliveryScheduledSearchBanner(
                    key: ValueKey('scheduled_banner_$_selectedTimeOption'),
                    timeOptionId: _selectedTimeOption,
                    delayOption: _delayModelFor(_selectedTimeOption),
                    margin: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }

  // --- WIDGET 3 : CARTE COURSIER SÉPARÉE (Image 2) ---
  Widget _buildCourierCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.pureBlack.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: AppColors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: _openCourierModal,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Coursier • ',
                          style: GoogleFonts.inter(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.slateDark,
                          ),
                        ),
                        TextSpan(
                          text: _courierChoice == 'any'
                              ? 'N\'importe quel coursier à proximité'
                              : 'Coursier en voiture',
                          style: GoogleFonts.inter(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: AppColors.neutralIconGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right,
                  color: AppColors.neutralPlaceholder,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- WIDGET 4 : CARTE OPTIONS SÉPARÉE (Image 2) ---
  Widget _buildOptionsCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.pureBlack.withOpacity(0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: AppColors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: _openOptionsModal,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Text(
                  'Options',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.slateDark,
                  ),
                ),
                const Spacer(),
                if (_isThermalBagEnabled)
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.slateLightBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Sac isotherme',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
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
      ),
    );
  }

  // --- WIDGET 5 : BARRE INFÉRIEURE FIXE ---
  Widget _buildBottomBar(double bottomPadding) {
    return Container(
      padding: EdgeInsets.fromLTRB(18, 14, 18, bottomPadding + 12),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [
          BoxShadow(
            color: AppColors.pureBlack.withOpacity(0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Ligne supérieure de la barre : Délais & Tarif
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _currentPickupEta,
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slateDark,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _currentDeliveryEta,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.neutralIconGrey,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'à partir de $_currentPrice F',
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.slateDark,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Ligne inférieure de la barre : Moyen de paiement & Bouton d'action
          Row(
            children: [
              // Moyen de paiement
              ValueListenableBuilder<String>(
                valueListenable: PaymentMethodsService().selectedCodeNotifier,
                builder: (context, code, _) {
                  final assetPath =
                      PaymentMethodsService.getAssetForCode(code);
                  final isCash = code.toUpperCase().trim() == 'CASH';

                  return Material(
                    color: AppColors.slateLightBg,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: () => PaymentMethodModal.show(context),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        height: 52,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            isCash
                                ? Image.asset(
                                    assetPath,
                                    width: 32,
                                    height: 24,
                                    fit: BoxFit.contain,
                                  )
                                : ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: Image.asset(
                                      assetPath,
                                      width: 24,
                                      height: 24,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Paiement',
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.neutralPlaceholder,
                                  ),
                                ),
                                Text(
                                  isCash ? 'Espèces' : code,
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.slateDark,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(width: 10),

              // Bouton rouge d'action
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: ElevatedButton(
                    onPressed: _submitOrder,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      _actionButtonText,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.white,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showTimeOptionInfoModal({required String id, required String title}) {
    DeliveryTimeOptionInfoModal.show(
      context,
      title: title,
      timeOptionId: id,
      delayOption: _delayModelFor(id),
    );
  }

  Widget _buildTimeOptionTile({
    required String id,
    required String title,
    required String price,
    required bool hasInfo,
  }) {
    final isSelected = _selectedTimeOption == id;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          // En cliquant sur le texte du créneau ou sur l'icône info (i) -> sélectionne et ouvre le modal d'info
          Expanded(
            child: InkWell(
              onTap: () {
                setState(() => _selectedTimeOption = id);
                widget.deliveryBloc?.add(DeliveryDelaySelected(id));
                if (hasInfo) {
                  _showTimeOptionInfoModal(id: id, title: title);
                }
              },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.slateDark,
                        ),
                      ),
                    ),
                    if (hasInfo) ...[
                      const SizedBox(width: 6),
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 17,
                        color: AppColors.neutralPlaceholder,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          // En cliquant sur le prix ou le bouton radio -> sélectionne directement l'option
          InkWell(
            onTap: () {
              setState(() => _selectedTimeOption = id);
              widget.deliveryBloc?.add(DeliveryDelaySelected(id));
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    price,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.slateDark,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? AppColors.primary : AppColors.slateLightBg,
                    ),
                    child: isSelected
                        ? const Icon(
                            Icons.check,
                            color: AppColors.white,
                            size: 15,
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// En-tête sliver persistant pour la carte d'adresses Express (1 à 3 adresses de livraison)
/// Lors du défilement vers le haut, les adresses et les boutons d'action
/// remontent et disparaissent en douceur sous la barre figée Express qui reste visible en haut avec sa croix.
class _AddressCardHeaderDelegate extends SliverPersistentHeaderDelegate {
  final String pickupAddress;
  final List<DeliveryStopPoint> stops;
  final bool canAddMoreStops;
  final VoidCallback? onOpenPickupDetails;
  final ValueChanged<int>? onOpenStopDetails;
  final VoidCallback? onOpenItinerary;
  final VoidCallback? onAddAddress;
  final VoidCallback? onEditPickup;
  final VoidCallback? onClose;

  _AddressCardHeaderDelegate({
    required this.pickupAddress,
    required this.stops,
    this.canAddMoreStops = true,
    this.onOpenPickupDetails,
    this.onOpenStopDetails,
    this.onOpenItinerary,
    this.onAddAddress,
    this.onEditPickup,
    this.onClose,
  });

  double get _extraStopsHeight => math.max(0, stops.length - 1) * 63.0;

  @override
  double get minExtent => 78.0;

  @override
  double get maxExtent => 264.0 + _extraStopsHeight;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final fullCardHeight = 246.0 + _extraStopsHeight;
    final currentCardHeight = math.max(60.0, fullCardHeight - shrinkOffset);
    final progress = (shrinkOffset / (fullCardHeight - 60.0)).clamp(0.0, 1.0);
    final hasMultipleStops = stops.length > 1;

    return Container(
      color: AppColors.slateLightBg,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Container(
        height: currentCardHeight,
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: AppColors.pureBlack.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // 1. Section défilable des adresses : remonte et s'estompe sous l'en-tête Express
              Positioned(
                left: 0,
                right: 0,
                top: 60.0 - shrinkOffset,
                child: Opacity(
                  opacity: (1.0 - progress * 1.6).clamp(0.0, 1.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Divider(
                        height: 1,
                        thickness: 0.8,
                        color: AppColors.slateLightBg,
                      ),

                      // Point de départ (toute la ligne horizontale ouvre le modal de détails)
                      InkWell(
                        onTap: onOpenPickupDetails ?? onEditPickup,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: AppColors.darkMarker,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.inventory_2_outlined,
                                  color: AppColors.white,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Point de départ',
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.neutralPlaceholder,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      pickupAddress,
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
                              const Icon(
                                Icons.chevron_right,
                                color: AppColors.neutralPlaceholder,
                                size: 22,
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Arrêts intermédiaires numérotés (1, 2, 3) + Destination finale (drapeau)
                      for (int i = 0; i < stops.length; i++) ...[
                        const Divider(
                          height: 1,
                          thickness: 0.8,
                          indent: 64,
                          endIndent: 16,
                          color: AppColors.slateLightBg,
                        ),
                        InkWell(
                          key: Key('delivery_form_stop_row_$i'),
                          onTap: () => onOpenStopDetails?.call(i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                if (hasMultipleStops && i < stops.length - 1)
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: AppColors.slateLightBg,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      '${i + 1}',
                                      style: GoogleFonts.inter(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.slateDark,
                                      ),
                                    ),
                                  )
                                else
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
                                        (hasMultipleStops &&
                                                i < stops.length - 1)
                                            ? 'Arrêt ${i + 1}'
                                            : 'Destination',
                                        style: GoogleFonts.inter(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.neutralPlaceholder,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        stops[i].address,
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
                                const Icon(
                                  Icons.chevron_right,
                                  color: AppColors.neutralPlaceholder,
                                  size: 22,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],

                      const Divider(
                        height: 1,
                        thickness: 0.8,
                        color: AppColors.slateLightBg,
                      ),

                      // Boutons capsules : + Adresse & Itinéraire
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                        child: Row(
                          children: [
                            Material(
                              color: AppColors.slateLightBg,
                              borderRadius: BorderRadius.circular(20),
                              child: InkWell(
                                key: const Key('delivery_form_add_address_button'),
                                onTap: onAddAddress,
                                borderRadius: BorderRadius.circular(20),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Opacity(
                                    opacity: canAddMoreStops ? 1.0 : 0.45,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.add,
                                          size: 18,
                                          color: AppColors.slateDark,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Adresse',
                                          style: GoogleFonts.inter(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.slateDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Material(
                              color: AppColors.slateLightBg,
                              borderRadius: BorderRadius.circular(20),
                              child: InkWell(
                                key: const Key('delivery_form_itinerary_button'),
                                onTap: onOpenItinerary ?? onClose,
                                borderRadius: BorderRadius.circular(20),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.map_outlined,
                                        size: 18,
                                        color: AppColors.slateDark,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Itinéraire',
                                        style: GoogleFonts.inter(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.slateDark,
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
                    ],
                  ),
                ),
              ),

              // 2. En-tête Express figé à top: 0 avec fond blanc opaque
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 60.0,
                child: Container(
                  color: AppColors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(
                          'assets/images/box.jpg',
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Express',
                        style: GoogleFonts.inter(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: AppColors.slateDark,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const Spacer(),
                      Material(
                        color: AppColors.slateLightBg,
                        shape: const CircleBorder(),
                        child: InkWell(
                          onTap: onClose,
                          customBorder: const CircleBorder(),
                          child: const SizedBox(
                            width: 34,
                            height: 34,
                            child: Center(
                              child: Icon(
                                Icons.close,
                                color: AppColors.neutralIconGrey,
                                size: 18,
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
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _AddressCardHeaderDelegate oldDelegate) {
    return pickupAddress != oldDelegate.pickupAddress ||
        canAddMoreStops != oldDelegate.canAddMoreStops ||
        !listEquals(stops, oldDelegate.stops);
  }
}

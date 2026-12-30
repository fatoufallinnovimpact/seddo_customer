import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';

/// Modal affichant les détails de la commande en cours dans des tons noir / blanc / gris épurés.
class DeliveryOrderSummaryModal extends StatelessWidget {
  final int price;
  final String paymentMethod;
  final String serviceClass;
  final DateTime orderDate;
  final DeliveryOrderModel? order;
  final List<RideStopQuoteModel> stops;
  final String? pickupAddress;
  final String? destinationAddress;

  const DeliveryOrderSummaryModal({
    super.key,
    required this.price,
    this.paymentMethod = 'Espèces',
    this.serviceClass = 'Express Moto',
    required this.orderDate,
    this.order,
    this.stops = const [],
    this.pickupAddress,
    this.destinationAddress,
  });

  static Future<void> show(
    BuildContext context, {
    required int price,
    String paymentMethod = 'Espèces',
    String serviceClass = 'Express Moto',
    DateTime? orderDate,
    DeliveryOrderModel? order,
    List<RideStopQuoteModel> stops = const [],
    String? pickupAddress,
    String? destinationAddress,
  }) {
    final effectivePrice = (order?.price ?? 0) > 0 ? order!.price : price;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => DeliveryOrderSummaryModal(
        price: effectivePrice,
        paymentMethod: paymentMethod,
        serviceClass: serviceClass,
        orderDate: orderDate ?? order?.createdAt?.toLocal() ?? DateTime.now(),
        order: order,
        stops: stops,
        pickupAddress: pickupAddress,
        destinationAddress: destinationAddress,
      ),
    );
  }

  /// Format complet : "Vendredi 4 décembre à 10h45"
  String _formatDate(DateTime date) {
    const days = [
      'Lundi',
      'Mardi',
      'Mercredi',
      'Jeudi',
      'Vendredi',
      'Samedi',
      'Dimanche',
    ];
    const months = [
      'janvier',
      'février',
      'mars',
      'avril',
      'mai',
      'juin',
      'juillet',
      'août',
      'septembre',
      'octobre',
      'novembre',
      'décembre',
    ];
    final dayName = days[date.weekday - 1];
    final monthName = months[date.month - 1];
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$dayName ${date.day} $monthName à ${hour}h$minute';
  }

  String _formatTime(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${hour}h$minute';
  }

  Widget _buildPaymentIcon() {
    final raw = '${order?.payment.method ?? ''} $paymentMethod'.toUpperCase();
    if (raw.contains('WAVE')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          AppConstants.assetWaveLogo,
          width: 34,
          height: 34,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(
            Icons.account_balance_wallet_outlined,
            color: AppColors.slateDark,
            size: 22,
          ),
        ),
      );
    }
    if (raw.contains('ORANGE') || raw.contains('OM')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          AppConstants.assetOrangeMoneyLogo,
          width: 34,
          height: 34,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Icon(
            Icons.account_balance_wallet_outlined,
            color: AppColors.slateDark,
            size: 22,
          ),
        ),
      );
    }
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.slateBorder, width: 0.8),
      ),
      padding: const EdgeInsets.all(4),
      child: Image.asset(
        AppConstants.assetCashLogo,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Icon(
          Icons.payments_outlined,
          color: AppColors.slateDark,
          size: 20,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final formattedDate = _formatDate(orderDate);
    final effectivePrice = (order?.price ?? 0) > 0 ? order!.price : price;
    final ref = order?.ref.trim() ?? '';
    final code = order?.code?.trim() ?? '';
    final isCar = (order?.category ?? '').toUpperCase().contains('CAR') ||
        serviceClass.toLowerCase().contains('voiture');
    final paymentMsg = order?.payment.message?.trim() ?? '';
    final pickupBy = order?.pickupBy;
    final deliverBy = order?.deliverBy;
    final effectiveStops =
        (order?.stops.isNotEmpty == true) ? order!.stops : stops;
    final effectivePickupAddr = (order?.pickupAddress?.trim().isNotEmpty == true)
        ? order!.pickupAddress!.trim()
        : (pickupAddress?.trim() ?? '');
    final effectiveDropoffAddr =
        (order?.dropoffAddress?.trim().isNotEmpty == true)
            ? order!.dropoffAddress!.trim()
            : (destinationAddress?.trim() ?? '');

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Poignée de tirage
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
            const SizedBox(height: 16),

            // En-tête : titre + bouton fermer
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Détails de la commande',
                    style: GoogleFonts.inter(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: AppColors.slateDark,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                Material(
                  color: AppColors.slateLightBg,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    customBorder: const CircleBorder(),
                    child: const SizedBox(
                      width: 34,
                      height: 34,
                      child: Icon(
                        Icons.close_rounded,
                        color: AppColors.slateDark,
                        size: 19,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            // Badge Référence explicite ("Référence : SD-1717")
            if (ref.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.neutralInputBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.slateBorder, width: 0.9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.tag_rounded,
                      size: 14,
                      color: AppColors.slateDark,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Référence : $ref',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slateDark,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Carte dédiée au Code de remise (cases individuelles élégantes en noir/blanc/gris)
            if (code.isNotEmpty) ...[
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.neutralInputBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.slateBorder, width: 0.9),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.slateDark,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.lock_outline_rounded,
                            color: AppColors.white,
                            size: 17,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Code de remise',
                                style: GoogleFonts.inter(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.slateDark,
                                ),
                              ),
                              Text(
                                'À communiquer au destinataire',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: AppColors.neutralIconGrey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: () {
                            Clipboard.setData(ClipboardData(text: code));
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Code $code copié',
                                    style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  backgroundColor: AppColors.slateDark,
                                  behavior: SnackBarBehavior.floating,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.slateBorder,
                                width: 0.9,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.copy_rounded,
                                  size: 14,
                                  color: AppColors.slateDark,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Copier',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.slateDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: code.split('').map((digit) {
                        return Container(
                          width: 48,
                          height: 52,
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.slateBorder,
                              width: 1.1,
                            ),
                          ),
                          child: Text(
                            digit,
                            style: GoogleFonts.inter(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: AppColors.slateDark,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),

            // Carte récapitulative monochrome (Service + Date, Prix, Modalité de paiement)
            Container(
              decoration: BoxDecoration(
                color: AppColors.neutralInputBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.slateBorder, width: 0.8),
              ),
              child: Column(
                children: [
                  // 1. Service & Date complète
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppColors.slateBorder,
                              width: 0.8,
                            ),
                          ),
                          child: Icon(
                            isCar
                                ? Icons.directions_car_outlined
                                : Icons.two_wheeler_rounded,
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
                                serviceClass,
                                style: GoogleFonts.inter(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.slateDark,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                formattedDate,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.neutralIconGrey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Divider(
                      height: 1,
                      thickness: 0.8,
                      color: AppColors.slateBorder,
                    ),
                  ),

                  // 1b. Heure de prise en charge & livraison estimées (pickupBy / deliverBy)
                  if (pickupBy != null || deliverBy != null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: AppColors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.slateBorder,
                                width: 0.8,
                              ),
                            ),
                            child: const Icon(
                              Icons.schedule_rounded,
                              color: AppColors.slateDark,
                              size: 19,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Row(
                              children: [
                                if (pickupBy != null)
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Prise en charge',
                                          style: GoogleFonts.inter(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.neutralIconGrey,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _formatTime(pickupBy),
                                          style: GoogleFonts.inter(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.slateDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (pickupBy != null && deliverBy != null)
                                  Container(
                                    width: 1,
                                    height: 30,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    color: AppColors.slateBorder,
                                  ),
                                if (deliverBy != null)
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Livraison estimée',
                                          style: GoogleFonts.inter(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.neutralIconGrey,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _formatTime(deliverBy),
                                          style: GoogleFonts.inter(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.slateDark,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(
                        height: 1,
                        thickness: 0.8,
                        color: AppColors.slateBorder,
                      ),
                    ),
                  ],

                  // 1c. Itinéraire avec arrêts intermédiaires (Expéditeur -> Arrêts 1..N -> Destinataire)
                  if (effectiveStops.isNotEmpty) ...[
                    Padding(
                      key: const Key('delivery_summary_stops_section'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Itinéraire',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.neutralIconGrey,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (effectivePickupAddr.isNotEmpty) ...[
                            Row(
                              children: [
                                const Icon(
                                  Icons.hail_rounded,
                                  size: 18,
                                  color: AppColors.slateDark,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    effectivePickupAddr,
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.slateDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],
                          for (int i = 0; i < effectiveStops.length; i++) ...[
                            Row(
                              key: Key('delivery_summary_stop_$i'),
                              children: [
                                Container(
                                  width: 20,
                                  height: 20,
                                  decoration: const BoxDecoration(
                                    color: AppColors.slateCharcoal,
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '${i + 1}',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Arrêt ${i + 1}',
                                        style: GoogleFonts.inter(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.neutralIconGrey,
                                        ),
                                      ),
                                      Text(
                                        effectiveStops[i]
                                                .address
                                                .trim()
                                                .isNotEmpty
                                            ? effectiveStops[i].address.trim()
                                            : 'Arrêt ${i + 1}',
                                        style: GoogleFonts.inter(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.slateDark,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (effectiveDropoffAddr.isNotEmpty)
                            Row(
                              children: [
                                const Icon(
                                  Icons.flag_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    effectiveDropoffAddr,
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.slateDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Divider(
                        height: 1,
                        thickness: 0.8,
                        color: AppColors.slateBorder,
                      ),
                    ),
                  ],

                  // 2. Prix de la course
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppColors.slateBorder,
                              width: 0.8,
                            ),
                          ),
                          child: const Icon(
                            Icons.receipt_long_outlined,
                            color: AppColors.slateDark,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Prix de la course',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.neutralIconGrey,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '$effectivePrice F',
                                style: GoogleFonts.inter(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.slateDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Divider(
                      height: 1,
                      thickness: 0.8,
                      color: AppColors.slateBorder,
                    ),
                  ),

                  // 3. Modalité de paiement + icône associée (Wave / Orange Money / Espèces)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _buildPaymentIcon(),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Modalité de paiement',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.neutralIconGrey,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                paymentMethod,
                                style: GoogleFonts.inter(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.slateDark,
                                ),
                              ),
                              if (paymentMsg.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  paymentMsg,
                                  style: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w400,
                                    color: AppColors.neutralIconGrey,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

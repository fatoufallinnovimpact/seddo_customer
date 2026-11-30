import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:seddo/core/utils/app_colors.dart';

/// Modal affichant les détails de la commande en cours (Image 3)
class DeliveryOrderSummaryModal extends StatelessWidget {
  final int price;
  final String paymentMethod;
  final String serviceClass;
  final DateTime orderDate;

  const DeliveryOrderSummaryModal({
    super.key,
    required this.price,
    this.paymentMethod = 'Espèces',
    this.serviceClass = 'Le jour même',
    required this.orderDate,
  });

  static Future<void> show(
    BuildContext context, {
    required int price,
    String paymentMethod = 'Espèces',
    String serviceClass = 'Le jour même',
    DateTime? orderDate,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => DeliveryOrderSummaryModal(
        price: price,
        paymentMethod: paymentMethod,
        serviceClass: serviceClass,
        orderDate: orderDate ?? DateTime.now(),
      ),
    );
  }

  String _formatDate(DateTime date) {
    const days = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    const months = [
      'janvier', 'février', 'mars', 'avril', 'mai', 'juin',
      'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'
    ];
    final dayName = days[date.weekday - 1];
    final monthName = months[date.month - 1];
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$dayName ${date.day} $monthName $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final capitalizedDate = _formatDate(orderDate);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding + 20),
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
          const SizedBox(height: 18),

          // Titre
          Text(
            'Détails de la commande',
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.slateDark,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 24),

          // 1. Classe de service
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'classe de service $serviceClass',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slateDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                capitalizedDate,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralIconGrey,
                ),
              ),
            ],
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),
          ),

          // 2. Prix
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$price F',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.slateDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Prix',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralIconGrey,
                ),
              ),
            ],
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 14),
            child: Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),
          ),

          // 3. Modalité de paiement
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Modalité de paiement',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slateDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                paymentMethod,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralIconGrey,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

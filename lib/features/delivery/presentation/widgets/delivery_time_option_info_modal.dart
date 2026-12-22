import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_scheduled_search_banner.dart';

/// Modal d'information sur les créneaux horaires de livraison :
/// "30 minutes de plus" et "Dans 2 heures".
class DeliveryTimeOptionInfoModal extends StatelessWidget {
  final String title;
  final String timeOptionId; // '30min' ou '2hours'
  final DeliveryDelayOptionModel? delayOption;

  const DeliveryTimeOptionInfoModal({
    super.key,
    required this.title,
    required this.timeOptionId,
    this.delayOption,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String timeOptionId,
    DeliveryDelayOptionModel? delayOption,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => DeliveryTimeOptionInfoModal(
        title: title,
        timeOptionId: timeOptionId,
        delayOption: delayOption,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final now = DateTime.now();

    // Calcul des horaires selon le devis backend (ou fallback selon le créneau choisi)
    DateTime pickupTime;
    DateTime deliveryTime;

    if (timeOptionId == '30min') {
      pickupTime = now.add(const Duration(minutes: 32));
      deliveryTime = pickupTime.add(const Duration(minutes: 23));
    } else {
      // Dans 2 heures
      pickupTime = now.add(const Duration(minutes: 62));
      deliveryTime = pickupTime.add(const Duration(minutes: 23));
    }

    final pickupFormatted =
        delayOption?.formattedPickupBy ?? DateFormat('HH:mm').format(pickupTime);
    final deliveryFormatted = delayOption?.formattedDeliverBy ??
        DateFormat('HH:mm').format(deliveryTime);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Tiret de drag supérieur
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

          // Titre (ex. "30 minutes de plus" ou "Dans 2 heures")
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.slateDark,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 12),

          // Explication
          Text(
            'Votre commande sera moins chère, mais la recherche d’un coursier ou la livraison pourra prendre plus de temps',
            style: GoogleFonts.inter(
              fontSize: 14.5,
              fontWeight: FontWeight.w400,
              color: AppColors.slateDarkSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),

          // Encart explicatif sur le démarrage différé de la recherche de livreur
          DeliveryScheduledSearchBanner(
            timeOptionId: timeOptionId,
            delayOption: delayOption,
          ),
          const SizedBox(height: 20),

          // Ligne 1 : Prise en charge chez l'expéditeur
          Row(
            children: [
              Expanded(
                child: Text(
                  'Prise en charge chez l’expéditeur',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: AppColors.slateDark,
                  ),
                ),
              ),
              Text(
                pickupFormatted,
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slateDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Ligne 2 : Livraison au destinataire
          Row(
            children: [
              Expanded(
                child: Text(
                  'Livraison au destinataire',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: AppColors.slateDark,
                  ),
                ),
              ),
              Text(
                deliveryFormatted,
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slateDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),

          // Bouton "J'ai compris"
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text(
                'J’ai compris',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';

/// Encart d'information affiché dans le formulaire de livraison lorsque
/// l'utilisateur sélectionne un créneau différé (`PLUS_30` / "30 minutes de plus"
/// ou `IN_2H` / "Dans 2 heures"), afin de l'informer clairement que la recherche
/// de livreur démarrera automatiquement au moment prévu par le backend.
class DeliveryScheduledSearchBanner extends StatelessWidget {
  final String timeOptionId;
  final DeliveryDelayOptionModel? delayOption;
  final EdgeInsetsGeometry? margin;

  const DeliveryScheduledSearchBanner({
    super.key,
    required this.timeOptionId,
    this.delayOption,
    this.margin,
  });

  /// Renvoie `true` si le créneau correspond à un départ différé (`PLUS_30` ou `IN_2H`).
  static bool isScheduledDelay(String delayOrUiId) {
    final normalized = DeliveryDelayOptionModel.apiDelayFromUiId(delayOrUiId);
    return normalized == 'PLUS_30' || normalized == 'IN_2H';
  }

  String get _apiDelay =>
      DeliveryDelayOptionModel.apiDelayFromUiId(timeOptionId);

  String get _pillText {
    final searchStart = delayOption?.formattedSearchStartsAt;
    if (searchStart != null) return 'Dès $searchStart';
    if (_apiDelay == 'PLUS_30') return '+30 min';
    return 'Dans 2 h';
  }

  String get _messageText {
    final searchStart = delayOption?.formattedSearchStartsAt;
    if (searchStart != null) {
      return 'La recherche de livreur démarrera vers $searchStart.';
    }
    if (_apiDelay == 'PLUS_30') {
      return 'La recherche de livreur démarrera dans environ 30 min.';
    }
    return 'La recherche de livreur démarrera dans environ 2 h.';
  }

  @override
  Widget build(BuildContext context) {
    if (!isScheduledDelay(timeOptionId)) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: margin,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.orangeLightBg,
            AppColors.peachLight,
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColors.peachBorder,
          width: 1.1,
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowFaintBlack,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.deliveryTrackerGradientStart,
                  AppColors.primary,
                ],
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(
                  color: AppColors.primaryGlow25,
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: const Icon(
              Icons.schedule_send_rounded,
              color: AppColors.white,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Recherche programmée',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                          letterSpacing: -0.2,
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
                        color: AppColors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: AppColors.peachBorder,
                          width: 0.9,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.access_time_filled_rounded,
                            size: 12,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _pillText,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  _messageText,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.slateDarkSecondary,
                    height: 1.4,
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

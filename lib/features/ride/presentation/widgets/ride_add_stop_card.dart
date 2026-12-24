import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';

/// Carte « Ajouter un arrêt » placée sous « Comment vous trouver ? » dans le modal
/// de choix de course VTC (palette neutre gris, noir et blanc conforme à la maquette).
class RideAddStopCard extends StatelessWidget {
  final List<PlaceSearchResult> stops;
  final VoidCallback onTap;
  final VoidCallback? onPlusTap;

  const RideAddStopCard({
    super.key,
    required this.stops,
    required this.onTap,
    this.onPlusTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasStops = stops.isNotEmpty;
    final title = hasStops
        ? '${stops.length} ${stops.length > 1 ? 'arrêts ajoutés' : 'arrêt ajouté'}'
        : 'Ajouter un arrêt';
    final subtitle = hasStops
        ? stops.map((s) => s.mainText).join(' • ')
        : 'Planifier une ou plusieurs haltes sur votre trajet';

    return Material(
      color: AppColors.grayBgLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppConstants.radiusLg),
        side: const BorderSide(
          color: AppColors.grayBorderDivider,
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('ride_add_stop_card'),
        onTap: onTap,
        splashColor: AppColors.surfaceCoolDivider,
        highlightColor: AppColors.surfaceCoolDivider,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppConstants.spacingMd,
            vertical: AppConstants.spacingUnitXl,
          ),
          child: Row(
            children: [
              // 1. Icône itinéraire / arrêt (noir & blanc)
              SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: SvgPicture.asset(
                    AppConstants.assetRideAddStopRouteIcon,
                    width: 32,
                    height: 32,
                  ),
                ),
              ),
              const SizedBox(width: AppConstants.spacingUnitXl),

              // 2. Titre + sous-titre
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: AppConstants.fontBase,
                        fontWeight: FontWeight.w700,
                        color: AppColors.slateCharcoal,
                        height: 1.25,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppConstants.spacingXxs),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: AppColors.slateMuted,
                        height: 1.3,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppConstants.spacingSm),

              // 3. Bouton rond noir "+" à droite
              GestureDetector(
                key: const Key('ride_add_stop_plus_button'),
                behavior: HitTestBehavior.opaque,
                onTap: onPlusTap ?? onTap,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: AppColors.slateCharcoal,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: SvgPicture.asset(
                    AppConstants.assetRideAddStopPlusIcon,
                    width: 14,
                    height: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/ride/domain/bloc/ride_stops_state.dart';

/// Panneau inférieur « ITINÉRAIRE » affiché après l'ajout d'un arrêt :
/// - Point de départ
/// - Arrêts intermédiaires numérotés (1, 2, 3 max) avec icône corbeille (supprimer)
///   et icône menu burger à droite (modifier via le modal de recherche d'arrêt)
/// - Destination finale avec durée estimée, corbeille et menu burger
/// - Action « + Ajouter un arrêt » (limitée à 3 arrêts max)
/// - Bouton orange « Terminer » pour revenir au choix du véhicule et du prix
class RideItineraryStopsSheet extends StatelessWidget {
  final RideStopsState state;
  final int durationMinutes;
  final ValueChanged<int> onDeleteStop;
  final ValueChanged<int> onEditStop;
  final VoidCallback onDeleteDestination;
  final VoidCallback onEditDestination;
  final VoidCallback onAddStop;
  final VoidCallback onDone;

  const RideItineraryStopsSheet({
    super.key,
    required this.state,
    required this.durationMinutes,
    required this.onDeleteStop,
    required this.onEditStop,
    required this.onDeleteDestination,
    required this.onEditDestination,
    required this.onAddStop,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('ride_itinerary_stops_sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Poignée discrète
        Center(
          child: Container(
            width: AppConstants.circularIconContainerSize,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.dragHandle,
              borderRadius: BorderRadius.circular(AppConstants.radiusXs),
            ),
          ),
        ),
        const SizedBox(height: AppConstants.spacingUnitLg),

        // Titre en gras majuscules : ITINÉRAIRE
        Text(
          'ITINÉRAIRE',
          style: GoogleFonts.inter(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: AppColors.slateCharcoal,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: AppConstants.spacingUnit),

        // Liste défilable si besoin sur petits écrans
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 310),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 1. Point de départ
                _buildDepartureRow(),
                _buildRowDivider(),

                // 2. Arrêts intermédiaires numérotés (1..3)
                for (int i = 0; i < state.stops.length; i++) ...[
                  _buildStopRow(index: i),
                  _buildRowDivider(),
                ],

                // 3. Destination finale
                _buildDestinationRow(),
                _buildRowDivider(),

                // 4. "+ Ajouter un arrêt" (max 3 arrêts)
                _buildAddStopRow(),
              ],
            ),
          ),
        ),

        const SizedBox(height: AppConstants.spacingMd),

        // Bouton principal orange "Terminer"
        SizedBox(
          height: 54,
          child: ElevatedButton(
            key: const Key('ride_itinerary_done_button'),
            onPressed: onDone,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              elevation: AppConstants.elevationNone,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  AppConstants.rideOrderBtnRadius,
                ),
              ),
            ),
            child: Text(
              'Terminer',
              style: GoogleFonts.inter(
                fontSize: AppConstants.fontLg,
                fontWeight: FontWeight.w700,
                color: AppColors.white,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRowDivider() {
    return const Divider(
      height: 1,
      thickness: 1,
      color: AppColors.neutralDivider,
    );
  }

  Widget _buildDepartureRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppConstants.spacingUnitXl),
      child: Row(
        children: [
          const SizedBox(
            width: 28,
            child: Center(
              child: Icon(
                Icons.hail_rounded,
                size: 22,
                color: AppColors.slateCharcoal,
              ),
            ),
          ),
          const SizedBox(width: AppConstants.spacingUnitLg),
          Expanded(
            child: Text(
              state.departure.mainText,
              style: GoogleFonts.inter(
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
                color: AppColors.slateCharcoal,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStopRow({required int index}) {
    final stop = state.stops[index];
    final number = index + 1;

    return Padding(
      key: Key('ride_itinerary_stop_row_$index'),
      padding: const EdgeInsets.symmetric(vertical: AppConstants.spacingUnitLg),
      child: Row(
        children: [
          // Badge circulaire noir numéroté (1, 2, 3)
          SizedBox(
            width: 28,
            child: Center(
              child: Container(
                width: 23,
                height: 23,
                decoration: const BoxDecoration(
                  color: AppColors.slateCharcoal,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '$number',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.white,
                    height: 1,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppConstants.spacingUnitLg),
          Expanded(
            child: Text(
              stop.mainText,
              style: GoogleFonts.inter(
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
                color: AppColors.slateCharcoal,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppConstants.spacingSm),

          // Icône supprimer (corbeille)
          _ActionIconButton(
            key: Key('ride_stop_delete_$index'),
            icon: Icons.delete_outline_rounded,
            tooltip: 'Supprimer l\'arrêt $number',
            onTap: () => onDeleteStop(index),
          ),
          const SizedBox(width: AppConstants.spacingXs),

          // Icône menu burger à droite de la corbeille -> ouvre le modal de recherche d'arrêt
          _ActionIconButton(
            key: Key('ride_stop_edit_$index'),
            icon: Icons.menu_rounded,
            tooltip: 'Modifier l\'arrêt $number',
            onTap: () => onEditStop(index),
          ),
        ],
      ),
    );
  }

  Widget _buildDestinationRow() {
    final canDeleteDestination = state.hasStops;

    return Padding(
      key: const Key('ride_itinerary_destination_row'),
      padding: const EdgeInsets.symmetric(vertical: AppConstants.spacingUnitLg),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Center(
              child: SvgPicture.asset(
                AppConstants.assetFlagIcon,
                width: 22,
                height: 22,
                colorFilter: const ColorFilter.mode(
                  AppColors.slateCharcoal,
                  BlendMode.srcIn,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppConstants.spacingUnitLg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  state.destination.mainText,
                  style: GoogleFonts.inter(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.slateCharcoal,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '• $durationMinutes min.',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.neutralCoolGrey,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppConstants.spacingSm),

          // Icône supprimer sur la destination (active dès qu'au moins un arrêt existe)
          _ActionIconButton(
            key: const Key('ride_destination_delete'),
            icon: Icons.delete_outline_rounded,
            tooltip: 'Supprimer la destination',
            enabled: canDeleteDestination,
            onTap: canDeleteDestination ? onDeleteDestination : null,
          ),
          const SizedBox(width: AppConstants.spacingXs),

          // Icône menu burger -> ouvre le modal de recherche d'arrêt pour modifier la destination
          _ActionIconButton(
            key: const Key('ride_destination_edit'),
            icon: Icons.menu_rounded,
            tooltip: 'Modifier la destination',
            onTap: onEditDestination,
          ),
        ],
      ),
    );
  }

  Widget _buildAddStopRow() {
    if (!state.canAddMoreStops) {
      return Padding(
        key: const Key('ride_itinerary_max_stops_notice'),
        padding: const EdgeInsets.symmetric(
          vertical: AppConstants.spacingUnitXl,
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 28,
              child: Center(
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 20,
                  color: AppColors.slateMuted,
                ),
              ),
            ),
            const SizedBox(width: AppConstants.spacingUnitLg),
            Expanded(
              child: Text(
                'Maximum ${state.maxStops} arrêts atteint',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppColors.slateMuted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      key: const Key('ride_itinerary_add_stop_button'),
      onTap: onAddStop,
      borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppConstants.spacingUnitXl,
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 28,
              child: Center(
                child: Icon(
                  Icons.add_rounded,
                  size: 24,
                  color: AppColors.slateCharcoal,
                ),
              ),
            ),
            const SizedBox(width: AppConstants.spacingUnitLg),
            Expanded(
              child: Text(
                'Ajouter un arrêt',
                style: GoogleFonts.inter(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.slateCharcoal,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool enabled;

  const _ActionIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(AppConstants.radiusPill),
        child: Padding(
          padding: const EdgeInsets.all(AppConstants.spacingS),
          child: Icon(
            icon,
            size: 22,
            color: enabled
                ? AppColors.lightGreyText
                : AppColors.lightGreyText.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

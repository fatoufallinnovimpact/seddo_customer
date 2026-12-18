import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/safety/domain/bloc/safety_bloc.dart';
import 'package:seddo/features/safety/presentation/pages/safety_contacts_page.dart';

/// Carte d'entrée sur la page Sécurité redirigeant vers la page dédiée
/// aux contacts d'urgence (ajout, modification et suppression).
class SafetyContactsEntryCard extends StatelessWidget {
  const SafetyContactsEntryCard({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SafetyBloc, SafetyState>(
      builder: (context, state) {
        final hasContacts = state.contacts.isNotEmpty;
        final subtitleText = hasContacts
            ? state.contacts.map((c) => c.name).join(', ')
            : 'safety.contacts_card_empty_subtitle'.tr();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'safety.section_contacts'.tr(),
              style: GoogleFonts.plusJakartaSans(
                fontSize: AppConstants.fontSm,
                fontWeight: FontWeight.w800,
                color: AppColors.textSecondary,
                letterSpacing: AppConstants.searchLetterSpacing,
              ),
            ),
            const SizedBox(height: AppConstants.spacingUnitLg),
            Container(
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(
                  AppConstants.radiusCardContainer,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: AppColors.cardShadow,
                    blurRadius: AppConstants.spacingUnit,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: AppColors.transparent,
                borderRadius: BorderRadius.circular(
                  AppConstants.radiusCardContainer,
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(
                    AppConstants.radiusCardContainer,
                  ),
                  onTap: () {
                    final safetyBloc = context.read<SafetyBloc>();
                    Navigator.of(context).push(
                      SafetyContactsPage.route(safetyBloc),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spacingMd,
                      vertical: AppConstants.spacingMd,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: AppConstants.avatarInitialsSize,
                          height: AppConstants.avatarInitialsSize,
                          decoration: const BoxDecoration(
                            color: AppColors.slateLightBg,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.group_outlined,
                            size: AppConstants.iconSizeLg,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: AppConstants.spacingUnitXl),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'safety.contacts_card_title'.tr(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: AppConstants.fontBase,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppConstants.spacingSm),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppConstants.spacingSm,
                                      vertical: AppConstants.spacingXxs,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.slateLightBg,
                                      borderRadius: BorderRadius.circular(
                                        AppConstants.radiusPill,
                                      ),
                                    ),
                                    child: Text(
                                      '${state.contacts.length}/${AppConstants.maxEmergencyContacts}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: AppConstants.fontXs,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppConstants.spacingXs),
                              Text(
                                subtitleText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: AppConstants.fontSm,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppConstants.spacingSm),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: AppConstants.iconSizeLg,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

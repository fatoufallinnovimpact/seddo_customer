import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/safety/domain/bloc/safety_bloc.dart';
import 'package:seddo/features/safety/presentation/widgets/safety_contacts_section.dart';

/// Page dédiée à la gestion des contacts d'urgence (ajout, modification, suppression).
class SafetyContactsPage extends StatelessWidget {
  const SafetyContactsPage({super.key});

  static Route<void> route(SafetyBloc safetyBloc) {
    return MaterialPageRoute<void>(
      builder: (_) => BlocProvider<SafetyBloc>.value(
        value: safetyBloc,
        child: const SafetyContactsPage(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _ = context.locale;

    return BlocListener<SafetyBloc, SafetyState>(
      listenWhen: (previous, current) =>
          (current.userFeedbackMessage != null &&
              current.userFeedbackMessage != previous.userFeedbackMessage) ||
          (current.errorMessage != null &&
              current.errorMessage != previous.errorMessage),
      listener: (context, state) {
        if (state.userFeedbackMessage != null) {
          final rawMsg = state.userFeedbackMessage!;
          final feedbackText = rawMsg.startsWith('updated:')
              ? 'safety.contact_updated'.tr(
                  args: [rawMsg.substring('updated:'.length)],
                )
              : rawMsg.startsWith('safety.')
                  ? rawMsg.tr()
                  : 'safety.contact_added'.tr(args: [rawMsg]);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                feedbackText,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w600,
                  color: AppColors.white,
                ),
              ),
              backgroundColor: AppColors.textPrimary,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
              ),
            ),
          );
        } else if (state.errorMessage != null) {
          final errorText = state.errorMessage!.startsWith('safety.')
              ? state.errorMessage!.tr()
              : ApiErrorLocalizer.localizeMessage(state.errorMessage!);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                errorText,
                style: GoogleFonts.plusJakartaSans(
                  fontWeight: FontWeight.w600,
                  color: AppColors.white,
                ),
              ),
              backgroundColor: AppColors.error,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
              ),
            ),
          );
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.safetyScaffoldBg,
        body: SafeArea(
          child: Column(
            children: [
              _buildTopBar(context),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                    AppConstants.spacingLg,
                    AppConstants.spacingSm,
                    AppConstants.spacingLg,
                    AppConstants.spacingXl,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'safety.contacts_page_subtitle'.tr(),
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: AppConstants.fontSm,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: AppConstants.spacingMd),
                      const SafetyContactsSection(showHeader: false),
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

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacingLg,
        vertical: AppConstants.spacingUnitLg,
      ),
      child: Row(
        children: [
          Container(
            width: AppConstants.circularButtonSize,
            height: AppConstants.circularButtonSize,
            decoration: const BoxDecoration(
              color: AppColors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.cardShadow,
                  blurRadius: AppConstants.spacingSm,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Material(
              color: AppColors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(
                  AppConstants.circularButtonSize / 2,
                ),
                onTap: () => Navigator.of(context).pop(),
                child: const Icon(
                  Icons.arrow_back,
                  size: AppConstants.iconSizeMd,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppConstants.spacingUnitXl),
          Expanded(
            child: Text(
              'safety.contacts_card_title'.tr(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: AppConstants.fontTitle,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          BlocBuilder<SafetyBloc, SafetyState>(
            buildWhen: (prev, curr) =>
                prev.contacts.length != curr.contacts.length ||
                prev.isUpdatingContacts != curr.isUpdatingContacts,
            builder: (context, state) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (state.isUpdatingContacts) ...[
                    const SizedBox(
                      width: AppConstants.iconSizeSm,
                      height: AppConstants.iconSizeSm,
                      child: CircularProgressIndicator(
                        strokeWidth: AppConstants.strokeWidthBorder,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: AppConstants.spacingSm),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spacingUnit,
                      vertical: AppConstants.spacingXs,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(
                        AppConstants.radiusPill,
                      ),
                      border: Border.all(color: AppColors.slateBorder),
                    ),
                    child: Text(
                      '${state.contacts.length}/${AppConstants.maxEmergencyContacts}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: AppConstants.fontSm,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/auth/data/models/user_model.dart';
import 'package:seddo/features/auth/data/repositories/auth_repository.dart';

/// Modal bottom sheet for managing Notification Preferences:
/// - Displays the exact notification preferences card ("Préférences de notification")
///   that was previously at the bottom of EditProfilePage:
///   * Notifications push ("Alertes en direct lors des courses et messages")
///   * SMS de secours ("Recevoir un SMS en cas de perte de connexion réseau")
/// - Connected directly to PATCH /v1/users/me (and GET /v1/users/me) via AuthRepository.
class NotificationsModal extends StatefulWidget {
  final UserModel? initialUser;

  const NotificationsModal({
    super.key,
    this.initialUser,
  });

  static Future<UserModel?> show(
    BuildContext context, {
    UserModel? currentUser,
  }) {
    return showModalBottomSheet<UserModel?>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: AppColors.transparent,
      builder: (_) => NotificationsModal(
        initialUser: currentUser,
      ),
    );
  }

  @override
  State<NotificationsModal> createState() => _NotificationsModalState();
}

class _NotificationsModalState extends State<NotificationsModal> {
  final AuthRepository _authRepo = AuthRepository();

  late UserModel _user;
  late bool _notifyPush;
  late bool _notifySms;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _user = widget.initialUser ??
        _authRepo.currentUser ??
        const UserModel(id: '', phone: '');
    _notifyPush = _user.notifyPush;
    _notifySms = _user.notifySms;

    _loadLatestPreferences();
  }

  Future<void> _loadLatestPreferences() async {
    final cached = await _authRepo.getCachedUser();
    if (mounted && cached != null) {
      setState(() {
        _user = cached;
        _notifyPush = cached.notifyPush;
        _notifySms = cached.notifySms;
      });
    }

    final remote = await _authRepo.fetchUserProfile();
    if (mounted && remote != null) {
      setState(() {
        _user = remote;
        _notifyPush = remote.notifyPush;
        _notifySms = remote.notifySms;
      });
    }
  }

  Future<void> _updatePreference({
    bool? notifyPush,
    bool? notifySms,
  }) async {
    final nextPush = notifyPush ?? _notifyPush;
    final nextSms = notifySms ?? _notifySms;

    setState(() {
      _notifyPush = nextPush;
      _notifySms = nextSms;
      _isSaving = true;
    });

    try {
      final updated = await _authRepo.updateProfile(
        notifyPush: nextPush,
        notifySms: nextSms,
      );
      if (mounted) {
        setState(() {
          _user = updated;
          _notifyPush = updated.notifyPush;
          _notifySms = updated.notifySms;
          _isSaving = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ApiErrorLocalizer.localizeError(
                e,
                fallbackFr: 'Impossible de mettre à jour vos préférences. Veuillez réessayer.',
                fallbackEn: 'Unable to update your preferences. Please try again.',
              ),
            ),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppConstants.radiusSheet),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.modalShadow,
            blurRadius: AppConstants.radiusSheet,
            offset: Offset(0, -6),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(
        AppConstants.spacingTwenty,
        AppConstants.spacingUnitLg,
        AppConstants.spacingTwenty,
        bottomPadding > 0
            ? bottomPadding + AppConstants.spacingMd
            : AppConstants.spacingLg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: AppConstants.handleWidth,
              height: AppConstants.handleHeight,
              decoration: BoxDecoration(
                color: AppColors.dragHandle,
                borderRadius: BorderRadius.circular(AppConstants.radiusXs),
              ),
            ),
          ),
          const SizedBox(height: AppConstants.spacingTwenty),

          // Header: Monochrome icon + Title + Saving indicator + Close button
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: AppConstants.circularButtonSize,
                height: AppConstants.circularButtonSize,
                decoration: BoxDecoration(
                  color: AppColors.surfaceGrey,
                  borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
                  border: Border.all(
                    color: AppColors.cardBorder,
                    width: 1,
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.notifications_none_rounded,
                  size: AppConstants.iconSizeLg,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: AppConstants.spacingUnitLg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Préférences de notification',
                      style: GoogleFonts.inter(
                        fontSize: AppConstants.fontXl,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: AppConstants.spacingXxs),
                    Text(
                      'Choisissez comment Seddo vous informe',
                      style: GoogleFonts.inter(
                        fontSize: AppConstants.fontSm,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isSaving)
                const Padding(
                  padding: EdgeInsets.only(right: AppConstants.spacingSm),
                  child: SizedBox(
                    width: AppConstants.iconSizeSm,
                    height: AppConstants.iconSizeSm,
                    child: CircularProgressIndicator(
                      strokeWidth: AppConstants.spacingXxs,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
              GestureDetector(
                key: const Key('notifications_modal_close_button'),
                onTap: () => Navigator.of(context).pop(_user),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: AppConstants.accountMenuIconCircleSize,
                  height: AppConstants.accountMenuIconCircleSize,
                  decoration: const BoxDecoration(
                    color: AppColors.surfaceGrey,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.close_rounded,
                    color: AppColors.textPrimary,
                    size: AppConstants.iconSizeMd,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppConstants.spacingTwenty),

          // Grouped monochrome preferences card
          Container(
            decoration: BoxDecoration(
              color: AppColors.grayBgSubtle,
              borderRadius: BorderRadius.circular(AppConstants.radiusCard),
              border: Border.all(
                color: AppColors.cardBorder,
                width: 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Switch 1: Notifications push
                _buildSwitchTile(
                  key: const Key('notifications_modal_push_switch'),
                  title: 'Notifications push',
                  subtitle: 'Alertes en direct lors des courses et messages',
                  value: _notifyPush,
                  onChanged: (val) => _updatePreference(notifyPush: val),
                  icon: Icons.notifications_active_outlined,
                ),
                const Divider(
                  height: 1,
                  thickness: 1,
                  indent: AppConstants.spacingMd,
                  endIndent: AppConstants.spacingMd,
                  color: AppColors.divider,
                ),
                // Switch 2: SMS de secours
                _buildSwitchTile(
                  key: const Key('notifications_modal_sms_switch'),
                  title: 'SMS de secours',
                  subtitle: 'Recevoir un SMS en cas de perte de connexion réseau',
                  value: _notifySms,
                  onChanged: (val) => _updatePreference(notifySms: val),
                  icon: Icons.sms_outlined,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchTile({
    required Key key,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    required IconData icon,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spacingMd,
        vertical: AppConstants.spacingUnitXl,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: AppConstants.circularButtonSize,
            height: AppConstants.circularButtonSize,
            decoration: BoxDecoration(
              color: value ? AppColors.buttonBlack : AppColors.white,
              borderRadius: BorderRadius.circular(AppConstants.radiusDefault),
              border: Border.all(
                color: value ? AppColors.buttonBlack : AppColors.cardBorder,
                width: 1,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: AppConstants.iconSizeMd,
              color: value ? AppColors.white : AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: AppConstants.spacingUnitXl),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: AppConstants.fontBase,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppConstants.spacingXs),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: AppConstants.fontSm,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppConstants.spacingUnit),
          Switch.adaptive(
            key: key,
            value: value,
            activeThumbColor: AppColors.white,
            activeTrackColor: AppColors.buttonBlack,
            inactiveThumbColor: AppColors.white,
            inactiveTrackColor: AppColors.grayBorderMedium,
            trackOutlineColor: WidgetStateProperty.all(AppColors.transparent),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

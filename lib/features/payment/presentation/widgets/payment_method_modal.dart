import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/payment/data/services/payment_methods_service.dart';

/// Modal bottom sheet pour la sélection instantanée du mode de paiement :
/// - Titre "Méthode de paiement" avec bouton de fermeture
/// - 3 options : Orange Money, Wave, Espèces
/// - Sélecteur radio avec cercle orange et coche blanche si sélectionné
/// - La sélection applique et enregistre automatiquement le changement
///   sans nécessiter de bouton de validation supplémentaire.
class PaymentMethodModal extends StatefulWidget {
  final String initialCode;

  const PaymentMethodModal({
    super.key,
    this.initialCode = 'CASH',
  });

  /// Ouvre la modal depuis n'importe quel contexte
  static Future<String?> show(BuildContext context) {
    final currentCode = PaymentMethodsService().currentCode;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => PaymentMethodModal(
        initialCode: currentCode,
      ),
    );
  }

  @override
  State<PaymentMethodModal> createState() => _PaymentMethodModalState();
}

class _PaymentMethodModalState extends State<PaymentMethodModal> {
  late String _selectedCode;
  bool _isClosing = false;

  @override
  void initState() {
    super.initState();
    _selectedCode = widget.initialCode.toUpperCase();
  }

  void _handleSelect(String code) {
    if (_isClosing) return;
    setState(() {
      _selectedCode = code;
      _isClosing = true;
    });

    // Met à jour selectedCodeNotifier immédiatement (synchrone) et
    // enregistre en local + backend sans bloquer la fermeture de la modal.
    unawaited(PaymentMethodsService().selectPaymentMethod(code));

    if (mounted) {
      Navigator.of(context).pop(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppConstants.radiusTwentyFour),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.modalShadow,
            blurRadius: 28,
            offset: Offset(0, -6),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(
        AppConstants.spacingTwenty,
        AppConstants.spacingUnitLg,
        AppConstants.spacingTwenty,
        bottomPadding > 0 ? bottomPadding + 12 : 24,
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
                color: AppColors.grayBorderDivider,
                borderRadius: BorderRadius.circular(AppConstants.radiusXs),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // En-tête : Titre et bouton fermer
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'drawer.payment_methods_title'.tr(),
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  padding: const EdgeInsets.all(AppConstants.spacingXs),
                  decoration: const BoxDecoration(shape: BoxShape.circle),
                  child: const Icon(
                    Icons.close,
                    color: AppColors.textPrimary,
                    size: 22,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 1. Option Orange Money (même icône que lors des courses)
          _buildPaymentRow(
            code: 'ORANGE_MONEY',
            title: 'Orange Money',
            subtitle: 'Paiement par numéro de téléphone ou code QR',
            imagePath: AppConstants.assetOrangeBrandLogo,
            fit: BoxFit.cover,
          ),

          const Divider(height: 24, thickness: 1, color: AppColors.slateLightBg),

          // 2. Option Wave (même icône que lors des courses)
          _buildPaymentRow(
            code: 'WAVE',
            title: 'Wave',
            subtitle: 'Paiement par numéro de téléphone ou code QR',
            imagePath: AppConstants.assetWaveBrandLogo,
            fit: BoxFit.cover,
          ),

          const Divider(height: 24, thickness: 1, color: AppColors.slateLightBg),

          // 3. Option Espèces (billets de banque verts)
          _buildPaymentRow(
            code: 'CASH',
            title: 'Espèces',
            subtitle: 'Paiement en liquide à la fin de la course',
            imagePath: AppConstants.assetCashLogo,
            fit: BoxFit.contain,
          ),

          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildPaymentRow({
    required String code,
    required String title,
    required String subtitle,
    required String imagePath,
    BoxFit fit = BoxFit.cover,
  }) {
    final isSelected = _selectedCode == code;

    return InkWell(
      onTap: () => _handleSelect(code),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Logo / Image du moyen de paiement (même conteneur stylisé que lors des courses)
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.grayBgSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.grayBorderDivider,
                  width: 0.8,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Padding(
                  padding: code == 'CASH'
                      ? const EdgeInsets.all(4.0)
                      : EdgeInsets.zero,
                  child: Image.asset(
                    imagePath,
                    width: 44,
                    height: 44,
                    fit: fit,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Textes : Titre + Sous-titre
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: AppColors.textSecondary,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(width: 12),

            // Radio Button personnalisé comme sur la photo :
            // Si sélectionné : cercle orange avec coche blanche
            // Si non sélectionné : cercle gris clair
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected
                    ? AppColors.primary
                    : AppColors.slateBorder,
              ),
              alignment: Alignment.center,
              child: isSelected
                  ? const Icon(
                      Icons.check,
                      size: 18,
                      color: AppColors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

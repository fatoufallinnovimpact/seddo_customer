import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:share_plus/share_plus.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_address_details_modal.dart';
import 'package:seddo/features/delivery/presentation/widgets/delivery_contact_picker_modal.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/core/utils/app_constants.dart';

class DeliveryUpdatedOrderResult {
  final DeliveryAddressDetails pickupDetails;
  final DeliveryAddressDetails destinationDetails;

  const DeliveryUpdatedOrderResult({
    required this.pickupDetails,
    required this.destinationDetails,
  });
}

/// Modal de mise à jour de commande en cours (Image : Mettez à jour votre commande)
/// Fond noir derrière les cards rattachées, cartes blanches sans contour coloré,
/// icône drapeau SVG pour Vers, et affichage complet de "Numéro de contact".
class DeliveryUpdateOrderModal extends StatefulWidget {
  final String pickupAddress;
  final String destinationAddress;
  final List<RideStopQuoteModel> stops;
  final DeliveryAddressDetails? initialPickupDetails;
  final DeliveryAddressDetails? initialDestinationDetails;
  final void Function(
    DeliveryAddressDetails pickup,
    DeliveryAddressDetails destination,
  )? onSave;

  const DeliveryUpdateOrderModal({
    super.key,
    required this.pickupAddress,
    required this.destinationAddress,
    this.stops = const [],
    this.initialPickupDetails,
    this.initialDestinationDetails,
    this.onSave,
  });

  static Future<DeliveryUpdatedOrderResult?> show(
    BuildContext context, {
    required String pickupAddress,
    required String destinationAddress,
    List<RideStopQuoteModel> stops = const [],
    DeliveryAddressDetails? initialPickupDetails,
    DeliveryAddressDetails? initialDestinationDetails,
    void Function(
      DeliveryAddressDetails pickup,
      DeliveryAddressDetails destination,
    )? onSave,
  }) {
    return showModalBottomSheet<DeliveryUpdatedOrderResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (_) => DeliveryUpdateOrderModal(
        pickupAddress: pickupAddress,
        destinationAddress: destinationAddress,
        stops: stops,
        initialPickupDetails: initialPickupDetails,
        initialDestinationDetails: initialDestinationDetails,
        onSave: onSave,
      ),
    );
  }

  @override
  State<DeliveryUpdateOrderModal> createState() =>
      _DeliveryUpdateOrderModalState();
}

class _DeliveryUpdateOrderModalState extends State<DeliveryUpdateOrderModal> {
  // Expéditeur controllers
  late final TextEditingController _pickupEntryController;
  late final TextEditingController _pickupApartmentController;
  late final TextEditingController _pickupFloorController;
  late final TextEditingController _pickupIntercomController;
  late final TextEditingController _pickupCommentController;
  late String _pickupPhone;

  // Destinataire controllers
  late final TextEditingController _destinationEntryController;
  late final TextEditingController _destinationApartmentController;
  late final TextEditingController _destinationFloorController;
  late final TextEditingController _destinationIntercomController;
  late final TextEditingController _destinationCommentController;
  late String _destinationPhone;

  @override
  void initState() {
    super.initState();
    final pickup = widget.initialPickupDetails;
    _pickupEntryController =
        TextEditingController(text: pickup?.entry ?? '');
    _pickupApartmentController =
        TextEditingController(text: pickup?.apartment ?? '');
    _pickupFloorController =
        TextEditingController(text: pickup?.floor ?? '');
    _pickupIntercomController =
        TextEditingController(text: pickup?.intercom ?? '');
    _pickupCommentController =
        TextEditingController(text: pickup?.comment ?? '');
    _pickupPhone = pickup?.contactPhone.isNotEmpty == true
        ? pickup!.contactPhone
        : '+221784226719';

    final destination = widget.initialDestinationDetails;
    _destinationEntryController =
        TextEditingController(text: destination?.entry ?? '');
    _destinationApartmentController =
        TextEditingController(text: destination?.apartment ?? '');
    _destinationFloorController =
        TextEditingController(text: destination?.floor ?? '');
    _destinationIntercomController =
        TextEditingController(text: destination?.intercom ?? '');
    _destinationCommentController =
        TextEditingController(text: destination?.comment ?? '');
    _destinationPhone = destination?.contactPhone.isNotEmpty == true
        ? destination!.contactPhone
        : '+221784226719';
  }

  @override
  void dispose() {
    _pickupEntryController.dispose();
    _pickupApartmentController.dispose();
    _pickupFloorController.dispose();
    _pickupIntercomController.dispose();
    _pickupCommentController.dispose();

    _destinationEntryController.dispose();
    _destinationApartmentController.dispose();
    _destinationFloorController.dispose();
    _destinationIntercomController.dispose();
    _destinationCommentController.dispose();
    super.dispose();
  }

  Future<void> _selectPickupContact() async {
    final picked = await DeliveryContactPickerModal.show(
      context,
      isExpediteur: true,
    );
    if (picked != null && mounted) {
      setState(() {
        _pickupPhone = picked.phone;
      });
    }
  }

  Future<void> _selectDestinationContact() async {
    final picked = await DeliveryContactPickerModal.show(
      context,
      isExpediteur: false,
    );
    if (picked != null && mounted) {
      setState(() {
        _destinationPhone = picked.phone;
      });
    }
  }

  void _handleSave() {
    final updatedPickup = (widget.initialPickupDetails ??
            DeliveryAddressDetails(address: widget.pickupAddress))
        .copyWith(
      entry: _pickupEntryController.text.trim(),
      apartment: _pickupApartmentController.text.trim(),
      floor: _pickupFloorController.text.trim(),
      intercom: _pickupIntercomController.text.trim(),
      comment: _pickupCommentController.text.trim(),
      contactPhone: _pickupPhone,
    );

    final updatedDestination = (widget.initialDestinationDetails ??
            DeliveryAddressDetails(address: widget.destinationAddress))
        .copyWith(
      entry: _destinationEntryController.text.trim(),
      apartment: _destinationApartmentController.text.trim(),
      floor: _destinationFloorController.text.trim(),
      intercom: _destinationIntercomController.text.trim(),
      comment: _destinationCommentController.text.trim(),
      contactPhone: _destinationPhone,
    );

    widget.onSave?.call(updatedPickup, updatedDestination);

    final result = DeliveryUpdatedOrderResult(
      pickupDetails: updatedPickup,
      destinationDetails: updatedDestination,
    );

    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final bottomInset = math.max(mediaQuery.padding.bottom, 24.0) +
        mediaQuery.viewInsets.bottom +
        16.0;

    return Container(
      constraints: BoxConstraints(
        maxHeight: mediaQuery.size.height * 0.94,
      ),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Poignée supérieure de glissement
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: AppColors.slateBorder,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),

          // Corps défilable avec les deux cartes blanches séparées par le fond grisé
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                12,
                4,
                12,
                bottomInset, // Remonté pour dégager la barre de navigation Android
              ),
              child: Column(
                children: [
                  // Carte 1 : Titre + Sous-titre + Section Expéditeur (De)
                  _buildPickupCard(),

                  if (widget.stops.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildIntermediateStopsCard(),
                  ],

                  const SizedBox(height: 12), // Séparation montrant le fond grisé

                  // Carte 2 : Section Destinataire (Vers) avec icône flag SVG
                  _buildDestinationCard(),

                  const SizedBox(height: 18),

                  // Bouton Enregistrer
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: _handleSave,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(
                        'Enregistrer',
                        style: GoogleFonts.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- CARTE ARRÊTS INTERMÉDIAIRES (1..5) ---
  Widget _buildIntermediateStopsCard() {
    return Container(
      key: const Key('delivery_update_stops_card'),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.pureBlack.withValues(alpha: 0.07),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.stops.length > 1
                ? 'Arrêts intermédiaires'
                : 'Arrêt intermédiaire',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.neutralIconGrey,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < widget.stops.length; i++) ...[
            Row(
              key: Key('delivery_update_stop_$i'),
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.slateCharcoal,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${i + 1}',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Arrêt ${i + 1}',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.neutralIconGrey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.stops[i].address.trim().isNotEmpty
                            ? widget.stops[i].address.trim()
                            : 'Arrêt ${i + 1}',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.lock_outline_rounded,
                  color: AppColors.neutralPlaceholder,
                  size: 18,
                ),
              ],
            ),
            if (i < widget.stops.length - 1)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(
                  height: 1,
                  thickness: 0.8,
                  color: AppColors.slateLightBg,
                ),
              ),
          ],
        ],
      ),
    );
  }

  // --- CARTE 1 BLANCHE (EXPÉDITEUR) SANS CONTOUR COLORÉ ---
  Widget _buildPickupCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.pureBlack.withOpacity(0.07),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // En-tête : Titre & Sous-titre
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mettez à jour votre commande',
                  style: GoogleFonts.inter(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.slateDark,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Ces modifications n\'auront pas d\'incidence sur le coût de la livraison',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: AppColors.neutralIconGrey,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),

          // Ligne Adresse : Icône Box + De + Adresse + Cadenas
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.slateLightBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.inventory_2_rounded,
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
                        'De',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.neutralIconGrey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.pickupAddress.isNotEmpty
                            ? widget.pickupAddress
                            : 'Adresse',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.lock_rounded,
                  color: AppColors.slateBorderLight,
                  size: 20,
                ),
              ],
            ),
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 1 : Entrée | Appt/Bureau
          _buildTwoFieldsRow(
            controller1: _pickupEntryController,
            hint1: 'Entrée',
            controller2: _pickupApartmentController,
            hint2: 'Appt/Bureau',
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 2 : Étage | Interphone
          _buildTwoFieldsRow(
            controller1: _pickupFloorController,
            hint1: 'Étage',
            controller2: _pickupIntercomController,
            hint2: 'Interphone',
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 3 : Commentaires...
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _pickupCommentController,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: AppColors.slateDark,
              ),
              decoration: InputDecoration(
                hintText: 'Commentaires...',
                hintStyle: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralPlaceholder,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 4 : Numéro de contact (toujours affiché en entier sans "...")
          _buildContactRow(
            phone: _pickupPhone,
            onTap: _selectPickupContact,
          ),
        ],
      ),
    );
  }

  // --- CARTE 2 BLANCHE (DESTINATAIRE) SANS CONTOUR COLORÉ ---
  Widget _buildDestinationCard() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.pureBlack.withOpacity(0.07),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ligne Adresse : Icône Flag SVG + Vers + Adresse + Cadenas
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.slateLightBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.all(9),
                  child: SvgPicture.asset(
                    AppConstants.assetFlagIcon,
                    width: 20,
                    height: 20,
                    colorFilter: const ColorFilter.mode(
                      AppColors.slateDark,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vers',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.neutralIconGrey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.destinationAddress.isNotEmpty
                            ? widget.destinationAddress
                            : 'Adresse',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.lock_rounded,
                  color: AppColors.slateBorderLight,
                  size: 20,
                ),
              ],
            ),
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 1 : Entrée | Appt/Bureau
          _buildTwoFieldsRow(
            controller1: _destinationEntryController,
            hint1: 'Entrée',
            controller2: _destinationApartmentController,
            hint2: 'Appt/Bureau',
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 2 : Étage | Interphone
          _buildTwoFieldsRow(
            controller1: _destinationFloorController,
            hint1: 'Étage',
            controller2: _destinationIntercomController,
            hint2: 'Interphone',
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 3 : Commentaires...
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _destinationCommentController,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: AppColors.slateDark,
              ),
              decoration: InputDecoration(
                hintText: 'Commentaires...',
                hintStyle: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralPlaceholder,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),

          const Divider(height: 1, thickness: 0.8, color: AppColors.slateLightBg),

          // Ligne 4 : Numéro de contact (toujours affiché en entier sans "...")
          _buildContactRow(
            phone: _destinationPhone,
            onTap: _selectDestinationContact,
          ),
        ],
      ),
    );
  }

  // --- LIGNE CONTACT : "Numéro de contact" TOUJOURS ENTIER ---
  Widget _buildContactRow({
    required String phone,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            // "Numéro de contact" est fixe et ne peut JAMAIS être tronqué par "..."
            Text(
              'Numéro de contact',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.slateDark,
              ),
            ),
            const SizedBox(width: 8),
            // Le texte à droite (numéro ou "Ne pas lui communiquer") prend l'espace restant
            Expanded(
              child: Text(
                phone.isNotEmpty ? phone : '+221784226719',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.neutralIconGrey,
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right,
              color: AppColors.neutralPlaceholder,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTwoFieldsRow({
    required TextEditingController controller1,
    required String hint1,
    required TextEditingController controller2,
    required String hint2,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller1,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: AppColors.slateDark,
              ),
              decoration: InputDecoration(
                hintText: hint1,
                hintStyle: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralPlaceholder,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 24,
            color: AppColors.slateLightBg,
            margin: const EdgeInsets.symmetric(horizontal: 12),
          ),
          Expanded(
            child: TextField(
              controller: controller2,
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: AppColors.slateDark,
              ),
              decoration: InputDecoration(
                hintText: hint2,
                hintStyle: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: AppColors.neutralPlaceholder,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// --- MODAL DE PARTAGE (dans le modal de mise à jour) ---
class _ShareUpdateModal extends StatefulWidget {
  final String deliveryLink;
  final String shareText;

  const _ShareUpdateModal({
    required this.deliveryLink,
    required this.shareText,
  });

  @override
  State<_ShareUpdateModal> createState() => _ShareUpdateModalState();
}

class _ShareUpdateModalState extends State<_ShareUpdateModal> {
  List<Contact> _contacts = [];
  bool _loadingContacts = false;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    setState(() => _loadingContacts = true);
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status == PermissionStatus.granted) {
        final contacts = await FlutterContacts.getAll(
          properties: {ContactProperty.phone, ContactProperty.name},
          
        );
        if (mounted) {
          setState(() {
            _contacts = contacts.take(10).toList();
            _loadingContacts = false;
          });
        }
      } else {
        if (mounted) setState(() => _loadingContacts = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingContacts = false);
    }
  }

  void _shareViaApp() {
    Navigator.of(context).pop();
    SharePlus.instance.share(
      ShareParams(
        text: widget.shareText,
        subject: 'Livraison Seddo',
      ),
    );
  }

  void _copyLink() {
    Clipboard.setData(ClipboardData(text: widget.deliveryLink));
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Lien copié !',
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
        backgroundColor: AppColors.green700,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _shareToContact(Contact contact) {
    final name = contact.displayName ?? '';
    Navigator.of(context).pop();
    SharePlus.instance.share(
      ShareParams(
        text: 'Bonjour $name,\n\n${widget.shareText}',
        subject: 'Livraison Seddo',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: AppColors.slateBorder,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Text(
              'Partager la livraison',
              style: GoogleFonts.inter(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.slateDark,
                letterSpacing: -0.4,
              ),
            ),
          ),

          // Lien Seddo
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.neutralInputBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.slateBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: SvgPicture.asset(
                      AppConstants.assetSeddoLogoOrange,
                      width: 22,
                      height: 22,
                      colorFilter: ColorFilter.mode(
                        AppColors.primary,
                        BlendMode.srcIn,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Lien de suivi Seddo',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.slateDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.deliveryLink,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppColors.neutralIconGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _copyLink,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.slateDark,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Copier',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _shareViaApp,
                icon: const Icon(Icons.share_rounded, size: 20),
                label: Text(
                  'Partager via les applications',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Envoyer à un contact',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.neutralIconGrey,
              ),
            ),
          ),

          const SizedBox(height: 12),

          if (_loadingContacts)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_contacts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                'Aucun contact disponible',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  color: AppColors.neutralPlaceholder,
                ),
              ),
            )
          else
            SizedBox(
              height: 90,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: _contacts.length,
                separatorBuilder: (_, __) => const SizedBox(width: 16),
                itemBuilder: (ctx, i) {
                  final contact = _contacts[i];
                  final name = contact.displayName ?? '';
                  final initials = name.isNotEmpty
                      ? name[0].toUpperCase()
                      : '?';
                  return GestureDetector(
                    onTap: () => _shareToContact(contact),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: const BoxDecoration(
                            color: AppColors.slateLightBg,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials,
                            style: GoogleFonts.inter(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.slateDark,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: 60,
                          child: Text(
                            name.split(' ').first,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.slateTextSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

          SizedBox(height: bottomPadding + 20),
        ],
      ),
    );
  }
}

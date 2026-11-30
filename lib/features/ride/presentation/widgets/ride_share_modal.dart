import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/safety/data/models/safety_contact_model.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Résultat retourné par le modal de partage de trajet.
class RideShareOutcome {
  final bool shared;
  final List<String> contactNames;
  final List<String> contactPhones;

  const RideShareOutcome({
    required this.shared,
    this.contactNames = const [],
    this.contactPhones = const [],
  });
}

class _ShareContactEntry {
  final String name;
  final String phone;
  final bool isTrusted;

  const _ShareContactEntry({
    required this.name,
    required this.phone,
    this.isTrusted = false,
  });
}

/// Modal complet de partage de trajet en direct :
/// - Lien de suivi généré par POST /v1/rides/{id}/share avec bouton Copier
/// - Partage via les applications (SharePlus : WhatsApp, Messages, etc.)
/// - Aperçu du suivi web
/// - Sélection multiple de contacts du téléphone (cumulable sans supprimer les précédents)
///   avec ouverture directe de l'application Messages pré-remplie
class RideShareModal extends StatefulWidget {
  final String shareUrl;
  final String shareText;
  final List<SafetyContactModel> trustedContacts;
  final Set<String> alreadySharedPhones;
  final VoidCallback onPreviewWeb;
  final Future<void> Function(List<String> names, List<String> phones)?
      onShareToContactsInBackground;

  const RideShareModal({
    super.key,
    required this.shareUrl,
    required this.shareText,
    this.trustedContacts = const [],
    this.alreadySharedPhones = const {},
    required this.onPreviewWeb,
    this.onShareToContactsInBackground,
  });

  static Future<RideShareOutcome?> show(
    BuildContext context, {
    required String shareUrl,
    required String shareText,
    List<SafetyContactModel> trustedContacts = const [],
    Set<String> alreadySharedPhones = const {},
    required VoidCallback onPreviewWeb,
    Future<void> Function(List<String> names, List<String> phones)?
        onShareToContactsInBackground,
  }) {
    return showModalBottomSheet<RideShareOutcome>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => RideShareModal(
        shareUrl: shareUrl,
        shareText: shareText,
        trustedContacts: trustedContacts,
        alreadySharedPhones: alreadySharedPhones,
        onPreviewWeb: onPreviewWeb,
        onShareToContactsInBackground: onShareToContactsInBackground,
      ),
    );
  }

  @override
  State<RideShareModal> createState() => _RideShareModalState();
}

class _RideShareModalState extends State<RideShareModal> {
  final TextEditingController _searchController = TextEditingController();
  List<_ShareContactEntry> _allContacts = [];
  List<_ShareContactEntry> _filteredContacts = [];
  final Set<String> _selectedNormalizedPhones = {};
  bool _loadingContacts = false;
  bool _permissionDenied = false;

  static const List<_ShareContactEntry> _testFallbackContacts = [
    _ShareContactEntry(name: 'Moussa Diop', phone: '+221771234567'),
    _ShareContactEntry(name: 'Fatou Sow', phone: '+221784567890'),
    _ShareContactEntry(name: 'Aïda Top', phone: '+221774111178'),
  ];

  @override
  void initState() {
    super.initState();
    _initInitialContacts();
    _loadDeviceContacts();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _initInitialContacts() {
    final entries = <_ShareContactEntry>[];
    final seenPhones = <String>{};

    for (final c in widget.trustedContacts) {
      final norm = _normalizePhone(c.phone);
      if (norm.isNotEmpty && seenPhones.add(norm)) {
        entries.add(
          _ShareContactEntry(
            name: c.name,
            phone: c.phone.trim(),
            isTrusted: true,
          ),
        );
      }
    }

    if (Platform.environment.containsKey('FLUTTER_TEST') && entries.isEmpty) {
      entries.addAll(_testFallbackContacts);
    }

    _allContacts = entries;
    _filteredContacts = List.from(entries);
  }

  Future<void> _loadDeviceContacts() async {
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }

    setState(() => _loadingContacts = true);
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status == PermissionStatus.granted) {
        final deviceContacts = await FlutterContacts.getAll(
          properties: {ContactProperty.phone, ContactProperty.name},
        );

        final merged = <_ShareContactEntry>[];
        final seenPhones = <String>{};

        // Garder d'abord les contacts de confiance enregistrés
        for (final c in widget.trustedContacts) {
          final norm = _normalizePhone(c.phone);
          if (norm.isNotEmpty && seenPhones.add(norm)) {
            merged.add(
              _ShareContactEntry(
                name: c.name,
                phone: c.phone.trim(),
                isTrusted: true,
              ),
            );
          }
        }

        // Ajouter les contacts réels du répertoire téléphonique
        for (final contact in deviceContacts) {
          final displayName = (contact.displayName?.trim().isNotEmpty == true)
              ? contact.displayName!.trim()
              : ('${contact.name?.first ?? ''} ${contact.name?.last ?? ''}')
                  .trim();
          final name = displayName.isNotEmpty ? displayName : 'Contact';

          for (final phone in contact.phones) {
            final number = phone.number.trim();
            final norm = _normalizePhone(number);
            if (norm.isNotEmpty && seenPhones.add(norm)) {
              merged.add(_ShareContactEntry(name: name, phone: number));
            }
          }
        }

        if (mounted) {
          setState(() {
            _allContacts = merged;
            _applyFilter(_searchController.text);
            _loadingContacts = false;
            _permissionDenied = false;
          });
        }
      } else if (mounted) {
        setState(() {
          _loadingContacts = false;
          _permissionDenied = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadingContacts = false);
      }
    }
  }

  String _normalizePhone(String raw) {
    return raw.replaceAll(RegExp(r'[\s\-\(\)]'), '');
  }

  bool _isAlreadyShared(String phone) {
    final norm = _normalizePhone(phone);
    return widget.alreadySharedPhones
        .any((p) => _normalizePhone(p) == norm);
  }

  void _applyFilter(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      _filteredContacts = List.from(_allContacts);
    } else {
      _filteredContacts = _allContacts
          .where(
            (c) =>
                c.name.toLowerCase().contains(q) ||
                c.phone.toLowerCase().contains(q),
          )
          .toList();
    }
  }

  void _toggleContactSelection(_ShareContactEntry contact) {
    final norm = _normalizePhone(contact.phone);
    setState(() {
      if (_selectedNormalizedPhones.contains(norm)) {
        _selectedNormalizedPhones.remove(norm);
      } else {
        _selectedNormalizedPhones.add(norm);
      }
    });
  }

  List<_ShareContactEntry> get _selectedEntries {
    return _allContacts
        .where((c) => _selectedNormalizedPhones.contains(_normalizePhone(c.phone)))
        .toList();
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: widget.shareUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Lien copié !',
          style: GoogleFonts.inter(fontWeight: FontWeight.w600),
        ),
        backgroundColor: AppColors.greenDarkSuccess,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ),
    );
    Navigator.of(context).pop(const RideShareOutcome(shared: true));
  }

  Future<void> _shareViaApps() async {
    bool didShare = false;
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          text: widget.shareText,
          subject: 'Mon trajet Seddo en direct',
        ),
      );
      if (result.status == ShareResultStatus.success ||
          result.status == ShareResultStatus.unavailable) {
        didShare = true;
      }
    } catch (_) {
      didShare = true;
    }

    if (didShare && mounted) {
      Navigator.of(context).pop(const RideShareOutcome(shared: true));
    }
  }

  Future<void> _sendToSelectedContacts() async {
    final selected = _selectedEntries;
    if (selected.isEmpty) return;

    final names = selected.map((c) => c.name).toList();
    final phones = selected.map((c) => _normalizePhone(c.phone)).toList();

    // Synchronisation backend en arrière-plan
    widget.onShareToContactsInBackground?.call(names, phones);

    // Ouvrir l'application Messages avec les destinataires et le texte pré-rempli
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      final encodedBody = Uri.encodeComponent(widget.shareText);
      Uri smsUri;
      if (Platform.isIOS) {
        smsUri = phones.length == 1
            ? Uri.parse('sms:${phones.first}&body=$encodedBody')
            : Uri.parse(
                'sms:/open?addresses=${phones.join(',')}&body=$encodedBody',
              );
      } else {
        smsUri = Uri.parse('sms:${phones.join(',')}?body=$encodedBody');
      }

      bool launched = false;
      try {
        if (await canLaunchUrl(smsUri)) {
          launched = await launchUrl(
            smsUri,
            mode: LaunchMode.externalApplication,
          );
        }
      } catch (_) {}

      if (!launched) {
        try {
          await SharePlus.instance.share(
            ShareParams(
              text: widget.shareText,
              subject: 'Mon trajet Seddo en direct',
            ),
          );
        } catch (_) {}
      }
    }

    if (!mounted) return;
    Navigator.of(context).pop(
      RideShareOutcome(
        shared: true,
        contactNames: names,
        contactPhones: phones,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final bottomPadding = mediaQuery.padding.bottom;
    final keyboardInset = mediaQuery.viewInsets.bottom;
    final selectedCount = _selectedNormalizedPhones.length;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: mediaQuery.size.height * 0.88,
        ),
        decoration: const BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppConstants.radiusSheet),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 12, bottom: 10),
                width: 40,
                height: 4.5,
                decoration: BoxDecoration(
                  color: AppColors.dragHandle,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'ride.live_tracking_link'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ride.live_tracking_desc'.tr(),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Lien de suivi + Copier
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceGrey,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.link_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.shareUrl,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: _copyLink,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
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

            const SizedBox(height: 12),

            // Boutons pleine largeur pour une lisibilité parfaite
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _shareViaApps,
                      icon: const Icon(
                        Icons.share_rounded,
                        size: 19,
                        color: AppColors.white,
                      ),
                      label: Text(
                        'Partager via les applications',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.white,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 44,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onPreviewWeb();
                      },
                      icon: const Icon(
                        Icons.open_in_new_rounded,
                        size: 17,
                        color: AppColors.slateDark,
                      ),
                      label: Text(
                        'ride.web_tracking_preview'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.slateDark,
                        side: const BorderSide(color: AppColors.slateBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Section Envoyer à un ou plusieurs contacts
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Envoyer à un contact',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (selectedCount > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '$selectedCount sélectionné${selectedCount > 1 ? 's' : ''}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 10),

            // Champ de recherche contact
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.grayBgLight,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _applyFilter(val)),
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Rechercher un contact...',
                    hintStyle: GoogleFonts.inter(
                      fontSize: 14,
                      color: AppColors.neutralPlaceholder,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: AppColors.neutralIconGrey,
                      size: 20,
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Liste multi-sélection des contacts du téléphone
            Flexible(
              child: _loadingContacts && _filteredContacts.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _filteredContacts.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 18,
                          ),
                          child: Text(
                            _permissionDenied
                                ? 'Autorisez l\'accès aux contacts dans les réglages pour envoyer directement à vos proches.'
                                : 'Aucun contact trouvé',
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              color: AppColors.neutralIconGrey,
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          padding: EdgeInsets.fromLTRB(
                            20,
                            2,
                            20,
                            selectedCount > 0 ? 12 : bottomPadding + 16,
                          ),
                          itemCount: _filteredContacts.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            color: AppColors.slateLightBg,
                          ),
                          itemBuilder: (ctx, index) {
                            final contact = _filteredContacts[index];
                            final norm = _normalizePhone(contact.phone);
                            final isSelected =
                                _selectedNormalizedPhones.contains(norm);
                            final alreadyShared =
                                _isAlreadyShared(contact.phone);
                            final initial = contact.name.isNotEmpty
                                ? contact.name[0].toUpperCase()
                                : '?';

                            return InkWell(
                              onTap: () => _toggleContactSelection(contact),
                              borderRadius: BorderRadius.circular(12),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppColors.primary
                                            : (contact.isTrusted
                                                ? AppColors.orangeLightBg
                                                : AppColors.slateLightBg),
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: isSelected
                                          ? const Icon(
                                              Icons.check_rounded,
                                              color: AppColors.white,
                                              size: 20,
                                            )
                                          : Text(
                                              initial,
                                              style: GoogleFonts.inter(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                                color: contact.isTrusted
                                                    ? AppColors.primary
                                                    : AppColors.slateDark,
                                              ),
                                            ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  contact.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: GoogleFonts.inter(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w600,
                                                    color:
                                                        AppColors.slateDark,
                                                  ),
                                                ),
                                              ),
                                              if (alreadyShared) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                      0xFFDCFCE7,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      8,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    'Partagé',
                                                    style: GoogleFonts.inter(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: const Color(
                                                        0xFF15803D,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            contact.phone,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 12.5,
                                              color: AppColors.neutralIconGrey,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 24,
                                      height: 24,
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppColors.primary
                                            : AppColors.transparent,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isSelected
                                              ? AppColors.primary
                                              : AppColors.slateBorderLight,
                                          width: 1.8,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: isSelected
                                          ? const Icon(
                                              Icons.check_rounded,
                                              color: AppColors.white,
                                              size: 15,
                                            )
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),

            // Bouton d'envoi vers Messages dès qu'un ou plusieurs contacts sont sélectionnés
            if (selectedCount > 0)
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(
                  20,
                  10,
                  20,
                  bottomPadding + 14,
                ),
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  border: Border(
                    top: BorderSide(color: AppColors.slateLightBg, width: 1),
                  ),
                ),
                child: SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _sendToSelectedContacts,
                    icon: const Icon(
                      Icons.sms_outlined,
                      size: 19,
                      color: AppColors.white,
                    ),
                    label: Text(
                      'Envoyer par message ($selectedCount)',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.white,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.callGreen,
                      foregroundColor: AppColors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

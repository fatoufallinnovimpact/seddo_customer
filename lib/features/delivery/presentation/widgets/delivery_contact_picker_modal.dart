import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/features/auth/data/repositories/auth_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Contact élémentaire pour la sélection
class ContactItem {
  final String name;
  final String phone;

  const ContactItem({required this.name, required this.phone});
}

/// Modal de sélection du contact (Expéditeur ou Destinataire)
/// Conforme aux captures d'écran :
/// - Titre "Expéditeur" ou "Destinataire"
/// - Texte explicatif : "Envoyez-lui un lien de suivi de la livraison..."
/// - Champ de recherche : "Saisissez un nom ou un numéro de téléphone"
/// - Options rapides : "Moi (+221...)", "Ne pas lui communiquer"
/// - Liste des vrais contacts du téléphone (avec fallback si permission non accordée)
/// - Séparateurs alphabétiques (ex: "A")
/// - Bouton croix blanche en haut à droite
class DeliveryContactPickerModal extends StatefulWidget {
  final bool isExpediteur;
  final String? currentPhone;
  final List<ContactItem>? initialContacts;

  const DeliveryContactPickerModal({
    super.key,
    required this.isExpediteur,
    this.currentPhone,
    this.initialContacts,
  });

  static Future<ContactItem?> show(
    BuildContext context, {
    required bool isExpediteur,
    String? currentPhone,
    List<ContactItem>? initialContacts,
  }) {
    return showModalBottomSheet<ContactItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.transparent,
      builder: (ctx) => DeliveryContactPickerModal(
        isExpediteur: isExpediteur,
        currentPhone: currentPhone,
        initialContacts: initialContacts,
      ),
    );
  }

  @override
  State<DeliveryContactPickerModal> createState() =>
      _DeliveryContactPickerModalState();
}

class _DeliveryContactPickerModalState
    extends State<DeliveryContactPickerModal> {
  final TextEditingController _searchController = TextEditingController();
  List<ContactItem> _allContacts = [];
  List<ContactItem> _filteredContacts = [];
  bool _isLoading = true;
  String _selectedPhone = '';
  String _myPhone = '';

  @override
  void initState() {
    super.initState();
    final authPhone = AuthRepository().currentUser?.phone.trim() ?? '';
    _myPhone = authPhone.isNotEmpty
        ? authPhone
        : (widget.currentPhone?.trim() ?? '');
    _selectedPhone = widget.currentPhone ?? _myPhone;
    if (widget.initialContacts != null) {
      _allContacts = List<ContactItem>.from(widget.initialContacts!);
      _filteredContacts = List<ContactItem>.from(widget.initialContacts!);
      _isLoading = false;
    } else {
      _allContacts = [];
      _filteredContacts = [];
      _isLoading = true;
    }
    _loadUserPhoneIfNeeded();
    _loadDeviceContacts();
  }

  Future<void> _loadUserPhoneIfNeeded() async {
    if (_myPhone.isNotEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('user_phone')?.trim() ?? '';
      if (stored.isNotEmpty && mounted) {
        setState(() {
          _myPhone = stored;
          if (_selectedPhone.isEmpty) {
            _selectedPhone = stored;
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadDeviceContacts() async {
    if (widget.initialContacts != null) {
      return;
    }
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
      return;
    }

    try {
      final status =
          await FlutterContacts.permissions.request(PermissionType.read);
      if (status == PermissionStatus.granted) {
        final deviceContacts = await FlutterContacts.getAll(
          properties: {ContactProperty.phone, ContactProperty.name},
        );

        final items = <ContactItem>[];
        for (final contact in deviceContacts) {
          final String name = (contact.displayName?.isNotEmpty == true)
              ? contact.displayName!
              : ('${contact.name?.first ?? ''} ${contact.name?.last ?? ''}').trim();
          final displayName = name.isNotEmpty ? name : 'Contact';

          if (contact.phones.isNotEmpty) {
            for (final phone in contact.phones) {
              if (phone.number.isNotEmpty) {
                items.add(ContactItem(name: displayName, phone: phone.number));
              }
            }
          } else if (name.isNotEmpty) {
            items.add(ContactItem(name: displayName, phone: ''));
          }
        }

        if (mounted) {
          items.sort((a, b) =>
              a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          setState(() {
            _allContacts = items;
            _filteredContacts = items;
          });
        }
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _onSearchChanged(String query) {
    final q = query.trim().toLowerCase();
    setState(() {
      if (q.isEmpty) {
        _filteredContacts = _allContacts;
      } else {
        _filteredContacts = _allContacts.where((c) {
          return c.name.toLowerCase().contains(q) ||
              c.phone.replaceAll(' ', '').contains(q);
        }).toList();
      }
    });
  }

  void _selectContact(ContactItem item) {
    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final sheetHeight = mediaQuery.size.height * 0.90;

    return SizedBox(
      height: sheetHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 1. Bouton de fermeture croix blanche flottant en haut à droite
          Positioned(
            top: -50,
            right: 16,
            child: Material(
              color: AppColors.white,
              shape: const CircleBorder(),
              elevation: 4,
              shadowColor: AppColors.pureBlack.withValues(alpha: 0.2),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).pop(),
                child: const SizedBox(
                  width: 38,
                  height: 38,
                  child: Center(
                    child: Icon(
                      Icons.close,
                      color: AppColors.slateDark,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 2. Contenu principal du modal
          Container(
            height: sheetHeight,
            decoration: const BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Titre et description
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isExpediteur ? 'Expéditeur' : 'Destinataire',
                        style: GoogleFonts.inter(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppColors.slateDark,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Envoyez-lui un lien de suivi de la livraison. Le coursier peut contacter le destinataire à propos de votre commande, mais son nom ne sera pas visible',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                          color: AppColors.neutralIconGrey,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),

                // Champ de recherche : "Saisissez un nom ou un numéro de téléphone"
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: AppColors.slateDark,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Saisissez un nom ou un numéro de téléphone',
                      hintStyle: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                        color: AppColors.neutralPlaceholder,
                      ),
                      filled: true,
                      fillColor: AppColors.neutralInputBg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: AppColors.slateBorder,
                          width: 1,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: AppColors.slateBorder,
                          width: 1,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: AppColors.slateDark,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 6),

                // Liste déroulante des options et contacts
                Expanded(
                  child: ListView(
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      20,
                      0,
                      20,
                      mediaQuery.padding.bottom + 16,
                    ),
                    children: [
                      // Option 1 : Moi
                      _buildPresetTile(
                        title: 'Moi',
                        subtitle: _myPhone.isNotEmpty
                            ? _myPhone
                            : 'Mon numéro de téléphone',
                        isSelected: _myPhone.isNotEmpty &&
                            _selectedPhone == _myPhone,
                        onTap: () => _selectContact(
                          ContactItem(
                            name: 'Moi',
                            phone: _myPhone,
                          ),
                        ),
                      ),
                      const Divider(
                        height: 1,
                        thickness: 0.8,
                        color: AppColors.slateLightBg,
                      ),

                      // Option 2 : Ne pas lui communiquer
                      _buildPresetTile(
                        title: 'Ne pas lui communiquer',
                        subtitle: 'Le coursier disposera de votre numéro',
                        isSelected: _selectedPhone == 'Ne pas communiquer',
                        onTap: () => _selectContact(
                          const ContactItem(
                            name: 'Ne pas lui communiquer',
                            phone: '',
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // Contacts listés
                      if (_isLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 30),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.primary,
                              strokeWidth: 2.5,
                            ),
                          ),
                        )
                      else if (_filteredContacts.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 30),
                          child: Center(
                            child: Text(
                              'Aucun contact trouvé',
                              style: GoogleFonts.inter(
                                fontSize: 14.5,
                                color: AppColors.neutralPlaceholder,
                              ),
                            ),
                          ),
                        )
                      else
                        ..._buildGroupedContactList(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPresetTile({
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.slateDark,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: AppColors.neutralIconGrey,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected
                      ? AppColors.primary
                      : AppColors.slateBorder,
                  width: isSelected ? 6.5 : 2,
                ),
                color: AppColors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String letter) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.neutralInputBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        letter,
        style: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.neutralIconGrey,
        ),
      ),
    );
  }

  List<Widget> _buildGroupedContactList() {
    final widgets = <Widget>[];
    String currentLetter = '';

    for (int i = 0; i < _filteredContacts.length; i++) {
      final contact = _filteredContacts[i];
      final firstChar = contact.name.isNotEmpty
          ? contact.name[0].toUpperCase()
          : '#';

      if (firstChar != currentLetter) {
        if (currentLetter.isNotEmpty) {
          widgets.add(const SizedBox(height: 10));
        }
        currentLetter = firstChar;
        widgets.add(_buildSectionHeader(currentLetter));
        widgets.add(const SizedBox(height: 4));
      }

      final isSelected = contact.phone.isNotEmpty &&
          _selectedPhone.replaceAll(' ', '') ==
              contact.phone.replaceAll(' ', '');

      widgets.add(
        InkWell(
          onTap: () => _selectContact(contact),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        contact.name,
                        style: GoogleFonts.inter(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.slateDark,
                        ),
                      ),
                      if (contact.phone.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          contact.phone,
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                            color: AppColors.neutralIconGrey,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? AppColors.primary
                          : AppColors.slateBorder,
                      width: isSelected ? 6.5 : 2,
                    ),
                    color: AppColors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      if (i < _filteredContacts.length - 1) {
        widgets.add(
          const Divider(
            height: 1,
            thickness: 0.8,
            color: AppColors.slateLightBg,
          ),
        );
      }
    }

    return widgets;
  }
}

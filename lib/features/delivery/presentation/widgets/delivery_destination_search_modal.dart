import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/app_colors.dart';
import 'package:seddo/core/utils/map_config.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/home/presentation/pages/pickup_map_location_picker_page.dart';
import 'package:seddo/features/ride/data/services/ride_service.dart';
import 'package:seddo/services/app_params_service.dart';
import 'package:seddo/services/places_service.dart';
import 'package:seddo/core/utils/app_constants.dart';

/// Modal de recherche d'adresse de livraison avec autocomplétion Google Places
class DeliveryDestinationSearchModal extends StatefulWidget {
  final PlacesService placesService;
  final LatLng? pickupLocation;
  final String? initialSearch;
  final bool isPickup;
  final String? title;

  const DeliveryDestinationSearchModal({
    super.key,
    required this.placesService,
    this.pickupLocation,
    this.initialSearch,
    this.isPickup = false,
    this.title,
  });

  static Future<PlaceSearchResult?> show(
    BuildContext context, {
    required PlacesService placesService,
    LatLng? pickupLocation,
    String? initialSearch,
    bool isPickup = false,
    String? title,
  }) {
    return showModalBottomSheet<PlaceSearchResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => DeliveryDestinationSearchModal(
        placesService: placesService,
        pickupLocation: pickupLocation,
        initialSearch: initialSearch,
        isPickup: isPickup,
        title: title,
      ),
    );
  }

  @override
  State<DeliveryDestinationSearchModal> createState() =>
      _DeliveryDestinationSearchModalState();
}

class _DeliveryDestinationSearchModalState
    extends State<DeliveryDestinationSearchModal> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  List<PlaceSuggestion> _suggestions = [];
  List<RecentSuggestionModel> _recentDestinations = [];
  bool _isLoading = false;
  Timer? _debounceTimer;
  int _searchRequestId = 0;

  @override
  void initState() {
    super.initState();
    if (!MapConfig.hasRemoteKeys) {
      AppParamsService().initParams();
    }
    // Pré-remplissage immédiat sans flash depuis le cache mémoire des suggestions récentes
    final cached = HomeSuggestionsStorage.cachedSuggestions?.recent;
    if (cached != null && cached.isNotEmpty) {
      _recentDestinations = _deduplicateRecent(cached);
    }
    _loadRecentDestinations();

    if (widget.initialSearch != null && widget.initialSearch!.isNotEmpty) {
      _searchController.text = widget.initialSearch!;
      _performSearch(widget.initialSearch!);
    }
  }

  List<RecentSuggestionModel> _deduplicateRecent(
    List<RecentSuggestionModel> items,
  ) {
    final seen = <String>{};
    final unique = <RecentSuggestionModel>[];
    for (final item in items) {
      final rawTitle =
          item.label.trim().isNotEmpty ? item.label.trim() : item.address.trim();
      if (rawTitle.isEmpty) continue;
      final key = rawTitle.toLowerCase();
      if (seen.add(key)) {
        unique.add(item);
      }
    }
    return unique;
  }

  Future<void> _loadRecentDestinations() async {
    if (_recentDestinations.isEmpty) {
      try {
        final local = await RecentTripStorage.getRecentTrips();
        if (local.isNotEmpty && mounted) {
          setState(() {
            _recentDestinations = _deduplicateRecent(local);
          });
        }
      } catch (_) {}
    }

    try {
      final res = await RideService().getSuggestions();
      if (res != null && mounted) {
        await HomeSuggestionsStorage.saveSuggestions(res);
        if (res.recent.isNotEmpty) {
          setState(() {
            _recentDestinations = _deduplicateRecent(res.recent);
          });
        }
      }
    } catch (_) {}
  }

  String _formatDistanceFromPickup(double lat, double lng) {
    final origin = widget.pickupLocation;
    if (origin == null || (lat == 0.0 && lng == 0.0)) return '';
    final meters = Geolocator.distanceBetween(
      origin.latitude,
      origin.longitude,
      lat,
      lng,
    );
    final km = meters / 1000.0;
    if (km < 0.1) return '< 0.1 km';
    if (km < 10) return '${km.toStringAsFixed(1)} km';
    return '${km.round()} km';
  }

  Future<void> _selectRecentDestination(RecentSuggestionModel item) async {
    final title = item.label.trim().isNotEmpty
        ? item.label.trim()
        : item.address.trim();
    final fullAddr = item.address.trim().isNotEmpty ? item.address.trim() : title;
    final subtitle = PlacesService.formatPlaceSubtitle(title, fullAddr);

    if (item.lat != 0.0 || item.lng != 0.0) {
      Navigator.of(context).pop(
        PlaceSearchResult(
          id: item.id,
          mainText: title,
          secondaryText: subtitle,
          fullAddress: fullAddr,
          latitude: item.lat,
          longitude: item.lng,
        ),
      );
      return;
    }

    // Si l'entrée récente n'a pas encore de coordonnées, géocodage rapide via PlacesService
    setState(() => _isLoading = true);
    try {
      final results = await widget.placesService.autocomplete(
        fullAddr,
        userLocation: widget.pickupLocation,
      );
      if (results.isNotEmpty && mounted) {
        await _selectSuggestion(results.first);
        return;
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    if (query.trim().isEmpty) {
      _searchRequestId++;
      setState(() {
        _suggestions = [];
        _isLoading = false;
      });
      return;
    }

    setState(() {});
    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      _performSearch(query.trim());
    });
  }

  Future<void> _performSearch(String query) async {
    final requestId = ++_searchRequestId;
    setState(() => _isLoading = true);
    try {
      final results = await widget.placesService.autocomplete(
        query,
        userLocation: widget.pickupLocation,
      );
      if (mounted && requestId == _searchRequestId) {
        setState(() {
          _suggestions = results;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted && requestId == _searchRequestId) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _selectSuggestion(PlaceSuggestion suggestion) async {
    setState(() => _isLoading = true);
    try {
      final details = await widget.placesService.details(suggestion.placeId);
      if (mounted) {
        final result = PlaceSearchResult(
          id: suggestion.placeId,
          fullAddress: details.address.isNotEmpty
              ? details.address
              : suggestion.description,
          mainText: suggestion.mainText ?? details.address,
          secondaryText: suggestion.secondaryText ?? '',
          latitude: details.lat,
          longitude: details.lng,
        );
        Navigator.of(context).pop(result);
        return;
      }
    } catch (_) {}

    // Fallback si details ne renvoie rien ou échoue
    if (suggestion.latitude != null && suggestion.longitude != null && mounted) {
      final result = PlaceSearchResult(
        id: suggestion.placeId,
        fullAddress: suggestion.description,
        mainText: suggestion.mainText ?? suggestion.description,
        secondaryText: suggestion.secondaryText ?? '',
        latitude: suggestion.latitude!,
        longitude: suggestion.longitude!,
      );
      Navigator.of(context).pop(result);
    } else if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _pickOnMap() async {
    final defaultLocation = widget.pickupLocation ??
        const LatLng(14.6928, -17.4730);

    final result = await Navigator.of(context).push<PlaceSearchResult>(
      MaterialPageRoute(
        builder: (ctx) => PickupMapLocationPickerPage(
          initialLocation: defaultLocation,
          initialMainText: widget.isPickup
              ? 'Choisir le point de départ'
              : 'Choisir l\'adresse de livraison',
          placesService: widget.placesService,
        ),
      ),
    );

    if (result != null && mounted) {
      Navigator.of(context).pop(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final sheetHeight = mediaQuery.size.height * 0.88;

    return SizedBox(
      height: sheetHeight,
      child: Column(
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 40,
              height: 4.5,
              decoration: BoxDecoration(
                color: AppColors.slateBorder,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),

          // Header avec bouton fermeture et Titre
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Material(
                  color: AppColors.slateLightBg,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    customBorder: const CircleBorder(),
                    child: const SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(
                        Icons.close_rounded,
                        color: AppColors.licensePlateBg,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    widget.title ??
                        (widget.isPickup
                            ? 'Point de départ'
                            : 'Adresse de livraison'),
                    style: GoogleFonts.inter(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.slateDark,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 10),

          // Barre de recherche avec autocomplétion
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.neutralInputBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.slateBorder, width: 1),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 14),
                  if (widget.isPickup)
                    const Icon(
                      Icons.inventory_2_outlined,
                      size: 20,
                      color: AppColors.neutralIconGrey,
                    )
                  else
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: Center(
                        child: SvgPicture.asset(
                          AppConstants.assetFlagIcon,
                          width: 18,
                          height: 18,
                          colorFilter: const ColorFilter.mode(
                            AppColors.neutralIconGrey,
                            BlendMode.srcIn,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      focusNode: _focusNode,
                      autofocus: true,
                      onChanged: _onSearchChanged,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: AppColors.slateDark,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.isPickup
                            ? 'Où récupérer le colis ?'
                            : 'Où livrer le colis ?',
                        hintStyle: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w400,
                          color: AppColors.neutralPlaceholder,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  if (_searchController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(
                        Icons.clear_rounded,
                        size: 18,
                        color: AppColors.neutralPlaceholder,
                      ),
                      onPressed: () {
                        _searchController.clear();
                        _onSearchChanged('');
                      },
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Option rapide : Choisir sur la carte
          InkWell(
            onTap: _pickOnMap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.map_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Choisir sur la carte',
                          style: GoogleFonts.inter(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.slateDark,
                          ),
                        ),
                        Text(
                          widget.isPickup
                              ? 'Placer le point de départ manuellement'
                              : 'Placer le repère de livraison manuellement',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: AppColors.neutralIconGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.neutralPlaceholder,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),

          const Divider(height: 1, thickness: 1, color: AppColors.slateLightBg),

          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            ),

          // Liste des trajets récents (champ vide) ou des suggestions d'autocomplétion
          Expanded(
            child: _searchController.text.trim().isEmpty
                ? _buildRecentDestinationsList()
                : _suggestions.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Aucune adresse trouvée pour "${_searchController.text}"',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              color: AppColors.neutralPlaceholder,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: _suggestions.length,
                        separatorBuilder: (_, _) => const Divider(
                          height: 1,
                          indent: 64,
                          endIndent: 16,
                          color: AppColors.slateLightBg,
                        ),
                        itemBuilder: (context, index) {
                          final item = _suggestions[index];
                          return ListTile(
                            onTap: () => _selectSuggestion(item),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: AppColors.slateLightBg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.location_on_rounded,
                                color: AppColors.neutralIconGrey,
                                size: 20,
                              ),
                            ),
                            title: Text(
                              item.mainText ?? item.description,
                              style: GoogleFonts.inter(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.slateDark,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: item.secondaryText?.isNotEmpty == true
                                ? Text(
                                    item.secondaryText!,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w400,
                                      color: AppColors.neutralIconGrey,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : null,
                            trailing: item.distanceKm != null
                                ? Text(
                                    '${item.distanceKm} km',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.neutralPlaceholder,
                                    ),
                                  )
                                : null,
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentDestinationsList() {
    if (_recentDestinations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Tapez une adresse ou un quartier de Dakar',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: AppColors.neutralPlaceholder,
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
          child: Text(
            'Trajets récents',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.neutralIconGrey,
              letterSpacing: 0.2,
            ),
          ),
        ),
        Expanded(
          child: ListView.separated(
            key: const Key('delivery_search_recent_list'),
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: _recentDestinations.length,
            separatorBuilder: (_, _) => const Divider(
              height: 1,
              indent: 64,
              endIndent: 16,
              color: AppColors.slateLightBg,
            ),
            itemBuilder: (context, index) {
              final item = _recentDestinations[index];
              final title = item.label.trim().isNotEmpty
                  ? item.label.trim()
                  : item.address.trim();
              final subtitle = PlacesService.formatPlaceSubtitle(
                title,
                item.address,
              );
              final distance = _formatDistanceFromPickup(item.lat, item.lng);

              return ListTile(
                key: Key('delivery_recent_item_$index'),
                onTap: () => _selectRecentDestination(item),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                leading: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.slateLightBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.history_rounded,
                    color: AppColors.neutralIconGrey,
                    size: 20,
                  ),
                ),
                title: Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.slateDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: subtitle.isNotEmpty
                    ? Text(
                        subtitle,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: AppColors.neutralIconGrey,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : null,
                trailing: distance.isNotEmpty
                    ? Text(
                        distance,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.neutralPlaceholder,
                        ),
                      )
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }
}

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/repositories/delivery_repository.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_state.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';

/// BLoC central de la livraison Express Seddo :
/// - Gère le devis dynamique (`POST /v1/deliveries/quote`) avec polyline, trafic, créneaux et suppléments.
/// - Gère la sélection de catégorie, délai, sac isotherme et note de prise en charge (`pickupNote`).
/// - Gère la création de commande (`POST /v1/deliveries`).
class DeliveryBloc extends Bloc<DeliveryEvent, DeliveryState> {
  final DeliveryRepository _repository;
  int _quoteRequestSeq = 0;

  DeliveryBloc({DeliveryRepository? repository})
      : _repository = repository ?? DeliveryRepository(),
        super(const DeliveryState()) {
    on<DeliveryQuoteRequested>(_onQuoteRequested);
    on<DeliveryCategorySelected>(_onCategorySelected);
    on<DeliveryDelaySelected>(_onDelaySelected);
    on<DeliveryInsulatedBagToggled>(_onInsulatedBagToggled);
    on<DeliveryPickupNoteUpdated>(_onPickupNoteUpdated);
    on<DeliveryOrderSubmitted>(_onOrderSubmitted);
    on<DeliveryOrderReset>(_onOrderReset);
    on<DeliveryCurrentRequested>(_onCurrentRequested);
    on<DeliveryActiveOrderSeeded>(_onActiveOrderSeeded);
    on<DeliveryDetailsRequested>(_onDetailsRequested);
    on<DeliveryCancelRequested>(_onCancelRequested);
    on<DeliveryNearbyDriversRequested>(_onNearbyDriversRequested);
    on<DeliveryRealtimeStatusReceived>(_onRealtimeStatusReceived);
    on<DeliveryRealtimeRouteReceived>(_onRealtimeRouteReceived);
    on<DeliveryDriverRatingSubmitted>(_onDriverRatingSubmitted);
    on<DeliveryStopsSynced>(_onStopsSynced);
    on<DeliveryStopAdded>(_onStopAdded);
    on<DeliveryStopReplaced>(_onStopReplaced);
    on<DeliveryStopRemoved>(_onStopRemoved);
    on<DeliveryStopDetailsUpdated>(_onStopDetailsUpdated);
  }

  static bool _isPlaceholderDriverName(String? name) {
    final n = (name ?? '').trim().toLowerCase();
    return n.isEmpty || n == 'chauffeur seddo' || n == 'coursier seddo';
  }

  static DriverModel? _mergeDriver(DriverModel? incoming, DriverModel? existing) {
    if (incoming == null) return existing;
    if (existing == null) return incoming;
    final useExistingName = _isPlaceholderDriverName(incoming.name) &&
        !_isPlaceholderDriverName(existing.name);
    final useExistingPhone = (incoming.phone.trim().isEmpty ||
            incoming.phone == '+221 77 123 45 67') &&
        existing.phone.trim().isNotEmpty &&
        existing.phone != '+221 77 123 45 67';
    return incoming.copyWith(
      name: useExistingName ? existing.name : incoming.name,
      phone: useExistingPhone ? existing.phone : incoming.phone,
      photoUrl: (incoming.photoUrl != null && incoming.photoUrl!.trim().isNotEmpty)
          ? incoming.photoUrl
          : existing.photoUrl,
      rating: useExistingName ? existing.rating : incoming.rating,
    );
  }

  DeliveryRepository get repository => _repository;

  Future<void> _onQuoteRequested(
    DeliveryQuoteRequested event,
    Emitter<DeliveryState> emit,
  ) async {
    final requestSeq = ++_quoteRequestSeq;
    final effectiveNote = event.pickupNote ?? state.pickupNote;

    emit(
      state.copyWith(
        isLoadingQuote: true,
        clearQuoteError: true,
        pickupNote: effectiveNote,
      ),
    );

    try {
      final effectiveStops = event.stops.isNotEmpty
          ? event.stops
          : (state.stops.length > 1
              ? state.stops.sublist(0, state.stops.length - 1)
              : const <DeliveryStopPoint>[]);
      final quote = await _repository.getQuote(
        pickup: event.pickup,
        dropoff: event.dropoff,
        pickupAddress: event.pickupAddress,
        dropoffAddress: event.dropoffAddress,
        pickupNote: effectiveNote,
        stops: effectiveStops,
      );

      // Ignore une réponse obsolète si une requête plus récente a été lancée
      if (requestSeq != _quoteRequestSeq) return;

      emit(
        state.copyWith(
          isLoadingQuote: false,
          quote: quote,
          clearQuoteError: true,
        ),
      );
    } on DeliveryApiException catch (e) {
      if (requestSeq != _quoteRequestSeq) return;
      emit(
        state.copyWith(
          isLoadingQuote: false,
          quoteError: e.message,
          quoteErrorCode: e.code,
        ),
      );
    } catch (e) {
      if (requestSeq != _quoteRequestSeq) return;
      emit(
        state.copyWith(
          isLoadingQuote: false,
          quoteError: ApiErrorLocalizer.localizeError(
            e,
            fallbackFr: 'Impossible de récupérer le devis de livraison.',
            fallbackEn: 'Unable to fetch the delivery quote.',
          ),
          quoteErrorCode: 'UNKNOWN',
        ),
      );
    }
  }

  void _onCategorySelected(
    DeliveryCategorySelected event,
    Emitter<DeliveryState> emit,
  ) {
    emit(state.copyWith(selectedCategory: event.deliveryType));
  }

  void _onDelaySelected(
    DeliveryDelaySelected event,
    Emitter<DeliveryState> emit,
  ) {
    final apiDelay = DeliveryDelayOptionModel.apiDelayFromUiId(event.delay);
    emit(state.copyWith(selectedDelay: apiDelay));
  }

  void _onInsulatedBagToggled(
    DeliveryInsulatedBagToggled event,
    Emitter<DeliveryState> emit,
  ) {
    emit(state.copyWith(insulatedBag: event.enabled));
  }

  Future<void> _onPickupNoteUpdated(
    DeliveryPickupNoteUpdated event,
    Emitter<DeliveryState> emit,
  ) async {
    emit(state.copyWith(pickupNote: event.note.trim()));
    if (event.pickup != null && event.dropoff != null) {
      add(
        DeliveryQuoteRequested(
          pickup: event.pickup!,
          dropoff: event.dropoff!,
          dropoffAddress: event.dropoffAddress,
          pickupNote: event.note.trim(),
        ),
      );
    }
  }

  Future<void> _onOrderSubmitted(
    DeliveryOrderSubmitted event,
    Emitter<DeliveryState> emit,
  ) async {
    emit(
      state.copyWith(
        isSubmittingOrder: true,
        clearOrderError: true,
      ),
    );

    try {
      final order = await _repository.createDelivery(event.request);
      final fallbackStops = state.quote != null && state.quote!.stops.isNotEmpty
          ? state.quote!.stops
          : (state.stops.length > 1
              ? state.stops
                  .sublist(0, state.stops.length - 1)
                  .map(
                    (s) => RideStopQuoteModel(
                      lat: s.location.latitude,
                      lng: s.location.longitude,
                      address: s.address,
                    ),
                  )
                  .toList()
              : const <RideStopQuoteModel>[]);
      final fallbackPolylinePoints =
          state.quote != null && state.quote!.polylinePoints.length >= 2
              ? state.quote!.polylinePoints
              : const <LatLng>[];
      final fallbackTraffic = state.quote?.traffic ?? const <TrafficSegmentModel>[];
      final enrichedOrder = order.copyWith(
        stops: order.stops.isNotEmpty ? order.stops : fallbackStops,
        plannedPolyline: order.plannedPolyline.isNotEmpty
            ? order.plannedPolyline
            : (state.quote?.polyline ?? ''),
        plannedPolylinePoints: order.plannedPolylinePoints.length >= 2
            ? order.plannedPolylinePoints
            : fallbackPolylinePoints,
        plannedTraffic: order.plannedTraffic.isNotEmpty
            ? order.plannedTraffic
            : fallbackTraffic,
      );
      DeliveryService.lastCreatedOrder = enrichedOrder;
      emit(
        state.copyWith(
          isSubmittingOrder: false,
          createdOrder: enrichedOrder,
          clearOrderError: true,
        ),
      );
    } on DeliveryApiException catch (e) {
      emit(
        state.copyWith(
          isSubmittingOrder: false,
          orderError: e.message,
          orderErrorCode: e.code,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          isSubmittingOrder: false,
          orderError: ApiErrorLocalizer.localizeError(
            e,
            fallbackFr: 'Impossible de finaliser la commande de livraison.',
            fallbackEn: 'Unable to finalize the delivery order.',
          ),
          orderErrorCode: 'UNKNOWN',
        ),
      );
    }
  }

  void _onOrderReset(
    DeliveryOrderReset event,
    Emitter<DeliveryState> emit,
  ) {
    DeliveryService.lastCreatedOrder = null;
    emit(
      state.copyWith(
        isSubmittingOrder: false,
        isLoadingDeliveryDetails: false,
        isCancellingDelivery: false,
        clearCreatedOrder: true,
        clearCancelResult: true,
        clearOrderError: true,
        clearCancelError: true,
      ),
    );
  }

  Future<void> _onCurrentRequested(
    DeliveryCurrentRequested event,
    Emitter<DeliveryState> emit,
  ) async {
    emit(state.copyWith(isLoadingCurrentDelivery: true));
    try {
      final current = await _repository.getCurrentDelivery();
      if (current == null) {
        emit(
          state.copyWith(
            isLoadingCurrentDelivery: false,
            clearCreatedOrder: true,
          ),
        );
        return;
      }
      final existing = state.createdOrder;
      final isSameOrder = existing != null && existing.id == current.id;
      final merged = isSameOrder
          ? current.copyWith(
              plannedPolyline: current.plannedPolyline.isNotEmpty
                  ? current.plannedPolyline
                  : existing.plannedPolyline,
              plannedPolylinePoints: current.plannedPolylinePoints.length >= 2
                  ? current.plannedPolylinePoints
                  : existing.plannedPolylinePoints,
              plannedTraffic: current.plannedTraffic.isNotEmpty
                  ? current.plannedTraffic
                  : existing.plannedTraffic,
              stops: current.stops.isNotEmpty ? current.stops : existing.stops,
            )
          : current;
      DeliveryService.lastCreatedOrder = merged;
      emit(
        state.copyWith(
          isLoadingCurrentDelivery: false,
          createdOrder: merged,
        ),
      );
    } catch (_) {
      emit(state.copyWith(isLoadingCurrentDelivery: false));
    }
  }

  void _onActiveOrderSeeded(
    DeliveryActiveOrderSeeded event,
    Emitter<DeliveryState> emit,
  ) {
    DeliveryService.lastCreatedOrder = event.order;
    emit(
      state.copyWith(
        createdOrder: event.order,
        clearOrderError: true,
        clearCancelError: true,
      ),
    );
  }

  /// Appel ponctuel GET /v1/deliveries/{id} (jamais de boucle / polling).
  Future<void> _onDetailsRequested(
    DeliveryDetailsRequested event,
    Emitter<DeliveryState> emit,
  ) async {
    if (event.deliveryId.trim().isEmpty) return;
    emit(state.copyWith(isLoadingDeliveryDetails: true));
    try {
      final details = await _repository.getDeliveryDetails(event.deliveryId);
      final existing = state.createdOrder;
      final detailStatus = details.status.toUpperCase().trim();
      final shouldClearDriver = detailStatus == 'SEARCHING' ||
          detailStatus == 'PAYMENT_PENDING' ||
          detailStatus == 'PENDING' ||
          details.isNoDriver ||
          detailStatus == 'EXPIRED' ||
          detailStatus == 'CANCELLED_BY_DRIVER' ||
          detailStatus == 'DRIVER_CANCELLED';
      final merged = details.copyWith(
        clearDriver: shouldClearDriver && details.driver == null,
        driver: shouldClearDriver && details.driver == null
            ? null
            : _mergeDriver(details.driver, existing?.driver),
        plannedPolylinePoints: details.plannedPolylinePoints.length >= 2
            ? details.plannedPolylinePoints
            : existing?.plannedPolylinePoints,
        plannedTraffic: details.plannedTraffic.isNotEmpty
            ? details.plannedTraffic
            : existing?.plannedTraffic,
        stops: details.stops.isNotEmpty ? details.stops : existing?.stops,
      );
      DeliveryService.lastCreatedOrder = merged;
      emit(
        state.copyWith(
          isLoadingDeliveryDetails: false,
          createdOrder: merged,
        ),
      );
    } catch (_) {
      emit(state.copyWith(isLoadingDeliveryDetails: false));
    }
  }

  /// Annulation via POST /v1/deliveries/{id}/cancel
  Future<void> _onCancelRequested(
    DeliveryCancelRequested event,
    Emitter<DeliveryState> emit,
  ) async {
    emit(
      state.copyWith(
        isCancellingDelivery: true,
        clearCancelError: true,
      ),
    );
    try {
      final result = await _repository.cancelDelivery(
        deliveryId: event.deliveryId,
        reason: event.reason,
      );
      final updatedOrder = result.updatedOrder ??
          state.createdOrder?.copyWith(
            status: result.status,
            cancelFee: result.cancelFee,
            cancelReason: result.reason,
            refund: result.refund,
            cancelledAt: DateTime.now(),
          );
      if (updatedOrder != null) {
        DeliveryService.lastCreatedOrder = updatedOrder;
      }
      emit(
        state.copyWith(
          isCancellingDelivery: false,
          createdOrder: updatedOrder,
          cancelResult: result,
          clearCancelError: true,
        ),
      );
    } on DeliveryApiException catch (e) {
      emit(
        state.copyWith(
          isCancellingDelivery: false,
          cancelError: e.message,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          isCancellingDelivery: false,
          cancelError: ApiErrorLocalizer.localizeError(
            e,
            fallbackFr: 'Impossible d\'annuler la livraison pour le moment.',
            fallbackEn: 'Unable to cancel the delivery right now.',
          ),
        ),
      );
    }
  }

  Future<void> _onNearbyDriversRequested(
    DeliveryNearbyDriversRequested event,
    Emitter<DeliveryState> emit,
  ) async {
    try {
      final result = await _repository.getNearbyDeliveryDrivers(
        lat: event.lat,
        lng: event.lng,
      );
      if (result != null) {
        emit(state.copyWith(nearbyDrivers: result));
      }
    } catch (_) {
      // Silencieux : ne jamais bloquer le parcours devis/commande
    }
  }

  void _onRealtimeStatusReceived(
    DeliveryRealtimeStatusReceived event,
    Emitter<DeliveryState> emit,
  ) {
    final current = state.createdOrder;
    if (current == null) return;
    final normStatus = event.status.toUpperCase().trim();
    final shouldClearDriver = normStatus == 'SEARCHING' ||
        normStatus == 'PAYMENT_PENDING' ||
        normStatus == 'PENDING' ||
        normStatus == 'NO_DRIVER' ||
        normStatus == 'EXPIRED' ||
        normStatus == 'CANCELLED_BY_DRIVER' ||
        normStatus == 'DRIVER_CANCELLED';
    final updated = current.copyWith(
      status: normStatus,
      clearDriver: shouldClearDriver && event.driver == null,
      driver: shouldClearDriver && event.driver == null
          ? null
          : _mergeDriver(event.driver, current.driver),
      cancelReason: event.cancelReason ?? current.cancelReason,
    );
    DeliveryService.lastCreatedOrder = updated;
    emit(state.copyWith(createdOrder: updated));
  }

  Future<void> _onDriverRatingSubmitted(
    DeliveryDriverRatingSubmitted event,
    Emitter<DeliveryState> emit,
  ) async {
    await _repository.submitDriverRating(
      deliveryId: event.deliveryId,
      rating: event.rating,
      comment: event.comment,
    );
  }

  void _onRealtimeRouteReceived(
    DeliveryRealtimeRouteReceived event,
    Emitter<DeliveryState> emit,
  ) {
    final current = state.createdOrder;
    if (current == null || event.points.length < 2) return;
    final updated = current.copyWith(
      plannedPolylinePoints: event.points,
      plannedTraffic: event.traffic.isNotEmpty
          ? event.traffic
          : current.plannedTraffic,
      hasLiveRoute: true,
    );
    DeliveryService.lastCreatedOrder = updated;
    emit(state.copyWith(createdOrder: updated));
  }

  static bool _didStopsRouteChange(
    List<DeliveryStopPoint> previous,
    List<DeliveryStopPoint> next,
  ) {
    if (previous.length != next.length) return true;
    for (int i = 0; i < previous.length; i++) {
      if ((previous[i].location.latitude - next[i].location.latitude).abs() >
              0.0001 ||
          (previous[i].location.longitude - next[i].location.longitude).abs() >
              0.0001 ||
          previous[i].address.trim() != next[i].address.trim()) {
        return true;
      }
    }
    return false;
  }

  void _onStopsSynced(
    DeliveryStopsSynced event,
    Emitter<DeliveryState> emit,
  ) {
    final capped = event.stops.take(AppConstants.maxDeliveryStops).toList();
    final routeChanged = _didStopsRouteChange(state.stops, capped);
    emit(
      state.copyWith(
        stops: List<DeliveryStopPoint>.unmodifiable(capped),
        clearQuote: routeChanged,
      ),
    );
  }

  void _onStopAdded(
    DeliveryStopAdded event,
    Emitter<DeliveryState> emit,
  ) {
    if (!state.canAddMoreStops) return;
    final next = List<DeliveryStopPoint>.from(state.stops)..add(event.stop);
    emit(
      state.copyWith(
        stops: List<DeliveryStopPoint>.unmodifiable(next),
        clearQuote: true,
      ),
    );
  }

  void _onStopReplaced(
    DeliveryStopReplaced event,
    Emitter<DeliveryState> emit,
  ) {
    if (event.index < 0 || event.index >= state.stops.length) return;
    final next = List<DeliveryStopPoint>.from(state.stops);
    next[event.index] = event.stop;
    final routeChanged = _didStopsRouteChange(state.stops, next);
    emit(
      state.copyWith(
        stops: List<DeliveryStopPoint>.unmodifiable(next),
        clearQuote: routeChanged,
      ),
    );
  }

  void _onStopRemoved(
    DeliveryStopRemoved event,
    Emitter<DeliveryState> emit,
  ) {
    if (event.index < 0 || event.index >= state.stops.length) return;
    final next = List<DeliveryStopPoint>.from(state.stops)
      ..removeAt(event.index);
    emit(
      state.copyWith(
        stops: List<DeliveryStopPoint>.unmodifiable(next),
        clearQuote: true,
      ),
    );
  }

  void _onStopDetailsUpdated(
    DeliveryStopDetailsUpdated event,
    Emitter<DeliveryState> emit,
  ) {
    if (event.index < 0 || event.index >= state.stops.length) return;
    final next = List<DeliveryStopPoint>.from(state.stops);
    final existing = next[event.index];
    next[event.index] = existing.copyWith(
      address: event.details.address.isNotEmpty
          ? event.details.address
          : existing.address,
      location: event.details.location ?? existing.location,
      details: event.details,
    );
    emit(state.copyWith(stops: List<DeliveryStopPoint>.unmodifiable(next)));
  }
}

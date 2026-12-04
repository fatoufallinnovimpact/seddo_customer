import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/repositories/delivery_repository.dart';
import 'package:seddo/features/delivery/data/services/delivery_service.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_event.dart';
import 'package:seddo/features/delivery/domain/bloc/delivery_state.dart';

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
    on<DeliveryRealtimeStatusReceived>(_onRealtimeStatusReceived);
    on<DeliveryRealtimeRouteReceived>(_onRealtimeRouteReceived);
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
      final quote = await _repository.getQuote(
        pickup: event.pickup,
        dropoff: event.dropoff,
        dropoffAddress: event.dropoffAddress,
        pickupNote: effectiveNote,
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
          quoteError: 'Impossible de récupérer le devis de livraison.',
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
      emit(
        state.copyWith(
          isSubmittingOrder: false,
          createdOrder: order,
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
          orderError: 'Impossible de finaliser la commande de livraison.',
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
      emit(
        state.copyWith(
          isLoadingCurrentDelivery: false,
          createdOrder: current,
          clearCreatedOrder: current == null,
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
      final merged = details.copyWith(
        driver: details.driver ?? existing?.driver,
        plannedPolylinePoints: details.plannedPolylinePoints.length >= 2
            ? details.plannedPolylinePoints
            : existing?.plannedPolylinePoints,
        plannedTraffic: details.plannedTraffic.isNotEmpty
            ? details.plannedTraffic
            : existing?.plannedTraffic,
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
    } catch (_) {
      emit(
        state.copyWith(
          isCancellingDelivery: false,
          cancelError: 'Impossible d\'annuler la livraison pour le moment.',
        ),
      );
    }
  }

  void _onRealtimeStatusReceived(
    DeliveryRealtimeStatusReceived event,
    Emitter<DeliveryState> emit,
  ) {
    final current = state.createdOrder;
    if (current == null) return;
    final updated = current.copyWith(
      status: event.status.toUpperCase().trim(),
      driver: event.driver ?? current.driver,
    );
    DeliveryService.lastCreatedOrder = updated;
    emit(state.copyWith(createdOrder: updated));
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
    );
    DeliveryService.lastCreatedOrder = updated;
    emit(state.copyWith(createdOrder: updated));
  }
}

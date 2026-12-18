import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/safety/data/repositories/safety_repository.dart';
import 'package:seddo/features/safety/domain/bloc/safety_event.dart';
import 'package:seddo/features/safety/domain/bloc/safety_state.dart';

export 'safety_event.dart';
export 'safety_state.dart';

/// BLoC for Safety feature following Innov & Impact Africa guidelines:
/// - Un feature = un BLoC
/// - Séparer clairement : Event, State, Bloc
/// - Communique uniquement avec les repositories
class SafetyBloc extends Bloc<SafetyEvent, SafetyState> {
  final SafetyRepository _repository;

  SafetyBloc({SafetyRepository? repository})
      : _repository = repository ?? SafetyRepository(),
        super(_buildInitialState(repository)) {
    on<SafetyLoadRequested>(_onLoadRequested);
    on<SafetySosTriggered>(_onSosTriggered);
    on<SafetySosDismissed>(_onSosDismissed);
    on<SafetyContactAdded>(_onContactAdded);
    on<SafetyContactUpdated>(_onContactUpdated);
    on<SafetyContactRemoved>(_onContactRemoved);
    on<SafetyAutoShareToggled>(_onAutoShareToggled);
    on<SafetyPinCodeToggled>(_onPinCodeToggled);
    on<SafetyDetourAlertToggled>(_onDetourAlertToggled);
  }

  static SafetyState _buildInitialState(SafetyRepository? repository) {
    final cached = repository != null
        ? repository.memoryCachedContacts
        : SafetyRepository().memoryCachedContacts;
    if (cached != null) {
      return SafetyState(
        status: SafetyStatus.success,
        contacts: cached,
      );
    }
    return const SafetyState();
  }

  Future<void> _onLoadRequested(
    SafetyLoadRequested event,
    Emitter<SafetyState> emit,
  ) async {
    // 1. Hydratation instantanée depuis le cache mémoire / SharedPreferences (sans spinner)
    if (state.status == SafetyStatus.initial) {
      final cached = await _repository.getCachedEmergencyContacts();
      if (cached != null) {
        emit(state.copyWith(
          status: SafetyStatus.success,
          contacts: cached,
          clearError: true,
        ));
      }
    }

    // 2. Synchronisation silencieuse en arrière-plan depuis l'API (stale-while-revalidate)
    try {
      final contacts = await _repository.getEmergencyContacts();
      if (state.status != SafetyStatus.success || state.contacts != contacts) {
        emit(state.copyWith(
          status: SafetyStatus.success,
          contacts: contacts,
          clearError: true,
        ));
      }
    } catch (e) {
      if (state.status != SafetyStatus.success) {
        emit(state.copyWith(
          status: SafetyStatus.failure,
          errorMessage: ApiErrorLocalizer.localizeError(e),
        ));
      }
    }
  }

  Future<void> _onSosTriggered(
    SafetySosTriggered event,
    Emitter<SafetyState> emit,
  ) async {
    emit(state.copyWith(isSendingSos: true, clearError: true));
    try {
      await _repository.triggerSosAlert(
        rideId: event.rideId,
        latitude: event.latitude,
        longitude: event.longitude,
      );
      emit(state.copyWith(
        isSendingSos: false,
        sosTriggered: true,
        userFeedbackMessage: 'safety.sos_sent_success',
      ));
    } catch (e) {
      emit(state.copyWith(
        isSendingSos: false,
        errorMessage: ApiErrorLocalizer.localizeError(e),
      ));
    }
  }

  void _onSosDismissed(
    SafetySosDismissed event,
    Emitter<SafetyState> emit,
  ) {
    emit(state.copyWith(sosTriggered: false));
  }

  Future<void> _onContactAdded(
    SafetyContactAdded event,
    Emitter<SafetyState> emit,
  ) async {
    if (state.contacts.length >= AppConstants.maxEmergencyContacts) {
      emit(state.copyWith(
        errorMessage: 'safety.max_contacts_reached',
      ));
      return;
    }

    emit(state.copyWith(isUpdatingContacts: true, clearError: true));
    try {
      final updatedList = await _repository.addEmergencyContact(
        event.contact,
        state.contacts,
      );
      emit(state.copyWith(
        isUpdatingContacts: false,
        contacts: updatedList,
        userFeedbackMessage: event.contact.name,
      ));
    } catch (e) {
      emit(state.copyWith(
        isUpdatingContacts: false,
        errorMessage: ApiErrorLocalizer.localizeError(e),
      ));
    }
  }

  Future<void> _onContactUpdated(
    SafetyContactUpdated event,
    Emitter<SafetyState> emit,
  ) async {
    emit(state.copyWith(isUpdatingContacts: true, clearError: true));
    try {
      final updatedList = await _repository.updateEmergencyContact(
        event.originalId,
        event.updatedContact,
        state.contacts,
      );
      emit(state.copyWith(
        isUpdatingContacts: false,
        contacts: updatedList,
        userFeedbackMessage: 'updated:${event.updatedContact.name}',
      ));
    } catch (e) {
      emit(state.copyWith(
        isUpdatingContacts: false,
        errorMessage: ApiErrorLocalizer.localizeError(e),
      ));
    }
  }

  Future<void> _onContactRemoved(
    SafetyContactRemoved event,
    Emitter<SafetyState> emit,
  ) async {
    emit(state.copyWith(isUpdatingContacts: true, clearError: true));
    try {
      final updatedList = await _repository.deleteEmergencyContact(
        event.contactId,
        state.contacts,
      );
      emit(state.copyWith(
        isUpdatingContacts: false,
        contacts: updatedList,
      ));
    } catch (e) {
      emit(state.copyWith(
        isUpdatingContacts: false,
        errorMessage: ApiErrorLocalizer.localizeError(e),
      ));
    }
  }

  Future<void> _onAutoShareToggled(
    SafetyAutoShareToggled event,
    Emitter<SafetyState> emit,
  ) async {
    final nextVal = event.value;
    emit(state.copyWith(autoShare: nextVal));
    await _repository.updateSafetySettings(
      autoShare: nextVal,
      pinCode: state.pinCode,
      detourAlert: state.detourAlert,
    );
  }

  Future<void> _onPinCodeToggled(
    SafetyPinCodeToggled event,
    Emitter<SafetyState> emit,
  ) async {
    final nextVal = event.value;
    emit(state.copyWith(pinCode: nextVal));
    await _repository.updateSafetySettings(
      autoShare: state.autoShare,
      pinCode: nextVal,
      detourAlert: state.detourAlert,
    );
  }

  Future<void> _onDetourAlertToggled(
    SafetyDetourAlertToggled event,
    Emitter<SafetyState> emit,
  ) async {
    final nextVal = event.value;
    emit(state.copyWith(detourAlert: nextVal));
    await _repository.updateSafetySettings(
      autoShare: state.autoShare,
      pinCode: state.pinCode,
      detourAlert: nextVal,
    );
  }
}

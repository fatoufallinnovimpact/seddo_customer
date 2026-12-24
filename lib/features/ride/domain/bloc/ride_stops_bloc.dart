import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/domain/bloc/ride_stops_event.dart';
import 'package:seddo/features/ride/domain/bloc/ride_stops_state.dart';

/// BLoC gérant l'ajout, la modification, la suppression et l'affichage des arrêts
/// intermédiaires sur une course VTC (maximum 3 arrêts, architecture prête pour l'API).
class RideStopsBloc extends Bloc<RideStopsEvent, RideStopsState> {
  RideStopsBloc({
    required PlaceSearchResult departure,
    required PlaceSearchResult destination,
    List<PlaceSearchResult> initialStops = const [],
  }) : super(
          RideStopsState(
            departure: departure,
            destination: destination,
            stops: List<PlaceSearchResult>.unmodifiable(
              initialStops.take(3),
            ),
          ),
        ) {
    on<RideStopsDepartureUpdated>(_onDepartureUpdated);
    on<RideStopAdded>(_onStopAdded);
    on<RideStopReplaced>(_onStopReplaced);
    on<RideStopRemoved>(_onStopRemoved);
    on<RideDestinationReplaced>(_onDestinationReplaced);
    on<RideDestinationRemoved>(_onDestinationRemoved);
    on<RideItinerarySheetOpened>(_onItinerarySheetOpened);
    on<RideItinerarySheetClosed>(_onItinerarySheetClosed);
  }

  void _onDepartureUpdated(
    RideStopsDepartureUpdated event,
    Emitter<RideStopsState> emit,
  ) {
    emit(state.copyWith(departure: event.departure));
  }

  void _onStopAdded(
    RideStopAdded event,
    Emitter<RideStopsState> emit,
  ) {
    if (!state.canAddMoreStops) {
      emit(state.copyWith(isItinerarySheetOpen: true));
      return;
    }
    final nextStops = List<PlaceSearchResult>.from(state.stops)..add(event.stop);
    emit(
      state.copyWith(
        stops: List<PlaceSearchResult>.unmodifiable(nextStops),
        isItinerarySheetOpen: true,
      ),
    );
  }

  void _onStopReplaced(
    RideStopReplaced event,
    Emitter<RideStopsState> emit,
  ) {
    if (event.index < 0 || event.index >= state.stops.length) return;
    final nextStops = List<PlaceSearchResult>.from(state.stops);
    nextStops[event.index] = event.stop;
    emit(
      state.copyWith(
        stops: List<PlaceSearchResult>.unmodifiable(nextStops),
        isItinerarySheetOpen: true,
      ),
    );
  }

  void _onStopRemoved(
    RideStopRemoved event,
    Emitter<RideStopsState> emit,
  ) {
    if (event.index < 0 || event.index >= state.stops.length) return;
    final nextStops = List<PlaceSearchResult>.from(state.stops)
      ..removeAt(event.index);
    emit(
      state.copyWith(
        stops: List<PlaceSearchResult>.unmodifiable(nextStops),
      ),
    );
  }

  void _onDestinationReplaced(
    RideDestinationReplaced event,
    Emitter<RideStopsState> emit,
  ) {
    emit(
      state.copyWith(
        destination: event.destination,
        isItinerarySheetOpen: true,
      ),
    );
  }

  void _onDestinationRemoved(
    RideDestinationRemoved event,
    Emitter<RideStopsState> emit,
  ) {
    if (state.stops.isEmpty) return;
    final nextStops = List<PlaceSearchResult>.from(state.stops);
    final promotedDestination = nextStops.removeLast();
    emit(
      state.copyWith(
        destination: promotedDestination,
        stops: List<PlaceSearchResult>.unmodifiable(nextStops),
      ),
    );
  }

  void _onItinerarySheetOpened(
    RideItinerarySheetOpened event,
    Emitter<RideStopsState> emit,
  ) {
    emit(state.copyWith(isItinerarySheetOpen: true));
  }

  void _onItinerarySheetClosed(
    RideItinerarySheetClosed event,
    Emitter<RideStopsState> emit,
  ) {
    emit(state.copyWith(isItinerarySheetOpen: false));
  }
}

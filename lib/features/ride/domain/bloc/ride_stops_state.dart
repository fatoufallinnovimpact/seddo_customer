import 'package:equatable/equatable.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';

/// État BLoC des arrêts intermédiaires et du panneau Itinéraire sur une course VTC.
class RideStopsState extends Equatable {
  final PlaceSearchResult departure;
  final PlaceSearchResult destination;
  final List<PlaceSearchResult> stops;
  final bool isItinerarySheetOpen;

  const RideStopsState({
    required this.departure,
    required this.destination,
    this.stops = const [],
    this.isItinerarySheetOpen = false,
  });

  int get maxStops => AppConstants.maxRideStops;

  bool get canAddMoreStops => stops.length < maxStops;

  bool get hasStops => stops.isNotEmpty;

  /// Liste ordonnée complète des points de l'itinéraire : Départ -> Arrêts -> Arrivée.
  List<PlaceSearchResult> get orderedWaypoints => [
        departure,
        ...stops,
        destination,
      ];

  RideStopsState copyWith({
    PlaceSearchResult? departure,
    PlaceSearchResult? destination,
    List<PlaceSearchResult>? stops,
    bool? isItinerarySheetOpen,
  }) {
    return RideStopsState(
      departure: departure ?? this.departure,
      destination: destination ?? this.destination,
      stops: stops ?? this.stops,
      isItinerarySheetOpen: isItinerarySheetOpen ?? this.isItinerarySheetOpen,
    );
  }

  @override
  List<Object?> get props => [
        departure,
        destination,
        stops,
        isItinerarySheetOpen,
      ];
}

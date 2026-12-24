import 'package:equatable/equatable.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';

/// Événements BLoC pour la gestion des arrêts intermédiaires sur une course VTC
/// (jusqu'à 3 arrêts maximum, prêt pour le branchement futur des endpoints backend).
abstract class RideStopsEvent extends Equatable {
  const RideStopsEvent();

  @override
  List<Object?> get props => [];
}

/// Met à jour le point de départ (ex: après géocodage ou modification).
class RideStopsDepartureUpdated extends RideStopsEvent {
  final PlaceSearchResult departure;

  const RideStopsDepartureUpdated(this.departure);

  @override
  List<Object?> get props => [departure];
}

/// Ajoute un arrêt intermédiaire (limité à AppConstants.maxRideStops = 3)
/// et ouvre automatiquement la vue Itinéraire.
class RideStopAdded extends RideStopsEvent {
  final PlaceSearchResult stop;

  const RideStopAdded(this.stop);

  @override
  List<Object?> get props => [stop];
}

/// Remplace l'arrêt intermédiaire à l'index donné.
class RideStopReplaced extends RideStopsEvent {
  final int index;
  final PlaceSearchResult stop;

  const RideStopReplaced({
    required this.index,
    required this.stop,
  });

  @override
  List<Object?> get props => [index, stop];
}

/// Supprime l'arrêt intermédiaire à l'index donné.
class RideStopRemoved extends RideStopsEvent {
  final int index;

  const RideStopRemoved(this.index);

  @override
  List<Object?> get props => [index];
}

/// Remplace la destination finale depuis la vue Itinéraire.
class RideDestinationReplaced extends RideStopsEvent {
  final PlaceSearchResult destination;

  const RideDestinationReplaced(this.destination);

  @override
  List<Object?> get props => [destination];
}

/// Supprime la destination finale si au moins un arrêt existe :
/// le dernier arrêt devient alors la nouvelle destination finale.
class RideDestinationRemoved extends RideStopsEvent {
  const RideDestinationRemoved();
}

/// Ouvre le panneau inférieur « ITINÉRAIRE ».
class RideItinerarySheetOpened extends RideStopsEvent {
  const RideItinerarySheetOpened();
}

/// Ferme le panneau « ITINÉRAIRE » pour revenir au choix du véhicule et du prix.
class RideItinerarySheetClosed extends RideStopsEvent {
  const RideItinerarySheetClosed();
}

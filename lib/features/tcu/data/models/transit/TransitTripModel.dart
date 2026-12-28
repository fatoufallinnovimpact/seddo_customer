class TransitTripModel {
  final int id;
  final String tripId;
  final String stopId;
  final String routeId;
  final String serviceId;
  final String tripHeadsign;
  final String tripShortName;
  final String directionId;
  final String shapeId;

  TransitTripModel({
    required this.id,
    required this.tripId,
    required this.stopId,
    required this.routeId,
    required this.serviceId,
    required this.tripHeadsign,
    required this.tripShortName,
    required this.directionId,
    required this.shapeId,
  });

  factory TransitTripModel.fromJson(Map<String, dynamic> json) {
    return TransitTripModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      tripId: (json['tripId'] ?? '').toString(),
      stopId: (json['stopId'] ?? '').toString(),
      routeId: (json['routeId'] ?? '').toString(),
      serviceId: (json['serviceId'] ?? '').toString(),
      tripHeadsign: (json['tripHeadsign'] ?? '').toString(),
      tripShortName:
          (json['tripShortName'] ?? json['trip_short_name'] ?? '').toString(),
      directionId: (json['directionId'] ?? '').toString(),
      shapeId: (json['shapeId'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tripId': tripId,
      'stopId': stopId,
      'routeId': routeId,
      'serviceId': serviceId,
      'tripHeadsign': tripHeadsign,
      'trip_short_name': tripShortName,
      'directionId': directionId,
      'shapeId': shapeId,
    };
  }

  static List<TransitTripModel> fromJsonList(List<dynamic> list) {
    return list.map((item) => TransitTripModel.fromJson(item)).toList();
  }
}

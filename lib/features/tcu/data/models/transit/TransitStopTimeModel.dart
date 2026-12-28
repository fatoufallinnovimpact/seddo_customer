class TransitStopTimeModel {
  final int id;
  final String tripId;
  final String arrivalTime;
  final String departureTime;
  final String stopId;
  final String stopSequence;
  final String stopHeadsign;
  final String pickupType;
  final String dropOffType;
  final String shapeDistTraveled;
  final String timepoint;

  TransitStopTimeModel({
    required this.id,
    required this.tripId,
    required this.arrivalTime,
    required this.departureTime,
    required this.stopId,
    required this.stopSequence,
    required this.stopHeadsign,
    required this.pickupType,
    required this.dropOffType,
    required this.shapeDistTraveled,
    required this.timepoint,
  });

  factory TransitStopTimeModel.fromJson(Map<String, dynamic> json) {
    return TransitStopTimeModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      tripId: (json['tripId'] ?? '').toString(),
      arrivalTime: (json['arrivalTime'] ?? '').toString(),
      departureTime: (json['departureTime'] ?? '').toString(),
      stopId: (json['stopId'] ?? '').toString(),
      stopSequence:
          (json['stopSequence'] ?? json['stop_sequence'] ?? '').toString(),
      stopHeadsign: (json['stopHeadsign'] ?? '').toString(),
      pickupType: (json['pickupType'] ?? json['pickup_type'] ?? '').toString(),
      dropOffType:
          (json['dropOffType'] ?? json['drop_off_type'] ?? '').toString(),
      shapeDistTraveled: (json['shapeDistTraveledKm'] ??
              json['shapeDistTraveled'] ??
              json['shape_dist_traveled'] ??
              '')
          .toString(),
      timepoint: (json['timepoint'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tripId': tripId,
      'arrivalTime': arrivalTime,
      'departureTime': departureTime,
      'stopId': stopId,
      'stop_sequence': stopSequence,
      'stopHeadsign': stopHeadsign,
      'pickup_type': pickupType,
      'drop_off_type': dropOffType,
      'shape_dist_traveled': shapeDistTraveled,
      'timepoint': timepoint,
    };
  }

  static List<TransitStopTimeModel> fromJsonList(List<dynamic> list) {
    return list.map((item) => TransitStopTimeModel.fromJson(item)).toList();
  }
}

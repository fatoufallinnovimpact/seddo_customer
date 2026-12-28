class TransitStopModel {
  final String stopId;
  final String stopCode;
  final String stopName;
  final String stopDesc;
  final double stopLat;
  final double stopLon;
  final int locationType;
  final String parentStation;
  final String stopTimezone;
  final String platformCode;
  final String transitType;
  final String line;
  bool isMixt;

  TransitStopModel(
      {required this.stopId,
      required this.stopCode,
      required this.stopName,
      required this.stopDesc,
      required this.stopLat,
      required this.stopLon,
      required this.locationType,
      required this.parentStation,
      required this.stopTimezone,
      required this.platformCode,
      required this.transitType,
      this.line = "",
      this.isMixt = false});

  // Méthode pour convertir un Map en TransitStopModel
  factory TransitStopModel.fromJson(Map<String, dynamic> json) {
    double parseCoord(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v.trim()) ?? 0.0;
      return 0.0;
    }

    return TransitStopModel(
      stopId: (json['stopId'] ?? '').toString(),
      stopCode: (json['stopCode'] ?? '').toString(),
      stopName: (json['stopName'] ?? '').toString(),
      stopDesc: (json['stopDesc'] ?? '').toString(),
      stopLat: parseCoord(json['stopLat']),
      stopLon: parseCoord(json['stopLon']),
      locationType: (json['locationType'] as num?)?.toInt() ?? 0,
      parentStation: (json['parentStation'] ?? '').toString(),
      stopTimezone: (json['stopTimezone'] ?? '').toString(),
      platformCode: (json['platformCode'] ?? '').toString(),
      transitType: (json['transitType'] ?? '').toString(),
      line: '',
      isMixt: false,
    );
  }

  // Méthode pour convertir un TransitStopModel en Map
  Map<String, dynamic> toJson() {
    return {
      'stopId': stopId,
      'stopCode': stopCode,
      'stopName': stopName,
      'stopDesc': stopDesc,
      'stopLat': stopLat,
      'stopLon': stopLon,
      'locationType': locationType,
      'parentStation': parentStation,
      'stopTimezone': stopTimezone,
      'platformCode': platformCode,
      'transitType': transitType,
      'isMixt': isMixt,
      'line': line,
    };
  }

  static List<TransitStopModel> fromJsonList(List<dynamic> list) {
    return list.map((item) => TransitStopModel.fromJson(item)).toList();
  }
}

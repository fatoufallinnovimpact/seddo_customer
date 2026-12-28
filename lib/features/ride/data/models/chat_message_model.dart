enum ChatSender { customer, driver }

/// Chat message model for driver-passenger communication.
/// Follows Innov & Impact Africa guidelines (data/models/).
class ChatMessageModel {
  final String id;
  final ChatSender sender;
  final String text;
  final DateTime timestamp;
  final bool isRead;
  final String? rideId;

  const ChatMessageModel({
    required this.id,
    required this.sender,
    required this.text,
    required this.timestamp,
    this.isRead = true,
    this.rideId,
  });

  /// Parse backend JSON according to OpenAPI spec (GET /v1/rides/{id}/messages & WS ride.message)
  /// Handles flat or enveloped payloads:
  /// { "body": "...", "sender": "customer|driver", "createdAt": "..." }
  /// or { "rideId": "...", "message": { ... } } / { "data": { ... } }
  factory ChatMessageModel.fromJson(Map<String, dynamic> rawJson) {
    final nestedMessage = rawJson['message'] is Map
        ? Map<String, dynamic>.from(rawJson['message'] as Map)
        : (rawJson['data'] is Map
            ? Map<String, dynamic>.from(rawJson['data'] as Map)
            : null);
    final json = nestedMessage ?? rawJson;
    final rideId = (json['rideId'] ??
            json['deliveryId'] ??
            rawJson['rideId'] ??
            rawJson['deliveryId'])
        ?.toString();

    String senderStr = '';
    if (json['sender'] is Map) {
      final sMap = json['sender'] as Map;
      senderStr = (sMap['role'] ?? sMap['type'] ?? sMap['userType'] ?? sMap['name'] ?? '').toString();
    } else {
      senderStr = (json['sender'] ??
              json['senderType'] ??
              json['senderRole'] ??
              json['from'] ??
              json['role'] ??
              rawJson['sender'] ??
              rawJson['senderType'] ??
              rawJson['senderRole'] ??
              '')
          .toString();
    }
    senderStr = senderStr.toLowerCase();
    final isCustomer = senderStr == 'customer' ||
        senderStr == 'passenger' ||
        senderStr == 'client' ||
        senderStr == 'user' ||
        senderStr == 'rider' ||
        senderStr.contains('customer') ||
        senderStr.contains('client') ||
        senderStr.contains('passenger') ||
        senderStr.contains('rider');
    final sender = isCustomer ? ChatSender.customer : ChatSender.driver;

    DateTime parsedTime;
    try {
      final rawTime = json['createdAt'] ??
          json['timestamp'] ??
          json['sentAt'] ??
          json['date'] ??
          rawJson['createdAt'] ??
          rawJson['timestamp'];
      if (rawTime is String) {
        parsedTime = DateTime.tryParse(rawTime) ?? DateTime.now();
      } else if (rawTime is int) {
        parsedTime = DateTime.fromMillisecondsSinceEpoch(rawTime);
      } else {
        parsedTime = DateTime.now();
      }
    } catch (_) {
      parsedTime = DateTime.now();
    }

    final rawText = json['body'] ??
        json['text'] ??
        json['content'] ??
        (json['message'] is String ? json['message'] : null) ??
        rawJson['body'] ??
        rawJson['text'] ??
        rawJson['content'] ??
        '';

    return ChatMessageModel(
      id: (json['id'] ??
              json['_id'] ??
              rawJson['id'] ??
              rawJson['_id'] ??
              'msg_${DateTime.now().millisecondsSinceEpoch}')
          .toString(),
      sender: sender,
      text: rawText.toString(),
      timestamp: parsedTime,
      isRead: json['isRead'] ?? json['read'] ?? true,
      rideId: rideId,
    );
  }

  /// Serialize to backend JSON according to OpenAPI spec
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'body': text,
      'sender': sender == ChatSender.customer ? 'customer' : 'driver',
      'createdAt': timestamp.toIso8601String(),
      'isRead': isRead,
      if (rideId != null) 'rideId': rideId,
    };
  }

  ChatMessageModel copyWith({
    String? id,
    ChatSender? sender,
    String? text,
    DateTime? timestamp,
    bool? isRead,
    String? rideId,
  }) {
    return ChatMessageModel(
      id: id ?? this.id,
      sender: sender ?? this.sender,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      isRead: isRead ?? this.isRead,
      rideId: rideId ?? this.rideId,
    );
  }

  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

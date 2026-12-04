import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/network/api_client.dart';
import 'package:seddo/core/utils/api_endpoints.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';

/// Exception typée renvoyée par les endpoints de livraison (`POST /v1/deliveries/quote` et `POST /v1/deliveries`).
class DeliveryApiException implements Exception {
  final String code;
  final String message;
  final int? statusCode;

  const DeliveryApiException({
    required this.code,
    required this.message,
    this.statusCode,
  });

  @override
  String toString() => message;
}

/// Service HTTP distant pour la livraison Express Seddo.
/// - `POST /v1/deliveries/quote` : devis Express Moto / Express Voiture, délais, suppléments, polyline & trafic.
/// - `POST /v1/deliveries` : création de commande + lancement du paiement (CASH, WAVE, ORANGE_MONEY).
class DeliveryService {
  final Dio _dio;

  /// Dernière livraison créée (utile pour synchronisation & suivi)
  static DeliveryOrderModel? lastCreatedOrder;
  static Map<String, dynamic>? lastCreateError;

  DeliveryService({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  /// POST /v1/deliveries/quote
  Future<DeliveryQuoteModel> requestQuote({
    required LatLng pickup,
    required LatLng dropoff,
    String? dropoffAddress,
    String? pickupNote,
  }) async {
    final body = <String, dynamic>{
      'pickup': {
        'lat': pickup.latitude,
        'lng': pickup.longitude,
      },
      'dropoff': {
        'lat': dropoff.latitude,
        'lng': dropoff.longitude,
        if (dropoffAddress != null && dropoffAddress.trim().isNotEmpty)
          'address': dropoffAddress.trim(),
      },
      if (pickupNote != null && pickupNote.trim().isNotEmpty)
        'pickupNote': pickupNote.trim(),
    };

    try {
      debugPrint('[DeliveryService] 🚀 POST ${ApiEndpoints.deliveriesQuote}');
      final response = await _dio.post(
        ApiEndpoints.deliveriesQuote,
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 12),
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = _decodeMap(response.data);
        final quote = DeliveryQuoteModel.fromJson(data);
        debugPrint(
          '[DeliveryService] ✅ Devis reçu: distance=${quote.distanceM}m, '
          'options=${quote.options.length}, maxWeight=${quote.maxWeightKg}kg',
        );
        return quote;
      }

      throw DeliveryApiException(
        code: 'HTTP_${response.statusCode}',
        message: 'Impossible de calculer le tarif de livraison.',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      throw _mapDioError(e, isQuote: true);
    }
  }

  /// POST /v1/deliveries
  Future<DeliveryOrderModel> createDelivery(
    CreateDeliveryRequest request,
  ) async {
    final body = request.toJson();
    try {
      debugPrint('[DeliveryService] 🚀 POST ${ApiEndpoints.deliveries}');
      final response = await _dio.post(
        ApiEndpoints.deliveries,
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        lastCreateError = null;
        final data = _decodeMap(response.data);
        final order = DeliveryOrderModel.fromJson(data);
        lastCreatedOrder = order;
        debugPrint(
          '[DeliveryService] ✅ Livraison créée: id=${order.id}, ref=${order.ref}, '
          'status=${order.status}, price=${order.price} ${order.currency}, code=${order.code}',
        );
        return order;
      }

      throw DeliveryApiException(
        code: 'HTTP_${response.statusCode}',
        message: 'Impossible de créer la commande de livraison.',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      final err = _mapDioError(e, isQuote: false);
      lastCreateError = {
        'code': err.code,
        'message': err.message,
        'statusCode': err.statusCode,
      };
      throw err;
    }
  }

  /// GET /v1/deliveries/current
  /// Appel unique pour récupérer la livraison en cours du client (`{ "ride": ... }` ou `{ "ride": null }`).
  /// Aucun polling en boucle : les mises à jour suivantes (acceptation, annulation, position) passent par WebSocket.
  Future<DeliveryOrderModel?> getCurrentDelivery() async {
    try {
      debugPrint('[DeliveryService] 🚀 GET ${ApiEndpoints.deliveriesCurrent}');
      final response = await _dio.get(
        ApiEndpoints.deliveriesCurrent,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200) {
        final data = _decodeMap(response.data);
        final rideField = data['ride'];
        if (rideField == null) {
          debugPrint('[DeliveryService] ℹ️ Aucune livraison en cours (ride: null)');
          return null;
        }
        if (rideField is Map) {
          final order = DeliveryOrderModel.fromJson(data);
          if (order.id.isNotEmpty) {
            lastCreatedOrder = order;
            debugPrint(
              '[DeliveryService] ✅ Livraison en cours restaurée: '
              'id=${order.id}, ref=${order.ref}, status=${order.status}, code=${order.code}',
            );
            return order;
          }
        }
      }
    } on DioException catch (e) {
      debugPrint(
        '[DeliveryService] ⚠️ Erreur GET /v1/deliveries/current '
        '[${e.response?.statusCode}]: ${e.message}',
      );
    } catch (e) {
      debugPrint('[DeliveryService] ⚠️ Exception GET /v1/deliveries/current: $e');
    }
    return null;
  }

  /// GET /v1/deliveries/{id}
  /// Suivi détaillé d'une livraison (étapes, coursier, paiement, code de remise, polyline & trafic).
  /// Appel ponctuel uniquement (jamais en boucle / polling) : les transitions temps réel passent par WebSocket.
  Future<DeliveryOrderModel> getDeliveryDetails(String deliveryId) async {
    final url = ApiEndpoints.deliveryDetails(deliveryId);
    try {
      debugPrint('[DeliveryService] 🚀 GET $url');
      final response = await _dio.get(
        url,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200) {
        final data = _decodeMap(response.data);
        final order = DeliveryOrderModel.fromJson(data);
        if (order.id.isNotEmpty) {
          lastCreatedOrder = order;
          debugPrint(
            '[DeliveryService] ✅ Détails livraison $deliveryId reçus: '
            'status=${order.status}, ref=${order.ref}, code=${order.code}, '
            'driver=${order.driver?.name}',
          );
          return order;
        }
      }

      throw DeliveryApiException(
        code: 'HTTP_${response.statusCode}',
        message: 'Impossible de charger les détails de la livraison.',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      throw _mapDioError(e, isQuote: false);
    }
  }

  /// POST /v1/deliveries/{id}/cancel
  /// Annulation d'une livraison (gratuite avant acceptation et dans les 2 min qui suivent, frais Express ensuite).
  Future<DeliveryCancelResultModel> cancelDelivery({
    required String deliveryId,
    String reason = 'La livraison n\'est plus nécessaire',
  }) async {
    final cleanReason = reason.trim().isNotEmpty
        ? reason.trim()
        : 'La livraison n\'est plus nécessaire';
    final url = ApiEndpoints.deliveryCancel(deliveryId);
    try {
      debugPrint('[DeliveryService] 🚀 POST $url (reason="$cleanReason")');
      final response = await _dio.post(
        url,
        data: {'reason': cleanReason},
        options: Options(
          sendTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 12),
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = _decodeMap(response.data);
        final result = DeliveryCancelResultModel.fromJson(
          data,
          defaultReason: cleanReason,
        );
        if (result.updatedOrder != null) {
          lastCreatedOrder = result.updatedOrder;
        } else if (lastCreatedOrder != null && lastCreatedOrder!.id == deliveryId) {
          lastCreatedOrder = lastCreatedOrder!.copyWith(
            status: result.status,
            cancelFee: result.cancelFee,
            cancelReason: result.reason,
            refund: result.refund,
            cancelledAt: DateTime.now(),
          );
        }
        debugPrint(
          '[DeliveryService] ✅ Livraison $deliveryId annulée: '
          'status=${result.status}, cancelFee=${result.cancelFee}, refund=${result.refundAmount}',
        );
        return result;
      }

      throw DeliveryApiException(
        code: 'HTTP_${response.statusCode}',
        message: 'Impossible d\'annuler la livraison.',
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      throw _mapDioError(e, isQuote: false);
    }
  }

  Map<String, dynamic> _decodeMap(dynamic raw) {
    if (raw is String) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return const {};
    }
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return const {};
  }

  /// Extrait proprement le message d'erreur renvoyé par le backend (String ou List NestJS)
  /// et traduit les messages de validation techniques en français clair pour l'utilisateur.
  String? _extractReadableServerMessage(Map<String, dynamic> errMap) {
    final raw = errMap['message'];
    final parts = <String>[];

    if (raw is List) {
      for (final item in raw) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) parts.add(_humanizeBackendMessage(s));
      }
    } else if (raw is String && raw.trim().isNotEmpty) {
      parts.add(_humanizeBackendMessage(raw.trim()));
    }

    if (parts.isEmpty) return null;
    return parts.join('\n');
  }

  String _humanizeBackendMessage(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('handover')) {
      return 'Veuillez choisir un mode de remise valide (Porte-à-porte ou À l\'entrée).';
    }
    if (lower.contains('phone') && (lower.contains('invalid') || lower.contains('must be') || lower.contains('match'))) {
      return 'Numéro de téléphone invalide. Vérifiez le numéro saisi (ex: +221 77 XXX XX XX).';
    }
    if (lower.contains('quoteid') || lower.contains('quote')) {
      if (lower.contains('expired')) {
        return 'Le devis a expiré. Nous recalculons le tarif...';
      }
      if (lower.contains('used')) {
        return 'Ce devis a déjà été utilisé. Veuillez réessayer.';
      }
    }
    if (lower.contains('delay') && lower.contains('must be')) {
      return 'Veuillez sélectionner un créneau de livraison valide.';
    }
    if (lower.contains('paymentmethod') && lower.contains('must be')) {
      return 'Veuillez sélectionner un moyen de paiement valide (Espèces, Wave ou Orange Money).';
    }
    return raw;
  }

  DeliveryApiException _mapDioError(DioException e, {required bool isQuote}) {
    final statusCode = e.response?.statusCode;
    final errMap = _decodeMap(e.response?.data);
    final rawCode = (errMap['code'] ?? errMap['error'] ?? '')
        .toString()
        .toUpperCase()
        .trim();
    final serverMsg = _extractReadableServerMessage(errMap);

    debugPrint(
      '[DeliveryService] ⚠️ Erreur ${isQuote ? 'quote' : 'create'} '
      '[$statusCode] code=$rawCode msg=$serverMsg',
    );

    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return const DeliveryApiException(
        code: 'NO_CONNECTION',
        message: 'Connexion réseau indisponible. Vérifiez votre accès Internet.',
      );
    }

    switch (rawCode) {
      case 'OUT_OF_ZONE':
        return DeliveryApiException(
          code: rawCode,
          message: serverMsg ??
              'Cette zone n\'est pas encore couverte par la livraison Seddo.',
          statusCode: statusCode,
        );
      case 'NO_CATEGORY':
        return DeliveryApiException(
          code: rawCode,
          message: serverMsg ??
              'Aucune catégorie de livraison disponible pour ce trajet.',
          statusCode: statusCode,
        );
      case 'QUOTE_EXPIRED':
        return DeliveryApiException(
          code: rawCode,
          message: serverMsg ??
              'Le devis a expiré. Nous recalculons le tarif...',
          statusCode: statusCode,
        );
      case 'QUOTE_USED':
        return DeliveryApiException(
          code: rawCode,
          message: serverMsg ??
              'Ce devis a déjà été utilisé. Veuillez réessayer.',
          statusCode: statusCode,
        );
      case 'ACTIVE_DELIVERY':
        return DeliveryApiException(
          code: rawCode,
          message: serverMsg ??
              'Vous avez déjà une livraison en cours.',
          statusCode: statusCode,
        );
      case 'INVALID_PHONE':
        return DeliveryApiException(
          code: rawCode,
          message: serverMsg ??
              'Numéro de téléphone invalide. Vérifiez le format du numéro.',
          statusCode: statusCode,
        );
      case 'QUOTE_SERVICE_MISMATCH':
        return DeliveryApiException(
          code: rawCode,
          message: serverMsg ?? 'Devis incompatible avec la livraison.',
          statusCode: statusCode,
        );
      default:
        return DeliveryApiException(
          code: rawCode.isNotEmpty ? rawCode : 'HTTP_${statusCode ?? 0}',
          message: (serverMsg != null && serverMsg.isNotEmpty)
              ? serverMsg
              : (isQuote
                  ? 'Impossible de calculer le devis de livraison.'
                  : 'Impossible de valider la commande de livraison.'),
          statusCode: statusCode,
        );
    }
  }
}

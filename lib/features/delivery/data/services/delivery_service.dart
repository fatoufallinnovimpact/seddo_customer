import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/network/api_client.dart';
import 'package:seddo/core/utils/api_endpoints.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/models/nearby_delivery_drivers_model.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';
import 'package:seddo/features/ride/data/models/ride_share_result_model.dart';
import 'package:seddo/features/ride/presentation/widgets/driver_avatar_widget.dart';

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
  /// Supporte jusqu'à 5 arrêts intermédiaires ordonnés (`stops`) entre `pickup` et `dropoff`.
  Future<DeliveryQuoteModel> requestQuote({
    required LatLng pickup,
    required LatLng dropoff,
    String? pickupAddress,
    String? dropoffAddress,
    String? pickupNote,
    List<DeliveryStopPoint> stops = const [],
  }) async {
    final serializedStops = stops
        .take(5)
        .where((s) => s.location.latitude != 0 || s.location.longitude != 0)
        .map(
          (s) => <String, dynamic>{
            'lat': s.location.latitude,
            'lng': s.location.longitude,
            if (s.address.trim().isNotEmpty) 'address': s.address.trim(),
          },
        )
        .toList();

    final body = <String, dynamic>{
      'pickup': {
        'lat': pickup.latitude,
        'lng': pickup.longitude,
        if (pickupAddress != null && pickupAddress.trim().isNotEmpty)
          'address': pickupAddress.trim(),
      },
      'dropoff': {
        'lat': dropoff.latitude,
        'lng': dropoff.longitude,
        if (dropoffAddress != null && dropoffAddress.trim().isNotEmpty)
          'address': dropoffAddress.trim(),
      },
      if (pickupNote != null && pickupNote.trim().isNotEmpty)
        'pickupNote': pickupNote.trim(),
      if (serializedStops.isNotEmpty) 'stops': serializedStops,
    };

    try {
      debugPrint(
        '[DeliveryService] 🚀 POST ${ApiEndpoints.deliveriesQuote} '
        'body=${jsonEncode(body)}',
      );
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
      debugPrint(
        '[DeliveryService] 🚀 POST ${ApiEndpoints.deliveries} '
        'body=${jsonEncode(body)}',
      );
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
          'category=${order.category}, status=${order.status}, delay=${order.delay}, '
          'searchStartsAt=${order.searchStartsAt?.toIso8601String()}, '
          'paymentStatus=${order.payment.status}, price=${order.price} ${order.currency}, code=${order.code}',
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
            if (order.driver != null) {
              unawaited(
                DriverAvatarHelper.fetchDriverPhoto(
                  photoUrl: order.driver!.photoUrl,
                  rideId: order.id,
                ),
              );
            }
            debugPrint(
              '[DeliveryService] ✅ Livraison en cours restaurée: '
              'id=${order.id}, ref=${order.ref}, status=${order.status}, code=${order.code}, '
              'stops=${order.stops.length}, polylinePts=${order.plannedPolylinePoints.length}',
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
          if (order.driver != null) {
            unawaited(
              DriverAvatarHelper.fetchDriverPhoto(
                photoUrl: order.driver!.photoUrl,
                rideId: order.id,
              ),
            );
          }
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

  /// POST /v1/rides/{id}/share
  /// Génère le lien public de suivi en direct (identique aux courses normales Seddo).
  Future<RideShareResultModel?> shareDelivery(
    String deliveryId, {
    String? contactName,
    String? contactPhone,
  }) async {
    final cleanId = deliveryId.trim();
    if (cleanId.isEmpty) return null;

    final url = ApiEndpoints.rideShare(cleanId);
    final hasContact =
        (contactPhone != null && contactPhone.trim().isNotEmpty) ||
            (contactName != null && contactName.trim().isNotEmpty);
    final payload = hasContact
        ? <String, dynamic>{
            if (contactName != null && contactName.trim().isNotEmpty)
              'contactName': contactName.trim(),
            if (contactPhone != null && contactPhone.trim().isNotEmpty)
              'contactPhone': contactPhone.trim(),
          }
        : const <String, dynamic>{};

    try {
      debugPrint('[DeliveryService] 🚀 POST $url (shareDelivery)');
      final response = await _dio.post(
        url,
        data: payload,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if ((response.statusCode == 200 || response.statusCode == 201) &&
          response.data != null) {
        final data = _decodeMap(response.data);
        final result = RideShareResultModel.fromJson(data);
        debugPrint(
          '[DeliveryService] ✅ POST $url -> token: ${result.token}, url: ${result.url}',
        );
        return result;
      }
    } catch (e) {
      if (hasContact && e is DioException && e.response?.statusCode == 400) {
        return shareDelivery(cleanId);
      }
      debugPrint('[DeliveryService] ⚠️ Erreur POST $url: $e');
    }
    return null;
  }

  /// POST /v1/rides/{id}/rating
  /// Enregistre la note (1 à 5 étoiles) attribuée au coursier de la livraison.
  /// Schéma backend (RateRideDto, identique aux courses VTC) : { "stars": 1..5, "comment": "..." }
  Future<bool> submitRating({
    required String deliveryId,
    required int rating,
    String? comment,
  }) async {
    if (deliveryId.trim().isEmpty || rating < 1 || rating > 5) return false;
    final url = ApiEndpoints.rideRating(deliveryId);
    final body = <String, dynamic>{
      'stars': rating,
      if (comment != null && comment.trim().isNotEmpty)
        'comment': comment.trim(),
    };
    try {
      debugPrint(
        '[DeliveryService] 🚀 POST $url body=$body',
      );
      final response = await _dio.post(
        url,
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      final ok = response.statusCode == 200 || response.statusCode == 201;
      if (ok) {
        debugPrint(
          '[DeliveryService] ✅ Note $rating★ enregistrée en base pour $deliveryId (HTTP ${response.statusCode})',
        );
      } else {
        debugPrint(
          '[DeliveryService] ⚠️ Réponse inattendue POST $url [${response.statusCode}]: ${response.data}',
        );
      }
      return ok;
    } on DioException catch (e) {
      debugPrint(
        '[DeliveryService] ⚠️ Erreur POST $url [${e.response?.statusCode}]: ${e.response?.data ?? e.message}',
      );
      return false;
    } catch (e) {
      debugPrint('[DeliveryService] ⚠️ Erreur POST $url: $e');
      return false;
    }
  }

  /// GET /v1/drivers/nearby/deliveries?lat=...&lng=...
  /// Livreurs disponibles autour du client, ventilés par catégorie (EXPRESS, EXPRESS_CAR).
  Future<NearbyDeliveryDriversResponseModel?> getNearbyDeliveryDrivers({
    required double lat,
    required double lng,
  }) async {
    try {
      final url = ApiEndpoints.driversNearbyDeliveries;
      debugPrint(
        '[DeliveryService] 🚀 GET $url?lat=$lat&lng=$lng',
      );
      final response = await _dio.get(
        url,
        queryParameters: {'lat': lat, 'lng': lng},
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = _decodeMap(response.data);
        final parsed = NearbyDeliveryDriversResponseModel.fromJson(data);
        final expressCount = parsed.categoryFor('moto')?.count ?? 0;
        final carCount = parsed.categoryFor('cargo')?.count ?? 0;
        debugPrint(
          '[DeliveryService] ✅ Livreurs proches reçus (radius=${parsed.radiusM}m): '
          'EXPRESS=$expressCount, EXPRESS_CAR=$carCount',
        );
        return parsed;
      }
    } catch (e) {
      debugPrint(
        '[DeliveryService] ⚠️ Erreur GET /v1/drivers/nearby/deliveries: $e',
      );
    }
    return null;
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

  DeliveryApiException _mapDioError(DioException e, {required bool isQuote}) {
    final statusCode = e.response?.statusCode;
    final errMap = _decodeMap(e.response?.data);
    final rawCode = (errMap['code'] ?? errMap['error'] ?? '')
        .toString()
        .toUpperCase()
        .trim();
    final localizedMsg = ApiErrorLocalizer.localize(
      code: rawCode,
      rawMessage: errMap['message'],
      statusCode: statusCode,
      dioType: e.type,
      fallbackFr: isQuote
          ? 'Impossible de calculer le devis de livraison.'
          : 'Impossible de valider la commande de livraison.',
      fallbackEn: isQuote
          ? 'Unable to calculate the delivery fare.'
          : 'Unable to complete the delivery order.',
      fallbackWo: isQuote
          ? 'Mënunu waññi njug yónnee bi.'
          : 'Mënunu wóoral commande yónnee bi.',
    );

    debugPrint(
      '[DeliveryService] ⚠️ Erreur ${isQuote ? 'quote' : 'create'} '
      '[$statusCode] code=$rawCode msg=$localizedMsg',
    );

    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return DeliveryApiException(
        code: 'NO_CONNECTION',
        message: localizedMsg,
      );
    }

    return DeliveryApiException(
      code: rawCode.isNotEmpty ? rawCode : 'HTTP_${statusCode ?? 0}',
      message: localizedMsg,
      statusCode: statusCode,
    );
  }
}

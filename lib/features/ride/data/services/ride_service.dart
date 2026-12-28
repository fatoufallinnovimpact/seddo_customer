import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:seddo/core/network/api_client.dart';
import 'package:seddo/core/utils/api_endpoints.dart';
import 'package:seddo/core/utils/api_error_localizer.dart';
import 'package:seddo/core/utils/base_url.dart';
import 'package:seddo/features/home/data/models/home_suggestions_model.dart';
import 'package:seddo/features/home/domain/models/place_search_result.dart';
import 'package:seddo/features/ride/data/models/chat_message_model.dart';
import 'package:seddo/features/ride/data/models/driver_model.dart';
import 'package:seddo/features/ride/data/models/nearby_drivers_response_model.dart';
import 'package:seddo/features/ride/data/models/ride_cancel_result_model.dart';
import 'package:seddo/features/ride/data/models/ride_model.dart';
import 'package:seddo/features/ride/data/models/ride_option_model.dart';
import 'package:seddo/features/ride/data/models/ride_quote_model.dart';
import 'package:seddo/features/ride/data/models/ride_share_result_model.dart';
import 'package:seddo/features/ride/data/models/shared_ride_details_model.dart';
import 'package:uuid/uuid.dart';

/// Remote Service handling HTTP communication with the Seddo backend for Rides.
/// Follows Innov & Impact Africa guidelines (data/services/).
/// Uses centralized [BaseUrl.current] without hardcoding URLs.
class RideService {
  final Dio _dio;
  final String _endpoint = '${BaseUrl.current}/v1/rides';

  /// Identifiant de la dernière course créée ou restaurée
  static String? lastCreatedRideId;

  /// Identifiant de la dernière course terminée en attente de notation
  static String? lastCompletedRideId;

  /// Données complètes de la dernière course créée (id, plannedPolyline, status, payment)
  static Map<String, dynamic>? lastCreatedRideData;

  /// Dernière erreur retournée par POST /v1/rides (ex: 422 PAYMENT_DECLINED, INSUFFICIENT_FUNDS)
  static Map<String, dynamic>? lastCreateRideError;

  /// Réinitialise l'état de la course active en mémoire pour éviter toute réutilisation
  /// de données périmées (code de départ, ancien ID, statut antérieur) lors d'une nouvelle commande.
  static void clearActiveRideData() {
    lastCreatedRideId = null;
    lastCreatedRideData = null;
    lastCreateRideError = null;
  }

  /// Réinitialise tous les caches mémoire liés à la session utilisateur (déconnexion / changement de compte).
  static void clearUserSessionCaches() {
    clearActiveRideData();
    lastCompletedRideId = null;
    _rideDetailsCache.clear();
    _fullDetailCachedIds.clear();
    _inFlightDetailFetches.clear();
  }

  String get endpoint => _endpoint;

  RideService({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  /// POST /v1/rides/quote
  /// Request a quote for category pricing and real road polyline from the backend,
  /// including optional intermediate stops (up to 3).
  Future<RideQuoteModel?> getQuote({
    required PlaceSearchResult departure,
    required PlaceSearchResult destination,
    String? pickupNote,
    List<PlaceSearchResult> stops = const [],
  }) async {
    try {
      final pickupAddress = departure.fullAddress.isNotEmpty
          ? departure.fullAddress
          : (departure.mainText.isNotEmpty ? departure.mainText : 'Départ');
      final dropoffAddress = destination.fullAddress.isNotEmpty
          ? destination.fullAddress
          : (destination.mainText.isNotEmpty ? destination.mainText : 'Arrivée');

      final serializedStops = stops
          .take(3)
          .map(
            (s) => {
              'lat': s.latitude,
              'lng': s.longitude,
              'address': s.fullAddress.isNotEmpty
                  ? s.fullAddress
                  : (s.mainText.isNotEmpty ? s.mainText : 'Arrêt'),
            },
          )
          .toList();

      final body = <String, dynamic>{
        'pickup': {
          'lat': departure.latitude,
          'lng': departure.longitude,
          'address': pickupAddress,
        },
        'dropoff': {
          'lat': destination.latitude,
          'lng': destination.longitude,
          'address': dropoffAddress,
        },
        if (pickupNote != null && pickupNote.trim().isNotEmpty)
          'pickupNote': pickupNote.trim(),
        if (serializedStops.isNotEmpty) 'stops': serializedStops,
      };

      debugPrint(
          '[RideQuote] 🚀 POST ${ApiEndpoints.ridesQuote} (stops=${serializedStops.length})');

      final response = await _dio.post(
        ApiEndpoints.ridesQuote,
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;
        final model = RideQuoteModel.fromJson(data);
        debugPrint(
            '[RideQuote] ✅ 200 OK de l\'API : Prix Eco = ${model.ecoOption?.price} FCFA, quoteId = ${model.ecoOption?.quoteId}, distance = ${model.distanceKm} km');
        return model;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideQuote] ⚠️ Erreur API quote [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideQuote] ⚠️ Erreur inattendue: $e');
      }
    }
    return null;
  }

  /// POST /v1/rides
  /// Commander : crée la course depuis un devis et lance le paiement.
  /// paymentMethod doit valoir ORANGE_MONEY, WAVE ou CASH.
  /// Renvoie la course (PAYMENT_PENDING) avec payment.paymentUrl (app) et payment.payToken (Max it).
  Future<Map<String, dynamic>?> createRide({
    required String quoteId,
    String paymentMethod = 'ORANGE_MONEY',
  }) async {
    final normalizedMethod = switch (paymentMethod.toUpperCase()) {
      'WAVE' => 'WAVE',
      'CASH' => 'CASH',
      _ => 'ORANGE_MONEY',
    };
    final body = {
      'quoteId': quoteId,
      'paymentMethod': normalizedMethod,
    };

    try {
      debugPrint('[RideService] 🚀 POST ${ApiEndpoints.rides} avec $body');
      final response = await _dio.post(
        ApiEndpoints.rides,
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      debugPrint(
          '[RideService] ✅ POST /v1/rides code ${response.statusCode}: ${response.data}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        lastCreateRideError = null;
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;
        final rideObj = data['ride'] is Map<String, dynamic>
            ? data['ride'] as Map<String, dynamic>
            : data;
        final paymentObj = data['payment'] as Map<String, dynamic>?;
        final rideId = (rideObj['id'] ??
                rideObj['_id'] ??
                rideObj['rideId'] ??
                data['id'] ??
                data['_id'] ??
                data['rideId'] ??
                paymentObj?['rideId'])
            ?.toString();
        if (rideId != null && rideId.isNotEmpty) {
          lastCreatedRideId = rideId;
        }
        lastCreatedRideData = data;
        return data;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur POST /v1/rides [${e.response?.statusCode}]: ${e.response?.data}');
        try {
          final resData = e.response?.data;
          if (resData is Map) {
            lastCreateRideError = Map<String, dynamic>.from(resData);
          } else if (resData is String && resData.isNotEmpty) {
            final decoded = jsonDecode(resData);
            if (decoded is Map) {
              lastCreateRideError = Map<String, dynamic>.from(decoded);
            }
          }
        } catch (_) {}

        if (e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.error is SocketException) {
          lastCreateRideError = {
            'code': 'NO_CONNECTION',
            'message': ApiErrorLocalizer.localize(
              code: 'NO_CONNECTION',
            ),
          };
        } else if (lastCreateRideError != null) {
          lastCreateRideError = {
            ...lastCreateRideError!,
            if (e.response?.statusCode != null)
              'statusCode': e.response!.statusCode,
          };
        }

        // Détection de conflit : "Vous avez déjà une course en cours"
        // Si l'utilisateur avait une course précédente non payée (PAYMENT_PENDING / PENDING),
        // on l'annule automatiquement sur-le-champ et on relance la création sans attendre.
        final statusCode = e.response?.statusCode;
        final errMsg =
            (lastCreateRideError?['message']?.toString() ?? '').toLowerCase();
        final errCode =
            (lastCreateRideError?['code']?.toString() ?? '').toUpperCase();
        final isConflict = statusCode == 400 ||
            statusCode == 409 ||
            statusCode == 422 ||
            errCode.contains('RIDE') ||
            errCode.contains('ACTIVE') ||
            errCode.contains('CONFLICT') ||
            errMsg.contains('course') ||
            errMsg.contains('cours') ||
            errMsg.contains('active') ||
            errMsg.contains('already');

        if (isConflict) {
          debugPrint(
              '[RideService] 🔍 Détection conflit course existante. Vérification du statut de la course active...');
          try {
            final currentRes = await getCurrentRide();
            final currentRide = currentRes?['ride'] as Map<String, dynamic>?;
            if (currentRide != null) {
              final currentStatus =
                  (currentRide['status'] as String? ?? '').toUpperCase();
              final currentId = currentRide['id']?.toString();
              debugPrint(
                  '[RideService] 🔍 Course actuelle ID: $currentId, Statut: $currentStatus');

              // Si la course n'est pas encore payée (PAYMENT_PENDING / PENDING)
              if (currentStatus == 'PAYMENT_PENDING' ||
                  currentStatus == 'PENDING' ||
                  currentStatus.isEmpty) {
                if (currentId != null && currentId.isNotEmpty) {
                  debugPrint(
                      '[RideService] 🧹 Annulation automatique immédiate de la course non payée $currentId...');
                  await cancelRide(
                    rideId: currentId,
                    reason: 'Remplacement automatique par une nouvelle destination',
                  );

                  // Réessayer la création de la course immédiatement
                  debugPrint(
                      '[RideService] 🔁 Relance de la commande POST /v1/rides pour la nouvelle destination...');
                  final retryResponse = await _dio.post(
                    ApiEndpoints.rides,
                    data: body,
                    options: Options(
                      sendTimeout: const Duration(seconds: 10),
                      receiveTimeout: const Duration(seconds: 10),
                    ),
                  );

                  if (retryResponse.statusCode == 200 ||
                      retryResponse.statusCode == 201) {
                    lastCreateRideError = null;
                    final retryData = retryResponse.data is String
                        ? jsonDecode(retryResponse.data as String)
                            as Map<String, dynamic>
                        : retryResponse.data as Map<String, dynamic>;
                    final retryRideObj = retryData['ride'] is Map<String, dynamic>
                        ? retryData['ride'] as Map<String, dynamic>
                        : retryData;
                    final retryPaymentObj = retryData['payment'] as Map<String, dynamic>?;
                    final newRideId = (retryRideObj['id'] ??
                            retryRideObj['_id'] ??
                            retryRideObj['rideId'] ??
                            retryData['id'] ??
                            retryData['_id'] ??
                            retryData['rideId'] ??
                            retryPaymentObj?['rideId'])
                        ?.toString();
                    if (newRideId != null && newRideId.isNotEmpty) {
                      lastCreatedRideId = newRideId;
                    }
                    lastCreatedRideData = retryData;
                    debugPrint(
                        '[RideService] ✅ Succès création course après annulation auto de l\'ancienne: $newRideId');
                    return retryData;
                  }
                }
              }
            }
          } catch (retryErr) {
            debugPrint(
                '[RideService] ⚠️ Échec de l\'annulation/relance automatique: $retryErr');
          }
        }
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue POST /v1/rides: $e');
        if (e is SocketException || e is TimeoutException) {
          lastCreateRideError = {
            'code': 'NO_CONNECTION',
            'message': ApiErrorLocalizer.localize(
              code: 'NO_CONNECTION',
            ),
          };
        }
      }
    }
    return null;
  }

  /// POST /v1/dev/orange-money/{orderId}/pay
  /// Simule le paiement dans Max it (outcome: SUCCESS, INSUFFICIENT_FUNDS, WRONG_PIN, CANCELLED)
  Future<bool> simulateDevPayment({
    required String orderId,
    String outcome = 'SUCCESS',
    bool notify = true,
  }) async {
    try {
      final url = '${BaseUrl.current}/v1/dev/orange-money/$orderId/pay';
      debugPrint('[RideService] 🚀 Simulation paiement OM: POST $url ($outcome)');
      final response = await _dio.post(
        url,
        data: {
          'outcome': outcome,
          'notify': notify,
        },
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );
      debugPrint('[RideService] ✅ Résultat simulation OM: ${response.statusCode}');
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('[RideService] ⚠️ Échec simulation OM: $e');
      return false;
    }
  }

  /// POST /rides/request
  Future<RideModel> requestRide({
    required PlaceSearchResult departure,
    required PlaceSearchResult destination,
    required RideOptionModel rideOption,
    required String paymentPhone,
    required String transactionRef,
  }) async {
    try {
      final targetUrl = (rideOption.quoteId != null && rideOption.quoteId!.isNotEmpty)
          ? _endpoint
          : '$_endpoint/request';
      final payload = (rideOption.quoteId != null && rideOption.quoteId!.isNotEmpty)
          ? {'quoteId': rideOption.quoteId}
          : {
              'departure': {
                'id': departure.id,
                'name': departure.mainText,
                'lat': departure.latitude,
                'lng': departure.longitude,
              },
              'destination': {
                'id': destination.id,
                'name': destination.mainText,
                'lat': destination.latitude,
                'lng': destination.longitude,
              },
              'ride_type': rideOption.type.name,
              'price': rideOption.price,
              'payment_method': 'orange_money',
              'phone': paymentPhone,
              'transaction_ref': transactionRef,
            };

      final response = await _dio.post(
        targetUrl,
        data: payload,
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = response.data as Map<String, dynamic>;
        return RideModel(
          id: data['id'] as String? ?? const Uuid().v4(),
          departure: departure,
          destination: destination,
          rideOption: rideOption,
          status: RideStatus.searching,
          paymentMethod: 'Orange Money',
          paymentPhone: paymentPhone,
          transactionRef: transactionRef,
          createdAt: DateTime.now(),
        );
      }
    } catch (_) {
      // Offline fallback / mock for immediate interactive experience
    }

    return RideModel(
      id: const Uuid().v4(),
      departure: departure,
      destination: destination,
      rideOption: rideOption,
      status: RideStatus.searching,
      paymentMethod: 'Orange Money',
      paymentPhone: paymentPhone,
      transactionRef: transactionRef,
      createdAt: DateTime.now(),
    );
  }

  /// POST /v1/rides/{id}/cancel
  /// Annulation. Client : gratuite avant acceptation et 2 min après, frais ensuite ;
  /// renvoie les frais et le montant remboursé.
  Future<RideCancelResultModel> cancelRide({
    required String rideId,
    String reason = 'Le chauffeur est trop loin',
    num? originalPrice,
    RideModel? currentRide,
  }) async {
    final cleanReason = reason.trim().isNotEmpty
        ? reason.trim()
        : 'Le chauffeur est trop loin';
    final url = ApiEndpoints.rideCancel(rideId);
    debugPrint('[RideService] 🚀 POST $url avec reason: "$cleanReason"');

    try {
      final response = await _dio.post(
        url,
        data: {'reason': cleanReason},
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      debugPrint(
          '[RideService] ✅ POST $url code ${response.statusCode}: ${response.data}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : (response.data is Map<String, dynamic>
                ? response.data as Map<String, dynamic>
                : <String, dynamic>{});

        final result =
            RideCancelResultModel.fromJson(data, defaultReason: cleanReason);

        // Si le montant remboursé n'est pas spécifié dans la réponse mais qu'on a le prix initial
        final effectiveOriginalPrice =
            originalPrice ?? currentRide?.rideOption.price;
        if (result.refundAmount == 0 &&
            effectiveOriginalPrice != null &&
            effectiveOriginalPrice > 0) {
          final computedRefund =
              (effectiveOriginalPrice - result.fee).clamp(0, effectiveOriginalPrice);
          return RideCancelResultModel(
            isSuccess: true,
            fee: result.fee,
            refundAmount: computedRefund,
            reason: result.reason,
            status: result.status,
            message: result.message,
            raw: data,
          );
        }
        return result;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur POST $url [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue POST $url: $e');
      }
    }

    // Fallback gracieux en cas de mode hors-ligne ou simulation locale
    return RideCancelResultModel.fallback(
      originalPrice:
          originalPrice ?? currentRide?.rideOption.price ?? 0,
      reason: cleanReason,
    );
  }

  /// GET /v1/rides/{id}/messages
  /// Messages du chat de la course (Client ↔ chauffeur).
  Future<List<ChatMessageModel>> getChatMessages({
    required String rideId,
  }) async {
    try {
      final url = ApiEndpoints.rideMessages(rideId);
      debugPrint('[RideService] 🚀 GET $url');
      final response = await _dio.get(url);

      if (response.statusCode == 200 && response.data != null) {
        final dynamic raw = response.data is String
            ? jsonDecode(response.data as String)
            : response.data;
        final List rawList = raw is List
            ? raw
            : (raw is Map && (raw['messages'] is List || raw['data'] is List))
                ? (raw['messages'] ?? raw['data']) as List
                : [];

        final list = rawList
            .whereType<Map<String, dynamic>>()
            .map((item) => ChatMessageModel.fromJson(item))
            .toList();

        debugPrint('[RideService] ✅ GET $url : ${list.length} message(s)');
        return list;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET messages [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET messages: $e');
      }
    }
    return [];
  }

  /// POST /v1/rides/{id}/messages
  /// Chat client ↔ chauffeur (événement temps réel chat.message pour l'autre partie).
  /// Request body: { "body": "Je suis devant la pharmacie" } -> Status 201
  Future<bool> sendChatMessage({
    required String rideId,
    required String message,
  }) async {
    try {
      final clean = message.trim();
      if (clean.isEmpty) return false;

      final url = ApiEndpoints.rideMessages(rideId);
      debugPrint('[RideService] 🚀 POST $url avec body: "$clean"');

      final response = await _dio.post(
        url,
        data: {'body': clean},
      );

      final success = response.statusCode == 200 || response.statusCode == 201;
      debugPrint(
          '[RideService] ${success ? "✅" : "⚠️"} POST $url : code ${response.statusCode}');
      return success;
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur POST messages [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue POST messages: $e');
      }
      return false;
    }
  }

  /// POST /v1/rides/{id}/share
  /// « Partager mon trajet » : lien public de suivi, sans connexion requise.
  /// Response: { "url": "https://...", "token": "..." }
  Future<RideShareResultModel?> shareRide(
    String rideId, {
    String? contactName,
    String? contactPhone,
  }) async {
    final url = ApiEndpoints.rideShare(rideId);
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
      debugPrint('[RideService] 🚀 POST $url (shareRide)');
      final response = await _dio.post(
        url,
        data: payload,
      );

      if ((response.statusCode == 200 || response.statusCode == 201) &&
          response.data != null) {
        final dynamic raw = response.data is String
            ? jsonDecode(response.data as String)
            : response.data;
        if (raw is Map) {
          final result =
              RideShareResultModel.fromJson(Map<String, dynamic>.from(raw));
          debugPrint(
              '[RideService] ✅ POST $url -> token: ${result.token}, url: ${result.url}');
          return result;
        }
      }
    } catch (e) {
      if (hasContact && e is DioException && e.response?.statusCode == 400) {
        // Repli si l'API n'accepte pas les champs optionnels de contact
        return shareRide(rideId);
      }
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur POST share [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue POST share: $e');
      }
    }
    return null;
  }

  /// POST /v1/rides/{id}/sos
  /// Bouton SOS : alerte immédiate au backoffice avec la position GPS.
  Future<bool> sendSosAlert({
    required String rideId,
    required double latitude,
    required double longitude,
  }) async {
    try {
      final url = ApiEndpoints.rideSos(rideId);
      final body = {
        'lat': latitude,
        'lng': longitude,
      };
      debugPrint('[RideService] 🚀 POST $url (sendSosAlert) payload=$body');
      final response = await _dio.post(
        url,
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        debugPrint(
            '[RideService] ✅ POST $url (sendSosAlert) -> Alerte SOS transmise avec succès');
        return true;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur POST SOS [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue POST SOS: $e');
      }
      throw Exception(
        ApiErrorLocalizer.localizeError(
          e,
          fallbackFr: 'Impossible d\'envoyer l\'alerte SOS. Veuillez réessayer.',
          fallbackEn: 'Unable to send the SOS alert. Please try again.',
        ),
      );
    }
    return false;
  }

  /// GET /v1/share/{token}
  /// Page de suivi d’un trajet partagé (vu par un proche sans connexion ni application) :
  /// Statut, chauffeur, véhicule, position.
  Future<SharedRideDetailsModel?> getSharedRideDetails(String token) async {
    try {
      final url = ApiEndpoints.shareView(token);
      debugPrint('[RideService] 🚀 GET $url (getSharedRideDetails)');
      final response = await _dio.get(url);

      if (response.statusCode == 200 && response.data != null) {
        final dynamic raw = response.data is String
            ? jsonDecode(response.data as String)
            : response.data;
        if (raw is Map<String, dynamic>) {
          final result = SharedRideDetailsModel.fromJson(raw);
          debugPrint(
              '[RideService] ✅ GET $url -> ref: ${result.ref}, status: ${result.status}');
          return result;
        }
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET share view [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET share view: $e');
      }
    }
    return null;
  }


  /// Fallback demo driver
  DriverModel getDemoDriver(RideOptionModel rideOption) {
    return DriverModel(
      id: 'driver_modou_fall',
      name: 'Modou Fall',
      phone: '+221 77 458 92 14',
      rating: 4.9,
      totalRides: 1420,
      carModel: rideOption.type == RideType.confort
          ? 'Mercedes-Benz Classe C'
          : 'Toyota Corolla',
      carColor: 'Gris métallisé',
      licensePlate: 'DK-7489-BG',
      rideType: rideOption.type,
      currentLocation: const LatLng(14.6980, -17.4680),
      etaMinutes: 3,
      distanceKm: 0.8,
    );
  }

  /// GET /v1/drivers/nearby?lat={lat}&lng={lng}
  /// Accueil client & recherche : voitures disponibles autour (positions arrondies, anonymes) et temps d'approche.
  Future<NearbyDriversResponseModel?> getNearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    try {
      debugPrint(
          '[RideService] 🚀 GET ${ApiEndpoints.driversNearby}?lat=$lat&lng=$lng');
      final response = await _dio.get(
        ApiEndpoints.driversNearby,
        queryParameters: {
          'lat': lat,
          'lng': lng,
        },
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;
        final model = NearbyDriversResponseModel.fromJson(data);
        debugPrint(
            '[RideService] ✅ Nearby drivers reçus: Eco=${model.ecoCount}, Confort=${model.confortCount}, Total voitures=${model.allCars.length}');
        return model;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET /v1/drivers/nearby [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET nearby: $e');
      }
    }
    return null;
  }

  /// GET /v1/users/me/suggestions
  /// Suggestions de l'accueil : lieux enregistrés et destinations récentes.
  Future<HomeSuggestionsModel?> getSuggestions() async {
    try {
      debugPrint('[RideService] 🚀 GET ${ApiEndpoints.userSuggestions}');
      final response = await _dio.get(
        ApiEndpoints.userSuggestions,
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;
        final model = HomeSuggestionsModel.fromJson(data);
        debugPrint(
            '[RideService] ✅ Suggestions reçues: ${model.places.length} lieux enregistrés, ${model.recent.length} récents');
        return model;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET /v1/users/me/suggestions [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET suggestions: $e');
      }
    }
    return null;
  }

  /// GET /v1/rides/current
  /// Course en cours de l’appelant (client ou chauffeur), ou ride: null : à appeler au démarrage de l’app.
  Future<Map<String, dynamic>?> getCurrentRide() async {
    try {
      debugPrint('[RideService] 🚀 GET ${ApiEndpoints.ridesCurrent}');
      final response = await _dio.get(
        ApiEndpoints.ridesCurrent,
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;
        final rideObj = data['ride'];
        if (rideObj is Map) {
          final rideMap = Map<String, dynamic>.from(rideObj);
          final rideId = rideMap['id']?.toString();
          if (rideId != null && rideId.isNotEmpty) {
            lastCreatedRideId = rideId;
          }
          lastCreatedRideData = data;
        }
        debugPrint('[RideService] ✅ Current ride reçu: ${data['ride'] != null ? 'Course active ID ${data['ride']['id']}' : 'Aucune course en cours (ride: null)'}');
        return data;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET /v1/rides/current [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET /v1/rides/current: $e');
      }
    }
    return null;
  }

  static final Map<String, Map<String, dynamic>> _rideDetailsCache = {};
  static final Set<String> _fullDetailCachedIds = {};
  static final Map<String, Future<Map<String, dynamic>?>> _inFlightDetailFetches = {};

  /// Enregistre les détails d'une course en cache mémoire pour accès instantané sans requête.
  /// Ne laisse jamais un résumé partiel écraser des détails complets déjà chargés.
  static void cacheRideDetails(
    String id,
    Map<String, dynamic> data, {
    bool isFullDetail = false,
  }) {
    if (id.isEmpty) return;
    if (!isFullDetail && _fullDetailCachedIds.contains(id)) return;
    _rideDetailsCache[id] = data;
    if (isFullDetail) {
      _fullDetailCachedIds.add(id);
    }
  }

  /// Indique si les détails complets (GET /v1/rides/{id}) sont déjà prêts en mémoire.
  static bool hasFullCachedRideDetails(String id) {
    return id.isNotEmpty &&
        _fullDetailCachedIds.contains(id) &&
        _rideDetailsCache.containsKey(id);
  }

  /// Récupère les détails synchrones de la course depuis le cache mémoire (0 ms)
  static Map<String, dynamic>? getCachedRideDetails(String id) {
    return _rideDetailsCache[id];
  }

  /// Précharge silencieusement GET /v1/rides/{id} en mémoire (dédupliqué) pour un affichage instantané sans flash.
  Future<Map<String, dynamic>?> prefetchRideDetails(String id) {
    if (id.isEmpty) return Future.value(null);
    if (hasFullCachedRideDetails(id)) {
      return Future.value(_rideDetailsCache[id]);
    }
    final inFlight = _inFlightDetailFetches[id];
    if (inFlight != null) return inFlight;

    final future = _fetchAndCacheRideDetails(id).whenComplete(() {
      _inFlightDetailFetches.remove(id);
    });
    _inFlightDetailFetches[id] = future;
    return future;
  }

  /// GET /v1/rides/{id}
  /// Détail d’une course : vue client (chauffeur, code de départ, paiement, remboursement) ou vue chauffeur (gain net).
  Future<Map<String, dynamic>?> getRideDetails(String id) async {
    // Si les détails complets sont déjà en mémoire, les renvoyer instantanément
    if (hasFullCachedRideDetails(id)) {
      return _rideDetailsCache[id];
    }
    return prefetchRideDetails(id);
  }

  Future<Map<String, dynamic>?> _fetchAndCacheRideDetails(String id) async {
    try {
      final url = ApiEndpoints.rideDetails(id);
      debugPrint('[RideService] 🚀 GET $url');
      final response = await _dio.get(
        url,
        options: Options(
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data is String
            ? jsonDecode(response.data as String) as Map<String, dynamic>
            : response.data as Map<String, dynamic>;
        debugPrint(
            '[RideService] ✅ Détail de la course reçu: id=$id, status=${data['status']}, code=${data['code'] ?? data['startCode'] ?? data['departureCode']}');
        cacheRideDetails(id, data, isFullDetail: true);
        return data;
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET /v1/rides/$id [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET /v1/rides/$id: $e');
      }
    }
    return _rideDetailsCache[id];
  }

  /// POST /v1/rides/{id}/rating
  /// Notation mutuelle (1 à 5 étoiles) après une course terminée.
  /// Request body: { "stars": 5, "comment": "...", "compliments": [ "PUNCTUAL", "CLEAN_CAR" ] }
  Future<bool> submitRating({
    required String rideId,
    int? stars,
    String? comment,
    List<String> compliments = const [],
    int? rating, // Alias pour compatibilité
    List<String>? tags, // Alias pour compatibilité
  }) async {
    try {
      final effectiveStars = (stars != null && stars > 0)
          ? stars
          : ((rating != null && rating > 0) ? rating : 5);
      final rawCompliments =
          compliments.isNotEmpty ? compliments : (tags ?? const []);

      // Enum strict attendu par le Swagger backend RateRideDto :
      // ["SAFE_DRIVING", "PUNCTUAL", "CLEAN_CAR", "FRIENDLY", "POLITE_CLIENT"]
      const allowedCompliments = {
        'SAFE_DRIVING',
        'PUNCTUAL',
        'CLEAN_CAR',
        'FRIENDLY',
        'POLITE_CLIENT',
      };

      final cleanCompliments = rawCompliments
          .map((c) => c.toUpperCase() == 'POLITE' ? 'FRIENDLY' : c.toUpperCase())
          .where((c) => allowedCompliments.contains(c))
          .toList();

      final url = ApiEndpoints.rideRating(rideId);
      final body = <String, dynamic>{
        'stars': effectiveStars,
        if (comment != null && comment.trim().isNotEmpty)
          'comment': comment.trim(),
        if (cleanCompliments.isNotEmpty)
          'compliments': cleanCompliments,
      };

      debugPrint('[RideService] 🚀 POST $url avec body: $body');
      final response = await _dio.post(url, data: body);
      final success = response.statusCode == 200 || response.statusCode == 201;
      debugPrint(
          '[RideService] ${success ? "✅" : "⚠️"} POST $url -> code ${response.statusCode}');
      return success;
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur POST /v1/rides/$rideId/rating [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue POST rating: $e');
      }
      return false;
    }
  }

  /// GET /v1/rides/{id}/receipt
  /// Lien de téléchargement du reçu PDF (url valable 15 min, à ouvrir dans le navigateur ou l’app).
  Future<Map<String, dynamic>?> getReceiptLink(String rideId) async {
    try {
      final url = ApiEndpoints.rideReceiptLink(rideId);
      debugPrint('[RideService] 🚀 GET $url');
      final response = await _dio.get(url);

      if (response.statusCode == 200 && response.data != null) {
        final dynamic raw = response.data is String
            ? jsonDecode(response.data as String)
            : response.data;
        if (raw is Map<String, dynamic>) {
          debugPrint(
              '[RideService] ✅ GET $url -> url: ${raw['url']}, token: ${raw['token']}');
          return raw;
        }
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET receipt link [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET receipt link: $e');
      }
    }
    return null;
  }

  /// GET /v1/rides/{id}/{party}/photo (ex: GET /v1/rides/{id}/driver/photo)
  /// Récupère la photo de profil du chauffeur (ou du client) pour la course
  Future<Uint8List?> getPartyPhoto({
    required String rideId,
    String party = 'driver',
    String? explicitUrl,
  }) async {
    try {
      final cleanUrl = explicitUrl?.trim();
      final cleanRideId = rideId.trim();

      if ((cleanUrl == null || cleanUrl.isEmpty) && cleanRideId.isEmpty) {
        return null;
      }

      final url = (cleanUrl != null && cleanUrl.isNotEmpty)
          ? (cleanUrl.startsWith('http')
              ? cleanUrl
              : (cleanUrl.startsWith('/')
                  ? '${BaseUrl.current}$cleanUrl'
                  : '${BaseUrl.current}/$cleanUrl'))
          : ApiEndpoints.ridePartyPhoto(cleanRideId, party);

      debugPrint('[RideService] 🚀 GET $url (party photo)');
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 && response.data != null && response.data!.isNotEmpty) {
        debugPrint('[RideService] ✅ Photo reçue ($party): ${response.data!.length} octets');
        return Uint8List.fromList(response.data!);
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ℹ️ Photo non disponible ($party) [${e.response?.statusCode}]');
      } else {
        debugPrint('[RideService] ℹ️ Erreur chargement photo ($party): $e');
      }
    }
    return null;
  }

  /// GET /v1/rides/{id}/receipt.pdf
  /// Reçu PDF de la course (client ou chauffeur de la course) : fichier à télécharger.
  Future<Uint8List?> downloadReceiptPdf(String rideId) async {
    try {
      final url = ApiEndpoints.rideReceiptPdf(rideId);
      debugPrint('[RideService] 🚀 GET $url (PDF bytes)');
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        debugPrint(
            '[RideService] ✅ PDF reçu téléchargé: ${response.data!.length} octets');
        return Uint8List.fromList(response.data!);
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET receipt.pdf [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET receipt.pdf: $e');
      }
    }
    return null;
  }

  /// GET /v1/receipts/{token}
  /// Télécharge le reçu PDF depuis le lien signé renvoyé par GET /v1/rides/{id}/receipt (sans connexion).
  Future<Uint8List?> downloadReceiptByToken(String token) async {
    try {
      final url = ApiEndpoints.receiptDownload(token);
      debugPrint('[RideService] 🚀 GET $url (PDF token bytes)');
      final response = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        debugPrint(
            '[RideService] ✅ PDF token téléchargé: ${response.data!.length} octets');
        return Uint8List.fromList(response.data!);
      }
    } catch (e) {
      if (e is DioException) {
        debugPrint(
            '[RideService] ⚠️ Erreur GET /v1/receipts/$token [${e.response?.statusCode}]: ${e.response?.data}');
      } else {
        debugPrint('[RideService] ⚠️ Erreur inattendue GET receipts token: $e');
      }
    }
    return null;
  }
}



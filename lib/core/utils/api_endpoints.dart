import 'package:seddo/core/utils/base_url.dart';

/// Centralized API endpoints for the Seddo application.
/// Follows Innov & Impact Africa coding guidelines (core/utils/).
abstract class ApiEndpoints {
  static String get baseUrl => BaseUrl.current;

  // Authentication endpoints
  static String get otpRequest => '$baseUrl/v1/auth/otp/request';
  static String get otpVerify => '$baseUrl/v1/auth/otp/verify';
  static String get terms => '$baseUrl/v1/auth/terms';
  static String get register => '$baseUrl/v1/auth/register';
  static String get refresh => '$baseUrl/v1/auth/refresh';
  static String get logout => '$baseUrl/v1/auth/logout';

  // User profile & photo endpoints (GET /v1/users/me, PUT /v1/users/me/photo, GET /v1/users/me/photo)
  static String get userMe => '$baseUrl/v1/users/me';
  static String get userPhoto => '$baseUrl/v1/users/me/photo';

  // Device push tokens endpoints
  static String get devices => '$baseUrl/v1/users/me/devices';
  static String deviceToken(String token) =>
      '$baseUrl/v1/users/me/devices/${Uri.encodeComponent(token)}';

  // Transit v2 endpoints (bus itineraries)
  static String get transitBaseUrl => BaseUrl.transitApi;
  static String get transitFindBus => '$transitBaseUrl/api/v2/transit/find-bus';
  static const String transitApiKey = String.fromEnvironment(
    'TRANSIT_API_KEY',
    defaultValue:
        '780ea84cda675bacb67e16388fd5ab7a404b3e3f4469c5930e2b5dc117d63bec',
  );

  // Rides endpoints (POST /v1/rides/quote, /v1/rides, GET /v1/rides/current)
  static String get ridesQuote => '$baseUrl/v1/rides/quote';
  static String get rides => '$baseUrl/v1/rides';
  static String ridesHistory({int limit = 20}) => '$rides?limit=$limit';
  static String get ridesCurrent => '$baseUrl/v1/rides/current';
  static String rideDetails(String id) => '$baseUrl/v1/rides/$id';
  static String rideCancel(String id) => '$baseUrl/v1/rides/$id/cancel';
  static String rideMessages(String id) => '$baseUrl/v1/rides/$id/messages';
  static String rideRating(String id) => '$baseUrl/v1/rides/$id/rating';
  static String ridePartyPhoto(String rideId, String party) =>
      '$baseUrl/v1/rides/$rideId/$party/photo';
  static String rideDriverPhoto(String rideId) =>
      ridePartyPhoto(rideId, 'driver');
  static String rideReceiptLink(String id) => '$baseUrl/v1/rides/$id/receipt';
  static String rideReceiptPdf(String id) => '$baseUrl/v1/rides/$id/receipt.pdf';
  static String receiptDownload(String token) => '$baseUrl/v1/receipts/$token';
  static String rideShare(String id) => '$baseUrl/v1/rides/$id/share';
  static String shareView(String token) => '$baseUrl/v1/share/$token';
  static String rideSos(String id) => '$baseUrl/v1/rides/$id/sos';
  static String rideLiveActivityToken(String id) => '$baseUrl/v1/rides/$id/live-activity-token';

  // Drivers nearby endpoints (GET /v1/drivers/nearby, GET /v1/drivers/nearby/deliveries)
  static String get driversNearby => '$baseUrl/v1/drivers/nearby';
  static String get driversNearbyDeliveries =>
      '$baseUrl/v1/drivers/nearby/deliveries';

  // User saved places endpoints (GET /v1/users/me/places, POST /v1/users/me/places, DELETE /v1/users/me/places/{id})
  static String get userPlaces => '$baseUrl/v1/users/me/places';
  static String userPlaceById(String id) => '$baseUrl/v1/users/me/places/$id';

  // User home suggestions endpoint (GET /v1/users/me/suggestions)
  static String get userSuggestions => '$baseUrl/v1/users/me/suggestions';

  // User refunds endpoint (GET /v1/users/me/refunds)
  static String get userRefunds => '$baseUrl/v1/users/me/refunds';

  // User emergency contacts endpoints (GET /v1/users/me/emergency-contacts, PUT /v1/users/me/emergency-contacts)
  static String get emergencyContacts => '$baseUrl/v1/users/me/emergency-contacts';

  // Support & Tickets endpoints (POST /v1/support/tickets, GET /v1/support/tickets, GET /v1/support/tickets/{id}, POST/GET /v1/support/tickets/{id}/messages)
  static String get supportTickets => '$baseUrl/v1/support/tickets';
  static String supportTicketDetails(String id) => '$baseUrl/v1/support/tickets/$id';
  static String supportTicketMessages(String id) => '$baseUrl/v1/support/tickets/$id/messages';

  // App parameters (Google Maps keys for Android, iOS, Web - cache 5 min)
  static String get appParams => '$baseUrl/v1/app/params';

  // Payment methods endpoints (GET /v1/payment-methods, PUT /v1/payment-methods/selected)
  static String get paymentMethods => '$baseUrl/v1/payment-methods';
  static String get selectPaymentMethod => '$baseUrl/v1/payment-methods/selected';

  // Delivery endpoints (POST /v1/deliveries/quote, POST /v1/deliveries, GET /v1/deliveries/current, GET /v1/deliveries/{id}, POST /v1/deliveries/{id}/cancel)
  static String get deliveriesQuote => '$baseUrl/v1/deliveries/quote';
  static String get deliveries => '$baseUrl/v1/deliveries';
  static String get deliveriesCurrent => '$baseUrl/v1/deliveries/current';
  static String deliveryDetails(String id) => '$baseUrl/v1/deliveries/$id';
  static String deliveryCancel(String id) => '$baseUrl/v1/deliveries/$id/cancel';
}

import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

/// Événement structuré émis lors du retour d'un paiement (Wave, Orange Money, etc.)
/// via Android App Links, iOS Universal Links (`https://seddo-api.innov.sn/v1/payments/...`
/// ou `/payment/...`) ou schémas personnalisés (`seddo://`, `sn.innov.seddo://`).
class PaymentDeepLinkEvent {
  final Uri uri;
  final String? rideId;
  final String? status;
  final String? reference;
  final String? paymentMethod;
  final DateTime receivedAt;

  const PaymentDeepLinkEvent({
    required this.uri,
    this.rideId,
    this.status,
    this.reference,
    this.paymentMethod,
    required this.receivedAt,
  });

  bool get isCancelledOrFailed {
    final s = (status ?? '').toLowerCase().trim();
    final path = uri.path.toLowerCase();
    return s == 'failed' ||
        s == 'cancelled' ||
        s == 'canceled' ||
        s == 'error' ||
        path.contains('cancel') ||
        path.contains('fail') ||
        path.contains('error');
  }

  bool get isSuccess {
    final s = (status ?? '').toLowerCase().trim();
    final path = uri.path.toLowerCase();
    return s == 'success' ||
        s == 'paid' ||
        s == 'completed' ||
        s == 'succeeded' ||
        path.contains('success') ||
        path.contains('return') ||
        path.contains('callback');
  }
}

/// Service centralisé de gestion des Deep Links (Android App Links, iOS Universal Links
/// et schémas personnalisés `seddo://` & `sn.innov.seddo://`).
class DeepLinkService {
  DeepLinkService._internal();
  static final DeepLinkService _instance = DeepLinkService._internal();
  factory DeepLinkService() => _instance;

  static const Set<String> supportedHosts = {
    'seddo-api.innov.sn',
  };

  static const Set<String> supportedCustomSchemes = {
    'seddo',
    'sn.innov.seddo',
  };

  static const List<String> paymentPathPrefixes = [
    '/v1/payments',
    '/payment',
  ];

  AppLinks? _appLinks;
  StreamSubscription<Uri>? _uriSub;
  bool _initialized = false;

  final StreamController<Uri> _allLinksController =
      StreamController<Uri>.broadcast();
  final StreamController<PaymentDeepLinkEvent> _paymentReturnController =
      StreamController<PaymentDeepLinkEvent>.broadcast();

  PaymentDeepLinkEvent? _lastPaymentEvent;

  Stream<Uri> get uriStream => _allLinksController.stream;
  Stream<PaymentDeepLinkEvent> get paymentReturnStream =>
      _paymentReturnController.stream;
  PaymentDeepLinkEvent? get lastPaymentEvent => _lastPaymentEvent;

  /// Initialise l'écoute des liens profonds (démarrage à froid `getInitialLink` + flux temps réel).
  Future<void> init({AppLinks? appLinks}) async {
    if (_initialized) return;
    _initialized = true;

    try {
      _appLinks = appLinks ?? AppLinks();

      final initialUri = await _appLinks!.getInitialLink();
      if (initialUri != null) {
        handleIncomingUri(initialUri);
      }

      _uriSub = _appLinks!.uriLinkStream.listen(
        handleIncomingUri,
        onError: (Object err) {
          debugPrint('[DeepLinkService] ⚠️ Erreur flux AppLinks: $err');
        },
      );
      debugPrint('[DeepLinkService] ✅ Initialisé (App Links / Universal Links)');
    } catch (e) {
      debugPrint('[DeepLinkService] ⚠️ Initialisation ignorée: $e');
    }
  }

  /// Indique si une URI correspond à un retour de paiement Seddo (Wave / Orange Money).
  static bool isPaymentReturnUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();
    final raw = uri.toString().toLowerCase();

    if (supportedCustomSchemes.contains(scheme)) {
      return host.contains('payment') ||
          host.contains('return') ||
          host.contains('wave') ||
          host.contains('om') ||
          path.contains('payment') ||
          path.contains('return') ||
          path.contains('wave') ||
          path.contains('callback') ||
          raw.contains('seddo');
    }

    if (scheme == 'https' && supportedHosts.contains(host)) {
      for (final prefix in paymentPathPrefixes) {
        if (path == prefix || path.startsWith('$prefix/')) {
          return true;
        }
      }
    }

    return false;
  }

  /// Extrait un [PaymentDeepLinkEvent] depuis une URI de retour de paiement.
  static PaymentDeepLinkEvent? parsePaymentReturnUri(Uri uri) {
    if (!isPaymentReturnUri(uri)) return null;

    final qp = uri.queryParameters;
    final rideId = qp['rideId'] ??
        qp['ride_id'] ??
        qp['orderId'] ??
        qp['order_id'] ??
        qp['deliveryId'] ??
        qp['delivery_id'] ??
        qp['id'];
    final status = qp['status'] ?? qp['state'] ?? qp['result'];
    final reference = qp['ref'] ??
        qp['reference'] ??
        qp['payToken'] ??
        qp['token'] ??
        qp['transaction_id'];
    final method = qp['method'] ?? qp['provider'] ?? qp['paymentMethod'];

    return PaymentDeepLinkEvent(
      uri: uri,
      rideId: (rideId != null && rideId.trim().isNotEmpty) ? rideId.trim() : null,
      status: (status != null && status.trim().isNotEmpty) ? status.trim() : null,
      reference: (reference != null && reference.trim().isNotEmpty)
          ? reference.trim()
          : null,
      paymentMethod:
          (method != null && method.trim().isNotEmpty) ? method.trim() : null,
      receivedAt: DateTime.now(),
    );
  }

  /// Traite une URI entrante (utilisé en prod par AppLinks et testable unitairement).
  void handleIncomingUri(Uri uri) {
    debugPrint('[DeepLinkService] 🔗 Lien reçu: $uri');
    if (!_allLinksController.isClosed) {
      _allLinksController.add(uri);
    }

    final paymentEvent = parsePaymentReturnUri(uri);
    if (paymentEvent != null) {
      _lastPaymentEvent = paymentEvent;
      debugPrint(
        '[DeepLinkService] 💳 Retour paiement détecté: '
        'rideId=${paymentEvent.rideId}, status=${paymentEvent.status}, uri=$uri',
      );
      if (!_paymentReturnController.isClosed) {
        _paymentReturnController.add(paymentEvent);
      }
    }
  }

  /// Consomme le dernier événement paiement récent (< 60s) pour le démarrage à froid.
  PaymentDeepLinkEvent? consumeRecentPaymentEvent({
    Duration maxAge = const Duration(seconds: 60),
  }) {
    final ev = _lastPaymentEvent;
    if (ev == null) return null;
    if (DateTime.now().difference(ev.receivedAt) > maxAge) {
      _lastPaymentEvent = null;
      return null;
    }
    _lastPaymentEvent = null;
    return ev;
  }

  @visibleForTesting
  void resetForTest() {
    _uriSub?.cancel();
    _uriSub = null;
    _appLinks = null;
    _initialized = false;
    _lastPaymentEvent = null;
  }
}

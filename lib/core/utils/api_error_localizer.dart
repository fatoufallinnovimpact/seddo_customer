import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

/// Traduit et reformule les messages d'erreur techniques ou en anglais renvoyés
/// par le backend NestJS en messages clairs et compréhensibles selon la langue
/// active de l'utilisateur (`fr`, `en`, `wo`).
class ApiErrorLocalizer {
  static String? _explicitLanguageCode;

  /// Met à jour la langue courante de l'application (appelé depuis SeddoApp / LanguageModal).
  static void setLanguage(String? languageCode) {
    final clean = languageCode?.trim().toLowerCase();
    if (clean == null || clean.isEmpty) return;
    _explicitLanguageCode = clean.split(RegExp(r'[-_]')).first;
  }

  /// Réinitialise la langue explicite (utile en tests unitaires).
  static void resetLanguage() {
    _explicitLanguageCode = null;
  }

  /// Message localisé affiché lorsqu'un compte non-client (ex: chauffeur) tente
  /// de se connecter sur l'application client (`app: "client"`).
  static String clientOnlyAppMessage({String? languageCode}) {
    final lang = _normalizeLang(languageCode ?? activeLanguage);
    return _localizeByCode('CLIENT_ONLY_APP', lang: lang)!;
  }

  /// Langue active normalisée (`fr`, `en`, ou `wo`). Par défaut : `fr` (langue par défaut de Seddo).
  static String get activeLanguage {
    if (_explicitLanguageCode != null && _explicitLanguageCode!.isNotEmpty) {
      return _normalizeLang(_explicitLanguageCode!);
    }
    final intlLocale = Intl.defaultLocale;
    if (intlLocale != null && intlLocale.trim().isNotEmpty) {
      return _normalizeLang(intlLocale);
    }
    return 'fr';
  }

  static String _normalizeLang(String raw) {
    final code = raw.trim().toLowerCase().split(RegExp(r'[-_]')).first;
    if (code == 'en' || code == 'wo' || code == 'fr') return code;
    return 'fr';
  }

  static String _pick({
    required String lang,
    required String fr,
    required String en,
    String? wo,
  }) {
    switch (lang) {
      case 'en':
        return en;
      case 'wo':
        return wo ?? fr;
      case 'fr':
      default:
        return fr;
    }
  }

  /// Traduit une erreur backend (`code`, `rawMessage`, `statusCode`, ou `DioExceptionType`)
  /// en message compréhensible dans la langue de l'utilisateur.
  static String localize({
    String? code,
    dynamic rawMessage,
    int? statusCode,
    DioExceptionType? dioType,
    String? fallbackFr,
    String? fallbackEn,
    String? fallbackWo,
    String? languageCode,
  }) {
    final lang = _normalizeLang(languageCode ?? activeLanguage);

    // 1. Erreurs réseau / timeout
    if (dioType == DioExceptionType.connectionError ||
        dioType == DioExceptionType.connectionTimeout ||
        dioType == DioExceptionType.sendTimeout ||
        dioType == DioExceptionType.receiveTimeout ||
        code?.toUpperCase() == 'NO_CONNECTION') {
      return _pick(
        lang: lang,
        fr: 'Aucune connexion Internet. Veuillez vérifier votre réseau et réessayer.',
        en: 'No internet connection. Please check your network and try again.',
        wo: 'Amul connexion Internet. Xoolal sa réseau te jéemaat.',
      );
    }

    // 2. Extraire la liste des messages bruts (String ou List NestJS)
    final rawMessages = <String>[];
    if (rawMessage is List) {
      for (final item in rawMessage) {
        final s = item?.toString().trim() ?? '';
        if (s.isNotEmpty) rawMessages.add(s);
      }
    } else if (rawMessage is String && rawMessage.trim().isNotEmpty) {
      rawMessages.add(rawMessage.trim());
    }

    final normCode = (code ?? '').toUpperCase().trim();

    // 3. Si le backend renvoie déjà un message clair en français et que l'utilisateur
    // est en français (et que ce n'est pas un message technique anglais), on le conserve.
    if (lang == 'fr' && rawMessages.isNotEmpty) {
      final translatedList = rawMessages
          .map((m) => _translateRawMessage(m, lang: lang))
          .toList();
      final anyTranslated = List.generate(
        rawMessages.length,
        (i) => translatedList[i] != rawMessages[i],
      ).any((changed) => changed);
      if (anyTranslated) {
        return translatedList.toSet().join('\n');
      }
      final joined = rawMessages.join('\n');
      if (!_looksTechnicalOrEnglish(joined)) {
        return joined;
      }
    }

    // 4. Si l'un des messages bruts correspond à une règle métier / validation connue
    if (rawMessages.isNotEmpty) {
      final translated = <String>[];
      var matchedRule = false;
      for (final m in rawMessages) {
        final mapped = _translateRawMessage(m, lang: lang);
        if (mapped != m) matchedRule = true;
        if (mapped.isNotEmpty && !translated.contains(mapped)) {
          translated.add(mapped);
        }
      }
      if (matchedRule && translated.isNotEmpty) {
        return translated.join('\n');
      }
    }

    // 5. Traduction par code d'erreur métier backend
    final byCode = _localizeByCode(normCode, lang: lang);
    if (byCode != null) return byCode;

    // 6. Traduction par statut HTTP
    final byStatus = _localizeByStatus(statusCode, lang: lang);
    if (byStatus != null) return byStatus;

    // 7. Si le message brut est déjà compréhensible dans la langue active (ex: EN en mode EN)
    if (rawMessages.isNotEmpty) {
      final joined = rawMessages.join('\n');
      if (lang == 'en' && !_isLowLevelValidationJargon(joined)) {
        return joined;
      }
      if (lang != 'en' && !_looksTechnicalOrEnglish(joined)) {
        return joined;
      }
    }

    // 8. Repli propre dans la langue active
    return _pick(
      lang: lang,
      fr: fallbackFr ?? 'Une erreur est survenue. Veuillez réessayer.',
      en: fallbackEn ?? 'An error occurred. Please try again.',
      wo: fallbackWo ??
          fallbackFr ??
          'Am na njumte. Jéemaatal ci kanam tuuti.',
    );
  }

  /// Traduit un message d'erreur brut (String) directement dans la langue active.
  static String localizeMessage(
    String raw, {
    String? fallbackFr,
    String? fallbackEn,
    String? fallbackWo,
    String? languageCode,
  }) {
    final clean = _stripExceptionPrefix(raw);
    if (clean.isEmpty) {
      return localize(
        fallbackFr: fallbackFr,
        fallbackEn: fallbackEn,
        fallbackWo: fallbackWo,
        languageCode: languageCode,
      );
    }
    return localize(
      rawMessage: clean,
      fallbackFr: fallbackFr,
      fallbackEn: fallbackEn,
      fallbackWo: fallbackWo,
      languageCode: languageCode,
    );
  }

  /// Traduit n'importe quel objet d'erreur (`DioException`, `SocketException`,
  /// `TimeoutException`, `Map`, `Exception`, `String`) dans la langue active.
  static String localizeError(
    Object error, {
    String? fallbackFr,
    String? fallbackEn,
    String? fallbackWo,
    String? languageCode,
  }) {
    if (error is DioException) {
      final statusCode = error.response?.statusCode;
      final isNetworkErr = error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.error is SocketException ||
          error.error is TimeoutException;

      if (isNetworkErr && error.response == null) {
        return localize(
          dioType: DioExceptionType.connectionError,
          fallbackFr: fallbackFr,
          fallbackEn: fallbackEn,
          fallbackWo: fallbackWo,
          languageCode: languageCode,
        );
      }

      String? code;
      dynamic rawMessage;
      final rawData = error.response?.data;

      Map<String, dynamic>? map;
      if (rawData is Map) {
        map = Map<String, dynamic>.from(rawData);
      } else if (rawData is String && rawData.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawData);
          if (decoded is Map) {
            map = Map<String, dynamic>.from(decoded);
          } else {
            rawMessage = rawData.trim();
          }
        } catch (_) {
          rawMessage = rawData.trim();
        }
      }

      if (map != null) {
        code = (map['code'] ?? map['reason'] ?? map['error'])?.toString();
        rawMessage = map['message'] ?? map['error'] ?? rawMessage;
      }

      return localize(
        code: code,
        rawMessage: rawMessage,
        statusCode: statusCode,
        dioType: error.type,
        fallbackFr: fallbackFr,
        fallbackEn: fallbackEn,
        fallbackWo: fallbackWo,
        languageCode: languageCode,
      );
    }

    if (error is SocketException || error is TimeoutException) {
      return localize(
        dioType: DioExceptionType.connectionError,
        fallbackFr: fallbackFr,
        fallbackEn: fallbackEn,
        fallbackWo: fallbackWo,
        languageCode: languageCode,
      );
    }

    if (error is Map) {
      return localizeMap(
        Map<String, dynamic>.from(error),
        fallbackFr: fallbackFr,
        fallbackEn: fallbackEn,
        fallbackWo: fallbackWo,
        languageCode: languageCode,
      );
    }

    return localizeMessage(
      error.toString(),
      fallbackFr: fallbackFr,
      fallbackEn: fallbackEn,
      fallbackWo: fallbackWo,
      languageCode: languageCode,
    );
  }

  /// Traduit une map d'erreur backend (ex: `RideService.lastCreateRideError`).
  static String localizeMap(
    Map<String, dynamic>? errorMap, {
    int? statusCode,
    String? fallbackFr,
    String? fallbackEn,
    String? fallbackWo,
    String? languageCode,
  }) {
    if (errorMap == null || errorMap.isEmpty) {
      return localize(
        statusCode: statusCode,
        fallbackFr: fallbackFr,
        fallbackEn: fallbackEn,
        fallbackWo: fallbackWo,
        languageCode: languageCode,
      );
    }
    final reason = errorMap['reason']?.toString().trim();
    final rawCode = errorMap['code']?.toString().trim();
    final effectiveCode = (reason != null && reason.isNotEmpty)
        ? reason
        : (rawCode != null && rawCode.isNotEmpty
            ? rawCode
            : errorMap['error']?.toString().trim());
    final rawStatus = errorMap['statusCode'];
    final parsedStatus = statusCode ??
        (rawStatus is int ? rawStatus : int.tryParse(rawStatus?.toString() ?? ''));

    return localize(
      code: effectiveCode,
      rawMessage: errorMap['message'] ?? errorMap['error'],
      statusCode: parsedStatus,
      fallbackFr: fallbackFr,
      fallbackEn: fallbackEn,
      fallbackWo: fallbackWo,
      languageCode: languageCode,
    );
  }

  static String _stripExceptionPrefix(String raw) {
    var clean = raw.trim();
    clean = clean.replaceFirst(RegExp(r'^(Exception|FormatException|StateError|ArgumentError):\s*'), '');
    return clean.trim();
  }

  static String? _localizeByCode(String code, {required String lang}) {
    switch (code) {
      case 'OUT_OF_ZONE':
        return _pick(
          lang: lang,
          fr: 'Cette zone n\'est pas encore couverte par Seddo.',
          en: 'This area is not yet covered by Seddo.',
          wo: 'Seddo aggu ci gox bii ba léegi.',
        );
      case 'NO_CATEGORY':
        return _pick(
          lang: lang,
          fr: 'Aucun véhicule disponible pour ce trajet pour le moment.',
          en: 'No vehicle category is available for this route right now.',
          wo: 'Amul woto mbaa moto bu jàppandi ci yoon wii léegi.',
        );
      case 'QUOTE_EXPIRED':
        return _pick(
          lang: lang,
          fr: 'Le devis a expiré. Nous recalculons le tarif...',
          en: 'The quote has expired. Recalculating the fare...',
          wo: 'Devis bi jeex na. Ñu ngi waññaat njug bi...',
        );
      case 'QUOTE_USED':
        return _pick(
          lang: lang,
          fr: 'Ce devis a déjà été utilisé. Veuillez réessayer.',
          en: 'This quote has already been used. Please try again.',
          wo: 'Devis bii jëfandikoon nañu ko ba pare. Jéemaatal.',
        );
      case 'QUOTE_SERVICE_MISMATCH':
        return _pick(
          lang: lang,
          fr: 'Ce devis ne correspond pas au service sélectionné. Veuillez réessayer.',
          en: 'This quote does not match the selected service. Please try again.',
          wo: 'Devis bii méngoo wul ak service bi nga tànn. Jéemaatal.',
        );
      case 'ACTIVE_DELIVERY':
        return _pick(
          lang: lang,
          fr: 'Vous avez déjà une livraison en cours.',
          en: 'You already have an active delivery in progress.',
          wo: 'Am nga yónnee bu nekk ci yoon ba léegi.',
        );
      case 'ACTIVE_RIDE':
        return _pick(
          lang: lang,
          fr: 'Vous avez déjà une course en cours.',
          en: 'You already have an active ride in progress.',
          wo: 'Am nga yoon bu nekk ci dox ba léegi.',
        );
      case 'INVALID_PHONE':
        return _pick(
          lang: lang,
          fr: 'Numéro de téléphone invalide. Vérifiez le numéro avec son indicatif (ex: +221 77 XXX XX XX).',
          en: 'Invalid phone number. Please check the number with its country code (e.g. +221 77 XXX XX XX).',
          wo: 'Nimero telefon bi baaxul. Xoolal ko ak indicatif bi (ex: +221 77 XXX XX XX).',
        );
      case 'NO_DRIVER':
      case 'NO_COURIER':
        return _pick(
          lang: lang,
          fr: 'Aucun coursier disponible à proximité pour le moment.',
          en: 'No courier is available nearby right now.',
          wo: 'Amul benn coursier bu jàppandi ci sa wet léegi.',
        );
      case 'UNAUTHORIZED':
        return _pick(
          lang: lang,
          fr: 'Votre session a expiré. Veuillez vous reconnecter.',
          en: 'Your session has expired. Please sign in again.',
          wo: 'Sa session jeex na. Duggaatal ci sa compte.',
        );
      case 'FORBIDDEN':
        return _pick(
          lang: lang,
          fr: 'Action non autorisée sur cette commande.',
          en: 'You are not allowed to perform this action.',
          wo: 'Amoo sañ-sañ def lii ci commande bii.',
        );
      case 'NOT_FOUND':
        return _pick(
          lang: lang,
          fr: 'Commande introuvable ou déjà clôturée.',
          en: 'Order not found or already closed.',
          wo: 'Gisunu commande bii mbaa jeex na ba pare.',
        );
      case 'TOO_MANY_REQUESTS':
        return _pick(
          lang: lang,
          fr: 'Trop de tentatives. Veuillez patienter quelques instants.',
          en: 'Too many attempts. Please wait a moment and try again.',
          wo: 'Jéem nga lu bari. Xaaral tuuti te jéemaat.',
        );
      case 'INVALID_OTP':
      case 'OTP_INVALID':
      case 'INVALID_CODE':
        return _pick(
          lang: lang,
          fr: 'Code de vérification incorrect. Veuillez vérifier le code reçu par SMS.',
          en: 'Invalid verification code. Please check the SMS code you received.',
          wo: 'Code bi baaxul. Xoolatal code bi ñu la yónnee ci SMS.',
        );
      case 'OTP_EXPIRED':
      case 'CODE_EXPIRED':
        return _pick(
          lang: lang,
          fr: 'Ce code de vérification a expiré. Veuillez en demander un nouveau.',
          en: 'This verification code has expired. Please request a new one.',
          wo: 'Code bi jeex na. Laajal beneen code.',
        );
      case 'OTP_COOLDOWN':
      case 'OTP_RATE_LIMITED':
        return _pick(
          lang: lang,
          fr: 'Veuillez patienter quelques instants avant de demander un nouveau code.',
          en: 'Please wait a moment before requesting a new code.',
          wo: 'Xaaral tuuti laata ngay laaj beneen code.',
        );
      case 'OTP_ATTEMPTS_EXCEEDED':
      case 'MAX_ATTEMPTS':
        return _pick(
          lang: lang,
          fr: 'Trop de codes erronés saisis. Veuillez demander un nouveau code.',
          en: 'Too many incorrect attempts. Please request a new code.',
          wo: 'Jéem nga lu bari te juum. Laajal beneen code.',
        );
      case 'USER_SUSPENDED':
      case 'ACCOUNT_SUSPENDED':
      case 'USER_BLOCKED':
      case 'ACCOUNT_BLOCKED':
      case 'ACCOUNT_DISABLED':
        return _pick(
          lang: lang,
          fr: 'Votre compte est temporairement suspendu. Contactez le support Seddo.',
          en: 'Your account is temporarily suspended. Please contact Seddo support.',
          wo: 'Sa compte dafa tàggoo léegi. Jokkool ak support Seddo.',
        );
      case 'USER_NOT_FOUND':
        return _pick(
          lang: lang,
          fr: 'Compte introuvable. Vérifiez votre numéro de téléphone.',
          en: 'Account not found. Please check your phone number.',
          wo: 'Gisunu sa compte. Xoolal sa nimero telefon.',
        );
      case 'CLIENT_ONLY_APP':
      case 'WRONG_APP':
      case 'INVALID_APP':
      case 'APP_MISMATCH':
      case 'DRIVER_NOT_ALLOWED':
      case 'ROLE_NOT_ALLOWED':
      case 'FORBIDDEN_APP':
      case 'NOT_A_CLIENT':
        return _pick(
          lang: lang,
          fr: 'Seuls les comptes clients peuvent se connecter sur cette application.',
          en: 'Only customer accounts can sign in to this app.',
          wo: 'Comptes clients yi rekk ñoo mën a duggu ci app bii.',
        );
      case 'PHONE_ALREADY_EXISTS':
      case 'PHONE_TAKEN':
        return _pick(
          lang: lang,
          fr: 'Ce numéro de téléphone est déjà associé à un autre compte.',
          en: 'This phone number is already associated with another account.',
          wo: 'Nimero telefon bii am na compte ba pare.',
        );
      case 'INSUFFICIENT_FUNDS':
      case 'INSUFFICIENT_BALANCE':
        return _pick(
          lang: lang,
          fr: 'Solde insuffisant pour effectuer ce paiement.',
          en: 'Insufficient balance to complete this payment.',
          wo: 'Sa xaalis doyul ngir fey lii.',
        );
      case 'WRONG_PIN':
      case 'INVALID_PIN':
        return _pick(
          lang: lang,
          fr: 'Code PIN incorrect. Veuillez réessayer le paiement.',
          en: 'Incorrect PIN. Please try the payment again.',
          wo: 'Sa code PIN baaxul. Jéemaatal fey bi.',
        );
      case 'PAYMENT_DECLINED':
      case 'PAYMENT_FAILED':
        return _pick(
          lang: lang,
          fr: 'Le paiement a été refusé. Veuillez réessayer ou changer de mode de paiement.',
          en: 'Payment was declined. Please try again or choose another payment method.',
          wo: 'Fey bi antuwul. Jéemaatal mbaa nga soppi anam wu fey bi.',
        );
      case 'PAYMENT_CANCELLED':
        return _pick(
          lang: lang,
          fr: 'Le paiement a été annulé.',
          en: 'Payment was cancelled.',
          wo: 'Fey bi annuler na.',
        );
      case 'PAYMENT_EXPIRED':
        return _pick(
          lang: lang,
          fr: 'Le délai de paiement a expiré. Veuillez relancer votre commande.',
          en: 'Payment window has expired. Please try ordering again.',
          wo: 'Waxtu fey bi jeex na. Jéemaatal sa commande.',
        );
      case 'MAX_CONTACTS_REACHED':
      case 'EMERGENCY_CONTACT_LIMIT':
        return _pick(
          lang: lang,
          fr: 'Vous pouvez enregistrer au maximum 3 contacts d\'urgence.',
          en: 'You can save up to 3 emergency contacts.',
          wo: 'Mën nga def ba 3 contacts d\'urgence rekk.',
        );
      case 'NO_ACTIVE_RIDE':
        return _pick(
          lang: lang,
          fr: 'Aucune course active trouvée pour cette action.',
          en: 'No active ride found for this action.',
          wo: 'Amul benn course bu nekk ci yoon léegi.',
        );
      case 'FILE_TOO_LARGE':
      case 'PAYLOAD_TOO_LARGE':
      case 'IMAGE_TOO_LARGE':
        return _pick(
          lang: lang,
          fr: 'L\'image sélectionnée est trop volumineuse. Choisissez une photo plus légère.',
          en: 'The selected image is too large. Please choose a smaller photo.',
          wo: 'Nataal bi dafa rëy lool. Tànnal beneen bu gëna tuuti.',
        );
      case 'UNSUPPORTED_MEDIA_TYPE':
      case 'INVALID_FILE_TYPE':
        return _pick(
          lang: lang,
          fr: 'Format de fichier non pris en charge. Utilisez une image JPG ou PNG.',
          en: 'Unsupported file format. Please use a JPG or PNG image.',
          wo: 'Format bi baaxul. Jëfandikool nataal JPG mbaa PNG.',
        );
      case 'TICKET_CLOSED':
        return _pick(
          lang: lang,
          fr: 'Cette réclamation est clôturée et ne peut plus recevoir de messages.',
          en: 'This support ticket is closed and can no longer receive replies.',
          wo: 'Réclamation bii tëj na, mënuloo ci yónnee message.',
        );
      case 'SERVICE_UNAVAILABLE':
        return _pick(
          lang: lang,
          fr: 'Le service est momentanément indisponible. Veuillez réessayer dans un instant.',
          en: 'Service is temporarily unavailable. Please try again shortly.',
          wo: 'Service bi amul léegi. Jéemaatal ci kanam tuuti.',
        );
      default:
        return null;
    }
  }

  static String? _localizeByStatus(int? statusCode, {required String lang}) {
    if (statusCode == null) return null;
    if (statusCode == 401) {
      return _localizeByCode('UNAUTHORIZED', lang: lang);
    }
    if (statusCode == 403) {
      return _localizeByCode('FORBIDDEN', lang: lang);
    }
    if (statusCode == 404) {
      return _localizeByCode('NOT_FOUND', lang: lang);
    }
    if (statusCode == 410) {
      return _localizeByCode('QUOTE_EXPIRED', lang: lang);
    }
    if (statusCode == 413) {
      return _localizeByCode('FILE_TOO_LARGE', lang: lang);
    }
    if (statusCode == 415) {
      return _localizeByCode('UNSUPPORTED_MEDIA_TYPE', lang: lang);
    }
    if (statusCode == 429) {
      return _localizeByCode('TOO_MANY_REQUESTS', lang: lang);
    }
    if (statusCode == 503) {
      return _localizeByCode('SERVICE_UNAVAILABLE', lang: lang);
    }
    if (statusCode >= 500) {
      return _pick(
        lang: lang,
        fr: 'Le serveur rencontre un problème temporaire. Veuillez réessayer dans un instant.',
        en: 'The server is experiencing a temporary issue. Please try again shortly.',
        wo: 'Serveur bi am na jafe-jafe bu tuuti. Jéemaatal ci kanam.',
      );
    }
    return null;
  }

  static String _translateRawMessage(String raw, {required String lang}) {
    final lower = raw.toLowerCase();

    // 0. Erreurs réseau / socket / Dio brutes
    if (lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('network is unreachable') ||
        lower.contains('handshakeexception') ||
        lower.contains('connection errored') ||
        lower.contains('timeoutexception') ||
        lower.contains('connection timed out') ||
        lower.contains('took longer than') ||
        lower.contains('no internet connection') ||
        lower.contains('xmlhttprequest error')) {
      return localize(dioType: DioExceptionType.connectionError, languageCode: lang);
    }

    // 0b. Authentification / OTP / Compte / Profil
    final isOtpMessage = lower.contains('otp') ||
        lower.contains('verification code') ||
        lower.contains('sms code') ||
        lower.contains('wrong code') ||
        lower.contains('incorrect code') ||
        lower.contains('invalid code') ||
        lower.contains('code expired') ||
        lower.contains('code has expired');
    if (isOtpMessage) {
      if (lower.contains('expired')) {
        return _localizeByCode('OTP_EXPIRED', lang: lang)!;
      }
      if (lower.contains('too many') || lower.contains('max attempt') || lower.contains('attempts exceeded')) {
        return _localizeByCode('OTP_ATTEMPTS_EXCEEDED', lang: lang)!;
      }
      if (lower.contains('cooldown') || lower.contains('wait before') || lower.contains('please wait')) {
        return _localizeByCode('OTP_COOLDOWN', lang: lang)!;
      }
      if (lower.contains('invalid') || lower.contains('incorrect') || lower.contains('wrong') || lower.contains('not found')) {
        return _localizeByCode('INVALID_OTP', lang: lang)!;
      }
    }
    if ((lower.contains('account') || lower.contains('user')) &&
        (lower.contains('suspend') || lower.contains('block') || lower.contains('disabl') || lower.contains('ban'))) {
      return _localizeByCode('ACCOUNT_SUSPENDED', lang: lang)!;
    }
    if (lower.contains('user not found') || lower.contains('account not found')) {
      return _localizeByCode('USER_NOT_FOUND', lang: lang)!;
    }
    if (lower.contains('wrong app') ||
        lower.contains('client only') ||
        lower.contains('only client') ||
        lower.contains('only customer') ||
        lower.contains('client app') ||
        lower.contains('app client') ||
        lower.contains('not a client') ||
        lower.contains('driver account') ||
        lower.contains('driver cannot') ||
        lower.contains('drivers cannot') ||
        lower.contains('seuls les clients') ||
        lower.contains('seuls les comptes clients') ||
        lower.contains('réservé aux clients') ||
        lower.contains('reserve aux clients') ||
        (lower.contains('chauffeur') && (lower.contains('client') || lower.contains('connecter') || lower.contains('autoris')))) {
      return _localizeByCode('CLIENT_ONLY_APP', lang: lang)!;
    }
    if (lower.contains('phone') && (lower.contains('already exists') || lower.contains('already registered') || lower.contains('already taken'))) {
      return _localizeByCode('PHONE_ALREADY_EXISTS', lang: lang)!;
    }
    if ((lower.contains('firstname') || lower.contains('lastname') || lower.contains('first name') || lower.contains('last name')) &&
        (lower.contains('must') || lower.contains('empty') || lower.contains('required') || lower.contains('invalid') || lower.contains('short') || lower.contains('long'))) {
      return _pick(
        lang: lang,
        fr: 'Veuillez saisir un prénom et un nom valides.',
        en: 'Please enter a valid first and last name.',
        wo: 'Bindal tur ak sant yu baax.',
      );
    }
    if (lower.contains('file too large') || lower.contains('payload too large') || lower.contains('image too large') || lower.contains('exceeds maximum size')) {
      return _localizeByCode('FILE_TOO_LARGE', lang: lang)!;
    }
    if (lower.contains('unsupported media') || lower.contains('unsupported file') || lower.contains('only jpeg') || lower.contains('only png') || lower.contains('invalid file')) {
      return _localizeByCode('UNSUPPORTED_MEDIA_TYPE', lang: lang)!;
    }

    // 0c. Contacts d'urgence / Sécurité / SOS / Support
    if (lower.contains('max emergency contacts') ||
        (lower.contains('contacts') && (lower.contains('max') || lower.contains('at most 3') || lower.contains('more than 3')))) {
      return _localizeByCode('MAX_CONTACTS_REACHED', lang: lang)!;
    }
    if (lower.contains('no active ride')) {
      return _localizeByCode('NO_ACTIVE_RIDE', lang: lang)!;
    }
    if (lower.contains('ticket') && (lower.contains('closed') || lower.contains('resolved'))) {
      return _localizeByCode('TICKET_CLOSED', lang: lang)!;
    }

    // 1. Remise (DOOR / ENTRANCE)
    if (lower.contains('handover')) {
      return _pick(
        lang: lang,
        fr: 'Veuillez choisir un mode de remise valide (Porte-à-porte ou À l\'entrée).',
        en: 'Please select a valid handover option (Door-to-door or At entrance).',
        wo: 'Tànnal ni ñuy joxe colis bi (Ci bunt bi mbaa Ci biir).',
      );
    }

    // 2. Annulation impossible / déjà annulée / déjà terminée / en cours
    if (lower.contains('already cancel') ||
        lower.contains('already been cancel')) {
      return _pick(
        lang: lang,
        fr: 'Cette commande a déjà été annulée.',
        en: 'This order has already been cancelled.',
        wo: 'Commande bii annuler nañu ko ba pare.',
      );
    }
    if ((lower.contains('cannot cancel') ||
            lower.contains('can\'t cancel') ||
            lower.contains('cannot be cancel') ||
            lower.contains('not cancellable')) &&
        (lower.contains('in_progress') ||
            lower.contains('in progress') ||
            lower.contains('picked'))) {
      return _pick(
        lang: lang,
        fr: 'Impossible d\'annuler : le colis a déjà été récupéré par le coursier.',
        en: 'Cannot cancel: the parcel has already been picked up by the courier.',
        wo: 'Mënuloo annuler : coursier bi jël na colis bi ba pare.',
      );
    }
    if ((lower.contains('cannot cancel') ||
            lower.contains('can\'t cancel') ||
            lower.contains('cannot be cancel')) &&
        (lower.contains('completed') || lower.contains('delivered'))) {
      return _pick(
        lang: lang,
        fr: 'Impossible d\'annuler : cette commande est déjà terminée.',
        en: 'Cannot cancel: this order is already completed.',
        wo: 'Mënuloo annuler : commande bii jeex na ba pare.',
      );
    }
    if (lower.contains('cannot cancel') ||
        lower.contains('can\'t cancel') ||
        lower.contains('cannot be cancel') ||
        lower.contains('not cancellable')) {
      return _pick(
        lang: lang,
        fr: 'Impossible d\'annuler cette commande à cette étape.',
        en: 'This order cannot be cancelled at this stage.',
        wo: 'Mënuloo annuler commande bii léegi.',
      );
    }

    // 3. Notation déjà faite / étoiles invalides
    if (lower.contains('already rated') || lower.contains('rating already')) {
      return _pick(
        lang: lang,
        fr: 'Vous avez déjà noté cette commande.',
        en: 'You have already rated this order.',
        wo: 'Joxoon nga note commande bii ba pare.',
      );
    }
    if (lower.contains('stars') &&
        (lower.contains('must') ||
            lower.contains('invalid') ||
            lower.contains('between') ||
            lower.contains('integer'))) {
      return _pick(
        lang: lang,
        fr: 'Veuillez choisir une note entre 1 et 5 étoiles.',
        en: 'Please select a rating between 1 and 5 stars.',
        wo: 'Tànnal note diggante 1 ba 5 biddéew.',
      );
    }

    // 4. Téléphone invalide
    if (lower.contains('phone') &&
        (lower.contains('invalid') ||
            lower.contains('must') ||
            lower.contains('match') ||
            lower.contains('format') ||
            lower.contains('empty') ||
            lower.contains('required'))) {
      return _localizeByCode('INVALID_PHONE', lang: lang)!;
    }

    // 5. Email invalide
    if (lower.contains('email') &&
        (lower.contains('invalid') ||
            lower.contains('must') ||
            lower.contains('format'))) {
      return _pick(
        lang: lang,
        fr: 'Adresse e-mail invalide. Vérifiez le format saisi.',
        en: 'Invalid email address. Please check the format.',
        wo: 'Adresse e-mail bi baaxul. Xoolal ko bu baax.',
      );
    }

    // 6. Devis expiré / utilisé / introuvable
    if (lower.contains('quote')) {
      if (lower.contains('expired')) {
        return _localizeByCode('QUOTE_EXPIRED', lang: lang)!;
      }
      if (lower.contains('used')) {
        return _localizeByCode('QUOTE_USED', lang: lang)!;
      }
      if (lower.contains('not found') || lower.contains('unknown')) {
        return _pick(
          lang: lang,
          fr: 'Devis introuvable ou expiré. Veuillez recalculer le tarif.',
          en: 'Quote not found or expired. Please recalculate the fare.',
          wo: 'Gisunu devis bi mbaa jeex na. Waññaatal njug bi.',
        );
      }
    }

    // 7. Créneau / délai
    if (lower.contains('delay') &&
        (lower.contains('must') || lower.contains('invalid'))) {
      return _pick(
        lang: lang,
        fr: 'Veuillez sélectionner un créneau de livraison valide.',
        en: 'Please select a valid delivery time slot.',
        wo: 'Tànnal waxtu yónnee bu baax.',
      );
    }

    // 8. Paiement (méthode, solde, échec)
    if (lower.contains('paymentmethod') ||
        (lower.contains('payment') && lower.contains('must be'))) {
      return _pick(
        lang: lang,
        fr: 'Veuillez choisir un mode de paiement valide (Espèces, Wave ou Orange Money).',
        en: 'Please choose a valid payment method (Cash, Wave, or Orange Money).',
        wo: 'Tànnal anam wu fey bu baax (Loxo, Wave mbaa Orange Money).',
      );
    }
    if (lower.contains('insufficient') &&
        (lower.contains('balance') || lower.contains('fund'))) {
      return _localizeByCode('INSUFFICIENT_FUNDS', lang: lang)!;
    }
    if (lower.contains('wrong pin') || lower.contains('incorrect pin') || lower.contains('invalid pin')) {
      return _localizeByCode('WRONG_PIN', lang: lang)!;
    }
    if (lower.contains('payment cancelled') || lower.contains('payment canceled')) {
      return _localizeByCode('PAYMENT_CANCELLED', lang: lang)!;
    }
    if (lower.contains('payment expired')) {
      return _localizeByCode('PAYMENT_EXPIRED', lang: lang)!;
    }
    if (lower.contains('payment failed') || lower.contains('payment declined')) {
      return _localizeByCode('PAYMENT_DECLINED', lang: lang)!;
    }

    // 9. Hors zone
    if (lower.contains('out of zone') ||
        lower.contains('outside') && lower.contains('zone')) {
      return _localizeByCode('OUT_OF_ZONE', lang: lang)!;
    }

    // 10. Livraison / course déjà active
    if (lower.contains('active delivery') ||
        lower.contains('already have a delivery')) {
      return _localizeByCode('ACTIVE_DELIVERY', lang: lang)!;
    }
    if (lower.contains('active ride') ||
        lower.contains('already have a ride')) {
      return _localizeByCode('ACTIVE_RIDE', lang: lang)!;
    }

    // 11. Aucun coursier / chauffeur
    if (lower.contains('no driver') || lower.contains('no courier')) {
      return _localizeByCode('NO_DRIVER', lang: lang)!;
    }

    // 12. Coordonnées / adresse invalide
    if ((lower.contains('pickup') ||
            lower.contains('dropoff') ||
            lower.contains('address') ||
            lower.contains('lat') ||
            lower.contains('lng')) &&
        (lower.contains('must') ||
            lower.contains('invalid') ||
            lower.contains('required') ||
            lower.contains('empty'))) {
      return _pick(
        lang: lang,
        fr: 'Adresse de départ ou d\'arrivée invalide. Veuillez la sélectionner à nouveau.',
        en: 'Invalid pickup or drop-off address. Please select it again.',
        wo: 'Béréb bu jóge mbaa bu jëm baaxul. Tànnaatal ko.',
      );
    }

    // 13. Erreurs HTTP / auth anglaises courantes
    if (lower == 'unauthorized' || lower.contains('token expired') || lower.contains('invalid token')) {
      return _localizeByCode('UNAUTHORIZED', lang: lang)!;
    }
    if (lower == 'forbidden') {
      return _localizeByCode('FORBIDDEN', lang: lang)!;
    }
    if (lower == 'not found' || lower.contains('delivery not found') || lower.contains('ride not found')) {
      return _localizeByCode('NOT_FOUND', lang: lang)!;
    }
    if (lower.contains('too many requests') || lower.contains('throttl')) {
      return _localizeByCode('TOO_MANY_REQUESTS', lang: lang)!;
    }
    if (lower == 'internal server error' || lower.contains('internal server error')) {
      return _localizeByStatus(500, lang: lang)!;
    }
    if (lower.contains('service unavailable') || lower.contains('bad gateway')) {
      return _localizeByCode('SERVICE_UNAVAILABLE', lang: lang)!;
    }
    if (lower.startsWith('dioexception') ||
        lower.contains('this exception was thrown because the response has a status code')) {
      return _pick(
        lang: lang,
        fr: 'Une erreur de communication est survenue. Veuillez réessayer.',
        en: 'A communication error occurred. Please try again.',
        wo: 'Am na njumte ci jokkoo bi. Jéemaatal.',
      );
    }
    if (lower == 'bad request' || _isLowLevelValidationJargon(raw)) {
      return _pick(
        lang: lang,
        fr: 'Certaines informations saisies sont invalides ou incomplètes. Veuillez vérifier votre formulaire.',
        en: 'Some entered details are invalid or incomplete. Please check the form and try again.',
        wo: 'Am na ay xibaar yu baaxul mbaa yu matul. Xoolatal li nga bind.',
      );
    }

    return raw;
  }

  static bool _isLowLevelValidationJargon(String text) {
    final lower = text.toLowerCase();
    return lower.contains('must be one of the following values') ||
        lower.contains('should not be empty') ||
        lower.contains('should not exist') ||
        lower.contains('must be a string') ||
        lower.contains('must be a number') ||
        lower.contains('must be an integer') ||
        lower.contains('must be a boolean') ||
        lower.contains('must be a uuid') ||
        lower.contains('must be an email') ||
        lower.contains('must be longer than') ||
        lower.contains('must be shorter than') ||
        lower.contains('dioexception') ||
        lower.contains('socketexception') ||
        lower.contains('property ') && lower.contains(' should not');
  }

  static bool _looksTechnicalOrEnglish(String text) {
    if (_isLowLevelValidationJargon(text)) return true;
    final lower = text.toLowerCase();
    const englishMarkers = [
      'cannot ',
      'can\'t ',
      'invalid ',
      'not found',
      'bad request',
      'unauthorized',
      'forbidden',
      'internal server error',
      'service unavailable',
      'already exists',
      'already been',
      'must be ',
      'is required',
      'does not exist',
      'failed to ',
      'something went wrong',
      'please try again',
      'too many requests',
      'unexpected error',
      'unable to ',
      'limit reached',
      'expired',
    ];
    return englishMarkers.any((m) => lower.contains(m));
  }
}

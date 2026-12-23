import 'package:equatable/equatable.dart';
import 'package:seddo/features/payment/data/services/payment_methods_service.dart';

/// User entity model returned by the Seddo authentication API.
/// Follows Innov & Impact Africa guidelines (data/models/).
class UserModel extends Equatable {
  final String id;
  final String phone;
  final String? firstName;
  final String? lastName;
  final String? lang;
  final bool omEligible;
  final bool isNew;
  final bool needsProfile;
  final double? rating;
  final int? ratingCount;
  final int? tripsCount;
  final String? photoUrl;
  final bool notifyPush;
  final bool notifySms;
  final String? role;
  final String? app;
  final bool? hasClientProfile;
  final bool? hasDriverProfile;
  final String? driverProfileStatus;

  const UserModel({
    required this.id,
    required this.phone,
    this.firstName,
    this.lastName,
    this.lang,
    this.omEligible = false,
    this.isNew = false,
    this.needsProfile = false,
    this.rating,
    this.ratingCount,
    this.tripsCount,
    this.photoUrl,
    this.notifyPush = true,
    this.notifySms = false,
    this.role,
    this.app,
    this.hasClientProfile,
    this.hasDriverProfile,
    this.driverProfileStatus,
  });

  /// Indique si le compte possède un profil client actif (`profiles.client == true`).
  bool get isClient => hasClientProfile == true;

  /// Indique si le compte possède un profil chauffeur (`profiles.driver != null`).
  bool get isDriver => hasDriverProfile == true;

  /// Indique si le compte est à la fois client et chauffeur.
  bool get isBothClientAndDriver => isClient && isDriver;

  /// Indique si le compte est uniquement chauffeur (sans profil client).
  bool get isDriverOnly => isDriver && !isClient;

  /// Indique si le compte appartient à un rôle non-client (ex: chauffeur uniquement)
  /// ou à une autre application (`app != "client"`).
  bool get isNonClientRole {
    final normalizedApp = (app ?? '').trim().toLowerCase();
    if (normalizedApp.isNotEmpty &&
        normalizedApp != 'client' &&
        normalizedApp != 'customer' &&
        normalizedApp != 'passenger') {
      return true;
    }

    // Source de vérité renvoyée par GET /v1/users/me -> profiles: { client, driver }
    if (hasClientProfile != null) {
      if (hasClientProfile == true) {
        // Autorisé : client uniquement OU client + chauffeur à la fois
        return false;
      }
      // profiles.client == false :
      // - si c'est un chauffeur -> refusé
      // - si c'est un compte déjà existant sans profil client -> refusé
      if (hasDriverProfile == true) return true;
      if (!isNew && !needsProfile) return true;
      return false;
    }

    final normalizedRole = (role ?? '').trim().toUpperCase();
    if (normalizedRole.isEmpty) return false;
    const allowedClientRoles = {
      'CLIENT',
      'CUSTOMER',
      'PASSENGER',
      'RIDER',
      'USER',
    };
    return !allowedClientRoles.contains(normalizedRole);
  }

  /// Formatted rating string from GET /v1/users/me (e.g. "4,8" or "Nouveau")
  String get displayRating {
    if (rating != null && rating! > 0) {
      return rating!.toStringAsFixed(1).replaceAll('.', ',');
    }
    return 'Nouveau';
  }

  /// Full display name
  String get fullName {
    final first = (firstName ?? '').trim();
    final last = (lastName ?? '').trim();
    if (first.isEmpty && last.isEmpty) return 'Utilisateur Seddo';
    if (first.isEmpty) return last;
    if (last.isEmpty) return first;
    return '$first $last';
  }

  /// True user initials for avatar badge (e.g. "FF" for "Fife Fall", "AD" for "Awa Diop")
  String get initials {
    final first = (firstName ?? '').trim();
    final last = (lastName ?? '').trim();

    if (first.isNotEmpty && last.isNotEmpty) {
      return '${first[0]}${last[0]}'.toUpperCase();
    }
    if (first.isNotEmpty) {
      return first.substring(0, first.length >= 2 ? 2 : 1).toUpperCase();
    }
    if (last.isNotEmpty) {
      return last.substring(0, last.length >= 2 ? 2 : 1).toUpperCase();
    }
    return 'SD';
  }

  /// Extracts national digits (e.g. "771004313" from "+221 77 100 43 13" or "771004313")
  String get nationalDigits {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 9) {
      return digits.substring(digits.length - 9);
    }
    return digits;
  }

  /// Senegal national phone formatted with spaces: e.g. "77 100 43 13"
  String get formattedNationalPhone {
    final nat = nationalDigits;
    if (nat.length == 9) {
      return '${nat.substring(0, 2)} ${nat.substring(2, 5)} ${nat.substring(5, 7)} ${nat.substring(7)}';
    }
    return phone;
  }

  /// Masked phone for Orange Money payment displays: e.g. "77 ••• 43 13"
  String get maskedPhone {
    final nat = nationalDigits;
    if (nat.length == 9) {
      return '${nat.substring(0, 2)} ••• ${nat.substring(5, 7)} ${nat.substring(7)}';
    }
    if (formattedDisplayPhone.isNotEmpty) {
      return formattedDisplayPhone;
    }
    return '77 ••• 45 12';
  }

  /// Format phone for display with international code (e.g. "+221 77 100 43 13")
  String get formattedDisplayPhone {
    final nat = nationalDigits;
    if (nat.length == 9) {
      return '+221 ${nat.substring(0, 2)} ${nat.substring(2, 5)} ${nat.substring(5, 7)} ${nat.substring(7)}';
    }
    String clean = phone.replaceAll(RegExp(r'\s+'), '');
    if (clean.isNotEmpty) {
      if (clean.startsWith('+221')) return clean;
      if (clean.startsWith('221')) return '+$clean';
      if (!clean.startsWith('+')) return '+221 $clean';
      return clean;
    }
    return clean.isNotEmpty ? clean : phone;
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    // Support nested responses (e.g. { "user": { ... } } or { "data": { ... } } or { "profile": { ... } })
    final map = (json['user'] is Map<String, dynamic>)
        ? json['user'] as Map<String, dynamic>
        : (json['data'] is Map<String, dynamic>)
            ? json['data'] as Map<String, dynamic>
            : (json['profile'] is Map<String, dynamic>)
                ? json['profile'] as Map<String, dynamic>
                : json;

    final rawPaymentMethod = (map['defaultPaymentMethod'] ??
        map['default_payment_method'] ??
        map['preferredPaymentMethod'] ??
        map['preferred_payment_method'] ??
        map['paymentMethod'] ??
        map['payment_method'] ??
        map['payment_code']) as String?;
    if (rawPaymentMethod != null && rawPaymentMethod.trim().isNotEmpty) {
      PaymentMethodsService().updateCodeIfValid(rawPaymentMethod);
    }

    final rawRating = map['rating'] ??
        map['averageRating'] ??
        map['clientRating'] ??
        map['driverRating'] ??
        map['note'];
    final double? parsedRating = rawRating is num
        ? rawRating.toDouble()
        : (rawRating != null ? double.tryParse(rawRating.toString()) : null);

    final rawRatingCount = map['ratingCount'] ??
        map['rating_count'] ??
        map['ratingsCount'] ??
        map['totalRatings'] ??
        map['count'];
    final int? parsedRatingCount = rawRatingCount is num
        ? rawRatingCount.toInt()
        : (rawRatingCount != null ? int.tryParse(rawRatingCount.toString()) : null);

    final rawTripsCount = map['tripsCount'] ??
        map['trips_count'] ??
        map['ridesCount'] ??
        map['rides_count'] ??
        map['totalRides'] ??
        map['total_rides'] ??
        map['trips'];
    final int? parsedTripsCount = rawTripsCount is num
        ? rawTripsCount.toInt()
        : (rawTripsCount != null ? int.tryParse(rawTripsCount.toString()) : null);

    // Support firstName, first_name, prenom
    String? first = (map['firstName'] ?? map['first_name'] ?? map['prenom']) as String?;
    // Support lastName, last_name, nom
    String? last = (map['lastName'] ?? map['last_name'] ?? map['nom']) as String?;

    // If separate names are not provided, check combined name (e.g. "Fatou Fall" or "Fatou")
    if ((first == null || first.trim().isEmpty) && (last == null || last.trim().isEmpty)) {
      final combined = (map['name'] ??
          map['fullName'] ??
          map['full_name'] ??
          map['displayName']) as String?;
      if (combined != null && combined.trim().isNotEmpty) {
        final parts = combined.trim().split(RegExp(r'\s+'));
        first = parts.first;
        if (parts.length > 1) {
          last = parts.sublist(1).join(' ');
        }
      }
    }

    final phone = (map['phone'] ??
        map['phone_number'] ??
        map['phoneNumber'] ??
        map['telephone'] ??
        '') as String? ?? '';

    final photoUrl = (map['photoUrl'] ??
        map['photo_url'] ??
        map['photo'] ??
        map['avatar'] ??
        map['avatarUrl']) as String?;

    final lang = (map['lang'] ?? map['language'] ?? map['langue']) as String?;

    final omEligible = (map['omEligible'] ??
        map['om_eligible'] ??
        map['isOmEligible'] ??
        false) as bool? ?? false;

    final isNew = (map['isNew'] ?? map['is_new'] ?? false) as bool? ?? false;

    final needsProfile = (map['needsProfile'] ??
        map['needs_profile'] ??
        false) as bool? ?? false;

    final notifyPush = (map['notifyPush'] ??
        map['notify_push'] ??
        true) as bool? ?? true;

    final notifySms = (map['notifySms'] ??
        map['notify_sms'] ??
        false) as bool? ?? false;

    String? parsedRole;
    final rawRole = map['role'] ??
        map['userType'] ??
        map['user_type'] ??
        map['accountType'] ??
        map['account_type'] ??
        map['type'];
    if (rawRole is String && rawRole.trim().isNotEmpty) {
      parsedRole = rawRole.trim();
    } else if (map['roles'] is List && (map['roles'] as List).isNotEmpty) {
      final roles = (map['roles'] as List)
          .map((e) => e.toString().trim().toUpperCase())
          .where((e) => e.isNotEmpty)
          .toList();
      if (roles.contains('CLIENT') || roles.contains('CUSTOMER') || roles.contains('PASSENGER')) {
        parsedRole = 'CLIENT';
      } else if (roles.isNotEmpty) {
        parsedRole = roles.first;
      }
    } else if (map['isDriver'] == true || map['is_driver'] == true) {
      parsedRole = 'DRIVER';
    }

    final parsedApp = (map['app'] ?? json['app'])?.toString().trim();

    bool? hasClientProfile;
    bool? hasDriverProfile;
    String? driverProfileStatus;
    final rawProfiles = map['profiles'] ?? json['profiles'];
    if (rawProfiles is Map) {
      if (rawProfiles.containsKey('client')) {
        hasClientProfile = rawProfiles['client'] == true;
      }
      if (rawProfiles.containsKey('driver')) {
        final rawDriver = rawProfiles['driver'];
        if (rawDriver is Map) {
          hasDriverProfile = true;
          final st = rawDriver['status']?.toString().trim();
          if (st != null && st.isNotEmpty) {
            driverProfileStatus = st;
          }
        } else if (rawDriver is bool) {
          hasDriverProfile = rawDriver;
        } else {
          hasDriverProfile = rawDriver != null;
        }
      }
    }

    return UserModel(
      id: (map['id'] ?? map['_id'] ?? '') as String? ?? '',
      phone: phone,
      firstName: first,
      lastName: last,
      lang: lang,
      omEligible: omEligible,
      isNew: isNew,
      needsProfile: needsProfile,
      rating: parsedRating,
      ratingCount: parsedRatingCount,
      tripsCount: parsedTripsCount,
      photoUrl: photoUrl,
      notifyPush: notifyPush,
      notifySms: notifySms,
      role: parsedRole,
      app: (parsedApp != null && parsedApp.isNotEmpty) ? parsedApp : null,
      hasClientProfile: hasClientProfile,
      hasDriverProfile: hasDriverProfile,
      driverProfileStatus: driverProfileStatus,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'phone': phone,
      'firstName': firstName,
      'lastName': lastName,
      'lang': lang,
      'omEligible': omEligible,
      'isNew': isNew,
      'needsProfile': needsProfile,
      'rating': rating,
      'ratingCount': ratingCount,
      'tripsCount': tripsCount,
      'photoUrl': photoUrl,
      'notifyPush': notifyPush,
      'notifySms': notifySms,
      if (role != null) 'role': role,
      if (app != null) 'app': app,
      if (hasClientProfile != null || hasDriverProfile != null)
        'profiles': {
          if (hasClientProfile != null) 'client': hasClientProfile,
          if (hasDriverProfile != null)
            'driver': hasDriverProfile == true
                ? (driverProfileStatus != null
                    ? {'status': driverProfileStatus}
                    : true)
                : null,
        },
    };
  }

  UserModel copyWith({
    String? id,
    String? phone,
    String? firstName,
    String? lastName,
    String? lang,
    bool? omEligible,
    bool? isNew,
    bool? needsProfile,
    double? rating,
    int? ratingCount,
    int? tripsCount,
    String? photoUrl,
    bool? notifyPush,
    bool? notifySms,
    String? role,
    String? app,
    bool? hasClientProfile,
    bool? hasDriverProfile,
    String? driverProfileStatus,
  }) {
    return UserModel(
      id: id ?? this.id,
      phone: phone ?? this.phone,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      lang: lang ?? this.lang,
      omEligible: omEligible ?? this.omEligible,
      isNew: isNew ?? this.isNew,
      needsProfile: needsProfile ?? this.needsProfile,
      rating: rating ?? this.rating,
      ratingCount: ratingCount ?? this.ratingCount,
      tripsCount: tripsCount ?? this.tripsCount,
      photoUrl: photoUrl ?? this.photoUrl,
      notifyPush: notifyPush ?? this.notifyPush,
      notifySms: notifySms ?? this.notifySms,
      role: role ?? this.role,
      app: app ?? this.app,
      hasClientProfile: hasClientProfile ?? this.hasClientProfile,
      hasDriverProfile: hasDriverProfile ?? this.hasDriverProfile,
      driverProfileStatus: driverProfileStatus ?? this.driverProfileStatus,
    );
  }

  @override
  List<Object?> get props => [
        id,
        phone,
        firstName,
        lastName,
        lang,
        omEligible,
        isNew,
        needsProfile,
        rating,
        ratingCount,
        tripsCount,
        photoUrl,
        notifyPush,
        notifySms,
        role,
        app,
        hasClientProfile,
        hasDriverProfile,
        driverProfileStatus,
      ];
}

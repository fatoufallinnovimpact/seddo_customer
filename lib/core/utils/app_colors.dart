import 'package:flutter/material.dart';

/// Centralized color palette for the Seddo application.
/// Follows Innov & Impact Africa coding guidelines (placed in core/utils/app_colors.dart).
abstract class AppColors {
  // Brand / Primary Colors
  /// Orange Seddo (primaire) - #FB5B00 (exact reference orange)
  /// Usage: Boutons principaux, marqueur de destination, en-têtes
  static const Color primary = Color(0xFFFB5B00);

  /// Orange foncé - #CC4C00
  /// Usage: États pressés, texte orange sur fond blanc (contraste)
  static const Color primaryDark = Color(0xFFCC4C00);

  // Text Colors
  /// Noir texte - #1A1A1A
  /// Usage: Titres et textes principaux, bouton noir principal
  static const Color textPrimary = Color(0xFF1A1A1A);

  /// Gris texte secondaire - #8A8A8A
  /// Usage: Textes secondaires, sous-titres, placeholders
  static const Color textSecondary = Color(0xFF8A8A8A);

  // Surface & Background Colors
  /// Gris interface - #F2F2F2
  /// Usage: Fonds de cartes, arrière-plans légers
  static const Color surfaceGrey = Color(0xFFF2F2F2);
  static const Color cardBackground = Color(0xFFF2F2F2);

  /// Pure white
  static const Color white = Color(0xFFFFFFFF);

  /// Semi-transparent whites for overlays & subtitles on orange background
  static const Color white90 = Color(0xE6FFFFFF);
  static const Color white80 = Color(0xCCFFFFFF);
  static const Color white70 = Color(0xB3FFFFFF);
  static const Color white25 = Color(0x40FFFFFF);
  static const Color white20 = Color(0x33FFFFFF);

  /// Transparent
  static const Color transparent = Colors.transparent;

  /// Main black button color - #111111
  static const Color buttonBlack = Color(0xFF111111);

  /// Disabled primary button background
  static const Color buttonDisabled = Color(0x66FB5B00);

  /// Auth and OTP input colors
  static const Color inputBackground = Color(0xFFF2F2F2);
  static const Color otpBoxFilled = Color(0xFF111111);
  static const Color otpBoxEmpty = Color(0xFFF2F2F2);
  static const Color shadowLight = Color(0x14000000);

  /// Language selector pill container background (clean light theme)
  static const Color languageContainerBackground = Color(0xFFF3F4F6);
  static const Color languageContainerBorder = Color(0xFFE5E7EB);

  /// Decorative background contour rings
  static const Color decorativeArc = Color(0x1AFFFFFF);

  /// Onboarding scene illustration colors (Vector skyline, pin & road)
  static const Color skylineSilhouette = Color(0xFF8A2500);
  static const Color pinFill = Color(0x66FFFFFF);
  static const Color pinBorder = Color(0x8AFFFFFF);
  static const Color roadCurve = Color(0xB3FFFFFF);

  /// Border and divider color
  static const Color border = Color(0xFFE5E5E5);

  /// Home design specific card & container colors (matching new mockup)
  /// Soft peach circular container for Almadies home icon
  static const Color peachContainer = Color(0xFFFFF0E6);

  /// Soft grey/slate circular container for Travail briefcase icon
  static const Color greyContainer = Color(0xFFF2F4F7);

  /// Soft subtle card border
  static const Color cardBorder = Color(0xFFEEEEEE);

  /// Subtle divider line
  static const Color divider = Color(0xFFEEEEEE);

  /// Subtle card shadow
  static const Color cardShadow = Color(0x0D000000);

  /// Eco card selected subtle background tint
  static const Color ecoCardSelectedBackground = Color(0xFFFFF9F5);

  /// Unread notification dot badge
  static const Color unreadDot = Color(0xFFFF5F00);

  /// Inactive indicator dot color
  static const Color inactiveIndicator = Color(0xFFD4D4D4);

  // Feedback & Status Colors
  /// Vert succès - #1E9E5A
  /// Usage: Paiement confirmé, chauffeur en ligne, succès
  static const Color success = Color(0xFF1E9E5A);

  /// Tracé d'itinéraire style Yango - Vert dynamique #00C853
  static const Color yangoRouteGreen = Color(0xFF00C853);

  // Traffic Polyline Colors (Google Maps / Seddo real-time traffic levels)
  /// Trafic fluide (NORMAL) - Vert dynamique #00C853
  static const Color trafficNormal = Color(0xFF00C853);

  /// Trafic ralenti (SLOW) - Jaune ambre orangé #F59E0B
  static const Color trafficSlow = Color(0xFFF59E0B);

  /// Embouteillage / Bouchon dense (TRAFFIC_JAM) - Rouge vif #DC2626
  static const Color trafficJam = Color(0xFFDC2626);

  /// Tracé d'itinéraire déjà parcouru - Gris discret #BDBDBD
  static const Color routeTraveled = Color(0xFFBDBDBD);

  /// Rouge alerte - #D93025
  /// Usage: Erreurs, SOS, alertes critiques
  static const Color alert = Color(0xFFD93025);
  static const Color error = Color(0xFFD93025);

  // Car Animation Colors
  static const Color carBody = Color(0xFFFFFFFF);
  static const Color carShadow = Color(0x26000000);
  static const Color carWheel = Color(0xFF1A1A1A);
  static const Color carWheelRim = Color(0xFF9CA3AF);
  static const Color carWindow = Color(0xFFE0E7FF);
  static const Color carHeadlight = Color(0xFFFEF08A);
  static const Color carTaillight = Color(0xFFEF4444);

  // Surface tints & warm backgrounds
  static const Color warmCream = Color(0xFFF7F5F0);
  static const Color bannerGradientStart = Color(0xFFFFF5EE);
  static const Color bannerGradientEnd = Color(0xFFF9F5EC);
  static const Color fieldBackground = Color(0xFFF7F7F7);
  static const Color chipBackground = Color(0xFFF2F2F2);
  static const Color addressCardBg = Color(0xFFFBF8F4);
  static const Color iconCircleBg = Color(0xFFF3F3F3);
  static const Color dragHandle = Color(0xFFE2E2E2);
  static const Color mapPinAnchor = Color(0xFF161616);
  static const Color textMuted = Color(0xFF757575);
  static const Color deleteRed = Color(0xFFD32F2F);

  // Saved place category badges & icons
  static const Color savedPlaceHomeBg = Color(0xFFFFECE5);
  static const Color savedPlaceWorkBg = Color(0xFFF1F1F1);
  static const Color savedPlaceStarBg = Color(0xFFFFF7D6);
  static const Color savedPlaceAirportBg = Color(0xFFE5F4FF);
  static const Color savedPlaceAirportIcon = Color(0xFF0288D1);
  static const Color savedPlaceHeartBg = Color(0xFFFFE6EB);
  static const Color savedPlaceHeartIcon = Color(0xFFE91E63);
  static const Color savedPlaceGymBg = Color(0xFFE6F7EC);
  static const Color savedPlaceGymIcon = Color(0xFF2E7D32);

  // Map pin & helper colors
  static const Color mapCarWindow = Color(0xFFC7D2FE);
  static const Color mapCarRoof = Color(0xFF262626);
  static const Color mapCarLight = Color(0xFFFFFBEB);

  // Orange Money & Payment Flow tokens
  static const Color orangeMoneyOrange = Color(0xFFFF6600);
  static const Color walletContainerBg = Color(0xFFFFECEB);
  static const Color walletIconColor = Color(0xFFE53935);
  static const Color cancelSecondaryBtnBg = Color(0xFFF3F1ED);
  static const Color refundContainerBg = Color(0xFFE8F8F0);
  static const Color refundGreen = Color(0xFF1E8E4D);
  static const Color refundPillBg = Color(0xFFE8F8F0);
  static const Color refundAmountGreen = Color(0xFF0F5132);
  static const Color refundClockIcon = Color(0xFF9A3412);
  static const Color refundClockBadgeBorder = Color(0xFFFFE0CC);
  static const Color nearbyCarAvailableBadgeBg = Color(0xFFD1FAE5);
  static const Color nearbyCarAvailableIcon = Color(0xFF047857);
  static const Color nearbyNoCarBadgeBg = Color(0xFFFEF3C7);
  static const Color nearbyNoCarIcon = Color(0xFFD97706);
  static const Color radarRingColor = Color(0x4DFB5B00);
  static const Color radarFillColor = Color(0x0FFB5B00);
  static const Color licensePlateBg = Color(0xFF1E293B);
  static const Color chatBubbleCustomer = Color(0xFFFB5B00);
  static const Color chatBubbleDriver = Color(0xFFF2F4F7);

  // Pickup landmark / How to find you ("Comment vous trouver ?") tokens
  static const Color pickupLandmarkBorder = Color(0xFFFFD1B8);
  static const Color pickupLandmarkBg = Color(0xFFFFFBF8);
  static const Color pickupSuggestionBg = Color(0xFFF8F9FA);
  static const Color pickupSuggestionBorder = Color(0xFFF1F3F5);
  static const Color pickupIconBg = Color(0xFFFFF0E6);
  static const Color cancelTextBlue = Color(0xFF5A6B82);

  // Active Ride & Safety & Rating tokens
  static const Color sirenRed = Color(0xFFDC2626);
  static const Color avatarBeige = Color(0xFFEBE5DF);
  static const Color paidBadgeBg = Color(0xFFFFEDE0);
  static const Color paidBadgeText = Color(0xFFB45309);
  static const Color starGold = Color(0xFFFFB800);
  static const Color tagChipBg = Color(0xFFF3F1ED);
  static const Color tagChipSelectedBg = Color(0xFF1E1E1E);
  static const Color tagChipSelectedText = Color(0xFFFFFFFF);
  static const Color liveStatusBg = Color(0xFFE8F8F0);
  static const Color liveStatusText = Color(0xFF00C853);

  // Shadows
  static const Color shadowFaintBlack = Color(0x06000000);
  static const Color shadowSubtleBlack = Color(0x0C000000);
  static const Color shadowSoftBlack = Color(0x0F000000);
  static const Color shadowCardBlack = Color(0x14000000);
  static const Color shadowDarkBlack = Color(0x18000000);
  static const Color shadowMarker = Color(0x1F000000);
  static const Color shadowHeavy = Color(0x33000000);
  static const Color shadowPinBox = Color(0x3D000000);

  // Centralized Theme & UI Tokens (Innov & Impact Africa Guidelines)
  static const Color slateDark = Color(0xFF0F172A);
  static const Color slateBorder = Color(0xFFE2E8F0);
  static const Color slateLightBg = Color(0xFFF1F5F9);
  static const Color slateMuted = Color(0xFF6B7280);
  static const Color offlineDark = Color(0xFF141414);
  static const Color grayBorderLight = Color(0xFFEAECF0);
  static const Color grayBorderMedium = Color(0xFFD1D5DB);
  static const Color grayBorderDivider = Color(0xFFE5E7EB);
  static const Color grayBgSubtle = Color(0xFFF9FAFB);
  static const Color grayBgLight = Color(0xFFF3F4F6);
  static const Color peachLight = Color(0xFFFFF2E8);
  static const Color peachMedium = Color(0xFFFFEDD5);
  static const Color peachDeep = Color(0xFFFFDFC8);
  static const Color peachBorder = Color(0xFFFFD9C2);
  // Home Promotional Banners tokens (Peach/Orange pastel gradient matching mockup)
  static const Color promoBannerGradientStart = Color(0xFFFFEEDB);
  static const Color promoBannerGradientEnd = Color(0xFFFFDFC8);
  static const Color promoBannerBorder = Color(0xFFFFD4B8);
  static const Color promoBannerIconBadgeBg = Color(0xFFFFFFFF);
  static const Color promoBannerIconShadow = Color(0x14000000);
  static const Color promoBannerIndicatorActive = Color(0xFFFB5B00);
  static const Color promoBannerIndicatorInactive = Color(0xFFD6D3D1);
  static const Color promoBannerAirportDisc = Color(0xFF262626);
  static const Color promoBannerAirportPlane = Color(0xFFFBBF24);
  static const Color promoBannerAirportGridGreen = Color(0xFF34D399);
  static const Color promoBannerAirportGridYellow = Color(0xFFFCD34D);
  static const Color promoBannerChevronBg = Color(0xFFFFFFFF);
  static const Color orangeLightBg = Color(0xFFFFF7ED);
  static const Color orangeSubtleBg = Color(0xFFFFF4EC);
  static const Color orangeAccent = Color(0xFFFF7A00);
  static const Color orangeDarkAccent = Color(0xFFEA580C);
  static const Color orangeVibrant = Color(0xFFFF5722);
  static const Color amberRating = Color(0xFFFF9500);
  static const Color avatarLightBeige = Color(0xFFE2DBD3);
  static const Color buttonSecondaryBeige = Color(0xFFF4F1EA);
  static const Color mapBeige = Color(0xFFF6F3EE);
  static const Color pureBlack = Color(0xFF000000);
  static const Color black38 = Color(0x61000000);
  static const Color errorLightBg = Color(0xFFFFECEC);
  static const Color errorRed = Color(0xFFE53935);
  static const Color darkMarker = Color(0xFF1E1E1E);
  static const Color silverMarker = Color(0xFFC0C0C0);
  static const Color headlightMarker = Color(0xFFFFF9D2);
  static const Color darkMirror = Color(0xFF2C2C2E);
  static const Color taillightMarker = Color(0xFFFF3B30);

  // Drawer & Navigation tokens
  static const Color drawerDark = Color(0xFF161616);
  static const Color drawerCardBorder = Color(0xFF282828);
  static const Color amberWarning = Color(0xFFF59E0B);
  static const Color warning = Color(0xFFF59E0B);
  static const Color grayLight = Color(0xFFF3F4F6);
  static const Color grayText = Color(0xFF8A8A8A);
  static const Color greenSuccess = Color(0xFF16A34A);
  static const Color skyBlue = Color(0xFF0284C7);
  static const Color waveBlue = Color(0xFF00B2FE);

  // Emergency & Safety modal tokens
  static const Color emergencyAlertBg = Color(0xFFFFF7F0);
  static const Color emergencyAlertBorder = Color(0xFFFFD8B2);
  static const Color emergencyAlertText = Color(0xFF7A3500);
  static const Color policeBadgeBg = Color(0xFFEBF5FF);
  static const Color policeBadgeIcon = Color(0xFF1E40AF);
  static const Color sirenLightBg = Color(0xFFFEF2F2);
  static const Color hospitalBadgeBg = Color(0xFFECFDF5);
  static const Color hospitalBadgeIcon = Color(0xFF059669);
  static const Color contactBadgeBg = Color(0xFFF3E8FF);
  static const Color contactBadgeIcon = Color(0xFF7E22CE);
  static const Color safetyCardBg = Color(0xFFF7F8FA);

  // Map Marker Canvas tokens
  static const Color shadowCarCanvas = Color(0x55000000);
  static const Color carRoofGradientStart = Color(0xFF3A3A3C);
  static const Color carRoofGradientMid = Color(0xFF1C1C1E);
  static const Color carRoofGradientEnd = Color(0xFF0D0D0E);
  static const Color carGrilleDark = Color(0xFF111111);
  static const Color windshieldBlueStart = Color(0xFF64D2FF);
  static const Color windshieldBlueMid = Color(0xFF0A2E4C);
  static const Color shadowCanvasMedium = Color(0x44000000);
  static const Color orangeDarkPin = Color(0xFFD64400);
  static const Color pinDarkGradientStart = Color(0xFF333333);
  static const Color shadowCanvasSoft = Color(0x30000000);

  // Map Top-Down Vehicle & Stop Marker tokens
  static const Color topDownEcoBody = Color(0xFF222326);
  static const Color topDownEcoRoof = Color(0xFF141517);
  static const Color topDownEcoWindow = Color(0xFF42444A);
  static const Color topDownConfortBody = Color(0xFFFF6B00);
  static const Color topDownConfortRoof = Color(0xFFE05300);
  static const Color topDownConfortWindow = Color(0xFFFFA266);
  static const Color topDownShadow = Color(0x35000000);
  static const Color topDownWheel = Color(0xFF111111);
  static const Color topDownHeadlight = Color(0xFFFFF9C4);
  static const Color userHaloAura = Color(0x38FF6B00);
  static const Color userHaloShadow = Color(0x22000000);
  static const Color userHaloCore = Color(0xFFFF6B00);
  static const Color transitStopShadow = Color(0x33000000);
  static const Color transitDakarDemDikk = Color(0xFF10B981);
  static const Color transitAftu = Color(0xFF3B82F6);
  static const Color transitBrt = Color(0xFFF59E0B);
  static const Color transitTer = Color(0xFF8B5CF6);

  // Rating Illustration & Avatar tokens
  static const Color avatarCollar = Color(0xFFE64A19);
  static const Color avatarSkin = Color(0xFFA66038);
  static const Color avatarHair = Color(0xFF33180D);
  static const Color avatarBgTop = Color(0xFFFFEAD8);
  static const Color avatarWaveLight = Color(0xFFFF8A3D);
  static const Color badgePeachBorder = Color(0xFFFFEEDD);
  static const Color badgePeachFill = Color(0xFFFFE5D3);
  static const Color avatarCircleBg = Color(0xFFFFE8D6);
  static const Color orangeVibrantGlow = Color(0x66FF5722);
  static const Color orangeVibrantShadow = Color(0x4DFF5722);

  // Consent modal tokens
  static const Color consentButtonDisabled = Color(0xFFFFB59A);

  // Receipt & Help Flow tokens
  static const Color receiptPaidBadgeBg = Color(0xFFD1FAE5);
  static const Color receiptPaidBadgeText = Color(0xFF059669);
  static const Color receiptDeparturePin = Color(0xFF1E293B);
  static const Color receiptArrivalPin = Color(0xFFFB5B00);
  static const Color receiptRouteLine = Color(0xFF1E293B);
  static const Color supportTagBorder = Color(0xFFE5E7EB);

  // Public Transport (TCU) tokens
  static const Color tcuDddGreen = Color(0xFF10B981);
  static const Color tcuAftuBlue = Color(0xFF1D4ED8);
  static const Color tcuBrtOrange = Color(0xFFF59E0B);
  static const Color tcuTerPurple = Color(0xFF6B21A8);
  static const Color tcuTimelineTrack = Color(0xFFD1D5DB);
  static const Color tcuWalkingDot = Color(0xFFEA580C);
  static const Color tcuStopPin = Color(0xFF1E3A8A);
  static const Color tcuStatCardBg = Color(0xFFF4F4F5);
  static const Color tcuDurationGreen = Color(0xFF10B981);
  static const Color tcuFieldBorder = Color(0xFFE5E7EB);

  // Safety Feature Tokens (Innov & Impact Africa Guidelines)
  static const Color safetyScaffoldBg = Color(0xFFF7F8FA);
  static const Color safetyHeroBg = Color(0xFFFB5B00);
  static const Color safetyHeroArc = Color(0xFFFF7A1A);
  static const Color sosOuterRing = Color(0xFFFFD5D8);
  static const Color sosInnerCircle = Color(0xFFE53935);
  static const Color sosAlertBannerBg = Color(0xFFFEE2E2);
  static const Color sosAlertBannerRed = Color(0xFFDC2626);
  static const Color contactAvatarPeachBg = Color(0xFFFFEDE1);
  static const Color contactAvatarPeachText = Color(0xFFC2410C);
  static const Color contactAvatarBlueBg = Color(0xFFE0F2FE);
  static const Color contactAvatarBlueText = Color(0xFF0284C7);
  static const Color contactAvatarYellowBg = Color(0xFFFEF3C7);
  static const Color contactAvatarYellowText = Color(0xFFB45309);
  static const Color contactSquirclePeachBg = Color(0xFFFFF0E6);
  static const Color contactSquircleOrangeIcon = Color(0xFFC2410C);
  static const Color dashedBorderGrey = Color(0xFFD1D5DB);
  static const Color usefulNumberPoliceBlue = Color(0xFF2563EB);
  static const Color usefulNumberPompiersRed = Color(0xFFEF4444);
  static const Color usefulNumberSamuGreen = Color(0xFF10B981);

  // Privacy Feature Tokens (Innov & Impact Africa Guidelines)
  static const Color privacyHeroBg = Color(0xFF3352B8);
  static const Color privacyHeroArc = Color(0xFF4C6EF5);
  static const Color privacyLocationSquircleBg = Color(0xFFEFF6FF);
  static const Color privacyLocationBlueIcon = Color(0xFF2563EB);
  static const Color privacySegmentBg = Color(0xFFF3F4F6);
  static const Color privacyDeleteRed = Color(0xFFDC2626);
  static const Color privacyDeleteLightBg = Color(0xFFFEE2E2);

  // Help Feature Tokens (Innov & Impact Africa Guidelines)
  static const Color helpWhatsAppGreen = Color(0xFF1E9E5A);
  static const Color helpCallBlack = Color(0xFF121212);
  static const Color helpSearchIconGrey = Color(0xFF6B7280);
  static const Color helpFaqTextGrey = Color(0xFF4B5563);
  static const Color helpChevronGrey = Color(0xFF9CA3AF);
  static const Color helpResponseTimeGrey = Color(0xFF6B7280);

  // General & Feature Specific Tokens (Centralized)
  static const Color markerIconBlack = Color(0xFF1E1E22);
  static const Color cancelRed = Color(0xFFDC2626);
  static const Color cancelLightBg = Color(0xFFFEE2E2);
  static const Color textDarkGrey = Color(0xFF18181A);
  static const Color textMutedGrey = Color(0xFF9CA3AF);
  static const Color textBodyGrey = Color(0xFF374151);
  static const Color textLabelGrey = Color(0xFF4B5563);
  static const Color neutralInputBg = Color(0xFFF8FAFC);
  static const Color neutralInputBorder = Color(0xFFE2E8F0);
  static const Color neutralPlaceholder = Color(0xFF94A3B8);
  static const Color neutralIconGrey = Color(0xFF64748B);
  static const Color neutralDivider = Color(0xFFF3F4F6);
  static const Color mapPickerPinOrange = Color(0xFFFF6D1B);
  static const Color blueHighlightBg = Color(0xFFEFF6FF);
  static const Color blueHighlightText = Color(0xFF3B82F6);
  static const Color amberHighlightBg = Color(0xFFFEF3C7);
  static const Color amberHighlightText = Color(0xFFD97706);
  static const Color modalShadow = Color(0x24000000);
  static const Color softGreySurface = Color(0xFFF1F1F4);

  // Modern Service Cards & OuAllonsNousCard Tokens
  /// Fond gris clair moderne pour les conteneurs des cartes de service et de recherche
  static const Color serviceCardBg = Color(0xFFEFF1F4);

  /// Couleur des tirets de route animée
  static const Color roadDashedGrey = Color(0xFFB5B5B5);

  /// Noir profond moderne pour textes et boutons d'action
  static const Color nearBlack = Color(0xFF1C1C1C);

  /// Rouge/orange vif pour l'icône de drapeau d'arrivée
  static const Color flagRedOrange = Color(0xFFFF4825);

  /// Gris clair pour la poignée de glissement (drag handle) des bottom sheets
  static const Color sheetHandleGrey = Color(0xFFDCDCDC);

  /// Bordure très légère pour conteneurs épurés
  static const Color lightBorder = Color(0xFFEEEEEE);

  /// Séparateur subtil pour les listes
  static const Color subtleDivider = Color(0xFFF4F4F4);

  /// Gris sombre pour les icônes de localisation dans les listes de recherche
  /// Couleur grise moderne, pas trop foncée, pour les adresses récentes et l'historique
  static const Color recentTripIconGrey = Color(0xFF8E8E93);
  static const Color darkPinGrey = Color(0xFF8E8E93);

  // Account & Drawer Menu Pastels (Matching Account & Settings Mockups)
  static const Color accountScaffoldBg = Color(0xFFF6F7F9);
  static const Color accountStatBoxBg = Color(0xFFF3F4F6);
  static const Color accountIconGreenBg = Color(0xFFE8F8F0);
  static const Color accountIconGreen = Color(0xFF10B981);
  static const Color accountIconBlueBg = Color(0xFFE5F4FF);
  static const Color accountIconBlue = Color(0xFF0284C7);
  static const Color accountIconAmberBg = Color(0xFFFFF4E5);
  static const Color accountIconAmber = Color(0xFFD97706);
  static const Color accountIconPurpleBg = Color(0xFFF3E8FF);
  static const Color accountIconPurple = Color(0xFF7E22CE);
  static const Color accountIconRedBg = Color(0xFFFFECEC);
  static const Color accountIconRed = Color(0xFFE53935);
  static const Color accountChevronGrey = Color(0xFF9CA3AF);

  // Ride Booking Vehicle Card Tokens
  static const Color rideCardSelectedTint = Color(0xFFFFE5D3);
  static const Color rideCardUnselectedTint = Color(0xFFF1F2F4);
  static const Color rideCardAcBadgeBg = Color(0xFFE5F4FF);
  static const Color rideCardAcBadgeText = Color(0xFF0284C7);

  // Vehicle Dynamic Tint Palette (API car color mapping)
  static const Color vehicleWhite = Color(0xFFFFFFFF);
  static const Color vehicleBlack = Color(0xFF1F2937);
  static const Color vehicleDarkGrey = Color(0xFF4B5563);
  static const Color vehicleGrey = Color(0xFF9CA3AF);
  static const Color vehicleRed = Color(0xFFDC2626);
  static const Color vehicleBurgundy = Color(0xFF991B1B);
  static const Color vehicleBlue = Color(0xFF2563EB);
  static const Color vehicleNavy = Color(0xFF1E3A8A);
  static const Color vehicleCyan = Color(0xFF06B6D4);
  static const Color vehicleYellow = Color(0xFFF59E0B);
  static const Color vehicleGold = Color(0xFFD97706);
  static const Color vehicleGreen = Color(0xFF16A34A);
  static const Color vehicleOlive = Color(0xFF65A30D);
  static const Color vehicleOrange = Color(0xFFEA580C);
  static const Color vehicleBrown = Color(0xFF78350F);
  static const Color vehicleBronze = Color(0xFFB45309);
  static const Color vehicleBeige = Color(0xFFD6C7A1);
  static const Color vehicleMauve = Color(0xFF9333EA);
  static const Color vehiclePink = Color(0xFFEC4899);

  // Additional Neutral, Slate & Surface Tokens (Centralized — no duplicate hexes)
  static const Color slateCharcoal = Color(0xFF111827);
  static const Color slateDarkSecondary = Color(0xFF334155);
  static const Color slateTextSecondary = Color(0xFF475569);
  static const Color slateBorderLight = Color(0xFFCBD5E1);
  static const Color neutralCoolGrey = Color(0xFF8E929B);
  static const Color surfaceOffWhite = Color(0xFFFAFAFA);
  static const Color surfaceLightCool = Color(0xFFF5F5F7);
  static const Color borderCoolGrey = Color(0xFFE2E4E9);
  static const Color surfaceCoolTint = Color(0xFFECEEEF);
  static const Color surfaceCoolDivider = Color(0xFFECEEF2);
  static const Color surfaceLightBlueGrey = Color(0xFFEFF1F5);
  static const Color borderLightCool = Color(0xFFEAEBED);
  static const Color darkPillBg = Color(0xFF1E1F24);
  static const Color charcoalSurface = Color(0xFF2A2A2A);
  static const Color charcoalBorder = Color(0xFF444444);
  static const Color darkGreyText = Color(0xFF555555);
  static const Color lightGreyText = Color(0xFFCCCCCC);

  // Additional Semantic, Status & Onboarding Tokens
  static const Color greenVibrant = Color(0xFF22C55E);
  static const Color callGreen = Color(0xFF28B446);
  static const Color greenDarkSuccess = Color(0xFF15803D);
  static const Color greenSoftBg = Color(0xFFDCFCE7);
  static const Color greenTintBg = Color(0xFFF0FDF4);
  static const Color greenSoftBorder = Color(0xFFA7F3D0);
  static const Color amberSoftBorder = Color(0xFFFDE68A);
  static const Color redSoftAccent = Color(0xFFF87171);
  static const Color blueSkyLight = Color(0xFF93C5FD);
  static const Color primaryGlow25 = Color(0x40FB5B00);
  static const Color deliveryTrackerGradientStart = Color(0xFFFF7426);
  static const Color deliveryTrackerActionBorder = Color(0xFFF0F1F3);
  static const Color onboardingCreamBg = Color(0xFFFDF8F0);

  // Additional TCU / Transit & Map Canvas Tokens
  static const Color tcuSecondaryBlue = Color(0xFF0D47A1);
  static const Color tcuPrimaryOrange = Color(0xFFD95C18);
  static const Color tcuDeepOrange = Color(0xFFE65100);
  static const Color mapTerrainBeige = Color(0xFFEBE6DC);
  static const Color mapOceanBlue = Color(0xFFC7DEEB);
  static const Color mapParkGreen = Color(0xFFD7E5D5);
  static const Color mapRoadBeige = Color(0xFFDED9CD);
  static const Color tcuMapDarkCard = Color(0xFF1B2330);
  static const Color tcuNavBlue = Color(0xFF2B66FF);
  static const Color tcuNavBlueHalo = Color(0x332B66FF);
  static const Color tcuNavBlueStroke = Color(0xFF274C9E);

  // In-App Call & Dark Card Tokens
  static const Color callDarkBg = Color(0xFF14171A);
  static const Color callDarkWarmGlow = Color(0xFF2A2018);
  static const Color callDarkBottom = Color(0xFF0D0F12);
  static const Color callControlDarkBg = Color(0xFF2C2F33);
  static const Color callCardDarkBg = Color(0xFF1E2124);
  static const Color darkBadgeGradientStart = Color(0xFF3D414D);
  static const Color darkBadgeGradientEnd = Color(0xFF262830);
  static const Color darkBadgeBorder = Color(0xFF1E2026);
  static const Color claimsCardGradientStart = Color(0xFF222632);
  static const Color claimsCardGradientEnd = Color(0xFF161822);
  static const Color claimsCardOverlay = Color(0xE6262C38);
  static const Color claimsCardBorder = Color(0xFF3B4455);
  static const Color claimsCardIconBg = Color(0xFF1E2633);
  static const Color claimsCardFooterBg = Color(0xFF1B1E28);
  static const Color claimsCardGlowStart = Color(0x59333B4A);
  static const Color claimsCardGlowEnd = Color(0x001E232E);

  // Additional Translucent Black/White & Shadow Tokens
  static const Color shadowUltraFaint = Color(0x04000000);
  static const Color shadowMicroBlack = Color(0x05000000);
  static const Color shadowVerySoftBlack = Color(0x0A000000);
  static const Color shadowBlack10 = Color(0x1A000000);
  static const Color shadowBlack15 = Color(0x25000000);
  static const Color shadowBlack16 = Color(0x28000000);
  static const Color black26 = Color(0x42000000);
  static const Color modalBarrierDark = Color(0x73000000);
  static const Color black54 = Color(0x8A000000);
  static const Color black87 = Color(0xDD000000);
  static const Color white24 = Color(0x3DFFFFFF);

  // Standard Material Shades (only hexes not already defined above)
  static const Color grey100 = Color(0xFFF5F5F5);
  static const Color grey300 = Color(0xFFE0E0E0);
  static const Color grey500 = Color(0xFF9E9E9E);
  static const Color grey700 = Color(0xFF616161);
  static const Color green50 = Color(0xFFE8F5E9);
  static const Color green300 = Color(0xFF81C784);
  static const Color green700 = Color(0xFF388E3C);
  static const Color orange50 = Color(0xFFFFF3E0);
  static const Color orange200 = Color(0xFFFFCC80);
  static const Color orange300 = Color(0xFFFFB74D);
  static const Color orange700 = Color(0xFFF57C00);
  static const Color orange800 = Color(0xFFEF6C00);
  static const Color materialBlue = Color(0xFF2196F3);
  static const Color blue50 = Color(0xFFE3F2FD);
  static const Color blue200 = Color(0xFF90CAF9);
  static const Color blue700 = Color(0xFF1976D2);
  static const Color materialRed = Color(0xFFF44336);
  static const Color materialRedAccent = Color(0xFFFF5252);
  static const Color materialAmber = Color(0xFFFFC107);

  // Delivery Driver Card Palette (#FFFFFF, #FB5B00, #FFB800, #22C55E)
  static const Color deliveryDriverCardBorder = Color(0xFFF3F4F6);
  static const Color deliveryDriverCardShadow = Color(0x0D000000);
  static const Color deliveryDriverCallBorder = Color(0xFFFFE4D4);
  static const Color deliveryDriverCallBg = Color(0xFFFFF9F5);
  static const Color deliveryDriverOnlineGreen = Color(0xFF22C55E);
  static const Color deliveryDriverStarActive = Color(0xFFFFB800);
  static const Color deliveryDriverStarInactive = Color(0xFFE5E7EB);
  static const Color deliveryDriverRatingBadgeBg = Color(0xFFFFF6E0);
  static const Color deliveryDriverRatingBadgeText = Color(0xFFD97706);
}

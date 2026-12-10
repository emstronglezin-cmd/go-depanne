import 'dart:io' show Platform;

/// Configuration produit. Les montants réellement encaissés sont recalculés
/// côté serveur Supabase : ces constantes ne servent que d'affichage de repli.
class AppConfig {
  static const appName = 'Go Dépanne';
  static const tagline = 'Un dépanneur vérifié, près de chez vous.';
  static const supportEmail = 'support@godepanne.bf';
  static const countryCode = 'BF';
  static const currency = 'XOF';
  static const phonePrefix = '+226';
  static const defaultCity = 'Ouagadougou';
  static const defaultLat = 12.3714277;
  static const defaultLng = -1.5196603;
  static const functionsRegion = 'europe-west1';

  /// Vrai sur iOS/iPadOS : la distribution passe par l'App Store, dont les
  /// règles interdisent de vendre un avantage numérique hors achat intégré.
  static bool get isIos => Platform.isIOS;

  static const androidPackage = 'com.godepanne.app';
  static const iosBundleId = 'com.godepanne.app';

  static const commissionRate = 0.05;
  static const premiumCommissionRate = 0.03;
  static const premiumPrice = 5000;
  static const boostPrice = 2000;
  static const boostDays = 7;
  static const premiumDays = 30;
  static const minPayment = 100;
  static const maxZoneKm = 80.0;
  static const debtLimit = 15000;

  static const cguVersion = '2026-11-26';
  static const cguDateLabel = '26 novembre 2026';

  static const playPremiumProduct = 'godepanne_premium_monthly';
  static const playBoostProduct = 'godepanne_boost_7d';

  /// Vide tant que le build n’a pas reçu --dart-define=MAPS_API_KEY=...
  /// Sans clé, l’application affiche la liste : pas de dialogue Google Play.
  static const mapsApiKey = String.fromEnvironment('MAPS_API_KEY');
  static bool get hasMapsKey => mapsApiKey.isNotEmpty;
}

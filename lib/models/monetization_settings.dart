import '../core/app_config.dart';
import '../core/rows.dart';

class MonetizationSettings {
  const MonetizationSettings({
    this.commissionRate = AppConfig.commissionRate,
    this.premiumCommissionRate = AppConfig.premiumCommissionRate,
    this.premiumPrice = AppConfig.premiumPrice,
    this.boostPrice = AppConfig.boostPrice,
    this.boostDays = AppConfig.boostDays,
    this.premiumDays = AppConfig.premiumDays,
    this.debtLimit = AppConfig.debtLimit,
    this.allowInAppDigitalSaspay = false,
    this.premiumEnabled = true,
    this.boostEnabled = true,
    this.storeIapEnabled = false,
    this.allowPartialCommissionSettlement = true,
    this.premiumBenefits = const [
      'Commission réduite sur chaque intervention terminée (taux configurable côté serveur)',
      'Badge Premium visible par les clients sur votre profil',
      'Priorité d’affichage dans votre zone d’intervention',
    ],
    this.boostBenefits = const [
      'Mise en avant en tête de liste des dépanneurs disponibles',
      'Badge Mis en avant visible pendant toute la durée du pack',
      'Suivi horodaté d’activation et d’expiration',
    ],
    this.cguVersion = AppConfig.cguVersion,
    this.cguUpdatedAt,
  });

  final double commissionRate;
  final double premiumCommissionRate;
  final int premiumPrice;
  final int boostPrice;
  final int boostDays;
  final int premiumDays;
  final int debtLimit;
  final bool allowInAppDigitalSaspay;
  final bool premiumEnabled;
  final bool boostEnabled;
  final bool storeIapEnabled;
  final bool allowPartialCommissionSettlement;
  final List<String> premiumBenefits;
  final List<String> boostBenefits;
  final String cguVersion;
  final DateTime? cguUpdatedAt;

  factory MonetizationSettings.fromRow(Map<String, dynamic>? data) {
    return MonetizationSettings.fromMap(data);
  }

  factory MonetizationSettings.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return const MonetizationSettings();
    final rawPrem = data['premium_benefits'] ?? data['premiumBenefits'];
    final rawBoost = data['boost_benefits'] ?? data['boostBenefits'];
    return MonetizationSettings(
      commissionRate:
          doubleOf(data['commission_rate'] ?? data['commissionRate']) ??
              AppConfig.commissionRate,
      premiumCommissionRate: doubleOf(
            data['premium_commission_rate'] ?? data['premiumCommissionRate'],
          ) ??
          AppConfig.premiumCommissionRate,
      premiumPrice: intOf(data['premium_price'] ?? data['premiumPrice'],
          AppConfig.premiumPrice),
      boostPrice: intOf(
          data['boost_price'] ?? data['boostPrice'], AppConfig.boostPrice),
      boostDays:
          intOf(data['boost_days'] ?? data['boostDays'], AppConfig.boostDays),
      premiumDays: intOf(
          data['premium_days'] ?? data['premiumDays'], AppConfig.premiumDays),
      debtLimit:
          intOf(data['debt_limit'] ?? data['debtLimit'], AppConfig.debtLimit),
      allowInAppDigitalSaspay: boolOf(data['allow_in_app_digital_saspay'] ??
          data['allowInAppDigitalSaspay']),
      premiumEnabled:
          (data['premium_enabled'] ?? data['premiumEnabled']) != false,
      boostEnabled: (data['boost_enabled'] ?? data['boostEnabled']) != false,
      storeIapEnabled:
          boolOf(data['store_iap_enabled'] ?? data['storeIapEnabled']),
      allowPartialCommissionSettlement:
          (data['allow_partial_commission_settlement'] ??
                  data['allowPartialCommissionSettlement']) !=
              false,
      premiumBenefits: rawPrem is List && rawPrem.isNotEmpty
          ? rawPrem.map((e) => e.toString()).toList()
          : const MonetizationSettings().premiumBenefits,
      boostBenefits: rawBoost is List && rawBoost.isNotEmpty
          ? rawBoost.map((e) => e.toString()).toList()
          : const MonetizationSettings().boostBenefits,
      cguVersion: (data['cgu_version'] ?? data['cguVersion']) as String? ??
          AppConfig.cguVersion,
      cguUpdatedAt: dateOf(data['cgu_updated_at'] ?? data['cguUpdatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
        'commission_rate': commissionRate,
        'premium_commission_rate': premiumCommissionRate,
        'premium_price': premiumPrice,
        'boost_price': boostPrice,
        'boost_days': boostDays,
        'premium_days': premiumDays,
        'debt_limit': debtLimit,
        'allow_in_app_digital_saspay': allowInAppDigitalSaspay,
        'premium_enabled': premiumEnabled,
        'boost_enabled': boostEnabled,
        'store_iap_enabled': storeIapEnabled,
        'allow_partial_commission_settlement': allowPartialCommissionSettlement,
        'premium_benefits': premiumBenefits,
        'boost_benefits': boostBenefits,
        'cgu_version': cguVersion,
      };
}

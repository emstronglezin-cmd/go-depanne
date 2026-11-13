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
  });

  final double commissionRate;
  final double premiumCommissionRate;
  final int premiumPrice;
  final int boostPrice;
  final int boostDays;
  final int premiumDays;
  final int debtLimit;
  final bool allowInAppDigitalSaspay;

  factory MonetizationSettings.fromRow(Map<String, dynamic>? data) {
    return MonetizationSettings.fromMap(data);
  }

  factory MonetizationSettings.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return const MonetizationSettings();
    return MonetizationSettings(
      commissionRate: doubleOf(data['commission_rate'] ?? data['commissionRate']) ??
          AppConfig.commissionRate,
      premiumCommissionRate: doubleOf(
            data['premium_commission_rate'] ?? data['premiumCommissionRate'],
          ) ??
          AppConfig.premiumCommissionRate,
      premiumPrice: intOf(data['premium_price'] ?? data['premiumPrice'], AppConfig.premiumPrice),
      boostPrice: intOf(data['boost_price'] ?? data['boostPrice'], AppConfig.boostPrice),
      boostDays: intOf(data['boost_days'] ?? data['boostDays'], AppConfig.boostDays),
      premiumDays: intOf(data['premium_days'] ?? data['premiumDays'], AppConfig.premiumDays),
      debtLimit: intOf(data['debt_limit'] ?? data['debtLimit'], AppConfig.debtLimit),
      allowInAppDigitalSaspay:
          boolOf(data['allow_in_app_digital_saspay'] ?? data['allowInAppDigitalSaspay']),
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
      };
}

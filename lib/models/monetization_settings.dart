import 'package:cloud_firestore/cloud_firestore.dart';
import '../core/app_config.dart';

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

  factory MonetizationSettings.fromDoc(
    DocumentSnapshot<Map<String, dynamic>>? doc,
  ) {
    return MonetizationSettings.fromMap(doc?.data());
  }

  factory MonetizationSettings.fromMap(Map<String, dynamic>? data) {
    if (data == null || data.isEmpty) return const MonetizationSettings();
    return MonetizationSettings(
      commissionRate: (data['commissionRate'] as num?)?.toDouble() ??
          AppConfig.commissionRate,
      premiumCommissionRate:
          (data['premiumCommissionRate'] as num?)?.toDouble() ??
              AppConfig.premiumCommissionRate,
      premiumPrice:
          (data['premiumPrice'] as num?)?.toInt() ?? AppConfig.premiumPrice,
      boostPrice: (data['boostPrice'] as num?)?.toInt() ?? AppConfig.boostPrice,
      boostDays: (data['boostDays'] as num?)?.toInt() ?? AppConfig.boostDays,
      premiumDays:
          (data['premiumDays'] as num?)?.toInt() ?? AppConfig.premiumDays,
      debtLimit: (data['debtLimit'] as num?)?.toInt() ?? AppConfig.debtLimit,
      allowInAppDigitalSaspay: data['allowInAppDigitalSaspay'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
        'commissionRate': commissionRate,
        'premiumCommissionRate': premiumCommissionRate,
        'premiumPrice': premiumPrice,
        'boostPrice': boostPrice,
        'boostDays': boostDays,
        'premiumDays': premiumDays,
        'debtLimit': debtLimit,
        'allowInAppDigitalSaspay': allowInAppDigitalSaspay,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

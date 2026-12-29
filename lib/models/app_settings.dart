import '../core/rows.dart';

/// Réglages globaux de l'application (table `app_settings`, ligne unique `app`).
///
/// Le mode maintenance n'est **pas** une frontière de sécurité : les règles
/// RLS du serveur restent la seule frontière. Côté client, c'est uniquement
/// un écran informatif, alimenté par une ligne que seul le serveur peut
/// modifier (RPC `set_maintenance`, réservé admin avec double authentification).
class AppSettings {
  const AppSettings({
    this.maintenanceEnabled = false,
    this.maintenanceMessage = '',
    this.updatedAt,
  });

  final bool maintenanceEnabled;
  final String maintenanceMessage;
  final DateTime? updatedAt;

  /// État par défaut : maintenance inactive.
  static const AppSettings off = AppSettings();

  factory AppSettings.fromRow(Map<String, dynamic> data) {
    return AppSettings(
      maintenanceEnabled: boolOf(data['maintenance_enabled']),
      maintenanceMessage:
          ((data['maintenance_message'] as String?) ?? '').trim(),
      updatedAt: dateOf(data['updated_at']),
    );
  }
}

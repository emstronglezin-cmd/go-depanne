import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/app_env.dart';
import 'package:go_depanne/core/app_exception.dart';
import 'package:go_depanne/core/backend_gate.dart';
import 'package:go_depanne/core/local_backend_scope.dart';
import 'package:go_depanne/core/pending_actions.dart';
import 'package:go_depanne/features/settings/backend_unavailable_page.dart';
import 'package:go_depanne/services/admin_service.dart';
import 'package:go_depanne/services/auth_service.dart';
import 'package:go_depanne/services/functions_client.dart';
import 'package:go_depanne/services/mission_service.dart';
import 'package:go_depanne/services/technician_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Vérifie la règle centrale du lot 1 : en production, un backend injoignable
/// ne doit jamais produire de données locales ni de succès simulé.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BackendGate.reset();
    LocalBackendScope.uninstall();
    LocalBackendScope.env = AppEnv.production;
  });

  tearDown(() {
    LocalBackendScope.uninstall();
    LocalBackendScope.debugEndTest();
    BackendGate.reset();
  });

  test('installer le backend local est impossible en production', () async {
    expect(LocalBackendScope.isInstalled, isFalse);
    await expectLater(
      LocalBackendScope.install(),
      throwsA(isA<ConfigError>()),
    );
    expect(LocalBackendScope.isInstalled, isFalse);
  });

  test('FunctionsClient lève au lieu de retourner des données locales',
      () async {
    final client = FunctionsClient();
    for (final operation in SensitiveOperations.blocked) {
      await expectLater(
        client.call(operation, const {'missionId': 'x'}),
        throwsA(isA<AppException>()),
        reason: '$operation ne doit jamais réussir hors ligne en production',
      );
    }
  });

  test('les services ne fabriquent pas de données locales', () async {
    final mission = MissionService();
    final auth = AuthService();
    final tech = TechnicianService();
    final admin = AdminService();

    expect(LocalBackendScope.isInstalled, isFalse);
    expect(auth.currentUid, isNull,
        reason: 'aucune session locale ne doit exister en production');

    // Aucune donnée locale : le service refuse de répondre plutôt que
    // d'inventer une liste vide ou un succès.
    // L'échec est immédiat (pas de flux vide silencieux).
    expect(
      () => mission.watchClient('uid-inconnu'),
      throwsA(isA<AppException>()),
      reason: 'aucun repli local sur les missions',
    );

    await expectLater(
      tech.setAvailability('uid', true),
      throwsA(isA<AppException>()),
      reason:
          'un dépanneur hors ligne ne doit pas croire sa disponibilité enregistrée',
    );
    expect(admin, isNotNull);
  });

  test('seules les actions non sensibles peuvent être mises en file', () {
    final queue = PendingActionsQueue();
    expect(
      queue.enqueue(
        kind: PendingActionKind.missionMessage,
        operation: 'sendMessage',
        payload: const {'missionId': 'm1'},
      ).operation,
      'sendMessage',
    );
    for (final blocked in const [
      'createPayment',
      'respondToMission',
      'submitKycDossier',
      'deleteMyAccount',
      'setUserBlocked',
      'updateMissionStatus',
    ]) {
      expect(
        () => queue.enqueue(kind: PendingActionKind.other, operation: blocked),
        throwsA(isA<StateError>()),
        reason: '$blocked ne doit jamais être mis en attente',
      );
    }
    expect(queue.length, 1);
  });

  test('la file d’attente respecte sa capacité', () {
    final queue = PendingActionsQueue();
    for (var i = 0; i < PendingActionsQueue.maxEntries; i++) {
      queue.enqueue(kind: PendingActionKind.locationPing, operation: 'ping');
    }
    expect(
      () => queue.enqueue(
          kind: PendingActionKind.locationPing, operation: 'ping'),
      throwsA(isA<StateError>()),
    );
  });

  test('la relance du serveur échoue proprement hors ligne', () async {
    BackendGate.markUnavailable('réseau coupé');
    final ok = await retrySupabaseStartup();
    expect(ok, isFalse);
    expect(BackendGate.ready, isFalse);
    expect(BackendGate.userMessage, contains('ne répond pas'));
  });

  test('le diagnostic ne fuit pas en production', () {
    BackendGate.markUnavailable('clé invalide : sb_secret_xyz');
    expect(BackendGate.failure, contains('sb_secret_xyz'));
    expect(BackendGate.userMessage, isNot(contains('sb_secret_xyz')));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/app_config.dart';
import 'package:go_depanne/core/app_exception.dart';
import 'package:go_depanne/models/monetization_settings.dart';
import 'package:go_depanne/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStore.instance.reset();
    await LocalStore.instance.load();
  });

  test('cycle complet KYC recto/verso et revue admin', () async {
    final store = LocalStore.instance;

    await store.registerEmail(
      name: 'Moussa Kaboré',
      email: 'moussa.tech@example.com',
      password: 'Motdepasse1',
      phone: '70112233',
      role: 'technician',
      city: 'Ouagadougou',
      services: const ['plomberie'],
      indicativePrice: 5000,
      bio: 'Plombier Ouaga 2000',
    );
    final techId = store.sessionUid!;
    expect(store.technician(techId)?.verificationStatus, 'not_submitted');
    expect(store.technician(techId)?.canSubmitKyc, isFalse);

    // Recto seul -> incomplet, soumission impossible
    await store.call('saveKycDraftSide', {
      'side': 'front',
      'path': 'kyc/$techId/front_1.jpg',
      'docType': 'cnib',
      'mime': 'image/jpeg',
      'size': 123456,
    });
    expect(store.technician(techId)?.verificationStatus, 'incomplete');
    expect(store.technician(techId)?.hasBothSides, isFalse);
    await expectLater(
      () => store.call('submitKycDossier', {'docType': 'cnib'}),
      throwsA(isA<AppException>()),
    );

    // Ajout verso -> soumission possible
    await store.call('saveKycDraftSide', {
      'side': 'back',
      'path': 'kyc/$techId/back_1.jpg',
      'docType': 'cnib',
      'mime': 'image/jpeg',
      'size': 223456,
    });
    expect(store.technician(techId)?.hasBothSides, isTrue);
    expect(store.technician(techId)?.canSubmitKyc, isTrue);

    await store.call('submitKycDossier', {'docType': 'cnib'});
    expect(store.technician(techId)?.verificationStatus, 'pending');
    await store.signOut();

    // Admin allowlisté réclame l’accès, passe en analyse, demande resoumission puis valide
    await store.registerEmail(
      name: 'Admin GoDepanne',
      email: 'lezinemmanuel12@gmail.com',
      password: 'Motdepasse1',
      phone: '70998877',
      role: 'client',
      city: 'Ouagadougou',
      services: const [],
      indicativePrice: 5000,
      bio: '',
    );
    await store.call('claimAdmin', {});
    await store.call('startKycReview', {'uid': techId});
    expect(store.technician(techId)?.verificationStatus, 'under_review');

    await store.call('reviewKycDossier', {
      'uid': techId,
      'decision': 'resubmission_required',
      'note': 'Verso flou, reprenez la photo.',
    });
    expect(
        store.technician(techId)?.verificationStatus, 'resubmission_required');
    expect(store.technician(techId)?.verified, isFalse);

    // Technicien resoumet, Admin valide
    await store.signInEmail('moussa.tech@example.com', 'Motdepasse1');
    await store.call('saveKycDraftSide', {
      'side': 'back',
      'path': 'kyc/$techId/back_2.jpg',
      'docType': 'cnib',
      'mime': 'image/jpeg',
      'size': 250000,
    });
    await store.call('submitKycDossier', {'docType': 'cnib'});
    await store.signInEmail('lezinemmanuel12@gmail.com', 'Motdepasse1');
    await store.call('reviewKycDossier', {
      'uid': techId,
      'decision': 'approved',
    });
    expect(store.technician(techId)?.verified, isTrue);
    expect(store.technician(techId)?.verificationStatus, 'approved');
    expect(store.kycReviews(techId).length, 3);
  });

  test(
      'commissions 5%/3%, plafond, règlement partiel, litige et portail web store-safe',
      () async {
    final store = LocalStore.instance;

    // Client + Technicien validé
    await store.registerEmail(
      name: 'Client Test',
      email: 'client.test@example.com',
      password: 'Motdepasse1',
      phone: '70123456',
      role: 'client',
      city: 'Ouagadougou',
      services: const [],
      indicativePrice: 5000,
      bio: '',
    );
    final clientId = store.sessionUid!;
    await store.signOut();

    await store.registerEmail(
      name: 'Tech Test',
      email: 'tech.test@example.com',
      password: 'Motdepasse1',
      phone: '76123456',
      role: 'technician',
      city: 'Ouagadougou',
      services: const ['electricite'],
      indicativePrice: 10000,
      bio: 'Électricien',
    );
    final techId = store.sessionUid!;
    await store.mergeTechnician(techId, {
      'verified': true,
      'available': true,
      'lat': AppConfig.defaultLat,
      'lng': AppConfig.defaultLng,
    });

    // Pack numérique bloqué sur mobile lorsque allowInAppDigitalSaspay == false
    await expectLater(
      () => store.call('createPayment', {
        'kind': 'subscription',
        'channel': 'checkout',
        'source': 'mobile',
      }),
      throwsA(isA<AppException>()),
    );

    // Autorisé depuis le portail web -> passe la commission à 3 %
    final subPay = await store.call('createPayment', {
      'kind': 'subscription',
      'channel': 'checkout',
      'source': 'web_portal',
    });
    await store.call('verifyPayment', {'paymentId': subPay['paymentId']});
    expect(store.technician(techId)?.isPremium, isTrue);
    expect(store.entitlements(techId).length, 1);

    // Mission espèces 20 000 F CFA -> commission 3 % = 600 F CFA
    final missionId = await store.createMission(
      clientId: clientId,
      clientName: 'Client Test',
      serviceType: 'electricite',
      description: 'Coupure générale sur tableau triphasé.',
      address: 'Zogona',
      city: 'Ouagadougou',
      lat: AppConfig.defaultLat,
      lng: AppConfig.defaultLng,
      indicativePrice: 20000,
    );
    await store.call('respondToMission', {
      'missionId': missionId,
      'accept': true,
      'agreedPrice': 20000,
    });
    await store.call(
        'updateMissionStatus', {'missionId': missionId, 'status': 'en_route'});
    await store.call('updateMissionStatus',
        {'missionId': missionId, 'status': 'in_progress'});
    await store.call(
        'updateMissionStatus', {'missionId': missionId, 'status': 'completed'});
    final cash =
        await store.call('declareCashPayment', {'missionId': missionId});
    expect(cash['commissionAmount'], 600);
    expect(store.technician(techId)?.commissionDue, 600);

    // Règlement partiel de 400 F CFA -> reste 200 F CFA
    final settlePay = await store.call('createPayment', {
      'kind': 'commission_settlement',
      'channel': 'checkout',
      'amount': 400,
      'source': 'mobile',
    });
    await store.call('verifyPayment', {'paymentId': settlePay['paymentId']});
    expect(store.technician(techId)?.commissionDue, 200);

    // Litige ouvert par le technicien et résolu par l’admin avec -200 F CFA
    final disp = await store.call('openCommissionDispute', {
      'missionId': missionId,
      'reason': 'Montant réel encaissé différent après geste commercial.',
      'claimedAmount': 15000,
    });
    await store.signOut();
    await store.registerEmail(
      name: 'Admin',
      email: 'lezinemmanuel12@gmail.com',
      password: 'Motdepasse1',
      phone: '70998877',
      role: 'client',
      city: 'Ouagadougou',
      services: const [],
      indicativePrice: 5000,
      bio: '',
    );
    await store.call('claimAdmin', {});
    await store.call('resolveCommissionDispute', {
      'disputeId': disp['disputeId'],
      'status': 'resolved_adjusted',
      'adjustmentDelta': -200,
      'note': 'Ajustement accordé.',
    });
    expect(store.technician(techId)?.commissionDue, 0);
    expect(
        store
            .ledger(technicianId: techId)
            .any((e) => e.eventType == 'correction_credit'),
        isTrue);

    // Paramètres personnalisés sauvegardés
    await store.saveSettings(const MonetizationSettings(
      commissionRate: 0.05,
      premiumCommissionRate: 0.03,
      cguVersion: '2026-12-01',
    ));
    expect(store.settings().cguVersion, '2026-12-01');
  });
}

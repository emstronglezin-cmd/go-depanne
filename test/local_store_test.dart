import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/core/app_config.dart';
import 'package:go_depanne/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('aucun profil fictif, le chat lie client et dépanneur', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore.instance;
    await store.load();
    expect(store.users(), isEmpty);
    expect(store.missions(), isEmpty);

    await store.registerEmail(
      name: 'Awa Sawadogo',
      email: 'awa.reelle@example.com',
      password: 'Motdepasse1',
      phone: '70112233',
      role: 'client',
      city: 'Ouagadougou',
      services: const [],
      indicativePrice: 5000,
      bio: '',
    );
    final clientId = store.sessionUid!;
    final missionId = await store.createMission(
      clientId: clientId,
      clientName: 'Awa Sawadogo',
      serviceType: 'electricite',
      description: 'Le disjoncteur du salon saute.',
      address: 'Gounghin',
      city: 'Ouagadougou',
      lat: AppConfig.defaultLat,
      lng: AppConfig.defaultLng,
      indicativePrice: 5000,
    );
    await store.signOut();

    await store.registerEmail(
      name: 'Issa Ouédraogo',
      email: 'issa.reel@example.com',
      password: 'Motdepasse1',
      phone: '76001122',
      role: 'technician',
      city: 'Ouagadougou',
      services: const ['electricite'],
      indicativePrice: 5000,
      bio: 'Tableaux et prises.',
    );
    final techId = store.sessionUid!;
    await store.mergeTechnician(techId, {
      'verified': true,
      'available': true,
      'lat': AppConfig.defaultLat,
      'lng': AppConfig.defaultLng,
    });
    final accepted = await store.call('respondToMission', {
      'missionId': missionId,
      'accept': true,
      'agreedPrice': 5500,
    });
    expect(accepted['status'], 'accepted');
    await store.sendMessage(
      missionId: missionId,
      senderId: techId,
      text: 'Je suis en route.',
    );
    expect(store.messages(missionId).last.text, 'Je suis en route.');
    expect(store.oneMission(missionId)?.clientId, clientId);
    expect(store.oneMission(missionId)?.technicianId, techId);
    expect(store.users().length, 2);
  });
}

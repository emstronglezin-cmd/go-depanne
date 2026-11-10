import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('le téléphone accepte une mission sans Firebase', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore.instance;
    await store.load();
    await store.signInEmail(DemoAccess.technicianEmail, DemoAccess.password);
    expect(store.sessionUid, 'demo-tech');
    expect(store.availableTechnicians(), isNotEmpty);

    final result = await store.call('respondToMission', {
      'missionId': 'demo-mission',
      'accept': true,
      'agreedPrice': 5500,
    });
    expect(result['status'], 'accepted');
    expect(store.oneMission('demo-mission')?.technicianId, 'demo-tech');
    expect(store.oneMission('demo-mission')?.agreedPrice, 5500);
  });
}

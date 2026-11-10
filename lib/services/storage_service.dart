import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../core/app_exception.dart';
import '../core/firebase_gate.dart';

class StorageService {
  StorageService({FirebaseStorage? storage, ImagePicker? picker})
      : _storageOverride = storage,
        _picker = picker ?? ImagePicker();

  final FirebaseStorage? _storageOverride;
  final ImagePicker _picker;

  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  Future<XFile?> pickImage({bool camera = false}) {
    return _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 72,
      maxWidth: 1600,
    );
  }

  Future<String> uploadAvatar(String uid, XFile file) async {
    if (!FirebaseGate.ready) return file.path;
    final ref = _storage.ref('avatars/$uid.jpg');
    await _put(ref, file);
    return ref.getDownloadURL();
  }

  Future<String> uploadIssuePhoto(String missionId, XFile file) async {
    if (!FirebaseGate.ready) return file.path;
    final ref = _storage.ref('missions/$missionId/issue.jpg');
    await _put(ref, file);
    return ref.getDownloadURL();
  }

  Future<String> uploadIdentity(String uid, XFile file) async {
    if (!FirebaseGate.ready) return file.path;
    final ref = _storage.ref('kyc/$uid/identity.jpg');
    await _put(ref, file);
    return ref.fullPath;
  }

  Future<String> downloadUrl(String path) {
    if (!FirebaseGate.ready || path.startsWith('/') || path.startsWith('file:')) {
      return Future<String>.value(path);
    }
    return _storage.ref(path).getDownloadURL();
  }

  Future<void> _put(Reference ref, XFile file) async {
    try {
      await ref.putFile(
        File(file.path),
        SettableMetadata(contentType: 'image/jpeg'),
      );
    } on FirebaseException catch (e) {
      throw AppException(e.message ?? 'Envoi de la photo impossible.');
    }
  }
}

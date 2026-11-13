import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';

class StorageService {
  StorageService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  SupabaseClient get _db => Supabase.instance.client;

  Future<XFile?> pickImage({bool camera = false}) async {
    try {
      return await _picker.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 72,
        maxWidth: 1600,
      );
    } on PlatformException {
      throw AppException(
        camera
            ? 'La caméra n’est pas autorisée. Autorisez-la dans les réglages du téléphone.'
            : 'La galerie n’est pas autorisée. Autorisez les photos dans les réglages du téléphone.',
      );
    }
  }

  Future<String> uploadAvatar(String uid, XFile file) async {
    if (!BackendGate.ready) return file.path;
    final path = '$uid/avatar.jpg';
    await _put('avatars', path, file);
    return _db.storage.from('avatars').getPublicUrl(path);
  }

  Future<String> uploadIssuePhoto(String missionId, XFile file) async {
    if (!BackendGate.ready) return file.path;
    final path = '$missionId/issue.jpg';
    await _put('issues', path, file);
    return 'issues/$path';
  }

  Future<String> uploadIdentity(String uid, XFile file) async {
    if (!BackendGate.ready) return file.path;
    final path = '$uid/identity.jpg';
    await _put('kyc', path, file);
    return 'kyc/$path';
  }

  Future<String> downloadUrl(String path) async {
    if (!BackendGate.ready || path.startsWith('/') || path.startsWith('file:') || path.startsWith('http')) {
      return path;
    }
    if (path.startsWith('kyc/')) {
      return _db.storage.from('kyc').createSignedUrl(path.substring(4), 60 * 10);
    }
    if (path.startsWith('issues/')) {
      return _db.storage.from('issues').createSignedUrl(path.substring(7), 60 * 10);
    }
    return path;
  }

  Future<void> _put(String bucket, String path, XFile file) async {
    try {
      final bytes = await file.readAsBytes();
      if (bytes.length < 32) {
        throw AppException('Cette image est vide ou illisible.');
      }
      if (bytes.length > 8 * 1024 * 1024) {
        throw AppException('Image trop lourde. Choisissez une photo plus petite.');
      }
      await _db.storage.from(bucket).uploadBinary(
            path,
            bytes,
            fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
          );
    } on StorageException catch (e) {
      throw AppException(e.message);
    }
  }
}

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_exception.dart';
import '../core/backend_gate.dart';
import '../core/local_backend_scope.dart';

class KycUploadResult {
  const KycUploadResult({
    required this.path,
    required this.mime,
    required this.sizeBytes,
  });

  final String path;
  final String mime;
  final int sizeBytes;
}

class StorageService {
  StorageService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  SupabaseClient get _db => Supabase.instance.client;

  Future<XFile?> pickImage({bool camera = false}) async {
    try {
      return await _picker.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 80,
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

  /// Vrai si les fichiers doivent réellement partir vers Supabase Storage.
  bool get _remote => BackendGate.ready && !LocalBackendScope.isInstalled;

  Future<String> uploadAvatar(String uid, XFile file) async {
    if (!_remote) {
      if (LocalBackendScope.isInstalled) return file.path;
      throw AppException('Serveur indisponible : la photo ne peut pas être envoyée.');
    }
    final path = '$uid/avatar.jpg';
    await _put('avatars', path, file);
    return _db.storage.from('avatars').getPublicUrl(path);
  }

  Future<String> uploadIssuePhoto(String missionId, XFile file) async {
    if (!_remote) {
      if (LocalBackendScope.isInstalled) return file.path;
      throw AppException('Serveur indisponible : la photo de panne ne peut pas être envoyée.');
    }
    final path = '$missionId/issue.jpg';
    await _put('issues', path, file);
    return 'issues/$path';
  }

  Future<KycUploadResult> uploadKycSide({
    required String uid,
    required String side,
    required XFile file,
  }) async {
    if (side != 'front' && side != 'back') {
      throw AppException('Côté de document invalide.');
    }
    final bytes = await file.readAsBytes();
    if (bytes.length < 32) {
      throw AppException('Cette image est vide ou illisible.');
    }
    if (bytes.length > 8 * 1024 * 1024) {
      throw AppException('Image trop lourde (maximum 8 Mo).');
    }
    final detected = _detectImageFormat(bytes, file.name);
    if (detected == null) {
      throw AppException('Format non accepté. Utilisez JPG, PNG ou WebP.');
    }
    if (!_remote) {
      if (LocalBackendScope.isInstalled) {
        return KycUploadResult(
          path: file.path,
          mime: detected.$1,
          sizeBytes: bytes.length,
        );
      }
      // La vérification d'identité ne se simule jamais : elle exige le serveur.
      throw AppException(
        'La pièce d’identité doit être envoyée au serveur. Réessayez une fois connecté.',
      );
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    final objectPath = '$uid/${side}_$ts.${detected.$2}';
    try {
      await _db.storage.from('kyc').uploadBinary(
            objectPath,
            bytes,
            fileOptions: FileOptions(contentType: detected.$1, upsert: true),
          );
      return KycUploadResult(
        path: 'kyc/$objectPath',
        mime: detected.$1,
        sizeBytes: bytes.length,
      );
    } on StorageException catch (e) {
      throw AppException(e.message);
    }
  }

  Future<void> deleteKycObject(String fullPath) async {
    if (!_remote || !fullPath.startsWith('kyc/')) return;
    try {
      await _db.storage.from('kyc').remove([fullPath.substring(4)]);
    } catch (_) {
      // Ignore cleanup failure for old objects
    }
  }

  Future<String> downloadUrl(String path) async {
    if (!_remote ||
        path.startsWith('/') ||
        path.startsWith('file:') ||
        path.startsWith('http')) {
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

  (String, String)? _detectImageFormat(Uint8List bytes, String filename) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return ('image/jpeg', 'jpg');
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return ('image/png', 'png');
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return ('image/webp', 'webp');
    }
    final lower = filename.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      return ('image/jpeg', 'jpg');
    }
    if (lower.endsWith('.png')) return ('image/png', 'png');
    if (lower.endsWith('.webp')) return ('image/webp', 'webp');
    return null;
  }
}

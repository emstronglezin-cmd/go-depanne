import 'dart:typed_data';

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

/// Réglages de sécurité appliqués avant tout envoi vers Storage.
///
/// Ces contrôles sont côté application **et** côté serveur (bucket limité à 5 Mo,
/// types MIME restreints, trigger `guard_issue_object`, quota de 3 photos) : l'UI
/// ne fait que donner un message clair avant l'aller-retour réseau.
class UploadPolicy {
  const UploadPolicy._();

  static const maxBytes = 5 * 1024 * 1024; // 5 Mo
  static const maxDimension = 2400; // pixels, côté le plus long
  static const maxIssuePhotos = 3;
  static const signedUrlTtlSeconds = 600; // 10 minutes

  static const allowedMime = <String>{'image/jpeg', 'image/png', 'image/webp'};

  /// Extensions refusées explicitement, même si le contenu ressemble à une image.
  static const rejectedExtensions = <String>{
    'svg',
    'html',
    'htm',
    'xhtml',
    'js',
    'mjs',
    'exe',
    'dll',
    'bat',
    'cmd',
    'sh',
    'apk',
    'ipa',
    'zip',
    'rar',
    '7z',
    'pdf',
    'docx',
  };

  static bool isRejectedName(String name) {
    final lower = name.toLowerCase();
    final dot = lower.lastIndexOf('.');
    if (dot < 0 || dot == lower.length - 1) return true;
    return rejectedExtensions.contains(lower.substring(dot + 1));
  }
}

class StorageService {
  StorageService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  SupabaseClient get _db {
    if (!BackendGate.serverReady) {
      throw AppException(BackendGate.userMessage);
    }
    return Supabase.instance.client;
  }

  /// Vrai si les fichiers doivent réellement partir vers Supabase Storage.
  bool get _remote =>
      LocalBackendScope.isInstalled == false && BackendGate.serverReady;

  Future<XFile?> pickImage({bool camera = false}) async {
    try {
      return await _picker.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 80,
        maxWidth: UploadPolicy.maxDimension.toDouble(),
        maxHeight: UploadPolicy.maxDimension.toDouble(),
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
    if (!_remote) {
      if (LocalBackendScope.isInstalled) return file.path;
      throw AppException(
          'Serveur indisponible : la photo ne peut pas être envoyée.');
    }
    final path = '$uid/avatar.jpg';
    await _put('avatars', path, file);
    return _db.storage.from('avatars').getPublicUrl(path);
  }

  /// Envoie une photo de panne et renvoie le **chemin Storage** (`issues/...`).
  ///
  /// Le bucket est privé : l'affichage passe obligatoirement par
  /// [downloadUrl] qui fabrique une URL signée de 10 minutes.
  Future<String> uploadIssuePhoto(
    String missionId,
    XFile file, {
    int existingPhotos = 0,
  }) async {
    if (existingPhotos >= UploadPolicy.maxIssuePhotos) {
      throw AppException(
        'Trois photos maximum par mission. Supprimez-en une pour en ajouter une autre.',
      );
    }
    if (!_remote) {
      if (LocalBackendScope.isInstalled) return file.path;
      throw AppException(
          'Serveur indisponible : la photo de panne ne peut pas être envoyée.');
    }
    final bytes = await _readCleanImage(file);
    final detected = _detectImageFormat(bytes, file.name);
    if (detected == null) {
      throw AppException('Format non accepté. Utilisez JPG, PNG ou WebP.');
    }
    final index = existingPhotos + 1;
    final path = '$missionId/issue_$index.${detected.$2}';
    try {
      await _db.storage.from('issues').uploadBinary(
            path,
            bytes,
            fileOptions: FileOptions(contentType: detected.$1, upsert: true),
          );
    } on StorageException catch (e) {
      throw AppException(e.message);
    }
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
    final bytes = await _readCleanImage(file, maxBytes: UploadPolicy.maxBytes);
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
      // Nettoyage best-effort d'anciens objets : un échec ne bloque pas l'utilisateur.
    }
  }

  /// URL signée courte (10 min par défaut) pour un objet privé.
  ///
  /// Les buckets `issues` et `kyc` sont privés : c'est le seul moyen d'affichage.
  /// Un chemin local (mode développement) est renvoyé tel quel.
  Future<String> downloadUrl(String path, {int ttlSeconds = 10 * 60}) async {
    if (path.startsWith('/') ||
        path.startsWith('file:') ||
        path.startsWith('http')) {
      return path;
    }
    if (!_remote) return path;
    final ttl = ttlSeconds.clamp(1, UploadPolicy.signedUrlTtlSeconds);
    if (path.startsWith('kyc/')) {
      return _db.storage.from('kyc').createSignedUrl(path.substring(4), ttl);
    }
    if (path.startsWith('issues/')) {
      return _db.storage.from('issues').createSignedUrl(path.substring(7), ttl);
    }
    return path;
  }

  /// Lit l'image, vérifie taille/MIME et **supprime les métadonnées EXIF**
  /// (GPS, marque, numéro de série) avant tout envoi.
  Future<Uint8List> _readCleanImage(XFile file,
      {int maxBytes = UploadPolicy.maxBytes}) async {
    final raw = await file.readAsBytes();
    if (raw.length < 32) {
      throw AppException('Cette image est vide ou illisible.');
    }
    if (raw.length > maxBytes) {
      throw AppException(
        'Image trop lourde (${_mo(raw.length)} Mo). Maximum ${_mo(maxBytes)} Mo.',
      );
    }
    if (UploadPolicy.isRejectedName(file.name)) {
      throw AppException(
          'Ce type de fichier n’est pas accepté. Utilisez une photo JPG ou PNG.');
    }
    final detected = _detectImageFormat(raw, file.name);
    if (detected == null) {
      throw AppException(
          'Le fichier n’est pas une image valide (JPG, PNG ou WebP).');
    }
    if (!UploadPolicy.allowedMime.contains(detected.$1)) {
      throw AppException('Format non accepté. Utilisez JPG, PNG ou WebP.');
    }
    final cleaned = ExifStripper.strip(raw, detected.$1);
    if (cleaned.length > maxBytes) {
      throw AppException('Image trop lourde après nettoyage des métadonnées.');
    }
    return cleaned;
  }

  String _mo(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _put(String bucket, String path, XFile file) async {
    final bytes = await _readCleanImage(file);
    try {
      await _db.storage.from(bucket).uploadBinary(
            path,
            bytes,
            fileOptions:
                const FileOptions(contentType: 'image/jpeg', upsert: true),
          );
    } on StorageException catch (e) {
      throw AppException(e.message);
    }
  }

  (String, String)? _detectImageFormat(Uint8List bytes, String filename) {
    // Le contenu prime sur l'extension : un SVG ou un HTML renommé .jpg est refusé.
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
    // Signature texte : HTML/SVG/XML déguisés.
    final head = String.fromCharCodes(bytes.take(64)).toLowerCase();
    if (head.contains('<svg') ||
        head.contains('<html') ||
        head.contains('<?xml')) {
      return null;
    }
    return null;
  }
}

/// Suppression des segments EXIF (JPEG) et des blocs de métadonnées PNG.
///
/// Objectif : aucune coordonnée GPS, aucun identifiant d'appareil ne part chez le
/// serveur. Le décodage complet de l'image n'est pas nécessaire : on retire les
/// conteneurs de métadonnées et on conserve les données de pixels.
abstract final class ExifStripper {
  /// Retourne une copie de [bytes] sans métadonnées, pour le type MIME donné.
  static Uint8List strip(Uint8List bytes, String mime) {
    switch (mime) {
      case 'image/jpeg':
        return _stripJpeg(bytes);
      case 'image/png':
        return _stripPng(bytes);
      case 'image/webp':
        return _stripWebp(bytes);
      default:
        return bytes;
    }
  }

  /// Segments JPEG à supprimer : APP1 (EXIF/XMP), APP2 (ICC + MPF), APP13 (IPTC),
  /// COM (commentaires) et APP0/JFIF conservé. Les données d'image (SOF, SOS)
  /// sont recopiées telles quelles.
  static Uint8List _stripJpeg(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return bytes;
    final out = BytesBuilder(copy: false);
    out.add([0xFF, 0xD8]);
    var i = 2;
    while (i + 3 < bytes.length) {
      if (bytes[i] != 0xFF) break;
      final marker = bytes[i + 1];
      // SOD (début des données compressées) : recopier le reste et terminer.
      if (marker == 0xDA) {
        out.add(bytes.sublist(i));
        return out.toBytes();
      }
      final length = (bytes[i + 2] << 8) | bytes[i + 3];
      if (length < 2 || i + 2 + length > bytes.length) {
        out.add(bytes.sublist(i));
        return out.toBytes();
      }
      final segment = bytes.sublist(i, i + 2 + length);
      final isMetadata = (marker >= 0xE1 && marker <= 0xEF) || marker == 0xFE;
      if (!isMetadata) out.add(segment);
      i += 2 + length;
    }
    out.add(bytes.sublist(i));
    return out.toBytes();
  }

  /// PNG : suppression des chunks texte/métadonnées (tEXt, iTXt, zTXt, eXIf).
  static Uint8List _stripPng(Uint8List bytes) {
    const signatureLength = 8;
    if (bytes.length <= signatureLength) return bytes;
    final out = BytesBuilder(copy: false);
    out.add(bytes.sublist(0, signatureLength));
    var i = signatureLength;
    const dropped = {'tEXt', 'iTXt', 'zTXt', 'eXIf', 'tIME'};
    while (i + 8 <= bytes.length) {
      final length = (bytes[i] << 24) |
          (bytes[i + 1] << 16) |
          (bytes[i + 2] << 8) |
          bytes[i + 3];
      final type = String.fromCharCodes(bytes.sublist(i + 4, i + 8));
      final end = i + 12 + length;
      if (end > bytes.length) {
        out.add(bytes.sublist(i));
        break;
      }
      if (!dropped.contains(type)) out.add(bytes.sublist(i, end));
      i = end;
      if (type == 'IEND') break;
    }
    return out.toBytes();
  }

  /// WebP : suppression des chunks EXIF, XMP et ICCP.
  static Uint8List _stripWebp(Uint8List bytes) {
    if (bytes.length < 16) return bytes;
    final out = BytesBuilder(copy: false);
    out.add(bytes.sublist(0, 12)); // RIFF + taille + WEBP
    var i = 12;
    const dropped = {'EXIF', 'XMP ', 'ICCP'};
    while (i + 8 <= bytes.length) {
      final fourcc = String.fromCharCodes(bytes.sublist(i, i + 4));
      final size = bytes[i + 4] |
          (bytes[i + 5] << 8) |
          (bytes[i + 6] << 16) |
          (bytes[i + 7] << 24);
      final padded = size + (size.isOdd ? 1 : 0);
      final end = i + 8 + padded;
      if (end > bytes.length) {
        out.add(bytes.sublist(i));
        break;
      }
      if (!dropped.contains(fourcc)) out.add(bytes.sublist(i, end));
      i = end;
    }
    return out.toBytes();
  }
}

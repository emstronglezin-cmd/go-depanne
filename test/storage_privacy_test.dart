import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_depanne/models/mission.dart';
import 'package:go_depanne/services/location_tracking_policy.dart';
import 'package:go_depanne/services/storage_service.dart';

/// Construit un JPEG minimal : SOI + APP1(EXIF avec GPS) + APP0 + SOS + EOI.
Uint8List _jpegWithExif() {
  final exifPayload = <int>[
    0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // "Exif\0\0"
    0x4D, 0x4D, 0x00, 0x2A, // en-tête TIFF
    0x00, 0x00, 0x00, 0x08,
    0x00, 0x01, // 1 entrée IFD
    0x88, 0x25, 0x00, 0x04, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
    0x1A, // GPS IFD
  ];
  final app1 = <int>[
    0xFF,
    0xE1,
    ((exifPayload.length + 2) >> 8) & 0xFF,
    (exifPayload.length + 2) & 0xFF,
    ...exifPayload
  ];
  final app0 = <int>[
    0xFF,
    0xE0,
    0x00,
    0x10,
    0x4A,
    0x46,
    0x49,
    0x46,
    0x00,
    0x01,
    0x01,
    0x00,
    0x00,
    0x01,
    0x00,
    0x01,
    0x00,
    0x00,
  ];
  final sof = <int>[
    0xFF,
    0xC0,
    0x00,
    0x0B,
    0x08,
    0x00,
    0x10,
    0x00,
    0x10,
    0x01,
    0x01,
    0x11,
    0x00
  ];
  final sos = <int>[0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00];
  final pixels = List<int>.generate(64, (i) => i % 251);
  return Uint8List.fromList([
    0xFF, 0xD8, // SOI
    ...app1, // à supprimer
    ...app0, // à conserver
    ...sof,
    ...sos,
    ...pixels,
    0xFF, 0xD9, // EOI
  ]);
}

Uint8List _pngWithText() {
  final sig = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  List<int> chunk(String type, List<int> data) {
    final len = data.length;
    return <int>[
      (len >> 24) & 0xFF, (len >> 16) & 0xFF, (len >> 8) & 0xFF, len & 0xFF,
      ...type.codeUnits,
      ...data,
      0, 0, 0, 0, // CRC factice : le test ne décode pas l'image
    ];
  }

  return Uint8List.fromList([
    ...sig,
    ...chunk('IHDR', [0, 0, 0, 16, 0, 0, 0, 16, 8, 6, 0, 0, 0]),
    ...chunk('tEXt', 'GPS=-1.5197,12.3714'.codeUnits), // à supprimer
    ...chunk('IDAT', [1, 2, 3, 4]), // à conserver
    ...chunk('IEND', const []),
  ]);
}

void main() {
  group('Suppression des métadonnées EXIF', () {
    test('un JPEG perd son segment APP1 (GPS) et garde ses pixels', () {
      final source = _jpegWithExif();
      final cleaned = ExifStripper.strip(source, 'image/jpeg');

      expect(cleaned[0], 0xFF);
      expect(cleaned[1], 0xD8, reason: 'en-tête JPEG conservé');
      // L'APP1 EXIF ne doit plus être présent.
      bool hasApp1 = false;
      var i = 2;
      while (i + 3 < cleaned.length) {
        if (cleaned[i] != 0xFF) break;
        final marker = cleaned[i + 1];
        if (marker == 0xDA) break;
        if (marker == 0xE1) hasApp1 = true;
        final length = (cleaned[i + 2] << 8) | cleaned[i + 3];
        if (length < 2) break;
        i += 2 + length;
      }
      expect(hasApp1, isFalse, reason: 'aucun segment EXIF ne doit subsister');
      expect(cleaned.length, lessThan(source.length));
      expect(cleaned.sublist(cleaned.length - 2), [0xFF, 0xD9],
          reason: 'EOI conservé');
    });

    test('le marqueur GPS IsoBuster du texte EXIF a disparu', () {
      final cleaned = ExifStripper.strip(_jpegWithExif(), 'image/jpeg');
      final text = String.fromCharCodes(cleaned);
      expect(text.contains('Exif'), isFalse);
    });

    test('un PNG perd ses chunks tEXt mais garde IDAT et IEND', () {
      final cleaned = ExifStripper.strip(_pngWithText(), 'image/png');
      final text = String.fromCharCodes(cleaned);
      expect(text.contains('GPS='), isFalse);
      expect(text.contains('tEXt'), isFalse);
      expect(text.contains('IDAT'), isTrue);
      expect(text.contains('IEND'), isTrue);
    });
  });

  group('Politique de fichiers', () {
    test('refuse SVG, HTML et exécutables par extension', () {
      for (final name in const [
        'photo.svg',
        'page.html',
        'virus.exe',
        'archive.zip',
        'doc.pdf'
      ]) {
        expect(UploadPolicy.isRejectedName(name), isTrue, reason: name);
      }
    });

    test('accepte les formats photo attendus', () {
      for (final name in const [
        'panne.jpg',
        'panne.JPEG',
        'capture.png',
        'photo.webp'
      ]) {
        expect(UploadPolicy.isRejectedName(name), isFalse, reason: name);
      }
    });

    test('limites documentées : 5 Mo, 3 photos, URL signée 10 min', () {
      expect(UploadPolicy.maxBytes, 5 * 1024 * 1024);
      expect(UploadPolicy.maxIssuePhotos, 3);
      expect(UploadPolicy.signedUrlTtlSeconds, 600);
      expect(UploadPolicy.allowedMime, isNot(contains('image/svg+xml')));
      expect(UploadPolicy.allowedMime, isNot(contains('text/html')));
    });
  });

  group('Visibilité de la mission', () {
    Map<String, dynamic> row({String status = 'pending', String? tech}) => {
          'id': 'm1',
          'client_id': 'client-1',
          'client_name': 'Awa',
          'technician_id': tech,
          'service_type': 'electricite',
          'description': 'Le disjoncteur saute.',
          'address': 'Rue 12.34, Gounghin',
          'city': 'Ouagadougou',
          'lat': 12.3714277,
          'lng': -1.5196603,
          'public_lat': 12.3702,
          'public_lng': -1.5213,
          'indicative_price': 5000,
          'status': status,
          'client_phone': '+22670112233',
        };

    test('mission ouverte : adresse masquée, position arrondie', () {
      final mission = Mission.fromRow(row());
      expect(mission.exactAddressVisible, isFalse);
      expect(mission.displayAddress, contains('Position approximative'));
      expect(mission.displayAddress, isNot(contains('Gounghin')));
      expect(mission.displayLat, closeTo(12.3702, 0.001));
      expect(mission.canCallClient, isFalse);
    });

    test('mission acceptée : adresse exacte et appel autorisés', () {
      final mission = Mission.fromRow(row(status: 'accepted', tech: 'tech-1'));
      expect(mission.exactAddressVisible, isTrue);
      expect(mission.displayAddress, 'Rue 12.34, Gounghin');
      expect(mission.displayLat, 12.3714277);
      expect(mission.canCallClient, isTrue);
    });

    test('mission terminée ou annulée : adresse à nouveau masquée', () {
      for (final status in const ['completed', 'cancelled', 'refused']) {
        final mission = Mission.fromRow(row(status: status, tech: 'tech-1'));
        expect(mission.exactAddressVisible, isFalse, reason: status);
        expect(mission.canCallClient, isFalse, reason: status);
      }
    });

    test('withoutExactAddress supprime adresse et téléphone', () {
      final mission = Mission.fromRow(row(status: 'accepted', tech: 'tech-1'))
          .withoutExactAddress();
      expect(mission.address, isEmpty);
      expect(mission.clientPhone, isNull);
      expect(mission.exactAddressVisible, isFalse);
      expect(mission.displayLat, closeTo(12.3702, 0.001));
    });
  });

  group('Suivi de position en arrière-plan', () {
    test('sans mission active, le suivi s’arrête même avec consentement', () {
      final policy = LocationTrackingPolicy(
        userId: 'u1',
        ongoingMissionIds: const {},
        consented: true,
      );
      expect(policy.backgroundAllowed, isFalse);
      expect(policy.backgroundMustStop(), isTrue);
    });

    test('avec mission active mais sans consentement, le suivi s’arrête', () {
      final policy = LocationTrackingPolicy(
        userId: 'u1',
        ongoingMissionIds: const {'m1'},
        consented: false,
      );
      expect(policy.backgroundAllowed, isFalse);
      expect(policy.backgroundMustStop(), isTrue);
    });

    test('mission active + consentement : suivi autorisé', () {
      final policy = LocationTrackingPolicy(
        userId: 'u1',
        ongoingMissionIds: const {'m1'},
        consented: true,
      );
      expect(policy.backgroundAllowed, isTrue);
      expect(policy.backgroundMustStop(), isFalse);
      expect(policy.interval, const Duration(seconds: 60));
    });
  });
}

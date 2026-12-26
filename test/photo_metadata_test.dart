import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tawsellni/core/media/photo_metadata.dart';

/// A JPEG built here, byte by byte, so the parser is tested against the layout
/// a camera actually writes rather than against a fixture nobody can inspect.
Uint8List _jpegWithExif({
  required int width,
  required int height,
  required double latDegrees,
  required double latMinutes,
  required double latSeconds,
  required String latRef,
  required double lonDegrees,
  required double lonMinutes,
  required double lonSeconds,
  required String lonRef,
  String dateTaken = '2026:12:14 10:22:31',
}) {
  final BytesBuilder tiff = BytesBuilder();

  void u16(int value) => tiff.add(<int>[value & 0xFF, (value >> 8) & 0xFF]);
  void u32(int value) => tiff.add(<int>[
        value & 0xFF,
        (value >> 8) & 0xFF,
        (value >> 16) & 0xFF,
        (value >> 24) & 0xFF,
      ]);
  void asciiInline(String text) {
    final List<int> out = List<int>.filled(4, 0);
    for (int i = 0; i < text.length && i < 4; i++) {
      out[i] = text.codeUnitAt(i);
    }
    tiff.add(out);
  }

  const int ifd0 = 8;
  const int gpsIfd = 38;
  const int exifIfd = 92;
  const int latValues = 110;
  const int lonValues = 134;
  const int dateValue = 158;

  // TIFF header, little endian.
  tiff.add(<int>[0x49, 0x49]); // "II"
  u16(0x002A);
  u32(ifd0);

  // IFD0: two pointers.
  u16(2);
  u16(0x8825); // GPS IFD
  u16(4); // LONG
  u32(1);
  u32(gpsIfd);
  u16(0x8769); // Exif IFD
  u16(4);
  u32(1);
  u32(exifIfd);
  u32(0); // no next IFD

  // GPS IFD.
  u16(4);
  u16(0x0001); // GPSLatitudeRef
  u16(2); // ASCII
  u32(2);
  asciiInline(latRef);
  u16(0x0002); // GPSLatitude
  u16(5); // RATIONAL
  u32(3);
  u32(latValues);
  u16(0x0003); // GPSLongitudeRef
  u16(2);
  u32(2);
  asciiInline(lonRef);
  u16(0x0004); // GPSLongitude
  u16(5);
  u32(3);
  u32(lonValues);
  u32(0);

  // Exif IFD: DateTimeOriginal.
  u16(1);
  u16(0x9003);
  u16(2);
  u32(20);
  u32(dateValue);
  u32(0);

  void rational(double value) {
    u32((value * 100).round());
    u32(100);
  }

  rational(latDegrees);
  rational(latMinutes);
  rational(latSeconds);
  rational(lonDegrees);
  rational(lonMinutes);
  rational(lonSeconds);

  final List<int> date = List<int>.filled(20, 0);
  for (int i = 0; i < dateTaken.length && i < 19; i++) {
    date[i] = dateTaken.codeUnitAt(i);
  }
  tiff.add(date);

  final Uint8List tiffBytes = tiff.toBytes();

  final BytesBuilder file = BytesBuilder();
  file.add(<int>[0xFF, 0xD8]); // SOI
  final int app1Length = 2 + 6 + tiffBytes.length;
  file.add(<int>[0xFF, 0xE1, (app1Length >> 8) & 0xFF, app1Length & 0xFF]);
  file.add(<int>[0x45, 0x78, 0x69, 0x66, 0x00, 0x00]); // "Exif\0\0"
  file.add(tiffBytes);

  // SOF0: precision, height, width, one component.
  file.add(<int>[0xFF, 0xC0, 0x00, 0x0B, 0x08]);
  file.add(<int>[(height >> 8) & 0xFF, height & 0xFF]);
  file.add(<int>[(width >> 8) & 0xFF, width & 0xFF]);
  file.add(<int>[0x01, 0x01, 0x11, 0x00]);

  file.add(<int>[0xFF, 0xD9]); // EOI
  return file.toBytes();
}

void main() {
  test('reads the position and the capture time a camera wrote', () {
    final Uint8List bytes = _jpegWithExif(
      width: 4032,
      height: 3024,
      latDegrees: 30,
      latMinutes: 2,
      latSeconds: 34.56,
      latRef: 'N',
      lonDegrees: 31,
      lonMinutes: 14,
      lonSeconds: 12,
      lonRef: 'E',
    );

    final PhotoMetadata meta = readPhotoMetadata(bytes);

    expect(meta.width, 4032);
    expect(meta.height, 3024);
    expect(meta.hasPosition, isTrue);
    expect(meta.lat, closeTo(30 + 2 / 60 + 34.56 / 3600, 1e-6));
    expect(meta.lon, closeTo(31 + 14 / 60 + 12 / 3600, 1e-6));
    expect(meta.takenAt, DateTime(2026, 12, 14, 10, 22, 31));
  });

  test('a southern, western photo comes back negative', () {
    final Uint8List bytes = _jpegWithExif(
      width: 3024,
      height: 4032,
      latDegrees: 33,
      latMinutes: 51,
      latSeconds: 54,
      latRef: 'S',
      lonDegrees: 70,
      lonMinutes: 40,
      lonSeconds: 12,
      lonRef: 'W',
    );

    final PhotoMetadata meta = readPhotoMetadata(bytes);

    expect(meta.width, 3024);
    expect(meta.height, 4032);
    expect(meta.lat, lessThan(0));
    expect(meta.lon, lessThan(0));
  });

  test('a photo with no EXIF still reports its frame size', () {
    final BytesBuilder file = BytesBuilder();
    file.add(<int>[0xFF, 0xD8]);
    file.add(<int>[0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x0B, 0xB8, 0x0F, 0xA0, 0x01, 0x01, 0x11, 0x00]);
    file.add(<int>[0xFF, 0xD9]);

    final PhotoMetadata meta = readPhotoMetadata(file.toBytes());

    expect(meta.width, 4000);
    expect(meta.height, 3000);
    expect(meta.hasPosition, isFalse);
    expect(meta.takenAt, isNull);
  });

  test('a PNG reports its frame size and nothing else', () {
    final Uint8List png = Uint8List(33);
    png.setAll(0, <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    // IHDR width/height, big endian, at bytes 16..23.
    final ByteData view = ByteData.sublistView(png);
    view.setUint32(16, 1200, Endian.big);
    view.setUint32(20, 900, Endian.big);

    final PhotoMetadata meta = readPhotoMetadata(png);

    expect(meta.width, 1200);
    expect(meta.height, 900);
    expect(meta.hasPosition, isFalse);
  });

  test('garbage is a photo with no metadata, never a throw', () {
    final PhotoMetadata meta = readPhotoMetadata(Uint8List.fromList(<int>[1, 2, 3]));

    expect(meta.width, isNull);
    expect(meta.height, isNull);
    expect(meta.hasPosition, isFalse);
  });
}

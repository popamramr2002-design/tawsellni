import 'dart:typed_data';

/// What a photo file says about itself: its pixel size, and — when the camera
/// wrote it — where and when it was taken.
///
/// Read from the bytes the phone produced, before anything re-encodes them,
/// because a re-encode is exactly what throws this away.
class PhotoMetadata {
  const PhotoMetadata({
    this.width,
    this.height,
    this.lat,
    this.lon,
    this.takenAt,
  });

  final int? width;
  final int? height;
  final double? lat;
  final double? lon;
  final DateTime? takenAt;

  bool get hasPosition => lat != null && lon != null;
}

/// Reads a JPEG's EXIF (position and capture time) and its frame size, a PNG's
/// frame size, or nothing at all. Never throws: an unreadable file is a photo
/// with no metadata, not a failed upload.
PhotoMetadata readPhotoMetadata(Uint8List bytes) {
  try {
    if (_isJpeg(bytes)) return _readJpeg(bytes);
    if (_isPng(bytes)) return _readPng(bytes);
  } catch (_) {
    // A malformed header is not worth failing an upload over.
  }
  return const PhotoMetadata();
}

// ── JPEG ─────────────────────────────────────────────────────────────────────

bool _isJpeg(Uint8List b) => b.length > 3 && b[0] == 0xFF && b[1] == 0xD8;

bool _isPng(Uint8List b) =>
    b.length > 24 &&
    b[0] == 0x89 &&
    b[1] == 0x50 &&
    b[2] == 0x4E &&
    b[3] == 0x47;

PhotoMetadata _readPng(Uint8List bytes) {
  final ByteData view = ByteData.sublistView(bytes);
  return PhotoMetadata(
    width: view.getUint32(16, Endian.big),
    height: view.getUint32(20, Endian.big),
  );
}

PhotoMetadata _readJpeg(Uint8List bytes) {
  int? width;
  int? height;
  double? lat;
  double? lon;
  DateTime? takenAt;

  int i = 2;
  while (i + 4 <= bytes.length) {
    if (bytes[i] != 0xFF) {
      i++;
      continue;
    }
    final int marker = bytes[i + 1];
    // Fill bytes and standalone markers carry no length.
    if (marker == 0xFF) {
      i++;
      continue;
    }
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
      i += 2;
      continue;
    }
    if (marker == 0xD9 || marker == 0xDA) break; // end of image / start of scan

    final int length = (bytes[i + 2] << 8) | bytes[i + 3];
    if (length < 2) break;
    final int payload = i + 4;
    final int payloadLength = length - 2;

    if (marker == 0xE1 && _isExifSegment(bytes, payload, payloadLength)) {
      final _Exif? exif = _Exif.read(bytes, payload + 6, payloadLength - 6);
      if (exif != null) {
        lat ??= exif.lat;
        lon ??= exif.lon;
        takenAt ??= exif.takenAt;
      }
    } else if (_isStartOfFrame(marker) && payloadLength >= 5) {
      height ??= (bytes[payload + 1] << 8) | bytes[payload + 2];
      width ??= (bytes[payload + 3] << 8) | bytes[payload + 4];
    }

    i += 2 + length;
  }

  return PhotoMetadata(
    width: width,
    height: height,
    lat: lat,
    lon: lon,
    takenAt: takenAt,
  );
}

bool _isStartOfFrame(int marker) =>
    marker >= 0xC0 &&
    marker <= 0xCF &&
    marker != 0xC4 && // DHT
    marker != 0xC8 && // JPG extension
    marker != 0xCC; // DAC

bool _isExifSegment(Uint8List bytes, int at, int length) {
  if (length < 6) return false;
  return bytes[at] == 0x45 && // E
      bytes[at + 1] == 0x78 && // x
      bytes[at + 2] == 0x69 && // i
      bytes[at + 3] == 0x66 && // f
      bytes[at + 4] == 0x00 &&
      bytes[at + 5] == 0x00;
}

// ── EXIF (TIFF) ──────────────────────────────────────────────────────────────

class _Exif {
  _Exif._(this._data, this._littleEndian);

  final ByteData _data;
  final bool _littleEndian;

  double? lat;
  double? lon;
  DateTime? takenAt;

  static const int _tagExifIfd = 0x8769;
  static const int _tagGpsIfd = 0x8825;
  static const int _tagDateTimeOriginal = 0x9003;

  static const int _gpsLatitudeRef = 0x0001;
  static const int _gpsLatitude = 0x0002;
  static const int _gpsLongitudeRef = 0x0003;
  static const int _gpsLongitude = 0x0004;

  /// [start] is the first byte of the TIFF header; [length] how many bytes of
  /// the segment belong to it.
  static _Exif? read(Uint8List bytes, int start, int length) {
    if (start < 0 || length < 8 || start + length > bytes.length) return null;
    final Uint8List slice = Uint8List.sublistView(bytes, start, start + length);
    final ByteData data = ByteData.sublistView(slice);

    final int order = (slice[0] << 8) | slice[1];
    final bool littleEndian;
    if (order == 0x4949) {
      littleEndian = true; // "II"
    } else if (order == 0x4D4D) {
      littleEndian = false; // "MM"
    } else {
      return null;
    }

    final _Exif exif = _Exif._(data, littleEndian);
    if (exif._u16(2) != 0x002A) return null;

    final int ifd0 = exif._u32(4);
    if (ifd0 < 8 || ifd0 >= length) return null;

    final Map<int, int> ifd0Entries = exif._entries(ifd0);
    // Each pointer entry holds the offset of its IFD as its value, so the entry
    // itself has to be read, not used as the offset.
    final int? exifIfdEntry = ifd0Entries[_tagExifIfd];
    final int? gpsIfdEntry = ifd0Entries[_tagGpsIfd];
    final int exifIfd = exifIfdEntry == null ? -1 : exif._pointer(exifIfdEntry);
    final int gpsIfd = gpsIfdEntry == null ? -1 : exif._pointer(gpsIfdEntry);

    if (exifIfd > 0) {
      final Map<int, int> entries = exif._entries(exifIfd);
      final int? at = entries[_tagDateTimeOriginal];
      if (at != null) exif.takenAt = exif._asciiDate(at);
    }
    if (gpsIfd > 0) {
      final Map<int, int> entries = exif._entries(gpsIfd);
      final double? la = exif._gpsCoordinate(
        entries[_gpsLatitude],
        exif._ascii(entries[_gpsLatitudeRef]),
        negativeRef: 'S',
      );
      final double? lo = exif._gpsCoordinate(
        entries[_gpsLongitude],
        exif._ascii(entries[_gpsLongitudeRef]),
        negativeRef: 'W',
      );
      if (la != null && lo != null) {
        exif.lat = la;
        exif.lon = lo;
      }
    }
    return exif;
  }

  int _u16(int offset) => _littleEndian
      ? _data.getUint16(offset, Endian.little)
      : _data.getUint16(offset, Endian.big);

  int _u32(int offset) => _littleEndian
      ? _data.getUint32(offset, Endian.little)
      : _data.getUint32(offset, Endian.big);

  /// tag → offset of the entry inside the TIFF block.
  Map<int, int> _entries(int ifdOffset) {
    final Map<int, int> out = <int, int>{};
    if (ifdOffset + 2 > _data.lengthInBytes) return out;
    final int count = _u16(ifdOffset);
    for (int n = 0; n < count; n++) {
      final int entry = ifdOffset + 2 + n * 12;
      if (entry + 12 > _data.lengthInBytes) break;
      out[_u16(entry)] = entry;
    }
    return out;
  }

  int _type(int entry) => _u16(entry + 2);
  int _count(int entry) => _u32(entry + 4);

  /// Where the value actually is: inline in the entry when it fits in four
  /// bytes, otherwise at the offset the entry points to.
  int _valueOffset(int entry) {
    final int size = _typeSize(_type(entry)) * _count(entry);
    if (size <= 4) return entry + 8;
    final int offset = _u32(entry + 8);
    return offset < 0 || offset >= _data.lengthInBytes ? -1 : offset;
  }

  static int _typeSize(int type) {
    switch (type) {
      case 1: // BYTE
      case 2: // ASCII
      case 6: // SBYTE
      case 7: // UNDEFINED
        return 1;
      case 3: // SHORT
      case 8: // SSHORT
        return 2;
      case 4: // LONG
      case 9: // SLONG
      case 11: // FLOAT
        return 4;
      case 5: // RATIONAL
      case 10: // SRATIONAL
      case 12: // DOUBLE
        return 8;
      default:
        return 0;
    }
  }

  /// The IFD offset a pointer entry holds (its value, not the entry's address).
  int _pointer(int entry) {
    final int at = _valueOffset(entry);
    if (at < 0 || at + 4 > _data.lengthInBytes) return -1;
    return _u32(at);
  }

  String? _ascii(int? entry) {
    if (entry == null) return null;
    final int at = _valueOffset(entry);
    if (at < 0) return null;
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < _count(entry); i++) {
      final int at2 = at + i;
      if (at2 >= _data.lengthInBytes) break;
      final int c = _data.getUint8(at2);
      if (c == 0) break;
      out.writeCharCode(c);
    }
    return out.isEmpty ? null : out.toString();
  }

  DateTime? _asciiDate(int entry) {
    final String? raw = _ascii(entry);
    if (raw == null || raw.length < 19) return null;
    // "YYYY:MM:DD HH:MM:SS"
    final int? year = int.tryParse(raw.substring(0, 4));
    final int? month = int.tryParse(raw.substring(5, 7));
    final int? day = int.tryParse(raw.substring(8, 10));
    final int? hour = int.tryParse(raw.substring(11, 13));
    final int? minute = int.tryParse(raw.substring(14, 16));
    final int? second = int.tryParse(raw.substring(17, 19));
    if (year == null ||
        month == null ||
        day == null ||
        hour == null ||
        minute == null ||
        second == null) {
      return null;
    }
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateTime(year, month, day, hour, minute, second);
  }

  double? _rational(int offset) {
    final int numerator = _u32(offset);
    final int denominator = _u32(offset + 4);
    if (denominator == 0) return null;
    return numerator / denominator;
  }

  double? _gpsCoordinate(int? entry, String? ref, {required String negativeRef}) {
    if (entry == null) return null;
    if (_type(entry) != 5 || _count(entry) < 3) return null; // RATIONAL × 3
    final int at = _valueOffset(entry);
    if (at < 0 || at + 24 > _data.lengthInBytes) return null;
    final double? degrees = _rational(at);
    final double? minutes = _rational(at + 8);
    final double? seconds = _rational(at + 16);
    if (degrees == null || minutes == null || seconds == null) return null;
    double value = degrees + minutes / 60.0 + seconds / 3600.0;
    if (ref != null && ref.toUpperCase() == negativeRef) value = -value;
    if (value.isNaN || value.abs() > 180) return null;
    return value;
  }
}

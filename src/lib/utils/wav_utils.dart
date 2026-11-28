import 'dart:io';
import 'dart:typed_data';

/// Parsed facts about a RIFF/WAVE file.
class WavInfo {
  final int formatTag;
  final int channels;
  final int sampleRate;
  final int byteRate;
  final int blockAlign;
  final int bitsPerSample;
  final int dataOffset;
  final int dataLength;

  const WavInfo({
    required this.formatTag,
    required this.channels,
    required this.sampleRate,
    required this.byteRate,
    required this.blockAlign,
    required this.bitsPerSample,
    required this.dataOffset,
    required this.dataLength,
  });

  bool get isPcm => formatTag == 1;

  Duration get duration {
    if (byteRate <= 0) return Duration.zero;
    return Duration(microseconds: dataLength * 1000000 ~/ byteRate);
  }
}

/// Parses WAV header bytes. [fileLength] is the real size of the file; it is
/// used when a recorder left the data chunk size as 0 or 0xFFFFFFFF.
/// Returns null if the bytes are not a usable WAV file.
WavInfo? parseWavHeader(Uint8List bytes, int fileLength) {
  if (bytes.length < 12) return null;
  final data = ByteData.sublistView(bytes);
  String tag(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;

  int? formatTag, channels, sampleRate, byteRate, blockAlign, bits;
  var offset = 12;
  while (offset + 8 <= bytes.length) {
    final id = tag(offset);
    final size = data.getUint32(offset + 4, Endian.little);
    final body = offset + 8;
    if (id == 'fmt ' && body + 16 <= bytes.length) {
      formatTag = data.getUint16(body, Endian.little);
      channels = data.getUint16(body + 2, Endian.little);
      sampleRate = data.getUint32(body + 4, Endian.little);
      byteRate = data.getUint32(body + 8, Endian.little);
      blockAlign = data.getUint16(body + 12, Endian.little);
      bits = data.getUint16(body + 14, Endian.little);
      // WAVE_FORMAT_EXTENSIBLE: real format is the first 2 bytes of the
      // sub-format GUID.
      if (formatTag == 0xFFFE && size >= 40 && body + 26 <= bytes.length) {
        formatTag = data.getUint16(body + 24, Endian.little);
      }
    } else if (id == 'data') {
      if (formatTag == null ||
          channels == null ||
          sampleRate == null ||
          byteRate == null ||
          blockAlign == null ||
          bits == null) {
        return null;
      }
      var length = size;
      final remaining = fileLength - body;
      if (length == 0 || length == 0xFFFFFFFF || length > remaining) {
        length = remaining < 0 ? 0 : remaining;
      }
      return WavInfo(
        formatTag: formatTag,
        channels: channels,
        sampleRate: sampleRate,
        byteRate: byteRate,
        blockAlign: blockAlign,
        bitsPerSample: bits,
        dataOffset: body,
        dataLength: length,
      );
    }
    offset = body + size + (size.isOdd ? 1 : 0);
  }
  return null;
}

/// Reads the header of [file] (first 64 KB) and parses it.
Future<WavInfo?> readWavInfo(File file) async {
  final length = await file.length();
  final raf = await file.open();
  try {
    final bytes = await raf.read(length < 65536 ? length : 65536);
    return parseWavHeader(bytes, length);
  } finally {
    await raf.close();
  }
}

/// Writes a copy of [source] with a canonical 44-byte PCM header to [target],
/// fixing WAVs whose headers the Windows audio stack cannot play or measure
/// (zero data size, extra chunks, extensible format). Returns false when the
/// file is not plain PCM (nothing is written then).
Future<bool> writeCanonicalWavCopy(
  File source,
  File target,
  WavInfo info,
) async {
  if (!info.isPcm || info.dataLength <= 0) return false;
  final header = ByteData(44);
  void ascii(int o, String s) {
    for (var i = 0; i < 4; i++) {
      header.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + info.dataLength, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, info.channels, Endian.little);
  header.setUint32(24, info.sampleRate, Endian.little);
  header.setUint32(28, info.byteRate, Endian.little);
  header.setUint16(32, info.blockAlign, Endian.little);
  header.setUint16(34, info.bitsPerSample, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, info.dataLength, Endian.little);

  final out = await target.open(mode: FileMode.write);
  try {
    await out.writeFrom(header.buffer.asUint8List());
    final input = await source.open();
    try {
      await input.setPosition(info.dataOffset);
      var left = info.dataLength;
      while (left > 0) {
        final chunk = await input.read(left < 1 << 20 ? left : 1 << 20);
        if (chunk.isEmpty) break;
        await out.writeFrom(chunk);
        left -= chunk.length;
      }
    } finally {
      await input.close();
    }
  } finally {
    await out.close();
  }
  return true;
}

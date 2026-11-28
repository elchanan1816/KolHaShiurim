import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kol_hashiurim/utils/wav_utils.dart';

Uint8List _wav({required int dataSize, required int actualData, bool list = false}) {
  final b = BytesBuilder();
  void str(String s) => b.add(s.codeUnits);
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) => b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  str('RIFF');
  u32(0);
  str('WAVE');
  str('fmt ');
  u32(16);
  u16(1);
  u16(1);
  u32(8000);
  u32(16000);
  u16(2);
  u16(16);
  if (list) {
    str('LIST');
    u32(4);
    str('INFO');
  }
  str('data');
  u32(dataSize);
  b.add(Uint8List(actualData));
  return b.toBytes();
}

void main() {
  test('duration is computed from the data chunk', () {
    final bytes = _wav(dataSize: 32000, actualData: 32000);
    final info = parseWavHeader(bytes, bytes.length)!;
    expect(info.duration, const Duration(seconds: 2));
  });

  test('zero data size falls back to the real file length', () {
    final bytes = _wav(dataSize: 0, actualData: 48000, list: true);
    final info = parseWavHeader(bytes, bytes.length)!;
    expect(info.dataLength, 48000);
    expect(info.duration, const Duration(seconds: 3));
  });

  test('non WAV data returns null', () {
    expect(parseWavHeader(Uint8List(64), 64), isNull);
  });

  test('canonical copy has a 44 byte header and the same audio', () async {
    final dir = await Directory.systemTemp.createTemp('wav_test_');
    try {
      final bytes = _wav(dataSize: 0, actualData: 16000, list: true);
      final src = File('${dir.path}/a.wav')..writeAsBytesSync(bytes);
      final info = (await readWavInfo(src))!;
      final out = File('${dir.path}/b.wav');
      expect(await writeCanonicalWavCopy(src, out, info), isTrue);
      expect(out.lengthSync(), 44 + 16000);
      final again = (await readWavInfo(out))!;
      expect(again.duration, const Duration(seconds: 1));
    } finally {
      await dir.delete(recursive: true);
    }
  });
}

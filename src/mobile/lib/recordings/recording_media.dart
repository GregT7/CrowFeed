import 'dart:typed_data';

/// 16-bit PCM from a WAV file, as stored in a recording folder.
class WavPcm {
  WavPcm({
    required this.sampleRate,
    required this.channels,
    required this.sampleWidth,
    required this.pcm,
  });

  final int sampleRate;
  final int channels;
  final int sampleWidth;
  final Uint8List pcm;
}

/// Reads a PCM WAV. Returns null if the bytes are not a usable recording.
WavPcm? parseWav(Uint8List data) {
  if (data.length < 12) return null;
  if (String.fromCharCodes(data.sublist(0, 4)) != 'RIFF') return null;
  if (String.fromCharCodes(data.sublist(8, 12)) != 'WAVE') return null;
  final view = ByteData.sublistView(data);
  var pos = 12;
  int? sampleRate;
  int? channels;
  int? sampleWidth;
  Uint8List? pcm;
  while (pos + 8 <= data.length) {
    final chunk = String.fromCharCodes(data.sublist(pos, pos + 4));
    final size = view.getUint32(pos + 4, Endian.little);
    final start = pos + 8;
    final end = start + size;
    if (end > data.length) break;
    if (chunk == 'fmt ' && size >= 16) {
      channels = view.getUint16(start + 2, Endian.little);
      sampleRate = view.getUint32(start + 4, Endian.little);
      sampleWidth = view.getUint16(start + 14, Endian.little) ~/ 8;
    } else if (chunk == 'data') {
      pcm = data.sublist(start, end);
    }
    pos = end + (size.isOdd ? 1 : 0);
  }
  if (sampleRate == null ||
      channels == null ||
      sampleWidth == null ||
      pcm == null ||
      sampleRate <= 0 ||
      sampleWidth != 2) {
    return null;
  }
  return WavPcm(
    sampleRate: sampleRate,
    channels: channels,
    sampleWidth: sampleWidth,
    pcm: pcm,
  );
}

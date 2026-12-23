import 'dart:math';
import 'dart:typed_data';

/// Normalized cross correlation for mono PCM16 at 16 kHz. Search a single
/// speaker's slot. Choose the most energetic reference window, then refine
/// the coarse candidate to individual samples. No recordings leave RAM.
int arrivalUs(
  Uint8List reference,
  Uint8List microphone,
  int startUs,
  int endUs,
) {
  final x = Int16List.sublistView(reference),
      y = Int16List.sublistView(microphone);
  final n = min(4096, x.length);
  if (n < 512)
    throw const FormatException('Select a longer calibration recording');
  double energy = 0;
  int ref = 0;
  for (int i = 0; i + n <= x.length; i += 256) {
    double e = 0;
    for (int j = 0; j < n; j += 8) {
      e += x[i + j] * x[i + j];
    }
    if (e > energy) {
      energy = e;
      ref = i;
    }
  }
  if (energy == 0) throw const FormatException('Reference is silent');
  final lo = max(0, startUs * 16 ~/ 1000),
      hi = min(y.length - n - ref, endUs * 16 ~/ 1000);
  double best = 0;
  int peak = 0;
  void search(int from, int to, int step, int stride) {
    for (int k = from; k < to; k += step) {
      double xx = 0, yy = 0, xy = 0;
      for (int i = 0; i < n; i += stride) {
        final a = x[ref + i], b = y[k + ref + i];
        xx += a * a;
        yy += b * b;
        xy += a * b;
      }
      final score = xy.abs() / sqrt(1 + xx * yy);
      if (score > best) {
        best = score;
        peak = k;
      }
    }
  }

  search(lo, hi, 2, 8);
  final coarse = peak;
  best = 0;
  search(max(lo, coarse - 8), min(hi, coarse + 9), 1, 1);
  if (best < .2)
    throw const FormatException(
      'No clear acoustic match. Try a quieter room and a more distinct recording.',
    );
  return (peak * 1000 / 16).round();
}

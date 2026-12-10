import 'package:flutter_test/flutter_test.dart';
import 'package:xy_car_app/src/video/video_latency.dart';

void main() {
  test('capture latency includes upstream delay and corrects clock skew', () {
    const sample = VideoClockSample(
      localSentUs: 1000000,
      boardReceivedUs: 6020000,
      boardSentUs: 6023000,
      localReceivedUs: 1053000,
    );
    expect(sample.valid, isTrue);
    expect(sample.networkUs, 50000);
    expect(sample.uncertaintyMs, 25);
    expect(sample.latencyMs(6100000, 1250000), 145);
    expect(sample.latencyMs(6300000, 1250000), isNull);
  });

  test('clock samples reject impossible processing time and excessive RTT', () {
    const invalid = VideoClockSample(
      localSentUs: 100,
      boardReceivedUs: 1000,
      boardSentUs: 1200,
      localReceivedUs: 150,
    );
    expect(invalid.valid, isFalse);
    expect(invalid.latencyMs(1000, 200), isNull);
    const stale = VideoClockSample(
      localSentUs: 100,
      boardReceivedUs: 1000,
      boardSentUs: 1000,
      localReceivedUs: 3000100,
    );
    expect(stale.valid, isFalse);
  });
}

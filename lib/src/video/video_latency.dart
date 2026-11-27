final class VideoClockSample {
  const VideoClockSample({
    required this.localSentUs,
    required this.boardReceivedUs,
    required this.boardSentUs,
    required this.localReceivedUs,
  });

  final int localSentUs, boardReceivedUs, boardSentUs, localReceivedUs;

  int get networkUs =>
      localReceivedUs - localSentUs - (boardSentUs - boardReceivedUs);
  double get offsetUs =>
      ((boardReceivedUs - localSentUs) + (boardSentUs - localReceivedUs)) / 2;
  double get uncertaintyMs => networkUs / 2000;
  bool get valid =>
      boardSentUs >= boardReceivedUs && networkUs >= 0 && networkUs < 2000000;

  double? latencyMs(int captureUs, int displayedUs) {
    final latency = (displayedUs + offsetUs - captureUs) / 1000;
    if (!valid || latency < 0) return null;
    return latency;
  }
}

enum VideoLatencyStatus {
  synchronizing,
  noTimestamp,
  ready,
  stalled,
  unsupported,
}

typedef VideoLatencyReading = ({
  VideoLatencyStatus status,
  double? milliseconds,
  double? uncertaintyMs,
});

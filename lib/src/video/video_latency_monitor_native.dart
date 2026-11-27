import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'video_latency.dart';

class VideoLatencyMonitor {
  VideoLatencyMonitor({
    required Future<Map<String, dynamic>> Function() readClock,
    required ValueChanged<VideoLatencyReading> onReading,
  }) {
    onReading((
      status: VideoLatencyStatus.unsupported,
      milliseconds: null,
      uncertaintyMs: null,
    ));
  }

  Future<void> attach(RTCRtpReceiver receiver) async {}
  Widget videoView(RTCVideoRenderer renderer) => RTCVideoView(renderer);
  void dispose() {}
}

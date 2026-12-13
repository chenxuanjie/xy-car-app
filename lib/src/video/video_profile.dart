enum VideoResolution {
  p480('480p'),
  p720('720p'),
  p1080('1080p'),
  p1632('1632x1232'),
  p3264('3264x2464');

  const VideoResolution(this.value);

  final String value;

  String label({required bool english}) => switch (this) {
    p720 => english ? '720p (scaled)' : '720p（缩放）',
    p1632 => '1632×1232',
    p3264 => '3264×2464',
    _ => value,
  };

  static VideoResolution fromPreference(String value) =>
      values.firstWhere((resolution) => resolution.value == value);
}

enum VideoFrameRate {
  fps15(15),
  fps25(25),
  fps30(30);

  const VideoFrameRate(this.fps);

  final int fps;
  String get value => '$fps';
  String get label => '$fps fps';

  static VideoFrameRate fromPreference(String value) =>
      values.firstWhere((frameRate) => frameRate.value == value);
}

final class VideoProfile {
  const VideoProfile({required this.resolution, required this.frameRate});

  final VideoResolution resolution;
  final VideoFrameRate frameRate;

  String get path => 'cam_${resolution.value}_${frameRate.fps}';

  @override
  bool operator ==(Object other) =>
      other is VideoProfile &&
      other.resolution == resolution &&
      other.frameRate == frameRate;

  @override
  int get hashCode => Object.hash(resolution, frameRate);
}

enum CameraCaptureMode {
  fullHd(VideoResolution.p1080, VideoFrameRate.fps30, '1920×1080'),
  vga(VideoResolution.p480, VideoFrameRate.fps30, '640×480'),
  fourThree(VideoResolution.p1632, VideoFrameRate.fps30, '1632×1232'),
  eightMegapixel(VideoResolution.p3264, VideoFrameRate.fps15, '3264×2464');

  const CameraCaptureMode(this.resolution, this.maxRate, this.dimensions);

  final VideoResolution resolution;
  final VideoFrameRate maxRate;
  final String dimensions;

  String get id => resolution.value;
  String get label => '$dimensions / ${maxRate.label}';

  List<VideoResolution> get resolutions => [
    if (this == fullHd) VideoResolution.p720,
    resolution,
  ];

  Iterable<VideoFrameRate> get rates =>
      VideoFrameRate.values.where((rate) => rate.fps <= maxRate.fps);

  static CameraCaptureMode? fromId(Object? id) =>
      values.where((mode) => mode.id == id).firstOrNull;

  VideoProfile output(VideoProfile preference) => VideoProfile(
    resolution: resolutions.contains(preference.resolution)
        ? preference.resolution
        : resolution,
    frameRate: rates.contains(preference.frameRate)
        ? preference.frameRate
        : maxRate,
  );
}

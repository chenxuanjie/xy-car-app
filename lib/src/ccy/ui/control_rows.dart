/// 控件词汇表的共享视觉层。
///
/// 生产模块卡与配置驱动卡都从这里取控件，保证两套界面不会漂。
/// 按形状拆成单独文件，便于定位与评审：
///
///   scalar.dart      S1 / S1b 标量与读数行
///   toggle.dart      S4 布尔
///   segmented.dart   S3 枚举（切角键）
///   action.dart      S5 瞬时触发
///   vector_pad.dart  S2 二维向量
///   channels.dart    S7 通道数组
///   threshold.dart   S8 阈值对
///   hold.dart        S5 保压
library;

export 'rows/action.dart';
export 'rows/channels.dart';
export 'rows/hold.dart';
export 'rows/scalar.dart';
export 'rows/segmented.dart';
export 'rows/threshold.dart';
export 'rows/toggle.dart';
export 'rows/vector_pad.dart';

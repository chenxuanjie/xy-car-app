import 'package:flutter/foundation.dart';

/// 渲染器只依赖这一层：它不知道数据来自演示还是真实链路。
abstract class CardRuntime extends ChangeNotifier {
  double number(String id);
  bool flag(String id);
  String text(String id);
  Map<String, double> vector(String id);
  List<Map<String, Object?>> channels(String id);
  Map<String, double> pair(String id);

  void setNumber(String id, double value);
  void setFlag(String id, bool value);
  void setText(String id, String value);
  void setVector(String id, double x, double y);
  void setPair(String id, double low, double high);
  bool holdVector(String id) => false;
  bool visible(String id) => true;
  bool available(String id) => true;
  void release(String id) {}
  void run(String actionId);
}

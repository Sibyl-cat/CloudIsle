import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 全局底部导航栏当前选中的索引 (0: 云盘, 1: 传输中心, 2: 引擎与挂载)
final navigationIndexProvider = StateProvider<int>((ref) => 0);

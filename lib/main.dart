import 'package:anchor_mobile/ui/anchor_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 全应用默认锁竖屏（与 PWA 一致）：只有「知识星球」页允许临时切横屏，
  // 由 `KnowledgePlanetPage` 主动放开、退出时恢复这里的竖屏限制。
  SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  runApp(const ProviderScope(child: AnchorApp()));
}

import 'package:anchor_mobile/l10n/strings.dart';

/// 应用级当前界面语言（单一来源）。
///
/// 职责：给**没有 BuildContext** 的服务层代码（同步客户端错误消息、更新器异常、
/// 本地通知标题等）提供当前双语字典；UI 层仍以 `state.uiPrefs.lang` 为准。
///
/// 写入时机：`WorkbenchNotifier.init()` 读回本地偏好后、`updateUiPrefs()` 切换语言后。
/// 默认 `zh` 仅用于冷启动首帧读偏好之前的极短窗口。
class AppLang {
  AppLang._();

  static String code = 'zh';

  static AnchorStrings get strings => AnchorStrings(code);
}

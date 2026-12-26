import 'dart:io';

import 'package:flutter/services.dart';

/// 设备存储占用分布（v1.9.4 存储空间页「占用分布」卡使用）。
///
/// 字段含义（均来自 `StatFs(applicationInfo.dataDir)` 与 dataDir 实际遍历）：
/// - appBytes：Anchor 应用数据目录（缓存缓存 / 数据库 / 偏好等）实际占用；
/// - totalBytes：应用所在数据分区总容量；
/// - freeBytes：该分区剩余可用空间；
/// - otherBytes：派生值 `totalBytes - freeBytes - appBytes`（其他应用与系统占用）。
///
/// 仅 Android 原生通道可用；非 Android 或通道异常时返回 null，调用方隐藏分布卡。
class DeviceStorageStats {
  const DeviceStorageStats({
    required this.appBytes,
    required this.totalBytes,
    required this.freeBytes,
  });

  final int appBytes;
  final int totalBytes;
  final int freeBytes;

  /// 其他已用空间：分区总量 - 剩余 - 本应用占用（不小于 0）
  int get otherBytes {
    final v = totalBytes - freeBytes - appBytes;
    return v < 0 ? 0 : v;
  }
}

/// 原生存储统计通道封装。
class StorageStatsService {
  StorageStatsService._();

  static const MethodChannel _channel =
      MethodChannel('cn.anchor.anchor_mobile/updater');

  /// 读取设备存储占用分布；失败 / 非 Android 返回 null（由界面隐藏分布卡）
  static Future<DeviceStorageStats?> read() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getStorageStats');
      if (raw == null) return null;
      final app = (raw['appBytes'] as num?)?.toInt() ?? 0;
      final total = (raw['totalBytes'] as num?)?.toInt() ?? 0;
      final free = (raw['freeBytes'] as num?)?.toInt() ?? 0;
      if (total <= 0) return null;
      return DeviceStorageStats(appBytes: app, totalBytes: total, freeBytes: free);
    } catch (_) {
      // 平台通道不可用（非 Android / 旧包）：静默隐藏分布卡
      return null;
    }
  }
}

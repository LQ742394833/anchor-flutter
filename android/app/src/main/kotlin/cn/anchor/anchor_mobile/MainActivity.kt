package cn.anchor.anchor_mobile

import android.content.Intent
import android.os.Build
import android.os.StatFs
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "cn.anchor.anchor_mobile/updater"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 显式开启视图层触感反馈：HapticFeedback.selectionClick() 需要 DecorView 的
        // isHapticFeedbackEnabled 为 true 才会产生震动；部分 ROM 默认关闭该开关，
        // 不主动设置会导致「点击震动」静默失效。
        window.decorView.isHapticFeedbackEnabled = true
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARG", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(path)
                        if (!file.exists()) {
                            result.error("NOT_FOUND", "APK file not found", null)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.fileprovider",
                            file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_ERROR", e.message, null)
                    }
                } else if (call.method == "getStorageStats") {
                    // 存储空间占用分布（v1.9.4）：
                    // appBytes = 应用数据目录（files/cache/databases/shared_prefs 等）实际占用；
                    // totalBytes = 应用所在数据分区总容量；freeBytes = 该分区剩余可用容量。
                    // 遍历 dataDir 可能耗时，放到后台线程执行，避免卡住主线程。
                    Thread {
                        try {
                            val dataDir = applicationInfo.dataDir
                            val appBytes = dirSize(File(dataDir))
                            val stat = StatFs(dataDir)
                            val total = stat.blockCountLong * stat.blockSizeLong
                            val free = stat.availableBlocksLong * stat.blockSizeLong
                            val payload = mapOf(
                                "appBytes" to appBytes,
                                "totalBytes" to total,
                                "freeBytes" to free
                            )
                            runOnUiThread { result.success(payload) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("STORAGE_ERROR", e.message, null) }
                        }
                    }.start()
                } else {
                    result.notImplemented()
                }
            }
    }

    /// 递归统计目录下所有普通文件的字节数（跳过符号链接，单文件失败忽略）
    private fun dirSize(dir: File): Long {
        if (!dir.exists()) return 0L
        var total = 0L
        val stack = ArrayDeque<File>()
        stack.addLast(dir)
        while (stack.isNotEmpty()) {
            val cur = stack.removeLast()
            val children = cur.listFiles() ?: continue
            for (f in children) {
                try {
                    if (f.isDirectory) {
                        if (!f.isSymlink()) stack.addLast(f)
                    } else if (f.isFile) {
                        total += f.length()
                    }
                } catch (_: Exception) {
                    // 单个条目不可读不影响整体统计
                }
            }
        }
        return total
    }

    /// 判断是否为符号链接：用 canonicalPath 与 absolutePath 对比，兼容 minSdk 24（不依赖 API 26 的 NIO）
    private fun File.isSymlink(): Boolean {
        return try {
            canonicalPath != absolutePath
        } catch (_: Exception) {
            false
        }
    }
}

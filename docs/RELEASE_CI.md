# GitHub Actions 托管编译发版与 Android 在线升级配置指南

本项目已集成自动化发版流水线（[.github/workflows/release.yml](../.github/workflows/release.yml)）与 Android 应用内自动下载安装升级（[app_updater.dart](../lib/services/app_updater.dart)）。

---

## 1. 一次性生成固定 Android 签名证书（保证覆盖升级不冲突）

在本地终端执行（JDK 21 已安装于 `D:\Java\jdk-21`）：

```powershell
D:\Java\jdk-21\bin\keytool.exe -genkey -v `
  -keystore anchor-release.jks `
  -keyalg RSA -keysize 2048 -validity 10000 `
  -alias anchor
```

将生成的证书转为 Base64 字符串（用于填入 GitHub Secrets）：

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("anchor-release.jks")) | Set-Clipboard
```

> ⚠️ 请妥善离线保管 `anchor-release.jks` 与密码，**切勿提交到 Git 仓库**（已加入 `.gitignore`）。

---

## 2. 在 GitHub 仓库配置 Secrets

进入你的 GitHub 仓库 → **Settings → Secrets and variables → Actions → New repository secret**，添加以下 4 项：

| Secret 名称 | 说明 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 上一步剪贴板里的 Base64 字符串 |
| `ANDROID_KEYSTORE_PASSWORD` | 生成证书时设置的 keystore 密码 |
| `ANDROID_KEY_ALIAS` | `anchor` |
| `ANDROID_KEY_PASSWORD` | key 密码（通常与 keystore 密码相同） |

### （可选）开启国内 Gitee Releases 镜像（强烈推荐，手机直连飞快）

| Secret 名称 | 说明 |
| --- | --- |
| `GITEE_RELEASE_REPO` | 公开的 Gitee 镜像仓库路径，如 `yourname/anchor-flutter` |
| `GITEE_TOKEN` | 具备 `projects` 权限的 Gitee 私人令牌 |

**两步都做、但失败不阻断发版**（`continue-on-error: true`）：

1. **元数据 + 版本变更正文**：按 tag 查/建 Gitee Release，正文与 GitHub Release 同源，由
   `dart run tools/release_notes.dart v<ver>` 从 `lib/domain/changelog.dart` 生成（`- 【修复】…` / `- 【新增】…` / `- 【优化】…`，≤400 字）；GitHub Release 直接 `body_path: release-notes.md` 并关闭 `generate_release_notes`。

   ```text
   - 【修复】关于页更新卡改为显示本版本的逐条变更内容，不再展示 APK 下载链接与校验信息
   - 【新增】首次启动新增品牌过渡页（图标 + 应用名 + 加载提示），并默认进入「待办」页签…
   ```

   > 为什么不再把下载链接写进正文（v1.9.5 起）：Android 端「检测到新版本」的更新卡与 v1.9.3 的启动升级弹框会**直接展示 Release 正文**，而 v1.9.3 / v1.9.4 客户端没有过滤逻辑，正文写链接时用户看到的就是 APK 地址而不是版本变更内容。下载走 Release 附件（`anchor-flutter-v<ver>-arm64-v8a.apk` + `.sha256`）。
   - 已有 Release 走 `PATCH /releases/{id}`，**整体更新**：必须同时带 `tag_name`、`name`、`target_commitish`，只发 `name/body` 会被 Gitee 返回 400；
   - 正文含中文与换行，统一用 `jq -n --arg ...` 生成 JSON 文件再 `curl --data-binary @file`，避免 shell 转义出错。
2. **附件尽量传**：`attach_files` 先传 64 字节的 `apk.sha256`（几乎必成功），再传约 22 MB 的 `apk`（单文件超时 7 分钟 `--max-time 420`）。
   - 先查 Gitee 该 Release 已有附件，同名存在就跳过 —— workflow_dispatch 重跑同一 tag 不会重复上传；
   - 上传失败（HTTP 非 201）只在 Actions 里打 `::warning::`，不让流水线失败；APK 失败后直接 `break`，不再继续白等；
   - 已知坑：Gitee 免费仓库跨洋上传 22 MB 不稳定，v1.0.3 那次强传耗时 26 分钟并以失败告终，因此后续版本才一度关闭 APK 上传（`58f579e`），现在改为**尽力而为**。

App 内的「检查在线更新」仍**优先请求 Gitee、失败自动回退 GitHub**；Gitee 上有 APK 附件时直接用 Gitee 地址下载，没有时按 tag 拼 GitHub（并走 `gh-proxy.com` 等镜像）下载。

> 历史补偿：若某个已发布版本的 Gitee Release 缺 APK 附件，可在本机用 Gitee OpenAPI 手动补传
> `POST /repos/{owner}/{repo}/releases/{release_id}/attach_files`（form 字段 `file`），或等下一次发版由流水线自动补齐。

---

## 3. 日常发版只需 2 条命令

```bash
git tag v1.0.1
git push origin v1.0.1
```

GitHub Actions 会自动：
1. 跑 `flutter analyze` 与 `flutter test`；
2. 签名编译 `anchor-flutter-v1.0.1-arm64-v8a.apk` 并生成 `.sha256`；
3. 自动创建 GitHub Release（及可选 Gitee Release）；
4. 手机端在 **设置 → 关于锚点 → 检查在线更新** 中点击「下载并覆盖安装」即可无缝升级。

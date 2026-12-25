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

配置后，CI 会在发布 GitHub Release 的同时自动上传 APK 到 Gitee Release，App 内的「检查在线更新」会**优先请求 Gitee、失败自动回退 GitHub**。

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

<!--
SPDX-FileCopyrightText: 2019-Present Christian Kußowski
SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
SPDX-FileCopyrightText: 2026 pnutowo

SPDX-License-Identifier: AGPL-3.0-or-later
-->

<img alt="FluffyChat Banner" src="https://raw.githubusercontent.com/krille-chan/fluffychat/refs/heads/main/assets/logo/img/banner.png">

# FluffyChat (Grok Edition)

[English](../README.md) | **简体中文**

基于开源非营利 [[matrix](https://matrix.org)] 客户端 [FluffyChat](https://github.com/krille-chan/fluffychat)（[Flutter](https://flutter.dev) 构建）的社区分支版本。

本项目基于上游 FluffyChat（`v2.11.6`），保留了完整的标准 Matrix 聊天体验，并加入了可选的 **Grok 风格界面** 与进阶扩展功能。所有新增的界面风格与集成能力均为可选项，随时可以在设置中于经典 FluffyChat 风格和 Grok 风格之间自由切换。

## 界面预览

### 桌面端 & Web（Grok 深色）

![Desktop Grok Chat](screenshots/desktop_chat_dark.png)

### 移动端（Grok 深色）

<table>
  <tr>
    <td align="center"><img alt="Mobile Chat List" src="screenshots/mobile_chat_list_dark.png" width="320"></td>
    <td align="center"><img alt="Mobile Chat View" src="screenshots/mobile_chat_dark.png" width="320"></td>
  </tr>
</table>

### CPA 额度监控面板（可选）

![CPA Quota Dashboard](screenshots/cpa_dashboard_desktop.png)

## 新增特性

- **可切换的 Grok 界面风格**：悬浮胶囊顶栏、圆角层级卡片、通栏助手消息卡片（含语法高亮代码块与一键复制）、统一多选操作栏、话题/线程视图优化，以及桌面/移动端 Web 响应式布局。
- **Hermes Agent 集成** *（可选）*：支持多 Profile 网关配置与内网/公网自动容灾、基于 SSE 的 Matrix 实时运行状态、聊天底部快捷指令栏、按服务商分组的模型选择器，以及结构化会话消息浏览器（工具调用/推理折叠、角色筛选、站内搜索与日期分隔）。如需适配任意版本的 Hermes 或自研 Matrix Agent，请参阅 [Hermes 网关接入指南与 API 契约](HERMES_GATEWAY_API.zh-CN.md)。
- **CPA 额度监控面板** *（可选）*：内置 Codex、Claude、Antigravity、Kimi 与 xAI 账号额度监控，支持桌面端双栏网格布局与只写加密密钥存储。
- **Homeserver 多节点池与会话保护**：单账号支持配置多个 Homeserver 节点并自动故障转移，原生端支持按节点固定 TLS 证书，并增强了启动与加密备份恢复流程。
- **语音听写（Android）**：支持 Android 原生 `SpeechRecognizer` 以及 OpenAI 兼容的 STT 语音转文字服务商预设。
- **UnifiedPush 推送诊断（Android）**：在「扩展功能」中提供仿 Element 风格的 6 步推送诊断页，覆盖通知权限、分发器与 Endpoint 状态、网关连通性、Homeserver Pusher 同步检查、端到端环回推送测试以及脱敏诊断报告导出。
- **Web 端与局域网优化**：局域网 HTTP 剪贴板回退、Web 凭证持久化加密，以及宽屏/窄屏自适应细节修复。

## 上游 FluffyChat 原生特性

- 端到端加密、加密聊天备份、Emoji 验证与交叉签名
- 私聊、群聊、Spaces 空间、话题（Threads）、投票、语音消息与 Matrix RTC 通话
- 自定义表情与贴纸、UnifiedPush 统一推送、Material You 动态取色

## 从源码构建

1. 安装 [Flutter](https://flutter.dev)（版本由 `.fvmrc` 固定，当前为 `3.47.9`）以及 [Rust](https://www.rust-lang.org/tools/install)。
2. 拉取依赖并生成多语言代码：
   ```sh
   flutter pub get
   flutter gen-l10n
   ```
3. 按目标平台构建：
   - **Web**：
     ```sh
     ./scripts/prepare-web.sh # 安装 Vodozemac WASM 绑定（仅首次需要）
     flutter build web --release
     ```
     或在 Windows PowerShell 下运行：`.\scripts\build_and_backup_web.ps1`
   - **Android（ARM64 Release）**：
     在 `android/key.properties`（已 gitignore）中配置签名密钥后执行：
     ```sh
     flutter build apk --release --target-platform android-arm64
     ```
     或在 Windows PowerShell 下运行：`.\scripts\build_and_backup_apk.ps1`
     - 可选环境变量 `FLUFFYCHAT_BACKUP_DIR` 与 `FLUFFYCHAT_FALLBACK_BACKUP_DIR` 用于自动归档构建产物。
     - Android 默认使用 `chat.fluffy.fluffychat.nutuwu` 作为 `applicationId`，以便与官方 FluffyChat 同机共存（如需修改可调整 `android/app/build.gradle.kts` 与 `lib/config/app_config.dart`）。

## 上游与致谢

- [FluffyChat 官网](https://fluffychat.im) · [上游仓库](https://github.com/krille-chan/fluffychat) · [Weblate 翻译](https://hosted.weblate.org/projects/fluffychat/) · [在 Liberapay 赞助上游](https://de.liberapay.com/KrilleChritzelius)
- 感谢 [Christian Kußowski (krille-chan)](https://github.com/krille-chan) 及所有 [FluffyChat 贡献者](https://github.com/krille-chan/fluffychat/graphs/contributors) 创建并维护 FluffyChat。
- Logo 与 Banner 由 [Fabiyamada](https://github.com/fabiyamada) 设计；Emoji 翻译来自 Matrix 基金会（Apache 2.0）。

## 开源许可

与上游 FluffyChat 保持一致，采用 [AGPL-3.0-or-later](../LICENSE) 许可协议开源。

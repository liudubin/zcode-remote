# ZCodeLocal — iPhone 本地跑 ZCode（内嵌 node24 + zcode CLI）

越狱设备（roothide 等）免 VM 直接运行 zcode 的独立 iOS App。

## 架构
- App（UIKit 聊天界面）内嵌 `runtime/`：
  - `node24`：官方 node v24.9.0 darwin-arm64 二进制，打 LC_BUILD_VERSION 补丁（macos→ios）+ ldid 越狱签名
  - `zcode/`：zcode-community-cli 0.18.0 + 依赖（已剪枝 TUI/开发依赖 ~66MB）
- 首启把 runtime 拷到 Documents/zhome，`HOME=zhome` 起 node 子进程跑 zcode.cjs headless（--prompt --json），解析 sessionId/response/usage

## 构建（GitHub Actions）
push 到 zcode-local 分支或手动 dispatch → macos runner：
1. assemble_runtime.sh：下载 node 官方 darwin-arm64 → patch_macho.py 改平台 → ldid 签名；npm 装并剪枝 zcode
2. xcodegen → xcodebuild 未签名 → ldid 签 app 二进制（entitlements: platform-application + no-sandbox + no-container）→ 塞 runtime → IPA + roothide deb（/var/jb/Applications）→ Release

## 使用
- 安装 deb（Filza）或 IPA；首次进 App 点右上角 ⚙ 填 API key（z.ai 或 bigmodel），通道同 zc-key
- 纯 headless 通道：api.type=openai-chat-completions @ /api/paas/v4（绕开 CLI 内部把 anthropic 路径重写到 ultra 网关的坑，纯 API key 在 ultra 网关必 401）
- 会话保持（--resume）、/new、模型 glm-4.7（可改 personalModelIds）

## 已知边界
- headless 单轮模式（无 TUI；opentui wasm 依赖已剪）
- node 子进程 exec 需越狱签名权限：deb 装 /var/jb/Applications 最稳；IPA 装容器需 roothide 类 amfid 放行 entitlements

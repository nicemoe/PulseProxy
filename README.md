# Pulse — iOS 现代极简网络抓包与调试工具

**Pulse** 是一款面向 iOS 开发者的原生本地 HTTP / HTTPS 抓包与接口调试 App，采用 **SwiftUI (iOS 17+)** + **NetworkExtension (`NEPacketTunnelProvider`)** + **纯原生 `Network.framework` / `Security.framework` / `SQLite3`** 构建，**零第三方依赖**，开箱即编译。

---

## 核心功能

1. **现代化极简 UI**
   - 遵循 iOS 原生设计语言，支持浅色 / 深色模式自适应。
   - 等宽字体展示 URL、状态码、耗时与体积；Method 与状态码采用克制的色标胶囊。
   - 抓包首页集成一键启停卡片、实时统计（请求数 / HTTPS / 异常数）与快捷筛选胶囊。

2. **完整的 HTTPS 抓包解密（MITM）**
   - **纯 Swift 原生 X.509 v3 CA 引擎**（`Shared/Crypto/ASN1DER.swift` & `CertificateAuthority.swift`）：本地生成 2048-bit RSA 根证书与按域名动态签发叶子证书（支持 SAN `dNSName` 与 IPv4/IPv6，严格符合 Apple 398 天叶子证书有效期规范）。
   - **一键 Safari 安装描述文件**：App 内置轻量本地服务（`127.0.0.1:8899`）生成 `.mobileconfig`，引导用户完成系统安装与完全信任。
   - **HTTPS 直通白名单**：支持通配符（如 `*.apple.com`），遇到开启 SSL Pinning 的 App 可在请求详情右上角一键加入直通白名单。
   - **自动解压响应体**：原生支持 `gzip`、`deflate` 与 `br`（Brotli）解码。

3. **请求重放 & 编辑重放（Composer）**
   - **一键快速重放**：列表右滑或详情页点击「一键重放」，直接发出真实请求并自动归档至历史记录（带「重放」标签）。
   - **编辑并重放**：自由修改 Method、URL、Headers（增删改与单条开关）、Request Body（支持 JSON 一键格式化校验），发送后实时预览响应结果。
   - **手动构造请求**：支持从零构建 HTTP/HTTPS 测试请求。
   - **cURL & HAR 导出**：任意单条请求支持一键复制 `curl` 命令；任意历史会话支持导出标准 HAR 1.2 文件分享。

4. **历史抓包归档与全文检索**
   - 基于 App Group 共享容器内的 **SQLite3 (WAL 模式)** 持久化存储，主 App 与 NetworkExtension 并发安全读写。
   - 按抓包会话自动分组（今天 / 昨天 / 更早），支持会话重命名、删除与域名概览。
   - **跨全部历史会话实时搜索**：支持按 **全部 / 域名 / 路径 / 内容（请求体 & 响应体）/ 请求头** 分类检索，支持空格分隔多关键词 AND 匹配，并在结果列表展示命中上下文片段。
   - 支持按 Method、状态码（2xx/3xx/4xx/5xx/错误）、Content-Type（JSON/HTML/图片/表单/文本）、仅 HTTPS、仅重放组合过滤。
   - 详情页 Body 查看器内置 **JSON 语法高亮格式化 / 原始文本 / Hex Dump / 图片预览**，并支持 **Body 内关键词高亮搜索**。

---

## 目录结构

```text
├── project.yml                         # XcodeGen 工程描述文件
├── PulseProxy.xcodeproj/               # 可直接在 Xcode 打开的工程文件
├── Shared/                             # App 与 Tunnel Extension 共享核心层
│   ├── Config/AppConfig.swift          # Bundle ID、App Group、端口与跨进程通知配置
│   ├── Models/                         # CapturedFlow / CaptureSession / ProxySettings
│   ├── Storage/CaptureDatabase.swift   # WAL 模式 SQLite3 存储与多字段检索引擎
│   ├── Crypto/                         # 纯 Swift ASN.1 DER 编码器 & X.509 本地 CA
│   └── Utilities/                      # gzip/deflate/br 解压、cURL/HAR 导出、JSON/Hex 格式化
├── PacketTunnelExtension/              # NEPacketTunnelProvider 网络扩展
│   ├── PacketTunnelProvider.swift      # 本地代理隧道配置（不劫持非 HTTP 流量）
│   └── Proxy/                          # HTTP/1.1 流式解析器 & Ephemeral Loopback TLS MITM 代理
└── PulseProxyApp/                      # SwiftUI 主应用
    ├── Services/                       # VPNManager / LocalCertServer / ReplayService / SampleTrafficService
    ├── ViewModels/                     # CaptureViewModel / HistoryViewModel / SettingsViewModel
    ├── Theme/DesignSystem.swift        # 极简视觉系统与通用组件
    └── Views/                          # Capture / Inspector / Replay / History / Settings
```

---

## 在 macOS / Xcode 上编译运行

### 1. 打开工程
- 直接双击打开 `PulseProxy.xcodeproj`（或若已安装 [XcodeGen](https://github.com/yonaskolb/XcodeGen)，可执行 `xcodegen generate` 重新生成）。

### 2. 配置签名与 Capabilities（真机运行必需）
由于 iOS `NetworkExtension (Packet Tunnel)` 需要付费 Apple Developer 账号（$99/年）开启对应 Capability：
1. 在 Xcode 中分别选中 **`PulseProxy`** 和 **`PacketTunnelExtension`** 两个 Target → **Signing & Capabilities**。
2. 选择你的 **Team**，并将两个 Target 的 **Bundle Identifier** 改为你自己的唯一前缀，例如：
   - App: `com.yourname.pulse`
   - Extension: `com.yourname.pulse.tunnel`
3. 确认两个 Target 均勾选了：
   - **Network Extensions** → `Packet Tunnel`
   - **App Groups** → `group.com.yourname.pulse`（两个 Target 必须完全一致！）
4. 同步修改 [`Shared/Config/AppConfig.swift`](Shared/Config/AppConfig.swift) 中的 3 个常量：
   ```swift
   public static let appBundleIdentifier = "com.yourname.pulse"
   public static let tunnelBundleIdentifier = "com.yourname.pulse.tunnel"
   public static let appGroupIdentifier = "group.com.yourname.pulse"
   ```
   同时更新两份 `.entitlements` 文件中的 `com.apple.security.application-groups`。

### 3. 在真机上开启 HTTPS 抓包
1. 运行 App 至 iPhone，进入 **「设置 → 根证书安装与信任指引」**（或首页卡片点击「HTTPS 证书」）。
2. 点击 **「一键安装 CA 证书」**，在 Safari 弹出提示中点击「允许」下载描述文件。
3. 打开系统 **设置 → 通用 → VPN 与设备管理**，安装 `Pulse Local Root CA` 描述文件。
4. 打开系统 **设置 → 通用 → 关于本机 → 证书信任设置**，开启 **`Pulse Local Root CA`** 的完全信任开关。
5. 返回 Pulse 首页点击 **「开始」**，授权添加 VPN 配置后即可开始抓取本机所有 HTTP / HTTPS 流量。

### 4. 在 iOS Simulator 中快速体验
iOS 模拟器不支持启动 `NEPacketTunnelProvider` VPN 隧道，但你可以直接在模拟器运行 App，并在首页点击 **「生成示例抓包」** 或 **「发送测试请求」**，即可完整体验极简 UI、JSON 语法高亮、历史全文检索（按域名 / Body 内容 / Header）以及真实请求编辑与重放功能。

---

## 常见问题

- **部分 App 开启 HTTPS 解密后无法联网？**  
  这是因为目标 App 启用了证书绑定（SSL Pinning），拒绝了用户根证书。可在失败的 `CONNECT` 请求详情右上角点击「跳过该域名的 HTTPS 解密」，或在「设置 → HTTPS 直通白名单」中添加该域名（支持 `*.domain.com`）。
- **重放请求会被抓包隧道重复记录吗？**  
  不会。`ReplayService` 使用独立的 `URLSessionConfiguration.ephemeral` 并显式绕过系统代理，由重放引擎自身写入带「重放」标记的单条记录。

# 安全策略

## 隐私与安全原则

KeyPilot 作为常驻后台的 macOS 快捷键工具，需要「辅助功能」与「自动化（访达）」权限以实现窗口控制、媒体键发送和打开访达窗口。本项目坚持以下原则：

- **不联网**：不包含任何网络请求、埋点、遥测或自动上报逻辑。
- **不记录输入**：仅响应用户启用的特定全局快捷键组合，不监听或存储普通键盘输入。
- **不写敏感日志**：LaunchAgent 输出重定向至 `/dev/null`，所有配置仅保存在本地 `~/Library/Preferences/local.tgs.keypilot.plist`。

## 支持的版本

目前仅对最新发布的版本提供安全修复。

## 报告安全漏洞

如果你发现了潜在的安全隐患（例如权限越界、安装包脚本安全问题、意外泄露系统信息等），请**不要**直接在公开 Issue 中披露细节。

请通过以下方式私下联系维护者：

- 使用 GitHub 仓库的 **Security › Advisories › Report a vulnerability**（私密漏洞报告）功能；或
- 发送邮件至维护者邮箱：[guosheng.tan.smart@gmail.com](mailto:guosheng.tan.smart@gmail.com)。

请在报告中尽量包含：

1. 漏洞描述及潜在影响；
2. 复现步骤或验证方法；
3. 你的 macOS 版本与 KeyPilot 版本。

我们会在收到报告后尽快确认并跟进修复。

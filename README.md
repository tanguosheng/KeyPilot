# KeyPilot

[![Release](https://img.shields.io/github/v/release/tanguosheng/KeyPilot?label=Release)](https://github.com/tanguosheng/KeyPilot/releases/latest)
[![Build](https://github.com/tanguosheng/KeyPilot/actions/workflows/build.yml/badge.svg)](https://github.com/tanguosheng/KeyPilot/actions/workflows/build.yml)
[![Platform](https://img.shields.io/badge/macOS-12.0%2B-blue)](#安装与权限)
[![License](https://img.shields.io/github/license/tanguosheng/KeyPilot)](LICENSE)

一个常驻后台的 macOS 小工具，内置常用全局快捷键（并支持自定义任意应用启动快捷键）：

| 功能 | 默认快捷键 |
| --- | --- |
| 打开访达（每次新建窗口，可自定义位置） | ⌘E |
| 最小化当前窗口（连续按可依次最小化） | ⌘esc |
| 显示桌面 / 恢复窗口 | ⌘D |
| 打开系统设置（默认未启用，位于“应用启动”） | ⌥P |
| 播放 / 暂停（音乐） | ⌥G |
| 上一曲（音乐） | ⌥D |
| 下一曲（音乐） | ⌥F |
| 音量增大（默认未启用） | ⌥↑ |
| 音量减小（默认未启用） | ⌥↓ |
| 静音 / 取消静音（默认未启用） | ⌥M |
| 打开应用圆盘（磨砂环形快速启动器） | ⌥ |

在“应用程序”中打开 KeyPilot 会显示设置窗口，顶部工具栏提供带图标的“窗口与系统”“音乐控制”“应用启动”“应用圆盘”“软件设置”五个选项卡（“触发提示”、“菜单栏”与“关于”合并在“软件设置”中；“应用启动”支持自由添加或删除任意系统应用的快捷键；“应用圆盘”支持独立配置磨砂透明环形启动器）。修改先暂存，点击“保存”立即生效并弹出自动消失的“保存成功”提示（窗口保持打开，保存按钮恢复置灰）；直接关闭窗口会放弃未保存的修改。关闭设置窗口后应用继续在后台运行，没有 Dock 图标。快捷键触发时，屏幕中央会短暂显示该快捷键（深灰圆角卡片、白色大字），可在设置中开关、调整停留/淡出时间与颜色。

## 界面预览

### 应用圆盘

<p align="center">
  <img src="docs/images/radial-launcher.png" alt="应用圆盘" width="640">
</p>

<p align="center"><sub>磨砂透明环形启动器（默认单按 <code>⌥</code> 触发）：支持悬停高亮、图标自适应缩放与单修饰键长按唤出。</sub></p>

### 设置界面与触发提示

| 窗口与系统 | 音乐控制 |
| :---: | :---: |
| <img src="docs/images/settings-system.png" alt="窗口与系统设置" width="400"> | <img src="docs/images/settings-music.png" alt="音乐控制设置" width="400"> |
| **应用启动** | **应用圆盘设置** |
| <img src="docs/images/settings-custom-apps.png" alt="应用启动设置" width="400"> | <img src="docs/images/settings-radial.png" alt="应用圆盘设置" width="400"> |
| **软件设置** | **快捷键触发提示** |
| <img src="docs/images/settings-general.png" alt="软件设置" width="400"> | <img src="docs/images/toast-hud.png" alt="快捷键触发提示 HUD" width="400"> |

## 工程结构

```
KeyPilot/
├── Package.swift                     Swift Package 定义
├── Info.plist                        App 元数据（LSUIElement 等）
├── Sources/KeyPilot/
│   ├── App/                          应用入口与协调器（main / AppDelegate / AppCoordinator）
│   ├── Core/                         全局常量与权限服务
│   ├── Models/                       热键定义、偏好设置与持久化存储
│   ├── Services/                     HotKeys / Launch / Media / Window 业务服务
│   └── UI/                           Common / Radial / Settings / StatusBar / Toast 界面模块
├── Tests/KeyPilotTests/              核心逻辑单元测试
├── Resources/AppIcon.icns            应用图标
├── docs/images/                      README 功能预览截图
├── Scripts/build-app.sh              构建通用二进制 App
├── Scripts/build-pkg.sh              生成安装包
├── Packaging/scripts/postinstall     安装包脚本
└── dist/                             构建产物
```

## 构建

```bash
./Scripts/build-app.sh   # 通用二进制，ad-hoc 签名 → dist/KeyPilot.app
./Scripts/build-pkg.sh   # → dist/KeyPilot-<版本>.pkg
```

需要 Xcode 命令行工具。安装包的 postinstall 会为当前登录用户写入 LaunchAgent，并在升级时清理旧的辅助功能与自动化授权（ad-hoc 签名与二进制指纹绑定）。

## 安装与权限

- 前往 [Releases](https://github.com/tanguosheng/KeyPilot/releases/latest) 页面下载最新的 `KeyPilot-<版本>.pkg`（推荐，自动安装到 `/Applications/KeyPilot.app` 并配置开机启动），或下载 `KeyPilot-<版本>.app.zip` 解压后拖入 `/Applications` 并自行创建 `~/Library/LaunchAgents/local.tgs.keypilot.plist`。
- 首次运行需在「系统设置 › 隐私与安全性 › 辅助功能」勾选 KeyPilot；没有该权限时“打开访达”和“打开系统设置”仍可用，“最小化窗口”“显示桌面”和音乐快捷键不工作。
- “打开访达”还需要“自动化 › 访达”权限；拒绝时会退化为打开或激活已有窗口。未授权时可在「软件设置 › 系统权限」点击「前往设置」主动触发系统授权弹窗。
- 应用为 ad-hoc 签名、未公证。在别的 Mac 上被 Gatekeeper 拦截时，右键 App 选择“打开”，或到「隐私与安全性」点“仍要打开”。
- 重新构建后签名指纹会变化，辅助功能和自动化权限需要重新勾选。

## 快捷键定制

- 每行包含功能、快捷键和“启用”勾选框；取消勾选并保存后停用该功能。
- 每个快捷键每次按下只触发一次：同一次按下产生的重复事件（按住不放、按键抖动或重复投递）会被忽略，松开按键后才接受下一次按下，因此仍可快速连续按 ⌘Esc。
- 点击快捷键框后按下新组合键即可重新绑定：组合键需含 ⌘、⌥、⌃ 之一，F1–F20 可单独使用；Esc 取消，重复时提示冲突。
- 「打开位置」自定义“打开访达”的文件夹（默认主目录）；文件夹被移动或删除时自动回到主目录。
- 「应用启动」支持点击“+ 添加应用…”选择系统中的任意应用并配置全局快捷键，也可随时勾选停用或点击删除图标移除自定义项。
- 「应用圆盘」提供磨砂透明环形应用启动器（默认 `⌥` 触发）：
  - 仅应用圆盘支持单修饰键（`⌥` / `⌘` / `⌃` / `⇧`）及普通组合键触发；触发方式可选“按住打开，松开收起”（默认，可配置 0–2000 毫秒长按触发时间，以及可选的“松开按键直接打开指向的应用”）或“按一下打开 / 关闭”。单修饰键长按延迟期间按下组合快捷键会自动取消本次弹出，不干扰日常快捷键（如 `⌘C`、`⌘V`、`⌥Space`）。
  - 支持自定义弹出位置（默认“固定在屏幕中央”，也可选“跟随鼠标指针”）和圆盘磨砂底色（支持透明度）；图标与圆环尺寸会根据应用数量自动缩放防止重叠。
  - 点击“+ 添加应用…”可通过带搜索和复选框的列表批量多选应用（或“浏览其他位置…”），支持移至最前、上移、下移、移至最后与删除；打开已最小化的应用时会自动弹出其最小化窗口。
- 「触发提示」「菜单栏」与「关于」位于「软件设置」选项卡：可开关触发提示并调整停留/淡出时间（0–5000 毫秒，默认 600/200）及背景、文字颜色，控制是否在菜单栏显示图标，也可查看版本、作者署名、联系邮箱与 GitHub 仓库/反馈入口。
- 「软件设置 › 关于」提供更新功能：「自动检查更新」默认开启，应用启动约 8 秒后及之后每 24 小时读取 GitHub Releases Atom 源（带 `If-None-Match` 缓存，不占用 GitHub API 匿名限额），发现新版本时弹窗展示更新说明，可选择「立即更新」「稍后提醒」或「跳过此版本」，也可随时点击「检查更新」手动检查；有新版本时菜单栏右键菜单会出现「发现新版本 vX…」入口。
- 点击「立即更新」会下载对应版本的 `KeyPilot-<版本>.pkg` 并校验 `SHA256SUMS.txt`，随后弹出一次系统管理员授权执行 `installer` 安装；安装包的 postinstall 会重置权限并重新拉起新版本（更新后需重新勾选辅助功能与访达自动化，与手动安装一致）。
- 「恢复默认」重置快捷键和提示设置，仍需点击“保存”生效。
- 「窗口行为」可开关“切换应用时自动展开最小化窗口”（默认开启）：用 ⌘Tab 等方式切到已最小化的应用时，自动把窗口弹出来；不处理“访达”，因为点击桌面也会激活访达，自动展开会造成误触发。按键仍按住 ⌘ 时（例如连续按 ⌘Esc）不会触发，避免与最小化级联互相打断。
- 「在菜单栏显示图标」控制菜单栏图标；关闭后应用仍在后台运行，再次打开 App 可显示设置窗口。

设置保存在 `~/Library/Preferences/local.tgs.keypilot.plist`。菜单栏图标左键打开设置，右键提供设置、关于 KeyPilot、退出。

## 说明

- “显示桌面”调用系统自带的“显示桌面”快捷键（默认 fn+F11），会读取当前绑定，因此兼容台前调度。
- “音乐快捷键”通过发送系统标准媒体键事件（F7 / F8 / F9 及 F10 / F11 / F12 音量静音键）在全局控制当前活跃的音乐软件与系统音量（如 Apple Music、网易云音乐、QQ音乐、Spotify 等），保证不同播放器快捷键一致。
- “打开访达”通过自动化新建窗口，窗口位置完全交给访达，与系统默认一致。
- 同一时间只运行一个实例：安装版与 `dist/` 里的副本共用同一标识，若已有实例在运行，新启动的副本会自行退出，避免同一次按键被执行两次。
- 除「检查更新」访问 GitHub Releases 外不联网、不录屏、不监听键盘，不写日志；LaunchAgent 的输出指向 `/dev/null`。

## 作者与反馈

- **作者**：TGS
- **联系邮箱**：[guosheng.tan.smart@gmail.com](mailto:guosheng.tan.smart@gmail.com)
- **问题反馈**：[GitHub Issues](https://github.com/tanguosheng/KeyPilot/issues)

## 更新日志与开源协议

- 版本变更记录见 [CHANGELOG.md](CHANGELOG.md)。
- 本项目基于 [MIT License](LICENSE) 开源。

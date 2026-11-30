# 贡献指南

感谢你对 **KeyPilot** 的关注！欢迎提交 Issue、功能建议和 Pull Request。

## 开发环境要求

- macOS 12.0 或更高版本
- Xcode Command Line Tools（可通过 `xcode-select --install` 安装）

## 本地构建与运行

```bash
# 1. 克隆仓库
git clone https://github.com/tanguosheng/KeyPilot.git
cd KeyPilot

# 2. 构建通用二进制 App（输出至 dist/KeyPilot.app）
./Scripts/build-app.sh

# 3. 可选：构建安装包（输出至 dist/KeyPilot-<版本>.pkg）
./Scripts/build-pkg.sh
```

> **提示**：本地重新构建会改变 ad-hoc 签名指纹。如果辅助功能或自动化权限失效，请前往「系统设置 › 隐私与安全性」重新勾选 KeyPilot。

## 提交代码流程

1. Fork 本仓库并从 `main` 分支创建新的功能或修复分支：
   ```bash
   git checkout -b feat/your-feature-name
   ```
2. 保持改动聚焦、清晰，遵循仓库内 `.editorconfig` 的缩进与格式约定。
3. 在本地执行 `./Scripts/build-app.sh` 与 `./Scripts/build-pkg.sh` 确认编译打包通过，并实际验证快捷键触发及权限行为。
4. 推荐使用简洁明了的提交信息（例如 `feat: ...`、`fix: ...`、`docs: ...`、`refactor: ...`）。
5. 推送分支并提交 Pull Request，按模板填写变更说明与测试情况。

## 问题反馈

- 提交 Bug 时，请优先使用 Bug 报告模板，并附上 macOS 版本、芯片架构（Apple Silicon / Intel）及复现步骤。
- 提出新功能建议前，请先搜索已有的 Issue，避免重复提交。
- 安全相关问题请参考 [SECURITY.md](SECURITY.md)，不要在公开 Issue 中直接披露敏感漏洞细节。

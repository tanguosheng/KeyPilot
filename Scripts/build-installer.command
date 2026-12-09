#!/bin/bash
# 一键编译通用二进制 App 并生成 macOS 安装包（支持在访达中双击运行）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

on_error() {
    local exit_code=$?
    echo ""
    echo "❌ 编译或打包失败（退出码：$exit_code）。请查看上方日志排查问题。"
    exit "$exit_code"
}
trap on_error ERR

echo "=========================================="
echo "  KeyPilot 一键编译与打包"
echo "=========================================="

if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null 2>&1 || ! command -v pkgbuild >/dev/null 2>&1; then
    echo ""
    echo "❌ 未检测到完整的 Xcode 命令行工具（需要 swiftc 与 pkgbuild）。"
    echo "请先在终端运行以下命令安装后重试："
    echo "  xcode-select --install"
    exit 1
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT/Info.plist")
OUTPUT="$ROOT/dist/KeyPilot-$VERSION.pkg"
SECONDS=0

echo "项目目录：$ROOT"
echo "当前版本：v$VERSION"
echo ""

echo "[1/2] 正在编译通用二进制 App（x86_64 + arm64）并执行 ad-hoc 签名..."
bash "$ROOT/Scripts/build-app.sh"
echo ""

echo "[2/2] 正在生成 macOS 安装包..."
bash "$ROOT/Scripts/build-pkg.sh"
echo ""

SIZE=$(du -h "$OUTPUT" | awk '{print $1}')
echo "=========================================="
echo "✅ 打包完成！耗时 ${SECONDS} 秒"
echo "   安装包：$OUTPUT（$SIZE）"
echo "=========================================="

if [ "${KEYPILOT_NO_REVEAL:-0}" != "1" ]; then
    open -R "$OUTPUT" >/dev/null 2>&1 || true
fi

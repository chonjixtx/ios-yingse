#!/bin/bash
# RootHide 原生构建脚本：在 Mac 上执行 bash build.sh
set -e
export LC_ALL=C

# 1) 安装 roothide 版 theos（首次执行）：
#    bash -c "$(curl -fsSL https://raw.githubusercontent.com/roothide/theos/master/bin/install-theos)"
#    安装后一般位于 ~/theos
THEOS_DIR="${THEOS:-$HOME/theos}"
if [ ! -d "$THEOS_DIR" ]; then
  THEOS_DIR="$HOME/theos-roothide"
fi
export THEOS="$THEOS_DIR"

# 2) 选择 SDK：优先用环境中指定的，否则用 theos 自带的最高版本
if [ -z "$SYSROOT" ]; then
  SDK_CANDIDATE=$(ls -d "$THEOS"/sdks/iPhoneOS*.sdk 2>/dev/null | sort -V | tail -n 1)
  if [ -n "$SDK_CANDIDATE" ]; then
    export SYSROOT="$SDK_CANDIDATE"
  fi
fi

echo "[*] THEOS = $THEOS"
echo "[*] SYSROOT = ${SYSROOT:-<theos default>}"
echo "[*] scheme = roothide, arch = arm64e"

cd "$(dirname "$0")"
make clean || true
make package THEOS_PACKAGE_SCHEME=roothide

echo ""
echo "[*] 完成。deb 位于:"
ls -1 packages/*.deb 2>/dev/null || true

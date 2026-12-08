#!/bin/bash
# Lenovo Y9000X (i5-12500H + Iris Xe + RTX 3060) macOS 26 Tahoe 系统层一键安装脚本
# 用法:
#   检查包完整性: bash install-system.sh --check
#   正式安装:     sudo bash install-system.sh
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export COPYFILE_DISABLE=1

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TGZ="$SCRIPT_DIR/SystemOverlay.tar.gz"
EFI_CFG="$SCRIPT_DIR/EFI/OC/config.plist"
KC="/Library/KernelCollections/AuxiliaryKernelExtensions.kc"
KB="/System/Library/KernelCollections/BootKernelExtensions.kc"
KS="/System/Library/KernelCollections/SystemKernelExtensions.kc"
EXT="/Library/Extensions"

CHECK_ONLY=0
if [ "${1:-}" = "--check" ]; then
  CHECK_ONLY=1
fi

echo "== [1/4] 校验打包文件完整性 =="
[ -f "$TGZ" ] || { echo "错误：缺少 $TGZ" >&2; exit 1; }
[ -f "$EFI_CFG" ] || { echo "错误：缺少 $EFI_CFG" >&2; exit 1; }
/usr/bin/plutil -lint "$EFI_CFG" >/dev/null
/usr/bin/tar -tzf "$TGZ" >/dev/null
echo "  • EFI/OC/config.plist 语法校验通过"
echo "  • SystemOverlay.tar.gz 归档校验通过"

if [ "$CHECK_ONLY" -eq 1 ]; then
  echo "✅ --check 校验全部通过（未修改系统）。"
  exit 0
fi

if [ "$(uname -m)" != "x86_64" ]; then
  echo "错误：仅支持 x86_64 Intel 黑苹果。" >&2
  exit 1
fi

VER=$(sw_vers -productVersion)
MAJ=${VER%%.*}
if [ "$MAJ" != "26" ]; then
  echo "警告：当前系统为 macOS $VER，本包针对 macOS 26 (Tahoe) 构建。" >&2
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "请使用 sudo 运行安装脚本：" >&2
  echo "  sudo bash \"$0\"" >&2
  exit 1
fi

SIPS=$(csrutil status 2>/dev/null || true)
if printf '%s\n' "$SIPS" | grep -qE 'status: enabled\.|Filesystem Protections: enabled'; then
  echo "错误：SIP 未关闭，无法写入 /Library/Extensions 与重建 AuxKC。" >&2
  echo "请先确认已使用本包 EFI 引导（csr-active-config 已配置关闭 SIP）并重启后再运行。" >&2
  exit 1
fi

TS=$(date +%Y%m%d-%H%M%S)
BK="/var/tmp/y9000x-pack-backup-$TS"
mkdir -p "$BK"
if [ -f "$KC" ]; then
  cp -p "$KC" "$BK/AuxiliaryKernelExtensions.kc.bak"
fi

restore_kc() {
  echo "❌ AuxKC 重建失败，正在还原原 AuxKC..." >&2
  if [ -f "$BK/AuxiliaryKernelExtensions.kc.bak" ]; then
    cp -p "$BK/AuxiliaryKernelExtensions.kc.bak" "$KC.rb"
    chown root:wheel "$KC.rb" && chmod 644 "$KC.rb"
    mv -f "$KC.rb" "$KC"
  fi
  exit 1
}

echo "== [2/4] 解压系统驱动、GPU Bundle、HiDPI 覆写与守护进程到 /Library =="
/usr/bin/tar --no-same-owner -xzf "$TGZ" -C /

# 统一修正关键目录权限与属主
for p in \
  /Library/Extensions/AppleIntelTGLCompat.kext \
  /Library/Extensions/AppleIntelTGLGraphics.kext \
  /Library/Extensions/AppleIntelTGLGraphicsFramebuffer.kext \
  /Library/Extensions/NVRM.kext \
  /Library/Extensions/NVRMFB.kext \
  /Library/Extensions/NVRMAGDC.kext \
  /Library/Extensions/NVAccel.kext \
  /Library/Extensions/NMXAudio.kext \
  /Library/Extensions/RazerSSTMicrophone.kext \
  /Library/GPUBundles/AppleIntelTGLGraphicsGLDriver.bundle \
  /Library/GPUBundles/AppleIntelTGLGraphicsMTLDriver.bundle \
  /Library/GPUBundles/AppleIntelTGLGraphicsVADriver.bundle \
  /Library/GPUBundles/XeCompilerAdapter.bundle \
  /Library/GPUBundles/XeOpenCL \
  /Library/GPUBundles/NVMTLDriver.bundle \
  /Library/GPUBundles/nvmtl \
  /Library/GPUBundles/nvmtl-allow.txt \
  /Library/Displays/Contents/Resources/Overrides/DisplayVendorID-e6f \
  /Library/NullMoth \
  "/Library/Application Support/LegionPowerProfile"; do
  [ -e "$p" ] && chown -R root:wheel "$p"
done

mkdir -p /Library/GPUBundles/nvmtl/aircache /Library/GPUBundles/nvmtl/spvcache
chown _windowserver:wheel /Library/GPUBundles/nvmtl/aircache /Library/GPUBundles/nvmtl/spvcache 2>/dev/null || true

for plist in \
  /Library/LaunchDaemons/com.nullmoth.backlight.plist \
  /Library/LaunchDaemons/com.nullmoth.bootguard.plist \
  /Library/LaunchDaemons/com.nullmoth.gamemode.plist \
  /Library/LaunchDaemons/com.nullmoth.recover.plist \
  /Library/LaunchDaemons/local.legion.hybridpm-power.plist \
  /Library/LaunchDaemons/local.legion.microphone.plist \
  /Library/LaunchAgents/com.nullmoth.gamemode.indicator.plist; do
  if [ -f "$plist" ]; then
    chown root:wheel "$plist"
    chmod 644 "$plist"
  fi
done

echo "== [3/4] 开启 WindowServer HiDPI 分辨率选项 =="
/usr/bin/defaults write /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled -bool YES

echo "== [4/4] 重建 AuxiliaryKernelExtensions.kc（约 1 分钟）=="
WORK=$(/usr/bin/mktemp -d /Library/KernelCollections/.Y9000XPack.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

ARGS=(create -n aux -x -z -V release --allow-missing-kdk --no-authentication)
ARGS+=(-r "$EXT")
[ -d /Library/Apple/System/Library/Extensions ] && ARGS+=(-r /Library/Apple/System/Library/Extensions)
[ -d /Library/Filesystems/macfuse.fs/Contents/Extensions/26 ] && ARGS+=(-r /Library/Filesystems/macfuse.fs/Contents/Extensions/26)

for kext in "$EXT"/*.kext; do
  [ -d "$kext" ] && ARGS+=(-p "$kext")
done
[ -d /Library/Apple/System/Library/Extensions/AppleMobileDevice.kext ] && ARGS+=(-p /Library/Apple/System/Library/Extensions/AppleMobileDevice.kext)
[ -d /Library/Filesystems/macfuse.fs/Contents/Extensions/26/macfuse.kext ] && ARGS+=(-p /Library/Filesystems/macfuse.fs/Contents/Extensions/26/macfuse.kext)

/usr/bin/kmutil "${ARGS[@]}" -B "$KB" -S "$KS" -A "$WORK/AuxiliaryKernelExtensions.kc" > "$BK/kmutil.log" 2>&1 || {
  tail -n 30 "$BK/kmutil.log" >&2
  restore_kc
}

INS=$(/usr/bin/kmutil inspect -a x86_64 -A "$WORK/AuxiliaryKernelExtensions.kc")
for req in \
  org.b00t0x.AppleIntelTGLCompat \
  com.apple.driver.AppleIntelTGLGraphics \
  com.apple.driver.AppleIntelTGLGraphicsFramebuffer \
  com.nullmoth.NVRM \
  com.nullmoth.NVRMFB \
  com.nullmoth.NVAccel \
  com.nullmoth.NVRMAGDC \
  com.nullmoth.NMXAudio \
  local.markplacer.RazerSSTMicrophone; do
  if ! printf '%s\n' "$INS" | grep -qw "$req"; then
    echo "错误：新 AuxKC 缺少必需驱动 $req！" >&2
    restore_kc
  fi
done

chown root:wheel "$WORK/AuxiliaryKernelExtensions.kc"
chmod 644 "$WORK/AuxiliaryKernelExtensions.kc"
mv -f "$WORK/AuxiliaryKernelExtensions.kc" "$KC"
rm -rf "$WORK"
trap - EXIT

echo ""
echo "✅ 系统层驱动与配置已全部安装完成！（备份目录：$BK）"
echo "   下一步：请点击【苹果菜单 → 关机】，完全断电后重新开机生效。"

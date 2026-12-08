# Lenovo Legion Y9000X 2022 (i5-12500H + RTX 3060) macOS 26 Tahoe

适用于 **联想拯救者 Y9000X 2022（i5-12500H / Intel Iris Xe + RTX 3060 Laptop / 3840×2400 屏幕）** 的 macOS 26 (Tahoe) OpenCore 引导与系统驱动配置。

> ⚠️ **声明**：本项目仅供黑苹果技术研究与同型号硬件交流使用，禁止用于商业用途。系统驱动包中包含各上游开源及非商业许可组件（如 NullMoth 驱动遵循 `PolyForm-Noncommercial-1.0.0`，详见安装后的 `/Library/NullMoth/licenses/`），各组件版权与许可归原作者所有。

---

## 硬件概览

| 组件 | 规格 | 状态 |
| --- | --- | --- |
| CPU | Intel Core i5-12500H (12 核 16 线程) | 正常（`CpuTopologyRebuild` + `HybridPM`） |
| 核显 | Intel Iris Xe Graphics (`0x46a6`) | 正常（Metal 2 + 4K Retina HiDPI，内屏直出） |
| 独显 | NVIDIA GeForce RTX 3060 Laptop (6 GB) | 正常（Metal 4 + NVDEC/NVENC + 智能分流） |
| 屏幕 | 3840×2400 16:10 (`CSOT MNG007DA1-G`) | 正常（支持至 2432×1520 HiDPI，适配 58MB DVMT 上限） |
| 声卡 / 麦克风 | ALC / Cirrus 扬声器 + 内置 SST 麦克风 | 正常（`AppleALC` + `SimpleHDA` + `CirrusAudioFixup` + `RazerSSTMicrophone`） |
| 无线 / 蓝牙 | Intel AX 系列网卡 | 正常（`AirportItlwm` + `IntelBluetoothFirmware`） |
| 触控板 / 键盘 / 电源 | I2C 触控板 / 联想 EC 键盘 / 睡眠唤醒 | 正常（`VoodooI2C` + `LegionITEKbdFix` + `YogaSMC` + `SSDT-GPRW`） |

---

## 性能实测数据（macOS 26.7.3，插电状态）

以下为本机实机运行基准测试的实测结果（16 GB LPDDR5-4800 双通道内存）：

| 测试项目 | 测试方式 | 实测成绩 | 说明 |
| --- | --- | --- | --- |
| CPU 多核矩阵计算 | `Accelerate cblas_sgemm` (2048×2048 ×8) | **402.4 GFLOPS** | 16 线程调度正常 |
| CPU 单线程吞吐 | `CommonCrypto SHA-256` (1T / 512 MiB) | **358.2 MB/s** | — |
| CPU 全核并发吞吐 | `CommonCrypto SHA-256` (16T / 2048 MiB) | **3278.1 MB/s** | 多核加速比约 **9.15×** |
| Intel Iris Xe 核显 | Metal FP32 FMA / `MPS SGEMM` | **0.97 TFLOPS** / **0.77 TFLOPS** | 显存拷贝带宽 **14.0 GB/s** |
| RTX 3060 独显 | Metal FP32 FMA / `MPS SGEMM`（`NVMTL`） | **4.43 TFLOPS** / **1.97 TFLOPS** | 显存拷贝带宽 **107.0 GB/s** |
| 视频硬件解码 | `VideoToolbox` (`VTIsHardwareDecodeSupported`) | **H.264 / HEVC / VP9 / AV1 全支持** | — |
| 内置 NVMe 读写 | 512 MiB 顺序写 / `F_NOCACHE` 无缓存读 | **~878 MB/s 写 · 2403 MB/s 读** | PCIe x4 通道正常 |

> 注：以上为 `swiftc -O` 编译原生二进制测试的突发负载实测数据；`MPSMatrixMultiplication` 等 Apple `MPS` 库在常规独立进程下工作正常（仅在直接通过带自带 LLVM 的 `swift` JIT 解释器进程内联调用时可能与 `NVMTLDriver` 的 `libLLVM.dylib` 发生符号冲突）。

---

## 仓库内容

- `EFI/`：OpenCore 引导配置（已精简无关备份与禁用项，保留当前生效的 12 个 ACPI SSDT、5 个 UEFI Driver 与 31 个 Kext）。
  - 含 `WhateverXe`（`0.8.7` + `DisableDFB` 防第二阶段花屏/发绿补丁）、`AMFIAnchor`、`AGPMInjector`、`CpuTopologyRebuild`、`LegionITEKbdFix`、`UTBMap`、`NullMothSafe.efi`（救援入口）等。
- `install-system.sh`：系统层一键安装与 `AuxiliaryKernelExtensions.kc` 重建脚本。
- `SystemOverlay.tar.gz` & `SystemOverlay.tar.gz.sha256`：系统层驱动与运行时文件（因体积超过 GitHub 单文件 100 MB 限制，请前往本仓库 **Releases** 页面下载）。
  - 包含 Intel TGL/Xe 图形驱动与 Bundle、NullMoth NVIDIA 3.2（含定制待机/热插拔 `NVRMFB.kext`）与 GSP 固件、内置麦克风驱动、适配 58MB DVMT 的 HiDPI 覆写、通用双显卡分流规则及后台守护服务。

---

## 安装步骤

### 1. BIOS 建议设置
- **Graphics Device**：`Switchable Graphics`（混合显卡模式）
- **Secure Boot**：`Disabled`
- **DVMT Pre-Allocated**：保持默认 60MB 即可

### 2. 生成三码并部署 `EFI`
1. ⚠️ **生成三码**：`EFI/OC/config.plist`（机型 `MacBookPro16,2`）中的 `SystemSerialNumber`、`MLB`、`SystemUUID` 与 `ROM` 已置空为占位符。请先使用 GenSMBIOS / OpenCore Configurator 生成一套属于你自己的三码并填入 `PlatformInfo -> Generic`。
2. 将 `EFI/` 拷入引导 U 盘（或硬盘 EFI 分区），使用该 `EFI/` 引导安装并进入 macOS 26 (Tahoe) 桌面。

### 3. 安装系统层驱动（显卡加速 + HiDPI + 麦克风 + 电源管理）
进入 macOS 26 桌面后，从本仓库 **Releases** 下载 `SystemOverlay.tar.gz` 放到与 `install-system.sh` 同一目录下，打开终端执行：

```bash
# 校验下载文件完整性（可选）
shasum -a 256 -c SystemOverlay.tar.gz.sha256
bash install-system.sh --check

# 正式安装并重建 AuxKC（需要输入开机密码）
sudo bash install-system.sh
```

完成后点击 **苹果菜单 → 关机**，完全断电后冷启动开机即可生效。

---

## 致谢与上游组件

感谢以下开源与社区项目：
- [OpenCorePkg](https://github.com/acidanthera/OpenCorePkg) & Acidanthera 系列 Kext（`Lilu`、`VirtualSMC`、`AppleALC`、`RestrictEvents`、`NVMeFix`、`BrightnessKeys` 等）
- WhateverXe / `AMFIAnchor` / `CpuTopologyRebuild`
- NullMoth NVIDIA 驱动栈（`NVRM`、`NVRMFB`、`NVAccel`、`NVMTLDriver`）
- `AirportItlwm` / `IntelBluetoothFirmware` / `YogaSMC` / `HybridPM` / `SimpleHDA` / `CirrusAudioFixup` / `VoodooI2C` / `USBToolBox`

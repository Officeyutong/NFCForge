# NFCForge

双天线越狱 iOS NFC 全功能工具套件（原生中文 UIKit App + `nfcforge` CLI + `NFCForgeNFCD` 底层 `nfcd` 扩展），面向 iOS 15–17 越狱设备（支持 `roothide` / `rootless` / `rootful` 构建，已在 iPhone 13 `iPhone14,5` / iOS `17.2.1` / Dopamine roothide 实机验证）。

Dual-antenna jailbroken iOS NFC suite combining a native UIKit app, CLI engine, and a pure-Objective-C `nfcd` extension tweak (`NFCForgeNFCD.dylib`).

## 核心功能 / Features

1. **双天线读卡与智能卡自动识别 (`Read & Vault` / `nfcforge read`)**
   - 支持顶部主天线（NXP Stockholm）与背部 MagSafe 线圈（NXP Hammerfest/Fury）切换。
   - 支持连续扫描、NTAG/Ultralight 内存页与 ISO 15693 块转储、MIFARE Classic 1K/4K 字典认证与扇区转储。
   - **智能卡自动探测**：贴卡自动解析电子护照（`EF.CardAccess` / eMRTD AID）、中国二代身份证 DN（ISO 14443-3B）、银联/EMV 银行卡（PPSE → AID → GPO → AFL → PAN / 有效期 / PBOC 电子现金余额）、交通联合/城市公交卡（余额与近期 10 条流水）、FeliCa Suica/PASMO/ICOCA/香港八达通与 NTAG `GET_VERSION`。
2. **ICAO 9303 电子护照 / 通行证读取 (`nfcforge passport`)**
   - 纯 C 自包含实现 SHA-1、2-key 3DES-CBC、ISO 9797-1 Retail MAC、BAC 双向认证与 Secure Messaging。
   - 支持手动输入三要素或直接粘贴 TD3/TD1 机读码（MRZ），读取 `EF.CardAccess`、`EF.COM`、`DG1`（身份资料）、`DG2`（芯片内高清 JPEG/JP2 证件照，支持导出）、`DG11`（本国语言姓名/出生地）、`DG12`（签发机关/日期）与 `EF.SOD`。
3. **中国二代身份证芯片读取 (`nfcforge cnid`)**
   - 通过 `NFCForgeNFCD` 启用 `ISO 14443-3B` / `Frame RF`，读取 8 字节芯片唯一 DN 码（`00 36 00 00 08`）与 `PUPI / AppData`（姓名/照片受公安部物理 SAM 模组加密，离线仅可读取 DN 码与底层参数）。
4. **复制卡 / 写入白卡 (`复制写卡` / `nfcforge clone`)**
   - 支持将卡包内卡片或自定义 UID 克隆写入 **CUID (Gen2) / FUID / UFUID** MIFARE Classic 白卡（先写数据扇区、最后写自动重算 BCC0 的 Block 0 并回读校验，可选写入强校验 Access Bits 的扇区密钥块防锁死）。
   - 支持 **NTAG21x / Ultralight** 空白卡页面复制（`Page 4+` 用户页，可选尝试写魔术 NTAG UID 页 `0~2` 自动计算 BCC0/BCC1）及 **ISO 15693** 数据块复制。
5. **写入、原始 APDU 控制台与卡模拟 (`Write & APDU` / `Emulate`)**
   - NDEF 写入（URI / 文本 / Wi-Fi / 原始 Hex / 格式化 / 锁卡）与无过滤原始 APDU/FrameRF 透传。
   - Type 4 NDEF 标签模拟、可编程 ISO-DEP HCE 应答器（自定义 AID、APDU 前缀规则与 ECP 广播）。
   - 通过 `NFCForgeNFCD` 直调 `phLibNfc_Mgt_SetCE_ConfigParams` 配置 NCI Listen A（4/7/10 字节 UID）、Listen B（PUPI/AppData）与 Listen F（IDm/PMm/SysCode）。
5. **射频实验室 (`RF Lab`)**
   - 无过滤外部射频场与 Apple ECP 1.0/2.0 抓包、MagSafe 13.56 MHz 连续波（CW）与扫频、RF 增益、天线自检与双芯片硬件遥测。

## 构建 / Building

CI 与本地构建统一由 `VERSION` 与 `BUILD_NUMBER` 驱动（参考 `officeyutong/SIMHarbor` 的流水线设计）：

```bash
# 1. 准备依赖（仅首次，或在已有 Theos 环境时设置 THEOS=/path/to/theos）
python3 ci/bootstrap.py

# 2. 选择方案打包（roothide / rootless / rootful）
NFCFORGE_SCHEME=roothide bash build.sh
python3 ci/collect_artifacts.py --scheme roothide
```

## 自动发版 CI / Release Policy

GitHub Actions 工作流位于 [`.github/workflows/build.yml`](.github/workflows/build.yml)：
- 每次推送都会在 `ubuntu-24.04` 上运行离线单元测试（ICAO Doc 9303 Part 11 Appendix D 加密向量、MRZ/DG1/NTAG 解析、CI 版本策略测试），并并行构建和校验 `rootful`、`rootless`、`roothide` 三个 `.deb` 安装包（含 Mach-O `arm64` + `arm64e PAC00` 切片与 `Info.plist` 元数据校验）。
- 仅当推送到默认分支且 [`VERSION`](VERSION) 文件内容相对上一次提交发生变化（或首次推送）时，自动生成 `SHA256SUMS` 并创建 GitHub Release `v<VERSION>` 上传全部三个架构的 `.deb` 包。

发版流程：
1. 修改 `VERSION`（如 `1.0.1`）并递增 `BUILD_NUMBER`。
2. 推送到 `main` 分支，CI 自动完成测试、打包、校验并发布 Release。

## License

MIT License — see [`LICENSE`](LICENSE).

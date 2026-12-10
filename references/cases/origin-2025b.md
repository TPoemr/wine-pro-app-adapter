---
app: "OriginLab Origin"
slug: "origin-2025b"
vendor: "OriginLab"
version: "2025b"
status: working
confidence: tested
last_verified: 2026-12-08
environment: "Arch Linux / Neutron Wine 11.10-240 / Wayland / AMD Cezanne (radeonsi), ext4"
wine_build: "11.10-240"
installer: "Origin installer via Neutron/Wine"
prefix: "~/.local/share/neutron/prefixes/origin2025b (ext4, ~6.7 GB)"
signals:
  - installer:neutron
  - env:neutron
  - err:import_dll
  - symptom:oom-linear-growth
  - symptom:stuck-initializing
gotchas:
  - ucrt-forwarders
  - vcrun-runtime
  - dll-case-mismatch
  - dbus-lock-inversion
  - vdesk-size
---

# OriginLab Origin 2025b

## 结论

已实测跑通：`import_dll` 从 13175 降到 0，模块数 40 → 116，RSS 峰值从 10.4 GiB 降到 533 MiB；三按钮/虚拟桌面与 D-Bus 死锁都有对应处置。

## 症状

- 启动后内存暴涨、十几秒被 OOM 杀掉。
- 大量 `import_dll` / DLL not found。
- 启动卡在“正在初始化”，或窗口没有三按钮。

## 根因

- 缺 UCRT API-set 转发器，VC++ 运行库级联加载失败，程序反复重试导致堆线性增长。
- DLL 大小写不匹配（Linux 大小写敏感）。
- `mountmgr.sys` 与宿主 udisks2 的 D-Bus 信号发生 AB-BA 锁反转。
- 自绘标题栏依赖 DWM，Wine 下三按钮需要虚拟桌面。

## 修复步骤

```bash
P="$HOME/.local/share/neutron/prefixes/origin2025b"
# 先备份
cp -a "$P/user.reg" "$P/user.reg.bak-$(date +%Y%m%d-%H%M%S)"

scripts/install-ucrt-fwd.sh --prefix "$P"
scripts/fix-dll-case.sh --prefix "$P" --apply

# D-Bus 死锁：用 wine-nobus 包装
scripts/wine-nobus.sh wine "C:\Program Files\OriginLab\Origin2025b\Origin.exe"

# 三按钮：虚拟桌面
wine explorer /desktop=Origin,1600x1000 "C:\Program Files\OriginLab\Origin2025b\Origin.exe"
```

## 验证

| 判据 | 结果 |
|---|---|
| `import_dll` | 0（原 13175） |
| 模块数 | 116（原 40） |
| RSS 峰值 | 533 MiB（原 10.4 GiB） |
| 三按钮 | 虚拟桌面后恢复 |
| 核心功能 | 拟合/绘图由用户确认 |

## 边界与注意事项

- 本结论在 AMD Cezanne / Neutron 11.10-240 上实测；换 NVIDIA/Wine 版本需重跑。
- UCRT 脚本装的是 2015 redist 的转发器；完整 2015-2022 运行库用 `winetricks -q vcrun2022` 或 mudhut。
- 定制 prefix 禁止 `wineboot -u`；回滚用 `user.reg` 备份。

## 相关

- `../../references/vendor-originlab.md`
- `../../references/acceptance.md`

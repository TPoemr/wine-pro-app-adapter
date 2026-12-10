# 实测案例库

每个真实适配一份 case，记录**环境、症状、根因、修复、验证、置信度、复核日期**。索引由 `scripts/case-index.py` 生成，不要手改表格。

- 先读本表，再决定是否套用某个 case；environment 不匹配时不要直接复用结论。
- 新 case：`scripts/new-case.sh --app "<名称>" --slug <slug>`，填完后 `python3 scripts/case-index.py --write`。
- 超过 180 天未复核的 case 会标 `⚠️ stale`；`--strict` 会把它当失败。

<!-- cases:start -->
| App | Version | Status | Confidence | Environment | Last verified | Signals | Case |
|---|---|---|---|---|---|---|---|
| Adobe Audition | 2025 v25.6.0.097 (win64) | working | tested | Arch Linux 7.3.6 / Neutron Wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne | 2026-12-08 | installer:offline-dir, env:neutron, symptom:missing-icons, symptom:launcher-exit, err:stale-mount | [`audition-2025.md`](audition-2025.md) |
| After Effects 2025 | 25.6.0.101 (win64) | partial | tested | Arch Linux 7.3.7 / Neutron 1.0.0-beta.45 / neutron-wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne, 13 GiB RAM | 2026-12-11 | installer:adobe-offline, env:neutron, symptom:font-replacements, symptom:activation-login, symptom:launcher-crash, symptom:ram-below-minimum | [`after-effects-2025.md`](after-effects-2025.md) |
| After Effects 2027 | 27.0.0.78 (win64) | partial | tested | Arch Linux 7.3.7 / Neutron 1.0.0-beta.45 / neutron-wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne, 13 GiB RAM | 2026-12-11 | installer:adobe-download, env:neutron, symptom:font-replacements, symptom:activation-login, symptom:ram-below-minimum | [`after-effects-2027.md`](after-effects-2027.md) |
| Autodesk AutoCAD | 2025 | partial | tested | Arch Linux 7.3.6 / Neutron Wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK); prefix on ntfs3 (observed) | 2026-12-08 | installer:neutron, env:neutron, symptom:no-titlebar-buttons, symptom:restore-multi-click, err:nullreference-ribbon | [`autocad-2025.md`](autocad-2025.md) |
| Autodesk AutoCAD | 2026 25.1.60.0 (简体中文) | partial | tested | Arch Linux 7.3.7 / Neutron Wine 11.10-240 / Wayland / NVIDIA GTX 1650 (DXVK) + AMD Cezanne, 13 GiB RAM | 2026-12-11 | installer:autodesk-odis, env:neutron, symptom:install-rollback, symptom:activation-protocol, err:cer-1627 | [`autocad-2026.md`](autocad-2026.md) |
| OriginLab Origin | 2025b | working | tested | Arch Linux / Neutron Wine 11.10-240 / Wayland / AMD Cezanne (radeonsi), ext4 | 2026-12-08 | installer:neutron, env:neutron, err:import_dll, symptom:oom-linear-growth, symptom:stuck-initializing | [`origin-2025b.md`](origin-2025b.md) |
<!-- cases:end -->

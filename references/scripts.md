# 脚本速查

| 脚本 | 用途 | 关键参数 |
|---|---|---|
| `analyze-installer.sh` | 安装前预检：解包+依赖分析+风险报告 | `--file` `--out` `--keep` |
| `wine-env-probe.sh` | 环境探测与就绪检查（含 32 位实跑判决） | `--prefix` `--exe` |
| `probe-32bit.sh` | 32 位能力实跑探针（唯一可信判据） | `--wine` `--prefix` `--timeout` |
| `install-ucrt-fwd.sh` | 装 UCRT API-set 转发器 | `--prefix` `--dry-run` |
| `fix-dll-case.sh` | 补 DLL 大写名硬链接 | `--prefix` `--apply` `--extra` |
| `wine-nobus.sh` | 规避 D-Bus 锁反转死锁 | 直接包装 wine 命令 |
| `diag-dll-load.sh` | 统计 DLL 重复加载与缺失 | `--prefix` `--exe` `--timeout` |
| `diag-thread-stack.sh` | 卡死时抓线程等待点 | `--process` `--twice` |
| `diag-window-click.sh` | 抓窗口点击命中事件 | `--prefix` `--exe` `--vdesk <名字,WxH>` |
| `new-app-launcher.sh` | 生成新软件启动器 | `--name` `--prefix` `--exe` `--vdesk <WxH>` `--arch` |
| `new-case.sh` | 从模板新建一个实测案例 | `--app` `--slug` |
| `case-index.py` | 生成/校验 `cases/README.md` 索引 | `--write` / `--check` / `--strict` |

注意 `--vdesk` 格式不同：`diag-window-click.sh` 要 `<名字,WxH>`，`new-app-launcher.sh` 只要 `<WxH>`。

诊断脚本的判读规则写在各自脚本顶部注释和 `diagnostics.md` 里。

## UCRT 脚本的下载来源

`install-ucrt-fwd.sh` 下载的是 **VC++ 2015 redist**（winetricks `vcrun2015` 同款）来提取 UCRT API-set 转发器，并做 SHA-256 校验。它不是“完整 2015-2022 运行时”的替代品：

- 只要 UCRT 转发器：本脚本足够。
- 需要完整 VC++ 2015-2022 运行时：用 `winetricks -q vcrun2022`，或交给 mudhut 的 `microsoft` provision。
- 不要因为脚本注释里出现“2015”就以为它会把 2022 的 msvcp140 全装一遍。

#!/usr/bin/env bash
# dev-sync.sh —— 开发后一键：验证 + 同步到已安装的 agent
#
# 为什么需要它：
#   开发仓库（有 .git）和 agent 生效位置（~/.workbuddy/skills、~/.claude/skills、
#   ~/.qoder-cn/skills）是两份。改了开发仓库不跑同步，agent 读到的还是旧版。
#   这个脚本把两步合成一步。
#
# 用法：
#   ./dev-sync.sh          # 验证 + 同步
#   ./dev-sync.sh --fast   # 只同步，跳过验证
#
# 退出码：0 成功；1 验证失败（不执行同步）

set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

if [ "${1:-}" != "--fast" ]; then
    echo "── 1/2 质量门 ──"
    if ! ./validate.sh; then
        echo
        echo "❌ 质量门未通过，已中止同步（避免把坏版本装进去）"
        exit 1
    fi
    echo
fi

echo "── 2/2 同步到已安装的 agent ──"
synced=0
if [ -d "$HOME/.workbuddy" ]; then
    ./install.sh --agent workbuddy || exit 1
    synced=$((synced+1))
fi
if [ -d "$HOME/.claude" ]; then
    ./install.sh --agent claude || exit 1
    synced=$((synced+1))
fi
if [ -d "$HOME/.qoder-cn" ]; then
    ./install.sh --agent qoder || exit 1
    synced=$((synced+1))
fi
if [ "$synced" -eq 0 ]; then
    echo "⚠️  未探测到 WorkBuddy / Claude / Qoder，跳过同步"
fi

echo
echo "✅ 开发版已生效。agent 下次加载读到的就是当前版本。"

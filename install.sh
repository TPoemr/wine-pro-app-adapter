#!/usr/bin/env bash
# install.sh —— 把 wine-pro-app-adapter 装进各类 AI Agent
#
# 用途：
#   本 skill 遵循 Agent Skills 开放标准（https://agentskills.io），理论上任何支持该
#   标准的 agent 都能直接加载。但各家 agent 的 skill 目录路径不同，WorkBuddy 还要求
#   frontmatter 带 `agent_created: true`（官方 skills-ref 校验器会拒绝这个规范外字段，
#   所以仓库里的 SKILL.md 是规范纯净版，由本脚本在安装时按需注入）。
#
# 用法：
#   ./install.sh                      # 自动探测本机已装的 agent，逐个询问
#   ./install.sh --agent claude       # 只装 Claude Code
#   ./install.sh --agent qoder        # 只装 Qoder（~/.qoder-cn/skills/）
#   ./install.sh --agent workbuddy    # 只装 WorkBuddy
#   ./install.sh --agent project      # 装到当前项目（.claude/skills + .github + .cursor）
#   ./install.sh --agent agentsmd DIR # 在指定目录放 AGENTS.md（Codex/Cursor/...）
#   ./install.sh --list               # 列出可安装的目标与路径
#   ./install.sh --uninstall          # 从已探测到的位置移除
#
# 支持的目标：
#   claude      ~/.claude/skills/wine-pro-app-adapter          （Claude Code 个人级）
#   qoder       ~/.qoder-cn/skills/wine-pro-app-adapter        （Qoder CN 个人级）
#   workbuddy   ~/.workbuddy/skills/wine-pro-app-adapter       （注入 agent_created）
#   project     ./.claude/skills/ + ./.cursor/rules/ + ./.github/copilot-instructions.md
#   agentsmd    在指定目录放 AGENTS.md（Codex/Cursor/Windsurf/Gemini/Aider/Zed 等）
#
# 退出码：0 成功；1 失败；2 参数错误

set -uo pipefail

SKILL_NAME="wine-pro-app-adapter"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---------------------------------------------------------------- 输出助手
say()  { printf '%s\n' "$*"; }
ok()   { printf '  ✅ %s\n' "$*"; }
warn() { printf '  ⚠️  %s\n' "$*" >&2; }
err()  { printf '  ❌ %s\n' "$*" >&2; }

usage() {
    sed -n '2,/^# 退出码/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# ---------------------------------------------------------------- 校验源
check_source() {
    if [ ! -f "$SRC_DIR/SKILL.md" ]; then
        err "找不到 $SRC_DIR/SKILL.md —— 请在 skill 仓库根目录运行本脚本"
        exit 1
    fi
    for d in references scripts; do
        [ -d "$SRC_DIR/$d" ] || { err "缺少 $d/ 目录"; exit 1; }
    done
    # name 必须与目录名一致（Agent Skills 规范要求）
    local fm_name
    fm_name=$(grep -m1 '^name:' "$SRC_DIR/SKILL.md" | sed 's/^name:[[:space:]]*//')
    if [ "$fm_name" != "$SKILL_NAME" ]; then
        err "SKILL.md 的 name 字段 ('$fm_name') 与目录名 ('$SKILL_NAME') 不一致"
        err "Agent Skills 规范要求两者必须相同"
        exit 1
    fi
}

# ---------------------------------------------------------------- 复制
copy_skill() {
    local dest="$1"
    mkdir -p "$dest" || return 1
    cp "$SRC_DIR/SKILL.md" "$dest/" || return 1
    rm -rf "$dest/references" "$dest/scripts"
    cp -r "$SRC_DIR/references" "$dest/" || return 1
    cp -r "$SRC_DIR/scripts" "$dest/" || return 1
    [ -d "$SRC_DIR/assets" ] && cp -r "$SRC_DIR/assets" "$dest/"
    # 开发/验证资产：让安装后也能自查与跑评测
    [ -d "$SRC_DIR/evals" ] && cp -r "$SRC_DIR/evals" "$dest/"
    [ -f "$SRC_DIR/validate.sh" ] && cp "$SRC_DIR/validate.sh" "$dest/"
    # 排除评测运行产物，避免把本地评分记录带进安装目录
    if [ -d "$dest/evals" ]; then
        find "$dest/evals" -name 'grading*.json' -delete 2>/dev/null || true
        find "$dest/evals" -name 'grade.txt' -delete 2>/dev/null || true
        rm -rf "$dest/evals/runs" "$dest/evals/__pycache__" 2>/dev/null || true
    fi
    # 脚本要可执行
    chmod +x "$dest"/scripts/*.sh "$dest"/evals/*.sh "$dest"/validate.sh 2>/dev/null || true
    return 0
}

# WorkBuddy 需要 agent_created: true（skill_manage 靠它管理本 skill）
inject_workbuddy_field() {
    local f="$1/SKILL.md"
    grep -q '^agent_created:' "$f" && return 0
    # 在 description 行之后插入（保持 frontmatter 结构合法）
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$f" <<'PY'
import sys, re
p = sys.argv[1]
t = open(p, encoding='utf-8').read()
m = re.match(r'^(---\n)(.*?)(\n---\n)', t, re.S)
if not m:
    sys.exit("frontmatter 解析失败")
fm = m.group(2)
if 'agent_created:' not in fm:
    fm = fm.rstrip('\n') + '\nagent_created: true'
open(p, 'w', encoding='utf-8').write(m.group(1) + fm + m.group(3) + t[m.end():])
PY
    else
        warn "无 python3，无法注入 agent_created 字段（WorkBuddy 可能无法管理该 skill）"
        return 1
    fi
}

# ---------------------------------------------------------------- 各目标安装
install_claude() {
    local dest="$HOME/.claude/skills/$SKILL_NAME"
    say "→ Claude Code（个人级）: $dest"
    if copy_skill "$dest"; then
        ok "已安装。Claude Code 会按 description 自动触发，或用 /wine-pro-app-adapter 调用"
    else
        err "安装失败"; return 1
    fi
}

install_qoder() {
    local dest="$HOME/.qoder-cn/skills/$SKILL_NAME"
    say "→ Qoder CN（个人级）: $dest"
    if copy_skill "$dest"; then
        ok "已安装。Qoder 会按 description 自动触发，或从技能列表里选择"
    else
        err "安装失败"; return 1
    fi
}

install_workbuddy() {
    local dest="$HOME/.workbuddy/skills/$SKILL_NAME"
    say "→ WorkBuddy: $dest"
    if copy_skill "$dest"; then
        # ★ P2 修复：agent_created 是 WorkBuddy 管理该 skill 的必需字段，
        # 注入失败必须整体报错退出，不能只 warn 还报"已安装"。
        if inject_workbuddy_field "$dest"; then
            ok "已注入 agent_created 字段"
        else
            err "agent_created 注入失败 —— WorkBuddy 将无法管理此 skill，安装视为失败"
            return 1
        fi
        ok "已安装。直接说需求即可触发，如「帮我把 XX 装到 Linux 上」"
    else
        err "安装失败"; return 1
    fi
}

install_agentsmd() {
    local target="${1:-$PWD}"
    say "→ AGENTS.md 方式（Codex / Cursor / Windsurf / Gemini CLI / Aider / Zed / Copilot 等）"
    if [ ! -f "$SRC_DIR/AGENTS.md" ]; then
        err "仓库里没有 AGENTS.md"; return 1
    fi
    mkdir -p "$target" || return 1
    if [ -f "$target/AGENTS.md" ]; then
        if grep -q '<!-- wine-pro-app-adapter:start -->' "$target/AGENTS.md" 2>/dev/null; then
            ok "$target/AGENTS.md 已有本 skill 段落（跳过，幂等）"
        else
            warn "$target/AGENTS.md 已存在 —— 追加带标记的段落（不覆盖原内容）"
            {
                printf '\n<!-- wine-pro-app-adapter:start -->\n'
                cat "$SRC_DIR/AGENTS.md"
                printf '\n<!-- wine-pro-app-adapter:end -->\n'
            } >> "$target/AGENTS.md"
            ok "已追加到现有 AGENTS.md"
        fi
    else
        cp "$SRC_DIR/AGENTS.md" "$target/AGENTS.md" && ok "已写入 $target/AGENTS.md"
    fi
    ok "这些 agent 启动时会自动读取 AGENTS.md，无需额外配置"
}

install_project() {
    say "→ 项目级安装（当前目录: $PWD）"

    # ★ 核心副本放 .agents/skills/ —— 这是跨 agent 的最大公约数：
    #   Codex、Gemini CLI、Cursor、GitHub Copilot、VS Code、OpenCode 等
    #   都扫描这个目录；只有 Claude Code 不读它，需要额外 symlink。
    local core="$PWD/.agents/skills/$SKILL_NAME"
    if copy_skill "$core"; then
        ok "核心技能: .agents/skills/$SKILL_NAME（Codex/Gemini/Cursor/Copilot/VS Code/OpenCode 通用）"
    else
        err "项目级安装失败"; return 1
    fi

    # Claude Code 不读 .agents/skills/，用 symlink 指向核心副本（避免双份维护）
    mkdir -p "$PWD/.claude/skills"
    if [ -e "$PWD/.claude/skills/$SKILL_NAME" ] && [ ! -L "$PWD/.claude/skills/$SKILL_NAME" ]; then
        warn ".claude/skills/$SKILL_NAME 已存在（实体目录），跳过 symlink"
    else
        ln -sfn "../../.agents/skills/$SKILL_NAME" "$PWD/.claude/skills/$SKILL_NAME" \
            && ok "Claude Code: .claude/skills/$SKILL_NAME -> .agents/skills/$SKILL_NAME（symlink）" \
            || warn "symlink 创建失败，可手动复制"
    fi

    # Cursor rules（薄适配层，一行 redirect，绝不复制正文）
    mkdir -p "$PWD/.cursor/rules"
    cat > "$PWD/.cursor/rules/$SKILL_NAME.mdc" <<EOF
---
description: Linux 上用 Wine 适配 Windows 专业软件（AutoCAD/Photoshop/CATIA/Origin）
alwaysApply: false
---

处理 Wine / Windows 专业软件 Linux 适配任务时，读
\`.agents/skills/$SKILL_NAME/SKILL.md\`，按其中的五层适配关卡排查，
再按需读取同目录下的 \`references/\` 与 \`scripts/\`。
EOF
    ok "Cursor: .cursor/rules/$SKILL_NAME.mdc（薄适配层）"

    # GitHub Copilot
    mkdir -p "$PWD/.github"
    if [ -f "$PWD/.github/copilot-instructions.md" ]; then
        warn ".github/copilot-instructions.md 已存在，跳过（可手动追加 AGENTS.md 内容）"
    else
        cp "$SRC_DIR/AGENTS.md" "$PWD/.github/copilot-instructions.md" 2>/dev/null \
            && ok "Copilot: .github/copilot-instructions.md" \
            || warn "无 AGENTS.md，跳过 Copilot"
    fi

    # Gemini CLI / Windsurf / Cline / Aider 的薄适配层
    # ★ 不覆盖用户已有的 GEMINI.md：有则追加带标记段落（幂等），无则新建。
    gemini_block="<!-- wine-pro-app-adapter:start -->
## Wine 专业软件适配（wine-pro-app-adapter）
本项目的 Windows 专业软件 Linux 适配知识在 \`.agents/skills/$SKILL_NAME/\`。
任务匹配时读 \`.agents/skills/$SKILL_NAME/SKILL.md\`。
或把 settings.json 的 context.fileName 设为 [\"AGENTS.md\",\"GEMINI.md\"] 直接读取 AGENTS.md。
<!-- wine-pro-app-adapter:end -->"
    if [ -f "$PWD/GEMINI.md" ]; then
        if grep -q 'wine-pro-app-adapter:start' "$PWD/GEMINI.md" 2>/dev/null; then
            ok "Gemini CLI: GEMINI.md 已有指向段落（跳过，幂等）"
        elif printf '\n\n%s\n' "$gemini_block" >> "$PWD/GEMINI.md" 2>/dev/null; then
            ok "Gemini CLI: 已追加指向段落到现有 GEMINI.md（未覆盖原内容）"
        else
            warn "GEMINI.md 追加失败"
        fi
    elif printf '%s\n' "$gemini_block" > "$PWD/GEMINI.md" 2>/dev/null; then
        ok "Gemini CLI: GEMINI.md（redirect）"
    else
        warn "GEMINI.md 写入失败"
    fi

    mkdir -p "$PWD/.clinerules" 2>/dev/null
    printf '处理 Wine / Windows 专业软件 Linux 适配任务时，读 `.agents/skills/%s/SKILL.md`。\n' "$SKILL_NAME" \
        > "$PWD/.clinerules/$SKILL_NAME.md" 2>/dev/null \
        && ok "Cline: .clinerules/$SKILL_NAME.md（redirect）" || warn "Cline 规则写入失败"

    if [ -f "$PWD/.aider.conf.yml" ]; then
        grep -q 'AGENTS.md' "$PWD/.aider.conf.yml" 2>/dev/null \
            || printf '\nread: [AGENTS.md]\n' >> "$PWD/.aider.conf.yml" 2>/dev/null
        ok "Aider: .aider.conf.yml 已包含 read: [AGENTS.md]"
    else
        printf 'read: [AGENTS.md]\n' > "$PWD/.aider.conf.yml" 2>/dev/null \
            && ok "Aider: .aider.conf.yml" || warn "Aider 配置写入失败"
    fi

    install_agentsmd "$PWD"
}

# ---------------------------------------------------------------- 探测
detect_agents() {
    local found=()
    [ -d "$HOME/.claude" ]    && found+=(claude)
    [ -d "$HOME/.qoder-cn" ]  && found+=(qoder)
    [ -d "$HOME/.workbuddy" ] && found+=(workbuddy)
    [ -d "$HOME/.codex" ]     && found+=(agentsmd)
    [ -d "$HOME/.cursor" ]    && found+=(agentsmd)
    [ -d "$HOME/.gemini" ]    && found+=(agentsmd)
    if [ ${#found[@]} -eq 0 ]; then
        say "未探测到任何已知 agent 目录。"
        say "可用 --agent <目标> 强制安装，或 --agent project 装到当前项目。"
        return 1
    fi
    # 去重
    printf '%s\n' "${found[@]}" | sort -u
}

list_targets() {
    say "可安装目标："
    say "  claude     ~/.claude/skills/$SKILL_NAME        Claude Code 个人级"
    say "  qoder      ~/.qoder-cn/skills/$SKILL_NAME      Qoder CN 个人级"
    say "  workbuddy  ~/.workbuddy/skills/$SKILL_NAME     WorkBuddy（自动注入 agent_created）"
    say "  project    ./.claude/skills + .cursor/rules + .github + AGENTS.md"
    say "  agentsmd   DIR/AGENTS.md（Codex/Cursor/Windsurf/Gemini/Aider/Zed 等）"
    say ""
    say "本机探测结果："
    detect_agents | sed 's/^/  /' || true
}

uninstall() {
    say "卸载 $SKILL_NAME："
    local removed=0
    # 目录副本：个人级两处 + 项目级核心副本与 symlink
    for d in "$HOME/.claude/skills/$SKILL_NAME" "$HOME/.qoder-cn/skills/$SKILL_NAME" \
             "$HOME/.workbuddy/skills/$SKILL_NAME" \
             "$PWD/.agents/skills/$SKILL_NAME" "$PWD/.claude/skills/$SKILL_NAME"; do
        if [ -L "$d" ]; then
            rm -f "$d" && ok "已移除 symlink $d" && removed=$((removed+1))
        elif [ -d "$d" ]; then
            rm -rf "$d" && ok "已移除 $d" && removed=$((removed+1))
        fi
    done
    # 薄适配层文件
    for f in "$PWD/.cursor/rules/$SKILL_NAME.mdc" "$PWD/.clinerules/$SKILL_NAME.md"; do
        [ -f "$f" ] && rm -f "$f" && ok "已移除 $f" && removed=$((removed+1))
    done
    # 从 GEMINI.md / AGENTS.md 移除带标记的本 skill 段落（若存在），不动其它内容
    local f
    for f in "$PWD/GEMINI.md" "$PWD/AGENTS.md"; do
        if [ -f "$f" ] && grep -q 'wine-pro-app-adapter:start' "$f" 2>/dev/null; then
            if python3 - "$f" <<'PY'
import sys, re
p = sys.argv[1]
t = open(p, encoding='utf-8').read()
t2 = re.sub(r'\n*<!-- wine-pro-app-adapter:start -->.*?<!-- wine-pro-app-adapter:end -->\n*',
            '\n', t, flags=re.S)
open(p, 'w', encoding='utf-8').write(t2)
PY
            then ok "已从 $f 移除本 skill 段落"; removed=$((removed+1))
            else warn "无法清理 $f 中的段落，请手动删除标记之间内容"
            fi
        fi
    done
    # copilot-instructions.md 可能是用户已有文件，不能凭“包含 skill 名”就删。
    # 只提示，由用户确认后手动处理。
    if [ -f "$PWD/.github/copilot-instructions.md" ] \
       && grep -q 'wine-pro-app-adapter' "$PWD/.github/copilot-instructions.md" 2>/dev/null; then
        warn ".github/copilot-instructions.md 含有本 skill 内容，但可能混有其它内容，未自动删除；请手动检查"
    fi
    [ "$removed" -eq 0 ] && say "  （没有找到已安装的副本）"
    warn ".aider.conf.yml 的 read: [AGENTS.md] 未自动移除（可能与其它 skill 共用），如需请手动删"
}

# ---------------------------------------------------------------- 主流程
main() {
    local agent="" target=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --agent)      agent="${2:-}"; shift 2 ;;
            --list)       check_source; list_targets; exit 0 ;;
            --uninstall)  uninstall; exit 0 ;;
            -h|--help)    usage; exit 0 ;;
            -*)           err "未知参数: $1"; usage >&2; exit 2 ;;
            *)            target="$1"; shift ;;
        esac
    done

    check_source

    if [ -n "$agent" ]; then
        case "$agent" in
            claude)    install_claude ;;
            qoder)     install_qoder ;;
            workbuddy) install_workbuddy ;;
            project)   install_project ;;
            agentsmd)  install_agentsmd "${target:-$PWD}" ;;
            *)         err "未知目标: $agent"; list_targets >&2; exit 2 ;;
        esac
        exit $?
    fi

    # 自动：逐个询问探测到的 agent
    local targets
    targets=$(detect_agents) || exit 1
    say "探测到以下 agent："
    printf '%s\n' "$targets" | sed 's/^/  - /'
    say ""
    local failed=0
    while IFS= read -r t; do
        [ -z "$t" ] && continue
        case "$t" in
            claude)    install_claude    || failed=1 ;;
            qoder)     install_qoder     || failed=1 ;;
            workbuddy) install_workbuddy || failed=1 ;;
            agentsmd)  install_agentsmd "$PWD" || failed=1 ;;
        esac
        say ""
    done <<< "$targets"

    say "完成。验证方式："
    say "  Claude Code / Qoder / WorkBuddy: 直接提需求，看是否自动触发"
    say "  其它 agent: 启动后问「这个项目有哪些可用 skill」"
    exit "$failed"
}

main "$@"

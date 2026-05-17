#!/bin/bash
# hermes-sync.sh - Hermes Agent 双向合并同步
# 用法: hermes-sync {sync|push|pull|status|report}
#
# 同步范围: skills/, hooks/, plugins/, memories/, phoenix/,
#            HERMES.md, USER.md, IDENTITY.md, IDENTITY_CLOUD.md
# 不同步: config.yaml, auth.json, state.db, sessions/, logs/,
#          SOUL.md, CLAUDE.md (身份文件，本机特定),
#          .env, cache/, browser_recordings/, checkpoints/

HERMES_DIR="$HOME/.hermes"
REPO_URL="https://github.com/sunxiaohu66322/hermes-dotfiles.git"
DOTFILES_DIR="$HOME/dotfiles/hermes"

# ── 初始化 ──

init_repo() {
    if [ ! -d "$DOTFILES_DIR/.git" ]; then
        echo "=== 初始化 Hermes 同步仓库 ==="
        mkdir -p "$DOTFILES_DIR"
        git clone "$REPO_URL" "$DOTFILES_DIR" 2>&1
        if [ $? -ne 0 ]; then
            echo "克隆失败，尝试创建新仓库..."
            cd "$DOTFILES_DIR"
            git init
            git remote add origin "$REPO_URL"
        fi
    fi
    cd "$DOTFILES_DIR"

    if ! git remote get-url origin &>/dev/null; then
        git remote add origin "$REPO_URL"
    fi
}

# ── 从 Hermes 目录收集文件到 dotfiles ──

collect_files() {
    echo "=== 收集 Hermes 文件到 dotfiles ==="

    # skills/ (排除 __pycache__)
    mkdir -p "$DOTFILES_DIR/skills"
    rsync -a --delete --exclude='__pycache__' --exclude='*.pyc' \
        "$HERMES_DIR/skills/" "$DOTFILES_DIR/skills/"

    # hooks/
    mkdir -p "$DOTFILES_DIR/hooks"
    rsync -a --delete --exclude='__pycache__' --exclude='*.pyc' \
        "$HERMES_DIR/hooks/" "$DOTFILES_DIR/hooks/"

    # plugins/
    mkdir -p "$DOTFILES_DIR/plugins"
    rsync -a --delete --exclude='__pycache__' --exclude='*.pyc' \
        "$HERMES_DIR/plugins/" "$DOTFILES_DIR/plugins/"

    # memories/ (排除 sqlite 数据库)
    mkdir -p "$DOTFILES_DIR/memories"
    rsync -a --delete --exclude='*.sqlite' --exclude='*.lock' \
        "$HERMES_DIR/memories/" "$DOTFILES_DIR/memories/"

    # phoenix/ (排除 __pycache__, config.json 本机特定)
    mkdir -p "$DOTFILES_DIR/phoenix"
    rsync -a --delete --exclude='__pycache__' --exclude='*.pyc' \
        --exclude='config.json' --exclude='config.json.bak' \
        --exclude='data/' \
        "$HERMES_DIR/phoenix/" "$DOTFILES_DIR/phoenix/"

    # 顶层文件 (只同步文档类，不同步身份文件)
    for f in HERMES.md USER.md IDENTITY.md IDENTITY_CLOUD.md; do
        if [ -f "$HERMES_DIR/$f" ] && [ ! -L "$HERMES_DIR/$f" ]; then
            cp "$HERMES_DIR/$f" "$DOTFILES_DIR/$f"
        fi
    done

    echo "  收集完成。"
}

# ── 从 dotfiles 分发文件到 Hermes 目录 ──

distribute_files() {
    echo "=== 分发 dotfiles 文件到 Hermes ==="

    # skills/
    if [ -d "$DOTFILES_DIR/skills" ]; then
        rsync -a --exclude='__pycache__' --exclude='*.pyc' \
            "$DOTFILES_DIR/skills/" "$HERMES_DIR/skills/"
    fi

    # hooks/
    if [ -d "$DOTFILES_DIR/hooks" ]; then
        rsync -a --exclude='__pycache__' --exclude='*.pyc' \
            "$DOTFILES_DIR/hooks/" "$HERMES_DIR/hooks/"
    fi

    # plugins/
    if [ -d "$DOTFILES_DIR/plugins" ]; then
        rsync -a --exclude='__pycache__' --exclude='*.pyc' \
            "$DOTFILES_DIR/plugins/" "$HERMES_DIR/plugins/"
    fi

    # memories/
    if [ -d "$DOTFILES_DIR/memories" ]; then
        rsync -a --exclude='*.sqlite' --exclude='*.lock' \
            "$DOTFILES_DIR/memories/" "$HERMES_DIR/memories/"
    fi

    # phoenix/
    if [ -d "$DOTFILES_DIR/phoenix" ]; then
        rsync -a --exclude='__pycache__' --exclude='*.pyc' \
            --exclude='config.json' --exclude='data/' \
            "$DOTFILES_DIR/phoenix/" "$HERMES_DIR/phoenix/"
    fi

    # 顶层文件 (跳过 symlink 目标)
    for f in HERMES.md USER.md IDENTITY.md IDENTITY_CLOUD.md; do
        if [ -f "$DOTFILES_DIR/$f" ] && [ ! -L "$HERMES_DIR/$f" ]; then
            cp "$DOTFILES_DIR/$f" "$HERMES_DIR/$f"
        fi
    done

    echo "  分发完成。"
}

# ── 报表函数 ──

sync_report() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local hostname=$(hostname)
    local branch=$(git branch --show-current 2>/dev/null || echo "main")
    local last_sync=$(git log -1 --format='%ci' 2>/dev/null || echo "从未同步")
    local local_ahead=$(git log --oneline origin/main..HEAD 2>/dev/null | wc -l)
    local remote_ahead=$(git log --oneline HEAD..origin/main 2>/dev/null | wc -l)

    echo ""
    echo "╔══════════════════════════════════════════════════════╗"
    echo "║          Hermes Agent 同步报表                       ║"
    echo "╚══════════════════════════════════════════════════════╝"
    echo ""
    echo "  时间:     $timestamp"
    echo "  机器:     $hostname"
    echo "  分支:     $branch"
    echo "  上次同步: $last_sync"
    echo ""

    echo "  ┌─────────────────────────────────┐"
    if [ "$local_ahead" -gt 0 ]; then
        echo "  │ 本机有 $local_ahead 个提交待推送 →  │"
    else
        echo "  │ 本机已和远端一致，无待推送内容    │"
    fi
    if [ "$remote_ahead" -gt 0 ]; then
        echo "  │ 远端有 $remote_ahead 个提交待拉取 ←  │"
    else
        echo "  │ 远端已和本机一致，无待拉取内容    │"
    fi
    echo "  └─────────────────────────────────┘"
    echo ""

    # ── 本机变动 ──
    local new_files=$(git status --short | grep '^A' | sed 's/^A  /  /')
    local modified_files=$(git status --short | grep '^M' | sed 's/^M  /  /')
    local deleted_files=$(git status --short | grep '^D' | sed 's/^D  /  /')
    local untracked_files=$(git ls-files --others --exclude-standard | sed 's/^/  /')

    echo "  ── 本机变动（尚未同步到远端）──"
    if [ -n "$new_files" ]; then echo "  新增: $new_files"; fi
    if [ -n "$modified_files" ]; then echo "  修改: $modified_files"; fi
    if [ -n "$deleted_files" ]; then echo "  删除: $deleted_files"; fi
    if [ -n "$untracked_files" ]; then echo "  新发现: $untracked_files"; fi
    if [ -z "$new_files" ] && [ -z "$modified_files" ] && [ -z "$deleted_files" ] && [ -z "$untracked_files" ]; then
        echo "  无变动，一切同步。"
    fi
    echo ""

    # ── 已同步文件统计 ──
    local total_synced=$(git ls-files | wc -l)
    local skills_count=$(git ls-files 'skills/' | wc -l)
    local hooks_count=$(git ls-files 'hooks/' | wc -l)
    local plugins_count=$(git ls-files 'plugins/' | wc -l)
    local memories_count=$(git ls-files 'memories/' | wc -l)
    local phoenix_count=$(git ls-files 'phoenix/' | wc -l)

    echo "  ── 已同步文件统计 ──"
    echo "  总文件数:   $total_synced"
    echo "  技能文件:   $skills_count"
    echo "  钩子文件:   $hooks_count"
    echo "  插件文件:   $plugins_count"
    echo "  记忆文件:   $memories_count"
    echo "  Phoenix:    $phoenix_count"
    echo ""

    echo "╔══════════════════════════════════════════════════════╗"
    echo "║  报表结束                                            ║"
    echo "╚══════════════════════════════════════════════════════╝"
}

# ── 同步函数 ──

sync_pull() {
    echo "=== 拉取远端更新 ==="
    git fetch origin 2>&1
    result=$(git pull --rebase --autostash origin main 2>&1)
    if echo "$result" | grep -q "CONFLICT"; then
        echo "!!! 冲突 !!!"
        git diff --name-only --diff-filter=U
        echo "请手动解决沖突，然后: git add -A && git rebase --continue"
        exit 1
    fi
    local pulled=$(echo "$result" | grep -E "Fast-forward|Updating" | head -1)
    if [ -n "$pulled" ]; then echo "  拉取结果: $pulled"; fi

    # 拉取后分发到 Hermes 目录
    distribute_files
}

sync_push() {
    echo "=== 推送本机更新 ==="
    # 先从 Hermes 目录收集最新文件
    collect_files

    git add -A
    if git diff-index --quiet HEAD 2>/dev/null; then
        echo "  本机无新变动，跳过推送。"
        return 0
    fi

    local push_new=$(git diff --cached --name-status --diff-filter=A | sed 's/^A/  新增/' | head -20)
    local push_mod=$(git diff --cached --name-status --diff-filter=M | sed 's/^M/  修改/' | head -20)
    local push_del=$(git diff --cached --name-status --diff-filter=D | sed 's/^D/  删除/' | head -20)

    if [ -n "$push_new" ] || [ -n "$push_mod" ] || [ -n "$push_del" ]; then
        echo "  即将推送的变动:"
        [ -n "$push_new" ] && echo "$push_new"
        [ -n "$push_mod" ] && echo "$push_mod"
        [ -n "$push_del" ] && echo "$push_del"
    fi

    git commit -m "hermes-sync from $(hostname) at $(date +%Y-%m-%d_%H:%M:%S)" 2>&1
    git pull --rebase --autostash origin main 2>&1
    git push origin main 2>&1
    echo "  推送完成。"
}

sync_sync() {
    echo ""
    echo "╔══════════════════════════════════════════════════════╗"
    echo "║          Hermes Agent 双向同步                       ║"
    echo "╚══════════════════════════════════════════════════════╝"
    echo ""
    init_repo
    sync_pull
    sync_push
    echo ""
    sync_report
}

sync_status() {
    init_repo
    sync_report
}

case "${1:-sync}" in
    sync)   sync_sync ;;
    push)   init_repo; collect_files; sync_push ;;
    pull)   init_repo; sync_pull ;;
    status) sync_status ;;
    report) sync_status ;;
    *)      echo "用法: hermes-sync {sync|push|pull|status|report}"; exit 1 ;;
esac
#!/usr/bin/env bash
# sync.sh —— 把本仓库的 skills 同步到 Codex 的唯一用户级来源。
#
# 用法:
#   ./sync.sh                                       同步全部 skill（rsync 镜像）到 ~/.agents/skills
#   ./sync.sh go-review                             只同步指定的 skill
#   ./sync.sh --link --profile core desktop-ai      按 catalog.yaml 的 profile 以软链接同步
#   ./sync.sh --link --profile core --prune         软链接同步，并把仓库中未选中的旧项移入备份
#   ./sync.sh --list-profiles                       列出 catalog.yaml 可用 profile 及技能数量
#   TARGETS="/tmp/skills-a /tmp/skills-b" ./sync.sh 自定义目标（空格分隔，路径不能含空格）
#
# 规则:
#   - TARGETS 未设置或留空时只写 ~/.agents/skills；缺失目录自动创建，不再默认写 Claude。
#   - CODEX_HOME 未设置或留空时回落 ~/.codex；用于定位旧 skills 和扫描目录外的备份。
#   - 默认使用 rsync 镜像；传 --link 时改用指向源仓库的软链接（推荐，避免实体拷贝漂移）。
#   - 全部同步并校验成功后，才将旧 $CODEX_HOME/skills 的对应副本移入备份。
#   - 自定义 TARGETS 未包含 ~/.agents/skills 时不迁移旧副本；旧 Codex skills 不能作为同步目标。
#   - 备份位于 $CODEX_HOME/skill-sync-backups/<唯一批次>/；.DS_Store 不同步。

set -euo pipefail
ROOT_DIR="$(cd -- "$(dirname -- "$0")" && pwd -P)"
CODEX_DIR="${CODEX_HOME:-${HOME}/.codex}"
CANONICAL_DIR="${HOME}/.agents/skills"
LEGACY_DIR="${CODEX_DIR}/skills"
BACKUP_DIR=""

die() { printf '错误：%s\n' "$*" >&2; exit 1; }
ensure_backup() {
    if [ -z "${BACKUP_DIR}" ]; then
        mkdir -p -- "${CODEX_DIR}/skill-sync-backups"
        backup_root="$(cd -- "${CODEX_DIR}/skill-sync-backups" && pwd -P)"
        [[ "${backup_root}" != "${ROOT_DIR}" && "${backup_root}" != "${ROOT_DIR}"/* &&
           "${backup_root}" != "${CANONICAL_DIR}" && "${backup_root}" != "${CANONICAL_DIR}"/* ]] || die '备份目录不能位于源码或技能扫描目录内'
        BACKUP_DIR="$(mktemp -d "${backup_root}/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")" || exit 1
        printf '备份目录：%s\n' "${BACKUP_DIR}"
    fi
}

parse_profiles() {
    command -v python3 >/dev/null 2>&1 || die '使用 --profile / --list-profiles 需要 python3'
    [ -f "${ROOT_DIR}/catalog.yaml" ] || die '缺少 catalog.yaml'
    python3 - "${ROOT_DIR}/catalog.yaml" "$@" <<'PY'
import re, sys
from collections import defaultdict

catalog = sys.argv[1]
mode = sys.argv[2]
requested = sys.argv[3:]

skills = {}
profiles_map = defaultdict(list)
cur = None
in_skills = False
in_profiles = False
for raw in open(catalog, encoding="utf-8"):
    line = raw.rstrip("\n")
    s = line.strip()
    if not s or s.startswith("#"):
        continue
    if line.startswith("skills:"):
        in_skills = True
        continue
    if not in_skills:
        continue
    m = re.match(r"^\s{2}- name:\s*([^\s#]+)\s*$", line)
    if m:
        cur = m.group(1)
        skills[cur] = []
        in_profiles = False
        continue
    if cur is None:
        continue
    mi = re.match(r"^\s{4}profiles:\s*\[\s*(.*?)\s*\]\s*$", line)
    if mi:
        ps = [p.strip() for p in mi.group(1).split(",") if p.strip()]
        skills[cur] = ps
        for p in ps:
            profiles_map[p].append(cur)
        in_profiles = False
        continue
    if re.match(r"^\s{4}profiles:\s*$", line):
        in_profiles = True
        continue
    if in_profiles and re.match(r"^\s{6}-\s+", line):
        p = re.sub(r"^\s{6}-\s+", "", line).strip()
        skills[cur].append(p)
        profiles_map[p].append(cur)
        continue
    if re.match(r"^\s{4}[a-z_]+:", line):
        in_profiles = False

if mode == "list":
    for p in sorted(profiles_map):
        print(f"{p}\t{len(profiles_map[p])}")
    sys.exit(0)

if requested == ["all"]:
    for name in sorted(skills):
        print(name)
    sys.exit(0)

unknown = [p for p in requested if p not in profiles_map]
if unknown:
    sys.stderr.write(f"未知 profile：{', '.join(unknown)}\n")
    sys.exit(1)

selected = sorted({name for p in requested for name in profiles_map[p]})
for name in selected:
    print(name)
PY
}

LINK_MODE=0
PRUNE_MODE=0
LIST_PROFILES=0
profiles=()
names=()
parsing_profiles=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --help)
            printf '%s\n' \
                '用法：./sync.sh [--link] [--prune] [--profile <p1> [p2 ...] | skill-name ...]' \
                '      ./sync.sh --list-profiles' \
                '默认以 rsync 镜像同步到 ~/.agents/skills；传 --link 使用软链接避免漂移。'
            exit 0
            ;;
        --link)
            LINK_MODE=1
            parsing_profiles=0
            shift
            ;;
        --prune)
            PRUNE_MODE=1
            parsing_profiles=0
            shift
            ;;
        --list-profiles)
            LIST_PROFILES=1
            parsing_profiles=0
            shift
            ;;
        --profile)
            parsing_profiles=1
            shift
            ;;
        --)
            parsing_profiles=0
            shift
            while [ "$#" -gt 0 ]; do names+=("$1"); shift; done
            ;;
        -*)
            die "未知选项：$1"
            ;;
        *)
            if [ "${parsing_profiles}" -eq 1 ]; then
                profiles+=("$1")
            else
                names+=("$1")
            fi
            shift
            ;;
    esac
done

if [ "${LIST_PROFILES}" -eq 1 ]; then
    parse_profiles list
    exit 0
fi

if [ "${#profiles[@]}" -gt 0 ] && [ "${#names[@]}" -gt 0 ]; then
    die '--profile 不能与显式 skill 名称混用'
fi

if [ "${LINK_MODE}" -eq 0 ]; then
    command -v rsync >/dev/null 2>&1 || die '需要 rsync'
fi
[[ "${CODEX_DIR}" = /* ]] || die 'CODEX_HOME 必须是绝对路径'

if [ "${#profiles[@]}" -gt 0 ]; then
    while IFS= read -r line; do
        [ -n "${line}" ] && names+=("${line}")
    done < <(parse_profiles select "${profiles[@]}")
elif [ "${#names[@]}" -eq 0 ]; then
    for manifest in "${ROOT_DIR}"/*/SKILL.md; do
        [ -f "${manifest}" ] || continue
        name="${manifest%/SKILL.md}"
        names+=("${name##*/}")
    done
fi
[ "${#names[@]}" -gt 0 ] || die '仓库中没有可同步的 skill'

# 先验证全部参数，避免路径穿越或参数拼错时发生部分同步。
for name in "${names[@]}"; do
    [[ "${name}" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "非法 skill 名称：${name}"
    [ -f "${ROOT_DIR}/${name}/SKILL.md" ] || die "${name}：不含 SKILL.md"
done

selected_contains() {
    local needle="$1"
    for item in "${names[@]}"; do
        [ "${item}" = "${needle}" ] && return 0
    done
    return 1
}

targets=("${CANONICAL_DIR}")
if [ -n "${TARGETS:-}" ]; then
    IFS=' ' read -r -a targets <<< "${TARGETS}"
fi
[ "${#targets[@]}" -gt 0 ] || die 'TARGETS 不能只有空格'
canonical_synced=0
index=0
for target in "${targets[@]}"; do
    [[ "${target}" = /* ]] || die "同步目标必须是绝对路径：${target}"
    mkdir -p -- "${target}"
    target="$(cd -- "${target}" && pwd -P)"
    [[ "${target}" != / && "${target}" != "${ROOT_DIR}" &&
       "${ROOT_DIR}" != "${target}"/* && "${target}" != "${ROOT_DIR}"/* ]] || die "目标不能与源码目录重叠：${target}"
    if [ -d "${LEGACY_DIR}" ]; then
        legacy_root="$(cd -- "${LEGACY_DIR}" && pwd -P)"
        if [[ "${target}" = "${legacy_root}" || "${target}" = "${legacy_root}"/* ]]; then
            die '请使用 ~/.agents/skills，不能重新写入旧 Codex skills 目录'
        fi
    fi
    index=$((index + 1))
    n=0
    for name in "${names[@]}"; do
        dest="${target}/${name}"
        if [ "${LINK_MODE}" -eq 1 ]; then
            if [ -L "${dest}" ] && [ "$(readlink "${dest}")" = "${ROOT_DIR}/${name}" ]; then
                n=$((n + 1))
                continue
            fi
            if [ -e "${dest}" ] || [ -L "${dest}" ]; then
                ensure_backup
                mkdir -p -- "${BACKUP_DIR}/target-${index}"
                mv -- "${dest}" "${BACKUP_DIR}/target-${index}/${name}"
            fi
            ln -s "${ROOT_DIR}/${name}" "${dest}"
            [ -f "${dest}/SKILL.md" ] || die "软链接校验失败：${name}"
        else
            if [ -e "${dest}" ] || [ -L "${dest}" ]; then
                ensure_backup
                mkdir -p -- "${BACKUP_DIR}/target-${index}"
                if [ -L "${dest}" ]; then
                    # 只移动链接本身，不能让 rsync --delete 写入链接指向的外部目录。
                    mv -- "${dest}" "${BACKUP_DIR}/target-${index}/${name}"
                else
                    [ -d "${dest}" ] || die "目标 skill 不是目录：${dest}"
                    cp -RP -- "${dest}" "${BACKUP_DIR}/target-${index}/${name}"
                fi
            fi
            rsync -ac --delete --exclude '.DS_Store' "${ROOT_DIR}/${name}/" "${dest}/"
            changes="$(rsync -acni --delete --exclude '.DS_Store' "${ROOT_DIR}/${name}/" "${dest}/")" || die "校验失败：${name}"
            [ -z "${changes}" ] || die "同步后仍有差异：${name}"
        fi
        n=$((n + 1))
    done

    pruned=0
    if [ "${PRUNE_MODE}" -eq 1 ]; then
        for manifest in "${ROOT_DIR}"/*/SKILL.md; do
            [ -f "${manifest}" ] || continue
            repo_skill="${manifest%/SKILL.md}"
            repo_skill="${repo_skill##*/}"
            if selected_contains "${repo_skill}"; then
                continue
            fi
            dest="${target}/${repo_skill}"
            if [ -e "${dest}" ] || [ -L "${dest}" ]; then
                ensure_backup
                mkdir -p -- "${BACKUP_DIR}/pruned-${index}"
                mv -- "${dest}" "${BACKUP_DIR}/pruned-${index}/${repo_skill}"
                pruned=$((pruned + 1))
            fi
        done
    fi

    if [ "${PRUNE_MODE}" -eq 1 ]; then
        printf '%s：已同步并校验 %s 个（模式：%s，已归档裁剪 %s 个）\n' "${target}" "${n}" "$([ "${LINK_MODE}" -eq 1 ] && echo link || echo copy)" "${pruned}"
    else
        printf '%s：已同步并校验 %s 个（模式：%s）\n' "${target}" "${n}" "$([ "${LINK_MODE}" -eq 1 ] && echo link || echo copy)"
    fi
    if [ -d "${CANONICAL_DIR}" ] && [[ "${target}" -ef "${CANONICAL_DIR}" ]]; then
        canonical_synced=1
    fi
done

# 所有目标成功后才迁移；仅处理本次选中的仓库 skill，不碰系统或第三方技能。
migrated=0
if [ "${canonical_synced}" -eq 1 ]; then
    [ ! -L "${LEGACY_DIR}" ] || die "旧 skills 根目录是链接，未迁移：${LEGACY_DIR}"
    if [ -d "${LEGACY_DIR}" ]; then
        legacy_root="$(cd -- "${LEGACY_DIR}" && pwd -P)"
        [[ "${legacy_root}" != "${ROOT_DIR}" && "${ROOT_DIR}" != "${legacy_root}"/* &&
           "${legacy_root}" != "${ROOT_DIR}"/* ]] || die '旧 skills 根目录与源码重叠，未迁移'
    fi
    for name in "${names[@]}"; do
        legacy="${LEGACY_DIR}/${name}"
        if [ -e "${legacy}" ] || [ -L "${legacy}" ]; then
            ensure_backup
            mkdir -p -- "${BACKUP_DIR}/legacy"
            mv -- "${legacy}" "${BACKUP_DIR}/legacy/${name}"
            migrated=$((migrated + 1))
        fi
    done
fi
printf '已备份迁移旧 Codex 副本：%s 个。\n' "${migrated}"
printf '%s\n' '若当前 Codex 技能列表仍显示旧路径，请重启 Codex 后开启新会话。'

#!/usr/bin/env bash
# 安装本仓依赖的外部第三方 skill。
#
# 外部 skill 的源码不进本仓（许可证与体积原因），只按 scripts/external-skills.json
# 里的来源和安装位置装到用户级目录。本脚本只读清单、只写目标目录，不改动仓库内容，
# 也不触碰项目自己的偏好文件（如 .baoyu-skills/<name>/EXTEND.md）。
#
# 用法：
#   scripts/install-external-skills.sh --list              # 打印清单
#   scripts/install-external-skills.sh --check             # 只读检查安装状态（不联网）
#   scripts/install-external-skills.sh                     # 默认 dry-run，打印将要做什么
#   scripts/install-external-skills.sh --apply             # 真正安装（需联网）
#   scripts/install-external-skills.sh --apply --force     # 覆盖已存在的安装
#   scripts/install-external-skills.sh --apply --link      # 实装一份，其余目标用软链
#   scripts/install-external-skills.sh --apply --only huashu-design
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="${MANIFEST:-$ROOT/scripts/external-skills.json}"
PY="${PYTHON:-python3}"
GIT="${GIT:-git}"

MODE="plan"
FORCE=0
LINK=0
ONLY=""
# 允许用环境变量覆盖目标根目录，便于离线演练和测试。
DEST_ROOT="${DEST_ROOT:-}"

log()  { printf '[external-skills] %s\n' "$*"; }
warn() { printf '[external-skills][WARN] %s\n' "$*" >&2; }
die()  { printf '[external-skills][FAIL] %s\n' "$*" >&2; exit 1; }

usage() {
  sed -n '2,19p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 0
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) MODE="apply" ;;
    --check) MODE="check" ;;
    --list)  MODE="list" ;;
    --force) FORCE=1 ;;
    --link)  LINK=1 ;;
    --only)  ONLY="${2:-}"; shift ;;
    --dest-root) DEST_ROOT="${2:-}"; shift ;;
    -h|--help) usage ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done

[[ -f "$MANIFEST" ]] || die "manifest not found: $MANIFEST"
command -v "$PY" >/dev/null 2>&1 || die "python3 not found; set PYTHON=<path>"

# 清单以 TSV 输出，避免在 bash 里解析 JSON。
manifest_rows() {
  "$PY" - "$MANIFEST" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
for s in data.get("skills", []):
    note = s.get("licenseNote") or ""
    sep = "\x1f"
    print(sep.join([
        s.get("name", ""),
        s.get("repo", ""),
        s.get("ref") or "",
        s.get("subpath") or ".",
        s.get("license", ""),
        ",".join(s.get("targets") or []),
        note.replace("\n", " "),
        s.get("sizeHint") or "",
    ]))
PY
}

target_dir() {
  local tool="$1"
  if [[ -n "$DEST_ROOT" ]]; then
    printf '%s/%s/skills' "$DEST_ROOT" "$tool"
    return 0
  fi
  case "$tool" in
    workbuddy) printf '%s/.workbuddy/skills' "$HOME" ;;
    claude)    printf '%s/.claude/skills' "$HOME" ;;
    codex)     printf '%s/.codex/skills' "$HOME" ;;
    agents)    printf '%s/.agents/skills' "$HOME" ;;
    *) return 1 ;;
  esac
}

# installed | incomplete | symlink | missing
state_of() {
  local dest="$1"
  if [[ -L "$dest" ]]; then
    printf 'symlink'
  elif [[ -e "$dest" ]]; then
    if [[ -f "$dest/SKILL.md" ]]; then printf 'installed'; else printf 'incomplete'; fi
  else
    printf 'missing'
  fi
}

relpath() {
  "$PY" -c 'import os,sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$1" "$2"
}

offline_hint() {
  local name="$1"
  warn "拉取 $name 失败。安装需要访问 github.com；如果已有可用安装，"
  warn "可以从有网络的机器直接拷贝，再回来跑 --check 复核，例如："
  warn "  rsync -a --exclude .git <有网机器>:<目标目录>/$name/ <本机目标目录>/$name/"
}

warn_license() {
  local name="$1" license="$2" note="$3"
  [[ "$license" == "unclear" || "$license" == "personal-use-only" ]] || return 0
  warn "$name 许可证：$license"
  [[ -n "$note" ]] && warn "  $note"
}

do_list() {
  manifest_rows | while IFS=$'\x1f' read -r name repo ref subpath license targets note size; do
    if [[ -n "$ONLY" && "$name" != "$ONLY" ]]; then continue; fi
    printf '%-18s <- %s%s  [%s]\n' "$name" "$repo" "${ref:+@$ref}" "$size"
    printf '  subpath: %s\n' "$subpath"
    printf '  targets: %s\n' "$targets"
    printf '  license: %s\n' "$license"
    [[ -n "$note" ]] && printf '  note:    %s\n' "$note"
    printf '\n'
  done
}

do_check() {
  local total=0 ok=0
  while IFS=$'\x1f' read -r name repo ref subpath license targets note size; do
    if [[ -n "$ONLY" && "$name" != "$ONLY" ]]; then continue; fi
    total=$((total + 1))
    printf '%s  (%s)\n' "$name" "$repo"
    IFS=',' read -r -a list <<< "$targets"
    for tool in "${list[@]}"; do
      local tdir dest st
      if ! tdir="$(target_dir "$tool")"; then
        warn "unknown target: $tool"
        continue
      fi
      dest="$tdir/$name"
      st="$(state_of "$dest")"
      case "$st" in
        installed)  ok=$((ok + 1)); printf '  [ok]      %-9s %s\n' "$tool" "$dest" ;;
        symlink)    ok=$((ok + 1)); printf '  [link]    %-9s %s -> %s\n' "$tool" "$dest" "$(readlink "$dest")" ;;
        incomplete) printf '  [partial] %-9s %s 缺少 SKILL.md，建议 --apply --force\n' "$tool" "$dest" ;;
        missing)    printf '  [missing] %-9s %s\n' "$tool" "$dest" ;;
      esac
    done
    printf '\n'
  done < <(manifest_rows)
  log "只读检查：$total 个 skill。修复用 --apply --only <name>（需联网）。"
}

print_plan() {
  local name repo ref subpath license targets note size
  while IFS=$'\x1f' read -r name repo ref subpath license targets note size; do
    if [[ -n "$ONLY" && "$name" != "$ONLY" ]]; then continue; fi
    printf '\n%s <- %s%s  [%s]\n' "$name" "$repo" "${ref:+@$ref}" "$size"
    printf '  license: %s\n' "$license"
    IFS=',' read -r -a list <<< "$targets"
    for tool in "${list[@]}"; do
      local tdir dest st
      if ! tdir="$(target_dir "$tool")"; then
        warn "unknown target: $tool"
        continue
      fi
      dest="$tdir/$name"
      st="$(state_of "$dest")"
      printf '  %-9s %-10s %s\n' "$tool" "$st" "$dest"
    done
  done < <(manifest_rows)
}

clone_source() {
  local repo="$1" ref="$2" dest="$3"
  local url="https://github.com/${repo}.git"
  local args=(clone --depth 1 --quiet)
  if [[ -n "$ref" ]]; then args+=(--branch "$ref"); fi
  "$GIT" "${args[@]}" "$url" "$dest" >/dev/null 2>&1
}

copy_tree() {
  local src="$1" dest="$2"
  if command -v rsync >/dev/null 2>&1; then
    rsync -a --exclude '.git' "$src/" "$dest/"
  else
    cp -R "$src"/. "$dest"/
    rm -rf "$dest/.git"
  fi
}

install_skill() {
  local name="$1" repo="$2" ref="$3" subpath="$4" targets="$5"
  local tmp src tool tdir dest st rc=0
  local -a list
  IFS=',' read -r -a list <<< "$targets"

  # 先看目标状态，全都已装就完全不联网。
  local pending=0
  for tool in "${list[@]}"; do
    tdir="$(target_dir "$tool")" || continue
    st="$(state_of "$tdir/$name")"
    if [[ "$st" == "installed" ]] && (( ! FORCE )); then
      log "$name: $tool 已安装，跳过"
    else
      pending=1
    fi
  done
  if (( pending == 0 )); then
    return 0
  fi

  tmp="$(mktemp -d)"
  log "$name: cloning $repo${ref:+@$ref}"
  if ! clone_source "$repo" "$ref" "$tmp/repo"; then
    rm -rf "$tmp"
    offline_hint "$name"
    return 1
  fi

  src="$tmp/repo/$subpath"
  if [[ ! -f "$src/SKILL.md" ]]; then
    warn "$name: 上游 $subpath 下没有 SKILL.md，清单里的路径或 ref 可能已过期"
    rm -rf "$tmp"
    return 1
  fi

  # --link：先在 agents（或首个目标）实装一份，其余软链过去。
  local canonical=""
  if (( LINK )); then
    for tool in "${list[@]}"; do
      if [[ "$tool" == "agents" ]]; then canonical="$(target_dir agents)"; fi
    done
    if [[ -z "$canonical" ]]; then canonical="$(target_dir "${list[0]}")" || canonical=""; fi
    # 实装位置必须先处理，否则后面的目标会先被实体复制，退化成多份拷贝。
    if [[ -n "$canonical" ]]; then
      local -a ordered=() rest=()
      for tool in "${list[@]}"; do
        if [[ "$(target_dir "$tool" 2>/dev/null || true)" == "$canonical" ]]; then
          ordered=("$tool")
        else
          rest+=("$tool")
        fi
      done
      list=("${ordered[@]}" "${rest[@]}")
    fi
  fi

  for tool in "${list[@]}"; do
    if ! tdir="$(target_dir "$tool")"; then
      warn "$name: unknown target $tool"
      rc=1
      continue
    fi
    dest="$tdir/$name"
    st="$(state_of "$dest")"

    if [[ "$st" == "symlink" ]]; then
      log "$name: $tool 已是软链 -> $(readlink "$dest")，跳过"
      continue
    fi
    if [[ "$st" == "installed" ]] && (( ! FORCE )); then
      continue
    fi

    mkdir -p "$tdir"

    if (( LINK )) && [[ -n "$canonical" ]] && [[ "$dest" != "$canonical/$name" ]] \
       && [[ -e "$canonical/$name" || -L "$canonical/$name" ]]; then
      rm -rf "$dest"
      ln -sfn "$(relpath "$canonical/$name" "$tdir")" "$dest"
      log "$name: $tool 软链 -> $canonical/$name"
      continue
    fi

    rm -rf "$dest"
    mkdir -p "$dest"
    copy_tree "$src" "$dest"

    if [[ -f "$dest/SKILL.md" ]]; then
      log "$name: 已安装到 $dest"
    else
      warn "$name: 复制后缺少 SKILL.md，安装不完整"
      rc=1
    fi
  done

  rm -rf "$tmp"
  return "$rc"
}

do_apply() {
  command -v "$GIT" >/dev/null 2>&1 || die "git not found"
  local rc=0 name repo ref subpath license targets note size
  local -a failed=()

  while IFS=$'\x1f' read -r name repo ref subpath license targets note size; do
    if [[ -n "$ONLY" && "$name" != "$ONLY" ]]; then continue; fi
    warn_license "$name" "$license" "$note"
    if ! install_skill "$name" "$repo" "$ref" "$subpath" "$targets"; then
      rc=1
      failed+=("$name")
    fi
  done < <(manifest_rows)

  if (( rc != 0 )); then
    warn "未完成：${failed[*]:-见上方日志}"
    return 1
  fi
  log "完成。跑 --check 复核；项目偏好仍在 .baoyu-skills/<name>/EXTEND.md，不受影响。"
}

case "$MODE" in
  list)  do_list ;;
  check) do_check ;;
  plan)
    log "清单：$MANIFEST"
    log "dry-run，不做任何写入。加 --apply 才执行（需联网）。"
    print_plan
    ;;
  apply)
    log "清单：$MANIFEST"
    do_apply
    ;;
  *) die "unknown mode: $MODE" ;;
esac

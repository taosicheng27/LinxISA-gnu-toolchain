#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# LFS 阶段调度器。阶段脚本放在 scripts/lfs/stages/<stage>.sh。
# 阶段脚本约定：
#   - 必须幂等（已安装/已打补丁时跳过）；
#   - 只用 00-env.sh 提供的变量；
#   - 失败时返回非零，调度器记录 fail 并停止；
#   - 产物/日志写入 $LFS/$LFS_BUILD/$LFS_STAMPS。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/lfs/00-env.sh"

STAGES_FILE="$ROOT/config/lfs-stages.tsv"
RESULTS="$LOGS_ROOT/lfs/results.tsv"
START_AT=""
STOP_AFTER=""
LIST=0
PLAN=0
ONLY=""

usage() {
  cat <<'EOF'
usage: run-lfs.sh [options]
  --list                列出阶段
  --plan                打印阶段与状态，不执行
  --start-at STAGE      从 STAGE 开始
  --stop-after STAGE    执行完 STAGE 后停止
  --only STAGE          只执行一个阶段
  -h, --help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list) LIST=1; shift ;;
    --plan) PLAN=1; shift ;;
    --start-at) START_AT="$2"; shift 2 ;;
    --stop-after) STOP_AFTER="$2"; shift 2 ;;
    --only) ONLY="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done

require_file "$STAGES_FILE"

if ((LIST || PLAN)); then
  printf '%-32s %-8s %-10s %s\n' "stage" "chapter" "status" "notes"
  while IFS=$'\t' read -r stage chapter packages status notes; do
    [[ "$stage" == "stage" || "$stage" == \#* ]] && continue
    [[ -z "$stage" ]] && continue
    printf '%-32s %-8s %-10s %s\n' "$stage" "$chapter" "$status" "$notes"
  done <"$STAGES_FILE"
  exit 0
fi

mkdir -p "$(dirname "$RESULTS")"
[[ -f "$RESULTS" ]] || printf 'stage\tresult\tseconds\n' >"$RESULTS"

started=0
[[ -z "$START_AT" ]] && started=1

while IFS=$'\t' read -r stage chapter packages status notes; do
  [[ "$stage" == "stage" || "$stage" == \#* ]] && continue
  [[ -z "$stage" ]] && continue

  if [[ -n "$ONLY" && "$stage" != "$ONLY" ]]; then
    continue
  fi
  if ((started == 0)); then
    if [[ "$stage" == "$START_AT" ]]; then
      started=1
    else
      continue
    fi
  fi

  script="$ROOT/scripts/lfs/stages/$stage.sh"
  log "===== $stage ====="
  if [[ ! -x "$script" ]]; then
    log "BLOCKED: no stage script: $script"
    printf '%s\tblocked\t0s\n' "$stage" >>"$RESULTS"
    if [[ -n "$STOP_AFTER" && "$stage" == "$STOP_AFTER" ]]; then break; fi
    continue
  fi

  t0=$SECONDS
  # Stage scripts (and QEMU -nographic) must not consume the remaining
  # lines of STAGES_FILE from stdin.
  if "$script" </dev/null >>"$LOGS_ROOT/lfs/$stage.log" 2>&1; then
    printf '%s\tpass\t%ss\n' "$stage" "$((SECONDS - t0))" >>"$RESULTS"
    log "PASS: $stage ($((SECONDS - t0))s)"
  else
    rc=$?
    printf '%s\tfail\t%ss\n' "$stage" "$((SECONDS - t0))" >>"$RESULTS"
    log "FAIL: $stage (exit $rc); log: $LOGS_ROOT/lfs/$stage.log"
    exit 1
  fi

  if [[ -n "$STOP_AFTER" && "$stage" == "$STOP_AFTER" ]]; then
    break
  fi
done <"$STAGES_FILE"

log "done; results: $RESULTS"

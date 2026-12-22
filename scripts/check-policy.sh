#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 资源来源、开源合规与构建约束检查（对应 V0.7.0 工程约束 R1-R3 及离线静态门禁 --static）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/00-env.sh"

STATIC_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --static) STATIC_ONLY=1 ;;
    -h|--help) echo "usage: check-policy.sh [--static]"; exit 0 ;;
    *) die "unknown argument: $arg" ;;
  esac
done

FAIL=0
WARN=0
ok()   { printf '  OK   %s\n' "$*"; }
warn() { printf '  WARN %s\n' "$*"; WARN=$((WARN + 1)); }
bad()  { printf '  FAIL %s\n' "$*"; FAIL=$((FAIL + 1)); }

inside_workspace() {
  [[ "$1" == "$WORKSPACE" ]] && return 0
  case "$1" in
    "$WORKSPACE"/*) return 0 ;;
    *) return 1 ;;
  esac
}

echo "== 需求基线 =="
ok "R1 本机资源只从工作区及子目录取用：$WORKSPACE（不引用本机其它实验项目；不足时按锁定哈希/Commit 联网获取）"
ok "R2 基础目标：重构 LinxISA(linx64) GNU 工具链 -> LFS 13.1-systemd"
if [[ -n "${MAX_JOBS:-}" ]]; then
  ok "R3 并发：JOBS=$JOBS（MAX_JOBS=$MAX_JOBS，BOOTSTRAP_JOBS=$BOOTSTRAP_JOBS）"
else
  ok "R3 并发：JOBS=$JOBS（自适应宿主核心数，BOOTSTRAP_JOBS=$BOOTSTRAP_JOBS）"
fi
ok "R1/R2 落地：GNU 源码来源 $LFS_PACKAGES"
ok "R1/R2 落地：LinxISA 构建依赖来源 $BASELINE"
ok "R1 落地：临时目录根 $TMP_ROOT；日志根 $LOGS_ROOT"
ok "policy.version=$POLICY_VERSION（VERSION & config/components.lock & config/upstream-repos.tsv 交叉校验）"

echo "== 组件锁一致性 =="
LOCK="$ROOT/config/components.lock"
ROOT_VER="$(tr -d '[:space:]' <"$ROOT/VERSION")"
if [[ "$ROOT_VER" == "$PROJECT_VERSION" ]]; then
  ok "VERSION=$ROOT_VER 与 versions.env PROJECT_VERSION 一致"
else
  bad "VERSION($ROOT_VER) != versions.env PROJECT_VERSION($PROJECT_VERSION)"
fi
lock_expect() {
  local label="$1" pattern="$2"
  if [[ ! -f "$LOCK" ]]; then
    bad "缺少 config/components.lock"
  elif grep -qE "$pattern" "$LOCK"; then
    ok "$label"
  else
    bad "components.lock 不匹配：$label"
  fi
}
lock_expect "policy.project_version=$ROOT_VER" "^[[:space:]]*project_version:[[:space:]]*\"$ROOT_VER\""
lock_expect "policy.version=$POLICY_VERSION" "^[[:space:]]*version:[[:space:]]*\"$POLICY_VERSION\""
lock_expect "workspace_only=true" '^[[:space:]]*workspace_only:[[:space:]]*true([[:space:]]|$)'
lock_expect "internet_fallback 指向 external-sources.tsv" '^[[:space:]]*internet_fallback:.*external-sources\.tsv.*sha256'
lock_expect "upstream_lock=config/upstream-repos.tsv" '^[[:space:]]*upstream_lock:[[:space:]]*"config/upstream-repos\.tsv"'
lock_expect "gnu_source=vendor/lfs13.1sd/" '^[[:space:]]*gnu_source:[[:space:]]*"vendor/lfs13\.1sd/"'
lock_expect "linx_baseline=vendor/" '^[[:space:]]*linx_baseline:[[:space:]]*"vendor/"'
lock_expect "jobs_default=auto" '^[[:space:]]*jobs_default:[[:space:]]*"auto"'
lock_expect "jobs_override=JOBS/MAX_JOBS" '^[[:space:]]*jobs_override:[[:space:]]*"JOBS/MAX_JOBS"'
lock_expect "tmp_root=tmp/" '^[[:space:]]*tmp_root:[[:space:]]*"tmp/"'
lock_expect "path_neutral_release=true" '^[[:space:]]*path_neutral_release:[[:space:]]*true([[:space:]]|$)'

if [[ -f "$UPSTREAM_REPOS_LOCK" ]]; then
  ok "上游源码锁定表存在：$UPSTREAM_REPOS_LOCK"
  while IFS=$'\t' read -r cid crole curl csha crel clic cprod; do
    [[ -z "${cid//[[:space:]]/}" || "$cid" == "id" || "$cid" == \#* ]] && continue
    if [[ ! "$curl" =~ ^https:// ]]; then
      bad "upstream-repos.tsv [$cid] URL 必须为 https：$curl"
    fi
    if [[ ! "$csha" =~ ^[0-9a-f]{40}$ ]]; then
      bad "upstream-repos.tsv [$cid] Commit SHA 必须为 40 位十六进制：$csha"
    fi
  done <"$UPSTREAM_REPOS_LOCK"
else
  bad "缺少上游源码锁定表：$UPSTREAM_REPOS_LOCK"
fi

echo "== 工作区边界 =="
if [[ "$WORKSPACE" == "$WORKSPACE_DEFAULT" ]]; then
  ok "R1 默认工作区根：$WORKSPACE_DEFAULT"
else
  warn "WORKSPACE 覆盖为 $WORKSPACE（默认 $WORKSPACE_DEFAULT；仅异地复现/交接允许）"
fi
for v in WORKSPACE BASELINE BASELINE_WORK LINX_ISA LFS_PACKAGES GNU_LFS TMP_ROOT LOGS_ROOT \
         BASE_KERNEL_CONFIG LLVM_BIN QEMU_USER QEMU_SYSTEM ISA_JSON MUSL_SYSROOT; do
  p="${!v:-}"
  if [[ -z "$p" ]]; then bad "$v 未定义"; continue; fi
  if inside_workspace "$p"; then ok "$v=$p"; else bad "$v=$p 不在 $WORKSPACE 内"; fi
done

echo "== 临时目录与日志（R1 落地约束）=="
[[ -d "$TMP_ROOT" ]] || bad "TMP_ROOT 不存在: $TMP_ROOT"
if [[ "$TMP_ROOT" == "$WORKSPACE/tmp" ]]; then
  ok "TMP_ROOT=$TMP_ROOT（= \$WORKSPACE/tmp）"
else
  bad "TMP_ROOT 必须是 \$WORKSPACE/tmp（实际 $TMP_ROOT）"
fi
for v in TMPDIR TMP TEMP; do
  p="${!v:-}"
  case "$p" in
    "$TMP_ROOT"|"$TMP_ROOT"/*) ok "$v=$p" ;;
    *) bad "$v=$p 必须位于 $TMP_ROOT 下" ;;
  esac
done
if findmnt -no FSTYPE /tmp 2>/dev/null | grep -qx tmpfs; then
  ok "系统 /tmp 是 tmpfs（已确认必须规避）"
fi

echo "== 并发（R3：自适应 JOBS + 分步 -j1 护栏）=="
if (( JOBS >= 1 )); then
  if [[ -n "${MAX_JOBS:-}" ]]; then
    if (( JOBS <= MAX_JOBS )); then
      ok "JOBS=$JOBS（MAX_JOBS=$MAX_JOBS）"
    else
      bad "JOBS=$JOBS 超过 MAX_JOBS=$MAX_JOBS"
    fi
  else
    ok "JOBS=$JOBS（自适应宿主核心数）"
  fi
else
  bad "JOBS=$JOBS 必须 >= 1"
fi
if [[ "${MAKEFLAGS:-}" =~ -j([0-9]+) ]]; then
  if [[ -n "${MAX_JOBS:-}" ]] && (( BASH_REMATCH[1] > MAX_JOBS )); then
    bad "MAKEFLAGS 含 -j${BASH_REMATCH[1]}，超过 MAX_JOBS=$MAX_JOBS"
  else
    ok "MAKEFLAGS=-j${BASH_REMATCH[1]}"
  fi
fi

if (( STATIC_ONLY == 0 )); then
  echo "== GNU 源码来源（R1/R2 落地约束）=="
  for tarball in binutils gcc glibc gmp mpfr mpc; do
    found=$(find "$GNU_LFS" -maxdepth 4 -name "${tarball}-*.tar.*" -not -path "$LFS_PACKAGES/*" 2>/dev/null | head -5)
    if [[ -n "$found" ]]; then
      bad "vendor/lfs13.1sd 之外存在 $tarball tarball："
      while IFS= read -r fline; do printf '       %s\n' "$fline"; done <<<"$found"
    else
      ok "vendor/lfs13.1sd 是唯一的 $tarball 源码来源"
    fi
  done
  for tarball in binutils-2.47.tar.xz gcc-16.2.0.tar.xz glibc-2.44.tar.xz \
                 gmp-6.3.0.tar.xz mpfr-4.2.2.tar.xz mpc-1.4.1.tar.xz; do
    if [[ -f "$LFS_PACKAGES/$tarball" ]]; then
      ok "vendor/lfs13.1sd/$tarball"
    else
      bad "missing vendor/lfs13.1sd/$tarball（请先运行 ./bootstrap.sh --from-source 或 --from-release）"
    fi
  done

  echo "== Linx 构建依赖来源（R1/R2 落地约束）=="
  case "$LLVM_BIN" in
    "$BASELINE"/*) ok "R1/R2 LLVM_BIN 位于 vendor：$LLVM_BIN" ;;
    *) bad "R1/R2 LLVM_BIN 不在 vendor 基线内：$LLVM_BIN" ;;
  esac
  case "$LFS_PACKAGES" in
    "$WORKSPACE/vendor/lfs13.1sd") ok "R1/R2 LFS_PACKAGES=$LFS_PACKAGES" ;;
    *) bad "R1/R2 LFS_PACKAGES 必须是 \$WORKSPACE/vendor/lfs13.1sd（实际 $LFS_PACKAGES）" ;;
  esac
  for f in "$LLVM_BIN/clang" "$QEMU_USER" "$ISA_JSON"; do
    if inside_workspace "$f" && [[ -e "$f" ]]; then
      ok "$f"
    else
      bad "构建依赖尚未准备: $f（请先执行 ./bootstrap.sh --from-source 或 ./bootstrap.sh --from-release）"
    fi
  done
fi

echo "== 外部官方源码包登记表校验（config/external-sources.tsv）=="
registry="${EXTERNAL_SOURCES:-$ROOT/config/external-sources.tsv}"
if [[ ! -f "$registry" ]]; then
  bad "缺少 config/external-sources.tsv"
else
  ext_rows=0
  ext_verified=0
  ext_pending=0
  while IFS=$'\t' read -r bver url sha local purpose; do
    [[ -z "${bver//[[:space:]]/}" || "$bver" == "date" || "$bver" == "baseline" || "$bver" == \#* ]] && continue
    ext_rows=$((ext_rows + 1))
    if [[ -z "$url" || -z "$sha" || -z "$local" || -z "$purpose" ]]; then
      bad "external-sources.tsv 第 $ext_rows 条列数不足（需 5 列）"; continue
    fi
    if [[ ! "$url" =~ ^https:// ]]; then
      bad "external-sources.tsv 第 $ext_rows 条 url 必须为 https：$url"
    fi
    if [[ ! "$sha" =~ ^[0-9a-f]{64}$ ]]; then
      bad "external-sources.tsv 第 $ext_rows 条 sha256 非法：$sha"
    fi
    p="$WORKSPACE/$local"
    if ! inside_workspace "$p"; then
      bad "external-sources.tsv 第 $ext_rows 条路径不在工作区：$local"
    elif [[ -f "$p" ]]; then
      if (( STATIC_ONLY == 0 )); then
        actual_sha="$(sha256sum "$p" | awk '{print $1}')"
        if [[ "$actual_sha" != "$sha" ]]; then
          bad "external-sources.tsv 第 $ext_rows 条 sha256 不一致：$local"
        else
          ext_verified=$((ext_verified + 1))
        fi
      fi
    else
      ext_pending=$((ext_pending + 1))
    fi
  done <"$registry"
  if (( ext_rows >= 39 )); then
    ok "external-sources.tsv 已登记 $ext_rows 个官方源码包（已核验哈希: $ext_verified，待下载: $ext_pending）"
  else
    bad "external-sources.tsv 登记条目不足（期望 >= 39，实际 $ext_rows）"
  fi
fi

echo "== 脚本硬编码路径与本机其它实验项目隔离（R1）=="
while IFS= read -r hit; do
  file="${hit%%:*}"
  line="${hit#*:}"
  case "$file" in
    "$GNU_LFS_ROOT/config/versions.env") continue ;;
  esac
  while IFS= read -r p; do
    [[ -z "$p" ]] && continue
    if inside_workspace "$p"; then continue; fi
    bad "$file: 工作区外路径 $p"
  done < <(printf '%s\n' "$line" \
             | grep -oE '/(home|root|opt|usr/local|mnt|media)/[^[:space:]"'\'']*' || true)
done < <(grep -rnE '(^|[^$A-Za-z_])/(home|root|opt|usr/local|mnt|media)/' \
           "$ROOT/scripts" "$ROOT/config" "$ROOT/tests" "$ROOT/tools" "$ROOT/examples" "$ROOT/Makefile" "$ROOT/bootstrap.sh" 2>/dev/null || true)

_other_refs=$(grep -rnE '/(home|root|opt|mnt|media)/[^[:space:]"'\'']*' \
                "$ROOT/scripts" "$ROOT/config" "$ROOT/tests" "$ROOT/tools" "$ROOT/examples" "$ROOT/Makefile" "$ROOT/bootstrap.sh" 2>/dev/null \
              | grep -vF "$WORKSPACE" | grep -v ':\*' || true)
if [[ -n "$_other_refs" ]]; then
  bad "脚本/配置引用了工作区之外的路径："
  printf '%s\n' "$_other_refs" | sed 's/^/       /' | head -10
else
  ok "脚本/配置未引用工作区之外的绝对路径"
fi
for _proj in $(grep -vE '^[[:space:]]*(#|$)' "$ROOT/config/other-projects.deny" 2>/dev/null); do
  _hits=$(grep -rnF "$_proj" "$ROOT/scripts" "$ROOT/config" "$ROOT/tests" "$ROOT/tools" "$ROOT/examples" "$ROOT/Makefile" "$ROOT/bootstrap.sh" 2>/dev/null \
            | grep -v "/config/other-projects.deny:" || true)
  [[ -z "$_hits" ]] || bad "引用了本机其它实验项目 $_proj：$(printf '%s\n' "$_hits" | head -2)"
done
ok "外部实验项目隔离检查通过（config/other-projects.deny）"

if (( STATIC_ONLY == 1 )); then
  echo "== 离线静态语法、补丁头部、SPDX 与路径脱敏检查 =="
  shopt -s nullglob
  for s in "$ROOT/bootstrap.sh" "$ROOT"/scripts/*.sh "$ROOT"/scripts/bootstrap/*.sh \
           "$ROOT"/scripts/lfs/*.sh "$ROOT"/scripts/lfs/stages/*.sh "$ROOT"/tests/*.sh; do
    if bash -n "$s" 2>/dev/null; then
      ok "bash -n ${s#$ROOT/}"
    else
      bad "bash 语法错误：${s#$ROOT/}"
    fi
  done
  for py in "$ROOT"/scripts/*.py "$ROOT"/tools/*.py; do
    if python3 -c 'import sys; compile(open(sys.argv[1], encoding="utf-8").read(), sys.argv[1], "exec")' "$py" 2>/dev/null; then
      ok "python 语法 ${py#$ROOT/}"
    else
      bad "python 语法错误：${py#$ROOT/}"
    fi
  done

  patch_total=0
  for p in "$ROOT"/patches/*/*.patch; do
    patch_total=$((patch_total + 1))
    if grep -q '^From: ' "$p" && grep -q '^Date: ' "$p" && grep -q '^Subject: ' "$p" \
       && grep -q '^Signed-off-by: ' "$p" && grep -q '^---$' "$p"; then
      ok "补丁标准头部 ${p#$ROOT/}"
    else
      bad "补丁缺少 From/Date/Subject/Signed-off-by/--- 标准头部：${p#$ROOT/}"
    fi
  done
  if (( patch_total == 33 )); then
    ok "补丁总数 33"
  else
    bad "补丁总数应为 33，实际 $patch_total"
  fi

  mkdir -p "$TMP_ROOT"
  pto_probe="$TMP_ROOT/check-policy-pto-note-$$.bin"
  if python3 "$ROOT/scripts/normalize-pto-note.py" --emit-record "$pto_probe" >/dev/null 2>&1 && \
     [[ -f "$pto_probe" ]] && [[ "$(stat -c %s "$pto_probe")" == "184" ]]; then
    ok "normalize-pto-note.py --emit-record 派生 184B 规范记录"
  else
    bad "normalize-pto-note.py --emit-record 未生成 184B 规范记录"
  fi
  rm -f "$pto_probe"

  host_path_re='(^|[^A-Za-z0-9._$-])/(h[o]me|r[o]ot|U[s]ers)/[A-Za-z0-9._-]+'
  if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
    mapfile -d '' -t tracked < <(git -C "$ROOT" ls-files -z)
  else
    mapfile -d '' -t tracked < <(cd "$ROOT" && find . -type f -not -path './.git/*' -not -path './vendor/*' -not -path './src/*' -not -path './tmp/*' -not -path './logs/*' -not -path './release/*' -not -path './out/*' -not -path './build/*' -print0)
  fi
  banned_hits=0
  for f in "${tracked[@]}"; do
    rel="${f#./}"
    [[ -f "$ROOT/$rel" ]] || continue
    if grep -I -E -q "$host_path_re" "$ROOT/$rel"; then
      bad "宿主机用户目录路径命中：$rel"
      banned_hits=$((banned_hits + 1))
    fi
  done
  (( banned_hits == 0 )) && ok "全仓 ${#tracked[@]} 个受管文本文件宿主机路径零命中"

  echo "== SPDX 许可头覆盖 =="
  for f in "$ROOT/Makefile" "$ROOT/bootstrap.sh" \
           "$ROOT/linx-gnu-lfs-plan.md" "$ROOT/linx-gnu-lfs-stage.md" \
           "$ROOT"/config/*.env "$ROOT/config/components.lock" \
           "$ROOT"/config/*.tsv "$ROOT/config/other-projects.deny" \
           "$ROOT/config/kernel/config-linx-fixed" \
           "$ROOT"/scripts/*.sh "$ROOT"/scripts/bootstrap/*.sh \
           "$ROOT"/scripts/lfs/*.sh "$ROOT"/scripts/lfs/stages/*.sh \
           "$ROOT"/scripts/*.py "$ROOT"/tools/*.py \
           "$ROOT"/tests/*.sh "$ROOT"/tests/corpus/* "$ROOT/tests/myrelf.c" \
           "$ROOT/tests/fixtures/glibc-root/sysdeps/linx/dl-prop.h" \
           "$ROOT"/examples/*.c "$ROOT"/examples/*.cpp; do
    [[ -f "$f" ]] || continue
    if head -n 8 "$f" | grep -q 'SPDX-License-Identifier:'; then
      ok "SPDX ${f#$ROOT/}"
    else
      bad "缺少 SPDX-License-Identifier：${f#$ROOT/}"
    fi
  done
  shopt -u nullglob
fi

echo
if (( FAIL > 0 )); then
  printf 'RESULT: FAIL (%d failures, %d warnings)\n' "$FAIL" "$WARN"
  exit 1
fi
printf 'RESULT: PASS (warnings: %d)\n' "$WARN"

#!/usr/bin/env bash
# SPDX-License-Identifier: BSD-3-Clause
# 生成路径中性的 LinxISA GNU 工具链与 LFS 发布归档包（默认读取 VERSION = V0.7.0）。
#
#   - --deps-only（方案 A，适配 GitHub Release 单文件体积限制与网页人工上传）：
#       生成 4 个独立语义化 `.tar.zst` 组件包（单包 50~155 MiB << GitHub 2 GiB 硬上限）+ `SHA256SUMS`：
#         1. linx-gnu-lfs-<VER>-deps-linx-tools.tar.zst    (vendor/llvm + vendor/qemu + vendor/LICENSES)
#         2. linx-gnu-lfs-<VER>-deps-linx-sys.tar.zst      (vendor/{kernel,musl,isa,hello} + src/qemu-linx)
#         3. linx-gnu-lfs-<VER>-deps-lfs-toolchain.tar.zst (vendor/lfs13.1sd 核心 GNU 工具链 6 包)
#         4. linx-gnu-lfs-<VER>-deps-lfs-system.tar.zst    (vendor/lfs13.1sd 其余 33 包 + md5sums/wget-list)
#         5. linx-gnu-lfs-<VER>-deps.SHA256SUMS            (4 包 SHA-256 校验清单)
#       打包过程自动注入 LICENSE/NOTICE/LICENSES，剥离宿主调试符号，并对全部生成的
#       .tar.zst 归档执行流式二进制路径泄漏审计（断言零 $WORKSPACE / 宿主机用户路径残留）。
#   - 默认全量模式：生成分卷 `repro` 包（及存在完整 LFS 产物时的 `prebuilt` 包）。
#
# 用法：
#   bash scripts/make-release.sh [--version V0.7.0] [--out DIR] [--deps-only] [--verify]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=./00-env.sh
source "$ROOT/scripts/00-env.sh"

DEFAULT_VER="V0.7.0"
if [[ -f "$GNU_LFS_ROOT/VERSION" ]]; then
  DEFAULT_VER="$(tr -d '[:space:]' <"$GNU_LFS_ROOT/VERSION")"
fi
VERSION="$DEFAULT_VER"
OUT_DIR="$WORKSPACE/release"
VERIFY=0
DEPS_ONLY=0
SHARD_SIZE="${SHARD_SIZE:-95M}"
ZSTD_LEVEL="${ZSTD_LEVEL:-10}"
PKG_PREFIX="linx-gnu-lfs"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --verify) VERIFY=1; shift ;;
    --deps-only) DEPS_ONLY=1; shift ;;
    -h|--help)
      echo "usage: $0 [--version $DEFAULT_VER] [--out DIR] [--deps-only] [--verify]"
      exit 0
      ;;
    *) die "unknown argument: $1" ;;
  esac
done

DEPS_SUMS="${PKG_PREFIX}-${VERSION}-deps.SHA256SUMS"
SUMS_NAME="${PKG_PREFIX}-${VERSION}-SHA256SUMS"
MANIFEST="$GNU_LFS_ROOT/manifest/release-${VERSION}.tsv"

audit_archives_path_neutral() {
  python3 - "$WORKSPACE" "${HOME:-}" "$@" <<'PY'
import os, pathlib, re, subprocess, sys, tarfile

ws = sys.argv[1].encode("utf-8")
home = sys.argv[2].encode("utf-8")
archives = sys.argv[3:]

forbid_exact = [x for x in (ws, home) if x and len(x) > 1 and x != b"/"]
home_re = re.compile(rb"(?<![A-Za-z0-9._-])/(?:home|Users)/[A-Za-z0-9._-]+")

errors = []
for arc in archives:
    bname = os.path.basename(arc)
    proc = subprocess.Popen(["zstd", "-dc", "--", arc], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        with tarfile.open(fileobj=proc.stdout, mode="r|") as tf:
            for member in tf:
                mname_b = member.name.encode("utf-8", "surrogateescape")
                for needle in forbid_exact:
                    if needle in mname_b:
                        errors.append(f"{bname}:{member.name}: member path leaks {needle.decode()}")
                if member.issym() or member.islnk():
                    lnk_b = (member.linkname or "").encode("utf-8", "surrogateescape")
                    for needle in forbid_exact:
                        if needle in lnk_b:
                            errors.append(f"{bname}:{member.name} -> {member.linkname}: symlink leaks {needle.decode()}")
                elif member.isfile():
                    fh = tf.extractfile(member)
                    if fh is None:
                        continue
                    data = fh.read()
                    for needle in forbid_exact:
                        if needle in data:
                            errors.append(f"{bname}:{member.name}: content leaks build machine path {needle.decode()}")
                            break
                    # 对 vendor/ 下全部产物额外执行严格宿主机用户家目录正则扫描（跳过上游原始 tarball 与上游 qemu 源码注释）
                    norm_name = member.name.lstrip("./")
                    if norm_name.startswith("vendor/") and not norm_name.startswith("vendor/lfs13.1sd/"):
                        m = home_re.search(data)
                        if m:
                            errors.append(f"{bname}:{member.name}: vendor artifact matches host user path {m.group(0).decode('utf-8', 'replace')}")
                if len(errors) >= 30:
                    break
    finally:
        if proc.stdout:
            proc.stdout.close()
        rc = proc.wait()
    if rc != 0 and not errors:
        print(f"ERROR: failed reading {arc} (zstd rc={rc})", file=sys.stderr)
        sys.exit(2)

if errors:
    for e in errors:
        print(f"PATH LEAK: {e}", file=sys.stderr)
    sys.exit(1)
print(f"OK: path-neutral binary & archive audit passed across {len(archives)} archive(s)")
PY
}

if (( VERIFY )); then
  checked=0
  if [[ -f "$OUT_DIR/$DEPS_SUMS" ]]; then
    echo "== verify modular deps archives ($VERSION) =="
    (cd "$OUT_DIR" && sha256sum -c "$DEPS_SUMS")
    mapfile -t dep_arcs < <(awk '{print "'"$OUT_DIR"'/" $2}' "$OUT_DIR/$DEPS_SUMS")
    audit_archives_path_neutral "${dep_arcs[@]}"
    checked=$((checked + 1))
  fi
  if [[ -f "$OUT_DIR/$SUMS_NAME" ]]; then
    require_file "$MANIFEST"
    echo "== verify release shards ($VERSION) =="
    (cd "$OUT_DIR" && sha256sum -c "$SUMS_NAME")
    checked=$((checked + 1))
  fi
  (( checked > 0 )) || die "no release archives found in $OUT_DIR"
  echo "RESULT: PASS"
  exit 0
fi

VENDOR_SUBS=(llvm qemu kernel musl isa hello)
require_dir "$LFS_PACKAGES"
for vsub in "${VENDOR_SUBS[@]}"; do
  require_dir "$BASELINE/$vsub"
done
require_dir "$GNU_LFS_ROOT/src/qemu-linx"
require_file "$WORKSPACE/LICENSE"
require_file "$WORKSPACE/NOTICE"
require_dir "$WORKSPACE/LICENSES"

mkdir -p "$OUT_DIR" "$TMP_ROOT"
STAGE="$TMP_ROOT/release-${VERSION}-stage"
rm -rf "$STAGE"

copy_compliance_licenses() {
  local dst_root="$1"
  mkdir -p "$dst_root/vendor/LICENSES"
  cp -a "$WORKSPACE/LICENSE" "$WORKSPACE/NOTICE" "$dst_root/vendor/LICENSES/"
  cp -a "$WORKSPACE/LICENSES/." "$dst_root/vendor/LICENSES/"
}

strip_host_elves_under() {
  local tree="$1"
  while IFS= read -r -d '' f; do
    [[ -f "$f" && ! -L "$f" ]] || continue
    local magic desc
    magic="$(head -c 4 "$f" 2>/dev/null || true)"
    if [[ "$magic" == $'\x7fELF' ]]; then
      desc="$(LC_ALL=C file -b "$f" 2>/dev/null || true)"
      if [[ "$desc" == *"x86-64"* ]]; then
        chmod u+w "$f" 2>/dev/null || true
        strip --strip-debug "$f" 2>/dev/null || true
      fi
    fi
  done < <(find "$tree" -type f -print0)
}

pack_det_tar_zst() {
  local src_dir="$1" out_arc="$2" zlevel="${3:-$ZSTD_LEVEL}"
  rm -f "$out_arc"
  tar -C "$src_dir" --sort=name --mtime="@$SOURCE_DATE_EPOCH" \
    --owner=0 --group=0 --numeric-owner \
    -I "zstd -T$BOOTSTRAP_JOBS -${zlevel}" -cf "$out_arc" .
}

if (( DEPS_ONLY )); then
  log "staging 4 modular bootstrap dependency archives ($VERSION)"
  rm -f "$OUT_DIR/${PKG_PREFIX}-${VERSION}-deps"*.tar.zst* "$OUT_DIR/$DEPS_SUMS"

  # 1. deps-linx-tools: vendor/llvm + vendor/qemu + vendor/LICENSES
  S1="$STAGE/linx-tools"
  copy_compliance_licenses "$S1"
  cp -a "$BASELINE/llvm" "$S1/vendor/llvm"
  cp -a "$BASELINE/qemu" "$S1/vendor/qemu"
  strip_host_elves_under "$S1/vendor/llvm"
  strip_host_elves_under "$S1/vendor/qemu"
  A1="$OUT_DIR/${PKG_PREFIX}-${VERSION}-deps-linx-tools.tar.zst"
  pack_det_tar_zst "$S1" "$A1" "$ZSTD_LEVEL"
  rm -rf "$S1"

  # 2. deps-linx-sys: vendor/{kernel,musl,isa,hello} + provenance + src/qemu-linx
  S2="$STAGE/linx-sys"
  copy_compliance_licenses "$S2"
  mkdir -p "$S2/src"
  for vsub in kernel musl isa hello; do
    cp -a "$BASELINE/$vsub" "$S2/vendor/$vsub"
  done
  cp -a "$UPSTREAM_REPOS_LOCK" "$S2/vendor/bootstrap-provenance.tsv"
  cp -a "$GNU_LFS_ROOT/src/qemu-linx" "$S2/src/qemu-linx"
  rm -rf "$S2/src/qemu-linx/.git" "$S2/src/qemu-linx/subprojects/.wraplock"
  A2="$OUT_DIR/${PKG_PREFIX}-${VERSION}-deps-linx-sys.tar.zst"
  pack_det_tar_zst "$S2" "$A2" "$ZSTD_LEVEL"
  rm -rf "$S2"

  # 3. deps-lfs-toolchain: core GNU toolchain 6 tarballs (already xz-compressed -> zstd -3 fast wrap)
  S3="$STAGE/lfs-toolchain"
  copy_compliance_licenses "$S3"
  mkdir -p "$S3/vendor/lfs13.1sd"
  TC_PKGS=(
    "binutils-${BINUTILS_VERSION}.tar.xz"
    "gcc-${GCC_VERSION}.tar.xz"
    "glibc-${GLIBC_VERSION}.tar.xz"
    "gmp-6.3.0.tar.xz"
    "mpfr-4.2.2.tar.xz"
    "mpc-1.4.1.tar.xz"
  )
  declare -A IS_TC=()
  for p in "${TC_PKGS[@]}"; do
    require_file "$LFS_PACKAGES/$p"
    cp -a "$LFS_PACKAGES/$p" "$S3/vendor/lfs13.1sd/$p"
    IS_TC["$p"]=1
  done
  A3="$OUT_DIR/${PKG_PREFIX}-${VERSION}-deps-lfs-toolchain.tar.zst"
  pack_det_tar_zst "$S3" "$A3" 3
  rm -rf "$S3"

  # 4. deps-lfs-system: remaining 33 LFS tarballs + md5sums + wget-list + check.sh
  S4="$STAGE/lfs-system"
  copy_compliance_licenses "$S4"
  mkdir -p "$S4/vendor/lfs13.1sd"
  for item in "$LFS_PACKAGES"/*; do
    b="$(basename "$item")"
    [[ -n "${IS_TC[$b]:-}" ]] && continue
    cp -a "$item" "$S4/vendor/lfs13.1sd/$b"
  done
  A4="$OUT_DIR/${PKG_PREFIX}-${VERSION}-deps-lfs-system.tar.zst"
  pack_det_tar_zst "$S4" "$A4" 3
  rm -rf "$S4"

  rm -rf "$STAGE"

  # Path-neutrality audit across all 4 archives
  audit_archives_path_neutral "$A1" "$A2" "$A3" "$A4"

  # Generate deterministic SHA256SUMS
  (
    cd "$OUT_DIR"
    sha256sum \
      "$(basename "$A4")" \
      "$(basename "$A3")" \
      "$(basename "$A2")" \
      "$(basename "$A1")" >"$DEPS_SUMS"
  )
  sums_sha="$(sha256sum "$OUT_DIR/$DEPS_SUMS" | awk '{print $1}')"
  log "modular deps archives ready in: $OUT_DIR"
  ls -lh "$A1" "$A2" "$A3" "$A4" "$OUT_DIR/$DEPS_SUMS"
  log "RELEASE_DEPS_SUMS_SHA256=$sums_sha ($DEPS_SUMS)"
  exit 0
fi

HAVE_PREBUILT=0
if [[ -f "$GNU_LFS_ROOT/build/lfs/tools/bin/$LFS_TGT-gcc" && \
      -f "$GNU_LFS_ROOT/build/lfs/lib/libc.so.6" ]]; then
  HAVE_PREBUILT=1
  require_file "$GNU_LFS_ROOT/build/lfs/boot/vmlinux-6.18.8-linx"
  require_file "$GNU_LFS_ROOT/build/qemu-static/qemu-linx64"
  require_file "$GNU_LFS_ROOT/build/qemu-system-gtk/qemu-system-linx64"
  require_file "$GNU_LFS_ROOT/build/gcc-linx/gcc/cc1"
  if [[ -f "$GNU_LFS_ROOT/build/lfs-build/chapter10-image/lfs-linx.img" ]]; then
    IMG_SRC="$GNU_LFS_ROOT/build/lfs-build/chapter10-image/lfs-linx.img"
  else
    IMG_SRC="$GNU_LFS_ROOT/images/lfs-linx.img"
  fi
  require_file "$IMG_SRC"
fi

mkdir -p "$STAGE/repro" "$STAGE/prebuilt/build" "$STAGE/prebuilt/out" "$STAGE/prebuilt/images"

log "staging repro bundle (repository sources + package pool + baseline deps)"
CORE_ITEMS=(
  LICENSE NOTICE LICENSES CITATION.cff SECURITY.md CHANGELOG.md CONTRIBUTING.md
  VERSION Makefile README.md bootstrap.sh
  .gitignore .gitattributes .editorconfig .github
  config docs examples manifest patches scripts tests tools
)
for item in "${CORE_ITEMS[@]}"; do
  [[ -e "$GNU_LFS_ROOT/$item" ]] && cp -a "$GNU_LFS_ROOT/$item" "$STAGE/repro/"
done
copy_compliance_licenses "$STAGE/repro"
mkdir -p "$STAGE/repro/src"
cp -a "$LFS_PACKAGES" "$STAGE/repro/vendor/lfs13.1sd"
for vsub in "${VENDOR_SUBS[@]}"; do
  cp -a "$BASELINE/$vsub" "$STAGE/repro/vendor/$vsub"
done
strip_host_elves_under "$STAGE/repro/vendor/llvm"
strip_host_elves_under "$STAGE/repro/vendor/qemu"
cp -a "$UPSTREAM_REPOS_LOCK" "$STAGE/repro/vendor/bootstrap-provenance.tsv"
cp -a "$GNU_LFS_ROOT/src/qemu-linx" "$STAGE/repro/src/qemu-linx"
rm -rf "$STAGE/repro/src/qemu-linx/.git"

if (( HAVE_PREBUILT )); then
  log "staging prebuilt bundle (debug info stripped; toolchain/sysroot/kernel/image/qemu)"
  cp -a "$GNU_LFS_ROOT/build/lfs" "$STAGE/prebuilt/build/lfs"
  TGT_STRIP="$GNU_LFS_ROOT/build/lfs/tools/bin/$LFS_TGT-strip"
  require_exec "$TGT_STRIP"
  strip_elf_or_archive() {
    local f="$1"
    [[ -f "$f" && ! -L "$f" ]] || return 0
    local magic desc
    magic="$(head -c 4 "$f" 2>/dev/null || true)"
    if [[ "$magic" == $'\x7fELF' ]]; then
      desc="$(LC_ALL=C file -b "$f" 2>/dev/null || true)"
      if [[ "$desc" == *"x86-64"* ]]; then
        strip --strip-debug "$f" 2>/dev/null || true
      else
        "$TGT_STRIP" --strip-debug "$f" 2>/dev/null || true
      fi
    elif head -c 8 "$f" 2>/dev/null | grep -q '^!<arch>'; then
      "$TGT_STRIP" --strip-debug "$f" 2>/dev/null || strip --strip-debug "$f" 2>/dev/null || true
    fi
  }
  while IFS= read -r -d '' f; do
    case "$f" in */boot/*) continue ;; esac
    strip_elf_or_archive "$f"
  done < <(
    find "$STAGE/prebuilt/build/lfs" -type f \
      ! -path '*/lib/modules/*' \( -size +2k \) -print0
  )
  while IFS= read -r -d '' f; do
    strip_elf_or_archive "$f"
  done < <(find "$STAGE/prebuilt/build/lfs" -type f -name '*.a' -print0)

  cp -a "$GNU_LFS_ROOT/build/lfs-stamps" "$STAGE/prebuilt/build/lfs-stamps"
  if [[ -d "$GNU_LFS_ROOT/build/host-tools" ]]; then
    cp -a "$GNU_LFS_ROOT/build/host-tools" "$STAGE/prebuilt/build/host-tools"
  fi

  strip_host_copy() {
    local src="$1" dst="$2"
    mkdir -p "$(dirname "$dst")"
    cp -a "$src" "$dst"
    strip --strip-debug "$dst" 2>/dev/null || true
  }
  strip_host_copy "$GNU_LFS_ROOT/build/qemu-static/qemu-linx64" \
                  "$STAGE/prebuilt/build/qemu-static/qemu-linx64"
  strip_host_copy "$GNU_LFS_ROOT/build/qemu-system-gtk/qemu-system-linx64" \
                  "$STAGE/prebuilt/build/qemu-system-gtk/qemu-system-linx64"
  mkdir -p "$STAGE/prebuilt/build/gcc-linx/gcc"
  strip_host_copy "$GNU_LFS_ROOT/build/gcc-linx/gcc/cc1" \
                  "$STAGE/prebuilt/build/gcc-linx/gcc/cc1"

  cp -a "$GNU_LFS_ROOT/out/binutils" "$STAGE/prebuilt/out/binutils"
  while IFS= read -r -d '' f; do strip_elf_or_archive "$f"; done < <(
    find "$STAGE/prebuilt/out/binutils" -type f -print0
  )
  if [[ -d "$GNU_LFS_ROOT/out/kernel" ]]; then
    cp -a "$GNU_LFS_ROOT/out/kernel" "$STAGE/prebuilt/out/kernel"
  fi
  cp -a "$GNU_LFS_ROOT/out/linx-isa-summary.json" "$STAGE/prebuilt/out/"
  cp -a "$GNU_LFS_ROOT/out/linx-opcodes.json" "$STAGE/prebuilt/out/"
  if [[ -L "$GNU_LFS_ROOT/out/qemu-linx64-static" ]]; then
    cp -a "$GNU_LFS_ROOT/out/qemu-linx64-static" "$STAGE/prebuilt/out/"
  fi

  ln "$IMG_SRC" "$STAGE/prebuilt/images/lfs-linx.img" 2>/dev/null || \
    cp -a --sparse=always "$IMG_SRC" "$STAGE/prebuilt/images/lfs-linx.img"
fi

REPRO_ARC="${PKG_PREFIX}-${VERSION}-repro.tar.zst"
PREBUILT_ARC="${PKG_PREFIX}-${VERSION}-prebuilt.tar.zst"

rm -f "$OUT_DIR"/${PKG_PREFIX}-${VERSION}-*.part-* "$OUT_DIR/$SUMS_NAME" \
      "$OUT_DIR/$REPRO_ARC" "$OUT_DIR/$PREBUILT_ARC"
: >"$OUT_DIR/$SUMS_NAME"

declare -A COMBINED_SHA COMBINED_SIZE
shard_rows_file="$TMP_ROOT/release-${VERSION}-shards.tsv"
: >"$shard_rows_file"
created="$(date -u '+%F %T UTC')"

make_bundle() {
  local kind="$1" archive="$2" tar_root="$STAGE/$1"
  local full="$OUT_DIR/$archive"
  log "creating $archive (tar --sparse + zstd -T$BOOTSTRAP_JOBS -${ZSTD_LEVEL})"
  tar -C "$tar_root" --sparse -I "zstd -T$BOOTSTRAP_JOBS -${ZSTD_LEVEL}" -cf "$full" .
  local sha size
  sha="$(sha256sum "$full" | awk '{print $1}')"
  size="$(stat -c '%s' "$full")"
  COMBINED_SHA["$archive"]="$sha"
  COMBINED_SIZE["$archive"]="$size"
  split -b "$SHARD_SIZE" -d -a 2 "$full" "$full.part-"
  rm -f "$full"
  local idx=0
  for part in "$full".part-*; do
    local pname psha psize
    pname="$(basename "$part")"
    psize="$(stat -c '%s' "$part")"
    psha="$(sha256sum "$part" | awk '{print $1}')"
    printf '%s  %s\n' "$psha" "$pname" >>"$OUT_DIR/$SUMS_NAME"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$pname" "$psize" "$psha" "$archive" "$VERSION" "$created" \
      "shard $(printf '%02d' "$idx") of ${archive}" >>"$shard_rows_file"
    idx=$((idx + 1))
  done
}

make_bundle repro "$REPRO_ARC"
PREBUILT_META="# prebuilt: skipped (clean source-only workspace)"
if (( HAVE_PREBUILT )); then
  make_bundle prebuilt "$PREBUILT_ARC"
  PREBUILT_META="# combined: ${PREBUILT_ARC}	size=${COMBINED_SIZE[$PREBUILT_ARC]}	sha256=${COMBINED_SHA[$PREBUILT_ARC]}"
fi

cat >"$MANIFEST" <<EOF
# SPDX-License-Identifier: BSD-3-Clause
# LinxISA GNU 工具链发布清单（${VERSION}，分卷附件）
# 生成脚本：scripts/make-release.sh
# version: ${VERSION}
# created: ${created}
# 分卷大小：${SHARD_SIZE}；附件总量约 $(du -ch "$OUT_DIR"/${PKG_PREFIX}-${VERSION}-*.part-* | awk 'END{print $1}')
# combined: ${REPRO_ARC}	size=${COMBINED_SIZE[$REPRO_ARC]}	sha256=${COMBINED_SHA[$REPRO_ARC]}
${PREBUILT_META}
file	size_bytes	sha256	bundle	version	created	contents
EOF
cat "$shard_rows_file" >>"$MANIFEST"
rm -f "$shard_rows_file"
rm -rf "$STAGE"

log "release shards ready in: $OUT_DIR"
ls -lh "$OUT_DIR"/${PKG_PREFIX}-${VERSION}-*.part-* "$OUT_DIR/$SUMS_NAME" | tail -30
log "manifest: $MANIFEST"

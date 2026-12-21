#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# 把 squashfs 根文件系统封成「可裸写」的整块 UBI 镜像（ubinize 产物）。
#
# 用途：原厂系统里没有任何 UBI 用户态工具（ubiformat/ubiattach/ubimkvol/
# ubiupdatevol 都没有），只有 nandwrite。有了这个镜像，原厂 shell 一条命令
# 就能把系统盘写进去，不需要先进内存系统：
#
#   nandwrite -p /dev/mtd<N> rootfs.ubi
#
# 生成两个卷，与运行时布局一致：
#   vol_id=0  rootfs       动态卷，放 squashfs（内核靠卷名 "rootfs" 自动 ubiblock 挂根）
#   vol_id=1  rootfs_data  动态卷，内容是一个「已格式化的空 UBIFS」（mkfs.ubifs 生成），
#                          首启直接挂上空 overlay，不依赖现场格式化
#
# 用法: d849n-mkubi.sh <staging_dir_host> <squashfs> <输出> [分区大小] [PEB] [页大小]
set -e

STAGING="$1"
ROOTFS="$2"
OUT="$3"
PART=${4:-0xc400000}
PEB=${5:-0x20000}
PAGE=${6:-2048}

[ -s "$ROOTFS" ] || { echo "ERR: 根文件系统不存在: $ROOTFS" >&2; exit 1; }

UBINIZE="$STAGING/bin/ubinize"
[ -x "$UBINIZE" ] || UBINIZE=$(command -v ubinize || true)
[ -x "$UBINIZE" ] || { echo "ERR: 找不到 ubinize" >&2; exit 1; }

# LEB = PEB - 2 页（EC + VID 头各占一页）
TOTAL_PEBS=$(( PART / PEB ))
LEB=$(( PEB - 2 * PAGE ))
# 预留：2 个 layout 卷 + 坏块/磨损均衡冗余；只声明 90% 容量，避免内核 attach 时
# 判定“卷超过可用空间”直接失败（宁可少几 MB，也不能开不了机）
BUDGET=$(( (TOTAL_PEBS - 2) * 90 / 100 ))
# rootfs 卷大小必须按 LEB 对齐（ubinize 硬要求），且要能装下实际 squashfs
ROOTFS_SZ=$(stat -c%s "$ROOTFS")
ROOTFS_LEBS=$(( (ROOTFS_SZ + LEB - 1) / LEB ))
ROOTFS_VOLSZ=$(( ROOTFS_LEBS * LEB ))
DATA_LEBS=$(( BUDGET - ROOTFS_LEBS ))
[ "$DATA_LEBS" -gt 0 ] || { echo "ERR: 分区太小" >&2; exit 1; }

DATA_SIZE=$(( DATA_LEBS * LEB ))

# rootfs_data 不能用零长度文件：新版 ubinize 直接判定
#   error!: empty file "..." referred from section "rootfs_data"
# 而往里塞垃圾字节又会让首启挂载失败（UBIFS 超级块不对），所以这里先用
# mkfs.ubifs 造一个「已格式化的空 UBIFS」当卷内容——首启直接挂上空文件系统，
# 不需要依赖 fstools 现场格式化。
MKFS="$STAGING/bin/mkfs.ubifs"
[ -x "$MKFS" ] || MKFS=$(command -v mkfs.ubifs || true)
[ -x "$MKFS" ] || { echo "ERR: 找不到 mkfs.ubifs（rootfs_data 空卷必须靠它生成）" >&2; exit 1; }

EMPTYDIR=$(mktemp -d)
EMPTY=$(mktemp)
# -m 页 -e LEB -c 最大 LEB 数，必须与 ubinize 的几何一致，否则内核挂不上
"$MKFS" -m "$PAGE" -e "$LEB" -c "$DATA_LEBS" -r "$EMPTYDIR" -o "$EMPTY" >/dev/null
[ -s "$EMPTY" ] || { echo "ERR: mkfs.ubifs 没生成 rootfs_data 空卷" >&2; exit 1; }
CFG=$(mktemp)

cat > "$CFG" <<CFGEOF
[rootfs]
mode=ubi
image=$ROOTFS
vol_id=0
vol_type=dynamic
vol_name=rootfs
vol_size=$ROOTFS_VOLSZ

[rootfs_data]
mode=ubi
image=$EMPTY
vol_id=1
vol_type=dynamic
vol_name=rootfs_data
vol_size=$DATA_SIZE
CFGEOF

echo "=== 生成整块 UBI 镜像 ==="
echo "  分区 $PART  PEB $PEB  页 $PAGE  LEB $LEB"
echo "  总 PEB $TOTAL_PEBS  预算 $BUDGET LEB"
echo "  rootfs      $ROOTFS_LEBS LEB ($(( ROOTFS_VOLSZ / 1024 / 1024 )) MiB, 实际 squashfs $(( ROOTFS_SZ / 1024 / 1024 )) MiB)"
echo "  rootfs_data $DATA_LEBS LEB ($(( DATA_SIZE / 1024 / 1024 )) MiB)"

"$UBINIZE" -o "$OUT" -m "$PAGE" -p "$PEB" -s 512 -O "$PAGE" -v "$CFG" >/dev/null
rm -rf "$CFG" "$EMPTY" "$EMPTYDIR"

MAGIC=$(dd if="$OUT" bs=4 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')
[ "$MAGIC" = "55424923" ] || { echo "ERR: 输出不是 UBI 镜像 (magic=$MAGIC)" >&2; exit 1; }
printf '  输出 %s  %s 字节  magic=%s (UBI#)\n' "$OUT" "$(stat -c%s "$OUT")" "$MAGIC"

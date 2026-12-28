#!/usr/bin/env bash
set -euo pipefail

STATE_FILE="/var/lib/archmacos-resized-size"

ROOT_SRC="$(findmnt -n -o SOURCE / || true)"
if [[ -z "$ROOT_SRC" || ! -b "$ROOT_SRC" ]]; then
  echo "archmacos-grow-root: root source is not a block device ($ROOT_SRC), skipping."
  exit 0
fi

ROOT_DEV="$(readlink -f "$ROOT_SRC")"
DEV_NAME="$(basename "$ROOT_DEV")"

if [[ ! -f "/sys/class/block/${DEV_NAME}/partition" ]]; then
  echo "archmacos-grow-root: $ROOT_DEV is not a partition, skipping."
  exit 0
fi

PART_NUM="$(cat "/sys/class/block/${DEV_NAME}/partition")"
PKNAME="$(lsblk -no PKNAME "$ROOT_DEV" | head -n1 | tr -d '[:space:]')"
if [[ -z "$PKNAME" ]]; then
  echo "archmacos-grow-root: could not resolve parent disk for $ROOT_DEV, skipping."
  exit 0
fi
DISK="/dev/${PKNAME}"

DISK_SIZE="$(blockdev --getsize64 "$DISK")"
if [[ -f "$STATE_FILE" ]]; then
  LAST_SIZE="$(cat "$STATE_FILE" 2>/dev/null || true)"
  if [[ "$LAST_SIZE" == "$DISK_SIZE" ]]; then
    exit 0
  fi
fi

echo "archmacos-grow-root: checking expansion for $ROOT_DEV on $DISK (part $PART_NUM, size ${DISK_SIZE} bytes)..."

# Move backup GPT header to the end of the physical USB flash drive
sgdisk -e "$DISK" || true

# Expand root partition (growpart exits 1 when there is no space to grow)
if growpart "$DISK" "$PART_NUM"; then
  echo "archmacos-grow-root: partition $PART_NUM expanded."
else
  rc=$?
  if [[ "$rc" -eq 1 ]]; then
    echo "archmacos-grow-root: partition $PART_NUM already fills available space."
  else
    echo "archmacos-grow-root: growpart returned unexpected exit code $rc" >&2
    exit "$rc"
  fi
fi

partprobe "$DISK" || true
udevadm settle || true
resize2fs "$ROOT_DEV"

mkdir -p "$(dirname "$STATE_FILE")"
printf '%s\n' "$DISK_SIZE" > "$STATE_FILE"
echo "archmacos-grow-root: complete."

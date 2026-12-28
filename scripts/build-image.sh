#!/usr/bin/env bash
set -euo pipefail

# Configurable build parameters (can be overridden via environment variables)
WORK_DIR="${WORK_DIR:-/work}"
OUT_DIR="${OUT_DIR:-${WORK_DIR}/out}"
IMAGE_NAME="${IMAGE_NAME:-archmacos-x86_64}"
IMAGE_SIZE_GB="${IMAGE_SIZE_GB:-12}"
USERNAME="${USERNAME:-macos}"
PASSWORD="${PASSWORD:-archmacos}"
HOSTNAME="${HOSTNAME:-archmacos}"
TIMEZONE="${TIMEZONE:-Asia/Jakarta}"
THEME_MODE="${THEME_MODE:-dark}"
INCLUDE_NVIDIA="${INCLUDE_NVIDIA:-true}"

MOUNT_DIR="/mnt/archmacos"
RAW_IMG="${OUT_DIR}/${IMAGE_NAME}.img"
LOOP_DEV=""

if [[ "$THEME_MODE" != "dark" && "$THEME_MODE" != "light" ]]; then
  echo "Invalid THEME_MODE='$THEME_MODE' (must be dark or light)." >&2
  exit 1
fi

if [[ "$EUID" -ne 0 ]]; then
  echo "build-image.sh must run as root." >&2
  exit 1
fi

cleanup() {
  local exit_code=$?
  set +e
  if mountpoint -q "${MOUNT_DIR}/boot/efi" 2>/dev/null; then
    umount -lf "${MOUNT_DIR}/boot/efi"
  fi
  if mountpoint -q "${MOUNT_DIR}" 2>/dev/null; then
    gpgconf --homedir "${MOUNT_DIR}/etc/pacman.d/gnupg" --kill all 2>/dev/null || true
    pkill -f "${MOUNT_DIR}" 2>/dev/null || true
    fuser -km "${MOUNT_DIR}" 2>/dev/null || true
    sleep 1
    sync
    umount -R "${MOUNT_DIR}" 2>/dev/null || umount -lf "${MOUNT_DIR}"
  fi
  if [[ -n "$LOOP_DEV" ]] && losetup "$LOOP_DEV" >/dev/null 2>&1; then
    losetup -d "$LOOP_DEV"
  fi
  if [[ "$exit_code" -ne 0 ]]; then
    echo "Build failed (exit code ${exit_code}). Cleaned up mounts and loop device." >&2
  fi
}
trap cleanup EXIT

echo "=== [1/9] Preparing Arch builder container ==="
cat > /etc/pacman.d/mirrorlist <<'EOF'
Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch
Server = https://fastly.mirror.pkgbuild.com/$repo/os/$arch
Server = https://mirror.rackspace.com/archlinux/$repo/os/$arch
EOF

if [[ ! -d /etc/pacman.d/gnupg/private-keys-v1.d ]] || ! compgen -G "/etc/pacman.d/gnupg/private-keys-v1.d/*.key" >/dev/null; then
  pacman-key --init
fi
pacman-key --populate archlinux

pacman -Sy --noconfirm --needed archlinux-keyring \
  arch-install-scripts parted dosfstools e2fsprogs gptfdisk util-linux xz git curl rsync psmisc

mkdir -p "$OUT_DIR" "$MOUNT_DIR"
rm -f "$RAW_IMG" "${RAW_IMG}.xz" "${RAW_IMG}.xz.sha256"

echo "=== [2/9] Allocating ${IMAGE_SIZE_GB}G raw image and GPT hybrid layout ==="
truncate -s "${IMAGE_SIZE_GB}G" "$RAW_IMG"

LOOP_DEV="$(losetup --find --show --partscan "$RAW_IMG")"
echo "Attached loop device: $LOOP_DEV"

parted --script "$LOOP_DEV" \
  mklabel gpt \
  mkpart ARCHMAC_BIOS 1MiB 3MiB \
  set 1 bios_grub on \
  mkpart ARCHMAC_EFI fat32 3MiB 515MiB \
  set 2 esp on \
  mkpart ARCHMAC_ROOT ext4 515MiB 100%

partprobe "$LOOP_DEV" || true
udevadm settle || true

EFI_PART="${LOOP_DEV}p2"
ROOT_PART="${LOOP_DEV}p3"

for _ in $(seq 1 20); do
  if [[ -b "$EFI_PART" && -b "$ROOT_PART" ]]; then
    break
  fi
  sleep 0.5
  partprobe "$LOOP_DEV" || true
done

if [[ ! -b "$EFI_PART" || ! -b "$ROOT_PART" ]]; then
  echo "Partition nodes ${EFI_PART} / ${ROOT_PART} did not appear." >&2
  ls -la /dev/loop* || true
  exit 1
fi

echo "=== [3/9] Formatting partitions (FAT32 ESP + ext4 Root) ==="
mkfs.fat -F32 -n ARCHMAC_EFI "$EFI_PART"
mkfs.ext4 -F -L ARCHMAC_ROOT "$ROOT_PART"

mount "$ROOT_PART" "$MOUNT_DIR"
mkdir -p "${MOUNT_DIR}/boot/efi"
mount "$EFI_PART" "${MOUNT_DIR}/boot/efi"

echo "=== [4/9] Collecting package lists ==="
read_pkg_file() {
  local file="$1"
  if [[ ! -f "$file" ]]; then
    echo "Missing package file: $file" >&2
    exit 1
  fi
  sed -e 's/#.*$//' -e '/^[[:space:]]*$/d' "$file"
}

mapfile -t PKGS < <(
  read_pkg_file "${WORK_DIR}/config/packages-base.txt"
  read_pkg_file "${WORK_DIR}/config/packages-gpu.txt"
  if [[ "$INCLUDE_NVIDIA" == "true" ]]; then
    read_pkg_file "${WORK_DIR}/config/packages-nvidia.txt"
  fi
  read_pkg_file "${WORK_DIR}/config/packages-desktop.txt"
  read_pkg_file "${WORK_DIR}/config/packages-apps.txt"
)

echo "Installing ${#PKGS[@]} packages via pacstrap (INCLUDE_NVIDIA=${INCLUDE_NVIDIA})..."
pacstrap -K -C "${WORK_DIR}/config/pacman.conf" "$MOUNT_DIR" "${PKGS[@]}"

echo "=== [5/9] Copying pacman config, mirrors, and rootfs overlay ==="
install -Dm644 "${WORK_DIR}/config/pacman.conf" "${MOUNT_DIR}/etc/pacman.conf"
install -Dm644 /etc/pacman.d/mirrorlist "${MOUNT_DIR}/etc/pacman.d/mirrorlist"

cp -a "${WORK_DIR}/rootfs/." "${MOUNT_DIR}/"
chmod 755 "${MOUNT_DIR}/etc/grub.d/41_archmacos_safemode"
chmod 755 "${MOUNT_DIR}"/usr/local/bin/*

echo "=== [6/9] Generating portable /etc/fstab (using blkid UUIDs) ==="
ROOT_UUID="$(blkid -s UUID -o value "$ROOT_PART")"
EFI_UUID="$(blkid -s UUID -o value "$EFI_PART")"
if [[ -z "$ROOT_UUID" || -z "$EFI_UUID" ]]; then
  echo "ERROR: Could not read UUID via blkid for ${ROOT_PART} / ${EFI_PART}!" >&2
  exit 1
fi

cat > "${MOUNT_DIR}/etc/fstab" <<EOF
# Portable ArchMacOS /etc/fstab (UUID-based; ext4 journal kept enabled for crash safety)
UUID=${ROOT_UUID}  /          ext4   defaults,noatime,commit=60             0 1
UUID=${EFI_UUID}   /boot/efi  vfat   defaults,noatime,fmask=0077,dmask=0077 0 2

# Store temporary files in RAM to reduce USB flash wear
tmpfs              /tmp       tmpfs  defaults,noatime,mode=1777             0 0
EOF

echo "--- Generated /etc/fstab ---"
cat "${MOUNT_DIR}/etc/fstab"

echo "=== [7/9] Running chroot setup (users, WhiteSur themes, initramfs, GRUB) ==="
install -Dm755 "${WORK_DIR}/scripts/chroot-setup.sh" "${MOUNT_DIR}/root/chroot-setup.sh"

arch-chroot "$MOUNT_DIR" /usr/bin/env \
  USER=root \
  SUDO_USER=root \
  HOME=/root \
  USERNAME="$USERNAME" \
  PASSWORD="$PASSWORD" \
  HOSTNAME="$HOSTNAME" \
  TIMEZONE="$TIMEZONE" \
  THEME_MODE="$THEME_MODE" \
  LOOP_DEV="$LOOP_DEV" \
  ROOT_PART="$ROOT_PART" \
  ROOT_UUID="$ROOT_UUID" \
  bash /root/chroot-setup.sh

rm -f "${MOUNT_DIR}/root/chroot-setup.sh"

echo "=== [8/9] Verifying bootloader, fstab & UUID portability ==="
GRUB_CFG="${MOUNT_DIR}/boot/grub/grub.cfg"
EFI_BIN="${MOUNT_DIR}/boot/efi/EFI/BOOT/BOOTX64.EFI"
FSTAB_FILE="${MOUNT_DIR}/etc/fstab"

if grep -qE '/dev/loop|/swapfile' "$FSTAB_FILE"; then
  echo "ERROR: ${FSTAB_FILE} contains forbidden /dev/loop or /swapfile reference!" >&2
  exit 1
fi

if [[ ! -f "$GRUB_CFG" ]]; then
  echo "ERROR: ${GRUB_CFG} missing!" >&2
  exit 1
fi
if ! grep -q "UUID=" "$GRUB_CFG"; then
  echo "ERROR: ${GRUB_CFG} does not reference root by UUID=!" >&2
  exit 1
fi
if grep -q "/dev/loop" "$GRUB_CFG"; then
  echo "ERROR: ${GRUB_CFG} contains forbidden /dev/loop reference!" >&2
  exit 1
fi
if [[ ! -f "$EFI_BIN" ]]; then
  echo "ERROR: Removable UEFI binary ${EFI_BIN} missing!" >&2
  exit 1
fi

echo "Verified: GRUB uses UUID=, no /dev/loop leaks, and BOOTX64.EFI exists."

# Clean pacman cache and zero-fill free space for tighter xz compression
rm -rf "${MOUNT_DIR}"/var/cache/pacman/pkg/*
rm -rf "${MOUNT_DIR}"/tmp/*
echo "Zero-filling unused space on root filesystem..."
dd if=/dev/zero of="${MOUNT_DIR}/zero.fill" bs=4M status=none || true
rm -f "${MOUNT_DIR}/zero.fill"
sync

sync
gpgconf --homedir "${MOUNT_DIR}/etc/pacman.d/gnupg" --kill all 2>/dev/null || true
pkill -f "${MOUNT_DIR}" 2>/dev/null || true
fuser -km "${MOUNT_DIR}" 2>/dev/null || true
sleep 1
sync

umount -R "$MOUNT_DIR"
losetup -d "$LOOP_DEV"
LOOP_DEV=""

echo "=== [9/9] Compressing image with xz and generating SHA-256 ==="
xz -T0 -6 -v "$RAW_IMG"
(
  cd "$OUT_DIR"
  sha256sum "${IMAGE_NAME}.img.xz" > "${IMAGE_NAME}.img.xz.sha256"
)

echo "Build complete!"
ls -lh "${OUT_DIR}/${IMAGE_NAME}.img.xz" "${OUT_DIR}/${IMAGE_NAME}.img.xz.sha256"
cat "${OUT_DIR}/${IMAGE_NAME}.img.xz.sha256"

#!/usr/bin/env bash
set -euo pipefail

ERRORS=0

check_file() {
  local f="$1"
  if [[ ! -f "$f" ]]; then
    echo "[MISSING] $f"
    ERRORS=$((ERRORS + 1))
  fi
}

echo "=== ArchMacOS Repository Validation ==="

REQUIRED_FILES=(
  ".gitattributes"
  ".gitignore"
  ".github/workflows/build-archmacos.yml"
  "README.md"
  "config/pacman.conf"
  "config/packages-base.txt"
  "config/packages-gpu.txt"
  "config/packages-nvidia.txt"
  "config/packages-desktop.txt"
  "config/packages-apps.txt"
  "scripts/build-image.sh"
  "scripts/chroot-setup.sh"
  "scripts/validate-repo.sh"
  "rootfs/etc/mkinitcpio.conf"
  "rootfs/etc/vconsole.conf"
  "rootfs/etc/default/grub"
  "rootfs/etc/grub.d/41_archmacos_safemode"
  "rootfs/etc/systemd/journald.conf.d/10-usb-volatile.conf"
  "rootfs/etc/systemd/zram-generator.conf"
  "rootfs/etc/systemd/system/archmacos-grow-root.service"
  "rootfs/etc/sddm.conf.d/10-archmacos.conf"
  "rootfs/etc/environment.d/10-archmacos.conf"
  "rootfs/usr/local/bin/archmacos-grow-root.sh"
  "rootfs/usr/local/bin/archmacos-first-login.sh"
  "rootfs/usr/local/bin/archmacos-theme-switch"
)

for f in "${REQUIRED_FILES[@]}"; do
  check_file "$f"
done

echo "Checking for CRLF line endings..."
while IFS= read -r -d '' file; do
  if grep -q $'\r' "$file"; then
    echo "[CRLF] $file contains Windows CR line endings!"
    ERRORS=$((ERRORS + 1))
  fi
done < <(find . -type f ! -path './.git/*' ! -path './out/*' -print0)

echo "Checking shell script syntax..."
for shfile in scripts/*.sh rootfs/usr/local/bin/* rootfs/etc/grub.d/41_archmacos_safemode; do
  if [[ -f "$shfile" ]]; then
    if ! bash -n "$shfile"; then
      echo "[SYNTAX] bash -n failed on $shfile"
      ERRORS=$((ERRORS + 1))
    fi
  fi
done

echo "Checking for deprecated Arch Linux package names..."
for pkgfile in config/packages-*.txt; do
  if grep -E '^[[:space:]]*(libva-mesa-driver|p7zip|nvidia)[[:space:]]*$' "$pkgfile"; then
    echo "[DEPRECATED] Forbidden package name found in $pkgfile"
    ERRORS=$((ERRORS + 1))
  fi
done

if [[ "$ERRORS" -gt 0 ]]; then
  echo "Validation FAILED with ${ERRORS} error(s)." >&2
  exit 1
fi

echo "Validation PASSED!"

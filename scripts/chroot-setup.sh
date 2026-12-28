#!/usr/bin/env bash
set -euo pipefail

USERNAME="${USERNAME:-macos}"
PASSWORD="${PASSWORD:-archmacos}"
HOSTNAME="${HOSTNAME:-archmacos}"
TIMEZONE="${TIMEZONE:-Asia/Jakarta}"
THEME_MODE="${THEME_MODE:-dark}"
LOOP_DEV="${LOOP_DEV:-}"
ROOT_PART="${ROOT_PART:-}"
ROOT_UUID="${ROOT_UUID:-}"

echo "--- [chroot 1/8] Timezone, locale, hostname & os-release ---"
if [[ -f "/usr/share/zoneinfo/${TIMEZONE}" ]]; then
  ln -sf "/usr/share/zoneinfo/${TIMEZONE}" /etc/localtime
else
  echo "Warning: timezone ${TIMEZONE} not found, defaulting to UTC."
  ln -sf /usr/share/zoneinfo/UTC /etc/localtime
fi
hwclock --systohc || true

sed -i 's/^#\(en_US\.UTF-8 UTF-8\)/\1/' /etc/locale.gen
sed -i 's/^#\(id_ID\.UTF-8 UTF-8\)/\1/' /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf

echo "$HOSTNAME" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${HOSTNAME}.localdomain ${HOSTNAME}
EOF

# Keep ID=arch for full Arch tooling compatibility while branding PRETTY_NAME
if [[ -f /etc/os-release ]]; then
  sed -i 's/^NAME=.*/NAME="ArchMacOS"/' /etc/os-release
  sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="ArchMacOS (Arch Linux)"/' /etc/os-release
fi

mkdir -p /etc/archmacos
printf '%s\n' "$THEME_MODE" > /etc/archmacos/theme-mode

echo "--- [chroot 2/8] Creating user '${USERNAME}' & sudoers ---"
if ! id -u "$USERNAME" >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G wheel,audio,video,optical,storage,power,network,lp,input "$USERNAME"
fi
printf '%s:%s\n' "$USERNAME" "$PASSWORD" | chpasswd
printf 'root:%s\n' "$PASSWORD" | chpasswd

cat > /etc/sudoers.d/10-wheel <<'EOF'
%wheel ALL=(ALL:ALL) ALL
EOF
chmod 0440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers.d/10-wheel

echo "--- [chroot 3/8] Installing WhiteSur macOS theme suite ---"
THEME_TMP="/tmp/whitesur-build"
rm -rf "$THEME_TMP"
mkdir -p "$THEME_TMP"

clone_repo() {
  local repo="$1"
  local dest="$2"
  echo "Cloning ${repo}..."
  git clone --depth=1 "$repo" "$dest"
}

clone_repo "https://github.com/vinceliuice/WhiteSur-kde.git" "${THEME_TMP}/WhiteSur-kde"
clone_repo "https://github.com/vinceliuice/WhiteSur-icon-theme.git" "${THEME_TMP}/WhiteSur-icon-theme"
clone_repo "https://github.com/vinceliuice/WhiteSur-cursors.git" "${THEME_TMP}/WhiteSur-cursors"
clone_repo "https://github.com/vinceliuice/WhiteSur-gtk-theme.git" "${THEME_TMP}/WhiteSur-gtk-theme"
clone_repo "https://github.com/vinceliuice/WhiteSur-wallpapers.git" "${THEME_TMP}/WhiteSur-wallpapers"

# 1. WhiteSur KDE (Plasma theme, color schemes, aurorae, kvantum, look-and-feel)
pushd "${THEME_TMP}/WhiteSur-kde" >/dev/null
chmod +x install.sh
./install.sh

# Install WhiteSur Plasma 6 SDDM themes directly (avoids plasmashell -v failing inside chroot)
SDDM_SRC="$(find sddm -mindepth 1 -maxdepth 1 -type d -iname 'WhiteSur-6*' | sort -r | head -n1 || true)"
if [[ -n "$SDDM_SRC" ]]; then
  mkdir -p /usr/share/sddm/themes
  for variant in -light -dark; do
    dest="/usr/share/sddm/themes/WhiteSur${variant}"
    rm -rf "$dest"
    cp -a "$SDDM_SRC" "$dest"
    [[ -f "sddm/images/background${variant}.jpeg" ]] && cp -f "sddm/images/background${variant}.jpeg" "${dest}/background.jpeg"
    [[ -f "sddm/images/preview${variant}.jpeg" ]] && cp -f "sddm/images/preview${variant}.jpeg" "${dest}/preview.jpeg"
    if [[ -f "${dest}/metadata.desktop" ]]; then
      sed -i "/^Name=/s/WhiteSur/WhiteSur${variant}/" "${dest}/metadata.desktop"
      sed -i "/^Theme-Id=/s/WhiteSur/WhiteSur${variant}/" "${dest}/metadata.desktop"
    fi
    if [[ -f "${dest}/Main.qml" ]]; then
      sed -i "s/WhiteSur/WhiteSur${variant}/g" "${dest}/Main.qml"
    fi
  done
  echo "Installed SDDM themes from ${SDDM_SRC}: WhiteSur-light, WhiteSur-dark"
else
  echo "Warning: No WhiteSur-6* SDDM theme directory found."
fi
popd >/dev/null

# 2. WhiteSur Icon Theme (includes Apple logo icon replacement for start-here-kde)
pushd "${THEME_TMP}/WhiteSur-icon-theme" >/dev/null
chmod +x install.sh
./install.sh -d /usr/share/icons -a -b
popd >/dev/null

# 3. WhiteSur Cursors
pushd "${THEME_TMP}/WhiteSur-cursors" >/dev/null
if [[ -f install.sh ]]; then
  chmod +x install.sh
  ./install.sh || true
fi
if [[ -d dist && ! -d /usr/share/icons/WhiteSur-cursors ]]; then
  mkdir -p /usr/share/icons/WhiteSur-cursors
  cp -a dist/. /usr/share/icons/WhiteSur-cursors/
fi
popd >/dev/null

# 4. WhiteSur GTK Theme (GTK3/GTK4 styling for Firefox & GTK apps)
pushd "${THEME_TMP}/WhiteSur-gtk-theme" >/dev/null
chmod +x install.sh
USER=root SUDO_USER=root HOME=/root TERM=xterm ./install.sh --silent-mode -d /usr/share/themes -c dark -o normal -t default
USER=root SUDO_USER=root HOME=/root TERM=xterm ./install.sh --silent-mode -d /usr/share/themes -c light -o normal -t default
rm -f /usr/bin/gnome-theme-switcher /usr/share/applications/org.gnome.GTK4ThemeSwitcher.desktop
popd >/dev/null

# 5. WhiteSur Wallpapers (prefer 2k -> 1080p -> full repo to avoid duplicate bloat)
mkdir -p /usr/share/wallpapers/ArchMacOS
WP_SRC="${THEME_TMP}/WhiteSur-wallpapers"
if [[ -d "${THEME_TMP}/WhiteSur-wallpapers/2k" ]]; then
  WP_SRC="${THEME_TMP}/WhiteSur-wallpapers/2k"
elif [[ -d "${THEME_TMP}/WhiteSur-wallpapers/1080p" ]]; then
  WP_SRC="${THEME_TMP}/WhiteSur-wallpapers/1080p"
fi
find "$WP_SRC" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) \
  ! -path '*/.git/*' -exec cp -n {} /usr/share/wallpapers/ArchMacOS/ \; || true

DARK_WP="$(find /usr/share/wallpapers/ArchMacOS -type f \( -iname '*dark*.jpg' -o -iname '*dark*.png' -o -iname '*night*.jpg' \) | sort | head -n1 || true)"
LIGHT_WP="$(find /usr/share/wallpapers/ArchMacOS -type f \( -iname '*light*.jpg' -o -iname '*light*.png' -o -iname '*day*.jpg' \) | sort | head -n1 || true)"
ANY_WP="$(find /usr/share/wallpapers/ArchMacOS -type f \( -iname '*.jpg' -o -iname '*.png' \) | sort | head -n1 || true)"

[[ -z "$DARK_WP" ]] && DARK_WP="$ANY_WP"
[[ -z "$LIGHT_WP" ]] && LIGHT_WP="$ANY_WP"

if [[ -n "$DARK_WP" ]]; then
  ln -sf "$DARK_WP" /usr/share/wallpapers/ArchMacOS/default-dark.jpg
fi
if [[ -n "$LIGHT_WP" ]]; then
  ln -sf "$LIGHT_WP" /usr/share/wallpapers/ArchMacOS/default-light.jpg
fi

# Refresh icon theme caches if gtk-update-icon-cache is available
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  for d in /usr/share/icons/WhiteSur*; do
    [[ -f "$d/index.theme" ]] && gtk-update-icon-cache -f -t "$d" || true
  done
fi

rm -rf "$THEME_TMP"

echo "--- [chroot 4/8] Dynamically patching installed WhiteSur theme names ---"
find_first_match() {
  local base="$1"
  local pattern_primary="$2"
  local pattern_fallback="$3"
  local found=""
  if [[ -d "$base" ]]; then
    found="$(find "$base" -mindepth 1 -maxdepth 1 -iname "$pattern_primary" | sort | head -n1 || true)"
    if [[ -z "$found" && -n "$pattern_fallback" ]]; then
      found="$(find "$base" -mindepth 1 -maxdepth 1 -iname "$pattern_fallback" | sort | head -n1 || true)"
    fi
  fi
  if [[ -n "$found" ]]; then
    basename "$found"
  fi
}

find_kvantum_theme() {
  local pattern_primary="$1"
  local pattern_fallback="$2"
  local found=""
  if [[ -d /usr/share/Kvantum ]]; then
    found="$(find /usr/share/Kvantum -maxdepth 2 -type f -iname "$pattern_primary" | sort | head -n1 || true)"
    if [[ -z "$found" && -n "$pattern_fallback" ]]; then
      found="$(find /usr/share/Kvantum -maxdepth 2 -type f -iname "$pattern_fallback" | sort | head -n1 || true)"
    fi
  fi
  if [[ -n "$found" ]]; then
    local name
    name="$(basename "$found")"
    echo "${name%.kvconfig}"
  fi
}

SDDM_THEME="$(find_first_match /usr/share/sddm/themes "WhiteSur-${THEME_MODE}" 'WhiteSur*')"
if [[ -z "$SDDM_THEME" ]]; then
  SDDM_THEME="$(find_first_match /usr/share/sddm/themes 'breeze' '')"
fi

if [[ "$THEME_MODE" == "dark" ]]; then
  PLASMA_THEME="$(find_first_match /usr/share/plasma/desktoptheme 'WhiteSur-dark' 'WhiteSur*dark*')"
  [[ -z "$PLASMA_THEME" ]] && PLASMA_THEME="$(find_first_match /usr/share/plasma/desktoptheme 'WhiteSur' 'breeze-dark')"
  COLORS_FILE="$(find_first_match /usr/share/color-schemes 'WhiteSurDark.colors' 'WhiteSur*Dark*.colors')"
  AURORAE_THEME="$(find_first_match /usr/share/aurorae/themes 'WhiteSur-dark' 'WhiteSur*dark*')"
  [[ -z "$AURORAE_THEME" ]] && AURORAE_THEME="$(find_first_match /usr/share/aurorae/themes 'WhiteSur' '')"
  KVANTUM_THEME="$(find_kvantum_theme 'WhiteSurDark.kvconfig' 'WhiteSur*Dark*.kvconfig')"
  GTK_THEME="$(find_first_match /usr/share/themes 'WhiteSur-Dark' 'WhiteSur*Dark*')"
  ICON_THEME="$(find_first_match /usr/share/icons 'WhiteSur-dark' 'WhiteSur')"
  GTK_PREFER_DARK=1
else
  PLASMA_THEME="$(find_first_match /usr/share/plasma/desktoptheme 'WhiteSur' 'WhiteSur*light*')"
  [[ -z "$PLASMA_THEME" ]] && PLASMA_THEME="$(find_first_match /usr/share/plasma/desktoptheme 'WhiteSur*' 'breeze-light')"
  COLORS_FILE="$(find_first_match /usr/share/color-schemes 'WhiteSur.colors' 'WhiteSur*Light*.colors')"
  AURORAE_THEME="$(find_first_match /usr/share/aurorae/themes 'WhiteSur' 'WhiteSur*light*')"
  KVANTUM_THEME="$(find_kvantum_theme 'WhiteSur.kvconfig' 'WhiteSur*Light*.kvconfig')"
  GTK_THEME="$(find_first_match /usr/share/themes 'WhiteSur-Light' 'WhiteSur*Light*')"
  ICON_THEME="$(find_first_match /usr/share/icons 'WhiteSur' 'WhiteSur-light')"
  GTK_PREFER_DARK=0
fi

CURSOR_THEME="$(find_first_match /usr/share/icons 'WhiteSur-cursors' 'breeze_cursors')"
COLOR_SCHEME="${COLORS_FILE%.colors}"

echo "Detected theme components (mode=${THEME_MODE}):"
echo "  SDDM        : ${SDDM_THEME:-none}"
echo "  Plasma      : ${PLASMA_THEME:-none}"
echo "  ColorScheme : ${COLOR_SCHEME:-none}"
echo "  Aurorae     : ${AURORAE_THEME:-none}"
echo "  Kvantum     : ${KVANTUM_THEME:-none}"
echo "  GTK         : ${GTK_THEME:-none}"
echo "  Icons       : ${ICON_THEME:-none}"
echo "  Cursors     : ${CURSOR_THEME:-none}"

# Patch SDDM theme & cursor
if [[ -n "$SDDM_THEME" ]]; then
  sed -i "s|^Current=.*|Current=${SDDM_THEME}|" /etc/sddm.conf.d/10-archmacos.conf
fi
if [[ -n "$CURSOR_THEME" ]]; then
  sed -i "s|^CursorTheme=.*|CursorTheme=${CURSOR_THEME}|" /etc/sddm.conf.d/10-archmacos.conf
fi

# Patch /etc/skel dotfiles with exact discovered names
if [[ -n "$PLASMA_THEME" ]]; then
  sed -i "s|^name=.*|name=${PLASMA_THEME}|" /etc/skel/.config/plasmarc
fi
if [[ -n "$COLOR_SCHEME" ]]; then
  sed -i "s|^ColorScheme=.*|ColorScheme=${COLOR_SCHEME}|" /etc/skel/.config/kdeglobals
  sed -i "s|^Name=.*|Name=${COLOR_SCHEME}|" /etc/skel/.config/kdeglobals
fi
if [[ -n "$ICON_THEME" ]]; then
  sed -i "s|^Theme=.*|Theme=${ICON_THEME}|" /etc/skel/.config/kdeglobals
fi
if [[ -n "$AURORAE_THEME" ]]; then
  sed -i "s|^theme=__aurorae__svg__.*|theme=__aurorae__svg__${AURORAE_THEME}|" /etc/skel/.config/kwinrc
fi
if [[ -n "$KVANTUM_THEME" ]]; then
  sed -i "s|^theme=.*|theme=${KVANTUM_THEME}|" /etc/skel/.config/Kvantum/kvantum.kvconfig
fi
if [[ -n "$CURSOR_THEME" ]]; then
  sed -i "s|^cursorTheme=.*|cursorTheme=${CURSOR_THEME}|" /etc/skel/.config/kcminputrc
fi

for gtkver in gtk-3.0 gtk-4.0; do
  cat > "/etc/skel/.config/${gtkver}/settings.ini" <<EOF
[Settings]
gtk-theme-name=${GTK_THEME:-WhiteSur-Dark}
gtk-icon-theme-name=${ICON_THEME:-WhiteSur-dark}
gtk-cursor-theme-name=${CURSOR_THEME:-WhiteSur-cursors}
gtk-cursor-theme-size=24
gtk-font-name=Inter 10
gtk-application-prefer-dark-theme=${GTK_PREFER_DARK}
gtk-decoration-layout=close,minimize,maximize:menu
gtk-modules=appmenu-gtk-module
EOF
done

echo "--- [chroot 5/8] Syncing /etc/skel to /home/${USERNAME} ---"
cp -aT /etc/skel "/home/${USERNAME}"
chown -R "${USERNAME}:${USERNAME}" "/home/${USERNAME}"

echo "--- [chroot 6/8] Configuring Plymouth & building universal initramfs ---"
plymouth-set-default-theme spinner || true

# Build only the default preset (already omits autodetect for universal USB boot)
if [[ -f /etc/mkinitcpio.d/linux.preset ]]; then
  sed -i "s|^PRESETS=.*|PRESETS=('default')|" /etc/mkinitcpio.d/linux.preset
fi

mkinitcpio -P

echo "--- [chroot 7/8] Installing hybrid GRUB (UEFI removable + Legacy BIOS) ---"
grub-install \
  --target=x86_64-efi \
  --efi-directory=/boot/efi \
  --bootloader-id=ArchMacOS \
  --removable \
  --no-nvram \
  --recheck

if [[ -n "$LOOP_DEV" && -b "$LOOP_DEV" ]]; then
  grub-install --target=i386-pc --recheck "$LOOP_DEV"
else
  echo "Warning: LOOP_DEV not set, skipping i386-pc BIOS GRUB install."
fi

if [[ -n "$ROOT_UUID" && -n "$ROOT_PART" && -b "$ROOT_PART" ]]; then
  mkdir -p /dev/disk/by-uuid
  ln -sf "$ROOT_PART" "/dev/disk/by-uuid/${ROOT_UUID}"
fi

export ROOT_UUID
chmod 755 /etc/grub.d/41_archmacos_safemode
grub-mkconfig -o /boot/grub/grub.cfg

echo "--- [chroot 8/8] Enabling system services ---"
systemctl enable \
  NetworkManager.service \
  bluetooth.service \
  sddm.service \
  power-profiles-daemon.service \
  systemd-timesyncd.service \
  archmacos-grow-root.service

echo "chroot-setup.sh completed successfully."

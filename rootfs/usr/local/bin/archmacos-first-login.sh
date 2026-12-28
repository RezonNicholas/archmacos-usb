#!/usr/bin/env bash
set -euo pipefail

FORCE=0
if [[ "${1:-}" == "--force" ]]; then
  FORCE=1
fi

MARKER="${XDG_CONFIG_HOME:-$HOME/.config}/.archmacos-initialized"
if [[ "$FORCE" -eq 0 && -f "$MARKER" ]]; then
  exit 0
fi

command -v xdg-user-dirs-update >/dev/null 2>&1 && xdg-user-dirs-update || true

if ! command -v qdbus6 >/dev/null 2>&1; then
  echo "archmacos-first-login: qdbus6 not found, skipping." >&2
  exit 0
fi

# Wait up to 45s for PlasmaShell DBus interface to become ready
READY=0
for _ in $(seq 1 45); do
  if qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "print('ready')" >/dev/null 2>&1; then
    READY=1
    break
  fi
  sleep 1
done

if [[ "$READY" -ne 1 ]]; then
  echo "archmacos-first-login: PlasmaShell did not become ready in time." >&2
  exit 1
fi

MODE="dark"
if [[ -f /etc/archmacos/theme-mode ]]; then
  RAW_MODE="$(tr -d '[:space:]' < /etc/archmacos/theme-mode)"
  if [[ "$RAW_MODE" == "light" || "$RAW_MODE" == "dark" ]]; then
    MODE="$RAW_MODE"
  fi
fi

WALLPAPER=""
if [[ -f "/usr/share/wallpapers/ArchMacOS/default-${MODE}.jpg" ]]; then
  WALLPAPER="/usr/share/wallpapers/ArchMacOS/default-${MODE}.jpg"
elif [[ -f "/usr/share/wallpapers/ArchMacOS/default-dark.jpg" ]]; then
  WALLPAPER="/usr/share/wallpapers/ArchMacOS/default-dark.jpg"
fi

# Dynamically assemble Dock launchers from installed desktop entries
CANDIDATES=(
  "org.kde.dolphin.desktop"
  "firefox.desktop"
  "org.kde.konsole.desktop"
  "org.kde.kate.desktop"
  "vlc.desktop"
  "org.kde.okular.desktop"
  "org.kde.gwenview.desktop"
  "org.kde.kcalc.desktop"
  "org.kde.discover.desktop"
  "systemsettings.desktop"
)

LAUNCHERS=""
for desk in "${CANDIDATES[@]}"; do
  if [[ -f "/usr/share/applications/${desk}" || -f "$HOME/.local/share/applications/${desk}" ]]; then
    if [[ -n "$LAUNCHERS" ]]; then
      LAUNCHERS="${LAUNCHERS},"
    fi
    LAUNCHERS="${LAUNCHERS}applications:${desk}"
  fi
done

JS_SCRIPT=$(cat <<EOF
var existing = panels();
for (var i = 0; i < existing.length; i++) {
    existing[i].remove();
}

// Top macOS Menu Bar
var topBar = new Panel();
topBar.location = "top";
topBar.height = 28;
topBar.floating = false;
topBar.lengthMode = "fill";
topBar.hiding = "none";

var kickoff = topBar.addWidget("org.kde.plasma.kickoff");
kickoff.currentConfigGroup = ["General"];
kickoff.writeConfig("icon", "start-here-kde");
kickoff.currentConfigGroup = ["Shortcuts"];
kickoff.writeConfig("global", "Alt+F1");
kickoff.reloadConfig();

topBar.addWidget("org.kde.plasma.appmenu");
topBar.addWidget("org.kde.plasma.panelspacer");
topBar.addWidget("org.kde.plasma.systemtray");

var clock = topBar.addWidget("org.kde.plasma.digitalclock");
clock.currentConfigGroup = ["Appearance"];
clock.writeConfig("showDate", "true");
clock.writeConfig("dateFormat", "custom");
clock.writeConfig("customDateFormat", "ddd d MMM");
clock.writeConfig("use24hFormat", "2");
clock.writeConfig("showSeconds", "false");
clock.reloadConfig();

// Floating Bottom macOS Dock
var dock = new Panel();
dock.location = "bottom";
dock.height = 58;
dock.floating = true;
dock.lengthMode = "fit";
dock.alignment = "center";
dock.hiding = "dodgewindows";

var tasks = dock.addWidget("org.kde.plasma.icontasks");
tasks.currentConfigGroup = ["General"];
tasks.writeConfig("launchers", "${LAUNCHERS}");
tasks.writeConfig("groupingStrategy", "1");
tasks.writeConfig("showOnlyCurrentDesktop", "false");
tasks.reloadConfig();

dock.addWidget("org.kde.plasma.trash");

// Set desktop wallpaper
var wpPath = "${WALLPAPER}";
if (wpPath.length > 0) {
    var allDesktops = desktops();
    for (var d = 0; d < allDesktops.length; d++) {
        var desk = allDesktops[d];
        desk.wallpaperPlugin = "org.kde.image";
        desk.currentConfigGroup = ["Wallpaper", "org.kde.image", "General"];
        desk.writeConfig("Image", "file://" + wpPath);
        desk.reloadConfig();
    }
}
EOF
)

qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$JS_SCRIPT"

# Re-apply essential macOS KWin & KRunner tweaks
if command -v kwriteconfig6 >/dev/null 2>&1; then
  kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnLeft "XIA"
  kwriteconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnRight ""
  kwriteconfig6 --file kwinrc --group Plugins --key blurEnabled true
  kwriteconfig6 --file kwinrc --group Plugins --key magiclampEnabled true
  kwriteconfig6 --file krunnerrc --group General --key FreeFloating true
fi

qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true

mkdir -p "$(dirname "$MARKER")"
date -Iseconds > "$MARKER"
echo "archmacos-first-login: macOS Plasma 6 layout applied (mode: $MODE)."

#!/bin/bash
# One-shot Debian 13 (trixie) bootstrap for these dotfiles.
# Run as your normal sudo-capable user, not as root.
set -eo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$SCRIPT_DIR"

if [[ "${EUID}" -eq 0 ]]; then
  echo "Run bootstrap.sh as your normal user, not as root; it invokes sudo when needed." >&2
  exit 1
fi
. /etc/os-release
if [[ "${ID:-}" != "debian" || ( "${VERSION_CODENAME:-}" != "trixie" && "${VERSION_ID:-}" != "13" ) ]]; then
  echo "This script targets Debian 13 (trixie)." >&2
  exit 1
fi
command -v sudo >/dev/null || { echo "sudo is required." >&2; exit 1; }

# Enable the Debian archive components and i386 (for Steam)
for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.sources; do
  [[ -f "$f" ]] || continue
  grep -qiE 'debian\.org|mirror\+file:///etc/apt/mirrors|debian-archive-keyring' "$f" || continue
  if [[ "$f" == *.sources ]]; then
    sudo sed -i -E '/^Components:/ { s/[[:space:]]*#.*$//; s/[[:space:]]+$//; s/$/ contrib non-free non-free-firmware/ }' "$f"
  else
    sudo sed -i -E '/^[[:space:]]*deb[[:space:]]/ { /debian\.org|mirror\+file:/ { s/[[:space:]]*#.*$//; s/[[:space:]]+$//; s/$/ contrib non-free non-free-firmware/ } }' "$f"
  fi
done
dpkg --print-foreign-architectures | grep -qx i386 || sudo dpkg --add-architecture i386

sudo apt-get update
# fontconfig must exist before linux-image configures: the plymouth
# initramfs hook copies /etc/fonts/fonts.conf and 60-latin.conf.
sudo apt-get -y install curl unzip stow extrepo extrepo-offline-data fontconfig

# User directories and font
mkdir -p \
  "$HOME/desktop" "$HOME/documents" "$HOME/downloads" "$HOME/music" \
  "$HOME/pictures/wallpapers" "$HOME/pictures/screenshots/mpv" \
  "$HOME/public" "$HOME/templates" "$HOME/videos/recordings" "$HOME/src" \
  "$HOME/.local/bin" "$HOME/.local/src" "$HOME/.local/share/applications" \
  "$HOME/.local/share/icons" "$HOME/.local/share/fonts/Mononoki" \
  "$HOME/.themes" "$HOME/.config/xfce4"
curl -fsSL https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Mononoki.zip -o /tmp/Mononoki.zip
unzip -oq /tmp/Mononoki.zip -d "$HOME/.local/share/fonts/Mononoki/"
fc-cache -f "$HOME/.local/share/fonts" >/dev/null || true

sudo apt-get -y full-upgrade

# Stow the dotfiles exactly like the original
rm -f "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"
stow --target="$HOME" .
source "$HOME/.bashrc" || true

# Pinned third-party apt repositories
sudo extrepo enable librewolf
curl -fsSL https://repository.mullvad.net/deb/mullvad-keyring.asc | sudo tee /usr/share/keyrings/mullvad-keyring.asc >/dev/null
sudo tee /etc/apt/sources.list.d/mullvad.sources >/dev/null <<'EOF'
Types: deb
URIs: https://repository.mullvad.net/deb/stable
Suites: stable
Components: main
Architectures: amd64
Signed-By: /usr/share/keyrings/mullvad-keyring.asc
EOF
# The package-specific pin overrides the wildcard block for that package,
# keeping all other packages from these vendor repositories uninstallable.
sudo tee /etc/apt/preferences.d/librewolf.pref >/dev/null <<'EOF'
Explanation: Block everything from LibreWolf except the LibreWolf browser package
Package: *
Pin: origin repo.librewolf.net
Pin-Priority: -10

Package: librewolf
Pin: origin repo.librewolf.net
Pin-Priority: 500
EOF
sudo tee /etc/apt/preferences.d/mullvad.pref >/dev/null <<'EOF'
Explanation: Block everything from Mullvad except the Mullvad Browser package
Package: *
Pin: origin repository.mullvad.net
Pin-Priority: -10

Package: mullvad-browser
Pin: origin repository.mullvad.net
Pin-Priority: 500
EOF

sudo apt-get update
# NetworkManager starts while the package set installs and would otherwise
# take over /etc/resolv.conf before it manages any connection, leaving DNS
# empty. Tell it not to manage resolv.conf for now; the final NM config is
# written later and applies at the reboot.
sudo mkdir -p /etc/NetworkManager/conf.d
sudo tee /etc/NetworkManager/conf.d/00-rc-manager-unmanaged.conf >/dev/null <<'EOF'
[main]
rc-manager=unmanaged
EOF
mapfile -t packages < <(sed -E 's/#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//' pkgs.txt | grep -v '^$')
sudo apt-get -y install "${packages[@]}"
sudo apt-get -y install librewolf mullvad-browser
sudo rm -f /etc/NetworkManager/conf.d/00-rc-manager-unmanaged.conf
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

# System configuration
sudo mkdir -p /etc/systemd/logind.conf.d
sudo tee /etc/systemd/logind.conf.d/99-laptop-server.conf >/dev/null <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
EOF
sudo tee /etc/udev/rules.d/99-unicomp-mini-m.rules >/dev/null <<'EOF'
# Unicomp Mini M
KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{serial}=="*vial:f64c2b3c*", ATTRS{idVendor}=="16c0", ATTRS{idProduct}=="27db", MODE="0660", GROUP="plugdev", TAG+="uaccess", TAG+="udev-acl"
EOF
sudo mkdir -p /etc/tlp.d
sudo tee /etc/tlp.d/99-battery-thresholds.conf >/dev/null <<'EOF'
START_CHARGE_THRESH_BAT0=40
STOP_CHARGE_THRESH_BAT0=60
EOF
sudo tee /etc/NetworkManager/conf.d/99-dotfiles.conf >/dev/null <<'EOF'
[main]
plugins=ifupdown,keyfile

[ifupdown]
managed=true
EOF
# NetworkManager.conf is parsed after conf.d and ships managed=false.
[[ -f /etc/NetworkManager/NetworkManager.conf ]] &&
  sudo sed -i -E 's/^([[:space:]]*managed[[:space:]]*=[[:space:]]*)false/\1true/' /etc/NetworkManager/NetworkManager.conf
sudo udevadm control --reload-rules || true
sudo udevadm trigger --subsystem-match=hidraw || true

# Services, display manager and boot splash
sudo systemctl disable networking.service 2>/dev/null || true
sudo systemctl enable NetworkManager.service tlp.service docker.service libvirtd.service sddm.service
sudo systemctl set-default graphical.target
sudo usermod -aG plugdev,docker,libvirt "$(id -un)"

if [[ -f /etc/default/grub ]]; then
  grub_tmp="$(mktemp)"
  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == GRUB_CMDLINE_LINUX_DEFAULT=* && "$line" =~ ^GRUB_CMDLINE_LINUX_DEFAULT=\"(.*)\"$ ]]; then
      grub_value="${BASH_REMATCH[1]}"
      [[ " $grub_value " == *" quiet "* ]] || grub_value="${grub_value:+$grub_value }quiet"
      [[ " $grub_value " == *" splash "* ]] || grub_value="${grub_value:+$grub_value }splash"
      line="GRUB_CMDLINE_LINUX_DEFAULT=\"$grub_value\""
    fi
    printf '%s\n' "$line"
  done </etc/default/grub >"$grub_tmp"
  if ! cmp -s /etc/default/grub "$grub_tmp"; then
    sudo install -m 0644 "$grub_tmp" /etc/default/grub
  fi
  rm -f "$grub_tmp"
  sudo update-grub
fi
sudo plymouth-set-default-theme spinfinity
sudo update-initramfs -u -k all

xdg-user-dirs-update

# Waybar/swaync/kanshi are systemd user units on Debian
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$XDG_RUNTIME_DIR/bus" ]]; then
  export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
fi
systemctl --user enable waybar.service swaync.service kanshi.service

# Generated images (Debian 13 ImageMagick has no JXL output)
magick -size 1920x1080 xc:ForestGreen "$HOME/pictures/wallpapers/ForestGreen.png"
magick -size 1920x1080 xc:gray "$HOME/pictures/lock_image.png"

bash "$SCRIPT_DIR/toolchains.sh"

echo "Rebooting in 10 seconds (press Ctrl-C to cancel)..."
sleep 10
sudo systemctl reboot

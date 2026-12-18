#!/usr/bin/env bash
# One-shot Debian 13 (trixie) bootstrap for these dotfiles.
# Run as a normal sudo-capable user, not as root.
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
cd "$SCRIPT_DIR"

CURRENT_STEP="preflight"
SUDO_KEEPALIVE_PID=""
USER_NAME="$(id -un)"

# Report the failing line and step, then stop; the EXIT trap cleans up sudo keepalive.
trap 'rc=$?; printf "\nERROR: bootstrap failed at line %s (step: %s), exit code %s\n" "$LINENO" "$CURRENT_STEP" "$rc" >&2; exit "$rc"' ERR
cleanup() {
  if [[ -n "${SUDO_KEEPALIVE_PID:-}" ]]; then
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

log() {
  printf '\n==> %s\n' "$*"
}

warn() {
  printf 'WARNING: %s\n' "$*" >&2
}

step() {
  CURRENT_STEP="$1"
  log "$1"
}

apt_get() {
  sudo env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a \
    apt-get \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    -o Acquire::Retries=3 \
    -o DPkg::Lock::Timeout=120 \
    "$@"
}

install_root_file() {
  local target="$1"
  local mode="${2:-0644}"
  local tmp
  tmp="$(mktemp)"
  cat >"$tmp"
  sudo install -D -m "$mode" "$tmp" "$target"
  rm -f "$tmp"
}

preflight() {
  step "Preflight checks"

  if [[ "${EUID}" -eq 0 ]]; then
    echo "Run bootstrap.sh as your normal user, not as root; it invokes sudo when needed." >&2
    exit 1
  fi

  if [[ ! -r /etc/os-release ]]; then
    echo "Cannot read /etc/os-release; this script only supports Debian 13 (trixie)." >&2
    exit 1
  fi
  # shellcheck disable=SC1091
  . /etc/os-release
  if [[ "${ID:-}" != "debian" ]]; then
    echo "This script only supports Debian 13 (trixie); found ID=${ID:-unknown}." >&2
    exit 1
  fi
  if [[ "${VERSION_CODENAME:-}" != "trixie" && "${VERSION_ID:-}" != "13" ]]; then
    echo "This script targets Debian 13 (trixie); found ${VERSION_CODENAME:-${VERSION_ID:-unknown}}." >&2
    exit 1
  fi
  if [[ "$(dpkg --print-architecture)" != "amd64" ]]; then
    echo "This script targets Debian 13 amd64." >&2
    exit 1
  fi
  if [[ ! -w "$HOME" || ! -d "$HOME" ]]; then
    echo "HOME ($HOME) is not a writable directory." >&2
    exit 1
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    echo "sudo is required. Install it and add your user to the sudo group first." >&2
    exit 1
  fi
  if ! command -v git >/dev/null 2>&1; then
    echo "git is required to have cloned this repository." >&2
    exit 1
  fi

  local required
  for required in pkgs.txt toolchains.sh .stow-local-ignore .bashrc .bash_profile .profile \
    .config/sway/config .config/waybar/config \
    .config/systemd/user/kanshi.service .config/systemd/user/sway-session.target; do
    if [[ ! -e "$SCRIPT_DIR/$required" ]]; then
      echo "Missing required repository file: $required" >&2
      exit 1
    fi
  done

  if ! getent hosts deb.debian.org >/dev/null 2>&1; then
    echo "Cannot resolve deb.debian.org; check network connectivity before running bootstrap.sh." >&2
    exit 1
  fi

  # Passwordless sudo does not need an interactive timestamp refresh.
  if ! sudo -n true 2>/dev/null && ! sudo -v; then
    echo "sudo authentication failed; bootstrap.sh needs sudo access." >&2
    exit 1
  fi

  # Keep sudo credentials fresh during long package downloads/installs.
  (
    while true; do
      sleep 60
      sudo -n true 2>/dev/null || exit 0
      kill -0 "$$" 2>/dev/null || exit 0
    done
  ) >/dev/null 2>&1 &
  SUDO_KEEPALIVE_PID=$!
}

ensure_debian_apt_components() {
  local components="main contrib non-free non-free-firmware"
  local tmp
  tmp="$(mktemp)"

  # Legacy /etc/apt/sources.list lines.
  if [[ -f /etc/apt/sources.list ]]; then
    : >"$tmp"
    local line prefix opts uri suite rest comment word rebuilt
    local -a words=()
    while IFS= read -r line || [[ -n "$line" ]]; do
      if [[ "$line" =~ ^([[:space:]]*deb(-src)?[[:space:]]+)(\[[^]]*\][[:space:]]+)?([^[:space:]]+)[[:space:]]+([^[:space:]]+)(.*)$ ]]; then
        prefix="${BASH_REMATCH[1]}"
        opts="${BASH_REMATCH[3]}"
        uri="${BASH_REMATCH[4]}"
        suite="${BASH_REMATCH[5]}"
        rest="${BASH_REMATCH[6]}"
        if [[ "$uri" == *debian.org* || "$uri" == mirror+file:///etc/apt/mirrors/* ]] &&
          [[ "$suite" == trixie* || "$suite" == stable* ]]; then
          comment=""
          if [[ "$rest" == *"#"* ]]; then
            comment=" #${rest#*#}"
            rest="${rest%%#*}"
          fi
          # shellcheck disable=SC2206
          words=($rest)
          rebuilt="$prefix$opts$uri $suite"
          for word in "${words[@]}"; do
            rebuilt+=" $word"
          done
          for word in $components; do
            if [[ " ${words[*]:-} " != *" $word "* ]]; then
              rebuilt+=" $word"
            fi
          done
          line="${rebuilt}${comment}"
        fi
      fi
      printf '%s\n' "$line" >>"$tmp"
    done </etc/apt/sources.list
    if ! cmp -s /etc/apt/sources.list "$tmp"; then
      sudo install -m 0644 "$tmp" /etc/apt/sources.list
      echo "Enabled Debian components in /etc/apt/sources.list"
    fi
  fi

  # Deb822 /etc/apt/sources.list.d/*.sources files for Debian archives.
  local file
  shopt -s nullglob
  for file in /etc/apt/sources.list.d/*.sources; do
    # Newer Debian installs may reference mirrors via mirror+file:///etc/apt/mirrors.
    grep -qiE '(^URIs:.*(debian\.org|mirror\+file:///etc/apt/mirrors)|^Signed-By:.*debian-archive-keyring)' "$file" || continue
    : >"$tmp"
    local line comment word rebuilt
    local -a words=()
    while IFS= read -r line || [[ -n "$line" ]]; do
      if [[ "${line,,}" == components:* ]]; then
        local field="${line%%:*}"
        local rest="${line#*:}"
        comment=""
        if [[ "$rest" == *"#"* ]]; then
          comment=" #${rest#*#}"
          rest="${rest%%#*}"
        fi
        # shellcheck disable=SC2206
        words=($rest)
        rebuilt="$field:"
        for word in "${words[@]}"; do
          rebuilt+=" $word"
        done
        for word in $components; do
          if [[ " ${words[*]:-} " != *" $word "* ]]; then
            rebuilt+=" $word"
          fi
        done
        line="${rebuilt}${comment}"
      fi
      printf '%s\n' "$line" >>"$tmp"
    done <"$file"
    if ! cmp -s "$file" "$tmp"; then
      sudo install -m 0644 "$tmp" "$file"
      echo "Enabled Debian components in $file"
    fi
  done
  shopt -u nullglob
  rm -f "$tmp"
}

configure_third_party_repos() {
  step "Configure pinned third-party apt repositories"
  sudo extrepo enable librewolf

  local key_tmp
  key_tmp="$(mktemp)"
  curl -fsSL https://repository.mullvad.net/deb/mullvad-keyring.asc -o "$key_tmp"
  if ! grep -q 'BEGIN PGP PUBLIC KEY BLOCK' "$key_tmp"; then
    echo "Downloaded Mullvad key does not look like a PGP public key." >&2
    rm -f "$key_tmp"
    exit 1
  fi
  sudo install -D -m 0644 "$key_tmp" /usr/share/keyrings/mullvad-keyring.asc
  rm -f "$key_tmp"

  install_root_file /etc/apt/sources.list.d/mullvad.sources 0644 <<'EOF'
Types: deb
URIs: https://repository.mullvad.net/deb/stable
Suites: stable
Components: main
Architectures: amd64
Signed-By: /usr/share/keyrings/mullvad-keyring.asc
EOF

  # The package-specific pin overrides the wildcard block for that package,
  # keeping all other packages from these vendor repositories uninstallable.
  install_root_file /etc/apt/preferences.d/librewolf.pref 0644 <<'EOF'
Explanation: Block everything from LibreWolf except the LibreWolf browser package
Package: *
Pin: origin repo.librewolf.net
Pin-Priority: -10

Package: librewolf
Pin: origin repo.librewolf.net
Pin-Priority: 500
EOF

  install_root_file /etc/apt/preferences.d/mullvad.pref 0644 <<'EOF'
Explanation: Block everything from Mullvad except the Mullvad Browser package
Package: *
Pin: origin repository.mullvad.net
Pin-Priority: -10

Package: mullvad-browser
Pin: origin repository.mullvad.net
Pin-Priority: 500
EOF
}

configure_user_groups() {
  sudo usermod -aG plugdev,docker,libvirt "$USER_NAME"
}

configure_system_files() {
  step "Write system configuration files"
  configure_user_groups

  install_root_file /etc/systemd/logind.conf.d/99-laptop-server.conf 0644 <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
EOF

  install_root_file /etc/udev/rules.d/99-unicomp-mini-m.rules 0644 <<'EOF'
# Unicomp Mini M
KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{serial}=="*vial:f64c2b3c*", ATTRS{idVendor}=="16c0", ATTRS{idProduct}=="27db", MODE="0660", GROUP="plugdev", TAG+="uaccess", TAG+="udev-acl"
EOF

  install_root_file /etc/tlp.d/99-battery-thresholds.conf 0644 <<'EOF'
START_CHARGE_THRESH_BAT0=40
STOP_CHARGE_THRESH_BAT0=60
EOF

  install_root_file /etc/NetworkManager/conf.d/99-dotfiles.conf 0644 <<'EOF'
[main]
plugins=ifupdown,keyfile

[ifupdown]
managed=true
EOF

  # NetworkManager.conf is parsed after conf.d and ships managed=false, so
  # update it directly as well; otherwise ifupdown interfaces stay unmanaged.
  local nm_conf=/etc/NetworkManager/NetworkManager.conf
  if [[ -f "$nm_conf" ]] && sudo grep -qE '^[[:space:]]*managed[[:space:]]*=[[:space:]]*false' "$nm_conf"; then
    sudo sed -i -E 's/^([[:space:]]*managed[[:space:]]*=[[:space:]]*)false/\1true/' "$nm_conf"
    echo "Enabled NetworkManager management of ifupdown interfaces in $nm_conf"
  fi
  if [[ -f "$nm_conf" ]] && sudo grep -qE '^[[:space:]]*managed[[:space:]]*=[[:space:]]*false' "$nm_conf"; then
    echo "Failed to update $nm_conf for NetworkManager ifupdown management." >&2
    exit 1
  fi

  sudo udevadm control --reload-rules || true
  sudo udevadm trigger --subsystem-match=hidraw || true
}

configure_services_and_boot() {
  step "Configure services, display manager and boot splash"

  # NetworkManager takes over the interfaces configured in /etc/network/interfaces.
  # If the old ifupdown Wi-Fi configuration is not picked up after reboot,
  # reconnect with nmtui/nmcli or the NetworkManager applet.
  sudo systemctl disable networking.service 2>/dev/null || true
  sudo systemctl enable NetworkManager.service
  sudo systemctl enable tlp.service
  sudo systemctl enable docker.service
  sudo systemctl enable libvirtd.service
  sudo systemctl enable sddm.service
  sudo systemctl set-default graphical.target

  if [[ -f /etc/default/grub ]]; then
    local grub_tmp line grub_value option saw_grub_value=0
    grub_tmp="$(mktemp)"
    while IFS= read -r line || [[ -n "$line" ]]; do
      if (( ! saw_grub_value )) && [[ "$line" == GRUB_CMDLINE_LINUX_DEFAULT=* ]]; then
        if [[ "$line" =~ ^GRUB_CMDLINE_LINUX_DEFAULT=\"(.*)\"$ ]]; then
          grub_value="${BASH_REMATCH[1]}"
          for option in quiet splash; do
            if [[ " $grub_value " != *" $option "* ]]; then
              grub_value="${grub_value:+$grub_value }$option"
            fi
          done
          line="GRUB_CMDLINE_LINUX_DEFAULT=\"$grub_value\""
        else
          warn "Unexpected GRUB_CMDLINE_LINUX_DEFAULT format; leaving it unchanged."
        fi
        saw_grub_value=1
      fi
      printf '%s\n' "$line" >>"$grub_tmp"
    done </etc/default/grub
    if (( ! saw_grub_value )); then
      printf '%s\n' 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"' >>"$grub_tmp"
    fi
    if ! cmp -s /etc/default/grub "$grub_tmp"; then
      sudo install -m 0644 "$grub_tmp" /etc/default/grub
      echo "Preserved existing GRUB kernel arguments and ensured quiet splash"
    fi
    rm -f "$grub_tmp"

    if [[ -x /usr/sbin/update-grub ]]; then
      sudo /usr/sbin/update-grub
    else
      warn "update-grub not found; skipped GRUB configuration update."
    fi
  else
    warn "/etc/default/grub not found; skipped GRUB quiet/splash configuration."
  fi

  if [[ -x /usr/sbin/plymouth-set-default-theme ]]; then
    sudo /usr/sbin/plymouth-set-default-theme spinfinity
  else
    warn "plymouth-set-default-theme not found; skipped Plymouth theme selection."
  fi
  if [[ -x /usr/sbin/update-initramfs ]]; then
    sudo /usr/sbin/update-initramfs -u -k all
  else
    warn "update-initramfs not found; skipped initramfs rebuild."
  fi
}

setup_user_environment() {
  step "Create user directories, fonts and generated images"
  mkdir -p \
    "$HOME/desktop" \
    "$HOME/documents" \
    "$HOME/downloads" \
    "$HOME/music" \
    "$HOME/pictures/wallpapers" \
    "$HOME/pictures/screenshots/mpv" \
    "$HOME/public" \
    "$HOME/templates" \
    "$HOME/videos/recordings" \
    "$HOME/src" \
    "$HOME/.local/bin" \
    "$HOME/.local/src" \
    "$HOME/.local/share/applications" \
    "$HOME/.local/share/icons" \
    "$HOME/.local/share/fonts/Mononoki" \
    "$HOME/.themes" \
    "$HOME/.config/xfce4"

  local font_tmp
  font_tmp="$(mktemp --suffix=.zip)"
  curl -fsSL https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Mononoki.zip -o "$font_tmp"
  unzip -oq "$font_tmp" -d "$HOME/.local/share/fonts/Mononoki/"
  rm -f "$font_tmp"

  if command -v fc-cache >/dev/null 2>&1; then
    fc-cache -f "$HOME/.local/share/fonts" >/dev/null || true
  fi

  magick -size 1920x1080 xc:ForestGreen "$HOME/pictures/wallpapers/ForestGreen.png"
  magick -size 1920x1080 xc:gray "$HOME/pictures/lock_image.png"
}

stow_dotfiles() {
  step "Stow dotfiles into $HOME"
  rm -f "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"
  stow --target="$HOME" .
}

update_xdg_user_dirs() {
  step "Update XDG user directories"
  if command -v xdg-user-dirs-update >/dev/null 2>&1; then
    xdg-user-dirs-update
  else
    warn "xdg-user-dirs-update not found; skipped XDG user directory update."
  fi
}

enable_user_units() {
  step "Enable user services (waybar, swaync, kanshi)"
  export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -S "$XDG_RUNTIME_DIR/bus" ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
  fi

  if systemctl --user daemon-reload 2>/dev/null &&
    systemctl --user enable waybar.service swaync.service kanshi.service; then
    :
  else
    warn "Could not enable user units via systemctl; creating wants symlinks manually."
    mkdir -p \
      "$HOME/.config/systemd/user/graphical-session.target.wants" \
      "$HOME/.config/systemd/user/sway-session.target.wants"
    ln -sfn /usr/lib/systemd/user/waybar.service "$HOME/.config/systemd/user/graphical-session.target.wants/waybar.service"
    ln -sfn /usr/lib/systemd/user/swaync.service "$HOME/.config/systemd/user/graphical-session.target.wants/swaync.service"
    ln -sfn "$HOME/.config/systemd/user/kanshi.service" "$HOME/.config/systemd/user/sway-session.target.wants/kanshi.service"
  fi
}

run_toolchains() {
  step "Install user toolchains (rustup and nvm)"
  bash "$SCRIPT_DIR/toolchains.sh"
}

finish() {
  step "Bootstrap complete"
  echo "Run 'bash $SCRIPT_DIR/flatpaks.sh' after reboot/login if you want the Flatpak apps."
  echo "Rebooting in 10 seconds (press Ctrl-C to cancel)..."
  sleep 10
  sudo systemctl reboot
}

main() {
  preflight

  step "Enable Debian apt components and i386 architecture"
  ensure_debian_apt_components
  if ! dpkg --print-foreign-architectures | grep -x i386 >/dev/null; then
    sudo dpkg --add-architecture i386
  fi

  step "Update apt and install bootstrap prerequisites"
  apt_get update
  apt_get -y install curl unzip stow extrepo extrepo-offline-data

  step "Upgrade installed Debian packages"
  apt_get -y full-upgrade

  configure_third_party_repos

  step "Refresh apt lists and install packages from pkgs.txt"
  apt_get update

  local pkg candidate
  for pkg in librewolf mullvad-browser; do
    candidate="$(apt-cache policy "$pkg" | awk '/^[[:space:]]*Candidate:/ { print $2 }')"
    if [[ -z "$candidate" || "$candidate" == "(none)" ]]; then
      echo "Third-party package $pkg has no apt candidate; check pinned repositories." >&2
      exit 1
    fi
  done
  apt-cache policy librewolf mullvad-browser

  local -a packages=()
  mapfile -t packages < <(sed -E 's/#.*$//; s/^[[:space:]]+//; s/[[:space:]]+$//' "$SCRIPT_DIR/pkgs.txt" | grep -v '^$')
  if (( ${#packages[@]} == 0 )); then
    echo "No packages found in pkgs.txt." >&2
    exit 1
  fi
  apt_get -y install "${packages[@]}"
  apt_get -y install librewolf mullvad-browser

  step "Add system-wide Flathub remote"
  sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo

  configure_system_files
  configure_services_and_boot
  setup_user_environment
  stow_dotfiles
  update_xdg_user_dirs
  enable_user_units
  run_toolchains
  finish
}

main "$@"

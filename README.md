# How to use this repo
- FIRSTLY: FEEL FREE TO REPORT ANY ISSUES, I'LL GET AROUND TO IT IF I CAN REPLICATE IT.
    - ISSUES are not limited to bugs and can include bad/inefficient choices regarding how the bootstrap operates
    - or the more important part I'm currently stuck with, the aftermath of bootstrap is still very involved (as can be gauged by the amount of steps in this README)
- This sets up a full [Sway](https://swaywm.org/) desktop experience configured to my personal usage, pls try it out.
- Target platform is **Debian 13 (trixie) amd64** with a minimal installation (no desktop environment task).
- Read [Don't Break Debian](https://wiki.debian.org/DontBreakDebian) before changing package sources or adding manual installs. The bootstrap only uses Debian 13 repositories plus pinned, signed repositories for LibreWolf (via `extrepo`) and Mullvad Browser, and the system-wide Flathub remote for optional GUI apps. Vendor repositories are pinned with a wildcard priority of `-10` plus an explicit priority `500` for `librewolf` and `mullvad-browser`.

## Debian 13 installation prerequisites
- Get the Debian 13 (trixie) amd64 **netinst** ISO. The firmware-enabled installer image is easiest if you need Wi-Fi.
- Choose a minimal/expert installation:
    - Do **not** select a desktop environment or desktop task (console login only is expected); standard system utilities are fine.
    - Give `/` at least ~15 GiB free (the package set installs ~9 GiB and apt temporarily caches ~2.4 GiB of downloads; 20 GiB+ recommended). A 12 GiB test root ran out of space during package installation.
    - Use the `en_GB.UTF-8` locale during installation. Bootstrap assumes it is already configured and does not change it.
    - Keep `non-free-firmware` available (needed for Wi-Fi firmware such as `firmware-iwlwifi`; `contrib`, `non-free`, and `non-free-firmware` are enabled by bootstrap).
    - Have working networking during and after installation: Ethernet, USB tethering, or Wi-Fi with firmware available.
    - Optional LUKS/partitioning layout (adapt to your disk):

        | Mount point | Label | Type / Debian `Use as` | Suggested size |
        |-------------|-------|-------------------------|----------------|
        | `/boot` | boot | ext4 | 2 GiB |
        | `/boot/efi` | esp (optional) | EFI System Partition | 1 GiB |
        | — | vg_HOSTNAME | LUKS encrypted volume group | Rest of device |
        | `[SWAP]` | swap | swap logical volume | RAM size + a bit more (1.5x RAM for hibernation) |
        | `/` | root | ext4 logical volume | Remaining space after swap |

        - Debian's partitioner labels this setting **Use as**, not a separate partition type. For the ESP, create a ~1 GiB partition on a GPT disk and select **Use as: EFI System Partition** (mounted at `/boot/efi`); the **Label** field is optional and can be left blank or set to `esp`.
        - The **EFI System Partition** option only appears when the installer was booted in UEFI mode. If it is missing, check your firmware boot mode (disable CSM/legacy boot and boot the installer in UEFI mode) and ensure the disk uses a GPT partition table. Debian's guided partitioning also creates an ESP automatically in UEFI mode.

    - Create a normal non-root user and make sure it can use `sudo`. The script must be run as that user, not root.
- Before running `bootstrap.sh`, you need `sudo`, `git`, `ca-certificates`, a working network, and a console login as your normal user. If `sudo` is not configured yet, as root run:

    ```bash
    apt update
    apt install -y sudo git ca-certificates
    usermod -aG sudo <username>
    ```

    Log back in as `<username>` and clone the repo:

    ```bash
    git clone https://github.com/ishaanvatus/dotfiles ~/.dotfiles
    cd ~/.dotfiles
    bash bootstrap.sh
    ```

- `bootstrap.sh` will:
    - enable Debian `contrib`, `non-free`, and `non-free-firmware` plus i386 multiarch (for Steam);
    - install `curl`, `unzip`, `stow`, `extrepo`, and `extrepo-offline-data`, then upgrade the base system;
    - enable the LibreWolf (`extrepo`) and Mullvad Browser (official signed repository) apt sources with apt pinning so they cannot replace Debian packages;
    - install `pkgs.txt`, LibreWolf, and Mullvad Browser; add the system-wide Flathub remote;
    - configure logind lid behavior, the Unicomp Mini M udev rule, TLP battery thresholds, NetworkManager takeover of `/etc/network/interfaces`, Docker, libvirt, SDDM, GRUB `quiet splash` (preserving existing kernel arguments), and Plymouth `spinfinity`;
    - create user directories, download the Mononoki Nerd Font, and generate PNG wallpaper/lock images;
    - remove conflicting default login shell files (`~/.bashrc`, `~/.bash_profile`, `~/.profile`) and run GNU Stow (`stow --target="$HOME" .`), matching the original workflow;
    - enable `waybar.service`, `swaync.service`, and `kanshi.service` as systemd user services;
    - build Neovim `v0.12.7` from source (plus rustup and nvm) via `toolchains.sh`;
    - reboot.
- After the reboot, select the **Sway** session at the SDDM login screen.
- NetworkManager replaces ifupdown (`networking.service` is disabled). If a Wi-Fi connection that was configured only in `/etc/network/interfaces` is not automatically picked up after reboot, reconnect using `nmtui`, `nmcli`, or the NetworkManager applet.
- The script may ask for your sudo password at the start; it needs network access for apt, the font download, and the user-local toolchain installers.
- `toolchains.sh` runs near the end as your user. It installs rustup (stable/default profile, `--no-modify-path`), nvm (`PROFILE=/dev/null`), and builds Neovim `v0.12.7` from source into `~/.local` (Debian 13 ships 0.10.4, which is too old for `vim.pack`). It never modifies the stowed `.bashrc`/`.profile`; those files load `~/.cargo/env` and nvm only if present.
- Desktop services: Debian's `waybar` package ships `waybar.service` and `sway-notification-center` ships `swaync.service`. Sway's config imports the Wayland/DBus environment before starting `sway-session.target`, so the user services inherit `WAYLAND_DISPLAY`. Sway's own `bar` block is removed; `$mod+n` toggles Waybar with `pkill -USR1 -x waybar`. The color-picker binding (`$mod+g`) is commented out because `grimpicker` is not packaged in Debian 13.

> ### Remap keys using hwdb
> - Blog on [deskthority](https://deskthority.net/viewtopic.php?t=24076).
> - https://wiki.archlinux.org/title/Map_scancodes_to_keycodes
> - https://wiki.archlinux.org/title/Keyboard_input#Identifying_scancodes
> - https://www.freedesktop.org/software/systemd/man/latest/hwdb.html
> - Sample from my ThinkPad X390
>   ```
>   $ cat /etc/udev/hwdb.d/70-keyboard.hwdb 
>   ```
>   ```
>   evdev:input:b0011v0001p0001*
>    KEYBOARD_KEY_3a=esc
>   ```
>   ```
>   $ sudo systemd-hwdb update && sudo udevadm trigger
>   ```

### /etc/sudoers (replace "john" with your username)
one can do something like
```
sudo -E visudo -f /etc/sudoers.d/timeout
```
```
# specify the timeout type (usual default=tty)
Defaults:john timestamp_type=global

# specify the timeout interval (usual default=15)
Defaults:john timestamp_timeout=5
```

### libvirt
- `/etc/libvirt/network.conf`: change
    ```
    #firewall_backend = "nftables"
    firewall_backend = "iptables"
    ```
- Reboot (or restart `libvirtd`) after changing this so the default network picks up the backend.

### [searxng docker install](https://docs.searxng.org/admin/installation-docker.html)
```
mkdir -p ~/.searxng/config/ ~/.searxng/data/ &&
cd ~/.searxng/ &&
docker run --name searxng -d \
    -p 8888:8080 --restart always \
    --dns 9.9.9.9 --dns 149.112.112.112 \
    -v "./config/:/etc/searxng/" \
    -v "./data/:/var/cache/searxng/" \
    docker.io/searxng/searxng:latest
```

- http://localhost:8888/search?q=%s

### LibreWolf
- Extensions
    - [Vimium](https://vimium.github.io/)
    - [Dark Reader](https://darkreader.org/) 
    - [TamperMonkey](https://www.tampermonkey.net/)
- tweak settings (jxl, webgl, default browser etc.)

### mpv Fonts
- [Rosario Bold](https://fonts.google.com/specimen/Rosario), to ~/.local/share/fonts/

### Apps left to install / configure
- [nsxiv](https://codeberg.org/nsxiv/nsxiv)
    - Prefer Debian's `nsxiv` package (`sudo apt install nsxiv`) so Thunar has a registered desktop entry.
    - Optional compile-time status bar tweaks if you build a custom variant:
      ```
      static const char *WIN_BG[]   = { "Nsxiv.window.background",   "#282828" };
      ```
      ```
      static const char *WIN_FG[]   = { "Nsxiv.window.foreground",   "#ebdbb2" };
      ```
      ```
      static const char *BAR_FONT[] = { "Nsxiv.bar.font",	"Mononoki Nerd Font:style=regular:size=17" };
      ```
      ```
      static const bool TOP_STATUSBAR = true;
      ```
- `nwg-look` is installed by bootstrap:
    - Dark Theme
        - qt5ct dark theme & qt6ct dark theme: darker
        - nwg-look dark theme: Adwaita Dark, prefer dark
    - after setting themes in nwg-look (ensure you tick all the boxes to select the themes for flatpak too), reboot once.
    - The reboot also ensures libvirt is using the correct backend and you're all set.
    - run `flatpaks.sh` as your user in the `.dotfiles` dir (system-wide Flathub installation):
    ```
    bash flatpaks.sh
    ```
- `chafa` for `lf` previews: install Debian's `chafa` package (`sudo apt install chafa`); JXL previews require an upstream build with libjxl if needed (avoid replacing dpkg-managed files).
- Neovim is built from source by `toolchains.sh`:
    - Debian 13 ships Neovim 0.10.4, which predates `vim.pack` (Neovim 0.12+). The script clones the pinned `v0.12.7` tag and installs it to `~/.local` (`~/.local/bin` is first in `PATH`).
    - `.config/nvim` is otherwise identical to the Fedora reference and uses `vim.pack` plus the `nvim-treesitter` `setup`/`install` API.
    - If you skip `toolchains.sh`, install Neovim 0.12+ yourself; do not replace `/usr/bin/nvim` with a random apt repository build. Read Don't Break Debian first.
- [Anki](https://apps.ankiweb.net/#downloads), [instructions](https://docs.ankiweb.net/platform/linux/installing.html)
- [Vial](https://get.vial.today/download/)
    - put in ~/.local/bin and chmod u+x the appimage 
    - download icon to ~/.local/share/icons/Vial.png
    - make a Vial.desktop in ~/.local/share/applications, reference below
    ```
    [Desktop Entry]
    
    Type=Application
    Name=Vial
    Exec=sh -c '$HOME/.local/bin/Vial*.AppImage'
    Icon=QMK
    ```
- ~[ddcui](https://github.com/rockowitz/ddcui) ddcutil frontend gui app.~, 
    - it's a pain since ddcutil versions may mismatch leading to dependency hell. No good alternative yet, apart from using ddcutil from the terminal.
- Not packaged in Debian 13 (optional/manual; do not add random apt repositories):
    - `adw-gtk3-theme` (GTK theme), `grimpicker` (color picker, `$mod+g` is disabled), MakeMKV, Fedora Media Writer, `rpi-imager`, Waydroid, and `protontricks` (optional via Flatpak/upstream if you accept manual installation).
- `terminus-fonts-console` is replaced by Debian's `fonts-terminus` package (TTF fonts).
- Package mapping notes:
    - `NetworkManager-tui` is provided by Debian's `network-manager` (`nmtui`).
    - `SwayNotificationCenter-bash-completion` is included in `sway-notification-center`.
    - `plymouth-theme-spinfinity` is included in `plymouth-themes`.
    - `google-noto-emoji-fonts` has no separate Debian package; `fonts-noto-color-emoji` covers emoji rendering.

### Ungoogled Chromium 
- Use [NeverDecaf's chromium web store extension](https://github.com/NeverDecaf/chromium-web-store).
- [WhatsApp](https://web.whatsapp.com/), try to use other options like [BitChat](https://github.com/permissionlesstech/bitchat) and [Signal](https://github.com/signalapp). Make sure WhatsApp is installed in it's own dedicated profile on your browser.
- [csTimer](https://github.com/cs0x7f/cstimer)

### Optionally
- Spotify is installed as a flatpak, enable systray for it and log in
- Strawberry
    - Settings
        - Behaviour
            - Keep running in the background when the windows are closed
            - Show the main window
        - Collection
            - Song fingerprinting and tracking
            - enable EBU R 128 analysis
        - Backend
            - enable bs2b for headphones
            - audio normalization ([-14 LUFS](https://www.provideocoalition.com/how-many-lufs-for-ideal-audio-loudness-why-cant-we-be-friends/))
        - Appearance
            - Background image: Album Cover
            - Position: middle
            - Blur 10px
            - Stretch Image to fill, maintain aspect ratio
        - Quit and relaunch, and add ~/music to Collection in settings, let it scan the library if you have music already downloaded

### "lay-tek", or "lay-tex", pray to Knuth
- Prefer Debian's `texlive-*` packages where practical (`sudo apt install texlive-full` or a smaller scheme).
- Optional manual alternative: upstream [TeX Live](https://www.tug.org/texlive/quickinstall.html) is managed outside apt; read Don't Break Debian before using it. This is last since it takes a long time, go drink tea or watch something:
    ```
    curl -L -o install-tl-unx.tar.gz https://mirror.ctan.org/systems/texlive/tlnet/install-tl-unx.tar.gz
    zcat < install-tl-unx.tar.gz | tar xf -
    cd install-tl-2*
    sudo perl ./install-tl --no-interaction
    ```
### If you need [DisplayLink](https://en.wikipedia.org/wiki/DisplayLink)
> [this is not a supported method by SwayWM](https://github.com/swaywm/wlroots/issues/1823)
>
> don't report any warnings that you think may be caused by using this to the Sway devs.
>
> [similar on wlroots page](https://gitlab.freedesktop.org/wlroots/wlroots/-/issues/1823)
>
> proceed if comfortable with this.
- This is **not** covered by bootstrap. Do not use the old Fedora RPM build instructions on Debian.
- Debian 13 packages `displaylink-driver` (non-free, which pulls in `evdi-dkms`) and `evdi-dkms`; prefer those (`sudo apt install displaylink-driver`) over manufacturer installers or upstream builds.
- Adding manufacturer installers or untrusted third-party repositories can break Debian package management and updates; read [Don't Break Debian](https://wiki.debian.org/DontBreakDebian) before considering any manual DisplayLink/evdi setup.
- Check the [Arch Wiki](https://wiki.archlinux.org/title/DisplayLink) & [NixOS Wiki](https://wiki.nixos.org/wiki/Displaylink) pages for background.
- If you do set it up, connect the dock after entering the LUKS password (or after selecting Debian in GRUB) and before SDDM starts. This remains flaky and only applies if you have a DisplayLink dock.

# Core desktop-session runtime package set (extracted from modules/nixos/default.nix).
{
  lib,
  pkgs,
  quickshellPkg,
}:
with pkgs;
(
  [
    # --- Terminal / shell session ---
    foot
    xdg-terminal-exec
    bat
    eza
    fd
    fzf
    ripgrep
    zoxide
    starship
    tmux
    jq
    util-linux # flock: omarchy-nix-add/remove transaction lock
    gum
    tldr
    fastfetch
    less

    # --- Audio / video stack (pipewire + wireplumber is the session core) ---
    pipewire
    wireplumber
    # pactl CLI: omarchy-audio-* scripts resolve sinks via
    # `pactl get-default-sink` / set-sink-volume. pipewire.pulse provides
    # the Pulse protocol socket, not the CLI binary (issue #1).
    pulseaudio
    pamixer
    alsa-utils
    playerctl
    # mpv ships with the mpris script upstream; mpvScripts.mpris standalone
    # is a no-op unless injected via override.
    (mpv.override { scripts = [ mpvScripts.mpris ]; })

    # --- Network / Bluetooth ---
    networkmanager
    bluez
    bluez-tools
    avahi
    nssmdns

    # --- Wayland capture / picker / clipboard ---
    grim
    slurp
    hyprpicker
    hyprsunset
    wl-clipboard
    wtype
    xdg-desktop-portal-gtk

    # Adwaita provides fallback cursors; xsetroot restores the X11/XWayland root cursor.
    adwaita-icon-theme
    xsetroot

    # --- Quattro shell: the whole desktop (bar, launcher, menus,
    # notifications, OSDs, lock, polkit) is a single quickshell process
    # launched from Hyprland autostart. Without it there is no shell. ---
    quickshellPkg

    # gtk-launch: the quickshell launcher (shell/services/AppLibrary.qml)
    # starts every picked app via `gtk-launch <desktop-id>`. gtk3 is
    # already in the closure via nautilus/evince — this just puts its bin
    # on PATH. Without it the launcher OSD says "Launching X…" and the
    # app silently never starts.
    gtk3

    # --- Dictation (voxtype). Keep the declarative alternative to the
    # Superwhisper default. Setup → Defaults → Dictation invokes
    # omarchy-install-dictation-voxtype and downloads its model.
    # The backend-independent dictation binding uses that selection;
    # [output] mode = "type" types via the ydotool daemon enabled above. ---
    voxtype
    # Arch voxtype-bin installs packaging/voxtype-configure.desktop so
    # Super+Space → Apps shows "Voxtype Configuration" (TUI via
    # voxtype-configure-launcher). nixpkgs' voxtype omits that entry;
    # ship the omarchy equivalent so the launcher matches Arch.
    (pkgs.makeDesktopItem {
      name = "voxtype-configure";
      desktopName = "Voxtype Configuration";
      genericName = "Voice-to-Text Settings";
      comment = "Configure voxtype dictation settings (engine, model, hotkey, audio, output)";
      exec = "omarchy-voxtype-config";
      icon = "audio-input-microphone";
      categories = [ "Settings" ];
      startupWMClass = "voxtype";
      keywords = [
        "voxtype"
        "voice"
        "dictation"
        "transcription"
        "whisper"
        "settings"
        "configuration"
      ];
    })
    ydotool

    # --- Default browser (upstream parity). bin/omarchy-provision-user
    # runs `xdg-settings set default-web-browser chromium.desktop`; the
    # HM module mirrors that. exclude_packages still works. ---
    chromium

    # --- File manager / document viewers / image tools ---
    nautilus
    evince
    imv
    imagemagick

    # --- Input method (fcitx5). The Qt integration module is not a
    # top-level attribute; it lives under the Qt package scopes. We pull
    # the Qt5 build for broad app compatibility (Qt5 is still the common
    # case on a desktop; add qt6Packages.fcitx5-qt later if needed).
    # The CJK engines (33783b1 base packages, for Japanese/Korean/
    # Chinese setups) ride the already-linked /share/fcitx5. ---
    fcitx5
    fcitx5-gtk
    libsForQt5.fcitx5-qt
    fcitx5-chewing
    # pinyin/table engines: the top-level attr is a throw-alias on
    # this pin; the real package lives in the Qt6 scope.
    qt6Packages.fcitx5-chinese-addons
    fcitx5-hangul
    fcitx5-mozc
    fcitx5-table-extra

    # --- Power / brightness ---
    brightnessctl
    power-profiles-daemon

    # --- Fonts (Nerd Font + CJK + emoji coverage). noto-fonts-cjk was
    # split upstream into -sans/-serif; we ship the sans set which is what
    # a default desktop wants. Emoji is noto-fonts-color-emoji. The Nerd
    # Font is selected by member attribute (nerd-fonts.<name>) since the
    # upstream package was refactored from a single .override-able bundle
    # into one derivation per font family. ---
    noto-fonts
    noto-fonts-cjk-sans
    noto-fonts-color-emoji
    nerd-fonts.jetbrains-mono

    # --- Misc utilities used across bin/omarchy-* scripts ---
    # socat: omarchy-shell talks to the shell's own IPC socket (349ecc0).
    socat
    # curl: the shell's weather and Elsewhen panels geocode/fetch over it.
    curl
    inotify-tools
    # parted: fish format-drive.fish partitioning (omarchy-fish profile).
    parted
    # rsync: fish rsw rsync-on-change watchers (explicit — not just
    # environment.defaultPackages).
    rsync
    # file: fish ff.fish Kitty preview branch calls `file --mime-type`.
    file
    # iw: omarchy-network-band (Wi-Fi band toggle in the network panel,
    # quattro 14f1bb6c) shells out to `iw dev <device> link`.
    iw
    # qrencode: omarchy-network-qr renders the Wi-Fi QR matrix (Setup >
    # Network > QR Code); zbar: omarchy-capture-qr decodes a selected
    # region back to the clipboard (v4.0.0 Trigger > Capture > QR Code).
    # ddcutil: omarchy-brightness-display-ddc drives external monitor
    # brightness over DDC/CI (needs hardware.i2c, below).
    qrencode
    zbar
    ddcutil
    plocate
    libnotify
    # xkbcli (nixpkgs ships it in libxkbcommon's out/bin): the bar's
    # keyboard-layout widget lists layouts with `xkbcli list` and
    # omarchy-menu-keybindings resolves key names with
    # `xkbcli compile-keymap` (upstream 2026-08-09).
    libxkbcommon
    # libvips (nixpkgs attr `vips`): omarchy-image-picker thumbnails
    # (v4.0.0; upstream package name libvips).
    vips
    # qt6-imageformats (nixpkgs attr qt6.qtimageformats): webp decoding
    # for the shell — v4.0.2 stores theme backgrounds as webp
    # (migration 1787133200 installs the Arch package; we ship it).
    qt6.qtimageformats
    # vi: a standard terminal editor (v4.0.2; migration 1788596255
    # installs the Arch `vi` package). The nixpkgs 26.05 pin has no `vi`
    # attr — nvi provides the same `vi` command.
    nvi
    # cups-pk-helper: system-config-printer routes printer administration
    # through polkit (v4.0.2 CUPS hardening; upstream installs it in
    # omarchy-base.packages).
    cups-pk-helper
    # fwupdmgr for omarchy-update-firmware (service enabled in parity block).
    fwupd

    # --- first-run / finalize-user runtime (install/user/*) ---
    # gsettings CLI + org.gnome.desktop.interface schemas (gnome-theme.sh,
    # gtk-primary-paste.sh). programs.dconf.enable (below) provides the
    # dconf backend those writes need.
    glib
    gsettings-desktop-schemas
    # Adwaita-dark gtk theme dir (gnome-theme.sh sets gtk-theme to it).
    gnome-themes-extra
    # Yaru-* icon themes: shipped via omarchy.appPackages (pkgs/yaru-theme.nix),
    # not pkgs.yaru-theme — nixpkgs removed that attr (murrine/GTK2, 2026-07-22).
    # xdg-user-dirs-update (finalize-user) + update-desktop-database
    # (omarchy-refresh-applications) + git config (install/user/git.sh).
    xdg-user-dirs
    desktop-file-utils
    git
    # xdg-settings / xdg-mime (finalize-user default browser + mailto).
    xdg-utils
    # ffmpeg/ffprobe on PATH: omacut shells out to them for the actual
    # cut/export (upstream README). Also used by omarchy media scripts
    # (omarchy-transcode).
    ffmpeg

    # --- Upstream parity: terminal / CLI tools ---
    neovim
    btop
    lazygit
    # Docker.desktop still uses omarchy-launch-docker-tui even though
    # upstream removed lazydocker from its base package list.
    lazydocker
    yt-dlp
    inxi
    man-db
    unzip
    whois
    bash-completion
    inetutils
    dosfstools
    exfatprogs
    tesseract5
    tree-sitter
    cliamp
    tzupdate
    usage
    lua5_1
    luarocks

    # --- Upstream parity: GUI apps ---
    # (obs-studio and kdenlive left the upstream base packages at
    # 33783b1 ("Stop shipping OBS Studio and Kdenlive to new installs")
    # with no menu entries replacing them; install them with
    # omarchy-nix-search. xournalpp was replaced by Signed, which ships
    # via omarchy.appPackages (pkgs/signed.nix).)
    libreoffice
    obsidian
    pinta
    localsend
    moonlight-qt
    # omacalc replaced gnome-calculator upstream (quattro "Switch to
    # Omacalc"); it ships via omarchy.appPackages (pkgs/omacalc.nix).
    gnome-disk-utility
    # sushi (not gnome-sushi — the attr was renamed upstream).
    sushi

    # --- Upstream parity: Nautilus / GVfs stack ---
    ffmpegthumbnailer
    gvfs
    nautilus-python

    # --- Upstream parity: client / dev libraries ---
    libsecret
    postgresql.lib
    mariadb-connector-c
    python3Packages.pygobject3
    python3Packages.poetry-core
    # ttfx + herdr: v4.0.0 upstream-owned binaries — flake packages
    # (pkgs/ttfx.nix, pkgs/herdr.nix) injected via omarchy.appPackages.

    # --- Upstream parity: dev toolchains ---
    # (rust removed upstream from base packages: "We don't need rust any
    # longer"; the Rust dev env stays available via the Install menu.
    # clang/llvm left the base set at 33783b1 too — upstream now installs
    # clang alongside the Rust dev environment (bindgen's libclang); the
    # catalog's install.development.rust entry carries it.)
    ruby
    dotnet-runtime
    mise

    # --- Upstream parity: automount ---
    udiskie

    # --- Upstream parity: screen recording + printing UI ---
    # gpu-screen-recorder is NOT a bare runtimeDeps entry: its KMS capture
    # backend needs gsr-kms-server with cap_sys_admin, which a store path
    # cannot carry. programs.gpu-screen-recorder.enable (below, B2) adds
    # the package + the setcap security wrapper.
    # system-config-printer: the CUPS printer GUI + queue applet upstream
    # ships for the printing service. nixpkgs names the applet binary
    # system-config-printer-applet (Arch: print-applet) and ships its
    # /etc/xdg/autostart entry; the vendored Hidden=true stub in
    # ~/.config/autostart masks it by default, exactly like upstream.
    system-config-printer
  ]
  ++ [
    # Qt Wayland platform plugins (portal integration, theming).
    qt5.qtwayland
    qt6.qtwayland
  ]
)

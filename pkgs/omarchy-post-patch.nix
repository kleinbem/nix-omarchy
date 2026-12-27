# Vendored basecamp/omarchy postPatch script (extracted from pkgs/omarchy.nix).
{
  lib,
  fcitx5,
  bluez-tools,
  pipewire,
  systemd,
  tailscale,
  writeText,
  glib,
  python3,
  nodejs,
  bash,
  coreutils,
  util-linux,
  gnugrep,
  hyprlandTitlebars,
  pythonWithGi,
  pythonWithFonttools,
  runtimeManifest,
  nixosPluginSrc,
  agentMenuEntries,
}:
''
      substituteInPlace default/bash/env-bootstrap \
        --replace-fail "/usr/share/omarchy" "$out/share/omarchy" \
        --replace-fail 'omarchy_wrapper_dir="$HOME/.local/state/omarchy/agent-accounts/bin"' \
          'omarchy_wrapper_dir="''${OMARCHY_PATH%/}/agent-wrappers"'

      # v4.6.0 greetd login screen: rewrite upstream /usr/share/omarchy paths
      # to the packaged store path so greeter, greeter.lua, and greeter.qml
      # resolve layouts, QML, and login-session on NixOS.
      substituteInPlace default/splash/greeter \
        --replace-fail "/usr/share/omarchy/default/splash/" "$out/share/omarchy/default/splash/"
      substituteInPlace default/splash/greeter.lua \
        --replace-fail "/usr/share/omarchy/default/splash/ui/greeter.qml" "$out/share/omarchy/default/splash/ui/greeter.qml"
      substituteInPlace default/splash/ui/greeter.qml \
        --replace-fail "/usr/share/omarchy/default/splash/login-session" "$out/share/omarchy/default/splash/login-session"

      # fzf key bindings (Ctrl-R/Ctrl-T/Alt-C) live in the fzf package's
      # share/fzf; the module links it into the system profile
      # (environment.pathsToLink), so the -f guard still skips cleanly when
      # fzf is excluded.
      substituteInPlace default/bash/init \
        --replace-fail "/usr/share/fzf/key-bindings.bash" \
          "/run/current-system/sw/share/fzf/key-bindings.bash"

      # Gio/GLib clients need the pygobject3-enabled store interpreter
      # and typelibs. Keep the demo on the same path as the file picker.
      # GI_TYPELIB_PATH wraps happen in postFixup.
      substituteInPlace bin/omarchy-file-select bin/omarchy-dev-notification-demo \
        --replace-fail '#!/usr/bin/python3' '#!${pythonWithGi}/bin/python3'

      # Python bin scripts with a hardcoded /usr/bin/python3 shebang (dead
      # on NixOS). omarchy-file-select needs pygobject3 (gi.repository
      # Gio/GLib) — the pythonWithGi interpreter plus the GI_TYPELIB_PATH
      # wrap in postFixup. The agent-usage/dev-font scanners are
      # stdlib-only and get the plain store interpreter.
      for f in bin/omarchy-agent-usage-*; do
        if [[ $(head -n1 "$f") == '#!/usr/bin/python3' ]]; then
          substituteInPlace "$f" --replace-fail '#!/usr/bin/python3' '#!${python3}/bin/python3'
        fi
      done
      substituteInPlace bin/omarchy-dev-font bin/omarchy-agent-account-state bin/omarchy-agent-account-transfer \
        --replace-fail '#!/usr/bin/python3' '#!${python3}/bin/python3'
      # Patch remaining Python, Node, and initramfs ash shebangs so every
      # packaged executable resolves to a Nix store interpreter.
      while IFS= read -r -d "" f; do
        sed -i -E "1s,^#!/usr/bin/(python3|env python3)([[:space:]]|$),#!${python3}/bin/python3\2," "$f"
      done < <(find bin shell default -type f -perm -u+x -print0)
      substituteInPlace default/games/vibes-server.mjs \
        --replace-fail '#!/usr/bin/env node' '#!${nodejs}/bin/node'
      for f in default/splash/{answer,plymouth,power-button,session,stop,ui-launch}; do
        sed -i '1s|^#!/usr/bin/ash$|#!${bash}/bin/bash|' "$f"
      done
      # The i18n wave dispatches the stdlib-only input-methods tools
      # (configure.py / typing_setup.py) through /usr/bin/python3 by
      # absolute path from bash wrappers.
      substituteInPlace bin/omarchy-input-method bin/omarchy-font-cjk \
        bin/omarchy-setup-input bin/omarchy-setup-keyboard bin/omarchy-language \
        --replace-fail '/usr/bin/python3' '${python3}/bin/python3'
      cat > bin/omarchy-screensaver-inhibit <<EOF
  #!/bin/bash
  # omarchy-nix: run shell/plugins/services/idle/screensaver.py with pygobject.
  export GI_TYPELIB_PATH="${glib}/lib/girepository-1.0"
  exec ${pythonWithGi}/bin/python3 "\''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}/shell/plugins/services/idle/screensaver.py" "\$@"
  EOF
      chmod +x bin/omarchy-screensaver-inhibit
      substituteInPlace shell/plugins/services/idle/Service.qml \
        --replace-fail '["/usr/bin/python3", Quickshell.env("OMARCHY_PATH") + "/shell/plugins/services/idle/screensaver.py"]' \
          '["omarchy-screensaver-inhibit"]'

      # D-Bus activation for fcitx5: configure.py installs this service
      # file into ~/.local/share/dbus-1/services so activation goes
      # through the supervised user unit. The Exec path is dead on NixOS;
      # the system-profile path is stable across rebuilds (fcitx5 is in
      # the runtime deps), unlike a store path that a rebuild + GC
      # would orphan.
      substituteInPlace default/input-methods/org.fcitx.Fcitx5.service \
        --replace-fail 'Exec=/usr/bin/fcitx5' \
          'Exec=/run/current-system/sw/bin/fcitx5'

      # The keyboard widget's live Fcitx state watcher: the QML execs
      # /usr/bin/python3 (dead on NixOS) on the pygobject-based
      # indicator.py. Route it through a wrapper that pins the pygobject
      # interpreter and its typelib path (same treatment as
      # omarchy-file-select).
      cat > bin/omarchy-input-method-indicator <<EOF
  #!/bin/bash
  # omarchy-nix: run default/input-methods/indicator.py under pygobject.
  export GI_TYPELIB_PATH="${glib}/lib/girepository-1.0"
  exec ${pythonWithGi}/bin/python3 "\''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}/default/input-methods/indicator.py" "\$@"
  EOF
      chmod +x bin/omarchy-input-method-indicator
      substituteInPlace shell/Commons/InputMethodState.qml \
        --replace-fail \
          '["/usr/bin/python3", Quickshell.env("OMARCHY_PATH") + "/default/input-methods/indicator.py"]' \
          '[Quickshell.env("OMARCHY_PATH") + "/bin/omarchy-input-method-indicator", Quickshell.env("OMARCHY_PATH") + "/default/input-methods/indicator.py"]'

      # Floating-workspace titlebars: Hyprland loads the plugin from a
      # fixed /usr/lib path on Arch (and skips titlebars when it is
      # absent). Point the Lua loader at the packaged plugin's store
      # path.
      substituteInPlace default/hypr/workspace-modes.lua \
        --replace-fail '"/usr/lib/omarchy-hyprland-titlebars/titlebars.so"' \
          '"${hyprlandTitlebars}/lib/omarchy-hyprland-titlebars/titlebars.so"'

      # Detach io.popen write children (e.g. superwhisper shortcut-bridge) via
      # double-fork while keeping stdin (fd 0) attached to the pipe, so
      # lua_close() -> pclose() never blocks Hyprland's main thread in waitpid().
      substituteInPlace default/hypr/dictation-backend.lua \
        --replace-fail 'local ok, error = pcall(dofile, integration)' \
          'local orig_popen = io.popen
          io.popen = function(cmd, mode)
            if mode == "w" then
              return orig_popen("( ( " .. cmd .. " ) <&0 >/dev/null 2>&1 & )", mode)
            end
            return orig_popen(cmd, mode)
          end
          local ok, error = pcall(dofile, integration)
          io.popen = orig_popen'

      # Workaround: the portal wants region coordinates relative to the
      # output, and slurp's %x,%y are global, so region shares on a monitor
      # off the layout origin come out offset or black. Drop with
      # omacom/omarchy#8055 (reported in omacom/omarchy#12391).
      substituteInPlace config/hyprland-preview-share-picker/config.yaml \
        --replace-fail "slurp -f '%o@%x,%y,%w,%h'" "slurp -f '%o@%X,%Y,%W,%H'"

      # --- systemd user units: binary + omarchy path adaptation only ---
      # bt-agent lives in bluez-tools on nixpkgs (not bluez).
      substituteInPlace default/systemd/user/bt-agent.service \
        --replace-fail "/usr/bin/systemctl" "${systemd}/bin/systemctl" \
        --replace-fail "/usr/bin/bt-agent" "${bluez-tools}/bin/bt-agent"

      substituteInPlace default/systemd/user/omarchy-fcitx5.service \
        --replace-fail "/usr/bin/fcitx5" "${fcitx5}/bin/fcitx5"

      # crash-watch: the journal-fed coredump watcher behind the crash
      # toast + agent diagnosis (Quattro v4.0.0). Runs journalctl via
      # systemctl-style absolute paths on Arch.
      substituteInPlace default/systemd/user/omarchy-crash-watch.service \
        --replace-fail "/usr/bin/omarchy-crash-watch" \
          "$out/share/omarchy/bin/omarchy-crash-watch"

      for f in \
        default/systemd/user/omarchy-boot-notify.service \
        default/systemd/user/omarchy-clock-resync.service \
        default/systemd/user/omarchy-browser-prewarm.service \
        default/systemd/user/omarchy-camera-relay.service \
        default/systemd/user/wireplumber.service.d/10-omarchy-camera-access.conf \
        default/systemd/user/wireplumber.service.d/20-omarchy-soundwire.conf
      do
        substituteInPlace "$f" \
          --replace-fail "/usr/bin/omarchy-" "$out/share/omarchy/bin/omarchy-"
      done

      substituteInPlace default/systemd/user/omarchy-migrate-notify.service \
        --replace-fail "ConditionPathIsDirectory=/usr/share/omarchy/migrations" \
          "ConditionPathIsDirectory=$out/share/omarchy/migrations" \
        --replace-fail "/usr/bin/omarchy-migrate-notify" \
          "$out/share/omarchy/bin/omarchy-migrate-notify"

      substituteInPlace default/systemd/user/omarchy-recover-internal-monitor.service \
        --replace-fail "/usr/bin/omarchy-hw-recover-internal-monitor" \
          "$out/share/omarchy/bin/omarchy-hw-recover-internal-monitor"

      substituteInPlace default/systemd/user/omarchy-sleep-lock.service \
        --replace-fail "/usr/bin/omarchy-system-sleep-monitor" \
          "$out/share/omarchy/bin/omarchy-system-sleep-monitor"

      # pipewire -c omarchy-speaker-tuning.conf keeps the relative conf name:
      # omarchy-audio-tuning installs the host conf + fragments under
      # ~/.config/pipewire/ at runtime. Only the binary path needs adapting.
      substituteInPlace default/systemd/user/omarchy-speaker-tuning.service \
        --replace-fail "/usr/bin/pipewire" "${pipewire}/bin/pipewire"

      substituteInPlace default/systemd/user/omarchy-tailscale-receive.service \
        --replace-fail "ConditionPathExists=/usr/bin/tailscale" \
          "ConditionPathExists=${tailscale}/bin/tailscale" \
        --replace-fail "/usr/bin/omarchy-tailscale-receive" \
          "$out/share/omarchy/bin/omarchy-tailscale-receive"

      # (The USB/Thunderbolt authorization user units were fully reverted
      # upstream at 33783b1 and no longer ship; their stub chains and menu
      # ids went with them — see the runtime manifest.)

      # Include NixOS system/user profile paths in the XDG_DATA_DIRS fallback
      # when XDG_DATA_DIRS is unset in non-login contexts.
      substituteInPlace bin/omarchy-launch-browser bin/omarchy-launch-webapp bin/omarchy-cmd-default-browser \
        --replace-fail 'XDG_DATA_DIRS:-/usr/local/share:/usr/share' \
          'XDG_DATA_DIRS:-$HOME/.nix-profile/share:/run/current-system/sw/share:/usr/local/share:/usr/share'

      # chromium-flags.conf seed: --load-extension points at the Arch
      # /usr/share/omarchy. Point it at the system-profile path instead —
      # stable across rebuilds (/share/omarchy is in environment.pathsToLink,
      # so /run/current-system/sw/share/omarchy always resolves to the active
      # omarchy package). HM seeds this file; existing user copies are fixed
      # by migration adapter 1780517689.sh.
      substituteInPlace config/chromium-flags.conf \
        --replace-fail "/usr/share/omarchy" "/run/current-system/sw/share/omarchy"

      # Same durability problem in the native-messaging-host installers:
      # they embed $OMARCHY_PATH (a store path) into
      # ~/.config/*/NativeMessagingHosts/*.json, so a rebuild + GC kills
      # Alt+Shift+D / copy-url silently, and the once-only migrations never
      # re-register. Point HOST_PATH at the stable system-profile path.
      substituteInPlace bin/omarchy-install-chromium-ytdlp bin/omarchy-install-chromium-copy-url \
        --replace-fail 'HOST_PATH="$OMARCHY_PATH/bin/' 'HOST_PATH="/run/current-system/sw/share/omarchy/bin/'

      # --- first-run / finalize-user path + platform adaptation ---
      # Point at the stable system profile (not $out, which dangles after GC) and
      # preserve any pre-existing user ~/.XCompose (no-link: NixOS store GC + dual-DE).
      substituteInPlace install/user/xcompose.sh \
        --replace-fail 'tee ~/.XCompose >/dev/null <<EOF' \
          $'if [[ -e ~/.XCompose || -L ~/.XCompose ]]; then exit 0; fi\ntee ~/.XCompose >/dev/null <<EOF' \
        --replace-fail 'include "/usr/share/omarchy/default/xcompose"' \
          'include "/run/current-system/sw/share/omarchy/default/xcompose"'

      # NixOS wires .wants/ declaratively in modules/nixos/default.nix; `enable`
      # writes generation-pinned /nix/store symlinks into ~/.config/systemd/user
      # and fails on masked/excluded units (no-link: NixOS declarative systemd).
      substituteInPlace install/user/first-run/enable-user-units.sh \
        --replace-fail $'  bt-agent.service\n  owed.service\n' $'  bt-agent.service\n' \
        --replace-fail \
          $'failed=0\nenabled=()\nfor unit in "''${units[@]}"; do\n  if systemctl --user enable --no-reload "$unit"; then\n    enabled+=("$unit")\n  else\n    failed=1\n  fi\ndone\n\nsystemctl --user daemon-reload\n\n# Start one at a time too: a multi-unit start runs as one systemd transaction,\n# so one broken unit could stop the rest from starting.\nfor unit in "''${enabled[@]}"; do\n  systemctl --user start "$unit" || failed=1\ndone' \
          $'failed=0\nfor unit in "''${units[@]}"; do\n  if [[ $(systemctl --user show -p LoadState --value "$unit") == loaded ]]; then\n    systemctl --user start "$unit" || failed=1\n  fi\ndone' \
        --replace-fail \
          'omarchy-hook-install theme-set /usr/share/owe/10-owe-sync' \
          $'if [[ $(systemctl --user show -p LoadState --value owed.service) == loaded ]]; then\n  systemctl --user start owed.service || failed=1\n  omarchy-hook-install theme-set /run/current-system/sw/share/owe/10-owe-sync\nfi'

      # omarchy-language: locale generation is the one root step in the
      # Setup > Language flow (writes /etc/locale.gen + locale-gen behind
      # the upstream passwordless sudoers grant). NixOS generates locales
      # declaratively (i18n.supportedLocales — all of them by default), so
      # the generate_locale root paths become a declarative note that
      # fails the pick only when the locale genuinely is missing; the
      # user-scope remainder (uwsm session LANG + the language marker +
      # CJK input-method seeding) runs unchanged. The orphaned sudoers
      # probe and generator lookup go with them.
      substituteInPlace bin/omarchy-locale-session \
        --replace-fail $'generate_locale() {\n  local code=$1 locale=$2\n  locale_generated "$locale" && return\n\n  if (( EUID == 0 )); then\n    "$generator" "$code"\n  elif generator_is_passwordless "$code"; then\n    sudo -n "$generator" "$code"\n  elif [[ -t 0 ]]; then\n    # A terminal can carry sudo\'s own prompt.\n    sudo "$generator" "$code"\n  else\n    # Picked from the menu there is no terminal, so polkit asks on screen.\n    pkexec "$generator" "$code"\n  fi\n}' \
          $'generate_locale() {\n  local code=$1 locale=$2\n  locale_generated "$locale" && return\n\n  # omarchy-nix: locales are declarative (i18n.supportedLocales).\n  echo "NixOS: the $locale locale is not generated — add it to i18n.supportedLocales in your flake config, rebuild, then pick the language again." >&2\n  return 1\n}' \
        --replace-fail $'# Generating a locale is the one step that needs root. The helper does it from\n# a registry code alone, at the path etc/sudoers.d/omarchy-locale-generate\n# names, so the passwordless rule matches even where $OMARCHY_PATH points at a\n# checkout; without the package (a bare dev checkout) the checkout\'s own copy\n# runs, behind a password prompt.\ngenerator=/usr/bin/omarchy-locale-generate\n[[ -x $generator ]] || generator=$OMARCHY_PATH/bin/omarchy-locale-generate\n\n# True when sudo would run the helper for this code without a password. `sudo\n# -l` alone only says a command is permitted, which the blanket %wheel rule\n# answers yes to; the long listing prints the matched entry\'s tags, so\n# !authenticate is the grant and nothing else. Under -n it prompts for\n# nothing, so a machine whose omarchy-settings predates the grant falls\n# through to a prompt instead of failing.\ngenerator_is_passwordless() {\n  sudo -n -l -l "$generator" "$1" 2>/dev/null | grep -q \'!authenticate\'\n}\n\n' ""

      # mise is Arch packaging (tarballs under /opt/packages, omarchy-mise-install
      # wrappers). Upstream runs these from install/user/all.sh and again from
      # omarchy-refresh-applications with no per-step skip marker; under
      # finalize-user's set -e a missing `mise` aborts before default-keyring.
      # Keep the files so orchestration paths stay intact; make the bodies no-ops.
      #
      # overwrite_upstream <path> <<'EOF' — replace an upstream file with the
      # heredoc on stdin, failing the build when the target vanished: an
      # upstream rename or removal must surface here instead of shipping an
      # orphan replacement (the rule stub_declarative/stub_handled follow).
      overwrite_upstream() {
        if [[ ! -e "$1" ]]; then
          echo "omarchy-nix: overwrite target missing (upstream rename?): $1" >&2
          exit 1
        fi
        cat >"$1"
      }
      overwrite_upstream install/user/mise-work.sh <<'EOF'
  # omarchy-nix: mise-work is Arch packaging; intentionally no-op on NixOS.
  exit 0
  EOF

      # Preserve existing user keyrings (e.g. GNOME's login.keyring) on dual-DE
      # systems: gnome-keyring defaults to login.keyring when no `default` file
      # exists, so writing Default_keyring hides existing secrets (no-link: NixOS dual-DE).
      substituteInPlace install/user/default-keyring.sh \
        --replace-fail 'mkdir -p "$KEYRING_DIR"' \
          $'mkdir -p "$KEYRING_DIR"\nchmod 700 "$KEYRING_DIR"\n\nshopt -s nullglob\nexisting_keyrings=("$KEYRING_DIR"/*.keyring)\nshopt -u nullglob\nif (( ''${#existing_keyrings[@]} > 0 )); then\n  if [[ -f "$KEYRING_FILE" ]]; then\n    chmod 600 "$KEYRING_FILE"\n  fi\n  exit 0\nfi'

      # Defer initial GTK/icon dconf seeding from theme.sh to first-run/gnome-theme.sh,
      # and only seed unset dconf keys so existing GNOME/HM themes survive (no-link: NixOS dual-DE).
      substituteInPlace install/user/theme.sh \
        --replace-fail '    omarchy-theme-set "$default_theme"' \
          '    DBUS_SESSION_BUS_ADDRESS= omarchy-theme-set "$default_theme"'
      overwrite_upstream install/user/first-run/gnome-theme.sh <<'EOF'
  set_if_unset() {
    local key=$1 val=$2
    if ! command -v dconf >/dev/null 2>&1 || [[ -z $(dconf read "/org/gnome/desktop/interface/$key" 2>/dev/null || true) ]]; then
      gsettings set org.gnome.desktop.interface "$key" "$val"
    fi
  }
  set_if_unset gtk-theme "Adwaita-dark"
  set_if_unset color-scheme "prefer-dark"
  set_if_unset icon-theme "Yaru-blue"
  EOF

      # Hyprland >=0.56 segfaults in CCursorManager::setCursorFromName ->
      # cairo_image_surface_get_stride(NULL) when XCURSOR_THEME=omarchy-startup
      # only provides left_ptr and lacks an index.theme fallback (no-link: upstream omarchy-startup cursor dir omits index.theme).
      if [[ -d default/hypr/cursors/omarchy-startup && ! -f default/hypr/cursors/omarchy-startup/index.theme ]]; then
        printf '[Icon Theme]\nName=omarchy-startup\nInherits=default\n' \
          > default/hypr/cursors/omarchy-startup/index.theme
      fi

      # --- L4 adaptation: read-only inheritance fix ---
      # cp/cp -r from the read-only store ($OMARCHY_PATH) into $HOME
      # preserves the store's 444/555 modes, leaving user configs, theme
      # state and .desktop files unwritable (and making rm -rf of a staged
      # theme dir fail, which breaks omarchy-theme-set's atomic swap).
      # Add --no-preserve=mode to every store->$HOME copy. sudo copies into
      # Arch system paths (/etc, /boot, /usr/lib) are intentionally untouched.
      # omarchy-theme-set additionally gets defensive chmod -R u+w before its
      # rm -rf calls so pre-fix installs with read-only 555/444 debris in
      # ~/.local/state/omarchy/current/ self-heal on the next theme switch.
      substituteInPlace bin/omarchy-theme-set \
        --replace-fail 'cp -r "$OMARCHY_THEMES_PATH/$THEME_NAME/"* "$NEXT_THEME_PATH/" 2>/dev/null' \
                       'cp -r --no-preserve=mode "$OMARCHY_THEMES_PATH/$THEME_NAME/"* "$NEXT_THEME_PATH/" 2>/dev/null' \
        --replace-fail 'cp -r "$USER_THEMES_PATH/$THEME_NAME/"* "$NEXT_THEME_PATH/" 2>/dev/null' \
                       'cp -r --no-preserve=mode "$USER_THEMES_PATH/$THEME_NAME/"* "$NEXT_THEME_PATH/" 2>/dev/null' \
        --replace-fail 'rm -rf "$NEXT_THEME_PATH"' \
                       'chmod -R u+w "$NEXT_THEME_PATH" 2>/dev/null; rm -rf "$NEXT_THEME_PATH"' \
        --replace-fail 'rm -rf "$CURRENT_THEME_PATH"' \
                       'chmod -R u+w "$CURRENT_THEME_PATH" 2>/dev/null; rm -rf "$CURRENT_THEME_PATH"'

      substituteInPlace bin/omarchy-refresh-config \
        --replace-fail 'cp -f "$default_config_file" "$user_config_file"' \
                       'cp -f --no-preserve=mode "$default_config_file" "$user_config_file"'

      substituteInPlace bin/omarchy-refresh-hyprland \
        --replace-fail 'cp "$OMARCHY_PATH/default/hypr/toggles/flags.lua"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/default/hypr/toggles/flags.lua"'

      substituteInPlace bin/omarchy-branding-screensaver \
        --replace-fail 'cp "$OMARCHY_PATH/logo.txt"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/logo.txt"'
      substituteInPlace bin/omarchy-branding-about \
        --replace-fail 'cp "$OMARCHY_PATH/icon.txt"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/icon.txt"'

      # Upstream's recorder helper now resolves each candidate's /proc exe,
      # so the old command-line matching patches are no longer needed.

      substituteInPlace bin/omarchy-refresh-applications \
        --replace-fail 'cp -t ~/.local/share/applications -- "''${launchers[@]}"' \
                       'cp --no-preserve=mode -t ~/.local/share/applications -- "''${launchers[@]}"'

      substituteInPlace bin/omarchy-install-terminal \
        --replace-fail 'cp "$OMARCHY_PATH/default/alacritty/$desktop_id"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/default/alacritty/$desktop_id"' \
        --replace-fail 'cp "$OMARCHY_PATH/applications/$desktop_id"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/applications/$desktop_id"' \
        --replace-fail 'cp -Rpf "$OMARCHY_PATH/config/$package"' \
                       'cp -Rpf --no-preserve=mode "$OMARCHY_PATH/config/$package"'

      substituteInPlace bin/omarchy-install-browser \
        --replace-fail 'cp -f "$OMARCHY_PATH/config/chromium-flags.conf" "$1"' \
                       'cp -f --no-preserve=mode "$OMARCHY_PATH/config/chromium-flags.conf" "$1"'

      substituteInPlace bin/omarchy-install-dictation-voxtype \
        --replace-fail 'cp "$OMARCHY_PATH/default/voxtype/config.toml"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/default/voxtype/config.toml"'

      substituteInPlace migrations/1791470456.sh \
        --replace-fail 'cp "$source" "$replacement"' \
          'cp --no-preserve=mode "$source" "$replacement"'
      # 33783b1 user-safe migrations with the same store->$HOME copy
      # class: the window-opaque toggle file, omarchy-browser.desktop and
      # the hyprland-mimeapps template.
      substituteInPlace migrations/1792259038.sh \
        --replace-fail 'cp "$source" "$replacement"' 'cp --no-preserve=mode "$source" "$replacement"'
      substituteInPlace migrations/1791705142.sh \
        --replace-fail 'cp "$OMARCHY_PATH/default/hypr/toggles/window-opaque.lua" "$toggles_dir/"' \
          'cp --no-preserve=mode "$OMARCHY_PATH/default/hypr/toggles/window-opaque.lua" "$toggles_dir/"'
      substituteInPlace migrations/1791934674.sh \
        --replace-fail 'cp -f "$OMARCHY_PATH/applications/omarchy-browser.desktop" ~/.local/share/applications/' \
          'cp -f --no-preserve=mode "$OMARCHY_PATH/applications/omarchy-browser.desktop" ~/.local/share/applications/' \
        --replace-fail 'cp "$OMARCHY_PATH/config/hyprland-mimeapps.list" "$list"' \
          'cp --no-preserve=mode "$OMARCHY_PATH/config/hyprland-mimeapps.list" "$list"'
      # v4.6.0 user-safe migrations copying store files into $HOME: without
      # -f --no-preserve=mode, /nix/store's 0444 mode makes the destination
      # read-only and breaks subsequent overwrites with EACCES.
      substituteInPlace migrations/1793565796.sh \
        --replace-fail 'cp "$OMARCHY_PATH/config/opencode/cli.json" "$cli_config"' \
          'cp -f --no-preserve=mode "$OMARCHY_PATH/config/opencode/cli.json" "$cli_config"'
      substituteInPlace migrations/1794495065.sh \
        --replace-fail 'cp "$OMARCHY_PATH/applications/omarchy-terminal.desktop" "$OMARCHY_PATH/applications/omarchy-browser.desktop" ~/.local/share/applications/' \
          'cp -f --no-preserve=mode "$OMARCHY_PATH/applications/omarchy-terminal.desktop" "$OMARCHY_PATH/applications/omarchy-browser.desktop" ~/.local/share/applications/'
      substituteInPlace migrations/1795080474.sh \
        --replace-fail 'cp "$OMARCHY_PATH/applications/Game Vibes.desktop" "$launcher"' \
          'cp -f --no-preserve=mode "$OMARCHY_PATH/applications/Game Vibes.desktop" "$launcher"'
      substituteInPlace migrations/1796163594.sh \
        --replace-fail 'cp "$shipped" "$staging/config.toml"' \
          'cp -f --no-preserve=mode "$shipped" "$staging/config.toml"'

      # Selecting the declarative dictation package initializes only user
      # state; a missing package needs a rebuild rather than an Arch
      # install. setup-user is replaced by the port's idempotent
      # first-run step (same file): the vendor script's panel link and
      # forced rescanPlugins destroy the shell's lazily loaded panels
      # (see the dictation-superwhisper.sh block below).
      substituteInPlace bin/omarchy-install-dictation-superwhisper \
        --replace-fail 'omarchy-pkg-add superwhisper-bin' \
          'omarchy-pkg-present superwhisper-bin || { echo "Superwhisper is absent. Restore it in omarchy.appPackages and rebuild." >&2; exit 1; }' \
        --replace-fail 'bash /usr/share/superwhisper/setup-user' \
          'bash "$OMARCHY_PATH/install/user/first-run/dictation-superwhisper.sh" --init'
      substituteInPlace bin/omarchy-remove-dictation-superwhisper \
        --replace-fail '/usr/bin/superwhisper' '/run/current-system/sw/bin/superwhisper' \
        --replace-fail '/opt/superwhisper' '/run/current-system/sw/share/superwhisper/app'

      # The Docker desktop still needs its TUI. Keep the polkit prompt,
      # with NixOS executables that also resolve in pkexec's clean PATH.
      substituteInPlace bin/omarchy-launch-docker-tui \
        --replace-fail '/usr/bin/env' '${coreutils}/bin/env' \
        --replace-fail 'TERM="''${TERM:-xterm-256color}" lazydocker' \
          'TERM="''${TERM:-xterm-256color}" /run/current-system/sw/bin/lazydocker' \
        --replace-fail 'exec lazydocker' 'exec /run/current-system/sw/bin/lazydocker'

      substituteInPlace install/user/hardware/asus/fix-audio-mixer.sh \
        --replace-fail 'cp "$OMARCHY_PATH/default/wireplumber/wireplumber.conf.d/alsa-soft-mixer.conf"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/default/wireplumber/wireplumber.conf.d/alsa-soft-mixer.conf"'

      # Hyprland toggle flags (8b4eae6 adds no-animations, set by first-run
      # in VMs and by omarchy-toggle-animations): a 444 copy makes a second
      # `on` fail, since cp cannot open the read-only destination.
      substituteInPlace install/user/hardware/vm-no-animations.sh \
        --replace-fail 'cp "$OMARCHY_PATH/default/hypr/toggles/no-animations.lua"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/default/hypr/toggles/no-animations.lua"' \
        --replace-fail 'cp "$OMARCHY_PATH/default/hypr/toggles/window-opaque.lua"' \
                       'cp --no-preserve=mode "$OMARCHY_PATH/default/hypr/toggles/window-opaque.lua"'
      substituteInPlace bin/omarchy-hyprland-toggle \
        --replace-fail 'cp "$FLAG_SOURCE" "$FLAG_FILE"' \
                       'cp --no-preserve=mode "$FLAG_SOURCE" "$FLAG_FILE"'

      # omarchy-plugin-clone copies plugin sources out of the store via the
      # catalog sourceDir with mode-preserving cp -aL: clones land in
      # ~/.config/omarchy/plugins as 444 files in 555 dirs — uneditable,
      # and the sed -i rename pass aborts on the read-only dirs. Menu-exposed
      # via Setup -> Plugin -> Clone since quattro f8835df6 (#6433). Same
      # L4 read-only-inheritance class as the copies above.
      substituteInPlace bin/omarchy-plugin-clone \
        --replace-fail 'cp -aL "$source_dir/." "$target_dir/"' \
                       'cp -aL --no-preserve=mode "$source_dir/." "$target_dir/"' \
        --replace-fail 'cp -aL "$manifest" "$target_dir/manifest.json"' \
                       'cp -aL --no-preserve=mode "$manifest" "$target_dir/manifest.json"' \
        --replace-fail 'cp -aL "$source_dir/$source/." "$target_dir/$target/"' \
                       'cp -aL --no-preserve=mode "$source_dir/$source/." "$target_dir/$target/"' \
        --replace-fail 'cp -aL "$source_dir/$source" "$target_dir/$target"' \
                       'cp -aL --no-preserve=mode "$source_dir/$source" "$target_dir/$target"'

      # --- L4 adaptation: Update / Install / Remove (P4) ---
      # Upstream's package lifecycle is pacman/yay/snapper. On NixOS the
      # system is declarative: keep the omarchy-update UX shell (logging,
      # lock, inhibitors, confirm, migrate, post-update hook, restart) but
      # replace the package-refresh core and stub every pacman helper so
      # direct invocation is safe and never mutates the system.

      # Helper writers (run during postPatch, not at package runtime).
      stub_declarative() {
        local path="$1"
        local name
        # Fail-closed: never create orphan stubs if upstream renamed/removed
        # the script — a missing target must surface at build time.
        if [[ ! -e "$path" ]]; then
          echo "omarchy-nix: stub_declarative target missing (upstream rename?): $path" >&2
          exit 1
        fi
        name=$(basename "$path")
        cat >"$path" <<EOF
  #!/bin/bash
  # omarchy-nix: $name is pacman/Arch packaging; packages are declarative on NixOS.
  echo "NixOS: packages are declarative — add packages to your flake config and nixos-rebuild switch (via $name)"
  exit 0
  EOF
        chmod +x "$path"
      }

      stub_handled() {
        local path="$1"
        local name
        # Fail-closed: never create orphan stubs if upstream renamed/removed
        # the script — a missing target must surface at build time.
        if [[ ! -e "$path" ]]; then
          echo "omarchy-nix: stub_handled target missing (upstream rename?): $path" >&2
          exit 1
        fi
        name=$(basename "$path")
        cat >"$path" <<EOF
  #!/bin/bash
  # omarchy-nix: $name has no NixOS analogue (pacman/AUR/mise/orphans).
  echo "NixOS: handled declaratively (via $name)"
  exit 0
  EOF
        chmod +x "$path"
      }

      # Package install/remove/channel/version helpers → declarative note.
      for s in \
        bin/omarchy-pkg-install \
        bin/omarchy-pkg-remove \
        bin/omarchy-pkg-add \
        bin/omarchy-pkg-drop \
        bin/omarchy-pkg-aur-add \
        bin/omarchy-pkg-aur-install \
        bin/omarchy-reinstall-pkgs \
        bin/omarchy-refresh-pacman \
        bin/omarchy-channel-set \
        bin/omarchy-version-channel \
        bin/omarchy-version-pkgs \
        bin/omarchy-upgrade-to-quattro \
        bin/omarchy-install-service-1password \
        bin/omarchy-install-service-dropbox \
        bin/omarchy-install-service-signal \
        bin/omarchy-install-service-tailscale \
        bin/omarchy-install-service-nordvpn \
        bin/omarchy-install-service-once
      do
        stub_declarative "$s"
      done

      # Update pipeline sub-steps that only make sense on Arch → no-op note.
      # when-conflicted recovers pacman file conflicts by moving unowned
      # files aside; its only caller is the B4-replaced update-system-pkgs.
      # b679363's omarchy-update-pacman is upstream's PID-1 systemd-run
      # scope wrapper for those transactions (keeps them out of the user
      # session's cgroup); every bin/ caller is already stubbed/replaced
      # here and the libalpm hook that references the chain is inert
      # (no pacman on NixOS).
      for s in \
        bin/omarchy-update-dev \
        bin/omarchy-update-keyring \
        bin/omarchy-update-aur-pkgs \
        bin/omarchy-update-mise \
        bin/omarchy-update-orphan-pkgs \
        bin/omarchy-update-pacman \
        bin/omarchy-update-pacman-guard \
        bin/omarchy-update-system-pkgs-when-conflicted
      do
        stub_handled "$s"
      done

      # AUR reachability check: report unavailable so any remaining caller
      # that gates on it skips AUR work cleanly.
      overwrite_upstream bin/omarchy-pkg-aur-accessible <<'EOF'
  #!/bin/bash
  # omarchy-nix: no AUR on NixOS.
  exit 1
  EOF
      chmod +x bin/omarchy-pkg-aur-accessible

      # Lock/fingerprint PAM writers: upstream writes /etc/pam.d/*
      # imperatively (omarchy-apply-lock since v4.0.0, renamed from
      # omarchy-setup-lock); on NixOS those services are declared in the
      # module (blocks K/L), so runtime writes are both wrong and impossible.
      for s in \
        bin/omarchy-apply-lock \
        bin/omarchy-setup-security-fingerprint \
        bin/omarchy-remove-security-fingerprint
      do
        name=$(basename "$s")
        overwrite_upstream "$s" <<EOF
  #!/bin/bash
  # omarchy-nix: $name writes /etc/pam.d/* on Arch; PAM services are
  # declarative on NixOS (security.pam.services, omarchy module blocks K/L).
  echo "NixOS: lock-screen PAM is declarative."
  echo "  omarchy-lock-password    — always present when omarchy.enable = true"
  echo "  omarchy-lock-fingerprint — set omarchy.fingerprint.enable = true in your flake, rebuild, then enroll with fprintd-enroll"
  echo "Overrides: security.pam.services.\"omarchy-lock-*\" (mkForce)."
  exit 0
  EOF
        chmod +x "$s"
      done

      # --- Arch system mutators -------------------------------------------
      # Upstream ships runtime commands that imperatively mutate NixOS-owned
      # system state (/etc/pam.d, sudoers, resolved.conf, fstab, systemctl
      # enable, ufw, mkinitcpio, modprobe, efibootmgr ...). Treatment per
      # pkgs/omarchy-runtime-manifest.nix: generated declarative-note stubs,
      # hand adaptations that keep the user-state flows, and menu entries
      # hidden where no NixOS runtime implementation exists.
      # checks.omarchy-runtime fails the build if a future upstream bump
      # adds a new unclassified mutator.

      # declarative-note stubs — generated from the manifest (single source
      # of truth; the runtime check re-verifies the result). The note is
      # shell-quoted: notes carry double quotes ("docker") and must never
      # be able to expand $(...) or backticks.
      ${lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: m: ''
                      overwrite_upstream bin/${name} <<'OMARCHY_NIX_STUB'
          #!/bin/bash
          # omarchy-nix: upstream ${name} mutates Arch system state; on NixOS that
          # state is owned declaratively.
          echo ${lib.escapeShellArg "NixOS: ${m.note}"}
          echo "(via ${name} — neutralized; nothing was changed)"
          exit 0
          OMARCHY_NIX_STUB
                      chmod +x bin/${name}
        '') (lib.filterAttrs (_n: m: m.class == "declarative-note") runtimeManifest.scripts)
      )}

      # nixos-adapted (hand rewrites — user-state flows kept, system
      # mutations removed):

      # omarchy-install-ai-chatgpt: the pkg-add core is already a
      # declarative stub; only the hardcoded /usr/bin/chatgpt launch path
      # is dead on NixOS (binaries live on PATH).
      substituteInPlace bin/omarchy-install-ai-chatgpt \
        --replace-fail 'uwsm-app -- /usr/bin/chatgpt' 'uwsm-app -- chatgpt'

      # T3 Code stays in the Nix catalog; upstream's AppImage migration
      # does not replace the system package or choose a second update channel.
      # Keep the theme setup and --no-launch contract for direct callers.
      overwrite_upstream bin/omarchy-install-t3code-app <<'EOF'
  #!/bin/bash
  # omarchy:summary=Install the Nix-managed T3 Code package
  # omarchy:args=[stable]
  # omarchy:hidden=true
  set -euo pipefail
  case "''${1:-stable}" in
    stable) exec omarchy-nix-add install.ai.t3-code ;;
    *) echo "NixOS: T3 Code's version is selected by the consumer flake, not an AppImage channel." >&2; exit 1 ;;
  esac
  EOF
      chmod +x bin/omarchy-install-t3code-app
      overwrite_upstream bin/omarchy-install-ai-t3-code <<'EOF'
  #!/bin/bash
  # omarchy:summary=Install T3 Code from the Nix catalog and apply its theme
  # omarchy:args=[stable] [--no-launch]
  set -euo pipefail
  launch=1
  for arg in "$@"; do
    case "$arg" in
      stable) ;;
      --no-launch) launch=0 ;;
      *) echo "NixOS: T3 Code's version is selected by the consumer flake." >&2; exit 1 ;;
    esac
  done
  omarchy-install-t3code-app stable
  T3CODE_HOME="''${T3CODE_HOME:-$HOME/.t3}"
  mkdir -p "$T3CODE_HOME/userdata"
  if [[ ! -f $HOME/.local/state/omarchy/current/theme/t3code.json ]]; then
    omarchy-theme-refresh
  fi
  omarchy-theme-set-t3code
  if command -v t3 >/dev/null 2>&1; then
    t3 theme set omarchy --base-dir "$T3CODE_HOME" || true
  fi
  if ((launch)); then
    setsid uwsm-app -- gtk-launch t3code >/dev/null 2>&1 &
  fi
  EOF
      chmod +x bin/omarchy-install-ai-t3-code
      substituteInPlace bin/omarchy-remove-ai-claude \
        --replace-fail 'omarchy-pkg-drop claude-desktop' 'omarchy-nix-remove install.ai.claude-desktop'
      substituteInPlace bin/omarchy-remove-ai-t3-code \
        --replace-fail 'omarchy-pkg-drop t3code-bin t3code-nightly-bin' 'omarchy-nix-remove install.ai.t3-code'

      substituteInPlace default/omarchy/omarchy-menu.jsonc \
        --replace-fail '[[ -f \"$HOME/.local/share/t3code/T3-Code.AppImage\" ]] || omarchy-pkg-present t3code-bin || omarchy-pkg-present t3code-nightly-bin' 'omarchy-pkg-present t3code-bin' \
        --replace-fail '[[ -f \"$HOME/.local/share/t3code/T3-Code.AppImage\" ]]' 'omarchy-pkg-present t3code-bin'

      # omarchy-remove-ai-ollama: the unit + /var/lib state are owned by
      # services.ollama on NixOS (removed with the feature at rebuild); the
      # pkg-drop core routes into the declarative flow and the $HOME model
      # cleanup is kept as-is.
      substituteInPlace bin/omarchy-remove-ai-ollama \
        --replace-fail 'sudo systemctl disable --now ollama.service 2>/dev/null || true' \
                       'echo "NixOS: the ollama service is declarative — the menu removal (omarchy-nix-remove) disables it at rebuild."' \
        --replace-fail 'sudo rm -rf /var/lib/ollama' \
                       'echo "NixOS: /var/lib/ollama is services.ollama state — remove it yourself if you want the models gone."'

      # omarchy-setup-security-sshd: the daemon + firewall are declarative
      # (services.openssh.enable opens port 22 on NixOS); the useful
      # user-state subset — authorizing SSH keys — is kept.
      overwrite_upstream bin/omarchy-setup-security-sshd <<'EOF'
  #!/bin/bash
  # omarchy:summary=Authorize an SSH public key (the sshd daemon is declarative on NixOS)
  # omarchy:args=[--key=<public-key>]
  # omarchy:examples=omarchy-setup-security-sshd | omarchy-setup-security-sshd --key="ssh-ed25519 AAAA... user@host"

  set -e

  AUTHORIZED_KEYS="$HOME/.ssh/authorized_keys"
  KEY=""

  for arg in "$@"; do
    case "$arg" in
    --key=*) KEY="''${arg#--key=}" ;;
    -h | --help)
      echo "Usage: omarchy-setup-security-sshd [--key=<public-key>]"
      echo
      echo "Authorizes an SSH key (from GitHub, pasted, or passed via --key)."
      echo "On NixOS the OpenSSH daemon itself is declarative:"
      echo "  services.openssh.enable = true  (opens the firewall port automatically)"
      exit 0
      ;;
    *)
      echo "omarchy-setup-security-sshd: unknown option '$arg'. Try --help." >&2
      exit 2
      ;;
    esac
  done

  valid_key() {
    ssh-keygen -lf /dev/stdin <<<"$1" >/dev/null 2>&1
  }

  authorize_key() {
    local key="$1"

    if ! valid_key "$key"; then
      echo -e "\e[31mNot a valid SSH public key: $key\e[0m" >&2
      return 1
    fi

    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    touch "$AUTHORIZED_KEYS"
    chmod 600 "$AUTHORIZED_KEYS"

    if grep -qxF "$key" "$AUTHORIZED_KEYS"; then
      echo "Key already authorized: $(ssh-keygen -lf /dev/stdin <<<"$key")"
    else
      echo "$key" >>"$AUTHORIZED_KEYS"
      echo "Authorized key: $(ssh-keygen -lf /dev/stdin <<<"$key")"
    fi
  }

  authorize_keys_from_github() {
    local username keys added=0

    username=$(gum input --prompt "GitHub username> " --placeholder "dhh") || exit 1
    if [[ -z $username ]]; then
      echo -e "\e[31mNo GitHub username given.\e[0m" >&2
      exit 1
    fi

    echo "Fetching keys from https://github.com/$username.keys..."
    if ! keys=$(curl -fsSL "https://github.com/$username.keys") || [[ -z $keys ]]; then
      echo -e "\e[31mCould not fetch any SSH keys for GitHub user '$username'.\e[0m" >&2
      exit 1
    fi

    while IFS= read -r key; do
      [[ -z $key ]] && continue
      authorize_key "$key" && added=$((added + 1))
    done <<<"$keys"

    if (( added == 0 )); then
      echo -e "\e[31mNo valid SSH keys found for GitHub user '$username'.\e[0m" >&2
      exit 1
    fi
  }

  authorize_pasted_key() {
    local key

    key=$(gum input --prompt "Public key> " --placeholder "ssh-ed25519 AAAA... user@host") || exit 1
    if [[ -z $key ]]; then
      echo -e "\e[31mNo SSH key given.\e[0m" >&2
      exit 1
    fi

    authorize_key "$key" || exit 1
  }

  echo -e "\e[32mSetting up SSH server access with key-based authentication.\n\e[0m"

  # omarchy-nix: the daemon + firewall are declarative on NixOS.
  if systemctl is-enabled --quiet sshd 2>/dev/null; then
    echo "OpenSSH daemon: enabled (managed declaratively — disable via services.openssh.enable = false)."
  else
    echo "OpenSSH daemon: NOT enabled."
    echo "  Enable it in your flake config: services.openssh.enable = true"
    echo "  (NixOS opens the firewall port automatically; no firewall rules needed.)"
  fi

  echo
  if [[ -n $KEY ]]; then
    authorize_key "$KEY" || exit 1
  else
    case $(gum choose "Grab key from GitHub" "Paste key manually" --header "How would you like to add your SSH key?") in
    "Grab key from GitHub") authorize_keys_from_github ;;
    "Paste key manually") authorize_pasted_key ;;
    *) exit 1 ;;
    esac
  fi

  echo -e "\e[32m\nDone — your key is authorized.\e[0m"
  echo "You can now connect with: ssh $USER@$(hostname)"
  EOF
      chmod +x bin/omarchy-setup-security-sshd

      # omarchy-remove-security-sshd: keep the authorized_keys cleanup
      # prompt; disabling the daemon is a flake edit + rebuild.
      overwrite_upstream bin/omarchy-remove-security-sshd <<'EOF'
  #!/bin/bash
  # omarchy:summary=Remove authorized SSH keys (the sshd daemon is declarative on NixOS)
  # omarchy:requires-sudo=true

  set -e

  AUTHORIZED_KEYS="$HOME/.ssh/authorized_keys"

  echo -e "\e[32mRemoving SSH server access.\n\e[0m"

  # omarchy-nix: the daemon + firewall are declarative on NixOS.
  if systemctl is-enabled --quiet sshd 2>/dev/null; then
    echo "OpenSSH daemon: currently enabled (managed declaratively)."
    echo "  To disable it: services.openssh.enable = false in your flake config, then rebuild."
  else
    echo "OpenSSH daemon: not enabled."
  fi

  if [[ -s $AUTHORIZED_KEYS ]]; then
    echo
    if gum confirm "Also remove all authorized SSH keys ($AUTHORIZED_KEYS)?"; then
      rm -f "$AUTHORIZED_KEYS"
      echo "Authorized keys removed."
    else
      echo "Keeping authorized keys."
    fi
  fi

  echo -e "\e[32m\nDone.\e[0m"
  EOF
      chmod +x bin/omarchy-remove-security-sshd

      # omarchy-remove-dev-env: mise/rustup/opam arms are user-level (kept).
      # Upstream uses bare sudo/rm now; substitute /run/wrappers/bin/sudo if present.
      substituteInPlace bin/omarchy-remove-dev-env \
        --replace-quiet '/usr/bin/sudo' '/run/wrappers/bin/sudo' \
        --replace-quiet '/usr/bin/rm' '${coreutils}/bin/rm'

      # omarchy-remove-launcher-entry: on NixOS a .desktop outside $HOME
      # belongs to a system package — point at omarchy-nix-remove instead of
      # the pacman owner probe + pacman -Rns branch.
      substituteInPlace bin/omarchy-remove-launcher-entry \
        --replace-fail 'if package_name="$(pacman -Qqo -- "$desktop_file" 2>/dev/null | head -1)" && [[ -n $package_name ]]; then' \
                       'if [[ $desktop_file == /nix/store/* || $desktop_file == /run/current-system/* ]]; then' \
        --replace-fail "  quoted_package=\"\$(printf '%q' \"\$package_name\")\"" \
                       "  # (pacman owner probe removed)" \
        --replace-fail "  quoted_display=\"\$(printf '%q' \"\$display_name\")\"" \
                       "  # (pacman uninstall branch removed)" \
        --replace-fail '  uninstall_in_terminal "echo Uninstalling $quoted_display...; sudo pacman -Rns $quoted_package"' \
                       '  echo "NixOS: $display_name is a system package — remove it with omarchy-nix-remove (Menu -> Remove) or from your flake config." >&2; exit 1'

      # omarchy-version: print the package version from the store path; the
      # pacman -Q fallback is gone (no Arch package database on NixOS).
      overwrite_upstream bin/omarchy-version <<'EOF'
  #!/bin/bash
  # omarchy:summary=Print the installed Omarchy version

  omarchy_path=''${OMARCHY_PATH:-/usr/share/omarchy}
  omarchy_path=''${omarchy_path%/}

  # omarchy-nix: the session variable is the generation-independent stable
  # system-profile path (see the module); resolve it to the ACTIVE store
  # path so the package-version branch below matches. A dev checkout
  # (anything else) keeps falling through to the dev report.
  if [[ $omarchy_path == /run/current-system/sw/* ]]; then
    omarchy_path=$(readlink -f "$omarchy_path")
  fi

  # omarchy-nix: the package version lives in the store path
  # (/nix/store/<hash>-omarchy-<version>/share/omarchy).
  if [[ $omarchy_path == /nix/store/* ]]; then
    pkg_dir=''${omarchy_path%/share/omarchy}
    pkg_name=''${pkg_dir##*/}
    echo "''${pkg_name#*-omarchy-}"
    exit 0
  fi

  if [[ $omarchy_path != "/usr/share/omarchy" ]]; then
    hash=$(git -C "$omarchy_path" rev-parse --short HEAD 2>/dev/null || true)

    if [[ -n $hash ]]; then
      echo "dev ($hash)"
    else
      echo "dev"
    fi

    exit 0
  fi

  echo "unknown (no Arch package database on NixOS)" >&2
  exit 1
  EOF
      chmod +x bin/omarchy-version

      # omarchy-update-restart: generation-based reboot decision
      # (upstream probes kernel files with pacman -Qo, which on NixOS
      # would report "kernel updated" after EVERY update). omarchy update
      # rebuilds with `boot` by default, which moves only the system
      # profile, so a profile that differs from /run/current-system means
      # the update is installed but not active yet; after a `switch` only
      # a kernel change (booted vs current) needs the reboot. Keeps
      # upstream's phase split: omarchy-update restarts services while it
      # still holds sudo, then offers the reboot after releasing it.
      overwrite_upstream bin/omarchy-update-restart <<'EOF'
  #!/bin/bash
  # omarchy:summary=Prompt for required reboot or service restarts after updates

  # omarchy:args=[--services-only|--reboot-only]

  mode="''${1:-all}"
  case "$mode" in
    all|--services-only|--reboot-only) ;;
    *) echo "Unknown restart phase: $mode" >&2; exit 2 ;;
  esac

  echo
  confirm_reboot() {
    if [[ ''${OMARCHY_UPDATE_UNATTENDED:-0} == "1" ]]; then
      echo "$1 Run omarchy-system reboot when ready."
    elif gum confirm "$1"; then
      omarchy-system reboot
      exit 0
    fi
  }

  if [[ $mode != "--services-only" ]]; then
    # omarchy-nix: generation-based checks (no pacman). The OMARCHY_NIX_*
    # path overrides exist for checks.omarchy-update-flow only.
    booted="''${OMARCHY_NIX_BOOTED_SYSTEM:-/run/booted-system}"
    current="''${OMARCHY_NIX_CURRENT_SYSTEM:-/run/current-system}"
    profile="''${OMARCHY_NIX_SYSTEM_PROFILE:-/nix/var/nix/profiles/system}"

    # `nixos-rebuild boot` (omarchy update's default) only moves the
    # system profile; /run/current-system, and with it OMARCHY_PATH, stays
    # on the running generation until the reboot — so the migrations this
    # update just ran were the running generation's, and the new
    # generation's run at the first login after the reboot (the
    # omarchy-migrate user unit). `switch` moves both; then only a kernel
    # change still needs the reboot.
    generation_pending=false
    kernel_updated=false

    if [[ -e $profile && -e $current ]] &&
      [[ $(readlink -f "$profile") != "$(readlink -f "$current")" ]]; then
      generation_pending=true
    elif [[ -e $booted/kernel && -e $current/kernel ]] &&
      [[ $(readlink -f "$booted/kernel") != "$(readlink -f "$current/kernel")" ]]; then
      kernel_updated=true
    fi

    if [[ $generation_pending == "true" ]]; then
      echo "The update installed a new system generation; it is not active until you reboot."
      echo "Until then this session, including the migrations that just ran, uses the previous generation; the new generation's migrations run at the first login after the reboot."
      confirm_reboot "Reboot now to activate the new system generation?"
    elif [[ $kernel_updated == "true" ]]; then
      confirm_reboot "Linux kernel has been updated. Reboot?"
    elif [[ -f $HOME/.local/state/omarchy/reboot-required ]]; then
      confirm_reboot "Updates require reboot. Ready?"
    fi

    # Upstream also offers a reboot when the running Hyprland's binary
    # shows up as "(deleted)" (pacman replaced it). That cannot happen on
    # NixOS: an update lands Hyprland in a new store path and the running
    # binary's path stays valid (the garbage collector treats running
    # executables as roots), so the probe is dropped; a boot-mode update
    # is covered by the generation prompt above.
  fi

  if [[ $mode != "--reboot-only" ]]; then
    for file in "$HOME"/.local/state/omarchy/restart-*-required; do
      if [[ -f $file ]]; then
        filename=$(basename "$file")
        service=$(echo "$filename" | sed 's/restart-\(.*\)-required/\1/')
        echo "Restarting $service"
        omarchy-state clear "$filename"
        omarchy-restart-"$service"
      fi
    done
  fi
  EOF
      chmod +x bin/omarchy-update-restart

      # omarchy-debug / omarchy-upload-log: read-only diagnostics; replace
      # the pacman -Q probes with NixOS-native equivalents.
      substituteInPlace bin/omarchy-debug \
        --replace-fail 'Omarchy Package: $(pacman -Q omarchy-dev 2>/dev/null || pacman -Q omarchy 2>/dev/null || echo "unknown")' \
                       'Omarchy Package: $(omarchy-version 2>/dev/null || echo "unknown")' \
        --replace-fail "\$({ expac -S '%n %v (%r)' \$(pacman -Qqe) 2>/dev/null; comm -13 <(pacman -Sql | sort) <(pacman -Qqe | sort) | xargs -r expac -Q '%n %v (AUR)'; } | sort)" \
                       "\$(ls /run/current-system/sw/bin 2>/dev/null | sort || echo unavailable)"

      substituteInPlace bin/omarchy-upload-log \
        --replace-fail 'echo "INSTALLED PACKAGES (pacman -Q)"' \
                       'echo "INSTALLED PACKAGES (/run/current-system/sw/bin)"' \
        --replace-fail 'pacman -Q 2>/dev/null || echo "Failed to get package list"' \
                       'ls /run/current-system/sw/bin 2>/dev/null | sort || echo "Failed to get package list"'

      # omarchy-theme-set-browser: browser accent-color policy files live
      # under /etc (module-owned on NixOS). Silent no-op — omarchy-theme-set
      # calls it on every theme change, so it must not print a stub note.
      overwrite_upstream bin/omarchy-theme-set-browser <<'EOF'
  #!/bin/bash
  # omarchy:summary=Apply the current theme color to Chromium, Chrome, Edge, and Brave
  # omarchy:hidden=true
  #
  # omarchy-nix: upstream writes managed-policy color.json files
  # under browser policy dirs in /etc — on NixOS those are owned by the
  # module system (programs.chromium.policies / environment.etc), so runtime
  # policy writes are impossible and the browser accent color does not
  # follow the theme. Silent no-op: called by omarchy-theme-set.
  exit 0
  EOF
      chmod +x bin/omarchy-theme-set-browser

      # omarchy-theme-set-browser-policy (v4.0.1): the privileged half of
      # the browser-accent flow — writes color.json under /etc/*/policies/
      # via the etc/sudoers.d/omarchy-theme-browser grant. Its only caller
      # is omarchy-theme-set-browser, which this port already stubs to a
      # no-op (policy dirs are module-owned on NixOS), so the helper is
      # unreachable; stub it the same way rather than shipping a sudo
      # helper that writes paths the module owns.
      overwrite_upstream bin/omarchy-theme-set-browser-policy <<'EOF'
  #!/bin/bash
  # omarchy:summary=Write the theme accent color into browser managed-policy files
  # omarchy:hidden=true
  #
  # omarchy-nix: browser policy directories under /etc are owned by the
  # module system (programs.chromium.policies / environment.etc); runtime
  # policy writes are impossible and the browser accent color does not
  # follow the theme. Unreachable: omarchy-theme-set-browser is a no-op.
  exit 0
  EOF
      chmod +x bin/omarchy-theme-set-browser-policy

      # omarchy-install-dev-env: no patch needed since the 2026-09-16
      # upstream rework — install_php is now pure mise + Composer
      # (github:nunomaduro/static-php-builds), all under $HOME. The old
      # /etc/php/php.ini + xdebug.ini mutation block (deleted here with
      # fail-closed anchors until this bump) no longer exists upstream.

      # Menu: delete entries whose only implementation is an Arch
      # system mutation (the scripts behind them are stubbed above; ids are
      # manifest-driven). sed-line deletion is glyph-safe (upstream icons are
      # multibyte); the grep guard fails the build when upstream renames an
      # entry, i.e. this patch is stale.
      for id in ${lib.concatStringsSep " " runtimeManifest.hiddenMenuIds}; do
        grep -q "^  \"$id\":" default/omarchy/omarchy-menu.jsonc ||
          { echo "omarchy-menu.jsonc: expected entry missing (stale patch): $id"; exit 1; }
        sed -i "/^  \"$id\":/d" default/omarchy/omarchy-menu.jsonc
      done

      # Xbox controllers get a real NixOS implementation instead: the
      # hardware.xpadneo catalog feature (B19 rewire machinery).
      substituteInPlace default/omarchy/omarchy-menu.jsonc \
        --replace-fail " && omarchy-apply-bluetooth-privacy --check" "" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-xbox-controllers" \
                       "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.gaming.xbox-controllers'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-gaming-xbox-controllers" \
                       "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.gaming.xbox-controllers'"

      # Presence guards: consult nix-catalog.json — present
      # when the entry is in omarchy-packages.json OR a declared binary is
      # on PATH (installed by hand in the consumer config). Unknown names
      # fall back to a plain command -v probe. Conditional pacman install
      # paths in upstream scripts still route into the declarative stubs: the
      # scripts call omarchy-pkg-missing (kept: always exit 0) to proceed.
      overwrite_upstream bin/omarchy-pkg-present <<'EOF'
  #!/bin/bash
  # omarchy-nix: presence probe for menu `when:` guards.
  # Exit 0 when the entry is managed (in omarchy-packages.json) or its binary
  # is on PATH; exit 1 otherwise.
  set -u

  name="''${1:-}"
  [[ -n $name ]] || exit 1

  OMARCHY_PATH="''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}"
  catalog="$OMARCHY_PATH/nix-catalog.json"
  [[ -f $catalog ]] || { command -v "$name" >/dev/null 2>&1; exit $?; }

  # Shared OMARCHY_NIX_FLAKE resolver — presence checks observe
  # the same JSON location that add/remove/update mutate. An invalid
  # explicit value fails closed: diagnostics on stderr, never a fallback to
  # another checkout (the binary probe below is unchanged).
  source "$(dirname "''${BASH_SOURCE[0]}")/omarchy-nix-pkglib"

  resolve_json() {
    local d rc=0
    d=$(resolve_flake_dir) || rc=$?
    ((rc == 0)) || return 1
    [[ -f $d/omarchy-packages.json ]] || return 1
    printf '%s\n' "$d/omarchy-packages.json"
  }

  if [[ $name == "--resolve-flake" ]]; then
    # Internal: emit the resolved consumer flake dir so a guard-batch
    # prelude (MenuModel.js) can export OMARCHY_NIX_FLAKE once for the
    # whole batch instead of every probe call re-running discovery (a
    # nix eval per candidate). Whether omarchy-packages.json exists yet
    # does not matter: before the first install every catalog probe
    # would otherwise resolve again.
    resolve_flake_dir
    exit
  fi

  entry=$(jq -c --arg a "$name" '[.entries | to_entries[] | select(.value.arch == $a) | .value] | first // empty' "$catalog" 2>/dev/null || true)

  if [[ -n $entry ]]; then
    json_path=$(resolve_json || true)
    if [[ -n ''${json_path:-} ]]; then
      while read -r p; do
        [[ -n $p ]] || continue
        jq -e --arg p "$p" '.packages // [] | index($p)' "$json_path" >/dev/null 2>&1 && exit 0
      done < <(jq -r '.pkgs // [] | .[]' <<<"$entry")
      f=$(jq -r '.feature // ""' <<<"$entry")
      if [[ -n $f ]] && jq -e --arg f "$f" '.features // [] | index($f)' "$json_path" >/dev/null 2>&1; then
        exit 0
      fi
    fi
    while read -r b; do
      [[ -n $b ]] && command -v "$b" >/dev/null 2>&1 && exit 0
    done < <(jq -r '.binaries // [] | .[]' <<<"$entry")
    exit 1
  fi

  # Alias entries (arch names that only need a binary probe, e.g. voxtype-bin).
  alias_bins=$(jq -r --arg a "$name" '.aliases[$a].binaries // [] | .[]' "$catalog" 2>/dev/null || true)
  if [[ -n $alias_bins ]]; then
    while read -r b; do
      [[ -n $b ]] && command -v "$b" >/dev/null 2>&1 && exit 0
    done <<<"$alias_bins"
    exit 1
  fi

  # Fallback: treat the argument as a plain binary name.
  command -v "$name" >/dev/null 2>&1
  EOF
      chmod +x bin/omarchy-pkg-present

      # Nix CLI packages take mise's place. Keep account dispatch in its
      # own PATH directory so presence probes can ignore dispatchers and
      # provider resolution cannot recurse into the same wrapper.
      cat > bin/omarchy-nix-provider-path <<'EOF'
  #!/bin/bash
  omarchy_nix_provider_path() {
    local wrapper_real dir remaining="$PATH" result="" separator="" count=0
    wrapper_real=$(realpath -m -- "''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}/agent-wrappers")
    while :; do
      dir="''${remaining%%:*}"
      if [[ $(realpath -m -- "''${dir:-.}") != "$wrapper_real" ]]; then
        result+="$separator$dir"
        separator=:
        count=$((count + 1))
      fi
      [[ $remaining == *:* ]] || break
      remaining="''${remaining#*:}"
    done
    # An empty PATH searches the current directory. Preserve that only
    # when it was an actual entry, never when all wrappers were removed.
    ((count > 0)) || result=/nonexistent/omarchy-provider-path
    printf '%s\n' "$result"
  }
  EOF
      chmod +x bin/omarchy-nix-provider-path
      for target in bin/omarchy-pkg-present bin/omarchy-cmd-missing bin/omarchy-cmd-present; do
        sed -i '/^#!/a source "$(dirname "''${BASH_SOURCE[0]}")/omarchy-nix-provider-path"\nexport PATH="$(omarchy_nix_provider_path)"' "$target"
      done
      substituteInPlace bin/omarchy-agent-account-exec \
        --replace-fail 'dispatchers="$HOME/.local/state/omarchy/agent-accounts/bin"' \
          $'source "$(dirname "''${BASH_SOURCE[0]}")/omarchy-nix-provider-path"\nexport PATH="$(omarchy_nix_provider_path)"\ndispatchers="''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}/agent-wrappers"' \
        --replace-fail 'if ! read -r agent_binary < <(type -aP "$provider" | grep -vF /omarchy/agent-accounts/bin/); then' \
          'if ! read -r agent_binary < <(type -aP "$provider" | grep -vF /agent-wrappers/); then' \
        --replace-fail $'  rm -f "$dispatchers/$provider"\n  echo "$provider: command not found" >&2' \
          '  echo "$provider is not installed. Use omarchy-nix-add install.ai.$provider and rebuild." >&2'
      mkdir -p agent-wrappers
      for provider in claude codex grok; do
        cat > "agent-wrappers/$provider" <<EOF
  #!/bin/bash
  exec "\''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}/bin/omarchy-agent-account-exec" $provider "\$@"
  EOF
        chmod +x "agent-wrappers/$provider"
      done

      substituteInPlace bin/omarchy-agent-account-add \
        --replace-fail 'install_cli omarchy-install-ai-cli "$harness" || fail "$(omarchy-i18n agents.installCliFailed "$name")"' \
          'fail "$name is not installed. Install it from Install > AI, then add the account again."' \
        --replace-fail '#!/bin/bash\nexec omarchy-launch-browser --private "$1"' \
          '#!${bash}/bin/bash\nexec omarchy-launch-browser --private "$1"'

      substituteInPlace bin/omarchy-agent \
        --replace-fail 'if [[ $check_only != "true" ]] && omarchy-cmd-missing "$agent" && ! { [[ $agent == "openclaw" ]] && omarchy-pkg-present openclaw; }; then' \
          'if [[ $check_only != "true" ]] && omarchy-cmd-missing "$agent"; then'

      # Omarchy's global mise defaults are replaced by the Nix catalog.
      # A successful declares probe would incorrectly enable lazy installs.
      overwrite_upstream bin/omarchy-mise-default-tools <<'EOF'
  #!/bin/bash
  # omarchy:summary=Probe defaults supplied by the Nix package catalog
  # omarchy:args=<list|declares tool|disable|enable>
  # omarchy:hidden=true
  set -euo pipefail
  case "''${1:-}" in
    list | enable | disable) exit 0 ;;
    declares) exit 1 ;;
    *) echo "Usage: omarchy-mise-default-tools <list|declares <tool>|disable|enable>" >&2; exit 1 ;;
  esac
  EOF
      chmod +x bin/omarchy-mise-default-tools

      # OpenClaw's new private, self-updating Node copy is an Arch
      # packaging path. The catalog already owns its Nix CLI package.
      overwrite_upstream bin/omarchy-install-openclaw-cli <<'EOF'
  #!/bin/bash
  # omarchy:summary=Ensure the Nix-managed OpenClaw CLI is installed
  # omarchy:args=<--check|--now>
  set -euo pipefail
  installed() {
    omarchy-cmd-present openclaw && timeout 30 openclaw --version >/dev/null 2>&1
  }
  case "''${1:-}" in
    --check) installed ;;
    --now)
      installed || omarchy-nix-add install.ai.openclaw
      installed
      ;;
    *) echo "Usage: omarchy-install-openclaw-cli <--check|--now>" >&2; exit 1 ;;
  esac
  EOF
      chmod +x bin/omarchy-install-openclaw-cli

      overwrite_upstream bin/omarchy-sudo-passwordless <<'EOF'
  #!/bin/bash
  # Omarchy's temporary sudo grant is replaced by declarative NixOS policy.
  # The bar probes that temporary grant, not cached sudo access.
  [[ ''${1:-} == --active ]] && exit 3
  echo "Sudo policy is declarative: set security.sudo.wheelNeedsPassword = false (or security.sudo.extraRules) in your flake config and rebuild."
  [[ ''${1:-} != --disable ]]
  EOF
      chmod +x bin/omarchy-sudo-passwordless

      # Fresh users get the upstream default dictation backend. Existing
      # users keep their choice and can initialize it from Setup -> Defaults.
      # omarchy-nix: the vendored setup-user is NOT run at first-run. Two of
      # its steps are toxic here at 33783b1: linking the panel into the
      # watched ~/.config/omarchy/plugins mid-session, and the forced
      # `omarchy-shell shell rescanPlugins` — both make the shell's plugin
      # registry reload, which permanently destroys the lazily loaded
      # panels (menu/dock/notifications never map again; measured in
      # checks.omarchy-ux). The HM module pre-seeds the panel link before
      # the session starts, and this step runs the remaining idempotent
      # user-scope subset of setup-user (launcher + app links, the
      # preferences seed that unbinds Right Alt, daemon enable + readiness,
      # the superwhisper:// scheme default, agent skill links, the fcitx5
      # addon pickup and the bar-widget placement — a shell.json config
      # write, the safe reload path, which also instantiates the panel's
      # IPC target).
      mkdir -p install/user/first-run
      cat > install/user/first-run/dictation-superwhisper.sh <<'EOF'
  set -e
  if omarchy-pkg-present superwhisper-bin; then
    backend_config="''${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/defaults/dictation"
    if [[ ! -e $backend_config && ! -L $backend_config ]]; then
      mkdir -p "''${backend_config%/*}"
      temporary=$(mktemp "$backend_config.XXXXXX")
      printf '%s\n' superwhisper > "$temporary"
      mv -n "$temporary" "$backend_config"
      rm -f "$temporary"
    fi
    if [[ $(omarchy-default-dictation) == superwhisper ]]; then
      config_home="''${XDG_CONFIG_HOME:-$HOME/.config}"
      data_home="''${XDG_DATA_HOME:-$HOME/.local/share}"
      sw=/run/current-system/sw

      [[ -e $HOME/.local/bin/superwhisper || -L $HOME/.local/bin/superwhisper ]] || {
        mkdir -p "$HOME/.local/bin"
        ln -s "$sw/bin/superwhisper" "$HOME/.local/bin/superwhisper"
      }
      [[ -L $data_home/superwhisper/app/current ]] || {
        mkdir -p "$data_home/superwhisper/app"
        ln -s "$sw/share/superwhisper/app" "$data_home/superwhisper/app/current"
      }
      preferences="$config_home/superwhisper/preferences.json"
      if [[ ! -e $preferences ]]; then
        mkdir -p "''${preferences%/*}"
        (umask 077; printf '%s\n' '{"toggleRecordingShortcut":"Alt+Space","pushToTalkShortcut":"","cancelRecordingShortcut":"Escape"}' >"$preferences")
      fi
      systemctl --user enable --now superwhisper.service
      systemctl --user restart superwhisper.service
      ready=false
      for (( attempt = 0; attempt < 50; attempt++ )); do
        if superwhisper status >/dev/null 2>&1; then
          ready=true
          break
        fi
        sleep 0.1
      done
      if [[ $ready != "true" ]]; then
        echo "Superwhisper did not become ready. Check systemctl --user status superwhisper.service." >&2
        exit 1
      fi
      xdg-mime default superwhisper-url.desktop x-scheme-handler/superwhisper
      mkdir -p "$config_home/omarchy/plugins" "$HOME/.agents/skills"
      panel="$config_home/omarchy/plugins/superwhisper-panel"
      if [[ ! -e $panel && ! -L $panel ]]; then
        ln -s "$sw/share/superwhisper/app/assets/omarchy-plugin/superwhisper-panel" "$panel"
      fi
      ln -sfn "$sw/share/superwhisper/app/assets/agent-skill/superwhisper" "$HOME/.agents/skills/superwhisper"
      for agent in .claude .codex .pi/agent; do
        if [[ -d $HOME/$agent ]]; then
          mkdir -p "$HOME/$agent/skills"
          ln -sfn "$sw/share/superwhisper/app/assets/agent-skill/superwhisper" "$HOME/$agent/skills/superwhisper"
        fi
      done
      if systemctl --user -q is-active omarchy-fcitx5.service; then
        systemctl --user restart omarchy-fcitx5.service
      fi
      # Place the bar widget (a shell.json config write — the safe reload
      # path). The panel is registered from the startup scan when
      # pre-seeded; placing it here instantiates the component and its IPC
      # target. Bounded like upstream's setup-user.
      for (( attempt = 0; attempt < 50; attempt++ )); do
        placement=$(omarchy-shell shell putBarWidget superwhisper.panel '{"'section'":"right"}' 2>/dev/null) || placement=""
        if [[ $placement == "ok" || -z $placement ]]; then
          break
        fi
        sleep 0.1
      done
    fi
  fi
  EOF
      substituteInPlace bin/omarchy-provision-first-run \
        --replace-fail 'run_first_run_step "set GNOME theme" \' \
          $'run_first_run_step "initialize default dictation" \\\n  bash "$OMARCHY_PATH/install/user/first-run/dictation-superwhisper.sh"\nrun_first_run_step "set GNOME theme" \\'

      # Keep the app-scaffolding guide out of user agents, and avoid clobbering
      # existing or HM-linked XDG dirs and MIME defaults on multi-DE setups
      # (no-link: upstream provision-user assumes single-DE Arch without Home Manager).
      substituteInPlace bin/omarchy-agent-skills-link \
        --replace-fail '    skill=''${skill%/}' \
          $'    skill=''${skill%/}\n    [[ ''${skill##*/} == omarchy-app || ''${skill##*/} == omarchy-make-app ]] && continue'
      substituteInPlace bin/omarchy-provision-user \
        --replace-fail $'xdg-user-dirs-update --set TEMPLATES "$HOME"\nxdg-user-dirs-update --set PUBLICSHARE "$HOME"\nxdg-user-dirs-update --set DESKTOP "$HOME"' \
          $'userdirs="''${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs"\n# HM-owned store link: --set replaces it with a file and HM activation then fails.\nhm_userdirs=0\nif [[ -L $userdirs && $(readlink "$userdirs") == /nix/store/* ]]; then hm_userdirs=1; fi\nfor d in TEMPLATES:Templates PUBLICSHARE:Public DESKTOP:Desktop; do\n  if [[ $hm_userdirs == 0 ]] && ! grep -q "^XDG_''${d%%:*}_DIR=" "$userdirs" 2>/dev/null; then\n    xdg-user-dirs-update --set "''${d%%:*}" "$HOME"\n    rmdir "$HOME/''${d#*:}" 2>/dev/null || true\n  fi\ndone' \
        --replace-fail '  grep -q "^XDG_''${dir%%:*}_DIR=" "''${XDG_CONFIG_HOME:-$HOME/.config}/user-dirs.dirs" 2>/dev/null ||' \
          '  [[ $hm_userdirs == 1 ]] || grep -q "^XDG_''${dir%%:*}_DIR=" "$userdirs" 2>/dev/null ||' \
        --replace-fail 'rmdir ~/Templates ~/Public ~/Desktop 2>/dev/null || true' ':' \
        --replace-fail $'XDG_CURRENT_DESKTOP= xdg-mime default google-chrome.desktop \\\n  text/html x-scheme-handler/http x-scheme-handler/https x-scheme-handler/about x-scheme-handler/unknown' \
          $'mimeapps="''${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"\nlegacy_mimeapps="''${XDG_DATA_HOME:-$HOME/.local/share}/applications/mimeapps.list"\nif [[ ! -L $mimeapps || $(readlink "$mimeapps") != /nix/store/* ]]; then\n  if omarchy-pkg-present google-chrome && ! grep -qE "^(x-scheme-handler/http|text/html)=" "$mimeapps" 2>/dev/null && ! grep -qE "^(x-scheme-handler/http|text/html)=" "$legacy_mimeapps" 2>/dev/null; then\n    XDG_CURRENT_DESKTOP= xdg-mime default google-chrome.desktop \\\n      text/html x-scheme-handler/http x-scheme-handler/https x-scheme-handler/about x-scheme-handler/unknown\n  fi\nfi'
      substituteInPlace migrations/1787843905.sh \
        --replace-fail '  name=''${name##*/}' \
          $'  name=''${name##*/}\n  [[ $name == omarchy-app || $name == omarchy-make-app ]] && continue'

      overwrite_upstream bin/omarchy-pkg-missing <<'EOF'
  #!/bin/bash
  # omarchy-nix: always report "missing" so pkg-add stubs run (and print).
  exit 0
  EOF
      chmod +x bin/omarchy-pkg-missing

      # Channel query used by the Update → Channel menu checkmarks.
      overwrite_upstream bin/omarchy-channel-current <<'EOF'
  #!/bin/bash
  # omarchy-nix: no pacman channel; report a stable label for the UI.
  echo nixos
  exit 0
  EOF
      chmod +x bin/omarchy-channel-current

      # Update-available drives the shell status indicator. Delegate to
      # OMARCHY_NIX_UPDATE_AVAILABLE_CMD when configured; otherwise exit 1 so
      # the bar clears any stale indicator.
      overwrite_upstream bin/omarchy-update-available <<'EOF'
  #!/bin/bash
  # omarchy-nix: optional consumer update probe (omarchy.commands.updateAvailable).
  if [[ -n ''${OMARCHY_NIX_UPDATE_AVAILABLE_CMD:-} ]]; then
    exec bash -lc "$OMARCHY_NIX_UPDATE_AVAILABLE_CMD"
  fi
  if [[ -t 1 || ''${1:-} == "-v" || ''${1:-} == "--verbose" ]]; then
    echo "NixOS: omarchy-update-available has no pacman probe."
    echo "Use Update → Omarchy (omarchy-update) to flake-update + rebuild,"
    echo "or set omarchy.commands.updateAvailable in your NixOS configuration."
  fi
  exit 1
  EOF
      chmod +x bin/omarchy-update-available

      # Point the failure trap at the full log (issue #55): the
      # presentation window closes on any key (omarchy-show-done), so the
      # error text vanishes with it. omarchy-update already tees everything
      # through `script` into /tmp/omarchy-update.log — say so in the trap
      # message and closing the window stops being destructive.
      substituteInPlace bin/omarchy-update \
        --replace-fail \
          '$(omarchy-i18n update.failedReview)\n\n$(omarchy-i18n update.failedHelp' \
          '$(omarchy-i18n update.failedReview)\n\nFull log: /tmp/omarchy-update.log\n\n$(omarchy-i18n update.failedHelp'

      # Upstream requires a canonical OMARCHY_PATH that literally contains
      # the entrypoint. The module's value is the stable system-profile
      # path /run/current-system/sw/share/omarchy (a root-owned symlink
      # chain into the store, never canonical), so canonicalise instead:
      # the root must resolve into /nix/store, the command must be the
      # entrypoint inside that resolved root, and the value itself must be
      # canonical or exactly the system-profile path. That keeps the
      # check's point (the selected root supplies the code that runs) and
      # refuses a directory of symlinks to the real scripts as well as a
      # user-owned link to the store that could be re-pointed afterwards.
      substituteInPlace bin/omarchy-security-functions \
        --replace-fail \
          $'  if [[ ''${OMARCHY_PATH:-} != /* || $(/usr/bin/realpath -e -- "$OMARCHY_PATH") != "$OMARCHY_PATH" ]] ||\n    ! { [[ $command_source == "$OMARCHY_PATH/bin/$command_name" ]] ||' \
          $'  local omarchy_root\n  if [[ ''${OMARCHY_PATH:-} != /* ]] ||\n    ! omarchy_root=$(/usr/bin/realpath -e -- "$OMARCHY_PATH") ||\n    [[ $omarchy_root != /nix/store/* ]] ||\n    [[ $OMARCHY_PATH != "$omarchy_root" && $OMARCHY_PATH != /run/current-system/sw/share/omarchy ]] ||\n    ! { [[ $command_source == "$omarchy_root/bin/$command_name" ]] ||'
      for f in \
        bin/omarchy-security-functions \
        bin/omarchy-update-stay-awake
      do
        # Pin the interpreter the startup check compares against. sed
        # matches nothing silently, so verify: an unpinned entrypoint would
        # get patchShebangs' bash and refuse to start at runtime. (The
        # sourced library keeps its plain #!/bin/bash.)
        sed -i '1s|^#!/bin/bash -p$|#!${bash}/bin/bash -p|' "$f"
        if [[ $f != bin/omarchy-security-functions && $(head -n1 "$f") != "#!${bash}/bin/bash -p" ]]; then
          echo "omarchy-nix: interpreter pin did not apply (upstream shebang changed?): $f" >&2
          exit 1
        fi
        for tool in $(grep -o '/usr/bin/[a-z][a-z-]*' "$f" | sort -u); do
          name=''${tool#/usr/bin/}
          case "$name" in
            sudo | pkexec) dir=/run/wrappers/bin ;;
            bash) dir=${bash}/bin ;;
            systemd-inhibit) dir=${systemd}/bin ;;
            setpriv | flock) dir=${util-linux}/bin ;;
            grep) dir=${gnugrep}/bin ;;
            chmod | dirname | env | id | install | mktemp | mv | od | readlink | realpath | rm | sleep | stat | tr | true)
              dir=${coreutils}/bin ;;
            *)
              echo "omarchy-nix: unmapped $tool in $f" >&2
              exit 1
              ;;
          esac
          sed -i "s|$tool\b|$dir/$name|g" "$f"
        done
      done

      # Snapshot: snapper/limine are Arch. Exit 0 with a note so
      # `omarchy-snapshot create || (($? == 127))` in omarchy-update
      # continues (exit 0 also satisfies the || chain).
      overwrite_upstream bin/omarchy-snapshot <<'EOF'
  #!/bin/bash
  # omarchy-nix: snapper/limine snapshots are Arch-only.

  COMMAND="''${1:-}"

  if [[ -z $COMMAND ]]; then
    echo "Usage: omarchy-snapshot <create|restore>" >&2
    exit 1
  fi

  case "$COMMAND" in
  create)
    echo -e "\e[33mNixOS: skipping snapper snapshot.\e[0m"
    echo "NixOS rollbacks use boot generations:"
    echo "  sudo nixos-rebuild list-generations"
    echo "  (or pick a previous generation at the boot menu)"
    echo
    exit 0
    ;;
  restore)
    echo "NixOS: use 'sudo nixos-rebuild list-generations' / boot menu to roll back."
    exit 0
    ;;
  *)
    echo "Usage: omarchy-snapshot <create|restore>" >&2
    exit 1
    ;;
  esac
  EOF
      chmod +x bin/omarchy-snapshot

      # Package-refresh core of omarchy-update: NixOS-native flake update +
      # nixos-rebuild. Resolve the consumer flake, then refresh inputs and
      # switch. DRY-RUN and rebuild-cmd env vars support tests.
      overwrite_upstream bin/omarchy-update-system-pkgs <<'EOF'
  #!/bin/bash
  # omarchy-nix: NixOS-native system package refresh.

  set -e

  # Shared OMARCHY_NIX_FLAKE resolver: accepts a flake
  # directory or the flake.nix file itself; an explicit-but-invalid value
  # fails closed instead of falling back to another checkout.
  source "$(dirname "''${BASH_SOURCE[0]}")/omarchy-nix-pkglib"

  echo -e "\e[32m\nUpdate system (NixOS)\e[0m"

  if [[ -n ''${OMARCHY_NIX_UPDATE_CMD:-} ]]; then
    flake_rc=0
    hook_flake=$(resolve_flake_dir) || flake_rc=$?
    if ((flake_rc == 2)); then
      echo -e "\e[31mInvalid OMARCHY_NIX_FLAKE (see above) — fix or unset it.\e[0m" >&2
      exit 1
    fi
    [[ $flake_rc == 0 && -n $hook_flake ]] || hook_flake=""
    if [[ ''${OMARCHY_NIX_UPDATE_DRY_RUN:-} == 1 ]]; then
      printf 'DRY-RUN: bash -lc %q (OMARCHY_NIX_FLAKE=%q)\n' "$OMARCHY_NIX_UPDATE_CMD" "$hook_flake"
    else
      hook_rc=0
      bash -lc '[[ -z $1 ]] || export OMARCHY_NIX_FLAKE="$1"; eval "$2"' bash "$hook_flake" "$OMARCHY_NIX_UPDATE_CMD" || hook_rc=$?
      if command -v omarchy-shell >/dev/null 2>&1; then
        omarchy-shell nixos.system refresh >/dev/null 2>&1 || true
      fi
      if ((hook_rc != 0)); then
        echo -e "\e[31momarchy.commands.update failed (exit $hook_rc)\e[0m" >&2
        exit "$hook_rc"
      fi
    fi
    echo
    exit 0
  fi

  rc=0
  flake_dir=$(resolve_flake_dir) || rc=$?
  if ((rc == 2)); then
    echo -e "\e[31mInvalid OMARCHY_NIX_FLAKE (see above) — fix or unset it.\e[0m" >&2
    exit 1
  elif ((rc != 0)); then
    cat <<'MSG'
  NixOS: no consumer flake found for omarchy-update.

  Set OMARCHY_NIX_FLAKE to your config flake directory (or its flake.nix
  file), or place a flake providing nixosConfigurations for this host at:
    ~/omarchy-nix/
    ~/Projects/omarchy-nix/
    /etc/nixos/

  Packages and the system are declarative on NixOS — manage them in your flake
  and run nixos-rebuild switch there. Skipping package refresh.
  MSG
    exit 0
  fi

  echo "Using flake: $flake_dir"

  # The same per-flake lock omarchy-nix-add/remove hold through their
  # rebuild: a menu install must not interleave with this flake update +
  # rebuild (each would rebuild the other's half-written state).
  flake_lock "$flake_dir"

  run_or_print() {
    if [[ ''${OMARCHY_NIX_UPDATE_DRY_RUN:-} == 1 ]]; then
      printf 'DRY-RUN:'
      printf ' %q' "$@"
      printf '\n'
    else
      "$@"
    fi
  }

  # Default boot, not switch: a switch on a large nixpkgs jump restarts
  # the user session (pipewire, portals, uwsm plumbing), killing this
  # updater mid-flow — everything after the rebuild (migrations,
  # post-update hooks, status, the reboot prompt) would be silently
  # skipped, because omarchy-update runs attached to a terminal inside
  # that session. boot never touches running units, so the updater
  # survives; the reboot prompt at the end of omarchy update activates
  # the new generation atomically. OMARCHY_NIX_REBUILD_CMD=switch
  # restores live activation.
  rebuild_cmd="''${OMARCHY_NIX_REBUILD_CMD:-boot}"

  # The setuid sudo wrapper (/run/wrappers/bin/sudo) is provided by the
  # sourced omarchy-nix-pkglib.

  if [[ ''${OMARCHY_NIX_SKIP_FLAKE_UPDATE:-} == 1 ]]; then
    echo "Skipping nix flake update (OMARCHY_NIX_SKIP_FLAKE_UPDATE=1)"
  elif [[ -w $flake_dir/flake.lock ]] || [[ ! -e $flake_dir/flake.lock && -w $flake_dir ]]; then
    run_or_print nix flake update --flake "$flake_dir"
  else
    # Root-owned consumer flake (typical /etc/nixos): the user cannot write
    # flake.lock, so a plain `nix flake update` would fail and abort the
    # pipeline. Same sudo path as the rebuild below.
    run_or_print sudo nix flake update --flake "$flake_dir"
  fi
  run_or_print sudo nixos-rebuild "$rebuild_cmd" --flake "$flake_dir"
  if [[ $rebuild_cmd == boot && ''${OMARCHY_NIX_UPDATE_DRY_RUN:-} != 1 ]]; then
    echo "Boot default set — the new generation is installed but not active until the reboot offered at the end of omarchy update; the rest of this update (migrations, hooks) still runs on the current generation."
  fi
  if [[ ''${OMARCHY_NIX_UPDATE_DRY_RUN:-} != 1 ]] && command -v omarchy-shell >/dev/null 2>&1; then
    omarchy-shell nixos.system refresh >/dev/null 2>&1 || true
  fi
  echo
  EOF
      chmod +x bin/omarchy-update-system-pkgs

      # Firmware update keeps fwupdmgr (works on NixOS). Drop the pacman
      # install helpers (fwupd is provided by services.fwupd + runtimeDeps)
      # and the Arch secure-boot EFI package (NixOS manages fwupd/EFI
      # declaratively via services.fwupd and Lanzaboote).
      substituteInPlace bin/omarchy-update-firmware \
        --replace-fail \
          $'if omarchy-cmd-missing fwupdmgr; then\n  omarchy-pkg-add fwupd\nfi\n\n' \
          $'if omarchy-cmd-missing fwupdmgr; then\n  echo "NixOS: fwupdmgr not found. Enable services.fwupd.enable (omarchy module default) and rebuild."\n  exit 1\nfi\n\n' \
        --replace-fail \
          $'if [[ -f $BOOT_STATE ]] && [[ $(awk -F= \'$1 == "secure_boot" { v = $2 } END { print v }\' "$BOOT_STATE") == "enabled" ]]; then\n  omarchy-pkg-add fwupd-efi-omarchy-signed\n  run_as_root fwupdmgr modify-config -y uefi_capsule DisableShimForSecureBoot true\nfi\n\n' \
          $'# omarchy-nix: upstream installs fwupd-efi-omarchy-signed and disables\n# shim here; NixOS manages fwupd EFI and Secure Boot declaratively.\n\n'

      # Migrations: full NixOS-aware rewrite of omarchy-migrate.
      # Upstream's runner is pacman-coupled (db.lck wait) and ran every
      # historical script blindly; ours is fail-closed: every vendored
      # migration must be classified in migrations-nix.json (enforced by
      # checks.omarchy-migrations), a failure is NOT marked done and fails
      # the run, and the first run on a fresh install baselines the whole
      # vendored set instead of replaying Arch migration history. Class
      # "adapter" runs a NixOS replacement from $OMARCHY_PATH/migrations-nix/
      # (installed from pkgs/migrations-nix/ below) instead of the vendored
      # script.
      overwrite_upstream bin/omarchy-migrate <<'EOF'
  #!/bin/bash
  # omarchy-nix: NixOS-aware, fail-closed migration runner.
  #
  # Differences from upstream omarchy-migrate:
  #   - no pacman lock wait (there is no pacman on NixOS);
  #   - every vendored migration must be classified in migrations-nix.json
  #     (skip / user-safe / adapter — enforced by checks.omarchy-migrations);
  #   - "adapter" runs the NixOS replacement from migrations-nix/ instead of
  #     the vendored script;
  #   - first run baselines: a fresh NixOS install has no Arch history to
  #     replay, so all vendored migrations are marked applied at once;
  #   - a failed migration is NOT marked, retries on the next run, and fails
  #     this run (exit 1) after the rest of the queue has been attempted;
  #   - OMARCHY_NIX_UPDATE_DRY_RUN=1 reports without mutating anything.

  set -euo pipefail

  mode="run"

  usage() {
    echo "Usage: omarchy-migrate [--pending]"
  }

  while (($#)); do
    case "$1" in
      --pending|--check)
        mode="pending"
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      *)
        echo "Unknown option: $1" >&2
        exit 1
        ;;
    esac
  done

  OMARCHY_PATH="''${OMARCHY_PATH:-/usr/share/omarchy}"
  STATE_DIR="''${OMARCHY_MIGRATION_STATE:-$HOME/.local/state/omarchy/migrations}"
  MIGRATIONS_DIR="$OMARCHY_PATH/migrations"
  ADAPTERS_DIR="$OMARCHY_PATH/migrations-nix"
  MANIFEST="$OMARCHY_PATH/migrations-nix.json"
  DRY_RUN="''${OMARCHY_NIX_UPDATE_DRY_RUN:-}"

  migration_entries() {
    [[ -d $MIGRATIONS_DIR ]] || return 0

    local file filename

    for file in "$MIGRATIONS_DIR"/*.sh; do
      [[ -f $file ]] || continue
      filename=$(basename "$file")
      printf '%s\t%s\t%s\n' "$filename" "$file" "$STATE_DIR/$filename"
    done
  }

  pending_migrations() {
    local name file marker

    while IFS=$'\t' read -r name file marker; do
      [[ -n $name ]] || continue
      if [[ ! -f $marker ]]; then
        printf '%s\n' "$name"
      fi
    done < <(migration_entries)
  }

  # An unseeded state dir means a fresh NixOS user, and a fresh NixOS user
  # has no Arch migration history to replay: the vendored set IS the
  # baseline. --pending stays read-only and reports this as "nothing
  # pending"; the first real run writes every marker at once instead of
  # executing 40+ migrations written for machines that were never NixOS.
  if [[ ! -d $STATE_DIR ]]; then
    if [[ $mode == "pending" ]]; then
      exit 1
    fi

    if [[ $DRY_RUN == 1 ]]; then
      echo "DRY-RUN: would baseline all vendored migrations in $STATE_DIR"
    else
      echo "First migration run on NixOS: baselining all vendored migrations as applied."
      while IFS=$'\t' read -r name file marker; do
        [[ -n $name ]] || continue
        mkdir -p "$(dirname "$marker")"
        touch "$marker"
      done < <(migration_entries)
    fi
    exit 0
  fi

  if [[ $mode == "pending" ]]; then
    pending_output=$(pending_migrations)
    if [[ -n $pending_output ]]; then
      printf '%s\n' "$pending_output"
      exit 0
    fi
    exit 1
  fi

  [[ -d $MIGRATIONS_DIR ]] || exit 0

  if [[ ! -f $MANIFEST ]]; then
    echo "omarchy-migrate: $MANIFEST not found (broken omarchy-nix package)" >&2
    exit 1
  fi

  declare -A MIGRATION_CLASS=()
  while IFS=$'\t' read -r class_key class_value; do
    MIGRATION_CLASS[$class_key]=$class_value
  done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' "$MANIFEST")

  mkdir -p "$STATE_DIR"

  failed=0

  run_migration() {
    local name="$1" script="$2" marker="$3"

    echo -e "\e[32m\nRunning migration (''${name%.sh})\e[0m"

    if [[ $DRY_RUN == 1 ]]; then
      echo "DRY-RUN: would run $script and mark $name as applied"
      return 0
    fi

    # Upstream's pattern: the pending list arrives on fd 3 (see the loop
    # below) and is closed for the migration, which keeps this script's
    # stdin (the terminal) — a migration that reads stdin (gum confirm,
    # read) gets the user, never the rest of the queue.
    if OMARCHY_PATH="$OMARCHY_PATH" bash -euo pipefail "$script" 3<&-; then
      touch "$marker"
    else
      echo -e "\e[31mMigration ''${name%.sh} failed — NOT marked as applied; it will be retried on the next run.\e[0m" >&2
      failed=1
    fi
  }

  while IFS=$'\t' read -r name file marker <&3; do
    [[ -n $name ]] || continue
    [[ -f $marker ]] && continue

    class="''${MIGRATION_CLASS[$name]:-}"

    case "$class" in
      skip)
        echo -e "\e[33mSkipping NixOS-exempt migration (''${name%.sh})\e[0m"
        if [[ $DRY_RUN == 1 ]]; then
          echo "DRY-RUN: would mark $name as applied"
        else
          touch "$marker"
        fi
        ;;
      user-safe)
        run_migration "$name" "$file" "$marker"
        ;;
      adapter)
        adapter="$ADAPTERS_DIR/$name"
        if [[ -f $adapter ]]; then
          run_migration "$name" "$adapter" "$marker"
        else
          echo -e "\e[31momarchy-migrate: no adapter file for $name ($adapter missing)\e[0m" >&2
          failed=1
        fi
        ;;
      *)
        echo -e "\e[31momarchy-migrate: $name is not classified in migrations-nix.json — refusing to run it\e[0m" >&2
        echo "Classify it in pkgs/omarchy-migrations.nix and rebuild the omarchy package." >&2
        failed=1
        ;;
    esac
  done 3< <(migration_entries)

  # Clear a login-time notification the user left sitting there and then
  # resolved by running migrations some other way. The substring matches
  # both the current and legacy notification titles.
  if [[ $DRY_RUN != 1 ]]; then
    omarchy-notification-dismiss "Omarchy Migrations" >/dev/null 2>&1 || true
  fi

  if (( failed )); then
    echo "omarchy-migrate: one or more migrations failed (see above) — failing the run so the problem is not silently buried." >&2
    exit 1
  fi
  EOF
      chmod +x bin/omarchy-migrate

      # No AUR on NixOS (omarchy-update-aur-pkgs is stubbed): skip the step
      # without calling into sudo/AUR update handling.
      substituteInPlace bin/omarchy-update \
        --replace-fail 'if omarchy-update-aur-pkgs --pending >/dev/null; then' 'if false; then'

      # Dry-run must only report: skip the post-update hook there (hooks can
      # mutate user state). Migrations handle their own dry-run internally.
      substituteInPlace bin/omarchy-update \
        --replace-fail \
          $'  omarchy-hook post-update\n' \
          $'  if [[ ''${OMARCHY_NIX_UPDATE_DRY_RUN:-} != 1 ]]; then\n    omarchy-hook post-update\n  fi\n'

      # Menu: Install Package / Remove Package → nix-native flows; the AUR
      # entry is deleted outright (no AUR analogue on NixOS — a dead item
      # showing only a note is clutter). Line content replaced with "" so
      # --replace-fail still breaks the build loudly if upstream renames it.
      substituteInPlace default/omarchy/omarchy-menu.jsonc \
        --replace-fail \
          '  "system.about": {"icon":"","label":"About","aliases":["about"],"action":"omarchy-launch-about"},' \
          $'  "system.about": {"icon":"","label":"About","aliases":["about"],"action":"omarchy-launch-about"},\n  "system.nixos": {"icon":"","label":"NixOS","aliases":["nixos","generations","rebuild","rollback","apply"],"action":"omarchy-shell shell summon nixos.system"},' \
        --replace-fail \
          '"install.package": {"icon":"󰣇","label":"Package","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-install"}' \
          '"install.package": {"icon":"󰣇","label":"Package","action":"omarchy-nix-package-install"}' \
        --replace-fail \
          '  "install.aur": {"icon":"󰣇","label":"AUR","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-aur-install"},' \
          "" \
        --replace-fail \
          '"remove.package": {"icon":"󰣇","label":"Package","action":"xdg-terminal-exec --app-id=org.omarchy.terminal omarchy-pkg-remove"}' \
          '"remove.package": {"icon":"󰣇","label":"Package","action":"omarchy-nix-package-remove"}'

      # Menu rewiring: cataloged entries call omarchy-nix-add /
      # omarchy-nix-remove. Action-part-only substitutions (glyph-free), so
      # upstream `disabled:` guards and icons stay untouched (v4.0.0 moved
      # the install-side guards from `when: ! omarchy-pkg-present X` to
      # `disabled: omarchy-pkg-present X` — exactly our model — so no guard
      # rewrites are needed for services/browsers/AI anymore; the mise-dir
      # `disabled:` guards upstream keeps for dev stacks still get the
      # pkg-present probe treatment below). NordVPN and ONCE lines are
      # deleted outright (same rule as install.aur): ONCE is AUR-only, and
      # NordVPN's nixpkgs package + services.nordvpn module landed only in
      # the 26.11 cycle — re-add as a catalog feature once our stable pin
      # catches up (upstream still installs the same nordvpn-bin package
      # and enables nordvpnd by hand, while our NixOS analogue, catalog
      # feature + services.nordvpn, needs the module our pinned nixpkgs
      # lacks).
      substituteInPlace default/omarchy/omarchy-menu.jsonc \
        --replace-fail "'omarchy-install-browser chrome'" "'omarchy-nix-add install.browser.chrome'" \
        --replace-fail "'omarchy-install-browser edge'" "'omarchy-nix-add install.browser.edge'" \
        --replace-fail "'omarchy-install-browser brave'" "'omarchy-nix-add install.browser.brave'" \
        --replace-fail "'omarchy-install-browser firefox'" "'omarchy-nix-add install.browser.firefox'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-service-1password" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.service.1password'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-service-dropbox" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.service.dropbox'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-service-signal" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.service.signal'" \
        --replace-fail 'omarchy-install-and-launch Slack slack-desktop slack' \
          "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.service.slack'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-service-tailscale" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.service.tailscale'" \
        --replace-fail '  "install.service.nordvpn": {"icon":"󱇱","label":"NordVPN","when":"omarchy-region-global","disabled":"omarchy-pkg-present nordvpn-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-nordvpn"},' "" \
        --replace-fail '  "install.service.once": {"icon":"󰏖","label":"ONCE","disabled":"omarchy-pkg-present once-bin","action":"omarchy-launch-floating-terminal-with-presentation omarchy-install-service-once"},' "" \
        --replace-fail "omarchy-install-and-launch Bitwarden 'bitwarden bitwarden-cli' bitwarden" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.service.bitwarden'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-vscode" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.editor.vscode'" \
        --replace-fail "omarchy-install-and-launch 'Grok Build' cursor-bin cursor" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.editor.cursor'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-zed" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.editor.zed'" \
        --replace-fail "omarchy-install-and-launch 'Sublime Text' sublime-text-4 sublime_text" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.editor.sublime'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-helix" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.editor.helix'" \
        --replace-fail "omarchy-install-app Vim vim" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.editor.vim'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-editor-emacs" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.editor.emacs'" \
        --replace-fail "'omarchy-install-terminal alacritty'" "'omarchy-nix-add install.terminal.alacritty'" \
        --replace-fail "'omarchy-install-terminal foot'" "'omarchy-nix-add install.terminal.foot'" \
        --replace-fail "'omarchy-install-terminal ghostty'" "'omarchy-nix-add install.terminal.ghostty'" \
        --replace-fail "'omarchy-install-terminal kitty'" "'omarchy-nix-add install.terminal.kitty'" \
        --replace-fail "omarchy-install-app 'LM Studio' lmstudio-bin" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.lm-studio'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-claude" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.claude-desktop'" \
        --replace-fail "'omarchy-install-ai-cli claude'" "'omarchy-nix-add install.ai.claude'" \
        --replace-fail "'omarchy-install-ai-cli codex'" "'omarchy-nix-add install.ai.codex'" \
        --replace-fail "'omarchy-install-ai-cli opencode'" "'omarchy-nix-add install.ai.opencode'" \
        --replace-fail "'omarchy-install-ai-cli copilot'" "'omarchy-nix-add install.ai.copilot'" \
        --replace-fail "'omarchy-install-ai-cli crush'" "'omarchy-nix-add install.ai.crush'" \
        --replace-fail "'omarchy-install-ai-cli grok'" "'omarchy-nix-add install.ai.grok'" \
        --replace-fail "'omarchy-install-ai-cli omp'" "'omarchy-nix-add install.ai.omp'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-openclaw" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.openclaw'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-ai-t3-code" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.t3-code'" \
        --replace-fail 'if omarchy-cmd-present nvidia-smi; then ollama_pkg=ollama-cuda; elif omarchy-cmd-present rocminfo; then ollama_pkg=ollama-rocm; elif omarchy-hw-aarch64-apple; then ollama_pkg=ollama-vulkan; else ollama_pkg=ollama; fi; omarchy-install-app Ollama \"$ollama_pkg\"' "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.ollama'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-steam" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.gaming.steam'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-retroarch" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.gaming.retroarch'" \
        --replace-fail "omarchy-install-and-launch Minecraft minecraft-launcher minecraft-launcher" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.gaming.minecraft'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-heroic" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.gaming.heroic'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-install-gaming-lutris" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.gaming.lutris'" \
        --replace-fail "'omarchy-install-dev-env ruby'" "'omarchy-nix-add install.development.rails'" \
        --replace-fail "'omarchy-install-dev-env go'" "'omarchy-nix-add install.development.go'" \
        --replace-fail "'omarchy-install-dev-env python'" "'omarchy-nix-add install.development.python'" \
        --replace-fail "'omarchy-install-dev-env zig'" "'omarchy-nix-add install.development.zig'" \
        --replace-fail "'omarchy-install-dev-env rust'" "'omarchy-nix-add install.development.rust'" \
        --replace-fail "'omarchy-install-dev-env java'" "'omarchy-nix-add install.development.java'" \
        --replace-fail "'omarchy-install-dev-env dotnet'" "'omarchy-nix-add install.development.dotnet'" \
        --replace-fail "'omarchy-install-dev-env ocaml'" "'omarchy-nix-add install.development.ocaml'" \
        --replace-fail "'omarchy-install-dev-env clojure'" "'omarchy-nix-add install.development.clojure'" \
        --replace-fail "'omarchy-install-dev-env scala'" "'omarchy-nix-add install.development.scala'" \
        --replace-fail "'omarchy-install-dev-env node'" "'omarchy-nix-add install.development.javascript.node'" \
        --replace-fail "'omarchy-install-dev-env bun'" "'omarchy-nix-add install.development.javascript.bun'" \
        --replace-fail "'omarchy-install-dev-env deno'" "'omarchy-nix-add install.development.javascript.deno'" \
        --replace-fail "'omarchy-install-dev-env php'" "'omarchy-nix-add install.development.php.php'" \
        --replace-fail "'omarchy-install-dev-env elixir'" "'omarchy-nix-add install.development.elixir.elixir'" \
        --replace-fail "'omarchy-install-dev-env laravel'" "omarchy-nix-declarative-note" \
        --replace-fail "'omarchy-install-dev-env symfony'" "omarchy-nix-declarative-note" \
        --replace-fail "'omarchy-install-dev-env phoenix'" "omarchy-nix-declarative-note" \
        --replace-fail "'omarchy-remove-browser chrome'" "'omarchy-nix-remove install.browser.chrome'" \
        --replace-fail "'omarchy-remove-browser edge'" "'omarchy-nix-remove install.browser.edge'" \
        --replace-fail "'omarchy-remove-browser brave'" "'omarchy-nix-remove install.browser.brave'" \
        --replace-fail "'omarchy-remove-browser firefox'" "'omarchy-nix-remove install.browser.firefox'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-service-1password" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.service.1password'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-service-dropbox" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.service.dropbox'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-service-tailscale" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.service.tailscale'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-gaming-steam" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.gaming.steam'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-gaming-retroarch" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.gaming.retroarch'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-gaming-minecraft" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.gaming.minecraft'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-gaming-heroic" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.gaming.heroic'" \
        --replace-fail "omarchy-launch-floating-terminal-with-presentation omarchy-remove-gaming-lutris" "omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-remove install.gaming.lutris'" \
        --replace-fail "'omarchy-remove-dev-env ruby'" "'omarchy-nix-remove install.development.rails'" \
        --replace-fail "'omarchy-remove-dev-env go'" "'omarchy-nix-remove install.development.go'" \
        --replace-fail "'omarchy-remove-dev-env python'" "'omarchy-nix-remove install.development.python'" \
        --replace-fail "'omarchy-remove-dev-env zig'" "'omarchy-nix-remove install.development.zig'" \
        --replace-fail "'omarchy-remove-dev-env rust'" "'omarchy-nix-remove install.development.rust'" \
        --replace-fail "'omarchy-remove-dev-env java'" "'omarchy-nix-remove install.development.java'" \
        --replace-fail "'omarchy-remove-dev-env dotnet'" "'omarchy-nix-remove install.development.dotnet'" \
        --replace-fail "'omarchy-remove-dev-env ocaml'" "'omarchy-nix-remove install.development.ocaml'" \
        --replace-fail "'omarchy-remove-dev-env clojure'" "'omarchy-nix-remove install.development.clojure'" \
        --replace-fail "'omarchy-remove-dev-env scala'" "'omarchy-nix-remove install.development.scala'" \
        --replace-fail "'omarchy-remove-dev-env node'" "'omarchy-nix-remove install.development.javascript.node'" \
        --replace-fail "'omarchy-remove-dev-env bun'" "'omarchy-nix-remove install.development.javascript.bun'" \
        --replace-fail "'omarchy-remove-dev-env deno'" "'omarchy-nix-remove install.development.javascript.deno'" \
        --replace-fail "'omarchy-remove-dev-env php'" "'omarchy-nix-remove install.development.php.php'" \
        --replace-fail "'omarchy-remove-dev-env elixir'" "'omarchy-nix-remove install.development.elixir.elixir'" \
        --replace-fail "'omarchy-remove-dev-env laravel'" "omarchy-nix-declarative-note" \
        --replace-fail "'omarchy-remove-dev-env symfony'" "omarchy-nix-declarative-note" \
        --replace-fail "'omarchy-remove-dev-env phoenix'" "omarchy-nix-declarative-note"

      # Development entries: replace mise-dir / rustup / opam guards with
      # pkg-present probes (php's guard is already pkg-present upstream).
      # v4.0.0: install side uses `disabled:` with the same mise-dir
      # expressions; remove side keeps `when:` — one literal covers both
      # sides, so the old negated install-side substitutions are gone.
      substituteInPlace default/omarchy/omarchy-menu.jsonc \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/ruby ]]' 'omarchy-pkg-present ruby' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/go ]]' 'omarchy-pkg-present go' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/python ]]' 'omarchy-pkg-present python' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/zig ]]' 'omarchy-pkg-present zig' \
        --replace-fail '[[ -d $HOME/.rustup ]]' 'omarchy-pkg-present rust' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/java ]]' 'omarchy-pkg-present java' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/dotnet ]]' 'omarchy-pkg-present dotnet' \
        --replace-fail '[[ -d $HOME/.opam ]]' 'omarchy-pkg-present ocaml' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/clojure ]]' 'omarchy-pkg-present clojure' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/scala ]]' 'omarchy-pkg-present scala' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/node ]]' 'omarchy-pkg-present node' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/bun ]]' 'omarchy-pkg-present bun' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/deno ]]' 'omarchy-pkg-present deno' \
        --replace-fail '[[ -d $HOME/.local/share/mise/installs/elixir ]]' 'omarchy-pkg-present elixir'

      # Quickshell menu guard batch: MenuModel.js guardHelpers() shadows
      # omarchy-pkg-present/omarchy-pkg-missing with pacman-backed set
      # lookups (perf: one pacman -Qq per batch instead of a fork per
      # guard row). NixOS has no pacman, so the shadow set is always
      # empty and every install row renders available while its remove
      # row hides — the menu never reflected installs. Point the shadows
      # at the NixOS probe binary (catalog arch → managed json →
      # binaries), memoized per batch. The prelude also resolves the
      # consumer flake once per batch via the probe's --resolve-flake
      # (each probe call would otherwise re-run discovery, potentially
      # with a nix eval). Anchors fail closed on an upstream reshape.
      substituteInPlace shell/plugins/menu/MenuModel.js \
        --replace-fail 'declare -A __omarchy_pkgs=()\n' 'declare -A __omarchy_pkgs=()\ndeclare -A __omarchy_present_cache=()\nif [[ -z ''${OMARCHY_NIX_FLAKE:-} ]]; then __omarchy_flake_dir=$("''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}/bin/omarchy-pkg-present" --resolve-flake 2>/dev/null) && export OMARCHY_NIX_FLAKE=''${__omarchy_flake_dir} || :; fi\n' \
        --replace-fail 'omarchy-pkg-present() { local p; for p in "$@"; do __omarchy_pkg_has "$p" || return 1; done; return 0; }\n' 'omarchy-pkg-present() { local p r; for p in "$@"; do r=''${__omarchy_present_cache[$p]-}; if [[ -z $r ]]; then if "''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}/bin/omarchy-pkg-present" "$p" >/dev/null 2>&1; then r=1; else r=0; fi; __omarchy_present_cache[$p]=$r; fi; [[ $r == 1 ]] || return 1; done; return 0; }\n' \
        --replace-fail 'omarchy-pkg-missing() { local p; for p in "$@"; do __omarchy_pkg_has "$p" || return 0; done; return 1; }\n' 'omarchy-pkg-missing() { ! omarchy-pkg-present "$@"; }\n'

      # Agents/apps with no nixpkgs package on the stable pin — drop
      # their menu entries (grep guards keep this fail-closed, like
      # --replace-fail): agy (Antigravity — upstream's Gemini replacement;
      # antigravity-cli is not on the pin yet — re-checked 2026-09-13 on
      # 21a67dc4: absent while the unrelated `antigravity` IDE ships), ori
      # and muse default-agent
      # choices (Meta's muse is not on the pin — the nixpkgs `muse` attr
      # is the MusE audio sequencer, a name collision — re-checked
      # 2026-09-13: still only MusE), and the Perplexity
      # app pair (perplexity attr does not exist — re-checked 2026-09-13).
      # OpenClaw IS on the pin
      # (MIT) and keeps its entries, rewired to the catalog below. The
      # post-v4.0.3 wave only needs install.ai.claude dropped: upstream's
      # Claude Desktop id is owned by the agent-entry injection below (the
      # pre-insert duplicate-key guard would fail the build otherwise) —
      # the app itself is packaged in-repo (pkgs/claude-desktop.nix) under
      # the install.ai.claude-desktop catalog id, its remove line stays
      # upstream (routed to the catalog by the pkg-drop substitution), and
      # the T3 Code pair is un-dropped: t3code exists on the pin (MIT,
      # built from source). The omp and hermes agent choices are un-dropped
      # too: omp is packaged in-repo (pkgs/omp.nix) and Hermes Agent is
      # consumed from its own flake input — both as install.ai.* catalog
      # ids injected below (upstream's install.ai.hermes id is the desktop
      # app pair, which stays dropped — not packaged here). 33783b1 adds
      # Kimi as a default-agent choice (mise/npm lazy-install); no kimi
      # attr is on the pin (re-checked 2026-10-17), so its entry is
      # dropped like muse/ori — revisit when an attr lands.
      for drop_key in \
        install.ai.cli.kimi \
        install.ai.cli.muse \
        install.ai.cli.ori \
        install.ai.desktop.hermes \
        install.ai.desktop.perplexity \
        remove.ai.desktop.perplexity
      do
        grep -q "\"$drop_key\":" default/omarchy/omarchy-menu.jsonc || {
          echo "omarchy-menu.jsonc: expected entry to drop is missing: $drop_key" >&2
          exit 1
        }
        sed -i "/\"$drop_key\":/d" default/omarchy/omarchy-menu.jsonc
      done

      # Install > AI entries for cataloged agents/apps upstream doesn't ship
      # in omarchy-menu.jsonc. Inserted after install.ai.cli.ollama.
      for key in \
        install.ai.hermes \
        install.ai.pi \
        install.ai.zcode
      do
        if grep -q "\"$key\":" default/omarchy/omarchy-menu.jsonc; then
          echo "omarchy-menu.jsonc: $key already present (duplicate insert)" >&2
          exit 1
        fi
      done
      grep -q '"install.ai.cli.ollama":' default/omarchy/omarchy-menu.jsonc
      sed -i '/"install.ai.cli.ollama":/r ${agentMenuEntries}' default/omarchy/omarchy-menu.jsonc

      # omarchy-default-agent: upstream lazy-installs agents with
      # `mise use -g` (or, for Hermes/OpenClaw, their own installers);
      # mise-fetched prebuilt binaries don't run on NixOS, so route
      # installation through the nix catalog instead. Probe the PATH (an
      # agent installed via the catalog or by hand counts) and only write
      # the default once the binary exists. The upstream --install re-run
      # inside the floating terminal is kept: it lands in the patched
      # agent_install below. v4.0.3: the mise branch guards the probes with
      # a user_install() wrapper check (Cursor's installer symlinks
      # ~/.local/bin) — the PATH probe subsumes it, so only the two
      # agent_* lines are rewritten and the (now unreferenced) helper is
      # left as harmless dead code.
      substituteInPlace bin/omarchy-default-agent \
        --replace-fail 'agent_present() { omarchy-install-ai-cli --check "$agent"; }' \
                       'agent_present() { ! omarchy-cmd-missing "$agent"; }' \
        --replace-fail 'agent_install() { omarchy-install-ai-cli "$agent"; }' \
                       'agent_install() { ! omarchy-cmd-missing "$agent" || omarchy-nix-add "install.ai.$agent"; }' \
        --replace-fail 'agent_present() { "$agent_installer" --check; }' \
                       'agent_present() { ! omarchy-cmd-missing "$agent"; }' \
        --replace-fail 'agent_install() { "$agent_installer" --now; }' \
                       'agent_install() { ! omarchy-cmd-missing "$agent" || omarchy-nix-add "install.ai.$agent"; }' \
        --replace-fail '"omarchy-install-ai-cli $agent && omarchy-default-agent --select $agent"' \
                       '"omarchy-nix-add install.ai.$agent && omarchy-default-agent --select $agent"' \
        --replace-fail 'echo "Could not install $name" >&2' \
                       'echo "Could not install $name from the nix catalog" >&2'

      # Menu icon font: the vendored font ships one glyph per app
      # (default/fonts/omarchy/README.md catalogues them, up to U+E90F).
      # ZCode's Install > AI entry carries its own mark, injected here as
      # U+E9FF so the menu renders the app's icon instead of a
      # fallback-family glyph. The mark and the injector live in
      # pkgs/omarchy-icons/; the injector keeps head.modified as vendored,
      # so the patched font is byte-reproducible.
      ${pythonWithFonttools}/bin/python3 ${./omarchy-icons/inject-glyph.py} \
        default/fonts/omarchy/omarchy.ttf \
        ${./omarchy-icons/zcode.svg} \
        default/fonts/omarchy/omarchy.ttf
''

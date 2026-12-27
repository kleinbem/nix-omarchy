# Vendored basecamp/omarchy installPhase script (extracted from pkgs/omarchy.nix).
{
  lib,
  bash,
  coreutils,
  gnugrep,
  nodejs,
  python3,
  systemd,
  tailscale,
  util-linux,
  writeText,
  runtimeManifest,
  nixosPluginSrc,
  pythonWithGi,
}:
''
  runHook preInstall

  dest="$out/share/omarchy"
  mkdir -p "$dest"

  # Mirror the directories pacman's `omarchy` package ships under
  # /usr/share/omarchy. `cp -a` preserves modes (so the executable bit on
  # bin/omarchy-* survives) and timestamps for reproducibility.
  # install/ is required by omarchy-provision-first-run / omarchy-provision-user
  # (OMARCHY_INSTALL=$OMARCHY_PATH/install). applications/ is required by
  # omarchy-refresh-applications (copies *.desktop into
  # ~/.local/share/applications). Arch-only installer trees under install/
  # (packaging, login, post-install, hardware/* system-level) are unused on
  # NixOS but harmless to ship; first-run only sources install/user/.
  # etc/ is upstream's Arch /etc overlay (ISO copies it to /etc). On NixOS
  # the module declares the equivalents natively; the few drop-ins without
  # a clean native option plus the fastfetch seed take .source straight
  # from here, verbatim upstream, refreshed with every omarchy-src bump.
  # See pkgs/omarchy-etc-manifest.nix for the per-file classification.
  cp -a default bin agent-wrappers shell themes config migrations install applications etc "$dest/"

  # B21: the upstream skill is Arch-specific (/usr/share/omarchy,
  # pacman/AUR, Arch package lifecycle). Replace it with the omarchy-nix
  # end-user skill at package build time. Upstream provision-user still owns
  # the installation mechanism and links every skill directory under
  # default/agents/skills/ into each supported agent; keeping the
  # replacement inside $OMARCHY_PATH also means an upstream refresh cannot
  # reinstall the incompatible variant.
  rm -rf "$dest/default/agents/skills/omarchy"
  install -Dm644 ${../skills/omarchy/SKILL.md} \
    "$dest/default/agents/skills/omarchy/SKILL.md"

  # Top-level runtime assets referenced by relative paths from within the
  # copied tree (e.g. default/chromium/extensions/copy-url/icon.png symlinks
  # to ../../../../icon.png, and chromium extension manifests resolve
  # "icon.png" relative to their own dir). Docs/license are excluded — the
  # license is already declared in meta.license below.
  cp -t "$dest/" icon.png icon.txt logo.svg logo.txt version

  # xdg-terminal-exec session default + foot's .desktop. On Arch pacman
  # installs these to /usr/share/xdg-terminal-exec/ and /usr/share/applications/;
  # we mirror them to the package's own share/ so NixOS buildEnv (see the
  # module's pathsToLink) can link them into the system profile. Without the
  # list, xdg-terminal-exec cannot resolve the session default terminal and
  # Super+Enter opens nothing; without foot.desktop the list's first entry is
  # not on the data path and the same call fails. (applications/ is also
  # vendored under share/omarchy/applications for refresh-applications.)
  install -Dm644 default/xdg-terminal-exec/hyprland-xdg-terminals.list \
    "$out/share/xdg-terminal-exec/hyprland-xdg-terminals.list"
  install -Dm644 applications/foot.desktop \
    "$out/share/applications/foot.desktop"

  # Webapp icons. The vendored applications/*.desktop reference bare icon
  # names (Icon=chatgpt, Icon=disk-usage, Icon=google-contacts, ...) whose
  # PNGs live in applications/icons/ under CamelCase / spaced filenames
  # (ChatGPT.png, "Disk Usage.png", Battle.net.png). Upstream installs them
  # to /usr/share/icons/hicolor/256x256/apps/ lowercased with spaces and
  # dots turned into hyphens (verified on the Arch reference box:
  # chatgpt.png, disk-usage.png, battle-net.png, hey.png, x.png, ...).
  # Mirror that here so the quickshell launcher resolves the icons; NixOS
  # links /share/icons into the system profile via xdg.icons.enable.
  for icon in applications/icons/*.png; do
    name=$(basename "$icon" .png)
    name=$(printf '%s' "$name" | tr 'A-Z' 'a-z' | tr ' .' '--')
    install -Dm644 "$icon" "$out/share/icons/hicolor/256x256/apps/$name.png"
  done

  # Menu Install/Remove catalog (nix-catalog.json): single source of truth
  # for omarchy-nix-add/remove, pkg-present guards, and the module's unfree
  # whitelist extension. See pkgs/omarchy-catalog.nix.
  install -Dm644 ${writeText "nix-catalog.json" (builtins.toJSON (import ./omarchy-catalog.nix))} \
    "$out/share/omarchy/nix-catalog.json"

  # Migration classification manifest + NixOS adapters:
  # migrations-nix.json is consumed by the rewritten bin/omarchy-migrate;
  # class "adapter" runs the replacement from migrations-nix/ instead of the
  # vendored script. See pkgs/omarchy-migrations.nix.
  install -Dm644 ${writeText "migrations-nix.json" (builtins.toJSON (import ./omarchy-migrations.nix))} \
    "$out/share/omarchy/migrations-nix.json"
  for adapter in ${./migrations-nix}/*.sh; do
    install -Dm755 "$adapter" "$out/share/omarchy/migrations-nix/$(basename "$adapter")"
  done

  # The omarchy icon font (menu glyphs — the "iconFont" fields in
  # omarchy-menu.jsonc). Upstream installs it to /usr/share/fonts/omarchy/;
  # mirror under the package's share/fonts so NixOS fonts.packages picks it
  # up. The companion fontconfig aliases (default/fontconfig/50-omarchy.conf)
  # are wired by the NixOS module via environment.etc.
  install -Dm644 default/fonts/omarchy/omarchy.ttf \
    "$out/share/fonts/omarchy/omarchy.ttf"

  # Path-adapted systemd user units. systemd.packages (type=user) links
  # $out/lib/systemd/user/* into /etc/systemd/user. Upstream ships them
  # under default/systemd/user/ (pacman → /usr/lib/systemd/user/).
  install -Dm644 default/systemd/user/*.service -t "$out/lib/systemd/user"
  # app.slice.d/10-oomd.conf drop-in: marks user app scopes as the only
  # systemd-oomd kill candidates (the compositor lives in session.slice).
  install -Dm644 default/systemd/user/app.slice.d/10-oomd.conf -t "$out/lib/systemd/user/app.slice.d"

  # P4: presentation helper for Install/Remove Package/AUR menu entries.
  # Lives only in the package tree (not upstream); documents declarative
  # package management so the menu does not open a useless pacman TUI.
  cat >"$dest/bin/omarchy-nix-declarative-note" <<'EOF'
  #!/bin/bash
  # omarchy-nix: menu helper for Install/Remove Package/AUR on NixOS.

  cat <<'MSG'
  NixOS: packages are declarative

  Arch Omarchy installs packages with pacman/yay. On NixOS, add packages to
  your flake configuration (environment.systemPackages or omarchy options)
  and apply with:

    nixos-rebuild switch --flake <your-flake>

  Set OMARCHY_NIX_FLAKE to your config flake so Update → Omarchy can run
  flake update + rebuild for you.
  MSG

  if (($# > 0)); then
    echo
    echo "Requested: $*"
  fi

  exit 0
  EOF
  chmod +x "$dest/bin/omarchy-nix-declarative-note"

  # omarchy-nix-pkglib: shared transaction machinery for omarchy-nix-add /
  # omarchy-nix-remove. Sourced by both scripts; deliberately NOT
  # executable (it is a library). Provides: per-flake-directory flock
  # serialization (held through read -> write -> rebuild -> rollback), schema
  # validation, batch mutation, unique-temp + atomic rename, hash-checked
  # rollback, and a durable per-operation audit log under
  # $XDG_STATE_HOME/omarchy/nix-add.
  cat >"$dest/bin/omarchy-nix-pkglib" <<'EOF'
  # omarchy-nix transaction library — source, do not execute.

  OMARCHY_PATH="''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}"
  CATALOG="$OMARCHY_PATH/nix-catalog.json"
  STATE_DIR="''${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/nix-add"

  log() { echo -e "\e[32m$*\e[0m"; }
  warn() { echo -e "\e[33m$*\e[0m" >&2; }
  die() { echo -e "\e[31m$*\e[0m" >&2; exit 1; }

  # ONE OMARCHY_NIX_FLAKE resolver for every omarchy-nix command.
  # Accepted explicit forms: a directory containing flake.nix, or
  # the path to the flake.nix file itself. An explicit-but-invalid value
  # FAILS CLOSED (rc 2 + diagnostics on stderr) — never silently falls
  # back to another checkout, which could mutate or rebuild the wrong
  # flake. Without an explicit value the conventional candidates are
  # probed (rc 1 when none has flake.nix). The returned directory is
  # canonical (symlinks/`.`/trailing slashes resolved via pwd -P) so
  # every consumer sees the same JSON location.
  omarchy_flake_diag() {
    {
      echo "omarchy-nix: invalid OMARCHY_NIX_FLAKE: '$1'"
      echo "  expected: a directory containing flake.nix, or the path to a flake.nix file"
      echo "  required file: <dir>/flake.nix"
      echo "  refusing to fall back to another checkout — fix or unset the variable"
    } >&2
  }

  # A fallback candidate is skipped only when it is PROVABLY a foreign
  # flake: its nixosConfigurations evaluate fine but have no entry for
  # this host (the rebuild target used downstream) — i.e. a library
  # checkout like a bare ~/Projects/omarchy-nix clone of omarchy-nix
  # itself, which ships demo/example host configs but not the consumer's.
  # Any eval failure (stub/broken flake, offline input
  # fetch, no nixosConfigurations output at all) means "unknown" and the
  # candidate STAYS: a consumer flake whose eval is temporarily broken
  # must never be skipped past.
  # The host name is compared in jq, never spliced into the Nix
  # expression (a name with a quote would change what is evaluated).
  flake_is_foreign_library() {
    local hosts rc=0
    hosts=$(nix --extra-experimental-features 'nix-command flakes' \
      eval --json "$1#nixosConfigurations" --apply builtins.attrNames 2>/dev/null) || rc=$?
    ((rc == 0)) || return 1
    jq -e --arg h "$2" 'type == "array" and (any(.[]; . == $h) | not)' <<<"$hosts" >/dev/null 2>&1
  }

  resolve_flake_dir() {
    local v=''${OMARCHY_NIX_FLAKE:-} d canon
    if [[ -n $v ]]; then
      if [[ -d $v && -f $v/flake.nix ]]; then
        d=$v
      elif [[ -f $v && ''${v##*/} == flake.nix ]]; then
        d=$(dirname -- "$v")
      else
        omarchy_flake_diag "$v"
        return 2
      fi
      canon=$(cd -- "$d" 2>/dev/null && pwd -P) || {
        omarchy_flake_diag "$v"
        return 2
      }
      printf '%s\n' "$canon"
      return 0
    fi
    local c host
    # uname -n (coreutils) == kernel nodename == hostname; works even in
    # minimal environments without the hostname binary.
    host=$(uname -n)
    for c in "$HOME/omarchy-nix" "$HOME/Projects/omarchy-nix" /etc/nixos; do
      if [[ -f $c/flake.nix ]] && ! flake_is_foreign_library "$c" "$host"; then
        canon=$(cd -- "$c" 2>/dev/null && pwd -P) || continue
        printf '%s\n' "$canon"
        return 0
      fi
    done
    return 1
  }

  # NixOS puts the setuid sudo wrapper at /run/wrappers/bin/sudo (same as B4).
  if [[ -x /run/wrappers/bin/sudo ]]; then
    sudo() { command /run/wrappers/bin/sudo "$@"; }
  fi

  # resolve_flake_dir_or_die — resolver + the standard error mapping for
  # mutating commands (rc 2 = invalid explicit, rc 1 = no candidates).
  # Prints the resolved dir on stdout; dies (red message) otherwise. When
  # called in a command substitution the die kills the subshell and the
  # caller's set -e finishes the exit, so `d=$(resolve_flake_dir_or_die)`
  # is safe in the sourced scripts.
  resolve_flake_dir_or_die() {
    local rc=0 d
    d=$(resolve_flake_dir) || rc=$?
    if ((rc == 2)); then
      die "Invalid OMARCHY_NIX_FLAKE (see above) — fix or unset it. Nothing was changed."
    elif ((rc != 0)); then
      die "No consumer flake with nixosConfigurations.\"$(uname -n)\" found under ~/omarchy-nix, ~/Projects/omarchy-nix or /etc/nixos. Set OMARCHY_NIX_FLAKE to your config flake directory (or its flake.nix file). Nothing was changed."
    fi
    printf '%s\n' "$d"
  }

  # flake_lock <dir> — flock on the canonical flake directory (fd 9), the
  # one lock that serializes every omarchy-nix mutation of that flake:
  # add/remove transactions and omarchy update's flake update + rebuild.
  # Opening the directory read-only is intentional: it works for
  # root-owned 0555 /etc/nixos-style directories without creating a lock
  # file or asking sudo for the lock itself. The descriptor stays open
  # until this process exits.
  flake_lock() {
    exec 9<"$1" ||
      die "Cannot open the consumer flake directory for a read-only lock: $1. The directory must be readable and searchable. Nothing was changed."
    if ! flock -n 9; then
      log "Waiting for another install/remove/update of $1 to finish..."
      flock -w 600 9 ||
        die "Another install/remove/update operation has held the consumer flake lock for 10 minutes. Check for a stuck omarchy-nix-add/remove or omarchy update process. Nothing was changed."
    fi
  }

  # txn_begin <command-name> <ids...> — resolve the flake, open the
  # per-operation audit log, and take the flake lock (above). The lock is
  # held until this process exits, which serializes ALL add/remove
  # operations — including their rebuilds and rollback.
  txn_begin() {
    local cmd="$1"; shift
    flake_dir=$(resolve_flake_dir_or_die)
    json="$flake_dir/omarchy-packages.json"
    # Menu-set NixOS options (omarchy-nix-search opt: picks): a data file
    # + a generated loader, next to the packages JSON. The loader is the
    # only part the consumer imports; the module system cannot fold
    # config whose key set depends on option values, so the fold happens
    # in the loader (file-driven, which it allows).
    opt_json="$flake_dir/omarchy-options.json"
    opt_nix="$flake_dir/omarchy-options.nix"
    mkdir -p "$STATE_DIR"
    op_log="$STATE_DIR/$(date +%Y%m%d-%H%M%S)-$$.log"
    flake_lock "$flake_dir"
    {
      echo "command: $cmd"
      echo "ids: $*"
      echo "flake: $flake_dir"
      echo "pid: $$"
      echo "started: $(date -Is)"
    } >>"$op_log"
  }

  txn_hash() {
    if [[ ! -f $json ]]; then
      echo absent
    elif [[ -r $json ]]; then
      sha256sum "$json" | cut -d' ' -f1
    else
      sudo sha256sum "$json" | cut -d' ' -f1
    fi
  }

  # Read + validate the JSON under the lock. Sets TXN_PREIMAGE (content),
  # TXN_PREIMAGE_EXISTS, TXN_PRE_HASH.
  txn_read() {
    if [[ -f $json ]]; then
      TXN_PREIMAGE_EXISTS=1
      if [[ -r $json ]]; then TXN_PREIMAGE=$(cat "$json"); else TXN_PREIMAGE=$(sudo cat "$json"); fi
    else
      TXN_PREIMAGE_EXISTS=0
      TXN_PREIMAGE='{"packages":[],"features":[]}'
    fi
    jq -e 'type == "object"
      and (((.packages // []) | type == "array") and (all(.packages[]?; type == "string")))
      and (((.features // []) | type == "array") and (all(.features[]?; type == "string")))' \
      <<<"$TXN_PREIMAGE" >/dev/null ||
      die "omarchy-packages.json has an unexpected shape — fix or remove $json. Nothing was changed. (log: $op_log)"
    TXN_PRE_HASH=$(txn_hash)
  }

  # txn_write_file <path> <content> — unique temp (mktemp, never a
  # guessable name something could pre-plant as a symlink) + atomic
  # rename inside the same directory (sudo variants when the flake dir is
  # root-owned). The file keeps its mode, or gets the umask default when
  # new: mktemp's 0600 would hide a root-owned JSON from the menu probes.
  txn_write_file() {
    local f="$1" tmp mode
    mode=$(stat -c %a "$f" 2>/dev/null) || mode=$(printf '%o' $((0666 & ~0$(umask))))
    if [[ -w $flake_dir ]]; then
      tmp=$(mktemp "$f.tmp.XXXXXX") &&
        printf '%s\n' "$2" >"$tmp" && chmod "$mode" "$tmp" && mv -f "$tmp" "$f"
    else
      tmp=$(sudo mktemp "$f.tmp.XXXXXX") &&
        printf '%s\n' "$2" | sudo tee "$tmp" >/dev/null && sudo chmod "$mode" "$tmp" && sudo mv -f "$tmp" "$f"
    fi
  }

  # txn_write <content> — txn_write_file for the packages JSON.
  txn_write() {
    txn_write_file "$json" "$1"
  }

  # Git-based consumer flakes only snapshot tracked files — register the
  # JSON (and the options pair, when present) with intent-to-add so
  # `nixos-rebuild --flake` can see them. Root git only for a repository
  # this user does not own (the root-owned /etc/nixos case) and never
  # with the repository's command-running config (fsmonitor, hooks):
  # in a user-owned repository sudo git would run those as root and
  # leave a root-owned index behind.
  txn_git_register() {
    [[ -e $flake_dir/.git ]] || return 0
    local f
    for f in omarchy-packages.json omarchy-options.json omarchy-options.nix; do
      [[ -e $flake_dir/$f ]] || continue
      if ! git -C "$flake_dir" add -N "$f" >/dev/null 2>&1 && [[ ! -O $flake_dir/.git ]]; then
        sudo git -c core.fsmonitor=false -c core.hooksPath=/dev/null \
          -C "$flake_dir" add -N "$f" >/dev/null 2>&1 || true
      fi
    done
  }

  # txn_apply <new-content> — write, register, log the post hash.
  txn_apply() {
    txn_write "$1"
    txn_git_register
    echo "pre-hash: $TXN_PRE_HASH" >>"$op_log"
    echo "post-hash: $(txn_hash)" >>"$op_log"
    TXN_POST_HASH=$(txn_hash)
  }

  # --- menu-set NixOS options pair (opt: picks) ----------------------------
  # omarchy-nix-add/-remove call txn_opt_snapshot before writing the pair,
  # so a failed rebuild rolls BOTH artifacts back with the same hash-check
  # discipline as the packages JSON. The loader (.nix) is generated once
  # (never edited afterwards): its only meaningful preimage is absence.
  txn_opt_snapshot() {
    OPT_TOUCHED=1
    if [[ -f $opt_json ]]; then
      OPT_JSON_PRE_EXISTS=1
      if [[ -r $opt_json ]]; then OPT_JSON_PRE=$(cat "$opt_json"); else OPT_JSON_PRE=$(sudo cat "$opt_json"); fi
    else
      OPT_JSON_PRE_EXISTS=0
      OPT_JSON_PRE=""
    fi
    OPT_NIX_PRE_EXISTS=0
    if [[ -f $opt_nix ]]; then OPT_NIX_PRE_EXISTS=1; fi
  }

  txn_opt_write() {
    # <new-json-content>: write the data file; create the loader if this
    # is the first opt write (byte-stable template — guarded by
    # checks.omarchy-nix-transactions against the flake's golden copy).
    txn_write_file "$opt_json" "$1"
    if ((OPT_NIX_PRE_EXISTS == 0)); then
      local loader
      loader=$(cat <<'OPTLOADER'
  # Managed by omarchy-nix — omarchy-nix-search "opt:" picks land in
  # omarchy-options.json next to this file; this loader folds them into
  # your NixOS configuration. Generated once by omarchy-nix-add; do not
  # edit. Import it from your flake (README: "Menu-set NixOS options"):
  #   imports = [ omarchy-nix.nixosModules.default ]
  #     ++ (if builtins.pathExists ./omarchy-options.nix then [ ./omarchy-options.nix ] else [ ]);
  # Delete both files to clear every pick.
  { lib, ... }:
  let
    json = builtins.fromJSON (builtins.readFile ./omarchy-options.json);
    option = path: value: lib.setAttrByPath (lib.splitString "." path) value;
  in
  {
    config = lib.mkIf (json != { }) (lib.mkMerge (lib.mapAttrsToList option json));
  }
  OPTLOADER
  )
      txn_write_file "$opt_nix" "$loader"
    fi
    txn_git_register
    if [[ -r $opt_json ]]; then OPT_JSON_POST_HASH=$(sha256sum "$opt_json" | cut -d' ' -f1); else OPT_JSON_POST_HASH=$(sudo sha256sum "$opt_json" | cut -d' ' -f1); fi
    echo "options post-hash: $OPT_JSON_POST_HASH" >>"$op_log"
  }

  txn_opt_restore() {
    (( ''${OPT_TOUCHED:-0} == 1 )) || return 0
    local now
    if [[ -f $opt_json ]]; then
      if [[ -r $opt_json ]]; then now=$(sha256sum "$opt_json" | cut -d' ' -f1); else now=$(sudo sha256sum "$opt_json" | cut -d' ' -f1); fi
    else
      now=absent
    fi
    if [[ $now != "$OPT_JSON_POST_HASH" ]]; then
      echo "rollback: options pair SKIPPED (omarchy-options.json changed by someone else: $now != $OPT_JSON_POST_HASH)" >>"$op_log"
      warn "omarchy-options.json changed since our write — leaving it untouched."
      return 1
    fi
    if ((OPT_JSON_PRE_EXISTS == 1)); then
      txn_write_file "$opt_json" "$OPT_JSON_PRE"
    else
      rm -f "$opt_json" 2>/dev/null || sudo rm -f "$opt_json"
    fi
    if ((OPT_NIX_PRE_EXISTS == 0)) && [[ -e $opt_nix ]]; then
      rm -f "$opt_nix" 2>/dev/null || sudo rm -f "$opt_nix"
    fi
    echo "rollback: restored options pair" >>"$op_log"
  }

  # txn_rollback — restore the preimage, but ONLY if the JSON still holds
  # exactly what this operation wrote (the held lock serializes cooperating
  # operations; the hash check protects against non-cooperating writers such
  # as a hand edit during the rebuild — we never revert someone else's
  # newer mutation).
  txn_rollback() {
    local now
    now=$(txn_hash)
    if [[ $now != "$TXN_POST_HASH" ]]; then
      echo "rollback: SKIPPED (json changed by someone else: $now != $TXN_POST_HASH)" >>"$op_log"
      warn "omarchy-packages.json changed since our write — leaving it untouched (preimage is in $op_log)."
      txn_opt_restore || true
      return 1
    fi
    if ((TXN_PREIMAGE_EXISTS)); then
      txn_write "$TXN_PREIMAGE"
    else
      rm -f "$json" 2>/dev/null || sudo rm -f "$json"
    fi
    echo "rollback: restored preimage" >>"$op_log"
    txn_opt_restore || true
    warn "Rebuild failed — your previous package list was restored."
  }

  # txn_rebuild — one rebuild per operation; failure rolls back (above),
  # unless the system profile already moved: nixos-rebuild can fail
  # AFTER installing the new generation (exit 4: activation finished with
  # failed units; a bootloader install error). The system then has the
  # change, so the JSON keeps it — a rollback would make the flake
  # disagree with the running system and the next rebuild would silently
  # undo it. OMARCHY_NIX_SYSTEM_PROFILE overrides the profile path for
  # checks only. OMARCHY_NIX_UPDATE_DRY_RUN=1 exercises the whole
  # transaction minus the rebuild (unchanged interface).
  txn_rebuild() {
    if [[ ''${OMARCHY_NIX_UPDATE_DRY_RUN:-} == 1 ]]; then
      echo "DRY-RUN: sudo nixos-rebuild ''${OMARCHY_NIX_REBUILD_CMD:-switch} --flake $flake_dir" | tee -a "$op_log"
      echo "result: dry-run" >>"$op_log"
      return 0
    fi
    local profile="''${OMARCHY_NIX_SYSTEM_PROFILE:-/nix/var/nix/profiles/system}" before rc=0
    before=$(readlink -e "$profile" 2>/dev/null) || before=""
    log "Rebuilding the system (this can take a minute or two)...  (full log: $op_log)"
    sudo nixos-rebuild "''${OMARCHY_NIX_REBUILD_CMD:-switch}" --flake "$flake_dir" 2>&1 | tee -a "$op_log" || rc=$?
    if ((rc == 0)); then
      echo "result: rebuild ok" >>"$op_log"
      return 0
    fi
    if [[ -n $before && $(readlink -e "$profile" 2>/dev/null) != "$before" ]]; then
      echo "result: rebuild failed (exit $rc) after the system profile switched — package list kept" >>"$op_log"
      die "Installed, but activation reported failures (nixos-rebuild exit $rc): the new system generation already contains this change, so the package list was kept to match it. See the full log: $op_log"
    fi
    echo "result: rebuild failed" >>"$op_log"
    txn_rollback || true
    die "Something went wrong during the rebuild — see the full log: $op_log"
  }
  EOF
  chmod 644 "$dest/bin/omarchy-nix-pkglib"

  # omarchy-nix-add / omarchy-nix-remove: menu-driven package management.
  # Writes omarchy-packages.json next to the consumer flake (shared
  # candidate resolution), then runs ONE nixos-rebuild per invocation so the
  # change applies immediately and visibly (upstream parity). Accepts
  # multiple ids per call (one transaction, one rebuild).
  cat >"$dest/bin/omarchy-nix-add" <<'EOF'
  #!/bin/bash
  # omarchy-nix: add catalog entries (or raw nixpkgs attributes) to
  # omarchy-packages.json and rebuild the system.

  set -euo pipefail
  source "$(dirname "''${BASH_SOURCE[0]}")/omarchy-nix-pkglib"

  (($# > 0)) || die "Usage: omarchy-nix-add <menu-entry-id|nixpkgs-attribute|opt:<option.path>=<json-value>> [more ids...]"

  # --- resolve every id first (read-only): catalog entries contribute their
  # pkgs/feature/configSeed; raw attributes get a best-effort nixpkgs check;
  # opt:<path>=<value> set NixOS options (validated as JSON here, as an
  # existing option at rebuild — a bad pick fails the rebuild and rolls the
  # JSON back).
  pkgs=()
  features=()
  seeds=()
  opt_paths=()
  opt_values=()
  for id in "$@"; do
    if [[ $id == opt:* ]]; then
      spec="''${id#opt:}"
      path="''${spec%%=*}"
      value="''${spec#*=}"
      if [[ -z $path || $path == "$spec" || $path != *.* ]]; then
        die "Usage: omarchy-nix-add opt:<option.path>=<json-value> — '$id' is not a dotted option path with a value. Nothing was changed."
      fi
      # Exactly one JSON value: plain `jq .` also accepts an empty value
      # and a stream like `1 2`, which only failed later, at --argjson
      # after the lock, with a raw jq error.
      if ! canonical=$(jq -cs 'if length == 1 then .[0] else error("not one value") end' <<<"$value" 2>/dev/null); then
        die "Sorry — the value for '$path' is not a single JSON value: '$value'. Use e.g. true, 3, \"text\" or [\"a\",\"b\"]. Nothing was changed."
      fi
      opt_paths+=("$path")
      opt_values+=("$canonical")
    elif jq -e --arg id "$id" '.entries[$id]' "$CATALOG" >/dev/null 2>&1; then
      mapfile -t _p < <(jq -r --arg id "$id" '.entries[$id].pkgs // [] | .[]' "$CATALOG")
      pkgs+=("''${_p[@]}")
      _f=$(jq -r --arg id "$id" '.entries[$id].feature // ""' "$CATALOG")
      [[ -z $_f ]] || features+=("$_f")
      _s=$(jq -r --arg id "$id" '.entries[$id].configSeed // ""' "$CATALOG")
      [[ -z $_s ]] || seeds+=("$_s")
    else
      if ! nix eval --quiet "nixpkgs#$id.name" &>/dev/null; then
        die "Sorry — '$id' was not found in nixpkgs (or nixpkgs is unreachable). Nothing was changed."
      fi
      pkgs+=("$id")
    fi
  done

  # --- one locked transaction for the whole batch --------------------------
  txn_begin omarchy-nix-add "$@"
  txn_read

  pkgs_json=$(printf '%s\n' "''${pkgs[@]:-}" | { grep -v '^$' || true; } | jq -R . | jq -sc 'unique')
  features_json=$(printf '%s\n' "''${features[@]:-}" | { grep -v '^$' || true; } | jq -R . | jq -sc 'unique')
  new=$(jq --argjson p "$pkgs_json" --argjson f "$features_json" '
    .packages = (((.packages // []) + $p) | unique)
    | .features = (((.features // []) + $f) | unique)
  ' <<<"$TXN_PREIMAGE")

  # opt: picks land in the options pair (omarchy-options.json + generated
  # loader) — a separate artifact with its own rollback (pkglib).
  opt_new=""
  opt_changed=0
  if ((''${#opt_paths[@]} > 0)); then
    txn_opt_snapshot
    if [[ -f $opt_json ]]; then
      if [[ -r $opt_json ]]; then opt_pre=$(cat "$opt_json"); else opt_pre=$(sudo cat "$opt_json"); fi
    else
      opt_pre='{}'
    fi
    jq -e 'type == "object"' <<<"$opt_pre" >/dev/null ||
      die "omarchy-options.json has an unexpected shape — fix or remove $opt_json. Nothing was changed. (log: $op_log)"
    opt_new=$opt_pre
    for i in "''${!opt_paths[@]}"; do
      opt_new=$(jq --arg p "''${opt_paths[$i]}" --argjson v "''${opt_values[$i]}" \
        '. + { ($p): $v }' <<<"$opt_new")
    done
    # Quote both sides: [[ x == y ]] pattern-matches the RHS, and JSON's
    # [] would form character classes (the pre-existing unquoted no-op
    # compares never fired in bash for the same reason).
    if [[ "$(jq -cS . <<<"$opt_new")" != "$(jq -cS . <<<"$opt_pre")" ]]; then
      opt_changed=1
    fi
  fi

  if [[ "$(jq -cS . <<<"$new")" == "$(jq -cS . <<<"$TXN_PREIMAGE")" ]] && ((opt_changed == 0)); then
    echo "result: no-op (already installed)" >>"$op_log"
    log "Already installed — everything requested is already in $(basename "$json"). Nothing to do."
    # Retry git registration in case a previous run's git add -N failed
    # (git-based flakes only snapshot tracked files).
    txn_git_register
    exit 0
  fi

  # An options-only op must not create an empty packages JSON: apply the
  # packages file only when it changed; the matching pre/post hashes keep
  # the rollback discipline coherent for the untouched artifact.
  if [[ "$(jq -cS . <<<"$new")" != "$(jq -cS . <<<"$TXN_PREIMAGE")" ]]; then
    txn_apply "$new"
  else
    TXN_PRE_HASH=$(txn_hash)
    TXN_POST_HASH=$TXN_PRE_HASH
  fi
  if [[ -n $opt_new ]]; then
    txn_opt_write "$opt_new"
  fi
  txn_rebuild

  # Upstream parity: seed default configs (e.g. alacritty) on first install.
  for _s in "''${seeds[@]:-}"; do
    [[ -n $_s && ! -e $HOME/.config/$_s ]] || continue
    cp -r --no-preserve=mode "$OMARCHY_PATH/default/$_s" "$HOME/.config/$_s" 2>/dev/null || true
  done

  # Refresh the package-search index in the background for omarchy-nix-search.
  # Close the inherited lock fd before starting it — otherwise the
  # (minutes-long) index build would keep the transaction lock held after
  # this script exits. setsid -f: its own session, so closing the floating
  # terminal (SIGHUP to its session) does not kill the refresh.
  (
    exec 9>&-
    setsid -f omarchy-nix-search --refresh </dev/null >/dev/null 2>&1 || true
  )

  log "Done — $* installed."
  EOF
  chmod +x "$dest/bin/omarchy-nix-add"

  cat >"$dest/bin/omarchy-nix-remove" <<'EOF'
  #!/bin/bash
  # omarchy-nix: remove catalog entries (raw nixpkgs attributes, or
  # menu-set option paths) from omarchy-packages.json / omarchy-options.json
  # and rebuild the system.

  set -euo pipefail
  source "$(dirname "''${BASH_SOURCE[0]}")/omarchy-nix-pkglib"

  # Interactive multi-select when no ids are given (tab toggles, enter runs
  # ONE transaction + ONE rebuild for all picks). Option picks live in
  # omarchy-options.json (next to the packages JSON) and are listed too.
  if (($# == 0)); then
    _jdir=$(resolve_flake_dir_or_die)
    [[ -f $_jdir/omarchy-packages.json || -f $_jdir/omarchy-options.json ]] ||
      die "Nothing to remove — neither omarchy-packages.json nor omarchy-options.json exists yet."
    mapfile -t _picked < <({
      jq -r '(.packages // [])[], (.features // [])[]' "$_jdir/omarchy-packages.json" 2>/dev/null || true
      jq -r 'keys[]' "$_jdir/omarchy-options.json" 2>/dev/null || true
    } | fzf --multi --prompt="Remove package> " --header="tab: multi-select, enter: remove all picks")
    ((''${#_picked[@]} > 0)) || exit 0
    set -- "''${_picked[@]}"
  fi

  # --- resolve every id: catalog entries expand to their pkgs/feature;
  # everything else is classified AFTER the locked read by membership in
  # the state files themselves, so a feature that is no longer (or not
  # yet) in the catalog (renamed upstream, hand edit) stays removable.
  # Options are classified first: option paths are dotted strings, and
  # package attribute paths can be dotted too — membership in
  # omarchy-options.json decides which it is.
  pkgs=()
  features=()
  opts=()
  raw=()
  for id in "$@"; do
    if jq -e --arg id "$id" '.entries[$id]' "$CATALOG" >/dev/null 2>&1; then
      mapfile -t _p < <(jq -r --arg id "$id" '.entries[$id].pkgs // [] | .[]' "$CATALOG")
      pkgs+=("''${_p[@]}")
      _f=$(jq -r --arg id "$id" '.entries[$id].feature // ""' "$CATALOG")
      [[ -z $_f ]] || features+=("$_f")
    else
      raw+=("$id")
    fi
  done

  # --- one locked transaction for the whole batch --------------------------
  txn_begin omarchy-nix-remove "$@"
  [[ -f $json || -f $opt_json ]] || die "Nothing to remove — neither omarchy-packages.json nor omarchy-options.json exists."
  txn_read

  opt_pre=""
  if [[ -f $opt_json ]]; then
    if [[ -r $opt_json ]]; then opt_pre=$(cat "$opt_json"); else opt_pre=$(sudo cat "$opt_json"); fi
    jq -e 'type == "object"' <<<"$opt_pre" >/dev/null ||
      die "omarchy-options.json has an unexpected shape — fix or remove $opt_json. Nothing was changed. (log: $op_log)"
  fi

  for id in "''${raw[@]:-}"; do
    [[ -n $id ]] || continue
    if [[ -n $opt_pre ]] && jq -e --arg id "$id" 'has($id)' <<<"$opt_pre" >/dev/null; then
      opts+=("$id")
    elif jq -e --arg id "$id" '.features // [] | index($id)' <<<"$TXN_PREIMAGE" >/dev/null; then
      features+=("$id")
    else
      pkgs+=("$id")
    fi
  done

  pkgs_json=$(printf '%s\n' "''${pkgs[@]:-}" | { grep -v '^$' || true; } | jq -R . | jq -sc 'unique')
  features_json=$(printf '%s\n' "''${features[@]:-}" | { grep -v '^$' || true; } | jq -R . | jq -sc 'unique')
  new=$(jq --argjson p "$pkgs_json" --argjson f "$features_json" '
    .packages = ((.packages // []) - $p)
    | .features = ((.features // []) - $f)
  ' <<<"$TXN_PREIMAGE")

  opt_new=""
  opt_changed=0
  if ((''${#opts[@]} > 0)); then
    txn_opt_snapshot
    opts_json=$(printf '%s\n' "''${opts[@]}" | jq -R . | jq -sc 'unique')
    opt_new=$(jq --argjson o "$opts_json" 'with_entries(select((.key | IN($o[])) | not))' <<<"$opt_pre")
    # Quote both sides: [[ x == y ]] pattern-matches the RHS, and JSON's
    # [] would form character classes (the pre-existing unquoted no-op
    # compares never fired in bash for the same reason).
    if [[ "$(jq -cS . <<<"$opt_new")" != "$(jq -cS . <<<"$opt_pre")" ]]; then
      opt_changed=1
    fi
  fi

  if [[ "$(jq -cS . <<<"$new")" == "$(jq -cS . <<<"$TXN_PREIMAGE")" ]] && ((opt_changed == 0)); then
    echo "result: no-op (not installed)" >>"$op_log"
    log "Not installed — nothing requested is in $(basename "$json"). Nothing to do."
    exit 0
  fi

  # Packages file only when it changed (an options-only removal must not
  # create an empty packages JSON); matching hashes keep rollback coherent.
  if [[ "$(jq -cS . <<<"$new")" != "$(jq -cS . <<<"$TXN_PREIMAGE")" ]]; then
    txn_apply "$new"
  else
    TXN_PRE_HASH=$(txn_hash)
    TXN_POST_HASH=$TXN_PRE_HASH
  fi
  if [[ -n $opt_new ]]; then
    txn_opt_write "$opt_new"
  fi
  txn_rebuild

  log "Done — $* removed."
  EOF
  chmod +x "$dest/bin/omarchy-nix-remove"

  # omarchy-nix-search: fzf over a cached nixpkgs index + a NixOS options
  # index -> omarchy-nix-add. Packages land in the JSON as attribute names;
  # options as opt:<path>=<json> entries (folded into config by the module).
  # Both indexes build on first use (slow, one-off) and refresh in the
  # background after every successful omarchy-nix-add rebuild. The options
  # index is built from THIS machine's <nixpkgs> (the module pins
  # nix.nixPath to the running system's nixpkgs), so the picker cannot
  # offer an option this machine cannot evaluate; it is re-built whenever
  # that nixpkgs version changes.
  cat >"$dest/bin/omarchy-nix-search" <<'EOF'
  #!/bin/bash
  # omarchy-nix: search nixpkgs packages AND NixOS options (fzf) and apply
  # the picks via ONE omarchy-nix-add transaction (tab multi-selects).

  set -euo pipefail

  INDEX_DIR="''${XDG_CACHE_HOME:-$HOME/.cache}/omarchy"
  INDEX="''${OMARCHY_NIX_INDEX_FILE:-$INDEX_DIR/nixpkgs-index-v2.tsv}"
  OPTS_INDEX="''${OMARCHY_NIX_OPTS_INDEX_FILE:-$INDEX_DIR/nixos-options-index-v1.tsv}"
  OPTS_VER="''${INDEX_DIR}/nixos-options-version"

  # Package index columns: name, description, version. Underscore-prefixed
  # attrs (nixpkgs naming for attrs that can't start with a digit, e.g.
  # _2bwm) sort LAST — upstream's pacman -Slq has no such artifacts.
  # Filename carries a version tag (v2) so a stale 2-column index from an
  # older script build is never picked up by the freshness check.
  # Both index builders write a unique temp next to the index and rename
  # it: a fixed "$INDEX.tmp" clashed with the background refresh an add
  # starts while a search was building the same index.
  build_index() {
    local tmp
    mkdir -p "$(dirname "$INDEX")"
    echo "Building the package index (first run only — this takes a minute)..." >&2
    tmp=$(mktemp "$INDEX.XXXXXX")
    if ! nix search nixpkgs "" --json 2>/dev/null |
      jq -r 'to_entries[] | [(.key | sub("^legacyPackages\\.[^.]+\\."; "")), (.value.description // ""), (.value.version // "")] | @tsv' |
      awk -F'\t' '{ print (($1 ~ /^_/) ? 1 : 0) "\t" $0 }' |
      LC_ALL=C sort -u |
      cut -f2- >"$tmp"; then
      rm -f -- "$tmp"
      return 1
    fi
    mv -f -- "$tmp" "$INDEX"
  }

  # Options index columns: path, type, default, example, description.
  # default/example are already JSON-encoded strings (toJSON on the Nix
  # side), so the pick prompt can offer the default verbatim; fields that
  # fail to evaluate (function defaults, throwing examples) are empty.
  # Every field is tryEval'd per option — one poisoned option must not
  # cost the whole index.
  build_opts_index() {
    local tmp
    mkdir -p "$INDEX_DIR" "$(dirname "$OPTS_INDEX")"
    echo "Building the NixOS options index (first run only — this takes a minute)..." >&2
    tmp=$(mktemp "$OPTS_INDEX.XXXXXX")
    if ! nix-instantiate --eval --strict --json -E '
      let
        ev = import <nixpkgs/nixos> { configuration = { }; };
        field = f: let r = builtins.tryEval f; in if r.success then r.value else null;
        row = o: {
          type = field (builtins.toString o.type.description);
          default = field (let v = o.default or null; in if v == null then null else builtins.toJSON v);
          example = field (let v = o.example or null; in if v == null then null else builtins.toJSON v);
          description = field (
            let d = o.description or null;
            in builtins.substring 0 500 (
              if builtins.isString d then d
              else if builtins.isAttrs d && d ? text then d.text
              else ""));
        };
      in builtins.mapAttrs
        (n: o: let r = builtins.tryEval (row o); in if r.success then r.value else null)
        ev.options' 2>/dev/null |
      jq -r 'to_entries[]
        | select(.value != null)
        | [ .key,
            (.value.type // ""),
            (if .value.default == null then "" else .value.default end),
            (if .value.example == null then "" else .value.example end),
            ((.value.description // "") | gsub("[\\t\\n\\r]"; " ")) ]
        | @tsv' |
      LC_ALL=C sort >"$tmp"; then
      rm -f -- "$tmp"
      return 1
    fi
    mv -f -- "$tmp" "$OPTS_INDEX"
    current_nixpkgs_version >"$OPTS_VER"
  }

  current_nixpkgs_version() {
    nix-instantiate --eval --raw -E '(import <nixpkgs/lib> {}).version' 2>/dev/null || true
  }

  opts_index_fresh() {
    local v
    [[ -f $OPTS_INDEX && -f $OPTS_VER ]] || return 1
    v=$(current_nixpkgs_version)
    [[ -n $v && $v == "$(cat "$OPTS_VER")" ]]
  }

  # Rows fed to fzf: a kind column (pkg/opt) prefixes both indexes. Empty
  # values survive the round-trip because cut (not read/IFS, which collapse
  # whitespace IFS) extracts fields on the way back.
  rows() {
    if [[ -f $INDEX ]]; then sed 's/^/pkg\t/' "$INDEX"; fi
    if [[ -f $OPTS_INDEX ]]; then sed 's/^/opt\t/' "$OPTS_INDEX"; fi
  }

  # Upstream parity (omarchy-pkg-install): names in the list, details in a
  # preview pane. Preview data comes from the indexes themselves (instant)
  # — a per-row nix eval would be far too slow.
  fzf_args=(
    --multi
    --prompt="Install package/option> "
    --header="tab: multi-select, enter: apply picks (pkg: add package, opt: set a NixOS option)"
    --delimiter='\t'
    --with-nth=1,2
    --preview 'case {1} in
      pkg) printf "Package: %s\nVersion: %s\n\n%s\n" {2} {4} {3} ;;
      opt) printf "NixOS option: %s\nType:     %s\nDefault:  %s\nExample:  %s\n\n%s\n" {2} {3} {4} {5} {6} ;;
    esac'
    --preview-label='alt-p: toggle description, alt-j/k: scroll'
    --preview-label-pos='bottom'
    --preview-window 'down:65%:wrap'
    --bind 'alt-p:toggle-preview'
    --bind 'alt-d:preview-half-page-down,alt-u:preview-half-page-up'
    --bind 'alt-k:preview-up,alt-j:preview-down'
    --color 'pointer:green,marker:green'
  )

  # Echo the chosen JSON value for an option row, or return 1 when the
  # user skips it. Booleans get a true/false menu, enums a choice menu
  # (type description "one of \"a\", \"b\""), everything else a validated
  # free-form JSON prompt — options are only written where they can be
  # written honestly; a skipped pick prints nothing and writes nothing.
  # The caller captures stdout, so the prompt's text goes to stderr
  # (where read -p and select already print): stdout is the value only.
  prompt_option_value() {
    local path=$1 type=$2 default=$3 example=$4 desc=$5 v choices=()
    {
      echo
      echo "NixOS option: $path"
      if [[ -n $type ]]; then echo "Type:     $type"; fi
      if [[ -n $default ]]; then echo "Default:  $default"; fi
      if [[ -n $example ]]; then echo "Example:  $example"; fi
      echo
      if [[ -n $desc ]]; then echo "$desc"; echo; fi
    } >&2
    if [[ $type == *boolean* ]]; then
      PS3="Value for $path: "
      select v in true false; do
        if [[ -n $v ]]; then break; fi
      done
      [[ -n $v ]] || return 1
      echo "$v"
      return 0
    fi
    if [[ $type == "one of"* ]]; then
      mapfile -t choices < <(grep -o '"[^"]*"' <<<"$type" | tr -d '"')
      if ((0 < ''${#choices[@]} && ''${#choices[@]} <= 12)); then
        PS3="Value for $path: "
        select v in "''${choices[@]}"; do
          if [[ -n $v ]]; then break; fi
        done
        [[ -n $v ]] || return 1
        jq -Rn --arg v "$v" '$v'
        return 0
      fi
    fi
    echo "JSON value for $path — e.g. true, 3, \"text\", [\"a\",\"b\"];" >&2
    echo "empty skips (set values too complex for JSON in your flake):" >&2
    read -e -r -p "> " v
    [[ -n ''${v//[[:space:]]/} ]] || return 1
    # Exactly one JSON value (plain `jq .` also accepts a stream like
    # `1 2`); anything else is tried as a string, like bare words.
    if ! jq -es 'length == 1' <<<"$v" >/dev/null 2>&1; then
      if jq -es 'length == 1' <<<"\"$v\"" >/dev/null 2>&1; then
        v="\"$v\""
      else
        echo "Not a single JSON value: $v — skipping $path." >&2
        return 1
      fi
    fi
    jq -c '.' <<<"$v"
  }

  case "''${1:-}" in
    --refresh)
      build_index
      if [[ -n $(current_nixpkgs_version) ]]; then
        build_opts_index
      fi
      exit 0
      ;;
    --filter)
      # Package-name completion mode (kept pkg-only: callers pipe names
      # straight into omarchy-nix-add).
      [[ -f $INDEX ]] || exit 1
      fzf --filter="''${2:-}" <"$INDEX" | cut -f1
      exit 0
      ;;
  esac

  [[ -f $INDEX ]] || build_index
  if [[ ! -f $OPTS_INDEX ]] || ! opts_index_fresh; then
    if [[ -n $(current_nixpkgs_version) ]]; then
      build_opts_index
    else
      echo "omarchy-nix: <nixpkgs> is not resolvable — searching packages only (rebuild once to pin nix.nixPath)." >&2
    fi
  fi

  mapfile -t picked < <(rows | fzf "''${fzf_args[@]}" || true)
  ((''${#picked[@]} > 0)) || exit 0

  args=()
  skipped=0
  for row in "''${picked[@]}"; do
    if [[ $(cut -d$'\t' -f1 <<<"$row") == pkg ]]; then
      args+=("$(cut -d$'\t' -f2 <<<"$row")")
      continue
    fi
    _path=$(cut -d$'\t' -f2 <<<"$row")
    _type=$(cut -d$'\t' -f3 <<<"$row")
    _default=$(cut -d$'\t' -f4 <<<"$row")
    _example=$(cut -d$'\t' -f5 <<<"$row")
    _desc=$(cut -d$'\t' -f6 <<<"$row")
    if value=$(prompt_option_value "$_path" "$_type" "$_default" "$_example" "$_desc"); then
      args+=("opt:$_path=$value")
    else
      skipped=1
    fi
  done
  ((''${#args[@]} > 0)) || exit 0
  ((skipped == 0)) || echo "(skipped options were not written — apply them in your flake)"
  exec omarchy-nix-add "''${args[@]}"
  EOF
  chmod +x "$dest/bin/omarchy-nix-search"

  # Dispatchers for Install/Remove -> Package so consumers can launch GUI
  # managers (e.g. nix-app-center) without spawning an empty terminal first.
  cat >"$dest/bin/omarchy-nix-package-install" <<'EOF'
  #!/bin/bash
  set -euo pipefail
  if [[ -n ''${OMARCHY_NIX_PACKAGE_INSTALL_CMD:-} ]]; then
    exec bash -lc "$OMARCHY_NIX_PACKAGE_INSTALL_CMD"
  fi
  exec omarchy-launch-floating-terminal-with-presentation omarchy-nix-search
  EOF
  sed -i 's/^    //' "$dest/bin/omarchy-nix-package-install"
  chmod +x "$dest/bin/omarchy-nix-package-install"

  cat >"$dest/bin/omarchy-nix-package-remove" <<'EOF'
  #!/bin/bash
  set -euo pipefail
  if [[ -n ''${OMARCHY_NIX_PACKAGE_REMOVE_CMD:-} ]]; then
    exec bash -lc "$OMARCHY_NIX_PACKAGE_REMOVE_CMD"
  fi
  exec omarchy-launch-floating-terminal-with-presentation omarchy-nix-remove
  EOF
  sed -i 's/^    //' "$dest/bin/omarchy-nix-package-remove"
  chmod +x "$dest/bin/omarchy-nix-package-remove"

  # Bundled nixos.system plugin + CLI helper. Installed with regular files
  # (no symlinks inside the plugin directory, as required by omarchy plugin validate).
  substitute ${nixosPluginSrc}/omarchy-nixos "$dest/bin/omarchy-nixos" \
    --subst-var-by python3 "${python3}/bin/python3" \
    --subst-var-by flock "${util-linux}/bin/flock"
  chmod +x "$dest/bin/omarchy-nixos"

  install -Dm644 ${nixosPluginSrc}/manifest.json "$dest/shell/plugins/panels/nixos/manifest.json"
  install -Dm644 ${nixosPluginSrc}/Model.js "$dest/shell/plugins/panels/nixos/Model.js"
  install -Dm644 ${nixosPluginSrc}/BarWidget.qml "$dest/shell/plugins/panels/nixos/BarWidget.qml"
  install -Dm644 ${nixosPluginSrc}/Panel.qml "$dest/shell/plugins/panels/nixos/Panel.qml"
  install -Dm644 ${nixosPluginSrc}/i18n/en.json "$dest/shell/plugins/panels/nixos/i18n/en.json"

  # Optional per-monitor bar/dock output filtering (`bar.screens` / `dock.screens`).
  # no-link: downstream multi-monitor UX extension (upstream closed #6231; guarded by exact-match patch)
  ${python3}/bin/python3 ${./patch-shell-screens.py} "$dest/shell"

  # Plymouth logo as standard desktop icon for Omarchy apps
  install -Dm644 default/plymouth/logo.png \
    "$out/share/icons/hicolor/256x256/apps/omarchy.png"

  # Nested Hyprland desktop entry
  mkdir -p "$out/share/applications"
  cat >"$out/share/applications/omarchy-nested.desktop" <<'EOF'
  [Desktop Entry]
  Name=Omarchy (Nested)
  GenericName=Wayland Desktop
  Comment=Launch Omarchy Hyprland desktop in a window inside GNOME or another desktop
  Exec=omarchy-nested
  Icon=omarchy
  Terminal=false
  Type=Application
  Categories=System;Utility;
  Keywords=omarchy;hyprland;desktop;wayland;
  StartupWMClass=hyprland
  EOF
  sed -i 's/^    //' "$out/share/applications/omarchy-nested.desktop"
  chmod 644 "$out/share/applications/omarchy-nested.desktop"

  # Nested Hyprland configuration template
  cat >"$dest/default/hypr/nested.lua" <<'EOF'
  -- Nested Omarchy session configuration for running inside GNOME or existing Wayland compositor
  dofile((os.getenv("OMARCHY_PATH") or "/run/current-system/sw/share/omarchy") .. "/default/hypr/bootstrap.lua")

  require("default.hypr.helpers")
  local require_optional = require("default.hypr.require_optional")

  -- Monitor for nested window: configure resolution from env or default to 2560x1440
  local res = os.getenv("OMARCHY_NESTED_RES") or "2560x1440"
  hl.config({
    monitor = {
      "WL-1," .. res .. "@60,auto,1"
    }
  })

  -- Load Omarchy defaults
  require("default.hypr.monitor-workspaces")
  require("default.hypr.envs")
  require("default.hypr.looknfeel")
  require("default.hypr.input")
  require("default.hypr.windows")

  if _G.omarchy_default_bindings ~= false then
    require("default.hypr.bindings.media")
    require("default.hypr.bindings.clipboard")
    require("default.hypr.bindings.tiling")
    require("default.hypr.bindings.utilities")
    require_optional.module("default.hypr.bindings.applications")
  end

  -- Custom exit and window control bindings for nested session
  o.bind("SUPER + SHIFT + ESCAPE", "Exit nested Hyprland", hl.dsp.exit())
  o.bind("SUPER, F", "Toggle window fullscreen", hl.dsp.fullscreen(0))
  o.bind("SUPER + SHIFT, F", "Toggle fake fullscreen", hl.dsp.fullscreen(1))

  -- Personal user overrides
  require_optional.module("hypr.looknfeel")
  require_optional.module("hypr.bindings")

  -- Theme
  require_optional.module("omarchy.current.theme.hyprland")

  -- Autostart: Launch Omarchy Quickshell safely without clobbering host systemd/D-Bus environment
  hl.on("hyprland.start", function()
    local omarchy_path = os.getenv("OMARCHY_PATH") or "/run/current-system/sw/share/omarchy"
    hl.exec_cmd("quickshell -n -p " .. omarchy_path .. "/shell")
    hl.exec_cmd("notify-send 'Omarchy Nested' 'Running (" .. res .. ") inside Wayland host.\nPress Super+F for window fullscreen, Super+Shift+Escape to exit.'")
  end)
  EOF
  sed -i 's/^    //' "$dest/default/hypr/nested.lua"
  chmod 644 "$dest/default/hypr/nested.lua"

  # omarchy-nested: launch script for nested session
  cat >"$dest/bin/omarchy-nested" <<'EOF'
  #!/usr/bin/env bash
  # Launch Omarchy in a nested Hyprland window inside GNOME or an existing Wayland session

  export OMARCHY_PATH="''${OMARCHY_PATH:-/run/current-system/sw/share/omarchy}"
  export PATH="$OMARCHY_PATH/bin:$PATH"

  if [[ "''${1:-}" =~ ^[0-9]+x[0-9]+$ ]]; then
    export OMARCHY_NESTED_RES="$1"
    shift
  elif [[ "''${1:-}" == "--ultrawide" || "''${1:-}" == "-u" ]]; then
    export OMARCHY_NESTED_RES="3440x1440"
    shift
  elif [[ "''${1:-}" == "--qhd" || "''${1:-}" == "-q" ]]; then
    export OMARCHY_NESTED_RES="2560x1440"
    shift
  elif [[ "''${1:-}" == "--fhd" || "''${1:-}" == "-f" ]]; then
    export OMARCHY_NESTED_RES="1920x1080"
    shift
  elif [[ -z "''${OMARCHY_NESTED_RES:-}" ]]; then
    export OMARCHY_NESTED_RES="2560x1440"
  fi

  CONFIG="$HOME/.config/hypr/nested.lua"
  if [[ ! -f "$CONFIG" ]]; then
    CONFIG="$OMARCHY_PATH/default/hypr/nested.lua"
  fi

  exec hyprland -c "$CONFIG" "$@"
  EOF
  sed -i 's/^    //' "$dest/bin/omarchy-nested"
  chmod +x "$dest/bin/omarchy-nested"

  runHook postInstall
''

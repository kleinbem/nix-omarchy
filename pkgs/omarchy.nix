# omarchy vendoring derivation.
#
# Packages the upstream basecamp/omarchy (quattro) tree at
# $out/share/omarchy — the NixOS analogue of pacman's /usr/share/omarchy.
#
# Design (Stage 2): this is a *vendoring* derivation, not a rewrite. We copy
# the upstream tree verbatim and make exactly one adjustment: the
# single-source-of-truth file `default/bash/env-bootstrap` is patched so its
# default OMARCHY_PATH points at $out/share/omarchy instead of the Arch
# /usr/share/omarchy. Every other consumer (62 bin scripts, the Lua Hyprland
# bootstrap, etc.) reads OMARCHY_PATH from the environment, which the NixOS
# module (Stage 3) sets as a session variable. Hardcoded /usr/share/omarchy
# references in operational scripts (omarchy-provision-user, omarchy-upgrade-*,
# omarchy-dev-link) are intentionally NOT patched: those are Arch/pacman
# lifecycle scripts that have no NixOS analogue and would require translation,
# which is explicitly out of scope (AGENTS.md: "vendor, don't rewrite").
#
# Path adaptation also covers:
#   - the systemd user units under default/systemd/user/ (8 since the
#     33783b1 revert of the USB/Thunderbolt approval feature; /usr/bin/* and
#     /usr/share/omarchy → store paths). Unit semantics, [Install] targets,
#     and ordering are left untouched.
#   - install/user/xcompose.sh (hardcoded include path for default/xcompose).
#   - install/user/mise{,-work}.sh: no-op stubs. Upstream has no per-step
#     omarchy-done markers for these (only top-level finalize-user /
#     first-run-user + invitation markers); without a no-op they abort
#     finalize-user under set -e before keyring/xdg steps. mise is Arch
#     packaging (/opt/packages tarballs) and out of scope for this port.
#   - install/ + applications/ are vendored so omarchy-provision-first-run /
#     omarchy-provision-user / omarchy-refresh-applications resolve
#     $OMARCHY_PATH/install and $OMARCHY_PATH/applications (OMARCHY_INSTALL
#     defaults to $OMARCHY_PATH/install).
#   - store→$HOME copies in bin/ and install/user/hardware/: add
#     --no-preserve=mode so cp does not inherit the store's 444/555 modes
#     (which break theme swaps, config refresh, and branding edits).
#   - Update/Install/Remove (P4): pacman-coupled bin scripts become NixOS-
#     native or no-op stubs; omarchy-update-system-pkgs runs
#     `nix flake update` + `nixos-rebuild switch` against the consumer
#     flake; menu install.package/remove.package call the nix-native
#     pickers (omarchy-nix-search / omarchy-nix-remove), the AUR entry is
#     deleted outright.
{
  omarchy-src,
  version,
  stdenv,
  lib,
  fcitx5,
  bluez-tools,
  pipewire,
  systemd,
  tailscale,
  writeText,
  glib,
  makeWrapper,
  python3,
  nodejs,
  bash,
  coreutils,
  util-linux,
  gnugrep,
  # omarchy-hyprland-titlebars plugin: the vendored default/hypr/
  # workspace-modes.lua loads titlebars.so from a fixed /usr/lib path on
  # Arch; substitute this derivation's store path (see postPatch).
  hyprlandTitlebars,
}:

let
  # omarchy-file-select is the tree's only Python script: it needs
  # pygobject3 (gi.repository.Gio/GLib) at runtime. The withPackages
  # interpreter is substituted into its /usr/bin/python3 shebang in postPatch
  # (the automatic patchShebangs cannot resolve /usr/bin/python3 without
  # python on the fixup PATH, so we substitute explicitly).
  pythonWithGi = python3.withPackages (ps: [ ps.pygobject3 ]);

  # The menu icon font is patched in postPatch (the ZCode mark, U+E90F — see
  # pkgs/omarchy-icons/), which needs fontTools. Referenced by store path, so
  # this never reaches the runtime closure.
  pythonWithFonttools = python3.withPackages (ps: [ ps.fonttools ]);

  # Classification of Arch system mutators: declarative-note
  # scripts become generated stubs below; checks.omarchy-runtime enforces
  # the manifest against the packaged tree (fail-closed on new upstream
  # mutators at bump time).
  runtimeManifest = import ./omarchy-runtime-manifest.nix;

  nixosPluginSrc = builtins.path {
    path = ./nixos-plugin;
    name = "omarchy-nixos-plugin";
  };

  # Menu lines for cataloged coding agents/apps that upstream does not ship in
  # default/omarchy/omarchy-menu.jsonc, inserted after install.ai.cli.ollama in
  # postPatch (the catalog-consistency check requires every catalog id to
  # appear in the menu).
  agentMenuEntries = writeText "agent-menu-entries.jsonc" ''
    "install.ai.pi": {"icon":"󱚤","label":"Pi","when":"! omarchy-pkg-present pi-coding-agent","action":"omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.pi'"},
    "install.ai.hermes": {"icon":"󱚤","label":"Hermes","when":"! omarchy-pkg-present hermes","action":"omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.hermes'"},
    "install.ai.zcode": {"icon":"","iconFont":"omarchy","label":"ZCode","disabled":"omarchy-pkg-present z-code-bin","action":"omarchy-launch-floating-terminal-with-presentation 'omarchy-nix-add install.ai.zcode'"},
  '';
in

stdenv.mkDerivation (_finalAttrs: {
  pname = "omarchy";
  # The upstream `version` file (e.g. "4.0.0.alpha") carries a trailing
  # newline; trim it so `nix derivation show` and meta.position stay clean.
  version = lib.trim version;

  src = omarchy-src;

  # Pass large phase scripts via files so postPatch/installPhase stay clear of
  # Linux's 128 KiB per-env-var MAX_ARG_STRLEN ceiling.
  passAsFile = [
    "postPatchScript"
    "installPhaseScript"
  ];
  postPatch = ''source "$postPatchScriptPath"'';
  installPhase = ''source "$installPhaseScriptPath"'';

  # Patch the single source of truth for OMARCHY_PATH so the packaged default
  # resolves to this derivation's output; path-adapt systemd user units too.
  postPatchScript = import ./omarchy-post-patch.nix {
    inherit
      lib
      fcitx5
      bluez-tools
      pipewire
      systemd
      tailscale
      writeText
      glib
      python3
      nodejs
      bash
      coreutils
      util-linux
      gnugrep
      hyprlandTitlebars
      pythonWithGi
      pythonWithFonttools
      runtimeManifest
      nixosPluginSrc
      agentMenuEntries
      ;
  };

  # No configure/build step — the upstream tree is consumed as-is.
  dontConfigure = true;
  dontBuild = true;

  installPhaseScript = import ./omarchy-install-phase.nix {
    inherit
      lib
      bash
      coreutils
      gnugrep
      nodejs
      python3
      systemd
      tailscale
      util-linux
      writeText
      runtimeManifest
      nixosPluginSrc
      pythonWithGi
      ;
  };

  # Gio/GLib clients get their interpreter and typelibs per executable,
  # without changing the session's Python environment.
  nativeBuildInputs = [ makeWrapper ];

  postFixup = ''
    for command in omarchy-file-select omarchy-dev-notification-demo; do
      wrapProgram "$out/share/omarchy/bin/$command" \
        --prefix GI_TYPELIB_PATH : ${glib}/lib/girepository-1.0
    done
  '';

  meta = {
    description = "Vendored basecamp/omarchy (Quattro) tree for NixOS";
    homepage = "https://github.com/basecamp/omarchy";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    # The output is data-only (no bin/ at the top level — the scripts live
    # under share/omarchy/bin and are dispatched via $OMARCHY_PATH). NixOS
    # buildEnv links a package's outputs into /run/current-system/sw based on
    # this attribute; without it the share/ tree is silently dropped and
    # $OMARCHY_PATH would point at a store path that is never on the system
    # profile. Explicitly request the single `out` output.
    outputsToInstall = [ "out" ];
  };
})

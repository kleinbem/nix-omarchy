# Behavioral and packaging tests for the bundled omarchy.nixos shell plugin,
# bin/omarchy-nixos, the package-command dispatchers, and omarchy.commands.*
# session environment wiring.
{
  self,
  nixpkgs,
  pkgs,
  system,
  ...
}:
let
  inherit (pkgs) lib;
  omarchyPkg = self.packages.${system}.omarchy;
  mkConfig =
    extra:
    (nixpkgs.lib.nixosSystem {
      inherit pkgs;
      modules = [
        self.nixosModules.default
        {
          omarchy.enable = true;
          system.stateVersion = "26.05";
        }
        extra
      ];
    }).config;

  defaultCfg = mkConfig { };
  hookedCfg = mkConfig {
    omarchy.flakeDir = "/srv/my-flake";
    omarchy.commands = {
      apply = ''cd '/srv/my-flake' && just dev::apply "$HOME"'';
      update = "nh os switch --update";
      rollback = "nh os rollback";
      packageInstall = "uwsm-app -- nix-app-center";
      packageRemove = "uwsm-app -- nix-app-center --installed";
      updateAvailable = "test -f /tmp/pending";
    };
  };

  defaultEnvd = defaultCfg.environment.etc."environment.d/50-omarchy.conf".text;
  hookedEnvd = hookedCfg.environment.etc."environment.d/50-omarchy.conf".text;
  hookedUwsm = hookedCfg.environment.etc."xdg/uwsm/env.d/10-omarchy".text;
in
assert !(lib.hasInfix "OMARCHY_NIX_FLAKE" defaultEnvd);
assert !(lib.hasInfix "OMARCHY_NIX_APPLY_CMD" defaultEnvd);
assert lib.hasInfix ''OMARCHY_NIX_FLAKE="/srv/my-flake"'' hookedEnvd;
assert lib.hasInfix ''OMARCHY_NIX_APPLY_CMD="cd '/srv/my-flake' && just dev::apply \"$$HOME\""''
  hookedEnvd;
assert lib.hasInfix "OMARCHY_NIX_PACKAGE_INSTALL_CMD=" hookedUwsm;
assert lib.hasInfix "export OMARCHY_NIX_ROLLBACK_CMD=" hookedCfg.environment.extraInit;
pkgs.runCommand "omarchy-nixos-plugin-check"
  {
    nativeBuildInputs = [
      pkgs.jq
      pkgs.nodejs
      pkgs.python3
    ];
  }
  ''
    set -euo pipefail
    fail() { echo "FAIL: $*" >&2; exit 1; }

    root=${omarchyPkg}/share/omarchy
    plugin="$root/shell/plugins/panels/nixos"
    bin="$root/bin"

    # 1. Plugin packaging: regular files only (no symlinks inside plugin dir),
    # omarchy-plugin-validate passes, and explicit Text.PlainText on every Text {} block.
    [[ -d "$plugin" ]] || fail "missing plugin directory: $plugin"
    symlinks=$(find "$plugin" -type l)
    [[ -z "$symlinks" ]] || fail "symlinks inside plugin dir break omarchy plugin validate: $symlinks"

    PATH="${pkgs.jq}/bin:${pkgs.findutils}/bin:$PATH" "$bin/omarchy-plugin-validate" "$plugin" ||
      fail "omarchy-plugin-validate failed on $plugin"

    jq -e '.id == "nixos.system" and (.kinds | index("panel")) != null and (.kinds | index("bar-widget")) != null' \
      "$plugin/manifest.json" >/dev/null || fail "bad manifest.json"

    python3 - "$plugin/BarWidget.qml" "$plugin/Panel.qml" <<'PY'
    import re, sys
    for path in sys.argv[1:]:
        text = open(path, encoding="utf-8").read()
        for m in re.finditer(r"\bText\s*\{", text):
            # Extract balanced braces for this Text block and require PlainText.
            depth, i = 0, m.end() - 1
            while i < len(text):
                if text[i] == "{":
                    depth += 1
                elif text[i] == "}":
                    depth -= 1
                    if depth == 0:
                        block = text[m.start():i + 1]
                        if "textFormat: Text.PlainText" not in block:
                            raise SystemExit(f"{path}: Text block missing Text.PlainText:\n{block}")
                        break
                i += 1
    PY

    # 2. Model.js markup neutralization and JSON bounding.
    node - "$plugin/Model.js" <<'JS'
    const fs = require("fs");
    const vm = require("vm");
    const src = fs.readFileSync(process.argv[2], "utf8").replace(/^\.pragma\s+library\s*/m, "");
    const ctx = {};
    vm.runInNewContext(src, ctx);
    const sanitized = ctx.plainSafe('<img src="https://evil.invalid/x">&\nnext');
    if (sanitized.includes("<") || sanitized.includes(">") || sanitized.includes("&") || sanitized.includes("\n")) {
      throw new Error("plainSafe left markup/newline intact: " + sanitized);
    }
    const st = ctx.parseStatus(JSON.stringify({
      nixosVersion: "26.05",
      currentGeneration: 42,
      rebootRequired: false,
      acknowledgedEpochMs: 100,
      lastRun: { action: "apply", state: "succeeded", finishedEpochMs: 200, logTail: ["a", "b"] },
      generations: [{ number: 42, isoDate: "2026-12-06 12:00", nixosVersion: "26.05", isCurrent: true }]
    }));
    if (!ctx.isUnreadSuccess(st)) throw new Error("expected unread success");
    st.acknowledgedEpochMs = 200;
    if (ctx.isUnreadSuccess(st)) throw new Error("expected acknowledged success to clear");
    st.lastRun.state = "failed";
    st.lastRun.finishedEpochMs = 300;
    if (!ctx.isUnreadFailure(st)) throw new Error("expected unread failure");
    st.acknowledgedEpochMs = 300;
    if (ctx.isUnreadFailure(st)) throw new Error("expected acknowledged failure to clear");
    JS

    # 3. omarchy-nixos status --json against synthetic system links.
    export HOME="$TMPDIR/home"
    export XDG_STATE_HOME="$HOME/.local/state"
    export OMARCHY_PATH="$root"
    export PATH="$bin:$PATH"
    mkdir -p "$HOME" "$TMPDIR/flake" "$TMPDIR/profiles" "$TMPDIR/k1" "$TMPDIR/k2"
    : >"$TMPDIR/flake/flake.nix"
    : >"$TMPDIR/k1/bzImage"
    : >"$TMPDIR/k2/bzImage"

    mkdir -p "$TMPDIR/store-g11" "$TMPDIR/store-g12" "$TMPDIR/store-g13"
    echo "26.05.1111" >"$TMPDIR/store-g11/nixos-version"
    echo "26.05.2222" >"$TMPDIR/store-g12/nixos-version"
    echo "26.05.3333" >"$TMPDIR/store-g13/nixos-version"
    ln -s ../k1/bzImage "$TMPDIR/store-g11/kernel"
    ln -s ../k1/bzImage "$TMPDIR/store-g12/kernel"
    ln -s ../k2/bzImage "$TMPDIR/store-g13/kernel"

    ln -s "$TMPDIR/store-g11" "$TMPDIR/profiles/system-11-link"
    ln -s "$TMPDIR/store-g12" "$TMPDIR/profiles/system-12-link"
    ln -s "$TMPDIR/store-g13" "$TMPDIR/profiles/system-13-link"
    ln -s system-12-link "$TMPDIR/profiles/system"

    run_status() {
      OMARCHY_NIX_FLAKE="$TMPDIR/flake" \
        OMARCHY_NIX_BOOTED_SYSTEM="$1" \
        OMARCHY_NIX_CURRENT_SYSTEM="$2" \
        OMARCHY_NIX_SYSTEM_PROFILE="$TMPDIR/profiles/system" \
        "$bin/omarchy-nixos" status --json
    }

    # Clean booted == current == profile (gen 12)
    s1=$(run_status "$TMPDIR/store-g12" "$TMPDIR/store-g12")
    jq -e '.currentGeneration == 12 and .rebootRequired == false and (.generations | length) == 3 and .generations[0].number == 13' <<<"$s1" >/dev/null ||
      fail "clean status mismatch: $s1"

    # Staged boot generation (profile -> 13, current -> 12)
    ln -sfn system-13-link "$TMPDIR/profiles/system"
    s2=$(run_status "$TMPDIR/store-g12" "$TMPDIR/store-g12")
    jq -e '.rebootRequired == true and .rebootReason == "staged" and .profileGeneration == 13' <<<"$s2" >/dev/null ||
      fail "staged status mismatch: $s2"

    # Kernel update after live switch (booted -> 12 [k1], current & profile -> 13 [k2])
    s3=$(run_status "$TMPDIR/store-g12" "$TMPDIR/store-g13")
    jq -e '.rebootRequired == true and .rebootReason == "kernel" and .currentGeneration == 13' <<<"$s3" >/dev/null ||
      fail "kernel status mismatch: $s3"

    # Duplicate-closure rollback (gen 11 and gen 14 share store-g11, profile -> 11)
    ln -s "$TMPDIR/store-g11" "$TMPDIR/profiles/system-14-link"
    ln -sfn system-11-link "$TMPDIR/profiles/system"
    s3_dup=$(run_status "$TMPDIR/store-g11" "$TMPDIR/store-g11")
    jq -e '.currentGeneration == 11 and ([.generations[] | select(.isCurrent) | .number] == [11])' <<<"$s3_dup" >/dev/null ||
      fail "duplicate-closure rollback generation mismatch: $s3_dup"
    rm -f "$TMPDIR/profiles/system-14-link"
    ln -sfn system-13-link "$TMPDIR/profiles/system"

    # 4. Recorded apply, ANSI stripping, failure capture, pre-build log clearing, and ack.
    OMARCHY_NIXOS_DIRECT=1 OMARCHY_NIX_APPLY_CMD=$'printf "\\e[32mapplied-ok\\e[0m\\n"' \
      "$bin/omarchy-nixos" apply >/dev/null
    s4=$(run_status "$TMPDIR/store-g13" "$TMPDIR/store-g13")
    jq -e '.lastRun.state == "succeeded" and .lastRun.action == "apply" and (.lastRun.logTail | index("applied-ok")) != null' <<<"$s4" >/dev/null ||
      fail "recorded apply success mismatch: $s4"
    fin=$(jq -r '.lastRun.finishedEpochMs' <<<"$s4")
    "$bin/omarchy-nixos" ack "$fin"
    s4_ack=$(run_status "$TMPDIR/store-g13" "$TMPDIR/store-g13")
    jq -e --argjson fin "$fin" '.acknowledgedEpochMs == $fin' <<<"$s4_ack" >/dev/null ||
      fail "ack mismatch: $s4_ack"

    # Pre-build flake resolution failure must not leave the previous run's "applied-ok" log intact.
    rc=0
    OMARCHY_NIXOS_DIRECT=1 OMARCHY_NIX_FLAKE="$TMPDIR/missing-flake" \
      "$bin/omarchy-nixos" apply >/dev/null 2>&1 || rc=$?
    [[ $rc != 0 ]] || fail "expected missing flake apply to fail"
    s4_pre=$(run_status "$TMPDIR/store-g13" "$TMPDIR/store-g13")
    jq -e '.lastRun.state == "failed" and ((.lastRun.logTail | index("applied-ok")) == null)' <<<"$s4_pre" >/dev/null ||
      fail "stale log survived pre-build failure: $s4_pre"

    rc=0
    OMARCHY_NIXOS_DIRECT=1 OMARCHY_NIX_APPLY_CMD='echo apply-boom; exit 7' \
      "$bin/omarchy-nixos" apply >/dev/null 2>&1 || rc=$?
    [[ $rc == 7 ]] || fail "expected exit 7 from failed apply, got $rc"
    s5=$(run_status "$TMPDIR/store-g13" "$TMPDIR/store-g13")
    jq -e '.lastRun.state == "failed" and .lastRun.exitCode == 7 and (.lastRun.logTail | index("apply-boom")) != null' <<<"$s5" >/dev/null ||
      fail "recorded apply failure mismatch: $s5"

    # Recorded panel update delegates to omarchy-update and records its status + log.
    mkdir -p "$TMPDIR/stub-bin"
    cat >"$TMPDIR/stub-bin/omarchy-update" <<'EOF'
    #!/bin/sh
    echo "full-update-workflow-ran"
    exit 0
    EOF
    chmod +x "$TMPDIR/stub-bin/omarchy-update"
    PATH="$TMPDIR/stub-bin:$PATH" OMARCHY_NIXOS_DIRECT=1 "$bin/omarchy-nixos" update >/dev/null
    s6=$(run_status "$TMPDIR/store-g13" "$TMPDIR/store-g13")
    jq -e '.lastRun.state == "succeeded" and .lastRun.action == "update" and (.lastRun.logTail | index("full-update-workflow-ran")) != null' <<<"$s6" >/dev/null ||
      fail "recorded update mismatch: $s6"

    # 5. Package / update / update-available command hooks.
    got_install=$(OMARCHY_NIX_PACKAGE_INSTALL_CMD='printf pkg-install-hook' "$bin/omarchy-nix-package-install")
    [[ $got_install == "pkg-install-hook" ]] || fail "packageInstall hook: $got_install"

    got_remove=$(OMARCHY_NIX_PACKAGE_REMOVE_CMD='printf pkg-remove-hook' "$bin/omarchy-nix-package-remove")
    [[ $got_remove == "pkg-remove-hook" ]] || fail "packageRemove hook: $got_remove"

    if "$bin/omarchy-update-available" >/dev/null 2>&1; then
      fail "default omarchy-update-available must exit non-zero"
    fi
    OMARCHY_NIX_UPDATE_AVAILABLE_CMD='exit 0' "$bin/omarchy-update-available" ||
      fail "updateAvailable hook exit 0 did not propagate"

    got_upd=$(OMARCHY_NIX_UPDATE_CMD='printf custom-update-ran' "$bin/omarchy-update-system-pkgs")
    grep -q "custom-update-ran" <<<"$got_upd" || fail "update hook did not run: $got_upd"

    rc=0
    OMARCHY_NIX_UPDATE_CMD='exit 9' "$bin/omarchy-update-system-pkgs" >/dev/null 2>&1 || rc=$?
    [[ $rc == 9 ]] || fail "expected exit 9 from failing OMARCHY_NIX_UPDATE_CMD, got $rc"

    # flake.nix file path is canonicalized to its directory for hooks, and
    # invalid explicit OMARCHY_NIX_FLAKE fails closed even with a custom hook.
    canon_flake=$(cd "$TMPDIR/flake" && pwd -P)
    got_canon=$(OMARCHY_NIX_FLAKE="$TMPDIR/flake/flake.nix" OMARCHY_NIX_UPDATE_CMD='printf "FLAKE=%s\n" "$OMARCHY_NIX_FLAKE"' "$bin/omarchy-update-system-pkgs")
    grep -Fq "FLAKE=$canon_flake" <<<"$got_canon" || fail "hook did not receive canonical flake dir: $got_canon"

    if OMARCHY_NIX_FLAKE="$TMPDIR/no-such-flake" OMARCHY_NIX_UPDATE_CMD='printf should-not-run' "$bin/omarchy-update-system-pkgs" >/dev/null 2>&1; then
      fail "invalid explicit OMARCHY_NIX_FLAKE must fail closed in update hook"
    fi

    # 6. Per-monitor bar/dock screen filters (BarModel, DockModel, Delivery).
    node - "$root/shell/plugins/bar/BarModel.js" \
            "$root/shell/plugins/dock/DockModel.js" \
            "$root/shell/plugins/notifications/Delivery.js" <<'JS'
    const assert = require("assert");
    const fs = require("fs");
    const vm = require("vm");
    const [barPath, dockPath, deliveryPath] = process.argv.slice(2);
    const loadQmlJs = (p) => {
      const src = fs.readFileSync(p, "utf8").replace(/^\.(?:pragma|import)\b.*$/gm, "");
      const mod = { exports: {} };
      return vm.runInThisContext(
        "(function(module, exports) {\n" +
          src +
          "\nreturn typeof barThickness === 'function' ? Object.assign(module.exports, { barThickness }) : module.exports;\n})"
      )(mod, mod.exports);
    };
    const BarModel = loadQmlJs(barPath);
    const DockModel = loadQmlJs(dockPath);
    const Delivery = loadQmlJs(deliveryPath);

    const screens = [{ name: "HDMI-A-1" }, { name: "DP-2" }];
    assert.deepStrictEqual(BarModel.filterScreens(screens, []), screens);
    assert.deepStrictEqual(BarModel.filterScreens(screens, null), screens);
    assert.deepStrictEqual(BarModel.filterScreens(screens, ["HDMI-A-1"]), [{ name: "HDMI-A-1" }]);
    // QML sequence-like object (numeric indices + length, non-Array).
    assert.deepStrictEqual(BarModel.filterScreens(screens, { 0: "HDMI-A-1", length: 1 }), [{ name: "HDMI-A-1" }]);
    assert.deepStrictEqual(BarModel.filterScreens(screens, "HDMI-A-1"), screens);
    // Fail-safe: when no connected screen matches, fall back to all screens.
    assert.deepStrictEqual(BarModel.filterScreens(screens, ["eDP-99"]), screens);

    assert.deepStrictEqual(DockModel.filterScreens(screens, ["HDMI-A-1"]), [{ name: "HDMI-A-1" }]);
    assert.deepStrictEqual(DockModel.filterScreens(screens, { 0: "HDMI-A-1", length: 1 }), [{ name: "HDMI-A-1" }]);
    assert.deepStrictEqual(DockModel.filterScreens(screens, ["eDP-99"]), screens);

    assert.strictEqual(BarModel.isBarLocked(null), false);
    assert.strictEqual(BarModel.isBarLocked({}), false);
    assert.strictEqual(BarModel.isBarLocked({ locked: "true" }), false);
    assert.strictEqual(BarModel.isBarLocked({ locked: true }), true);

    assert.strictEqual(BarModel.barSizeFor({ "HDMI-A-1": 26, "DP-2": 0 }, "HDMI-A-1", 26), 26);
    assert.strictEqual(BarModel.barSizeFor({ "HDMI-A-1": 26, "DP-2": 0 }, "DP-2", 26), 0);
    assert.strictEqual(BarModel.barSizeFor({ "DP-2": null, "DP-3": "", "DP-4": false }, "DP-2", 26), 26);
    assert.strictEqual(BarModel.barSizeFor({ "DP-2": null, "DP-3": "", "DP-4": false }, "DP-3", 26), 26);
    assert.strictEqual(BarModel.barSizeFor({ "DP-2": null, "DP-3": "", "DP-4": false }, "DP-4", 26), 26);
    assert.strictEqual(BarModel.barSizeFor({ "HDMI-A-1": 26 }, "UNKNOWN", 26), 26);

    const mockBar = {
      barHidden: false,
      barSize: 26,
      barSizeFor: (name) => BarModel.barSizeFor({ "HDMI-A-1": 26, "DP-2": 0 }, name, 26),
    };
    assert.strictEqual(Delivery.barThickness(mockBar, "HDMI-A-1", 26), 26);
    assert.strictEqual(Delivery.barThickness(mockBar, "DP-2", 26), 0);
    assert.strictEqual(Delivery.barThickness({ barHidden: false, barSize: 0 }, "DP-2", 26), 26);

    // BackgroundIntro frameStatus spawn-failure state machine:
    // verify initial 3 failures, intermittent failures reset by onStarted,
    // and success followed by 3 failed starts (where only runningChanged(false) fires).
    const introQml = fs.readFileSync("${omarchyPkg}/share/omarchy/shell/services/BackgroundIntro.qml", "utf8");
    const startedMatch = introQml.match(/onStarted:\s*\{([\s\S]*?)\n    \}/);
    const runningMatch = introQml.match(/onRunningChanged:\s*\{([\s\S]*?)\n    \}/);
    assert.ok(startedMatch && runningMatch, "missing patched frameStatus handlers in BackgroundIntro.qml");
    const makeProbe = () => {
      const state = {
        didStart: false,
        consecutiveFailures: 0,
        token: "",
        running: false,
        stopped: 0,
        revealed: 0,
      };
      const root = { themeToken: "t1", cover: true, revealTheme: () => { state.revealed += 1; } };
      const framePoll = { stop: () => { state.stopped += 1; } };
      const runStarted = new Function("state", "root", "with (state) { " + startedMatch[1] + " }");
      const runChanged = new Function("state", "root", "framePoll", "with (state) { " + runningMatch[1] + " }");
      return {
        state,
        failSpawn: () => { state.running = false; runChanged(state, root, framePoll); },
        succeedSpawn: () => {
          state.running = true;
          runChanged(state, root, framePoll);
          runStarted(state, root);
          state.running = false;
          runChanged(state, root, framePoll);
        },
      };
    };
    const p1 = makeProbe();
    p1.failSpawn(); p1.failSpawn();
    assert.strictEqual(p1.state.stopped, 0);
    p1.failSpawn();
    assert.strictEqual(p1.state.stopped, 1);
    assert.strictEqual(p1.state.revealed, 1);

    const p2 = makeProbe();
    p2.failSpawn(); p2.failSpawn();
    p2.succeedSpawn();
    assert.strictEqual(p2.state.didStart, false);
    assert.strictEqual(p2.state.consecutiveFailures, 0);
    p2.failSpawn(); p2.failSpawn();
    assert.strictEqual(p2.state.stopped, 0);
    p2.failSpawn();
    assert.strictEqual(p2.state.stopped, 1);
    JS

    grep -qF 'if (root.locked) return' "$root/shell/plugins/bar/Bar.qml" ||
      fail "Bar.qml missing root.locked guard"
    grep -qF 'var started = didStart' "$root/shell/services/BackgroundIntro.qml" ||
      fail "BackgroundIntro.qml missing didStart spawn-failure guard"
    grep -qF 'consecutiveFailures = 0' "$root/shell/services/BackgroundIntro.qml" ||
      fail "BackgroundIntro.qml missing consecutiveFailures reset"

    echo "omarchy-nixos-plugin check OK"
    touch "$out"
  ''

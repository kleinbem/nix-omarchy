# Architecture

High-level vendoring architecture and module boundaries for `nix-omarchy` (`omarchy-nix`).

## System Overview

```mermaid
flowchart LR
  Upstream["Pinned omacom/omarchy Source (flake.lock)"] --> Pkgs["pkgs/ (Packaged Omarchy Assets & Scripts)"]
  Pkgs --> Modules["modules/ (NixOS & Home-Manager Desktop Wiring)"]
  Config["config.nix + templates/"] --> Modules
  Modules --> Tests["tests/ + example/"]
```

## Layout & Key Entry Points

| Path | Role | Key Entry Points |
|---|---|---|
| `flake.nix`, `config.nix` | Pins upstream `omarchy-src` and exports NixOS/Home-Manager modules, packages, templates, and checks. | `flake.nix`, `config.nix` |
| `pkgs/` | Derivations packaging vendored upstream Omarchy themes, scripts, and Quickshell/Hyprland assets (`pkgs/omarchy.nix` with phase helpers `omarchy-post-patch.nix` and `omarchy-install-phase.nix`). | `pkgs/omarchy.nix`, `pkgs/omarchy-post-patch.nix`, `pkgs/omarchy-install-phase.nix` |
| `modules/` | NixOS and Home-Manager integration modules wiring vendored Omarchy into a desktop session (`modules/nixos/default.nix`, `modules/nixos/packages.nix`, `modules/home-manager/default.nix`). | `modules/nixos/default.nix`, `modules/nixos/packages.nix`, `modules/home-manager/default.nix` |
| `templates/`, `example/` | Starter configurations and runnable examples. | `templates/`, `example/` |
| `tests/`, `scripts/` | Automated flake checks, smoke checks, and maintenance helpers. | `tests/`, `scripts/` |
| `docs/`, `skills/` | Detailed design docs and agent skills for Omarchy customization. | `docs/`, `skills/` |

## Invariants

1. **Vendor, never rewrite:** Upstream Omarchy bash/QML/Lua assets are packaged directly from the pinned commit rather than re-implemented in Nix.
2. **Behavioral verification:** Process-level checks and `nix flake check` are baseline gates; UI/desktop changes require verification in a live desktop session.

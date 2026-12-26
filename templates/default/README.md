# Omarchy on NixOS Starter Template

A clean, reproducible starting point for running the Omarchy Wayland desktop on NixOS.

## Quick Start

1. Initialize into a directory:
   ```bash
   nix flake init -t github:kleinbem/nix-omarchy
   ```
2. Copy your machine's hardware configuration:
   ```bash
   nixos-generate-config --show-hardware-config > hardware-configuration.nix
   ```
3. Customize the starter names:
   - Account name: rename `users.users.user` and `home-manager.users.user` in `configuration.nix`.
   - Hostname: set `networking.hostName` in `configuration.nix`.
   - Flake selector: rename `nixosConfigurations.my-host` in `flake.nix` to match `networking.hostName`, and use the same name in Step 4 (replace `.#my-host`).
4. Rebuild and switch:
   ```bash
   sudo nixos-rebuild switch --flake .#my-host
   ```
5. If this is a newly created account, set a password before your first login:
   ```bash
   sudo passwd <username>
   ```
   Alternatively, configure `users.users.<username>.hashedPasswordFile` (for example backed by sops-nix). Do not store a plaintext password in `configuration.nix`.

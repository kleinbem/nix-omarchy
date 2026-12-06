# udiskie runs exactly once: upstream v4.6.0 dropped `udiskie --automount`
# from default/hypr/autostart.lua, so the module defines a Hyprland-scoped
# udiskie user service and keeps the package on PATH.
{
  self,
  system,
  pkgs,
  ...
}:
let
  demoCfg = self.nixosConfigurations.demo.config;
  autostart = "${self.packages.${system}.omarchy}/share/omarchy/default/hypr/autostart.lua";
in
if !(demoCfg.systemd.user.services ? udiskie) then
  throw "demo config is missing the udiskie user unit"
else if !(builtins.any (p: pkgs.lib.getName p == "udiskie") demoCfg.environment.systemPackages) then
  throw "udiskie is not on the system PATH"
else
  pkgs.runCommand "omarchy-udiskie-autostart" { } ''
    if grep -q 'udiskie --automount' ${autostart}; then
      echo "upstream autostart.lua launches udiskie again; drop the module unit to avoid duplicates"
      exit 1
    fi
    touch $out
  ''

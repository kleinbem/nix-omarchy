# Module defaults a consumer must be able to override with a plain
# definition: every value here is a module default (mkDefault), so a
# consumer's own `false` / own command replaces it instead of raising
# "conflicting definition values" or being silently overridden. Also
# the greeter's default session: the uwsm entry without autologin, a
# desktop module's own mkDefault (plasma6) winning without a conflict,
# and a consumer's explicit choice.
{
  self,
  pkgs,
  ...
}:
let
  demo = self.nixosConfigurations.demo;
  ext = m: (demo.extendModules { modules = [ m ]; }).config;
  # Force a value; a definition conflict throws here (tryEval would
  # hide which case broke, so let it propagate).
  expect =
    name: got: want:
    if builtins.deepSeq got got == want then
      true
    else
      throw "omarchy-consumer-overrides: ${name}: got ${builtins.toJSON got}, want ${builtins.toJSON want}";
  greetdCmd = "tuigreet --cmd Hyprland";
  tailscaleOverride = pkgs.tailscale.overrideAttrs (_: {
    pname = "tailscale-consumer-override";
  });
  overridden = ext {
    omarchy.autologin.user = "demo";
    security.rtkit.enable = false;
    services.pipewire.enable = false;
    services.pipewire.alsa.enable = false;
    services.pipewire.alsa.support32Bit = false;
    services.pipewire.pulse.enable = false;
    services.greetd.settings.default_session.command = greetdCmd;
    networking.networkmanager.settings.connectivity = {
      uri = "http://connectivity.example.invalid/check";
      response = "online";
    };
    services.timesyncd.fallbackServers = [ "time.example.invalid" ];
    services.tailscale = {
      enable = true;
      package = tailscaleOverride;
    };
  };
in
assert expect "greetd command override" overridden.services.greetd.settings.default_session.command
  greetdCmd;
assert expect "rtkit" overridden.security.rtkit.enable false;
assert expect "pipewire" overridden.services.pipewire.enable false;
assert expect "pipewire.alsa.support32Bit" overridden.services.pipewire.alsa.support32Bit false;
assert expect "connectivity endpoint" overridden.networking.networkmanager.settings.connectivity.uri
  "http://connectivity.example.invalid/check";
assert expect "connectivity response"
  overridden.networking.networkmanager.settings.connectivity.response
  "online";
assert expect "NTP fallback servers" overridden.services.timesyncd.fallbackServers [
  "time.example.invalid"
];
assert expect "Taildrop uses the configured Tailscale package"
  (builtins.elem (toString tailscaleOverride) (
    map toString overridden.systemd.user.services.omarchy-tailscale-receive.path
  ))
  true;
assert expect "defaultSession (demo, no autologin)"
  demo.config.services.displayManager.defaultSession
  "hyprland-uwsm";
assert expect "defaultSession (plasma6 alongside)"
  (ext { services.desktopManager.plasma6.enable = true; }).services.displayManager.defaultSession
  "plasma";
assert expect "defaultSession (consumer)"
  (ext { services.displayManager.defaultSession = "hyprland"; })
  .services.displayManager.defaultSession
  "hyprland";
# Check greetd's default_session and initial_session wiring directly on the
# evaluated config (evaluation needs no build).
assert expect "greetd initial_session user" overridden.services.greetd.settings.initial_session.user
  "demo";
assert expect "greetd initial_session command"
  (pkgs.lib.hasSuffix "/share/omarchy/default/splash/login-session" overridden.services.greetd.settings.initial_session.command)
  true;
pkgs.runCommand "omarchy-consumer-overrides" { } ''
  touch $out
''

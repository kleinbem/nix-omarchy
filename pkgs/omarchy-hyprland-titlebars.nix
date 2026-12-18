# omarchy-hyprland-titlebars — Hyprland plugin giving Omarchy's floating
# workspace mode its window titlebars (upstream base package since 33783b1;
# fork of hyprwm's hyprbars, registered under Hyprland's `hyprbars` name so
# the omarchy Lua config's hl.plugin.hyprbars interface keeps working).
#
# MUST be built against the same Hyprland the desktop runs (plugin ABI):
# the flake calls this with hyprland = the `hyprland` flake input's package
# and the nixpkgs of that input, so headers, toolchain and linked libs line
# up with the compositor. The vendored workspace-modes.lua loads the .so
# from a path substituted at omarchy-package build time.
#
# The plugin exchanges C++ objects with the Hyprland host and links only
# system libraries (libdrm/libinput/udev/pixman/wayland-server/xkbcommon —
# all in hyprland.buildInputs); the `hyprland` pkg-config module supplies
# the headers.
{
  lib,
  fetchFromGitHub,
  cmake,
  pkg-config,
  hyprland,
}:

hyprland.stdenv.mkDerivation (finalAttrs: {
  pname = "omarchy-hyprland-titlebars";
  version = "0.2.2";

  src = fetchFromGitHub {
    owner = "omacom";
    repo = "omarchy-hyprland-titlebars";
    rev = "v${finalAttrs.version}";
    hash = "sha256-K7IHVqS0HHkJM/ytq1YF+seWB4tEs80eFJK8TAHbqbQ=";
  };

  postPatch = ''
    # upstream: omacom/omarchy-hyprland-titlebars#9 (in v0.4.0+). Drop this with the
    # bump, which needs Hyprland 0.57 headers.
    # Under follow_mouse = 2 (click-to-focus), Desktop::focusState()->window()
    # stays on the background window when moving onto a front window. Inside the
    # bar itself, RESERVED_EXTENTS already hits m_pWindow; only allow a mismatch
    # in the focused window's top-edge resize band (cursorRelativeToBar().y < 0)
    # when the bar's own top edge at MOUSE.x is unoccluded.
    substituteInPlace barDeco.cpp \
      --replace-fail \
        'if (WINDOWATCURSOR != m_pWindow && m_pWindow != window)' \
        'if (WINDOWATCURSOR != m_pWindow && (m_pWindow != window || cursorRelativeToBar().y >= 0 || hitTester.windowAt(Vector2D{MOUSE.x, assignedBoxGlobal().y + 1}, Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING) != m_pWindow))'
  '';

  nativeBuildInputs = [
    cmake
    pkg-config
  ];

  # hyprland first: its dev output provides hyprland.pc; its buildInputs
  # cover every pkg_check_modules dependency of CMakeLists.txt.
  buildInputs = [ hyprland ] ++ hyprland.buildInputs;

  meta = {
    description = "Titlebars for Omarchy's floating workspaces (Hyprland plugin)";
    homepage = "https://github.com/omacom/omarchy-hyprland-titlebars";
    license = with lib.licenses; [
      bsd3 # hyprbars origin
      mit # Omarchy's changes
    ];
    platforms = lib.platforms.linux;
  };
})

{ ... }:

{
  home-manager.users.skill = {
    wayland.windowManager.hyprland.configType = "lua";

    xdg.configFile."hypr-host/host.lua".text = ''
      -- Single 4K laptop display (eDP-1)
      hl.monitor({ output = "eDP-1", mode = "3840x2160@60", position = "0x0", scale = 1.5 })

      hl.workspace_rule({ workspace = "1", monitor = "eDP-1", default = true })

      hl.config({
        render = {
          -- Was direct_scanout = 3 in the old INI; current Hyprland caps it at 2 ("auto").
          direct_scanout = 2
        },
        misc = {
          vrr = 2
        }
      })
      -- Dropped from the old INI: cm_fs_passthrough (removed upstream) and
      -- misc.vfr (now debug:vfr, default true).
    '';
  };
}

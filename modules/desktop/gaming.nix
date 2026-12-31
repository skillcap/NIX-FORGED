{ pkgs, lib, config, ... }:

let
  cfg = config.modules.desktop.gaming;
  mangoConfig = "position=top-left,toggle_hud=bracketright,fps,frametime,cpu_temp,gpu_temp,vram,ram,core_bars,no_display,fps_limit=355,fps_limit_method=late";

  # GPU-generic Proton settings: both hosts have NVIDIA (5090 + 3060 mobile),
  # so NVAPI/DLSS are not CCD-specific.
  baseEnv = ''
    export PROTON_ENABLE_NVAPI=1
    export DXVK_ENABLE_NVAPI=1
    export PROTON_LOCAL_SHADER_CACHE=1
    export PROTON_USE_NTSYNC=1
    export PROTON_DLSS_UPGRADE=1
  '';

  # ANV1L only: 9950X3D CCD0 (3D V-Cache) topology. Never on N0M4D.
  topologyEnv = ''
    export WINE_CPU_TOPOLOGY="16:0,1,2,3,4,5,6,7,16,17,18,19,20,21,22,23"
  '';

  # Native Wayland and HDR configuration
  waylandHdrEnv = ''
    export SDL_VIDEODRIVER=wayland
    export SDL_VIDEO_DRIVER=wayland
    export DXVK_HDR=1
    export PROTON_ENABLE_HDR=1
    export PROTON_ENABLE_WAYLAND=1
    export VKD3D_CONFIG="dxr,dxr12"
  '';
in
{
  options = {
    modules.desktop.gaming = {
      enable = lib.mkEnableOption "Gaming related configurations";
      ccdTopology = lib.mkEnableOption "9950X3D CCD topology / core pinning (WINE_CPU_TOPOLOGY + gamemode pin_cores). ANV1L only.";
    };
  };

  config = lib.mkIf config.modules.desktop.gaming.enable {
    # Ensure user has permissions for gamemoded renicing and CPU affinity control
    users.users.skill.extraGroups = [ "gamemode" ];

    programs.gamemode = {
      enable = true;
      enableRenice = true;
      settings = {
        general = {
          renice = 10;
          desiredgov = "powersave";
          defaultgov = "powersave";
          softrealtime = "auto";
          inhibit_screensaver = 0;
        };
      } // lib.optionalAttrs cfg.ccdTopology {
        cpu = {
          pin_cores = "0-7,16-23";
          park_cores = "no";
        };
      };
    };

    # Enable Gamescope via NixOS module to properly handle capabilities
    programs.gamescope = {
      enable = true;
      capSysNice = true;
    };

    programs.steam = {
      enable = true;
      extest.enable = true;
      remotePlay.openFirewall = false;
      dedicatedServer.openFirewall = false;
      platformOptimizations.enable = true;
      gamescopeSession.enable = false;
      package = pkgs.steam.override {
        extraPkgs = pkgs: [ pkgs.hidapi ];
        extraEnv = {
          MANGOHUD_CONFIG = mangoConfig;
          PROTON_ENABLE_NVAPI = "1";
          DXVK_ENABLE_NVAPI = "1";
          PROTON_LOCAL_SHADER_CACHE = "1";
          PROTON_USE_NTSYNC = "1";
          PROTON_DLSS_UPGRADE = "1";
        } // lib.optionalAttrs cfg.ccdTopology {
          WINE_CPU_TOPOLOGY = "16:0,1,2,3,4,5,6,7,16,17,18,19,20,21,22,23";
        };
      };
    };

    nix.settings = {
      substituters = [ "https://nix-gaming.cachix.org" ];
      trusted-public-keys = [ "nix-gaming.cachix.org-3:nbjlureqMbRAxR1gJ/f3hxemL9svXaZF/Ees8vCUUs4=" ];
    };

    environment.systemPackages = with pkgs; [
      mangohud
      heroic

      # Helper for standard Wayland gaming
      (writeShellScriptBin "gs" ''
        ${baseEnv}
        ${lib.optionalString cfg.ccdTopology topologyEnv}
        ${waylandHdrEnv}
        export MANGOHUD_CONFIG="${mangoConfig}"

        exec gamemoderun mangohud "$@"
      '')

      # Fallback without forced HDR/Wayland overrides
      (writeShellScriptBin "gs2" ''
        ${baseEnv}
        ${lib.optionalString cfg.ccdTopology topologyEnv}
        export VKD3D_CONFIG="dxr,dxr12"
        export MANGOHUD_CONFIG="${mangoConfig}"

        exec gamemoderun mangohud "$@"
      '')

      # Helper specifically for Flatpak gaming (No host MangoHud injection)
      (writeShellScriptBin "gs-flatpak" ''
        ${baseEnv}
        ${lib.optionalString cfg.ccdTopology topologyEnv}
        ${waylandHdrEnv}

        exec gamemoderun "$@"
      '')
    ]
    # Desktop (ANV1L) ultrawide only: 3440x1440, not the laptop's 4K panel.
    ++ lib.optionals (config.host.profile == "desktop") [
      (writeShellScriptBin "gs3" ''
        ${baseEnv}
        ${topologyEnv}
        export DXVK_HDR=1
        export PROTON_ENABLE_HDR=1
        export VKD3D_CONFIG="dxr,dxr12"
        export MANGOHUD_CONFIG="${mangoConfig}"

        exec gamescope --rt --immediate-flips --adaptive-sync -W 3440 -H 1440 -f -e --hdr-enabled --force-grab-cursor -- gamemoderun mangohud "$@"
      '')

      (writeShellScriptBin "gs4" ''
        ${baseEnv}
        ${topologyEnv}
        export VKD3D_CONFIG="dxr,dxr12"
        export MANGOHUD_CONFIG="${mangoConfig}"

        exec gamescope -W 3440 -H 1440 -f -e -- gamemoderun mangohud "$@"
      '')
    ];
  };
}

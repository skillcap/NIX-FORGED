{ pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./display.nix
    ../../modules/default-system.nix
  ];

  host.profile = "desktop";
  modules.core.boot.cpuOptimization = "zen5";
  modules.core.boot.kernelBranch = "cachy-latest";
  modules.core.boot.compileLocally = true;
  modules.hardware.RTX-5090-OC.enable = true;
  modules.core.boot.hasNvidia = true; # RTX 5090
  modules.hardware.nvidia.enable = true;
  modules.desktop.gaming.ccdTopology = true; # 9950X3D
  nixpkgs.config = {
    allowUnfree = true;
  };

  modules.services.ai = {
    enable = true;
    localLlm.enable = false;
    basalt = {
      enable = true;
      # Do not grab VRAM on boot; start manually with:
      #   sudo systemctl start podman-basalt.service
      autoStart = false;
      user = "skill";
      dataDir = "/home/skill/.local/share/basalt/data";
      modelsDir = "/home/skill/.local/share/basalt/models";
      maxRunning = 2;
      kv = "fp16";
      vramReserveMiB = 800;
    };
  };

  # --- Networking & Time ---
  networking.hostName = "ANV1L";
  networking.networkmanager.enable = true;
  time.timeZone = "America/Chicago";
  system.stateVersion = "25.05";

  # --- User & Permissions ---
  users.users.skill = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "networkmanager"
      "video"
      "audio"
    ];
    shell = pkgs.fish;
  };
  nix.settings.allowed-users = [
    "skill"
    "@wheel"
  ];

  hardware.wooting.enable = true;
  hardware.steam-hardware.enable = true;
  hardware.uinput.enable = true;
  programs.steam.extest.enable = true;
}

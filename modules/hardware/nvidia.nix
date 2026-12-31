{
  config,
  pkgs,
  lib,
  ...
}:

{
  options = {
    modules.hardware.nvidia = {
      enable = lib.mkEnableOption "Nvidia drivers and configuration.";
    };
  };

  config = lib.mkIf config.modules.hardware.nvidia.enable {
    # --- Driver & Graphics Support ---
    services.xserver.videoDrivers = [ "nvidia" ];

    hardware.graphics = {
      enable = true;
      enable32Bit = true;
      extraPackages = [
        pkgs.nvidia-vaapi-driver
      ];
    };

    # --- Nvidia Blackwell Configuration ---
    hardware.nvidia = {
      open = true;
      package = config.boot.kernelPackages.nvidiaPackages.latest;
      modesetting.enable = true;
      powerManagement.enable = true;
      powerManagement.finegrained = false;
      nvidiaSettings = false;
    };

    boot.extraModprobeConfig = ''
      options nvidia NVreg_InitializeSystemMemoryAllocations=0
      options nvidia NVreg_TemporaryFilePath=/var/tmp
    '';

    # --- Session & Wayland Variables ---
    environment.sessionVariables = {
      NVIDIA_VARIANT = "open";
      LIBVA_DRIVER_NAME = "nvidia";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      __GL_SHADER_DISK_CACHE_SKIP_CLEANUP = "1";
      __GL_SHADER_DISK_CACHE_SIZE = "42949672960"; # 40GB in bytes
      PROTON_ENABLE_NVAPI = "1";
      NIXOS_OZONE_WL = "1";
      MOZ_ENABLE_WAYLAND = "1";
      NVD_BACKEND = "direct";
    };

    # --- Utils ---
    environment.systemPackages = with pkgs; [
      nvtopPackages.nvidia
    ];
  };
}

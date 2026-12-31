{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:

let
  cfg = config.modules.services.ai;
  bcfg = cfg.basalt;

  basaltImage = if bcfg.image != null then bcfg.image else "localhost/basalt:${bcfg.version}";
  basaltGroup =
    if bcfg.group != null then
      bcfg.group
    else if bcfg.user == "basalt" then
      "basalt"
    else
      "users";

  isHomePath = path: lib.hasPrefix "/home/" path;

  basaltConfig = {
    version = 2;
    engine = {
      "vram-reserve-mib" = bcfg.vramReserveMiB;
    };
    models = [
      (
        {
          model = "/models/${bcfg.modelFile}";
          alias = bcfg.modelAlias;
          gpu = "0";
          kv = bcfg.kv;
          "max-context" = bcfg.maxContext;
          "max-running" = bcfg.maxRunning;
          "kv-pool" = bcfg.kvPool;
          "fit-max-tokens" = true;
          vision = bcfg.vision;
          "reasoning-budget-tokens" = 65536;
          "reasoning-effort" = bcfg.reasoningEffort;
          "thinking-loop-tokens" = 1024;
          temperature = 1.0;
          "top-p" = 0.95;
          "top-k" = 64;
        }
        // lib.optionalAttrs (bcfg.spec > 0) { spec = bcfg.spec; }
        // bcfg.extraModelConfig
      )
    ];
    server = {
      host = "0.0.0.0";
      port = bcfg.port;
    };
  };

  basaltConfigFile = (pkgs.formats.json { }).generate "basalt_config.json" basaltConfig;

  basaltBootstrap = pkgs.writeShellApplication {
    name = "basalt-bootstrap";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
      pkgs.gnused
      pkgs.uv
      config.virtualisation.podman.package
    ];
    text = ''
      if [ "$(id -un)" != ${lib.escapeShellArg bcfg.user} ]; then
        echo "Run basalt-bootstrap as '${bcfg.user}' (without sudo)." >&2
        exit 1
      fi

      tmp_dir=""
      cleanup() {
        if [ -n "$tmp_dir" ] && [ -d "$tmp_dir" ]; then
          rm -rf "$tmp_dir"
        fi
      }
      trap cleanup EXIT

      mkdir -p ${lib.escapeShellArg bcfg.dataDir} ${lib.escapeShellArg bcfg.modelsDir}

      ${lib.optionalString (bcfg.image == null) ''
        if ! podman image exists ${lib.escapeShellArg basaltImage}; then
          tmp_dir="$(mktemp -d)"
          git clone --depth 1 --branch ${lib.escapeShellArg bcfg.version} https://github.com/jesdga95/basalt "$tmp_dir"
          sed -i '/^FROM /a ENV DEBIAN_FRONTEND=noninteractive TZ=Etc/UTC' "$tmp_dir/Dockerfile"
          podman build --build-arg ${lib.escapeShellArg "BASALT_MODELS=${bcfg.buildModels}"} -t ${lib.escapeShellArg basaltImage} "$tmp_dir"
        else
          echo "Image ${basaltImage} already exists; skipping build."
        fi
      ''}

      model_path=${lib.escapeShellArg "${bcfg.modelsDir}/${bcfg.modelFile}"}
      if [ ! -f "$model_path" ]; then
        uv tool run --from huggingface-hub hf download \
          ${lib.escapeShellArg bcfg.modelRepo} \
          ${lib.escapeShellArg bcfg.modelFile} \
          --local-dir ${lib.escapeShellArg bcfg.modelsDir}
      else
        echo "Model $model_path already exists; skipping download."
      fi

      ${lib.optionalString (bcfg.modelSha256 != null) ''
        printf '%s  %s\n' ${lib.escapeShellArg bcfg.modelSha256} "$model_path" | sha256sum -c -
      ''}

      echo "Bootstrap complete. Start Basalt with:"
      echo "  sudo systemctl restart podman-basalt.service"
    '';
  };
in
{
  options.modules.services.ai = {
    enable = lib.mkEnableOption "AI coding agents and tooling (opencode, pi-coding-agent)";

    localLlm = {
      enable = lib.mkEnableOption "Local Ollama inference daemon";

      acceleration = lib.mkOption {
        type = lib.types.enum [
          "cpu"
          "cuda"
          "rocm"
          "vulkan"
        ];
        default = "cpu";
        description = "Ollama compute backend. Only 'cpu' is cached on cache.nixos.org.";
      };
    };

    basalt = {
      enable = lib.mkEnableOption "Basalt local inference server in rootless Podman (Blackwell only)";

      autoStart = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Start podman-basalt.service automatically on boot once the model file exists.";
      };

      version = lib.mkOption {
        type = lib.types.str;
        default = "v0.12.0";
        description = "Basalt release tag used for the default local image name.";
      };

      buildModels = lib.mkOption {
        type = lib.types.str;
        default = "museglimmer;qwen4exp";
        description = "Semicolon-separated BASALT_MODELS build-arg used by basalt-bootstrap.";
      };

      image = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Override OCI image reference. Defaults to localhost/basalt:<version>.";
      };

      user = lib.mkOption {
        type = lib.types.str;
        default = "basalt";
        description = "Host user running the rootless Podman container. Set to your normal user (e.g. 'skill') to manage images/models without sudo.";
      };

      group = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Primary group for dataDir and modelsDir ownership.";
      };

      dataDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/basalt/data";
        description = "Writable directory mounted to /data (holds basalt_config.json, totals, and engine logs).";
      };

      modelsDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/lib/basalt/models";
        description = "Directory containing .basalt model packs, mounted read-only to /models.";
      };

      modelRepo = lib.mkOption {
        type = lib.types.str;
        default = "jesdga/Muse-Glimmer-1.5-Basalt";
        description = "Hugging Face repo used by basalt-bootstrap.";
      };

      modelFile = lib.mkOption {
        type = lib.types.str;
        default = "Muse-Glimmer-1.5-30B-NVFP4.basalt";
        description = "Filename inside modelsDir.";
      };

      modelSha256 = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "81e22de281e86879333edc91f5a0b1c9e0bbd98c58f9a6da013921260cab385e";
        description = "Expected SHA-256 checksum for modelFile (set null to skip check).";
      };

      modelAlias = lib.mkOption {
        type = lib.types.str;
        default = "muse-glimmer-1.5";
        description = "API model alias exposed by Basalt.";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 8080;
        description = "Loopback port exposed on 127.0.0.1.";
      };

      kv = lib.mkOption {
        type = lib.types.enum [
          "fp16"
          "int8"
          "nvfp4"
        ];
        default = "fp16";
        description = "KV cache format.";
      };

      maxContext = lib.mkOption {
        type = lib.types.int;
        default = 262144;
        description = "Per-slot maximum context length.";
      };

      maxRunning = lib.mkOption {
        type = lib.types.int;
        default = 2;
        description = "Maximum concurrent slots.";
      };

      kvPool = lib.mkOption {
        type = lib.types.either (lib.types.enum [ "full" ]) (
          lib.types.either lib.types.bool lib.types.int
        );
        default = "full";
        description = "Basalt kv-pool setting ('full', true/false, or token count).";
      };

      vramReserveMiB = lib.mkOption {
        type = lib.types.int;
        default = 800;
        description = "VRAM reserved for the desktop compositor (MiB).";
      };

      vision = lib.mkOption {
        type = lib.types.enum [
          "off"
          "dynamic"
        ];
        default = "off";
        description = "Muse Glimmer 1.5 image/video mode.";
      };

      reasoningEffort = lib.mkOption {
        type = lib.types.enum [
          "none"
          "low"
          "medium"
          "high"
          "xhigh"
          "max"
        ];
        default = "high";
        description = "Default reasoning effort level.";
      };

      spec = lib.mkOption {
        type = lib.types.int;
        default = 0;
        description = "Optional speculation window override (0 lets Basalt pick its default).";
      };

      cpusetCpus = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional Linux CPU list for --cpuset-cpus (verify with lscpu -e=CPU,CORE,L3).";
      };

      pleIo = lib.mkOption {
        type = lib.types.nullOr (
          lib.types.enum [
            "ram"
            "direct"
          ]
        );
        default = null;
        description = "Optional --ple-io mode for n-gram models like Qwen4. Leave null for Muse Glimmer 1.5.";
      };

      extraModelConfig = lib.mkOption {
        type = lib.types.attrs;
        default = { };
        description = "Additional raw keys merged into the Basalt model entry.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      # Pre-built binary (llm-agents), so opencode never compiles locally.
      inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode
      pkgs.pi-coding-agent
    ]
    ++ lib.optional bcfg.enable basaltBootstrap;

    services.ollama = lib.mkIf cfg.localLlm.enable {
      enable = true;
      package =
        if cfg.localLlm.acceleration == "cuda" then
          pkgs.ollama-cuda
        else if cfg.localLlm.acceleration == "rocm" then
          pkgs.ollama-rocm
        else if cfg.localLlm.acceleration == "vulkan" then
          pkgs.ollama-vulkan
        else
          pkgs.ollama;

      environmentVariables = {
        OLLAMA_KEEP_ALIVE = "2m";
      };
    };

    hardware.nvidia-container-toolkit.enable = lib.mkIf bcfg.enable true;

    virtualisation.podman.enable = lib.mkIf bcfg.enable true;
    virtualisation.oci-containers.backend = lib.mkIf bcfg.enable (lib.mkDefault "podman");

    users.groups = lib.mkIf (bcfg.enable && bcfg.user == "basalt") {
      basalt = { };
    };

    users.users = lib.mkIf (bcfg.enable && bcfg.user != "root") {
      ${bcfg.user} = {
        linger = lib.mkDefault true;
      }
      // lib.optionalAttrs (bcfg.user == "basalt") {
        isSystemUser = true;
        group = basaltGroup;
        home = bcfg.dataDir;
        createHome = true;
        autoSubUidGidRange = true;
      };
    };

    systemd.tmpfiles.rules =
      lib.mkIf bcfg.enable (
        lib.optional (!isHomePath bcfg.dataDir) "d ${bcfg.dataDir} 0750 ${bcfg.user} ${basaltGroup} -"
        ++ lib.optional (!isHomePath bcfg.modelsDir) "d ${bcfg.modelsDir} 0750 ${bcfg.user} ${basaltGroup} -"
      );

    virtualisation.oci-containers.containers.basalt = lib.mkIf bcfg.enable {
      image = basaltImage;
      pull = "never";
      autoStart = bcfg.autoStart;
      podman.user = bcfg.user;
      ports = [ "127.0.0.1:${toString bcfg.port}:${toString bcfg.port}" ];
      volumes = [
        "${bcfg.dataDir}:/data"
        "${bcfg.modelsDir}:/models:ro"
      ];
      cmd = lib.optionals (bcfg.pleIo != null) [
        "--ple-io"
        bcfg.pleIo
      ];
      extraOptions = [
        "--device=nvidia.com/gpu=all"
        "--userns=keep-id:uid=1000,gid=1000"
        "--ulimit=memlock=-1:-1"
        "--read-only"
        "--tmpfs=/tmp"
      ]
      ++ lib.optional (bcfg.cpusetCpus != null) "--cpuset-cpus=${bcfg.cpusetCpus}";
    };

    systemd.services.podman-basalt = lib.mkIf bcfg.enable {
      after = [ "nvidia-container-toolkit-cdi-generator.service" ];
      wants = [ "nvidia-container-toolkit-cdi-generator.service" ];
      unitConfig.ConditionPathExists = "${bcfg.modelsDir}/${bcfg.modelFile}";
      serviceConfig.LimitMEMLOCK = "infinity";
      preStart = lib.mkBefore ''
        if [ "$(id -u)" -eq 0 ]; then
          install -d -m 0750 -o ${lib.escapeShellArg bcfg.user} -g ${lib.escapeShellArg basaltGroup} ${lib.escapeShellArg bcfg.dataDir} ${lib.escapeShellArg bcfg.modelsDir}
          install -m 0644 -o ${lib.escapeShellArg bcfg.user} -g ${lib.escapeShellArg basaltGroup} ${basaltConfigFile} ${lib.escapeShellArg "${bcfg.dataDir}/basalt_config.json"}
        else
          mkdir -p ${lib.escapeShellArg bcfg.dataDir} ${lib.escapeShellArg bcfg.modelsDir}
          install -m 0644 ${basaltConfigFile} ${lib.escapeShellArg "${bcfg.dataDir}/basalt_config.json"}
        fi
      '';
    };
  };
}

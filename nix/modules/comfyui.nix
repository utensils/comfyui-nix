{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.comfyui;

  useCuda = cfg.gpuSupport == "cuda";
  useRocm = cfg.gpuSupport == "rocm";
  useXpu = cfg.gpuSupport == "xpu";
  useCpu = cfg.gpuSupport == "none";

  # Package set backing the `services.comfyui.package` default. See the
  # `packageSet` option below.
  gpuPackage =
    backend:
    cfg.packageSet.${backend}
      or (throw "comfy-ui with ${backend} support is only available on x86_64 Linux");

  # Determine which package to use based on configuration
  # CUDA package uses pre-built wheels for all supported GPU architectures
  resolvePackage =
    if useCuda then
      gpuPackage "cuda"
    else if useRocm then
      # rocmChannel selects the wheel set: "rocm" (stable rocm71) or
      # "rocm72" (stable rocm7.2 — the gfx1151 / Strix Halo path).
      gpuPackage (if cfg.rocmChannel == "rocm72" then "rocm72" else "rocm")
    else if useXpu then
      gpuPackage "xpu"
    else
      cfg.packageSet.default;
  effectivePackage =
    if cfg.extraPythonPackages == null then
      cfg.package
    else if cfg.package.outPath == resolvePackage.outPath then
      resolvePackage.withExtraPythonPackages cfg.extraPythonPackages
    else
      cfg.package;
  # ComfyUI's attention flags are mutually exclusive (argparse group); don't add
  # ours when the user already picked one via extraArgs.
  hasAttentionFlag = lib.any (
    arg:
    lib.elem arg [
      "--use-split-cross-attention"
      "--use-quad-cross-attention"
      "--use-pytorch-cross-attention"
      "--use-sage-attention"
      "--use-flash-attention"
    ]
  ) cfg.extraArgs;
  args = [
    "--listen"
    cfg.listenAddress
    "--port"
    (toString cfg.port)
    "--base-directory"
    cfg.dataDir
  ]
  ++ lib.optional cfg.enableManager "--enable-manager"
  ++ lib.optionals (useRocm && cfg.rocmUsePyTorchAttention && !hasAttentionFlag) [
    "--use-pytorch-cross-attention"
  ]
  ++ cfg.extraArgs;
  # The launcher reads COMFY_SKIP_BUNDLED_NODES / COMFY_SKIP_TEMPLATE_INPUTS;
  # cfg.environment still wins so a user can override them explicitly.
  env =
    lib.optionalAttrs (!cfg.bundledCustomNodes) { COMFY_SKIP_BUNDLED_NODES = "1"; }
    // lib.optionalAttrs (!cfg.bundledTemplateInputs) { COMFY_SKIP_TEMPLATE_INPUTS = "1"; }
    // cfg.environment;
  escapedArgs = lib.concatStringsSep " " (map lib.escapeShellArg args);
  execStart = "${effectivePackage}/bin/comfy-ui ${escapedArgs}";

  # User/group creation: only create if createUser is true AND the user doesn't
  # already exist in the system (i.e., not a pre-existing user like "nobody")
  isSystemUser = cfg.user == "comfyui";
  isSystemGroup = cfg.group == "comfyui";

  dataDirRule = "d ${cfg.dataDir} 0750 ${cfg.user} ${cfg.group} - -";
  isDefaultDataDir = cfg.dataDir == "/var/lib/comfyui";
  # Auto-detect if dataDir is under /home/ to disable ProtectHome
  dataDirInHome = lib.hasPrefix "/home/" cfg.dataDir;
  serviceDescription = "ComfyUI - A powerful and modular diffusion model GUI";

  # Generate preStart script for symlinking custom nodes
  customNodesPreStart = lib.optionalString (cfg.customNodes != { }) ''
    # Create custom_nodes directory if it doesn't exist
    mkdir -p "${cfg.dataDir}/custom_nodes"

    # Symlink declarative custom nodes
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: src:
        let
          targetPath = "${cfg.dataDir}/custom_nodes/${name}";
        in
        ''
          # Handle ${name}: remove if not a symlink or points elsewhere
          if [[ -e "${targetPath}" || -L "${targetPath}" ]]; then
            if [[ ! -L "${targetPath}" ]] || [[ "$(readlink "${targetPath}")" != "${src}" ]]; then
              rm -rf "${targetPath}"
            fi
          fi
          # Create symlink if needed
          if [[ ! -e "${targetPath}" ]]; then
            ln -s "${src}" "${targetPath}"
            echo "Linked custom node: ${name} -> ${src}"
          fi
        ''
      ) cfg.customNodes
    )}
  '';
in
{
  # nixpkgs gained its own `services.comfyui` module (nixos/modules/services/misc/comfyui.nix).
  # Importing both declares `services.comfyui.enable` twice and evaluation fails, so this
  # module takes over the namespace. Disabling a module path that does not exist in the
  # user's nixpkgs is a no-op, so this stays compatible with older releases.
  disabledModules = [ "services/misc/comfyui.nix" ];

  options.services.comfyui = {
    enable = lib.mkEnableOption "ComfyUI service";

    gpuSupport = lib.mkOption {
      type = lib.types.enum [
        "cuda"
        "rocm"
        "xpu"
        "none"
      ];
      default = "none";
      description = ''
        Select what kind of GPU support for ComfyUI to use, or `none` to only use
        the CPU.

        ---

        Select CUDA support for NVIDIA GPUs. This is recommended for most users
        with NVIDIA graphics cards as it provides significant performance improvements.

        When selected, uses pre-built PyTorch CUDA 13 wheels that support GPU
        architectures from Turing (RTX 20 series) through Blackwell (RTX 50 series)
        in a single package. Requires NVIDIA driver 580 or newer.

        ---

        Select ROCm support for AMD GPUs. This is recommended for most users
        with AMD graphics cards as it provides significant performance improvements.

        When selected, uses pre-built PyTorch ROCm wheels based on 7.1. Using
        this configuration, `gfx1100` has been tested as working, but others
        may also work. Requires AMD drivers to be installed on the system.

        ---

        Select `xpu` for Intel GPUs (oneAPI / SYCL, no IPEX required). Targets
        Intel Arc A/B series discrete GPUs and Core Ultra iGPUs (Meteor Lake+).
        Older Xe-LP iGPUs (UHD 770) are not officially supported.

        When selected, you must also configure Intel driver stack on the host,
        typically via `hardware.graphics`:

        ```
        hardware.graphics = {
          enable = true;
          extraPackages = [ pkgs.intel-compute-runtime pkgs.level-zero ];
        };
        ```

        Not yet validated on real Intel hardware by the project maintainers —
        feedback welcome.
      '';
    };

    rocmChannel = lib.mkOption {
      type = lib.types.enum [
        "rocm71"
        "rocm72"
      ];
      default = "rocm71";
      description = ''
        When `gpuSupport = "rocm"`, selects which ROCm wheel set to use.

        - `rocm71` (default): the stable ROCm 7.1 wheels from pytorch.org.
        - `rocm72`: the stable ROCm 7.2 wheels from pytorch.org (torch 2.14.x).
          Use this for gfx1151 (Strix Halo / Ryzen AI MAX 395): it is the
          first STABLE release whose HSA runtime (Ext 1.15) + `gfx11-generic`
          ISA target actually run on that iGPU. The rocm71 wheels ship the
          gfx1151 code objects but the 7.1 HSA runtime SEGVs in QueueCreate
          at the first kernel launch on gfx1151; 7.2 fixes it with
          self-contained manylinux wheels.

        Has no effect unless `gpuSupport = "rocm"`.
      '';
    };

    rocmUsePyTorchAttention = lib.mkOption {
      type = lib.types.bool;
      default = cfg.rocmChannel == "rocm72";
      defaultText = lib.literalExpression ''rocmChannel == "rocm72"'';
      description = ''
        When `gpuSupport = "rocm"`, pass `--use-pytorch-cross-attention` so
        ComfyUI uses PyTorch's native `scaled_dot_product_attention` instead of
        xformers. xformers' ROCm Composable-Kernel backend is not built for every
        AMD ISA — notably gfx1151 (Strix Halo) ships no `ckF` kernels, so the
        default xformers path raises "No operator found for
        memory_efficient_attention_forward". PyTorch SDPA ships ROCm flash /
        memory-efficient kernels that cover these GPUs. Defaults to
        on only for `rocmChannel = "rocm72"` so existing rocm71 setups are
        unchanged. Skipped automatically if `extraArgs` already contains an
        attention flag (they are mutually exclusive in ComfyUI).

        Has no effect unless `gpuSupport = "rocm"`.
      '';
    };

    cudaCapabilities = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      description = ''
        Optional list of CUDA compute capabilities to use for builds that honor
        `nixpkgs.config.cudaCapabilities`. When set, this updates the global
        nixpkgs configuration, so it affects other CUDA packages too.

        Note: ComfyUI's pre-built PyTorch wheels already support GPU architectures
        from Turing through Blackwell. This setting is primarily useful
        for optimizing other CUDA-enabled packages in your system configuration.

        Leave this at `null` when using `nixpkgs.nixosModules.readOnlyPkgs`: it is
        the only option here that writes to `nixpkgs.config`, which that module
        makes read-only. Set `cudaCapabilities` on your own nixpkgs instance
        instead.

        Example: [ "8.9" ] for Ada Lovelace (RTX 40xx) GPUs.

        Common values:
        - "7.5": Turing (RTX 20xx, GTX 16xx)
        - "8.0": Ampere (A100)
        - "8.6": Ampere (RTX 30xx)
        - "8.9": Ada Lovelace (RTX 40xx)
        - "9.0": Hopper (H100)
        - "10.0": Blackwell (B100/B200 data center)
        - "12.0": Blackwell (RTX 50xx consumer)

        See: https://developer.nvidia.com/cuda-gpus
      '';
    };

    enableManager = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Enable the built-in ComfyUI Manager for installing custom nodes and models.

        When enabled, adds --enable-manager to the command line arguments.
        The manager allows runtime installation of custom nodes, which will install
        additional Python packages to <dataDir>/.pip-packages/.
      '';
    };

    packageSet = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.raw;
      internal = true;
      default = {
        default = pkgs.comfy-ui;
        cuda = pkgs.comfy-ui-cuda;
        rocm = pkgs.comfy-ui-rocm;
        rocm72 = pkgs.comfy-ui-rocm72;
        xpu = pkgs.comfy-ui-xpu;
      };
      defaultText = lib.literalMD ''
        the `comfy-ui*` attributes from `comfyui-nix.overlays.default`
      '';
      description = ''
        Backend-keyed comfyui-nix packages used to pick the default
        `services.comfyui.package`.

        `comfyui-nix.nixosModules.default` sets this to the flake's own
        `packages.<system>`, so importing the module is enough and no overlay is
        required. The module deliberately does not define `nixpkgs.overlays`
        itself, because that is incompatible with
        `nixpkgs.nixosModules.readOnlyPkgs`.

        The default reads the overlay attributes instead, so importing
        `nix/modules/comfyui.nix` directly keeps working when
        `comfyui-nix.overlays.default` is in `nixpkgs.overlays`.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = resolvePackage;
      defaultText = lib.literalMD ''
        the comfyui-nix package matching `gpuSupport`, taken from this flake's
        `packages.<system>` (`cuda`, `rocm`, `xpu` or `default`)
      '';
      description = ''
        ComfyUI package to run. Automatically set based on `gpuSupport`:
        - `gpuSupport = "cuda"`: CUDA package (all supported GPU architectures)
        - `gpuSupport = "rocm"`: ROCm package (`gfx1100` tested)
        - `gpuSupport = "xpu"`: Intel XPU package (oneAPI / SYCL; Arc + Core Ultra iGPU)
        - Otherwise: CPU-only build

        Can be overridden for fully custom builds.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8188;
      description = "Port for ComfyUI to listen on.";
    };

    listenAddress = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = "Address to listen on (use 0.0.0.0 for all interfaces).";
    };

    dataDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/comfyui";
      description = "Base directory for ComfyUI data (models, input, output, custom nodes).";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "comfyui";
      description = "User account to run ComfyUI under.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "comfyui";
      description = "Group to run ComfyUI under.";
    };

    createUser = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to create the ComfyUI system user and group.
        When true and user/group are set to "comfyui" (default), creates a dedicated
        system account. Set to false if using a pre-existing user account.
      '';
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open the configured port in the firewall.";
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Extra CLI arguments passed to ComfyUI.";
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = "Environment variables for the ComfyUI service.";
    };

    extraPythonPackages = lib.mkOption {
      type = lib.types.nullOr (lib.types.functionTo (lib.types.listOf lib.types.package));
      default = null;
      defaultText = lib.literalExpression "null";
      example = lib.literalExpression ''
        ps: with ps; [
          bcrypt
          pyjwt
          bleach
        ]
      '';
      description = ''
        Additional Python packages to include in ComfyUI's packaged runtime.
        The function receives the same backend-specific Python package set used
        by the selected CPU, CUDA, ROCm, or XPU package, so pinned core packages
        such as Torch and NumPy remain consistent.

        Packages are installed declaratively and must be available in nixpkgs.
        This option does not run custom-node requirements files automatically.

        This option cannot be combined with a custom services.comfyui.package.
        Package overrides must include their Python dependencies directly.
      '';
    };

    customNodes = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      default = { };
      description = ''
        Declarative custom nodes to install. Each attribute name becomes
        the directory name under custom_nodes/, and the value should be
        a derivation containing the node source (e.g., from fetchFromGitHub).

        Nodes are symlinked into the data directory at service start.
        This is the pure Nix way to manage custom nodes - fully reproducible
        and version-pinned.

        Add Python dependencies beyond ComfyUI's base environment with
        services.comfyui.extraPythonPackages. Nodes that write files beneath
        their own source directory still require a separate writable data path.
      '';
      example = lib.literalExpression ''
        {
          # Fetch a custom node from GitHub
          ComfyUI-Impact-Pack = pkgs.fetchFromGitHub {
            owner = "ltdrdata";
            repo = "ComfyUI-Impact-Pack";
            rev = "v1.0.0";
            hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
          };

          # Use a local path (for development)
          my-custom-node = /path/to/my-node;

          # Or reference a pre-packaged node (future)
          # controlnet-aux = comfyui-nix.customNodes.controlnet-aux;
        }
      '';
    };

    bundledCustomNodes = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to symlink the third-party custom nodes bundled with this
        package (Impact Pack, KJNodes, GGUF, rgthree, PuLID, and friends) into
        custom_nodes/ at service start. The project's own model_downloader node
        is linked either way, since it provides API routes nothing else serves.

        Set to false to leave custom_nodes/ entirely under your own control,
        managed through ComfyUI-Manager, direct git clones, or the
        services.comfyui.customNodes option. With this enabled the launcher
        deletes any real directory whose name collides with a bundled node,
        which destroys a checkout you installed by other means, and its
        symlinks overwrite a services.comfyui.customNodes entry declared under
        one of those names.

        Disabling this removes the symlinks pointing at this build's bundled
        nodes. Directories you own, and customNodes entries you declared, are
        left alone.
      '';
    };

    bundledTemplateInputs = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to copy bundled workflow template input files into input/ at
        service start (using reflinks where the filesystem supports them).

        ComfyUI rejects symlinks into /nix/store during input validation
        (GHSA-779p-m5rp-r4h4), so template inputs are placed as real files.
        On CoW filesystems (btrfs, XFS, bcachefs, APFS) reflinks share data
        blocks with negligible extra disk usage. Set to false on non-CoW
        filesystems if you want to skip duplicating ~1.6 GB of template media.

        Disabling this removes files previously placed by the launcher (and any
        legacy /nix/store symlinks for template inputs); your own files in
        input/ are left untouched.
      '';
    };

    requiresMounts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        List of mount units that must be available before ComfyUI starts.
        Useful when dataDir is on a separate mount (NFS, ZFS dataset, etc.).

        Example: [ "home-user-AI.mount" ] for /home/user/AI
        Mount unit names use dashes instead of slashes.
      '';
      example = [ "home-jamesbrink-AI.mount" ];
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.extraPythonPackages == null || cfg.package.outPath == resolvePackage.outPath;
        message = ''
          services.comfyui.extraPythonPackages cannot be combined with a custom
          services.comfyui.package because rebuilding the Python runtime could
          silently discard package overrides.
        '';
      }
    ];

    nixpkgs.config = lib.mkIf (cfg.cudaCapabilities != null) {
      cudaCapabilities = cfg.cudaCapabilities;
    };

    # Create system user/group only when using default "comfyui" names
    users.users = lib.mkIf (cfg.createUser && isSystemUser) {
      ${cfg.user} = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
        description = "ComfyUI service user";
      };
    };

    users.groups = lib.mkIf (cfg.createUser && isSystemGroup) {
      ${cfg.group} = { };
    };

    systemd.tmpfiles.rules = [ dataDirRule ];

    systemd.services.comfyui = {
      description = serviceDescription;
      after = [ "network-online.target" ] ++ cfg.requiresMounts;
      wants = [ "network-online.target" ];
      requires = cfg.requiresMounts;
      wantedBy = [ "multi-user.target" ];
      path =
        lib.optionals useRocm [
          # rocminfo suppresses a ComfyUI startup warning about missing AMD GPU info
          pkgs.rocmPackages.rocminfo
        ]
        ++ lib.optionals useXpu [
          # clinfo helps users diagnose Intel GPU visibility from the service env
          pkgs.clinfo
        ];

      # Symlink declarative custom nodes before starting
      preStart = customNodesPreStart;

      serviceConfig = lib.mkMerge [
        {
          Type = "simple";
          User = cfg.user;
          Group = cfg.group;
          WorkingDirectory = cfg.dataDir;
          ExecStart = execStart;
          Restart = "on-failure";
          RestartSec = 5;

          # Security hardening
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          # Disable ProtectHome when dataDir is under /home/
          ProtectHome = !dataDirInHome;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;

          # Allow writes to data directory
          ReadWritePaths = [ cfg.dataDir ];

          # Allow GPU access (required for CUDA/ROCm)
          SupplementaryGroups = [
            "video"
            "render"
          ];
        }
        (lib.optionalAttrs isDefaultDataDir { StateDirectory = "comfyui"; })
      ];

      environment = env;
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];
  };
}

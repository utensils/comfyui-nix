{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.comfyui;
  t = lib.types;
  opt =
    type: default: description:
    lib.mkOption { inherit type default description; };
  useCuda = cfg.gpuSupport == "cuda";
  useRocm = cfg.gpuSupport == "rocm";
  useXpu = cfg.gpuSupport == "xpu";

  gpuPackage =
    backend:
    cfg.packageSet.${backend}
      or (throw "comfy-ui with ${backend} support is only available on x86_64 Linux");

  resolvePackage =
    if useCuda then
      gpuPackage "cuda"
    else if useRocm then
      gpuPackage (if cfg.rocmChannel == "rocm72" then "rocm72" else "rocm")
    else if useXpu then
      gpuPackage "xpu"
    else
      cfg.packageSet.default;

  effectivePackage =
    if cfg.extraPythonPackages == null || cfg.package.outPath != resolvePackage.outPath then
      cfg.package
    else
      resolvePackage.withExtraPythonPackages cfg.extraPythonPackages;

  attentionFlags = lib.splitString " " "--use-split-cross-attention --use-quad-cross-attention --use-pytorch-cross-attention --use-sage-attention --use-flash-attention";
  hasAttentionFlag = lib.any (arg: lib.elem arg attentionFlags) cfg.extraArgs;

  args = [
    "--listen"
    cfg.listenAddress
    "--port"
    (toString cfg.port)
    "--base-directory"
    cfg.dataDir
  ]
  ++ lib.optional cfg.enableManager "--enable-manager"
  ++ lib.optional (
    useRocm && cfg.rocmUsePyTorchAttention && !hasAttentionFlag
  ) "--use-pytorch-cross-attention"
  ++ cfg.extraArgs;

  env =
    lib.optionalAttrs (!cfg.bundledCustomNodes) { COMFY_SKIP_BUNDLED_NODES = "1"; }
    // lib.optionalAttrs (!cfg.bundledTemplateInputs) { COMFY_SKIP_TEMPLATE_INPUTS = "1"; }
    // cfg.environment;

  execStart = "${effectivePackage}/bin/comfy-ui ${lib.concatStringsSep " " (map lib.escapeShellArg args)}";

  customNodesPreStart = lib.optionalString (cfg.customNodes != { }) ''
    mkdir -p "${cfg.dataDir}/custom_nodes"
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: src:
        let
          target = "${cfg.dataDir}/custom_nodes/${name}";
        in
        ''
          if [[ -e "${target}" || -L "${target}" ]]; then
            if [[ ! -L "${target}" || "$(readlink "${target}")" != "${src}" ]]; then
              rm -rf "${target}"
            fi
          fi
          if [[ ! -e "${target}" && ! -L "${target}" ]]; then
            ln -s "${src}" "${target}"
          fi
        ''
      ) cfg.customNodes
    )}
  '';
in
{
  # Take over namespace from nixpkgs' services/misc/comfyui.nix to avoid duplicate enable option.
  disabledModules = [ "services/misc/comfyui.nix" ];

  options.services.comfyui = {
    enable = lib.mkEnableOption "ComfyUI service";
    gpuSupport = opt (t.enum (
      lib.splitString " " "cuda rocm xpu none"
    )) "none" "GPU acceleration backend (`cuda`, `rocm`, `xpu`, or `none` for CPU).";
    rocmChannel =
      opt
        (t.enum [
          "rocm71"
          "rocm72"
        ])
        "rocm71"
        "ROCm wheel channel when `gpuSupport = \"rocm\"` (`rocm71` default; `rocm72` for gfx1151/Strix Halo).";
    rocmUsePyTorchAttention = lib.mkOption {
      type = t.bool;
      default = cfg.rocmChannel == "rocm72";
      defaultText = lib.literalExpression ''rocmChannel == "rocm72"'';
      description = "Pass `--use-pytorch-cross-attention` on ROCm unless another attention flag is in `extraArgs`.";
    };
    cudaCapabilities = opt (t.nullOr (
      t.listOf t.str
    )) null "Optional `nixpkgs.config.cudaCapabilities` list (leave `null` with `readOnlyPkgs`).";
    enableManager = opt t.bool false "Pass `--enable-manager` to enable built-in ComfyUI Manager.";
    packageSet = lib.mkOption {
      type = t.lazyAttrsOf t.raw;
      internal = true;
      default = {
        default = pkgs.comfy-ui;
        cuda = pkgs.comfy-ui-cuda;
        rocm = pkgs.comfy-ui-rocm;
        rocm72 = pkgs.comfy-ui-rocm72;
        xpu = pkgs.comfy-ui-xpu;
      };
      defaultText = lib.literalMD "the `comfy-ui*` attributes from `comfyui-nix.overlays.default`";
      description = "Backend-keyed comfyui-nix packages backing the default `services.comfyui.package`.";
    };
    package = lib.mkOption {
      type = t.package;
      default = resolvePackage;
      defaultText = lib.literalMD "the comfyui-nix package matching `gpuSupport`";
      description = "ComfyUI package to run (defaults to the package matching `gpuSupport`).";
    };
    port = opt t.port 8188 "Port for ComfyUI to listen on.";
    listenAddress = opt t.str "127.0.0.1" "Address to listen on (use `0.0.0.0` for all interfaces).";
    dataDir =
      opt t.str "/var/lib/comfyui"
        "Base directory for ComfyUI data (models, input, output, custom nodes).";
    user = opt t.str "comfyui" "User account to run ComfyUI under.";
    group = opt t.str "comfyui" "Group to run ComfyUI under.";
    createUser =
      opt t.bool true
        "Create the dedicated `comfyui` system user and group when using default names.";
    openFirewall = opt t.bool false "Open the configured port in the firewall.";
    extraArgs = opt (t.listOf t.str) [ ] "Extra CLI arguments passed to ComfyUI.";
    environment = opt (t.attrsOf t.str) { } "Environment variables for the ComfyUI service.";
    extraPythonPackages = lib.mkOption {
      type = t.nullOr (t.functionTo (t.listOf t.package));
      default = null;
      defaultText = lib.literalExpression "null";
      description = "Extra Python packages layered onto the selected backend runtime (incompatible with custom `package`).";
    };
    customNodes =
      opt (t.attrsOf t.package) { }
        "Declarative custom nodes symlinked into `custom_nodes/` at service start.";
    bundledCustomNodes =
      opt t.bool true
        "Link bundled third-party custom nodes into `custom_nodes/` (`model_downloader` always stays linked).";
    bundledTemplateInputs =
      opt t.bool true
        "Copy bundled workflow template inputs into `input/` via reflinks (set `false` to opt out).";
    requiresMounts = opt (t.listOf t.str) [ ] "Mount units to wait for before starting ComfyUI.";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.extraPythonPackages == null || cfg.package.outPath == resolvePackage.outPath;
        message = "services.comfyui.extraPythonPackages cannot be combined with a custom services.comfyui.package.";
      }
    ];

    nixpkgs.config = lib.mkIf (cfg.cudaCapabilities != null) {
      cudaCapabilities = cfg.cudaCapabilities;
    };

    users.users = lib.mkIf (cfg.createUser && cfg.user == "comfyui") {
      ${cfg.user} = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
        description = "ComfyUI service user";
      };
    };
    users.groups = lib.mkIf (cfg.createUser && cfg.group == "comfyui") { ${cfg.group} = { }; };
    systemd.tmpfiles.rules = [ "d ${cfg.dataDir} 0750 ${cfg.user} ${cfg.group} - -" ];

    systemd.services.comfyui = {
      description = "ComfyUI - A powerful and modular diffusion model GUI";
      after = [ "network-online.target" ] ++ cfg.requiresMounts;
      wants = [ "network-online.target" ];
      requires = cfg.requiresMounts;
      wantedBy = [ "multi-user.target" ];
      path = lib.optional useRocm pkgs.rocmPackages.rocminfo ++ lib.optional useXpu pkgs.clinfo;
      preStart = customNodesPreStart;
      environment = env;
      serviceConfig = lib.mkMerge [
        {
          Type = "simple";
          User = cfg.user;
          Group = cfg.group;
          WorkingDirectory = cfg.dataDir;
          ExecStart = execStart;
          Restart = "on-failure";
          RestartSec = 5;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = !(lib.hasPrefix "/home/" cfg.dataDir);
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
          ReadWritePaths = [ cfg.dataDir ];
          SupplementaryGroups = [
            "video"
            "render"
          ];
        }
        (lib.optionalAttrs (cfg.dataDir == "/var/lib/comfyui") { StateDirectory = "comfyui"; })
      ];
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];
  };
}

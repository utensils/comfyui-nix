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

  listenAddrType = t.strMatching "[^-[:space:]][^[:space:]]*";
  listenArg =
    if lib.isList cfg.listenAddress then
      lib.concatStringsSep "," (lib.unique cfg.listenAddress)
    else
      cfg.listenAddress;

  args = [
    "--listen"
    listenArg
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

  isHomeDataDir = lib.any (p: cfg.dataDir == p || lib.hasPrefix "${p}/" cfg.dataDir) [
    "/home"
    "/root"
    "/run/user"
  ];
  useHomeTmpfs = isHomeDataDir && cfg.user == "comfyui";

  modelNameType = t.addCheck (t.strMatching "[^/\n\r]+") (
    n: n != "." && n != ".." && lib.strings.trim n != ""
  );
  modelEntries = lib.concatMap (
    m:
    let
      drv = pkgs.fetchurl {
        name = lib.strings.sanitizeDerivationName m.name;
        inherit (m) url hash;
      };
    in
    map (p: {
      relPath = "${p}/${m.name}";
      dir = p;
      inherit drv;
    }) m.installPaths
  ) cfg.models;
  modelRelPaths = map (e: e.relPath) modelEntries;
  duplicateModelPaths = lib.attrNames (
    lib.filterAttrs (_: count: count > 1) (
      lib.foldl' (acc: p: acc // { ${p} = (acc.${p} or 0) + 1; }) { } modelRelPaths
    )
  );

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

  modelsPreStart = ''
    # shellcheck disable=SC2016
    MODELS_STATE=${lib.escapeShellArg "${cfg.dataDir}/models/.comfy-declarative-models"}
    if [[ -f "$MODELS_STATE" ]]; then
      while IFS= read -r rel_path || [[ -n "$rel_path" ]]; do
        [[ -z "$rel_path" ]] && continue
        target=${lib.escapeShellArg "${cfg.dataDir}/models"}/"$rel_path"
        if [[ -L "$target" && "$(readlink -- "$target" || true)" == ${lib.escapeShellArg builtins.storeDir}/* ]]; then
          rm -f -- "$target"
        fi
      done < "$MODELS_STATE"
      rm -f -- "$MODELS_STATE"
    fi
    ${lib.optionalString (modelEntries != [ ]) ''
      mkdir -p -- ${lib.escapeShellArg "${cfg.dataDir}/models"}
      : > "$MODELS_STATE"
      ${lib.concatMapStringsSep "\n" (e: ''
        mkdir -p -- ${lib.escapeShellArg "${cfg.dataDir}/models/${e.dir}"}
        target=${lib.escapeShellArg "${cfg.dataDir}/models/${e.relPath}"}
        if [[ ! -e "$target" && ! -L "$target" ]]; then
          ln -s -- ${lib.escapeShellArg "${e.drv}"} "$target"
          printf '%s\n' ${lib.escapeShellArg e.relPath} >> "$MODELS_STATE"
        elif [[ -L "$target" && "$(readlink -- "$target" || true)" == ${lib.escapeShellArg builtins.storeDir}/* ]]; then
          ln -sfn -- ${lib.escapeShellArg "${e.drv}"} "$target"
          printf '%s\n' ${lib.escapeShellArg e.relPath} >> "$MODELS_STATE"
        else
          echo "Warning: $target exists and is not a Nix store symlink; skipping declarative model" >&2
        fi
      '') modelEntries}
    ''}
  '';

  preStartScript = lib.concatStringsSep "\n" (
    lib.filter (s: s != "") [
      customNodesPreStart
      modelsPreStart
    ]
  );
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
    listenAddress = lib.mkOption {
      type = t.either listenAddrType (t.nonEmptyListOf listenAddrType);
      default = "127.0.0.1";
      example = [
        "127.0.0.1"
        "::1"
      ];
      description = "Address (or list of addresses) to listen on (e.g. `\"0.0.0.0\"` or `[ \"127.0.0.1\" \"::1\" ]`).";
    };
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
    models = lib.mkOption {
      type = t.listOf (
        t.submodule {
          options = {
            name = lib.mkOption {
              type = modelNameType;
              description = "Model filename created under `models/<installPath>/<name>` (must not contain `/`).";
            };
            url = lib.mkOption {
              type = t.str;
              description = "Download URL for the model file (pinned `/resolve/<rev>/...` URLs recommended).";
            };
            hash = lib.mkOption {
              type = t.str;
              example = lib.literalExpression "lib.fakeHash";
              description = "SRI hash (`sha256-...`) of the model file.";
            };
            installPaths = lib.mkOption {
              type = t.coercedTo (t.strMatching "[A-Za-z0-9_][A-Za-z0-9_-]*") lib.singleton (
                t.nonEmptyListOf (t.strMatching "[A-Za-z0-9_][A-Za-z0-9_-]*")
              );
              description = "Subdirectory name (or list of names) below `models/`, such as `\"checkpoints\"` or `[ \"loras\" ]`.";
            };
          };
        }
      );
      default = [ ];
      example = lib.literalExpression ''
        [
          {
            name = "RealESRGAN_x4plus_anime_6B.pth";
            url = "https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.2.4/RealESRGAN_x4plus_anime_6B.pth";
            hash = "sha256-+HLYN9PJDtLgUie+1xGvVnGm/RyffX6RyRGmHxVemdo=";
            installPaths = "upscale_models";
          }
        ]
      '';
      description = "Declarative model files fetched with `pkgs.fetchurl` and symlinked into `dataDir/models/<installPath>/<name>`.";
    };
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
      {
        assertion = duplicateModelPaths == [ ];
        message = "services.comfyui.models has duplicate target path(s): ${lib.concatStringsSep ", " duplicateModelPaths}";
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
      preStart = preStartScript;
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
          CapabilityBoundingSet = lib.mkDefault "";
          NoNewPrivileges = true;
          PrivateDevices = false;
          PrivateTmp = true;
          ProtectClock = true;
          ProtectControlGroups = true;
          ProtectHome = lib.mkDefault (if useHomeTmpfs then "tmpfs" else !isHomeDataDir);
          ProtectHostname = true;
          ProtectKernelLogs = true;
          ProtectKernelModules = true;
          ProtectKernelTunables = true;
          ProtectSystem = "strict";
          RemoveIPC = lib.mkDefault (cfg.user == "comfyui" && cfg.group == "comfyui");
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
            "AF_NETLINK"
          ];
          RestrictNamespaces = true;
          RestrictRealtime = true;
          RestrictSUIDSGID = true;
          LockPersonality = true;
          SystemCallArchitectures = "native";
          ReadWritePaths = [ cfg.dataDir ];
          SupplementaryGroups = [
            "video"
            "render"
          ];
        }
        (lib.optionalAttrs useHomeTmpfs { BindPaths = [ cfg.dataDir ]; })
        (lib.optionalAttrs (cfg.dataDir == "/var/lib/comfyui") {
          StateDirectory = "comfyui";
          StateDirectoryMode = "0750";
        })
      ];
    };

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall [ cfg.port ];
  };
}

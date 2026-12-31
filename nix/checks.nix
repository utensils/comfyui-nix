{
  nixpkgs,
  pkgs,
  source,
  packages,
  pythonRuntime,
  pythonFor,
  vendoredPackages,
  nixosModule,
}:
let
  lib = pkgs.lib;
  p = pkgs.stdenv.hostPlatform;
  pythonPackages = (pythonFor "none").pkgs;
  sampleExtras = ps: [
    ps.bcrypt
    ps.pyjwt
    ps.bleach
  ];

  emptyExtended = packages.default.withExtraPythonPackages (_: [ ]);
  duplicateCore = packages.default.withExtraPythonPackages (ps: [ ps.numpy ]);
  extendedPackage = packages.default.withExtraPythonPackages sampleExtras;
  chainedPackage =
    (packages.default.withExtraPythonPackages (ps: [ ps.bcrypt ])).withExtraPythonPackages
      (ps: [
        ps.pyjwt
        ps.bleach
      ]);

  backendSpecs = [
    {
      gpuSupport = "none";
      package = packages.default;
    }
  ]
  ++ lib.concatMap (
    b:
    lib.optional (packages ? ${b}) {
      gpuSupport = b;
      package = packages.${b};
    }
  ) (lib.splitString " " "cuda rocm xpu");

  evalModule =
    serviceConfig:
    nixpkgs.lib.nixosSystem {
      system = p.system;
      modules = [
        nixosModule
        {
          system.stateVersion = "26.05";
          services.comfyui = {
            enable = true;
          }
          // serviceConfig;
        }
      ];
    };

  upstreamModuleDisabled =
    let
      sys = nixpkgs.lib.nixosSystem {
        system = p.system;
        modules = [
          nixosModule
          (
            { modulesPath, lib, ... }:
            {
              imports = [
                {
                  key = "${modulesPath}/services/misc/comfyui.nix";
                  options.services.comfyui.enable = lib.mkEnableOption "ComfyUI (nixpkgs)";
                }
              ];
            }
          )
          { system.stateVersion = "26.05"; }
        ];
      };
      decls = sys.options.services.comfyui.enable.declarations;
    in
    lib.length decls == 1 && lib.hasSuffix "nix/modules/comfyui.nix" (lib.head decls);

  readOnlyPkgsExecStart =
    (nixpkgs.lib.nixosSystem {
      modules = [
        nixpkgs.nixosModules.readOnlyPkgs
        nixosModule
        {
          nixpkgs.pkgs = pkgs;
          system.stateVersion = "26.05";
          services.comfyui.enable = true;
        }
      ];
    }).config.systemd.services.comfyui.serviceConfig.ExecStart;

  backendPackagesPreserved = lib.all (
    { package, ... }:
    let
      ext = package.withExtraPythonPackages (ps: [ ps.bcrypt ]);
    in
    package.pythonRuntime.pkgs.torch.outPath == ext.pythonRuntime.pkgs.torch.outPath
    && package.pythonRuntime.pkgs.numpy.outPath == ext.pythonRuntime.pkgs.numpy.outPath
  ) backendSpecs;

  backendModulesPreserved = lib.all (
    { gpuSupport, package }:
    let
      sys = evalModule {
        inherit gpuSupport;
        extraPythonPackages = ps: [ ps.bcrypt ];
      };
      expected = package.withExtraPythonPackages (ps: [ ps.bcrypt ]);
    in
    lib.hasPrefix expected.outPath sys.config.systemd.services.comfyui.serviceConfig.ExecStart
  ) backendSpecs;

  unsupportedPackageRejected =
    lib.any (a: !a.assertion && lib.hasInfix "cannot be combined with a custom" a.message)
      (evalModule {
        package = packages.default.overrideAttrs (_: {
          pname = "custom-comfy-ui";
        });
        extraPythonPackages = ps: [ ps.bcrypt ];
      }).config.assertions;

  mkExtraCheck =
    {
      name,
      package,
      expectedCudaVersion ? null,
    }:
    let
      ext = package.withExtraPythonPackages sampleExtras;
      cudaSuffix = lib.optionalString (expectedCudaVersion != null) (
        "cu" + lib.replaceStrings [ "." ] [ "" ] expectedCudaVersion
      );
    in
    assert package.pythonRuntime.pkgs.torch.outPath == ext.pythonRuntime.pkgs.torch.outPath;
    assert package.pythonRuntime.pkgs.numpy.outPath == ext.pythonRuntime.pkgs.numpy.outPath;
    pkgs.runCommand name { nativeBuildInputs = [ ext.pythonRuntime ]; } ''
      ${ext.pythonRuntime}/bin/python - <<'PY'
      import aiohttp, bcrypt, bleach, jwt, numpy, torch
      for m in (aiohttp, bcrypt, bleach, jwt, numpy, torch):
          assert m.__version__
      ${lib.optionalString (expectedCudaVersion != null) ''
        assert torch.__version__.endswith("+${cudaSuffix}")
        assert torch.version.cuda == "${expectedCudaVersion}"
      ''}
      PY
      touch $out
    '';

  expectedTorchVersions = {
    cuda = "+cu";
    rocm = "+rocm";
    xpu = "+xpu";
  };
  mkTorchRuntimeDeps =
    backend: removedRequirements:
    let
      torchPython = (pythonFor backend).withPackages (ps: [ ps.torch ]);
      removedTuple = lib.concatMapStrings (r: ''"${r}", '') removedRequirements;
    in
    pkgs.runCommand "${backend}-torch-runtime-deps" { nativeBuildInputs = [ torchPython ]; } ''
      ${torchPython}/bin/python - <<'PY'
      import importlib.metadata, setuptools, torch
      reqs = importlib.metadata.requires("torch") or []
      assert not any(r.startswith((${removedTuple})) for r in reqs)
      assert setuptools.__version__ and torch.__version__
      assert "${expectedTorchVersions.${backend}}" in torch.__version__, torch.__version__
      PY
      touch $out
    '';

  runtimeDepsPackages = {
    facexlib = pythonPackages.facexlib;
    manager = vendoredPackages.comfyuiManager;
    mss =
      assert p.isDarwin -> !pythonPackages.mss.doInstallCheck;
      pythonPackages.mss;
  };

  pythonTag = "cp" + lib.replaceStrings [ "." ] [ "" ] (pythonFor "none").pythonVersion;
  versions = import ./versions.nix;
  wheelChannels =
    if p.isDarwin then
      { inherit (versions.pytorchWheels) darwinArm64; }
    else
      removeAttrs versions.pytorchWheels [ "darwinArm64" ]
      // {
        xpuRuntime = { inherit (versions.xpuRuntime) triton-xpu; };
      };
  wheelPinsMissingHash = lib.concatLists (
    lib.mapAttrsToList (
      ch: ws:
      lib.mapAttrsToList (n: _: "${ch}.${n}") (lib.filterAttrs (_: s: !(s.hashes ? ${pythonTag})) ws)
    ) wheelChannels
  );

  mkSrcCheck =
    name: nativeBuildInputs: cmd:
    pkgs.runCommand name
      {
        inherit nativeBuildInputs;
        src = source;
      }
      ''
        cp -r $src source && chmod -R u+w source && cd source
        ${cmd}
        touch $out
      '';
in
{
  package = packages.default;
  python-runtime-deps = pkgs.linkFarm "python-runtime-deps" (
    lib.mapAttrsToList (name: path: { inherit name path; }) runtimeDepsPackages
  );
  wheel-pins =
    assert lib.assertMsg (wheelPinsMissingHash == [ ])
      "nix/versions.nix: no ${pythonTag} hash pinned for ${lib.concatStringsSep ", " wheelPinsMissingHash}";
    pkgs.runCommand "wheel-pins" { } "touch $out";

  extra-python-packages =
    assert emptyExtended.outPath == packages.default.outPath;
    assert emptyExtended.pythonRuntime.outPath == pythonRuntime.outPath;
    assert duplicateCore.pythonRuntime.outPath == pythonRuntime.outPath;
    assert backendPackagesPreserved;
    assert lib.hasPrefix packages.default.outPath
      (evalModule { }).config.systemd.services.comfyui.serviceConfig.ExecStart;
    assert lib.hasPrefix extendedPackage.outPath
      (evalModule { extraPythonPackages = sampleExtras; })
      .config.systemd.services.comfyui.serviceConfig.ExecStart;
    assert unsupportedPackageRejected;
    assert backendModulesPreserved;
    pkgs.runCommand "extra-python-packages" { nativeBuildInputs = [ chainedPackage.pythonRuntime ]; } ''
      ${chainedPackage.pythonRuntime}/bin/python - <<'PY'
      import aiohttp, bcrypt, bleach, jwt, numpy, torch
      for m in (aiohttp, bcrypt, bleach, jwt, numpy, torch):
          assert m.__version__
      PY
      touch $out
    '';

  extra-python-packages-runtime = mkExtraCheck {
    name = "extra-python-packages-runtime";
    package = packages.default;
  };
  venv-precedence = pkgs.runCommand "venv-precedence" { nativeBuildInputs = [ packages.default ]; } ''
    launcher=$(readlink -f ${packages.default}/bin/comfy-ui)
    ! grep -q 'PIP_TARGET=' "$launcher"
    grep -q 'exec "\$VENV_DIR/bin/python"' "$launcher"

    base=$(mktemp -d)
    # Run the actual launcher up through ComfyUI --help to generate .venv, sitecustomize.py, and Manager config.
    COMFY_SKIP_TEMPLATE_INPUTS=1 COMFY_SKIP_BUNDLED_NODES=1 \
      "$launcher" --base-directory "$base" --help >/dev/null

    grep -q '^use_uv = False$' "$base/user/__manager/config.ini"
    constraints=$(sed -n 's/.*PIP_CONSTRAINT="\([^"]*\)".*/\1/p' "$launcher" | head -n1)
    test -f "$constraints"
    ! grep -q '^huggingface-hub<2\.0$' "$constraints"

    venv="$base/.venv"
    sp="$venv/lib/python${(pythonFor "none").pythonVersion}/site-packages"
    echo 'SHADOW = True' > "$sp/aiohttp.py"
    echo 'VENV_ONLY = True' > "$sp/comfy_venv_only_test.py"

    VIRTUAL_ENV="$venv" PYTHONPATH="$base/.comfyui_sitecustomize" "$venv/bin/python" -s - <<'PY'
    import importlib.metadata, os, sys
    import aiohttp, comfy_venv_only_test
    assert os.path.realpath(sys.prefix) == os.path.realpath(os.environ["VIRTUAL_ENV"])
    assert not getattr(aiohttp, "SHADOW", False), f"venv shadowed Nix aiohttp: {aiohttp.__file__}"
    assert comfy_venv_only_test.VENV_ONLY is True
    assert importlib.metadata.version("torch")
    assert importlib.metadata.version("huggingface-hub")
    PY

    VIRTUAL_ENV="$venv" PYTHONPATH="$base/.comfyui_sitecustomize" COMFY_VENV_PRECEDENCE=prefer-venv "$venv/bin/python" -s - <<'PY'
    import aiohttp
    assert getattr(aiohttp, "SHADOW", False) is True, f"prefer-venv did not override Nix: {aiohttp.__file__}"
    PY
    touch $out
  '';
  nixos-module-namespace =
    assert upstreamModuleDisabled;
    pkgs.runCommand "nixos-module-namespace" { } "touch $out";
  nixos-module-read-only-pkgs =
    assert lib.hasPrefix packages.default.outPath readOnlyPkgsExecStart;
    pkgs.runCommand "nixos-module-read-only-pkgs" { } "touch $out";
  comfyui-smoke-test =
    let
      hasKornia = p.isDarwin || (p.isLinux && p.isx86_64);
    in
    pkgs.runCommand "comfyui-smoke-test"
      {
        nativeBuildInputs = [
          packages.default
          pythonRuntime
        ];
      }
      ''
        tmp=$(mktemp -d)
        reqs="${packages.default.comfyuiSrc}/requirements.txt"
        ${lib.optionalString (!hasKornia) ''
          grep -Ev '^[[:space:]]*kornia([[:space:]<>=!~;]|$)' "$reqs" > "$tmp/requirements.txt"
          reqs="$tmp/requirements.txt"
        ''}
        HOME="$tmp" ${pythonRuntime}/bin/pip install --dry-run --no-index --no-build-isolation \
          --disable-pip-version-check --no-cache-dir \
          -r "$reqs" \
          -r ${packages.default.comfyuiSrc}/manager_requirements.txt
        base="$tmp/base"
        HOME="$tmp" COMFY_SKIP_TEMPLATE_INPUTS=1 COMFY_SKIP_BUNDLED_NODES=1 \
          ${packages.default}/bin/comfy-ui --base-directory "$base" --cpu --quick-test-for-ci
        touch $out
      '';
  comfyui-src-override =
    let
      fakeSrc = pkgs.writeTextDir "main.py" "print('fork')\n";
      fakeFlakeInput = {
        outPath = "${fakeSrc}";
      };
      overridden = packages.default.withComfyuiSrc {
        src = fakeSrc;
        patches = [ ];
      };
      overriddenDefaultPatches = packages.default.withComfyuiSrc fakeSrc;
      overriddenSpecDefaultPatches = packages.default.withComfyuiSrc { src = fakeSrc; };
      overriddenFlakeInput = packages.default.withComfyuiSrc fakeFlakeInput;
      overriddenPatchesOnly = packages.default.withComfyuiSrc { patches = [ ]; };
      composedA = overridden.withExtraPythonPackages (ps: [ ps.bcrypt ]);
      composedB = (packages.default.withExtraPythonPackages (ps: [ ps.bcrypt ])).withComfyuiSrc {
        src = fakeSrc;
        patches = [ ];
      };
      backendsPreserved = lib.all (
        { package, ... }:
        (package.withComfyuiSrc {
          src = fakeSrc;
          patches = [ ];
        }).pythonRuntime.outPath == package.pythonRuntime.outPath
      ) backendSpecs;
    in
    assert overridden.comfyuiSrc == fakeSrc;
    assert overridden.outPath != packages.default.outPath;
    assert overriddenDefaultPatches.comfyuiSrc != fakeSrc;
    assert overriddenDefaultPatches.comfyuiSrc != packages.default.comfyuiSrc;
    assert overriddenSpecDefaultPatches.outPath == overriddenDefaultPatches.outPath;
    assert overriddenFlakeInput.comfyuiSrc != packages.default.comfyuiSrc;
    assert overriddenPatchesOnly.comfyuiSrc != packages.default.comfyuiSrc;
    assert overriddenPatchesOnly.pythonRuntime.outPath == packages.default.pythonRuntime.outPath;
    assert
      !(builtins.tryEval (
        builtins.seq
          (packages.default.withComfyuiSrc {
            src = fakeSrc;
            patchess = [ ];
          }).outPath
          true
      )).success;
    assert
      !(builtins.tryEval (builtins.seq (packages.default.withComfyuiSrc { }).outPath true)).success;
    assert backendsPreserved;
    assert composedA.comfyuiSrc == fakeSrc;
    assert composedB.comfyuiSrc == fakeSrc;
    assert composedA.outPath == composedB.outPath;
    pkgs.runCommand "comfyui-src-override" { } "touch $out";

  pytest = mkSrcCheck "pytest" [ (pkgs.python3.withPackages (ps: [ ps.pytest ])) ] ''
    PYTHONPATH=src/custom_nodes/model_downloader pytest src/custom_nodes/model_downloader/test_model_downloader.py -v
  '';
  ruff-check = mkSrcCheck "ruff-check" [ pkgs.ruff ] "ruff check --no-cache src/";
  pyright-check = mkSrcCheck "pyright-check" [
    pkgs.pyright
  ] "pyright --pythonpath ${pkgs.python3.withPackages (ps: [ ps.aiohttp ])}/bin/python src/";
  nixfmt = mkSrcCheck "nixfmt-check" [
    pkgs.nixfmt
    pkgs.findutils
  ] "find . -name '*.nix' -type f -exec nixfmt --check {} +";
  shellcheck = mkSrcCheck "shellcheck" [
    pkgs.shellcheck
    pkgs.findutils
  ] "find scripts -name '*.sh' -type f -exec shellcheck {} +";
}
// lib.mapAttrs' (name: pkg: lib.nameValuePair "${name}-runtime-deps" pkg) runtimeDepsPackages
// lib.optionalAttrs p.isLinux {
  nixos-module-hardening-and-models =
    let
      defaultSys = evalModule { };
      defaultSvc = defaultSys.config.systemd.services.comfyui.serviceConfig;
      homeComfySys = evalModule { dataDir = "/home/comfyui/data"; };
      homeComfySvc = homeComfySys.config.systemd.services.comfyui.serviceConfig;
      sharedGroupSys = evalModule {
        user = "comfyui";
        group = "users";
      };
      sharedGroupSvc = sharedGroupSys.config.systemd.services.comfyui.serviceConfig;
      homeUserSys = evalModule {
        user = "alice";
        group = "users";
        dataDir = "/home/alice/ai";
      };
      homeUserSvc = homeUserSys.config.systemd.services.comfyui.serviceConfig;
      overrideProtectHomeSys = nixpkgs.lib.nixosSystem {
        system = p.system;
        modules = [
          nixosModule
          {
            system.stateVersion = "26.05";
            services.comfyui = {
              enable = true;
              dataDir = "/home/comfyui/data";
            };
            systemd.services.comfyui.serviceConfig = {
              ProtectHome = false;
              CapabilityBoundingSet = [ "CAP_NET_BIND_SERVICE" ];
            };
          }
        ];
      };
      overrideProtectHomeSvc = overrideProtectHomeSys.config.systemd.services.comfyui.serviceConfig;
      dualListenSys = evalModule {
        listenAddress = [
          "127.0.0.1"
          "::1"
          "127.0.0.1"
        ];
      };
      strListenSys = evalModule { listenAddress = "0.0.0.0"; };
      modelsSys = evalModule {
        dataDir = "/__COMFY TEST DATADIR__";
        models = [
          {
            name = "My Model (v1) \$foo.safetensors";
            url = "https://example.invalid/model.safetensors";
            hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
            installPaths = [
              "checkpoints"
              "loras"
            ];
          }
          {
            name = "-upscaler.pth";
            url = "https://example.invalid/upscaler.pth";
            hash = "sha256-BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=";
            installPaths = "upscale_models";
          }
        ];
      };
      emptyModelsSys = evalModule {
        dataDir = "/__COMFY TEST DATADIR__";
        models = [ ];
      };
      dupModelsSys = evalModule {
        models = [
          {
            name = "same.safetensors";
            url = "https://example.invalid/a.safetensors";
            hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
            installPaths = "checkpoints";
          }
          {
            name = "same.safetensors";
            url = "https://example.invalid/b.safetensors";
            hash = "sha256-BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=";
            installPaths = [ "checkpoints" ];
          }
        ];
      };
      dupSingleModelSys = evalModule {
        models = [
          {
            name = "dup.safetensors";
            url = "https://example.invalid/a.safetensors";
            hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
            installPaths = [
              "checkpoints"
              "checkpoints"
            ];
          }
        ];
      };
      failsEval =
        cfg:
        !(builtins.tryEval (
          builtins.seq (evalModule cfg).config.systemd.services.comfyui.serviceConfig.ExecStart true
        )).success
        || !(builtins.tryEval (builtins.seq (evalModule cfg).config.systemd.services.comfyui.preStart true))
        .success;
      badModel = name: installPaths: {
        models = [
          {
            inherit name installPaths;
            url = "https://example.invalid/x.safetensors";
            hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
          }
        ];
      };
      modelsPreStartFile = pkgs.writeText "comfyui-models-prestart.sh" (
        builtins.unsafeDiscardStringContext modelsSys.config.systemd.services.comfyui.preStart
      );
      emptyPreStartFile = pkgs.writeText "comfyui-empty-prestart.sh" (
        builtins.unsafeDiscardStringContext emptyModelsSys.config.systemd.services.comfyui.preStart
      );
    in
    assert defaultSvc.ProtectHome == true;
    assert defaultSvc.RemoveIPC == true;
    assert defaultSvc.CapabilityBoundingSet == "";
    assert defaultSvc.PrivateDevices == false;
    assert defaultSvc.ProtectClock == true;
    assert defaultSvc.ProtectHostname == true;
    assert defaultSvc.ProtectKernelLogs == true;
    assert defaultSvc.StateDirectoryMode == "0750";
    assert defaultSvc.SystemCallArchitectures == "native";
    assert lib.elem "AF_NETLINK" defaultSvc.RestrictAddressFamilies;
    assert homeComfySvc.ProtectHome == "tmpfs";
    assert homeComfySvc.BindPaths == [ "/home/comfyui/data" ];
    assert homeComfySvc.RemoveIPC == true;
    assert sharedGroupSvc.RemoveIPC == false;
    assert homeUserSvc.ProtectHome == false;
    assert homeUserSvc.RemoveIPC == false;
    assert !(homeUserSvc ? BindPaths);
    assert overrideProtectHomeSvc.ProtectHome == false;
    assert overrideProtectHomeSvc.CapabilityBoundingSet == [ "CAP_NET_BIND_SERVICE" ];
    assert strListenSys.config.services.comfyui.listenAddress == "0.0.0.0";
    assert lib.hasInfix "--listen 127.0.0.1" defaultSvc.ExecStart;
    assert lib.hasInfix "--listen 0.0.0.0"
      strListenSys.config.systemd.services.comfyui.serviceConfig.ExecStart;
    assert lib.hasInfix "--listen 127.0.0.1,::1"
      dualListenSys.config.systemd.services.comfyui.serviceConfig.ExecStart;
    assert
      !(lib.hasInfix "127.0.0.1,::1,127.0.0.1" dualListenSys.config.systemd.services.comfyui.serviceConfig.ExecStart);
    assert
      !(lib.any (
        a: !a.assertion && lib.hasInfix "services.comfyui" a.message
      ) modelsSys.config.assertions);
    assert lib.any (
      a: !a.assertion && lib.hasInfix "duplicate target path" a.message
    ) dupModelsSys.config.assertions;
    assert lib.any (
      a: !a.assertion && lib.hasInfix "duplicate target path" a.message
    ) dupSingleModelSys.config.assertions;
    assert failsEval { listenAddress = ""; };
    assert failsEval { listenAddress = [ ]; };
    assert failsEval { listenAddress = "-bad"; };
    assert failsEval {
      listenAddress = [
        "127.0.0.1"
        " ::1"
      ];
    };
    assert failsEval (badModel "../escape.safetensors" "checkpoints");
    assert failsEval (badModel "." "checkpoints");
    assert failsEval (badModel ".." "checkpoints");
    assert failsEval (badModel "   " "checkpoints");
    assert failsEval (badModel "ok.safetensors" "../escape");
    assert failsEval (badModel "ok.safetensors" "-bad");
    assert failsEval (badModel "ok.safetensors" [ ]);
    pkgs.runCommand "nixos-module-hardening-and-models" { } ''
      bash -n ${modelsPreStartFile}
      bash -n ${emptyPreStartFile}

      tmp=$(mktemp -d)
      data="$tmp/my data dir"
      mkdir -p "$data"

      sed "s|/__COMFY TEST DATADIR__|$data|g" ${emptyPreStartFile} > "$tmp/empty.sh"
      sed "s|/__COMFY TEST DATADIR__|$data|g" ${modelsPreStartFile} > "$tmp/models.sh"

      # 1. Empty models on fresh dataDir exits 0 without creating models/
      bash -euo pipefail "$tmp/empty.sh"
      test ! -e "$data/models"

      # 2. Pre-create a manual file and a broken non-store symlink that must NOT be clobbered,
      #    plus a broken /nix/store symlink that MUST be replaced.
      mkdir -p "$data/models/loras" "$data/models/upscale_models" "$data/models/checkpoints"
      echo "manual" > "$data/models/loras/My Model (v1) \$foo.safetensors"
      ln -s /nonexistent/manual-target "$data/models/upscale_models/-upscaler.pth"
      ln -s /nix/store/00000000000000000000000000000000-stale "$data/models/checkpoints/My Model (v1) \$foo.safetensors"

      bash -euo pipefail "$tmp/models.sh"
      test -L "$data/models/checkpoints/My Model (v1) \$foo.safetensors"
      test "$(readlink -- "$data/models/checkpoints/My Model (v1) \$foo.safetensors")" != "/nix/store/00000000000000000000000000000000-stale"
      test -f "$data/models/loras/My Model (v1) \$foo.safetensors"
      test ! -L "$data/models/loras/My Model (v1) \$foo.safetensors"
      test "$(cat "$data/models/loras/My Model (v1) \$foo.safetensors")" = "manual"
      test "$(readlink -- "$data/models/upscale_models/-upscaler.pth")" = "/nonexistent/manual-target"

      # 3. Transitioning back to models = [] cleans managed Nix-store symlinks and state file,
      #    while leaving manual files and non-store symlinks untouched.
      bash -euo pipefail "$tmp/empty.sh"
      test ! -L "$data/models/checkpoints/My Model (v1) \$foo.safetensors"
      test ! -e "$data/models/.comfy-declarative-models"
      test "$(cat "$data/models/loras/My Model (v1) \$foo.safetensors")" = "manual"
      test "$(readlink -- "$data/models/upscale_models/-upscaler.pth")" = "/nonexistent/manual-target"

      touch $out
    '';
}
// lib.optionalAttrs (packages ? cuda) {
  cuda-torch-runtime-deps = mkTorchRuntimeDeps "cuda" [
    "cuda-bindings"
    "nvidia-"
    "triton"
  ];
  extra-python-packages-cuda = mkExtraCheck {
    name = "extra-python-packages-cuda";
    package = packages.cuda;
    expectedCudaVersion = "13.0";
  };
}
// lib.optionalAttrs (packages ? rocm) {
  rocm-torch-runtime-deps = mkTorchRuntimeDeps "rocm" [ "triton-rocm" ];
  extra-python-packages-rocm = mkExtraCheck {
    name = "extra-python-packages-rocm";
    package = packages.rocm;
  };
}
// lib.optionalAttrs (packages ? xpu) {
  xpu-torch-runtime-deps = mkTorchRuntimeDeps "xpu" [ ];
  package-xpu = packages.xpu;
  extra-python-packages-xpu = mkExtraCheck {
    name = "extra-python-packages-xpu";
    package = packages.xpu;
  };
}
// lib.optionalAttrs (p.isDarwin || (p.isLinux && p.isx86_64)) {
  comfy-extras-imports =
    pkgs.runCommand "comfy-extras-imports" { nativeBuildInputs = [ pythonRuntime ]; }
      ''
        test -f ${packages.default.customNodes.rgthree-comfy}/web/comfyui/label.js
        grep -q 'name: "rgthree.Label"' ${packages.default.customNodes.rgthree-comfy}/web/comfyui/label.js
        PYTHONPATH=${packages.default.comfyuiSrc} ${pythonRuntime}/bin/python - <<'PY'
        import importlib.util, sys, kornia, kornia_rs
        import comfy_extras.nodes_post_processing, comfy_extras.nodes_latent, comfy_extras.nodes_canny, comfy_extras.nodes_morphology
        assert kornia.__version__ and kornia_rs.__file__
        ltx = "${packages.default.customNodes.ltxvideo}"
        spec = importlib.util.spec_from_file_location("comfyui_ltxvideo", f"{ltx}/__init__.py", submodule_search_locations=[ltx])
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        sys.modules[spec.name] = mod
        spec.loader.exec_module(mod)
        assert mod.NODE_CLASS_MAPPINGS
        PY
        touch $out
      '';
}
// lib.optionalAttrs (p.isDarwin && p.isAarch64) {
  darwin-torch-import-order =
    let
      py = (pythonFor "none").withPackages (ps: [
        ps.torch
        ps.opencv-python
      ]);
    in
    pkgs.runCommand "darwin-torch-import-order" { } ''
      for first in cv2 torch; do
        ${py}/bin/python - "$first" <<'PY'
      import importlib, sys
      first = sys.argv[1]
      importlib.import_module(first)
      importlib.import_module("torch" if first == "cv2" else "cv2")
      import torch
      m = torch.arange(256 * 256, dtype=torch.float32).reshape(256, 256)
      torch.testing.assert_close(m @ torch.eye(256), m)
      PY
      done
      touch $out
    '';

  darwin-torch-shared-memory =
    let
      py = (pythonFor "none").withPackages (ps: [ ps.torch ]);
    in
    pkgs.runCommand "darwin-torch-shared-memory" { } ''
      cat > shared-memory.py <<'PY'
      import gc, multiprocessing as mp, torch
      from multiprocessing import resource_tracker
      def worker(q): q.put(torch.ones(4).share_memory_())
      if __name__ == "__main__":
          ctx = mp.get_context("spawn")
          q = ctx.Queue()
          child = ctx.Process(target=worker, args=(q,))
          child.start()
          t = q.get(timeout=20)
          child.join(timeout=20)
          assert child.exitcode == 0
          q.close(); q.join_thread(); del q; gc.collect()
          torch.testing.assert_close(t, torch.ones(4))
          resource_tracker._resource_tracker._stop()
      PY
      ${py}/bin/python -c 'import subprocess, sys; subprocess.run([sys.executable, "shared-memory.py"], check=True, timeout=30)'
      touch $out
    '';
}

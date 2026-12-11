{
  description = "A Nix flake for ComfyUI with Python 3.13";

  nixConfig = {
    extra-substituters = [
      "https://comfyui.cachix.org"
      "https://nix-community.cachix.org"
      "https://cache.nixos-cuda.org"
    ];
    extra-trusted-public-keys = [
      "comfyui.cachix.org-1:33mf9VzoIjzVbp0zwj+fT51HG0y31ZTK3nzYZAX0rec="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      flake-parts,
    }:
    let
      versions = import ./nix/versions.nix;
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      perSystem =
        {
          self',
          pkgs,
          system,
          ...
        }:
        let
          mkPkgs =
            s:
            import nixpkgs {
              system = s;
              config.allowUnfree = true;
            };
          pkgsLinuxX86 = mkPkgs "x86_64-linux";
          pkgsLinuxArm64 = mkPkgs "aarch64-linux";

          pythonOverridesFor =
            p: gpuSupport: rocmChannel:
            import ./nix/python-overrides.nix {
              pkgs = p;
              inherit versions gpuSupport rocmChannel;
            };

          mkPython =
            p: gpuSupport:
            (import ./nix/python.nix { pkgs = p; }).override {
              packageOverrides = pythonOverridesFor p gpuSupport "rocm71";
            };

          mkComfyPackages =
            p:
            {
              gpuSupport ? "none",
              rocmChannel ? "rocm71",
            }:
            import ./nix/packages.nix {
              pkgs = p;
              lib = p.lib;
              inherit versions gpuSupport;
              pythonOverrides = pythonOverridesFor p gpuSupport rocmChannel;
            };

          nativePackages = mkComfyPackages pkgs { };
          nativePackagesCuda = mkComfyPackages pkgs { gpuSupport = "cuda"; };
          nativePackagesRocm = mkComfyPackages pkgs { gpuSupport = "rocm"; };
          nativePackagesRocm72 = mkComfyPackages pkgs {
            gpuSupport = "rocm";
            rocmChannel = "rocm72";
          };
          nativePackagesXpu = mkComfyPackages pkgs { gpuSupport = "xpu"; };

          source = pkgs.lib.cleanSourceWith {
            src = ./.;
            filter =
              path: _:
              let
                rel = pkgs.lib.removePrefix (toString ./. + "/") (toString path);
                excluded = [
                  ".direnv"
                  ".git"
                  "data"
                  "dist"
                  "node_modules"
                  "tmp"
                ];
              in
              !pkgs.lib.any (pre: rel == pre || pkgs.lib.hasPrefix (pre + "/") rel) excluded
              && !pkgs.lib.hasPrefix "result" rel;
          };

          buildShell =
            pyenv:
            pkgs.mkShell {
              packages = [
                pyenv
                pkgs.stdenv.cc
                pkgs.libGL
                pkgs.libGLU
                pkgs.git
                pkgs.nixfmt
                pkgs.ruff
                pkgs.pyright
                pkgs.shellcheck
                pkgs.jq
                pkgs.curl
                pkgs.python3Packages.pytest
              ]
              ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ pkgs.apple-sdk_14 ];
              shellHook =
                let
                  defaultDir =
                    if pkgs.stdenv.hostPlatform.isDarwin then
                      "$HOME/Library/Application Support/comfy-ui"
                    else
                      "$HOME/.config/comfy-ui";
                in
                ''
                  export COMFY_USER_DIR="${defaultDir}"
                  mkdir -p "$COMFY_USER_DIR"
                  export PYTHONPATH="$PWD:$PYTHONPATH"
                '';
            };
        in
        {
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            config = {
              allowUnfree = true;
              allowUnsupportedSystem = system == "aarch64-linux";
            };
          };

          packages = {
            default = nativePackages.default;
            comfyui = nativePackages.default;
            dockerImageLinux = (mkComfyPackages pkgsLinuxX86 { }).dockerImage;
            dockerImageLinuxCuda = (mkComfyPackages pkgsLinuxX86 { gpuSupport = "cuda"; }).dockerImageCuda;
            dockerImageLinuxRocm = (mkComfyPackages pkgsLinuxX86 { gpuSupport = "rocm"; }).dockerImageRocm;
            dockerImageLinuxXpu = (mkComfyPackages pkgsLinuxX86 { gpuSupport = "xpu"; }).dockerImageXpu;
            dockerImageLinuxArm64 = (mkComfyPackages pkgsLinuxArm64 { }).dockerImage;
          }
          // pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
            dockerImage = nativePackages.dockerImage;
          }
          // pkgs.lib.optionalAttrs (pkgs.stdenv.hostPlatform.isLinux && pkgs.stdenv.hostPlatform.isx86_64) {
            cuda = nativePackagesCuda.default;
            dockerImageCuda = nativePackagesCuda.dockerImageCuda;
            rocm = nativePackagesRocm.default;
            rocm72 = nativePackagesRocm72.default;
            dockerImageRocm = nativePackagesRocm.dockerImageRocm;
            xpu = nativePackagesXpu.default;
            dockerImageXpu = nativePackagesXpu.dockerImageXpu;
          };

          legacyPackages.customNodes = import ./nix/custom-nodes.nix {
            inherit pkgs versions;
            lib = pkgs.lib;
            python = mkPython pkgs "none";
          };

          apps = import ./nix/apps.nix {
            inherit pkgs;
            packages = self'.packages;
          };

          devShells = {
            default = buildShell (
              (mkPython pkgs "none").withPackages (ps: [
                ps.setuptools
                ps.wheel
                ps.pip
              ])
            );
            rocm = buildShell nativePackagesRocm.pythonRuntime;
          };

          formatter = pkgs.writeShellApplication {
            name = "nixfmt-tree";
            runtimeInputs = [
              pkgs.nixfmt
              pkgs.findutils
            ];
            text = ''
              opts=(); paths=()
              for arg in "$@"; do
                case "$arg" in -*) opts+=("$arg") ;; *) paths+=("$arg") ;; esac
              done
              [[ ''${#paths[@]} -eq 0 ]] && paths=(.)
              find "''${paths[@]}" -name '*.nix' -type f -exec nixfmt ''${opts[@]+"''${opts[@]}"} {} +
            '';
          };

          checks = import ./nix/checks.nix {
            inherit nixpkgs pkgs source;
            packages = self'.packages;
            pythonRuntime = nativePackages.pythonRuntime;
            pythonFor = mkPython pkgs;
            vendoredPackages = nativePackages.vendoredPackages;
            nixosModule = self.nixosModules.default;
          };
        };

      flake = {
        lib = import ./nix/lib/custom-nodes.nix {
          lib = nixpkgs.lib;
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        };

        overlays.default =
          final: _:
          let
            sys = final.stdenv.hostPlatform.system;
            isX86Linux = final.stdenv.hostPlatform.isLinux && final.stdenv.hostPlatform.isx86_64;
            x86Pkg =
              name: attr:
              if isX86Linux then
                self.packages.${sys}.${attr}
              else
                throw "${name} is only available on x86_64 Linux";
          in
          {
            comfyui-nix = self.legacyPackages.${sys};
            comfyui = self.packages.${sys}.default;
            comfy-ui = self.packages.${sys}.default;
            comfy-ui-cuda = x86Pkg "comfy-ui-cuda" "cuda";
            comfy-ui-rocm = x86Pkg "comfy-ui-rocm" "rocm";
            comfy-ui-rocm72 = x86Pkg "comfy-ui-rocm72" "rocm72";
            comfy-ui-xpu = x86Pkg "comfy-ui-xpu" "xpu";
            comfyui-custom-nodes = self.legacyPackages.${sys}.customNodes;
          };

        nixosModules.default =
          { pkgs, ... }:
          {
            imports = [ ./nix/modules/comfyui.nix ];
            services.comfyui.packageSet = self.packages.${pkgs.stdenv.hostPlatform.system};
          };
      };
    };
}

{
  pkgs,
  packages,
}:
let
  lib = pkgs.lib;
  mkApp = name: description: text: runtimeInputs: {
    type = "app";
    program = "${pkgs.writeShellApplication { inherit name text runtimeInputs; }}/bin/${name}";
    meta = { inherit description; };
  };
  mkRunApp =
    pkgAttr: description:
    lib.optionalAttrs (packages ? ${pkgAttr}) {
      ${pkgAttr} = {
        type = "app";
        program = "${packages.${pkgAttr}}/bin/comfy-ui";
        meta = { inherit description; };
      };
    };
  mkDockerApp =
    appName: pkgAttr: description: runHint:
    let
      isArchive = lib.hasPrefix "dockerImageLinux" pkgAttr;
      loadCmd =
        if isArchive then
          "docker load < ${packages.${pkgAttr}}"
        else
          "${packages.${pkgAttr}} | docker load";
    in
    lib.optionalAttrs (packages ? ${pkgAttr}) {
      ${appName} = mkApp appName description ''
        echo "Loading ${description}..."
        ${loadCmd}
        echo "Loaded! Run with: ${runHint}"
      '' [ pkgs.docker ];
    };
in
{
  default = {
    type = "app";
    program = "${packages.default}/bin/comfy-ui";
    meta.description = "Run ComfyUI with Nix";
  };
  update =
    mkApp "update-comfyui" "Check for ComfyUI updates"
      ''
        LATEST=$(curl -fsSL https://api.github.com/repos/Comfy-Org/ComfyUI/releases/latest | jq -r '.tag_name')
        echo "Latest ComfyUI release: $LATEST"
        echo "Update inputs.comfyui.url in flake.nix, run 'nix flake lock --update-input comfyui', update nix/versions.nix (comfyui.version = \"''${LATEST#v}\"), and run ./scripts/update-template-inputs.sh"
      ''
      [
        pkgs.curl
        pkgs.jq
      ];
}
// mkRunApp "cuda" "Run ComfyUI with CUDA"
// mkRunApp "rocm" "Run ComfyUI with ROCm"
// mkRunApp "xpu" "Run ComfyUI with Intel XPU (oneAPI / SYCL)"
//
  mkDockerApp "buildDocker" "dockerImage" "ComfyUI Docker image (CPU)"
    "docker run -p 8188:8188 -v \$PWD/data:/data comfy-ui:latest"
//
  mkDockerApp "buildDockerCuda" "dockerImageCuda" "ComfyUI Docker image (CUDA)"
    "docker run --gpus all -p 8188:8188 -v \$PWD/data:/data comfy-ui:cuda"
//
  mkDockerApp "buildDockerRocm" "dockerImageRocm" "ComfyUI Docker image (ROCm)"
    "docker run --device /dev/kfd --device /dev/dri -p 8188:8188 -v \$PWD/data:/data comfy-ui:rocm"
//
  mkDockerApp "buildDockerXpu" "dockerImageXpu" "ComfyUI Docker image (Intel XPU)"
    "docker run --device /dev/dri -p 8188:8188 -v \$PWD/data:/data comfy-ui:xpu"
//
  mkDockerApp "buildDockerLinux" "dockerImageLinux" "ComfyUI Linux x86_64 Docker image (CPU)"
    "docker run -p 8188:8188 -v \$PWD/data:/data comfy-ui:latest"
//
  mkDockerApp "buildDockerLinuxCuda" "dockerImageLinuxCuda" "ComfyUI Linux x86_64 Docker image (CUDA)"
    "docker run --gpus all -p 8188:8188 -v \$PWD/data:/data comfy-ui:cuda"
//
  mkDockerApp "buildDockerLinuxRocm" "dockerImageLinuxRocm" "ComfyUI Linux x86_64 Docker image (ROCm)"
    "docker run --device /dev/kfd --device /dev/dri -p 8188:8188 -v \$PWD/data:/data comfy-ui:rocm"
//
  mkDockerApp "buildDockerLinuxXpu" "dockerImageLinuxXpu"
    "ComfyUI Linux x86_64 Docker image (Intel XPU)"
    "docker run --device /dev/dri -p 8188:8188 -v \$PWD/data:/data comfy-ui:xpu"
//
  mkDockerApp "buildDockerLinuxArm64" "dockerImageLinuxArm64" "ComfyUI Linux ARM64 Docker image (CPU)"
    "docker run -p 8188:8188 -v \$PWD/data:/data comfy-ui:latest"

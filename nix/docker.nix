{
  pkgs,
  lib,
  versions,
}:
let
  variants = {
    none = {
      title = "";
      desc = " - The most powerful and modular diffusion model GUI";
      env = [ ];
      extraPaths = [ ];
      cmdExtra = [ "--cpu" ];
    };
    cuda = {
      title = " CUDA";
      desc = " with CUDA support for GPU acceleration";
      env = [
        "NVIDIA_VISIBLE_DEVICES=all"
        "NVIDIA_DRIVER_CAPABILITIES=compute,utility"
      ];
      extraPaths = [ ];
      cmdExtra = [ ];
    };
    rocm = {
      title = " ROCm";
      desc = " with ROCm support for GPU acceleration";
      env = [ ];
      extraPaths = [ pkgs.rocmPackages.rocminfo ];
      cmdExtra = [ ];
    };
    xpu = {
      title = " XPU";
      desc = " with Intel XPU support (oneAPI / SYCL) for GPU acceleration";
      env = [ "OCL_ICD_VENDORS=${pkgs.intel-compute-runtime}/etc/OpenCL/vendors" ];
      extraPaths = [
        pkgs.level-zero
        pkgs.intel-compute-runtime
        pkgs.ocl-icd
      ];
      cmdExtra = [ ];
    };
  };
in
{
  mkDockerImage =
    {
      name,
      tag,
      comfyUiPackage,
      gpuSupport ? "none",
      stream ? true,
      extraLabels ? { },
    }:
    let
      v = variants.${gpuSupport};
      builder =
        if stream then pkgs.dockerTools.streamLayeredImage else pkgs.dockerTools.buildLayeredImage;
    in
    builder {
      inherit name tag;
      created = versions.comfyui.releaseDate;
      maxLayers = 100;
      extraCommands = "mkdir -m 1777 tmp";
      contents = [
        pkgs.dockerTools.fakeNss
        pkgs.stdenv.cc.cc.lib
        comfyUiPackage
      ]
      ++ map (n: pkgs.${n}) (
        lib.splitString " " "bash coreutils netcat git curl jq cacert glib libGL libGLU"
      )
      ++ v.extraPaths;
      config = {
        Entrypoint = [ "/bin/comfy-ui" ];
        Cmd = [
          "--listen"
          "0.0.0.0"
        ]
        ++ v.cmdExtra;
        Env = [
          "HOME=/root"
          "USER=root"
          "LOGNAME=root"
          "COMFY_USER_DIR=/data"
          "TMPDIR=/tmp"
          "PATH=/bin:/usr/bin"
          "PYTHONUNBUFFERED=1"
          "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
          "LD_LIBRARY_PATH=${pkgs.stdenv.cc.cc.lib}/lib"
        ]
        ++ v.env;
        ExposedPorts."8188/tcp" = { };
        WorkingDir = "/data";
        Volumes = {
          "/data" = { };
          "/tmp" = { };
        };
        Healthcheck = {
          Test = [
            "CMD"
            "nc"
            "-z"
            "localhost"
            "8188"
          ];
          Interval = 30000000000;
          Timeout = 5000000000;
          Retries = 3;
          StartPeriod = 60000000000;
        };
        Labels = {
          "org.opencontainers.image.title" = "ComfyUI${v.title}";
          "org.opencontainers.image.description" = "ComfyUI${v.desc}";
          "org.opencontainers.image.source" = "https://github.com/utensils/comfyui-nix";
          "org.opencontainers.image.licenses" = "GPL-3.0";
        }
        // extraLabels;
      };
    };
}

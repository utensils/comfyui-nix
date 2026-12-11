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
      extraLabels ? { },
    }:
    let
      v = variants.${gpuSupport};
    in
    pkgs.dockerTools.streamLayeredImage {
      inherit name tag;
      created = versions.comfyui.releaseDate;
      maxLayers = 100;
      contents = [
        pkgs.dockerTools.fakeNss
        pkgs.bash
        pkgs.coreutils
        pkgs.netcat
        pkgs.git
        pkgs.curl
        pkgs.jq
        pkgs.cacert
        pkgs.glib
        pkgs.libGL
        pkgs.libGLU
        pkgs.stdenv.cc.cc.lib
        comfyUiPackage
      ]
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

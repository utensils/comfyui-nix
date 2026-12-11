{
  pkgs,
  versions,
  gpuSupport ? "none", # "none", "cuda", "rocm", "xpu"
  rocmChannel ? "rocm71", # "rocm71" | "rocm72"
}:
let
  lib = pkgs.lib;
  p = pkgs.stdenv.hostPlatform;
  words = lib.splitString " ";
  useCuda = gpuSupport == "cuda" && p.isLinux;
  useRocm = gpuSupport == "rocm" && p.isLinux;
  useXpu = gpuSupport == "xpu" && p.isLinux && p.isx86_64;
  isDarwin = p.isDarwin;
  useDarwinArm64 = isDarwin && p.isAarch64;
  wheelTorch = useCuda || useRocm || useXpu || useDarwinArm64;

  cudaPackages = pkgs.cudaPackages_13;
  sentencepieceNoGperf = pkgs.sentencepiece.override { withGPerfTools = false; };
  pythonTag =
    "cp" + lib.replaceStrings [ "." ] [ "" ] (import ./python.nix { inherit pkgs; }).pythonVersion;

  resolveWheel =
    name: spec:
    spec
    // {
      url = lib.replaceStrings [ "{py}" ] [ pythonTag ] spec.url;
      hash =
        spec.hashes.${pythonTag}
          or (throw "nix/versions.nix: no ${pythonTag} hash pinned for ${name} ${spec.version}");
    };
  resolveWheels = lib.mapAttrs resolveWheel;

  wheelBuildInputs = [
    pkgs.stdenv.cc.cc.lib
    pkgs.zlib
    pkgs.libGL
    pkgs.glib
  ];

  # CUDA libraries replacing `nvidia-*` PyPI wheels (cudaPackages_13 -> CUDA 13.4).
  cudaLibs = lib.optionals useCuda (
    map (n: cudaPackages.${n}) (
      words "cuda_cudart cuda_cupti libcublas libcufft libcurand libcusolver libcusparse libcusparse_lt libcufile libnvshmem cudnn nccl cuda_nvrtc"
    )
  );
  rocmLibs = lib.optionals useRocm [
    pkgs.xz
    pkgs.zstd
    pkgs.bzip2
  ];

  xpuIgnoreMissingLibs = words "libze_loader.so.1 libze_intel_gpu.so.1 libOpenCL.so.1 libigdrcl.so libigc.so.2 librdmacm.so.1 libibverbs.so.1 libucp.so.0 libucs.so.0 libuct.so.0 libnuma.so.1 libpsm2.so.2 libefa.so.1 libfabric.so.1 libnl-3.so.200 libnl-route-3.so.200 libze_loader.so";
  torchaudioFfmpegIgnore = words "libsox.so libavutil.so.56 libavcodec.so.58 libavformat.so.58 libavfilter.so.7 libavdevice.so.58 libavutil.so.57 libavcodec.so.59 libavformat.so.59 libavfilter.so.8 libavdevice.so.59 libavutil.so.58 libavcodec.so.60 libavformat.so.60 libavfilter.so.9 libavdevice.so.60";
  cudaTorchIgnore = words "libcuda.so.1 libtorch.so libtorch_cpu.so libtorch_cuda.so libtorch_python.so libc10.so libc10_cuda.so";
  rocmTorchIgnore = words "libc10.so libc10_hip.so libamdhip64.so.7 libtorch.so libtorch_cpu.so libtorch_hip.so libtorch_python.so libhipblas.so.3 libhipfft.so.0 libhipsolver.so.1 libhipsparse.so.4 libMIOpen.so.1 librocrand.so.1";
  xpuTorchIgnore = words "libc10.so libc10_xpu.so libtorch.so libtorch_cpu.so libtorch_xpu.so libtorch_python.so";

  # Shared builder for pre-built PyTorch wheel families (CUDA/ROCm/XPU/Darwin).
  mkTorchFamily =
    final:
    {
      wheels,
      label,
      platforms,
      linuxLibs ? [ ],
      torchExtra ? { },
      visionIgnore ? [ ],
      visionExtra ? { },
      audioIgnore ? [ ],
    }:
    let
      isLinuxWheel = platforms == [ "x86_64-linux" ];
      commonWheel = spec: {
        inherit (spec) version;
        format = "wheel";
        src = pkgs.fetchurl { inherit (spec) url hash; };
        dontBuild = true;
        dontConfigure = true;
        doCheck = false;
      };
      baseTorchDeps = map (n: final.${n}) (
        words "filelock typing-extensions sympy networkx jinja2 fsspec setuptools"
      );
    in
    {
      torch = final.buildPythonPackage (
        commonWheel wheels.torch
        // {
          pname = "torch";
          propagatedBuildInputs = baseTorchDeps ++ (torchExtra.extraPropagated or [ ]);
          pythonImportsCheck = [ ];
          meta = {
            description = "PyTorch ${wheels.torch.version} (${label})";
            homepage = "https://pytorch.org";
            license = lib.licenses.bsd3;
            inherit platforms;
          };
        }
        // lib.optionalAttrs isLinuxWheel {
          nativeBuildInputs = [
            pkgs.autoPatchelfHook
            pkgs.gnused
          ];
          buildInputs = wheelBuildInputs ++ linuxLibs;
          dontCheckRuntimeDeps = true;
        }
        // removeAttrs torchExtra [ "extraPropagated" ]
      );

      torchvision = final.buildPythonPackage (
        commonWheel wheels.torchvision
        // {
          pname = "torchvision";
          propagatedBuildInputs = [
            final.torch
            final.numpy
            final.pillow
          ];
          pythonImportsCheck = [ ];
          meta = {
            description = "TorchVision ${wheels.torchvision.version} (${label})";
            homepage = "https://pytorch.org/vision";
            license = lib.licenses.bsd3;
            inherit platforms;
          };
        }
        // lib.optionalAttrs isLinuxWheel {
          nativeBuildInputs = [ pkgs.autoPatchelfHook ];
          buildInputs = wheelBuildInputs ++ linuxLibs ++ [ final.torch ];
          autoPatchelfIgnoreMissingDeps = visionIgnore;
        }
        // visionExtra
      );

      torchaudio = final.buildPythonPackage (
        commonWheel wheels.torchaudio
        // {
          pname = "torchaudio";
          propagatedBuildInputs = [ final.torch ];
          pythonImportsCheck = if isLinuxWheel then [ ] else [ "torchaudio" ];
          meta = {
            description = "TorchAudio ${wheels.torchaudio.version} (${label})";
            homepage = "https://pytorch.org/audio";
            license = lib.licenses.bsd2;
            inherit platforms;
          };
        }
        // lib.optionalAttrs isLinuxWheel {
          nativeBuildInputs = [ pkgs.autoPatchelfHook ];
          buildInputs = wheelBuildInputs ++ linuxLibs ++ [ final.torch ];
          autoPatchelfIgnoreMissingDeps = audioIgnore ++ torchaudioFfmpegIgnore;
        }
      );
    };

  stripTorchMetadata = final: lines: ''
    for metadata in "$out/${final.python.sitePackages}"/torch-*.dist-info/METADATA; do
      if [[ -f "$metadata" ]]; then
        ${lib.concatStringsSep "\n    " lines}
      fi
    done
  '';

  avWheels = {
    x86_64-linux = {
      url = "https://files.pythonhosted.org/packages/77/43/96b35170bf2e64e00a41748c6400ff73232dc0fc62ded283679fb07c7fe0/av-17.1.0-cp311-abi3-manylinux_2_28_x86_64.whl";
      hash = "sha256-+aZdH0i4GDI/tBHoA1j4nXfew0CwHSfGst+7nL9Ld58=";
    };
    aarch64-linux = {
      url = "https://files.pythonhosted.org/packages/ad/13/64f6c466471cea225b8b2f4cdc51a571f8a286984b55a08d169b932fda5d/av-17.1.0-cp311-abi3-manylinux_2_28_aarch64.whl";
      hash = "sha256-aiBljsfZanDhSxGW7/ALfN2IMaw7mYaOFri6iyQJCEc=";
    };
    x86_64-darwin = {
      url = "https://files.pythonhosted.org/packages/ec/87/8036b5c781bc3639ea04ef42d4e26da253bd4bd4311d8705b6a1c8824047/av-17.1.0-cp311-abi3-macosx_11_0_x86_64.whl";
      hash = "sha256-rXtKoBEJMyS3EYJF9QrG2yRM/pkA1AclCKUkWisNP0E=";
    };
    aarch64-darwin = {
      url = "https://files.pythonhosted.org/packages/6d/af/dfdf6fc7b17814b50d0aa9e7a7e37b87be91be3890f44b0d525433cd1fd1/av-17.1.0-cp311-abi3-macosx_14_0_arm64.whl";
      hash = "sha256-Q+u+l38Zp/LSvRpOEZZ1oLFeBYUs9zCYRrarkiun/+k=";
    };
  };
in
final: prev:
let
  mkGitHubPy =
    {
      pname,
      repo,
      spec,
      deps,
      extra ? { },
    }:
    final.buildPythonPackage (
      {
        inherit pname;
        inherit (spec) version;
        format = "pyproject";
        src = pkgs.fetchFromGitHub {
          owner = "facebookresearch";
          inherit repo;
          inherit (spec) rev hash;
        };
        nativeBuildInputs = [
          final.setuptools
          final.wheel
        ]
        ++ (extra.extraNative or [ ]);
        propagatedBuildInputs = map (n: final.${n}) (words deps);
        doCheck = false;
      }
      // removeAttrs extra [ "extraNative" ]
    );
in
lib.optionalAttrs useCuda (
  mkTorchFamily final {
    wheels = resolveWheels versions.pytorchWheels.cu130;
    label = "CUDA pre-built wheel";
    platforms = [ "x86_64-linux" ];
    linuxLibs = cudaLibs;
    visionIgnore = cudaTorchIgnore;
    audioIgnore = cudaTorchIgnore;
    torchExtra = {
      autoPatchelfIgnoreMissingDeps = [ "libcuda.so.1" ];
      postInstall = stripTorchMetadata final [
        ''sed -i '/^Requires-Dist: cuda-bindings/d' "$metadata"''
        ''sed -i '/^Requires-Dist: nvidia-/d' "$metadata"''
        ''sed -i '/^Requires-Dist: triton/d' "$metadata"''
      ];
      passthru = {
        cudaSupport = true;
        rocmSupport = false;
        cudaCapabilities = words "7.5 8.0 8.6 8.9 9.0 10.0 12.0";
        inherit cudaPackages;
        rocmPackages = { };
      };
    };
  }
)
// lib.optionalAttrs useDarwinArm64 (
  mkTorchFamily final {
    wheels = resolveWheels versions.pytorchWheels.darwinArm64;
    label = "macOS Apple Silicon MPS";
    platforms = [ "aarch64-darwin" ];
    visionExtra.pythonImportsCheck = [ "torchvision" ];
    torchExtra = {
      pythonRelaxDeps = [ "sympy" ];
      preInstallPhases = [ "pythonRelaxDepsHook" ];
      nativeBuildInputs = [ pkgs.cctools ];
      pythonImportsCheck = [ "torch" ];
      postFixup = ''
        install_name_tool -change @rpath/libomp.dylib \
          ${pkgs.llvmPackages.openmp}/lib/libomp.dylib \
          "$out/${final.python.sitePackages}/torch/lib/libtorch_cpu.dylib"
        rm "$out/${final.python.sitePackages}/torch/lib/libomp.dylib"
        manager="$out/${final.python.sitePackages}/torch/bin/torch_shm_manager"
        mv "$manager" "$manager.real"
        cat > manager-launcher.c <<EOF
        #include <stdio.h>
        #include <unistd.h>
        int main(int argc, char **argv) {
            int max_fd = getdtablesize();
            for (int fd = 3; fd < max_fd; ++fd) close(fd);
            execv("$manager.real", argv);
            perror("torch_shm_manager");
            return 127;
        }
        EOF
        $CC -O2 manager-launcher.c -o "$manager"
      '';
      passthru = {
        cudaSupport = false;
        rocmSupport = false;
      };
    };
  }
)
// lib.optionalAttrs useRocm (
  mkTorchFamily final {
    wheels = resolveWheels versions.pytorchWheels.${rocmChannel};
    label = "ROCm pre-built wheel";
    platforms = [ "x86_64-linux" ];
    linuxLibs = rocmLibs;
    visionIgnore = rocmTorchIgnore;
    audioIgnore = rocmTorchIgnore;
    visionExtra = {
      pythonImportsCheck = [ "torchvision" ];
      postFixup = ''
        local torchLib="${final.torch}/${final.torch.pythonModule.sitePackages}/torch/lib"
        for so in $out/${final.torch.pythonModule.sitePackages}/torchvision/*.so; do
          ${pkgs.patchelf}/bin/patchelf --add-rpath "$torchLib" "$so"
        done
      '';
    };
    torchExtra = {
      postInstall = stripTorchMetadata final [ ''sed -i '/^Requires-Dist: triton-rocm/d' "$metadata"'' ];
      passthru = {
        cudaSupport = false;
        rocmSupport = true;
        cudaPackages = { };
        rocmPackages = pkgs.rocmPackages;
      };
    };
  }
)
// lib.optionalAttrs useXpu (
  let
    tritonXpuWheel = resolveWheel "triton-xpu" versions.xpuRuntime.triton-xpu;
    tritonXpu = final.buildPythonPackage {
      pname = "triton";
      inherit (tritonXpuWheel) version;
      format = "wheel";
      src = pkgs.fetchurl { inherit (tritonXpuWheel) url hash; };
      dontBuild = true;
      dontConfigure = true;
      nativeBuildInputs = [ pkgs.autoPatchelfHook ];
      buildInputs = wheelBuildInputs;
      autoPatchelfIgnoreMissingDeps = xpuIgnoreMissingLibs;
      propagatedBuildInputs = [ final.filelock ];
      pythonImportsCheck = [ ];
      doCheck = false;
      dontCheckRuntimeDeps = true;
      meta = {
        description = "Triton compiler with Intel XPU backend";
        homepage = "https://github.com/intel/intel-xpu-backend-for-triton";
        license = lib.licenses.mit;
        platforms = [ "x86_64-linux" ];
      };
    };

    intelOneapiRuntime = pkgs.stdenv.mkDerivation {
      pname = "intel-oneapi-runtime";
      version = "2025.3";
      srcs = lib.mapAttrsToList (_: spec: pkgs.fetchurl { inherit (spec) url hash; }) (
        lib.filterAttrs (n: _: n != "triton-xpu") versions.xpuRuntime
      );
      dontConfigure = true;
      dontBuild = true;
      dontStrip = true;
      sourceRoot = ".";
      nativeBuildInputs = [
        pkgs.unzip
        pkgs.autoPatchelfHook
      ];
      buildInputs = wheelBuildInputs;
      autoPatchelfIgnoreMissingDeps = xpuIgnoreMissingLibs;
      unpackPhase = ''
        runHook preUnpack
        for whl in $srcs; do
          mkdir -p "wheel_$(basename "$whl" .whl)"
          unzip -q "$whl" -d "wheel_$(basename "$whl" .whl)"
        done
        runHook postUnpack
      '';
      installPhase = ''
        runHook preInstall
        mkdir -p $out/lib $out/share/intel-oneapi
        # Collect .so files from each wheel's .data/data/lib into $out/lib.
        # Later wheels' files overwrite earlier only on exact filename match;
        # Intel wheels use distinct filenames so this is safe.
        for wheel_dir in wheel_*; do
          if [ -d "$wheel_dir" ]; then
            for data_lib in "$wheel_dir"/*.data/data/lib; do
              if [ -d "$data_lib" ]; then
                cp -rn "$data_lib"/. $out/lib/ 2>/dev/null || \
                  cp -r "$data_lib"/. $out/lib/
              fi
            done
            # Also copy any top-level lib dirs (some wheels use that layout)
            if [ -d "$wheel_dir/lib" ]; then
              cp -rn "$wheel_dir/lib"/. $out/lib/ 2>/dev/null || true
            fi
            # Preserve license / manifest files under share/ for compliance
            for meta in "$wheel_dir"/*.dist-info/METADATA; do
              if [ -f "$meta" ]; then
                pname=$(basename "$(dirname "$meta")" .dist-info)
                mkdir -p "$out/share/intel-oneapi/$pname"
                cp "$meta" "$out/share/intel-oneapi/$pname/"
              fi
            done
          fi
        done
        runHook postInstall
      '';
      meta = {
        description = "Combined Intel oneAPI runtime libraries";
        license = lib.licenses.unfreeRedistributable;
        platforms = [ "x86_64-linux" ];
      };
    };
  in
  {
    triton = tritonXpu;
  }
  // mkTorchFamily final {
    wheels = resolveWheels versions.pytorchWheels.xpu;
    label = "Intel XPU oneAPI/SYCL";
    platforms = [ "x86_64-linux" ];
    visionIgnore = xpuTorchIgnore;
    audioIgnore = xpuTorchIgnore;
    torchExtra = {
      nativeBuildInputs = [ pkgs.autoPatchelfHook ];
      buildInputs = wheelBuildInputs ++ [ intelOneapiRuntime ];
      autoPatchelfIgnoreMissingDeps = xpuIgnoreMissingLibs;
      extraPropagated = [ tritonXpu ];
      propagatedNativeBuildInputs = [ intelOneapiRuntime ];
      postInstall = stripTorchMetadata final [
        ''sed -i -E '/^Requires-Dist: (dpcpp-|impi-|intel-|mkl|oneccl|onemkl-|tbb|tcmlib|triton|umf)/d' "$metadata"''
      ];
      passthru = {
        cudaSupport = false;
        rocmSupport = false;
        xpuSupport = true;
        cudaPackages = { };
      };
    };
  }
)
// lib.optionalAttrs (prev ? torch) {
  spandrel = final.buildPythonPackage {
    pname = "spandrel";
    inherit (versions.vendored.spandrel) version;
    format = "wheel";
    src = pkgs.fetchurl { inherit (versions.vendored.spandrel) url hash; };
    dontBuild = true;
    dontConfigure = true;
    nativeBuildInputs = map (n: final.${n}) (words "setuptools wheel ninja");
    propagatedBuildInputs = [
      final.torch
    ]
    ++ lib.concatMap (n: lib.optional (prev ? ${n}) final.${n}) (
      words "torchvision safetensors numpy einops typing-extensions"
    );
    pythonImportsCheck = [ ];
    doCheck = false;
  };
  segment-anything = mkGitHubPy {
    pname = "segment-anything";
    repo = "segment-anything";
    spec = versions.vendored.segment-anything;
    deps = "torch torchvision numpy opencv4 matplotlib pillow";
    extra.pythonImportsCheck = [ "segment_anything" ];
  };
  sam2 = mkGitHubPy {
    pname = "sam2";
    repo = "sam2";
    spec = versions.vendored.sam2;
    deps = "torch torchvision numpy pillow tqdm hydra-core iopath sympy";
    extra = {
      postPatch = ''sed -i '/"torch>=2.5.1"/d' pyproject.toml'';
      extraNative = [ final.pythonRelaxDepsHook ];
      pythonRelaxDeps = words "torchvision torch sympy";
      pythonImportsCheck = [ "sam2" ];
    };
  };
}
// lib.optionalAttrs isDarwin (
  lib.filterAttrs (n: _: prev ? ${n}) (
    lib.genAttrs (words "open-clip-torch inline-snapshot valkey mss") (
      n:
      prev.${n}.overridePythonAttrs (_: {
        doCheck = false;
      })
    )
    // {
      sentencepiece = prev.sentencepiece.overridePythonAttrs (old: {
        buildInputs = [ sentencepieceNoGperf.dev ];
        nativeBuildInputs = old.nativeBuildInputs or [ ];
      });
      torchmetrics = prev.torchmetrics.overridePythonAttrs (old: {
        nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [
          final.setuptools
          final.wheel
        ];
      });
      ultralytics = prev.ultralytics.overridePythonAttrs (old: {
        disabledTests = (old.disabledTests or [ ]) ++ [ "test_data_utils" ];
      });
      httpcore2 = prev.httpcore2.overridePythonAttrs (old: {
        disabledTestPaths = (old.disabledTestPaths or [ ]) ++ [ "tests/httpcore2/test_cancellations.py" ];
      });
      backrefs = prev.backrefs.overridePythonAttrs (old: {
        disabledTests = (old.disabledTests or [ ]) ++ [ "test_timeout" ];
      });
      jupyter-server = prev.jupyter-server.overridePythonAttrs (old: {
        disabledTests = (old.disabledTests or [ ]) ++ [
          "test_no_fd_leak_on_disconnect_with_orphaned_kernel_info_channel"
          "test_disconnect_resolves_orphaned_kernel_info_future"
        ];
      });
      filterpy = prev.filterpy.overridePythonAttrs (old: {
        doCheck = false;
        meta = (old.meta or { }) // {
          broken = false;
        };
      });
    }
  )
)
// lib.optionalAttrs (prev ? av && avWheels ? ${p.system}) {
  av = final.buildPythonPackage {
    pname = "av";
    version = "17.1.0";
    format = "wheel";
    src = pkgs.fetchurl avWheels.${p.system};
    dontBuild = true;
    dontConfigure = true;
    propagatedBuildInputs = [ final.numpy ];
    nativeBuildInputs = lib.optionals p.isLinux [ pkgs.autoPatchelfHook ];
    buildInputs = lib.optionals p.isLinux [
      pkgs.stdenv.cc.cc.lib
      pkgs.zlib
    ];
    pythonImportsCheck = [ "av" ];
    doCheck = false;
  };
}
// lib.optionalAttrs (useDarwinArm64 && prev ? peft) {
  peft = prev.peft.overridePythonAttrs (old: {
    disabledTestPaths = (old.disabledTestPaths or [ ]) ++ [
      "tests/test_lorafa.py"
      "tests/test_loraplus.py"
    ];
  });
}
// lib.optionalAttrs (prev ? accelerate) {
  accelerate = prev.accelerate.overridePythonAttrs (old: {
    disabledTests =
      (old.disabledTests or [ ])
      ++ lib.optionals (useCuda || useRocm || useXpu) [ "test_convert_to_fp32" ]
      ++ lib.optionals useDarwinArm64 [ "test_param_mapping_error_handling" ];
    disabledTestPaths =
      (old.disabledTestPaths or [ ])
      ++ lib.optionals useDarwinArm64 [ "tests/fsdp/test_fsdp.py::FSDP2PluginIntegration" ];
  });
}
// lib.optionalAttrs (wheelTorch && prev ? timm) {
  timm = prev.timm.overridePythonAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [
      final.setuptools
      final.wheel
    ];
    nativeCheckInputs = (old.nativeCheckInputs or [ ]) ++ [ pkgs.openssl ];
  });
}
// lib.optionalAttrs (prev ? xformers) {
  xformers = prev.xformers.overridePythonAttrs (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ final.pythonRelaxDepsHook ];
    pythonRelaxDeps = (old.pythonRelaxDeps or [ ]) ++ [ "torch" ];
    preBuild = (old.preBuild or "") + "export MAX_JOBS=2\n";
  });
}
// lib.optionalAttrs (prev ? imageio) {
  imageio = prev.imageio.overridePythonAttrs (old: {
    disabledTests = (old.disabledTests or [ ]) ++ [ "test_process_termination" ];
  });
}
// lib.optionalAttrs (wheelTorch && prev ? torchsde) {
  torchsde = prev.torchsde.overridePythonAttrs (_: {
    doCheck = false;
  });
}
// {
  "color-matcher" = final.buildPythonPackage {
    pname = "color-matcher";
    inherit (versions.vendored."color-matcher") version;
    format = "wheel";
    src = pkgs.fetchurl { inherit (versions.vendored."color-matcher") url hash; };
    propagatedBuildInputs = map (n: final.${n}) (words "numpy pillow scipy");
    doCheck = false;
    dontCheckRuntimeDeps = true;
    pythonImportsCheck = [ "color_matcher" ];
  };
  facexlib = final.buildPythonPackage {
    pname = "facexlib";
    inherit (versions.vendored.facexlib) version;
    format = "wheel";
    src = pkgs.fetchurl { inherit (versions.vendored.facexlib) url hash; };
    dontBuild = true;
    dontConfigure = true;
    nativeBuildInputs = [ pkgs.gnused ];
    pythonRemoveDeps = [ "opencv-python" ];
    preInstallPhases = [ "pythonRelaxDepsHook" ];
    propagatedBuildInputs = map (n: final.${n}) (
      words "numpy opencv4 pillow torch torchvision filterpy numba tqdm"
    );
    postInstall = ''
      miscPy="$out/${final.python.sitePackages}/facexlib/utils/misc.py"
      if [[ -f "$miscPy" ]]; then
        sed -i 's|^ROOT_DIR = os.path.dirname.*|_DEFAULT_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))\nROOT_DIR = os.environ.get("FACEXLIB_MODELPATH", _DEFAULT_ROOT)|' "$miscPy"
      fi
    '';
    doCheck = false;
    pythonImportsCheck = [ "facexlib" ];
  };
}
// lib.optionalAttrs (prev ? insightface) {
  insightface = prev.insightface.overridePythonAttrs (old: {
    postPatch =
      (old.postPatch or "")
      + lib.optionalString isDarwin ''
        substituteInPlace setup.py \
          --replace-fail 'if platform.system() == "Darwin":' 'if False: # Compiler provided by Nix'
      '';
    dependencies = builtins.filter (dep: dep.pname or "" != "mxnet") (old.dependencies or [ ]);
    disabledTests = (old.disabledTests or [ ]) ++ [ "test_cli" ];
    pythonImportsCheck = words "insightface insightface.app insightface.model_zoo";
    meta = (old.meta or { }) // {
      platforms = lib.platforms.unix;
    };
  });
}

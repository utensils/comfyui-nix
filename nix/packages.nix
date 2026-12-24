{
  pkgs,
  lib,
  versions,
  pythonOverrides,
  comfyuiSrc,
  comfyuiPatches ? [ ./patches/comfyui-cpu-fallback.patch ],
  gpuSupport ? "none", # "none", "cuda", "rocm", "xpu"
  extraPythonPackages ? (_: [ ]),
}:
let
  p = pkgs.stdenv.hostPlatform;
  words = lib.splitString " ";
  useCuda = gpuSupport == "cuda" && p.isLinux;
  useRocm = gpuSupport == "rocm" && p.isLinux;
  useXpu = gpuSupport == "xpu" && p.isLinux && p.isx86_64;
  cudaPackages = pkgs.cudaPackages_13;

  xpuRuntimeLibs = lib.optionals useXpu (
    map (n: pkgs.${n}) (words "level-zero intel-compute-runtime ocl-icd")
  );
  # CUDA libs resolvable via bare dlopen() (e.g. libnvrtc.so.13 in issue #71).
  cudaRuntimeLibs = lib.optionals useCuda (
    map (n: cudaPackages.${n}) (
      words "cuda_cudart cuda_cupti cuda_nvrtc libcublas libcufft libcufile libcurand libcusolver libcusparse libcusparse_lt libnvshmem cudnn nccl"
    )
  );
  cudaHome = pkgs.symlinkJoin {
    name = "cuda-home";
    paths = with cudaPackages; [
      (lib.getDev cuda_cudart)
      (lib.getLib cuda_cudart)
      (lib.getOutput "include" cuda_nvrtc)
      (lib.getDev (cudaPackages.cccl or cudaPackages.cuda_cccl))
      cuda_nvcc
    ];
  };

  python = (import ./python.nix { inherit pkgs; }).override { packageOverrides = pythonOverrides; };
  vendored = import ./vendored-packages.nix { inherit pkgs python versions; };
  templateInputs = import ./template-inputs.nix { inherit pkgs; };
  templateInputsManifest = pkgs.writeText "comfyui-template-inputs-manifest" (
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: spec: "${name}=${spec.hash}") templateInputs.files
    )
    + "\n"
  );

  bundledFonts = pkgs.symlinkJoin {
    name = "comfyui-fonts";
    paths = map (n: pkgs.${n}) (words "dejavu_fonts liberation_ttf noto-fonts roboto");
    postBuild = ''
      mkdir -p $out/ttf
      find $out/share/fonts \( -name '*.ttf' -o -name '*.TTF' \) -exec ln -sf {} $out/ttf/ \; 2>/dev/null || true
    '';
  };

  customNodes = import ./custom-nodes.nix {
    inherit
      pkgs
      lib
      python
      versions
      ;
  };
  patchedComfyuiSrc =
    if comfyuiPatches == [ ] then
      comfyuiSrc
    else
      pkgs.applyPatches {
        name = "comfyui-source";
        src = comfyuiSrc;
        patches = comfyuiPatches;
      };
  modelDownloaderDir = builtins.path {
    path = ../src/custom_nodes/model_downloader;
    name = "comfyui-model-downloader";
  };

  pipConstraints = pkgs.writeText "pip-constraints.txt" ''
    transformers>=4.50.3
    tokenizers>=0.22.2
    torch>=2.0.0
    torchvision>=0.15.0
    numpy>=1.25.0
    pillow>=9.0.0
    safetensors>=0.4.2
    aiohttp>=3.11.8
    yarl>=1.18.0
    SQLAlchemy>=2.0.0
    av>=17.1.0
    simpleeval>=1.0.0
    comfyui-frontend-package==${versions.vendored.frontendPackage.version}
    comfyui-workflow-templates==${versions.vendored.workflowTemplates.version}
    comfyui-embedded-docs==${versions.vendored.embeddedDocs.version}
    comfyui-manager==${versions.vendored.manager.version}
    comfy-kitchen==${versions.vendored.comfyKitchen.version}
    comfy-aimdo==${versions.vendored.comfyAimdo.version}
    comfy-angle==${versions.vendored.comfyAngle.version}
    sageattention==${versions.vendored.sageattention.version}
  '';

  managerConfig = pkgs.writeText "comfyui-manager-config.ini" ''
    [default]
    security_level = normal
    network_mode = personal_cloud
    # uv pip ignores PEP 405 include-system-site-packages and would re-download Nix packages.
    use_uv = False
  '';

  pythonRuntime = python.withPackages (
    ps:
    let
      opt = name: lib.optional (ps ? ${name} && lib.meta.availableOn p ps.${name}) ps.${name};
      coreNames = words "pillow numpy einops transformers tokenizers sentencepiece safetensors aiohttp yarl pyyaml requests scipy tqdm psutil alembic sqlalchemy filelock av blake3 pydantic-settings simpleeval pip uv chardet pygithub typer matrix-nio opencv4 imageio-ffmpeg scikit-image piexif matplotlib dill segment-anything sam2 ultralytics mss accelerate gguf protobuf diffusers huggingface-hub timm peft librosa torchdiffeq omegaconf open-clip-torch ftfy onnxruntime color-matcher";
      optList = words "torchaudio ollama pytorch-lightning google-genai google-generativeai torch torchvision torchsde pydantic spandrel pyopengl gitpython toml rich comfy-cli";
      vendoredList = map (n: vendored.${n}) (
        words "comfyuiFrontendPackage comfyuiWorkflowTemplates comfyuiEmbeddedDocs comfyuiManager comfyKitchen comfyAimdo sageattention"
      );
    in
    map (n: ps.${n}) coreNames
    ++ lib.concatMap opt optList
    ++ lib.optionals (p.isDarwin || (p.isLinux && p.isx86_64)) (opt "kornia")
    ++ lib.optionals p.isLinux (
      lib.optional (ps ? bitsandbytes) ps.bitsandbytes
      ++ lib.optional (ps ? xformers) ps.xformers
      ++ opt "triton"
    )
    ++ lib.optional (ps ? insightface) ps.insightface
    ++ lib.optional (ps ? facexlib) ps.facexlib
    ++ vendoredList
    ++ lib.optional (vendored.comfyAngle != null) vendored.comfyAngle
    ++ extraPythonPackages ps
  );

  frontendRoot = "${pythonRuntime}/${python.sitePackages}/comfyui_frontend_package/static";

  libPath = lib.makeLibraryPath (
    [ pkgs.stdenv.cc.cc.lib ]
    ++ map (n: pkgs.${n}) (
      words "glib libGL libice libsm libx11 libxau libxcb libxcomposite libxcursor libxdamage libxdmcp libxext libxfixes libxi libxkbcommon libxrandr libxrender"
    )
    ++ xpuRuntimeLibs
    ++ cudaRuntimeLibs
  );

  defaultDataDir =
    if p.isDarwin then "$HOME/Library/Application Support/comfy-ui" else "$HOME/.config/comfy-ui";
  browserCommand = if p.isDarwin then "/usr/bin/open" else "${pkgs.xdg-utils}/bin/xdg-open";

  libraryPathSetup =
    if p.isDarwin then
      ''export DYLD_LIBRARY_PATH="${libPath}''${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"''
    else
      ''
        export CC="''${CC:-${lib.getExe' pkgs.stdenv.cc "cc"}}"
        export CXX="''${CXX:-${lib.getExe' pkgs.stdenv.cc "c++"}}"
      ''
      + (
        if useRocm then
          ''
            export LD_LIBRARY_PATH="${python.pkgs.torch}/${python.sitePackages}/torch/lib:${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            [[ -d "/run/opengl-driver/lib" ]] && export LD_LIBRARY_PATH="$LD_LIBRARY_PATH:/run/opengl-driver/lib"
            # Bundled rocprofiler-register races with HIP init (ROCm/rocm-systems#10196).
            export ROCPROFILER_REGISTER_ENABLED="''${ROCPROFILER_REGISTER_ENABLED:-0}"
          ''
        else
          ''
            export LD_LIBRARY_PATH="${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            [[ -d "/run/opengl-driver/lib" ]] && export LD_LIBRARY_PATH="/run/opengl-driver/lib:$LD_LIBRARY_PATH"
          ''
      );

  comfyUiLauncher = pkgs.writeShellApplication {
    name = "comfy-ui";
    runtimeInputs =
      map (n: pkgs.${n}) (words "perl coreutils findutils gnused git")
      ++ lib.optional (!p.isDarwin) pkgs.xdg-utils
      ++ lib.optionals p.isLinux [
        pkgs.stdenv.cc
        pkgs.ninja
      ];
    text = ''
      ulimit -n 10240 2>/dev/null || true

      BASE_DIR="''${COMFY_USER_DIR:-${defaultDataDir}}"
      OPEN_BROWSER=false
      PORT=8188
      COMFY_ARGS=()
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --base-directory=*) BASE_DIR="''${1#*=}"; shift ;;
          --base-directory) BASE_DIR="$2"; shift 2 ;;
          --port=*) PORT="''${1#*=}"; COMFY_ARGS+=("$1"); shift ;;
          --port) PORT="$2"; COMFY_ARGS+=("$1" "$2"); shift 2 ;;
          --open) OPEN_BROWSER=true; shift ;;
          *) COMFY_ARGS+=("$1"); shift ;;
        esac
      done

      BASE_DIR="''${BASE_DIR/#\~/$HOME}"
      mkdir -p "$BASE_DIR"/{models,output,input,user,custom_nodes,temp,web/extensions,fonts}
      mkdir -p "$BASE_DIR/models"/{checkpoints,loras,vae,controlnet,embeddings,upscale_models,clip,clip_vision,diffusion_models,text_encoders,unet,configs,diffusers,vae_approx,gligen,hypernetworks,photomaker,style_models,classifiers,t2i_adapter,audio_encoders,background_removal,detection,frame_interpolation,geometry_estimation,latent_upscale_models,model_patches,optical_flow}
      export COMFYUI_BASE_DIR="$BASE_DIR"

      # Template inputs: copy as real files via reflinks (GHSA-779p-m5rp-r4h4 / #110).
      TEMPLATE_STATE="$BASE_DIR/input/.comfy-template-inputs"
      copy_tpl() { cp -L --reflink=auto --no-preserve=mode "$@"; }
      if [[ "''${COMFY_SKIP_TEMPLATE_INPUTS:-0}" == "1" ]]; then
        if [[ -f "$TEMPLATE_STATE" ]]; then
          while IFS='=' read -r old_name _; do [[ -n "$old_name" ]] && rm -f "$BASE_DIR/input/$old_name"; done < "$TEMPLATE_STATE"
          rm -f "$TEMPLATE_STATE"
        fi
        while IFS='=' read -r filename _; do
          [[ -z "$filename" ]] && continue
          target="$BASE_DIR/input/$filename"
          [[ -L "$target" && "$(readlink "$target" || true)" == /nix/store/* ]] && rm -f "$target"
        done < "${templateInputsManifest}"
        echo "COMFY_SKIP_TEMPLATE_INPUTS=1: not managing template input files"
      elif [[ -d "${templateInputs}/input" ]]; then
        declare -A prev_templates=() current_templates=()
        if [[ -f "$TEMPLATE_STATE" ]]; then
          while IFS='=' read -r old_name old_hash; do [[ -n "$old_name" ]] && prev_templates["$old_name"]="$old_hash"; done < "$TEMPLATE_STATE"
        fi
        new_state_lines=()
        while IFS='=' read -r filename file_hash; do
          [[ -z "$filename" ]] && continue
          input_file="${templateInputs}/input/$filename"
          [[ -e "$input_file" ]] || continue
          current_templates["$filename"]=1
          target="$BASE_DIR/input/$filename"
          if [[ -L "$target" && "$(readlink "$target" || true)" == /nix/store/* ]]; then
            rm -f "$target"
            copy_tpl "$input_file" "$target"
            new_state_lines+=("$filename=$file_hash")
          elif [[ ! -e "$target" && ! -L "$target" ]]; then
            copy_tpl "$input_file" "$target"
            new_state_lines+=("$filename=$file_hash")
          elif [[ -n "''${prev_templates[$filename]:-}" ]]; then
            [[ "''${prev_templates[$filename]}" != "$file_hash" ]] && copy_tpl -f "$input_file" "$target"
            new_state_lines+=("$filename=$file_hash")
          fi
        done < "${templateInputsManifest}"
        for old_name in "''${!prev_templates[@]}"; do
          [[ -z "''${current_templates[$old_name]:-}" ]] && rm -f "$BASE_DIR/input/$old_name"
        done
        if [[ ''${#new_state_lines[@]} -gt 0 ]]; then
          printf '%s\n' "''${new_state_lines[@]}" > "$TEMPLATE_STATE"
        else
          rm -f "$TEMPLATE_STATE"
        fi
      fi

      FONTS_DIR="$BASE_DIR/fonts"
      for font_file in "${bundledFonts}"/ttf/*.ttf "${bundledFonts}"/ttf/*.TTF; do
        [[ -e "$font_file" ]] || continue
        target="$FONTS_DIR/$(basename "$font_file")"
        [[ ! -e "$target" ]] && ln -sf "$font_file" "$target"
      done

      COMFYROLL_FONT_FILE="$BASE_DIR/custom_nodes/ComfyUI_Comfyroll_CustomNodes/nodes/nodes_graphics_text.py"
      if [[ -f "$COMFYROLL_FONT_FILE" ]] && grep -q '"/usr/share/fonts/truetype"' "$COMFYROLL_FONT_FILE" 2>/dev/null; then
        sed -i "s|\"/usr/share/fonts/truetype\"|\"$FONTS_DIR\"|g" "$COMFYROLL_FONT_FILE"
      fi
      PYSSSSS_FILE="$BASE_DIR/custom_nodes/comfyui-custom-scripts/pysssss.py"
      if [[ -f "$PYSSSSS_FILE" ]] && grep -q 'get_comfy_dir("web/extensions/pysssss")' "$PYSSSSS_FILE" 2>/dev/null; then
        sed -i 's|dir = get_comfy_dir("web/extensions/pysssss")|dir = os.path.join(os.environ.get("COMFYUI_BASE_DIR", get_comfy_dir()), "web/extensions/pysssss")|g' "$PYSSSSS_FILE"
      fi

      [[ -e "$BASE_DIR/custom_nodes/model_downloader" && ! -L "$BASE_DIR/custom_nodes/model_downloader" ]] && rm -rf "$BASE_DIR/custom_nodes/model_downloader"
      ln -sfn "${modelDownloaderDir}" "$BASE_DIR/custom_nodes/model_downloader"

      BUNDLED_NODES=(
        "ComfyUI-Impact-Pack=${customNodes.impact-pack}"
        "rgthree-comfy=${customNodes.rgthree-comfy}"
        "ComfyUI-KJNodes=${customNodes.kjnodes}"
        "ComfyUI-GGUF=${customNodes.gguf}"
        "ComfyUI-LTXVideo=${customNodes.ltxvideo}"
        "ComfyUI-Florence2=${customNodes.florence2}"
        "ComfyUI_bitsandbytes_NF4=${customNodes.bitsandbytes-nf4}"
        "x-flux-comfyui=${customNodes.x-flux}"
        "ComfyUI-MMAudio=${customNodes.mmaudio}"
        "PuLID_ComfyUI=${customNodes.pulid}"
        "ComfyUI-WanVideoWrapper=${customNodes.wanvideo}"
      )
      find "$BASE_DIR/web/extensions" -maxdepth 1 -type d ! -writable -exec rm -rf {} \; 2>/dev/null || true

      BUNDLED_STATE="$BASE_DIR/custom_nodes/.comfy-bundled"
      if [[ "''${COMFY_SKIP_BUNDLED_NODES:-0}" == "1" ]]; then
        known_links=("''${BUNDLED_NODES[@]}")
        if [[ -f "$BUNDLED_STATE" ]]; then
          while IFS= read -r recorded; do [[ -n "$recorded" ]] && known_links+=("$recorded"); done < "$BUNDLED_STATE"
        fi
        for entry in "''${known_links[@]}"; do
          node_path="$BASE_DIR/custom_nodes/''${entry%%=*}"
          [[ -L "$node_path" && "$(readlink "$node_path")" == "''${entry#*=}" ]] && rm -f "$node_path"
        done
        rm -f "$BUNDLED_STATE"
        echo "COMFY_SKIP_BUNDLED_NODES=1: not managing bundled custom nodes"
      else
        is_darwin=false; [[ "$(uname)" == "Darwin" ]] && is_darwin=true
        : > "$BUNDLED_STATE"
        for entry in "''${BUNDLED_NODES[@]}"; do
          node_dir="''${entry%%=*}"; node_src="''${entry#*=}"
          node_path="$BASE_DIR/custom_nodes/$node_dir"
          [[ -e "$node_path" && ! -L "$node_path" ]] && rm -rf "$node_path"
          if [[ "$is_darwin" == "true" && "$node_dir" == "ComfyUI_bitsandbytes_NF4" ]]; then
            rm -f "$node_path" 2>/dev/null || true; continue
          fi
          ln -sfn "$node_src" "$node_path"
          printf '%s=%s\n' "$node_dir" "$node_src" >> "$BUNDLED_STATE"
        done
      fi

      MANAGER_CONFIG="$BASE_DIR/user/__manager/config.ini"
      if [[ ! -e "$MANAGER_CONFIG" ]]; then
        mkdir -p "$(dirname "$MANAGER_CONFIG")"
        cp "${managerConfig}" "$MANAGER_CONFIG"
      fi

      ${libraryPathSetup}

      VENV_DIR="$BASE_DIR/.venv"
      SITE_PACKAGES="$VENV_DIR/lib/python${python.pythonVersion}/site-packages"
      mkdir -p "$SITE_PACKAGES" "$VENV_DIR/bin"
      for old_site in "$VENV_DIR"/lib/python3.*/site-packages; do
        if [[ -d "$old_site" && "$old_site" != "$SITE_PACKAGES" ]] \
          && [[ -n "$(find "$old_site" -mindepth 1 -print -quit 2>/dev/null)" ]]; then
          echo "Note: $old_site was populated by an older Python and is ignored by Python ${python.pythonVersion}."
          echo "      Reinstall affected custom node dependencies via ComfyUI-Manager, then remove that directory."
        fi
      done

      printf 'home = %s\ninclude-system-site-packages = true\nversion = %s\n' \
        "${pythonRuntime}/bin" "${python.version}" > "$VENV_DIR/pyvenv.cfg"
      for old_link in "$VENV_DIR"/bin/python3.*; do
        [[ -L "$old_link" && "$old_link" != "$VENV_DIR/bin/python${python.pythonVersion}" ]] && rm -f "$old_link"
      done
      for bin in python python3 "python${python.pythonVersion}"; do
        ln -sfn "${pythonRuntime}/bin/$bin" "$VENV_DIR/bin/$bin"
      done

      export VIRTUAL_ENV="$VENV_DIR"
      export PATH="$VENV_DIR/bin:$PATH"
      SITE_CUSTOMIZE_DIR="$BASE_DIR/.comfyui_sitecustomize"
      mkdir -p "$SITE_CUSTOMIZE_DIR"
      cat > "$SITE_CUSTOMIZE_DIR/sitecustomize.py" <<'PY'
      import os, site, sys
      venv = os.environ.get("VIRTUAL_ENV")
      if venv:
          sp = os.path.realpath(os.path.join(venv, "lib", f"python{sys.version_info.major}.{sys.version_info.minor}", "site-packages"))
          if os.path.isdir(sp):
              site.addsitedir(sp)
              rest = [p for p in sys.path if not (p and os.path.realpath(p) == sp)]
              sys.path[:] = [sp, *rest] if os.environ.get("COMFY_VENV_PRECEDENCE", "") == "prefer-venv" else [*rest, sp]
      PY
      export PYTHONPATH="$SITE_CUSTOMIZE_DIR''${PYTHONPATH:+:$PYTHONPATH}"

      MERGEKIT_EASY_DEFINE=$(find "$VENV_DIR" -path '*/site-packages/mergekit/merge_methods/easy_define.py' -print -quit 2>/dev/null || true)
      if [[ -n "$MERGEKIT_EASY_DEFINE" ]] && ! grep -q 'arbitrary_types_allowed=True' "$MERGEKIT_EASY_DEFINE" 2>/dev/null; then
        perl -pi -e 's/pydantic\.create_model\(tt_name, __base__=Task\[torch\.Tensor\], \*\*tt_fields\)/pydantic.create_model(tt_name, __base__=Task[torch.Tensor], __config__=pydantic.ConfigDict(arbitrary_types_allowed=True), **tt_fields)/g' \
          "$MERGEKIT_EASY_DEFINE" || true
      fi

      export PIP_CONSTRAINT="${pipConstraints}" UV_CONSTRAINT="${pipConstraints}"
      export COMFYUI_MODEL_PATH="$BASE_DIR/models"
      export TORCH_HOME="$BASE_DIR/.cache/torch" HF_HOME="$BASE_DIR/.cache/huggingface"
      export FACEXLIB_MODELPATH="$BASE_DIR/.cache/facexlib"
      export TORCHINDUCTOR_CACHE_DIR="''${TORCHINDUCTOR_CACHE_DIR:-$BASE_DIR/.cache/torchinductor}"
      mkdir -p "$TORCH_HOME" "$HF_HOME" "$FACEXLIB_MODELPATH/facexlib/weights"
      mkdir -p "$TORCHINDUCTOR_CACHE_DIR" || true

      ${lib.optionalString useCuda ''
        export CUDA_HOME="''${CUDA_HOME:-${cudaHome}}"
        export TRITON_PTXAS_PATH="''${TRITON_PTXAS_PATH:-${cudaPackages.cuda_nvcc}/bin/ptxas}"
        export TRITON_PTXAS_BLACKWELL_PATH="''${TRITON_PTXAS_BLACKWELL_PATH:-${cudaPackages.cuda_nvcc}/bin/ptxas}"
        export TRITON_LIBDEVICE_PATH="''${TRITON_LIBDEVICE_PATH:-${cudaPackages.cuda_nvcc}/nvvm/libdevice/libdevice.10.bc}"
        export TRITON_CUDACRT_PATH="''${TRITON_CUDACRT_PATH:-${cudaPackages.cuda_cudart}/include}"
        export TRITON_CUDART_PATH="''${TRITON_CUDART_PATH:-${cudaPackages.cuda_cudart}/include}"
        if [[ -z "''${TRITON_LIBCUDA_PATH:-}" ]]; then
          if [[ -e "/run/opengl-driver/lib/libcuda.so.1" ]]; then
            export TRITON_LIBCUDA_PATH="/run/opengl-driver/lib"
          else
            while IFS= read -r -d ':' candidate; do
              [[ -n "$candidate" && -e "$candidate/libcuda.so.1" ]] && { export TRITON_LIBCUDA_PATH="$candidate"; break; }
            done <<< "''${LD_LIBRARY_PATH:-}:"
          fi
        fi
        case " ''${COMFY_ARGS[*]} " in
          *" --disable-cuda-malloc "*|*" --cuda-malloc "*) ;;
          *)
            detect_nvidia_gpus() {
              command -v nvidia-smi >/dev/null 2>&1 && { nvidia-smi -L 2>/dev/null && return 0; }
              for s in /run/current-system/sw/bin/nvidia-smi /run/opengl-driver/bin/nvidia-smi; do
                [[ -x "$s" ]] && "$s" -L 2>/dev/null && return 0
              done
              for g in /proc/driver/nvidia/gpus/*/information; do
                [[ -r "$g" ]] && grep -E '^Model:' "$g" 2>/dev/null || true
              done
            }
            if detect_nvidia_gpus | grep -Eiq 'GeForce RTX 50[0-9]{2}|RTX PRO .*Blackwell|Blackwell|NVIDIA B[0-9]{3}'; then
              echo "Detected NVIDIA Blackwell GPU; adding --disable-cuda-malloc for stability."
              COMFY_ARGS+=("--disable-cuda-malloc")
            fi
            ;;
        esac
      ''}

      ${lib.optionalString useXpu ''
        export SYCL_CACHE_PERSISTENT=1 SYCL_CACHE_DIR="$BASE_DIR/.cache/libsycl_cache"
        mkdir -p "$SYCL_CACHE_DIR"
        if [[ "''${COMFY_ENABLE_XPU_FP64_EMULATION:-0}" == "1" ]]; then
          export OverrideDefaultFP64Settings=1 IGC_EnableDPEmulation=1
        fi
      ''}

      if [[ "$OPEN_BROWSER" == "true" ]]; then
        (sleep 3 && ${browserCommand} "http://127.0.0.1:$PORT" 2>/dev/null) &
      fi

      exec "$VENV_DIR/bin/python" "${patchedComfyuiSrc}/main.py" \
        --base-directory "$BASE_DIR" \
        --front-end-root "${frontendRoot}" \
        --database-url "sqlite:///$BASE_DIR/user/comfyui.db" \
        "''${COMFY_ARGS[@]}"
    '';
  };

  comfyUiPackage = pkgs.stdenv.mkDerivation {
    pname = "comfy-ui";
    version = versions.comfyui.version;
    dontUnpack = true;
    dontBuild = true;
    dontConfigure = true;
    installPhase = ''
      mkdir -p $out/bin
      ln -s ${comfyUiLauncher}/bin/comfy-ui $out/bin/comfy-ui
      ln -s ${comfyUiLauncher}/bin/comfy-ui $out/bin/comfyui
    '';
    passthru = {
      inherit
        customNodes
        pythonRuntime
        modelDownloaderDir
        frontendRoot
        ;
      comfyuiSrc = patchedComfyuiSrc;
      version = versions.comfyui.version;
      withExtraPythonPackages =
        packages:
        (import ./packages.nix {
          inherit
            pkgs
            lib
            versions
            pythonOverrides
            comfyuiSrc
            comfyuiPatches
            gpuSupport
            ;
          extraPythonPackages = ps: extraPythonPackages ps ++ packages ps;
        }).default;
      withComfyuiSrc =
        arg:
        let
          isSpec = builtins.isAttrs arg && !(arg ? outPath) && !(arg ? __toString);
          unknownAttrs = lib.attrNames (
            removeAttrs arg [
              "src"
              "patches"
            ]
          );
        in
        assert lib.assertMsg (!isSpec || unknownAttrs == [ ])
          "withComfyuiSrc: unexpected attribute(s): ${lib.concatStringsSep ", " unknownAttrs} (expected 'src' and/or 'patches')";
        assert lib.assertMsg (
          !isSpec || arg ? src || arg ? patches
        ) "withComfyuiSrc: attrset argument must specify at least 'src' or 'patches'";
        (import ./packages.nix {
          inherit
            pkgs
            lib
            versions
            pythonOverrides
            gpuSupport
            extraPythonPackages
            ;
          comfyuiSrc = if isSpec then arg.src or comfyuiSrc else arg;
          comfyuiPatches = if isSpec then arg.patches or comfyuiPatches else comfyuiPatches;
        }).default;
    };
    meta = {
      description = "ComfyUI - A powerful and modular diffusion model GUI";
      homepage = "https://github.com/Comfy-Org/ComfyUI";
      license = with lib.licenses; [
        gpl3
        agpl3Only
        mit
        asl20
      ];
      platforms = lib.platforms.linux ++ lib.platforms.darwin;
      mainProgram = "comfy-ui";
    };
  };

  dockerLib = import ./docker.nix { inherit pkgs lib versions; };
  mkDocker =
    tag: extra:
    dockerLib.mkDockerImage (
      {
        name = "comfy-ui";
        inherit tag comfyUiPackage;
        extraLabels = {
          "org.opencontainers.image.version" = versions.comfyui.version;
        }
        // (extra.labels or { });
      }
      // removeAttrs extra [ "labels" ]
    );
  dockerVariants = {
    dockerImage = {
      tag = "latest";
    };
    dockerImageCuda = {
      tag = "cuda";
      inherit gpuSupport;
      labels."com.nvidia.volumes.needed" = "nvidia_driver";
    };
    dockerImageRocm = {
      tag = "rocm";
      inherit gpuSupport;
    };
    dockerImageXpu = {
      tag = "xpu";
      inherit gpuSupport;
    };
  };
in
{
  default = comfyUiPackage;
  vendoredPackages = vendored;
  inherit
    pythonRuntime
    modelDownloaderDir
    frontendRoot
    ;
  comfyuiSrc = patchedComfyuiSrc;
}
// lib.mapAttrs (_: cfg: mkDocker cfg.tag (removeAttrs cfg [ "tag" ])) dockerVariants
// lib.mapAttrs' (
  n: cfg:
  lib.nameValuePair "${n}Archive" (
    mkDocker cfg.tag (removeAttrs cfg [ "tag" ] // { stream = false; })
  )
) dockerVariants

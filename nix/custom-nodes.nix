{
  pkgs,
  lib,
  python,
  versions,
}:
let
  mkNode =
    key:
    {
      pname,
      description,
      license,
      deps ? "",
    }:
    let
      v = versions.customNodes.${key};
      depNames = lib.filter (s: s != "") (lib.splitString " " deps);
    in
    pkgs.stdenv.mkDerivation {
      inherit pname;
      version = v.version;
      src = pkgs.fetchFromGitHub {
        inherit (v)
          owner
          repo
          rev
          hash
          ;
      };
      dontBuild = true;
      dontConfigure = true;
      installPhase = ''
        runHook preInstall
        mkdir -p $out
        cp -r . $out/
        runHook postInstall
      '';
      passthru.pythonDeps = ps: map (n: ps.${n}) depNames;
      meta = {
        inherit description license;
        homepage = "https://github.com/${v.owner}/${v.repo}";
      };
    };
  l = lib.licenses;
in
lib.mapAttrs mkNode {
  impact-pack = {
    pname = "comfyui-impact-pack";
    description = "ComfyUI Impact Pack - Detection, segmentation, and more";
    license = l.gpl3;
    deps = "scikit-image piexif scipy numpy opencv4 matplotlib dill segment-anything sam2";
  };
  rgthree-comfy = {
    pname = "rgthree-comfy";
    description = "rgthree-comfy - Quality of life nodes for ComfyUI";
    license = l.mit;
  };
  kjnodes = {
    pname = "comfyui-kjnodes";
    description = "ComfyUI KJNodes - Various utility nodes";
    license = l.gpl3;
    deps = "color-matcher mss";
  };
  gguf = {
    pname = "comfyui-gguf";
    description = "ComfyUI-GGUF - GGUF quantization support for native ComfyUI models";
    license = l.asl20;
    deps = "gguf sentencepiece protobuf";
  };
  ltxvideo = {
    pname = "comfyui-ltxvideo";
    description = "ComfyUI-LTXVideo - LTX-Video support for ComfyUI";
    license = l.asl20;
    deps = "diffusers einops huggingface-hub kornia transformers timm";
  };
  florence2 = {
    pname = "comfyui-florence2";
    description = "ComfyUI-Florence2 - Microsoft Florence2 VLM inference";
    license = l.mit;
    deps = "transformers matplotlib timm pillow peft accelerate";
  };
  bitsandbytes-nf4 = {
    pname = "comfyui-bitsandbytes-nf4";
    description = "ComfyUI_bitsandbytes_NF4 - NF4 quantization for Flux models";
    license = l.agpl3Only;
    deps = "bitsandbytes";
  };
  x-flux = {
    pname = "x-flux-comfyui";
    description = "x-flux-comfyui - XLabs Flux LoRA and ControlNet support";
    license = l.asl20;
    deps = "gitpython einops transformers diffusers sentencepiece opencv4";
  };
  mmaudio = {
    pname = "comfyui-mmaudio";
    description = "ComfyUI-MMAudio - Synchronized audio generation from video";
    license = l.mit;
    deps = "librosa torchdiffeq einops timm omegaconf open-clip-torch accelerate ftfy torchaudio";
  };
  pulid = {
    pname = "pulid-comfyui";
    description = "PuLID_ComfyUI - PuLID face ID implementation for ComfyUI";
    license = l.asl20;
    deps = "onnxruntime ftfy timm insightface facexlib";
  };
  wanvideo = {
    pname = "comfyui-wanvideo";
    description = "ComfyUI-WanVideoWrapper - WanVideo wrapper for ComfyUI";
    license = l.asl20;
    deps = "ftfy accelerate peft diffusers sentencepiece protobuf gguf opencv4 scipy einops torchaudio";
  };
}

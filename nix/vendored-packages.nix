{
  pkgs,
  python,
  versions,
}:
let
  p = pkgs.stdenv.hostPlatform;
  useDarwinArm64 = p.isDarwin && p.isAarch64;
  v = versions.vendored;

  mkWheel =
    pname: spec: extra:
    python.pkgs.buildPythonPackage (
      {
        inherit pname;
        inherit (spec) version;
        format = "wheel";
        src = pkgs.fetchurl { inherit (spec) url hash; };
        doCheck = false;
      }
      // extra
    );

  selectPlatformWheel =
    wheels:
    if p.isLinux && p.isx86_64 && wheels ? linuxX86_64 then
      wheels.linuxX86_64
    else if p.isLinux && p.isAarch64 && wheels ? linuxAarch64 then
      wheels.linuxAarch64
    else
      wheels.any;

  # Native Linux wheels need autoPatchelf; libamdhip64.so.7 is loaded by ROCm torch at runtime.
  mkNativeWheel =
    pname: wheels: extra:
    let
      w = selectPlatformWheel wheels;
    in
    mkWheel pname
      {
        inherit (wheels) version;
        inherit (w) url hash;
      }
      (
        {
          nativeBuildInputs = pkgs.lib.optionals p.isLinux [ pkgs.autoPatchelfHook ];
          buildInputs = pkgs.lib.optionals p.isLinux [ pkgs.stdenv.cc.cc.lib ];
          autoPatchelfIgnoreMissingDeps = [ "libamdhip64.so.7" ];
        }
        // extra
      );

  templateParts = pkgs.lib.mapAttrsToList (pname: key: mkWheel pname v.${key} { }) {
    comfyui-workflow-templates-core = "workflowTemplatesCore";
    comfyui-workflow-templates-json = "workflowTemplatesJson";
    comfyui-workflow-templates-media-api = "workflowTemplatesMediaApi";
    comfyui-workflow-templates-media-video = "workflowTemplatesMediaVideo";
    comfyui-workflow-templates-media-image = "workflowTemplatesMediaImage";
    comfyui-workflow-templates-media-other = "workflowTemplatesMediaOther";
    comfyui-workflow-templates-media-assets-01 = "workflowTemplatesMediaAssets01";
    comfyui-workflow-templates-media-assets-02 = "workflowTemplatesMediaAssets02";
    comfyui-workflow-templates-media-assets-03 = "workflowTemplatesMediaAssets03";
    comfyui-workflow-templates-media-assets-04 = "workflowTemplatesMediaAssets04";
  };

  angleWheel =
    if p.isLinux && p.isx86_64 then
      v.comfyAngle.linuxX86_64
    else if p.isLinux && p.isAarch64 then
      v.comfyAngle.linuxAarch64
    else if useDarwinArm64 then
      v.comfyAngle.darwinArm64
    else
      null;
in
{
  comfyuiFrontendPackage = mkWheel "comfyui-frontend-package" v.frontendPackage { };
  comfyuiWorkflowTemplates = mkWheel "comfyui-workflow-templates" v.workflowTemplates {
    propagatedBuildInputs = templateParts;
  };
  comfyuiEmbeddedDocs = mkWheel "comfyui-embedded-docs" v.embeddedDocs { };
  comfyuiManager = mkWheel "comfyui-manager" v.manager {
    propagatedBuildInputs = with python.pkgs; [
      chardet
      gitpython
      huggingface-hub
      nh3
      packaging
      pygithub
      rich
      toml
      transformers
      typer
      typing-extensions
      uv
    ];
  };
  comfyKitchen = mkNativeWheel "comfy-kitchen" v.comfyKitchen {
    postInstall = pkgs.lib.optionalString useDarwinArm64 ''
      # PyTorch 2.5.1 schema inference accepts typing.List, not PEP 585 list.
      for module in conv3d group_norm_pad3d na sol_attn vsa2_attn; do
        substituteInPlace "$out/${python.sitePackages}/comfy_kitchen/backends/eager/$module.py" \
          --replace-fail 'import torch' 'from typing import List
      import torch' \
          --replace-fail 'list[' 'List['
      done
    '';
  };
  comfyAimdo = mkNativeWheel "comfy-aimdo" v.comfyAimdo { };
  comfyAngle =
    if angleWheel == null then
      null
    else
      mkWheel "comfy-angle"
        {
          inherit (v.comfyAngle) version;
          inherit (angleWheel) url hash;
        }
        {
          nativeBuildInputs = pkgs.lib.optionals p.isLinux [ pkgs.autoPatchelfHook ];
          buildInputs = pkgs.lib.optionals p.isLinux [
            pkgs.stdenv.cc.cc.lib
            pkgs.libx11
            pkgs.libxcb
            pkgs.libxext
          ];
        };
  sageattention = mkWheel "sageattention" v.sageattention { };
}

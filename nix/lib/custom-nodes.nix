{ lib, pkgs }:
{
  mkCustomNode =
    { name, src }:
    pkgs.runCommand "comfyui-node-${name}" { inherit src; } "cp -r $src $out";

  fetchFromGitHub =
    {
      owner,
      repo,
      rev,
      hash,
      subdir ? null,
    }:
    let
      src = pkgs.fetchFromGitHub {
        inherit
          owner
          repo
          rev
          hash
          ;
      };
    in
    if subdir != null then "${src}/${subdir}" else src;
}

let
  pypiBase = "https://files.pythonhosted.org/packages/";
  torchBase = "https://download.pytorch.org/whl/";
  pypi = version: p: hash: {
    inherit version hash;
    url = pypiBase + p;
  };
  pypiPlatform = p: hash: {
    inherit hash;
    url = pypiBase + p;
  };
  torchWhl = version: p: hashes: {
    inherit version hashes;
    url = torchBase + p;
  };
  gh = version: owner: repo: rev: hash: {
    inherit
      version
      owner
      repo
      rev
      hash
      ;
  };
  ghPin = version: rev: hash: {
    inherit version rev hash;
  };
in
{
  # ComfyUI source rev/hash are pinned by the `comfyui` flake input in flake.nix / flake.lock.
  comfyui = {
    version = "0.50.0";
    releaseDate = "2026-12-23T23:44:35Z";
  };

  vendored = {
    spandrel =
      pypi "0.4.2"
        "74/31/411ea965835534c43d4b98d451968354876e0e867ea1fd42669e4cca0732/spandrel-0.4.2-py3-none-any.whl"
        "sha256-bJPj7L6w5Uj9LfRaYFRys0wWFCh8VrUbszze965SNbU=";
    frontendPackage =
      pypi "1.62.3"
        "47/6f/afcfd212e34b6c5aa2399763e4bbc3558aa2f4dba35de86583c6c92fcfae/comfyui_frontend_package-1.62.3-py3-none-any.whl"
        "sha256-Dydbmzvr7jOcC0P49Pqh+X7H1UY3DpGgjlpLTMeCaks=";
    workflowTemplates =
      pypi "0.11.145"
        "5a/ad/1616488249a73826aa7bba512458a599bbcbbbc786e39a9d82a7e78befeb/comfyui_workflow_templates-0.11.145-py3-none-any.whl"
        "sha256-NmNmAjyMMHorlbrn16VZrIqny3XwwpU7HxCi1KMdJIw=";
    workflowTemplatesCore =
      pypi "0.3.433"
        "cb/78/40657e80eee2da7c8e6175e6a89406cae91750741ef942e0a3f1043f4b8e/comfyui_workflow_templates_core-0.3.433-py3-none-any.whl"
        "sha256-O9bYo6iLKuuP0shg3NUpH9ukU5+TbuToYYz0QasXepg=";
    workflowTemplatesJson =
      pypi "0.1.168"
        "3b/de/45dcabd50cfe57fc1ccff98583385f2c1d800c632f399b834a99758ef875/comfyui_workflow_templates_json-0.1.168-py3-none-any.whl"
        "sha256-EaBjCDaTG4SQOubMZwv8sIte6GV2XklydGGYqrnrTQY=";
    workflowTemplatesMediaApi =
      pypi "0.3.84"
        "35/47/e4c723615b396f75893049af38a4b53bcb0e8944418819bb0e0d72f342e8/comfyui_workflow_templates_media_api-0.3.84-py3-none-any.whl"
        "sha256-wtalmZrDnk839HriMcklV97+Wt2yzGq1wRQQtNWikQo=";
    workflowTemplatesMediaVideo =
      pypi "0.3.101"
        "e5/9e/49e1fbe9f05df7e4410a8d485af2a2d6fe80b247d44b3bfa7166c54012ef/comfyui_workflow_templates_media_video-0.3.101-py3-none-any.whl"
        "sha256-YnD9YcjDkxtvADGrrH1MkM7WJN5seRi/+FuJ5sPXSTw=";
    workflowTemplatesMediaImage =
      pypi "0.3.160"
        "bd/2e/aa57dc75cc2a73921d8472a398678e1ac40c011756ad0ab2dfe41eb0ba15/comfyui_workflow_templates_media_image-0.3.160-py3-none-any.whl"
        "sha256-1KXFVBxwiPatscfaQfXXwcFKA37aamHNi0t2wlH6qpM=";
    workflowTemplatesMediaOther =
      pypi "0.3.229"
        "a7/46/feed5492a2def46fee71a52fcbb3b7443a048e402c40bedfaaebcc6fa234/comfyui_workflow_templates_media_other-0.3.229-py3-none-any.whl"
        "sha256-zj2Y+p2EuRTDNf5cm8kDz+++GTKxvDy2uu9/NxtL1DU=";
    workflowTemplatesMediaAssets01 =
      pypi "0.1.48"
        "7c/4c/39858b7dd6036fae44e15baf6eb5e55671291d25b9e0931bc0956ce12055/comfyui_workflow_templates_media_assets_01-0.1.48-py3-none-any.whl"
        "sha256-dzPtEoZ+lea4s5viC8xzV5wo6X5aRAhv+5d8wsHHjEM=";
    workflowTemplatesMediaAssets02 =
      pypi "0.1.36"
        "7c/da/c18abf0dfe84a295395b394fbf5d022a0a6ecb6509405162b38688353337/comfyui_workflow_templates_media_assets_02-0.1.36-py3-none-any.whl"
        "sha256-LdrN124q3sNcClw7SqAJ6Ce9aJKy8+imHSjiqYdPCMg=";
    workflowTemplatesMediaAssets03 =
      pypi "0.1.20"
        "28/b4/6fe75a187fe3ecc2055f9037a3a1ac780655d4402b421eb9a8a0156506bf/comfyui_workflow_templates_media_assets_03-0.1.20-py3-none-any.whl"
        "sha256-LY9SBskkNDy7ECaVeN3u0UiTo6NovMgGv+6pr+SO/ek=";
    workflowTemplatesMediaAssets04 =
      pypi "0.1.2"
        "5a/a9/45eeb37d141ac5309099d0b67f3d65172e87071e4a177e79694c3d35dbaa/comfyui_workflow_templates_media_assets_04-0.1.2-py3-none-any.whl"
        "sha256-/KVnVJ1CwgZnYbuzNuzyMDU3/hei5MQus52WC5VWF/U=";
    embeddedDocs =
      pypi "0.5.21"
        "d3/cf/75e9694b2193c520a04bad832f98e21768bafc95a0a008cb17e7046cd077/comfyui_embedded_docs-0.5.21-py3-none-any.whl"
        "sha256-T7RLRkMD6qODDIplVqw8pMzEMUPHE5lEK+hSnIkks3Q=";
    manager =
      pypi "4.7"
        "3c/3d/94bf70846d3087df7346450c50a703017c69f036320ecf5e945bcda101a9/comfyui_manager-4.7-py3-none-any.whl"
        "sha256-YDpGJnRjvTVrZbRmZNGdy7FX7P/CM36CFO2ivLfpKaU=";
    sageattention =
      pypi "1.0.6"
        "53/06/f7b47adb766bcb38b3f88763374a3e8dffea05ee9b556bc24dbcbd60fd29/sageattention-1.0.6-py3-none-any.whl"
        "sha256-+vxmVpvtYqFoOeggwmEhQbWiCsz1W4dtlBurnArF2Ig=";
    color-matcher =
      pypi "0.6.0"
        "a0/3a/f3c2c5012f59235ff5885db7cc75dc209eca90e42ae3728db56f8a9e28a4/color_matcher-0.6.0-py3-none-any.whl"
        "sha256-/WQvlBTDO38+vJb+CIjBxiAINhQmZFic4sy1LrzadzQ=";
    facexlib =
      pypi "0.3.0"
        "36/7b/2147339dafe1c4800514c9c21ee4444f8b419ce51dfc7695220a8e0069a6/facexlib-0.3.0-py3-none-any.whl"
        "sha256-JF1YhhU3uCDGFuiz72GMz60qJHJKLXS+KwVCZDwBqHg=";
    segment-anything =
      ghPin "1.0" "dca509fe793f601edb92606367a655c15ac00fdf"
        "sha256-28XHhv/hffVIpbxJKU8wfPvDB63l93Z6r9j1vBOz/P0=";
    sam2 =
      ghPin "1.0" "2b90b9f5ceec907a1c18123530e92e794ad901a4"
        "sha256-pUPaUD/5wOhdJcNYPH9LV5oA1noDeWKconfpIFOyYBQ=";

    # Platform wheels with native libs (issue #66); `any` is macOS fallback.
    comfyKitchen = {
      version = "0.2.45";
      any = pypiPlatform "a1/75/85c7892fc46df861413b2abee709a58b3df9be2a7acf56ce588c0d619c4c/comfy_kitchen-0.2.45-py3-none-any.whl" "sha256-taQh96vZmzqt+8TC9axHOSsrZW/haZ6Q+uhiIz2he/E=";
      linuxX86_64 = pypiPlatform "b2/da/8a9948ca4fe3f9307e8cd3bd71f8aec6a85ac301d49f3aae3af5e7dbfc4b/comfy_kitchen-0.2.45-cp312-abi3-manylinux_2_27_x86_64.manylinux_2_28_x86_64.whl" "sha256-QIDxfXrDY5gRlOINyTwO9BqI6UFJzO8ywAKxyGA+Ty4=";
      linuxAarch64 = pypiPlatform "0c/ec/1c624b4c90db4920cefec15fe9c06ba55093012d23b6455013f3f74f29ec/comfy_kitchen-0.2.45-cp312-abi3-manylinux_2_26_aarch64.manylinux_2_28_aarch64.whl" "sha256-cGcL/OQgST5EfknFbDk7oxeD4WpiPNuFh7Xlq9TILAM=";
    };
    comfyAngle = {
      version = "0.1.1";
      linuxX86_64 = pypiPlatform "af/f4/5ddd0416e9619233b20e2a34c47d2359d4ac6b17a17f8bf59e0bfe5b93c3/comfy_angle-0.1.1-py3-none-manylinux_2_28_x86_64.whl" "sha256-PS/KuThuu7VlPWZpb6i8rTKcHRhS6kth8obqmUhahAo=";
      linuxAarch64 = pypiPlatform "48/be/a4df53ed0cd450b3f892b4f746a048b3b2bd9b1eb97816538ea69c06abd1/comfy_angle-0.1.1-py3-none-manylinux_2_28_aarch64.whl" "sha256-ZrfIkJ+YMnk1cDfvD2mU+n4wOkHYp3oKB1pjek6z/m4=";
      darwinArm64 = pypiPlatform "9f/0d/44c35dbe55cacd4b7683d83ab00aacc2c136268e2545a425a8af4c2c8b0e/comfy_angle-0.1.1-py3-none-macosx_11_0_arm64.whl" "sha256-wK8X4XBwz3r129ZsUaG2zKKCDIYR5IfnvTmABqFEcSQ=";
    };
    comfyAimdo = {
      version = "0.6.2";
      any = pypiPlatform "0e/c5/9d4df9782d8a200e921add4ace6085b55ee53d4a8416f7d6a335beff5259/comfy_aimdo-0.6.2-py3-none-any.whl" "sha256-e1EwMTkrDZTT94Atf7EVS4RE24S76JWAH9QKAlzKx9U=";
      linuxX86_64 = pypiPlatform "f8/8f/8cd7192a2ae66d20e88288a35ac097565e8a206140c88af8dbf9bcd0a651/comfy_aimdo-0.6.2-cp39-abi3-manylinux2014_x86_64.manylinux_2_17_x86_64.whl" "sha256-V6VrM0wmn5yq2hYxfUZGVLlh+PCz1eMhbDAEH4JNiCk=";
      linuxAarch64 = pypiPlatform "43/07/e40ee87e14884aacaa8a7d6dac04e95335be3ce39e55efa0ec72e7587856/comfy_aimdo-0.6.2-cp39-abi3-manylinux2014_aarch64.manylinux_2_17_aarch64.whl" "sha256-uKxQD9b6v7lSWHiI9CdPOp5ZAohXtNDTaAkIvRo7l9Y=";
    };
  };

  # Pre-built PyTorch wheels keyed by interpreter tag ({py} -> cp312/cp313).
  pytorchWheels = {
    darwinArm64 = {
      torch = torchWhl "2.5.1" "cpu/torch-2.5.1-{py}-none-macosx_11_0_arm64.whl" {
        cp312 = "sha256-jHEt9hEBlk6xGRCoRlFAEfC29ZIMVdv1Z7/4o0Fj1bE=";
      };
      torchvision = torchWhl "0.20.1" "cpu/torchvision-0.20.1-{py}-{py}-macosx_11_0_arm64.whl" {
        cp312 = "sha256-GjElb/lF1k8Aa7MGgTp8laUx/ha/slNcg33UwQRTPXo=";
      };
      torchaudio = torchWhl "2.5.1" "cpu/torchaudio-2.5.1-{py}-{py}-macosx_11_0_arm64.whl" {
        cp312 = "sha256-8cv9/Ru9++conUenTzb/bF2HwyBWBiAv71p/tpP2HPA=";
      };
    };
    cu130 = {
      torch = torchWhl "2.10.0" "cu130/torch-2.10.0%2Bcu130-{py}-{py}-manylinux_2_28_x86_64.whl" {
        cp312 = "sha256-hY8MvMeNcm/qlJnrNGT6qYOS+gk4RaMmIgm9Imt4RNY=";
        cp313 = "sha256-fg2ZIunpH3gLJ2GgxeusPBXJdAurBC4bWRSa+m1kdOs=";
      };
      torchvision =
        torchWhl "0.25.0" "cu130/torchvision-0.25.0%2Bcu130-{py}-{py}-manylinux_2_28_x86_64.whl"
          {
            cp312 = "sha256-wvXjjwzVeieW5FA8DxM2XeugHbwWfvgg8L7sfKlvXy4=";
            cp313 = "sha256-6FM31Zvb9wBs0MdgEto2Y97VYG2txo9yKA2fKrHpGRo=";
          };
      torchaudio =
        torchWhl "2.10.0" "cu130/torchaudio-2.10.0%2Bcu130-{py}-{py}-manylinux_2_28_x86_64.whl"
          {
            cp312 = "sha256-7Vc+cxm6mm4Te0iV7d9Mn81CS7ThCmKSZ9ZLVazFf7s=";
            cp313 = "sha256-ixwxw885dQ1HZ1K9ZQimz7G/rx1vDYhe195Kln7VLus=";
          };
    };
    rocm71 = {
      torch = torchWhl "2.10.0" "rocm7.1/torch-2.10.0%2Brocm7.1-{py}-{py}-manylinux_2_28_x86_64.whl" {
        cp312 = "sha256-AI7g13u4tfn07h8AISAZxGGRcePEGV3lbyUzMbO8Mg0=";
        cp313 = "sha256-PxiwbyM9SHG6qv24umYq5p/5HsEaob92ynbd4xtD6c0=";
      };
      torchvision =
        torchWhl "0.25.0" "rocm7.1/torchvision-0.25.0%2Brocm7.1-{py}-{py}-manylinux_2_28_x86_64.whl"
          {
            cp312 = "sha256-iuo929t0gB0zdFd6ELPwTUmJfCet0jXLJTE99uZbGSk=";
            cp313 = "sha256-VMBvKeIO+jZSLu3MWg+28DYn/w/yPMe+9G9xowQtsHQ=";
          };
      torchaudio =
        torchWhl "2.10.0" "rocm7.1/torchaudio-2.10.0%2Brocm7.1-{py}-{py}-manylinux_2_28_x86_64.whl"
          {
            cp312 = "sha256-pUuMH2HeAbGrlGWJqgFYId0RCTVEcCJJ0gq6VpE8aLs=";
            cp313 = "sha256-OmI7RHzbLDuQ/deOz6+lE3gvD3HKlWEgAFG6fVBwS3Y=";
          };
    };
    # ROCm 7.2: first stable HSA runtime fixing gfx1151 (Strix Halo) QueueCreate SEGV.
    rocm72 = {
      torch = torchWhl "2.14.1" "rocm7.2/torch-2.14.1%2Brocm7.2-{py}-{py}-manylinux_2_28_x86_64.whl" {
        cp312 = "sha256-/DXkj9gzKfXWCrkllR0Tjttab86EMjYAcDY3+8aTVBw=";
        cp313 = "sha256-u5dlN83aOOxV7RhFLK5636Y2op0WCbuOl/6OW2pSh3g=";
      };
      torchvision =
        torchWhl "0.29.1" "rocm7.2/torchvision-0.29.1%2Brocm7.2-{py}-{py}-manylinux_2_28_x86_64.whl"
          {
            cp312 = "sha256-wIfdLaVB6kQGTZVdmTy+jotS20NnR8xpDXxqBf8MuUs=";
            cp313 = "sha256-5ghqFc5kY2GY2UmnnxSnN/VAvFk3NgLC9Hmvs81aQGQ=";
          };
      torchaudio =
        torchWhl "2.11.0" "rocm7.2/torchaudio-2.11.0%2Brocm7.2-{py}-{py}-manylinux_2_28_x86_64.whl"
          {
            cp312 = "sha256-4DFtk4NGz6T/BLkUBakezFC9GHgQI+yldjt58Pe5vIw=";
            cp313 = "sha256-kijhxTTQTYD6e0YgX0SNqUf9BvVXO6hgLwQbUE7bNZY=";
          };
    };
    # Intel XPU (oneAPI/SYCL; runtime wheels pinned in xpuRuntime below).
    xpu = {
      torch = torchWhl "2.10.0" "xpu/torch-2.10.0%2Bxpu-{py}-{py}-linux_x86_64.whl" {
        cp312 = "sha256-tHNXHUeJEvkogcwT8V+hj4Rj+w+4oGjJbtR6fUWk2go=";
        cp313 = "sha256-O8ZKdG/yWpPeFAkCxgyegZ10E/XOoeiNgJmcJ6WQHpw=";
      };
      torchvision = torchWhl "0.25.0" "xpu/torchvision-0.25.0%2Bxpu-{py}-{py}-manylinux_2_28_x86_64.whl" {
        cp312 = "sha256-atJUNJa8KeWdPdYUqU0JqphwMYrttmBFNE//3f7dLPg=";
        cp313 = "sha256-gCafN4ZfzYtX8g5Hhu+uIgC/orJyeSbDx6zILw59NUg=";
      };
      torchaudio = torchWhl "2.10.0" "xpu/torchaudio-2.10.0%2Bxpu-{py}-{py}-manylinux_2_28_x86_64.whl" {
        cp312 = "sha256-oD/un3Hi9OZC/P8vaokN6kYwm7cGrahDr40K5CBa4p8=";
        cp313 = "sha256-KWSjQHSaW5UeRT1ew+z0l7DDPfKdktCbmPHF/Bf4u2k=";
      };
    };
  };

  xpuRuntime = {
    intel-cmplr-lib-rt =
      pypi "2025.3.1"
        "3d/66/26dfd6a19f7faf595da12c21bdb4102c6f30755511c7f167f745b203fbb7/intel_cmplr_lib_rt-2025.3.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-V/ZXqklEJyPlkQL7nj9etweZ2TceynqyrUb0T6zyEM8=";
    intel-cmplr-lib-ur =
      pypi "2025.3.1"
        "70/9a/a338de7fc24087c40d38401372618c8465103795baefe941eea3acf55678/intel_cmplr_lib_ur-2025.3.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-FzDM4MZVkdFX1foazchEep7UGbUn6lLmbbCBWg+15EQ=";
    intel-cmplr-lic-rt =
      pypi "2025.3.1"
        "a7/3b/30ce9123fd5368ac4f9abceca8cd7ee2f495c3e2b6f1b244285737210a8d/intel_cmplr_lic_rt-2025.3.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-rWUcJpBpK/jJQO5lomuwY9BpWafirSdyL27bvx9TykY=";
    intel-sycl-rt =
      pypi "2025.3.1"
        "76/74/27684e2d0d32923da293f22b418c0c13919839444b67e86a8986f44938e7/intel_sycl_rt-2025.3.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-KW2UWY4VC/bqTFqPFQX5jopIO/OLaTW43a1vcrHSW58=";
    oneccl-devel =
      pypi "2021.17.1"
        "6f/69/761af812bbccc4decd4f5b7492aa533654773ae9dfc3487edec44a4d8126/oneccl_devel-2021.17.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-w/dDjxK5dj3SvLPOT0iyRieIU0lHVFpoEX9QO5qwHSo=";
    oneccl =
      pypi "2021.17.1"
        "3d/69/8050e96e5b099b349d9109f727ce39b4f57414a24d3eb71a12fdc48bad87/oneccl-2021.17.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-x3sWoWhtJS7OffMx2o5P7rN3bEC90DqPjplCrTeNj/g=";
    impi-rt =
      pypi "2021.17.0"
        "26/f9/4d676df06d5069144d1533a52860401ae9204cfe84ab69dc59a595233464/impi_rt-2021.17.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-e2XFpenfii/gzJjuWkTqThj5Dn0RhHq2ufmw31nB0Do=";
    onemkl-license =
      pypi "2025.3.0"
        "88/11/b43e8cde058c368ce7f8f9b1ca9f812f7397e4309148da7d24cb6b81b513/onemkl_license-2025.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-qBCyW7JKkNtEktgccc3hMYPYlRziaWDW3FbU9OPclf8=";
    onemkl-sycl-blas =
      pypi "2025.3.0"
        "1e/07/df0cd5b0ec5f0a0bcbc8e73e4b2cfca78449b3b521868b1e366bfe6f97a3/onemkl_sycl_blas-2025.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-57tfKK/ARfy72JiRT0d9fnU17J+0W7lG7Z+Be9HvH1s=";
    onemkl-sycl-dft =
      pypi "2025.3.0"
        "7c/b8/1ec88922a9a479f567183cf82d49041451bcb7afbb3195202d9a57e5a0ff/onemkl_sycl_dft-2025.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-OuI/OCDwZRyLQ8/2Rt3STawpOCr2yyS/RtXIpHLIuJk=";
    onemkl-sycl-lapack =
      pypi "2025.3.0"
        "78/c4/c2cf3e1990707f7f1918f1073e3a26c56e92f06c1525af39501b271ede23/onemkl_sycl_lapack-2025.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-0qTXuia5CrM6L2TtbJXFlshyHuJRmD6vmkyYVtHjTHs=";
    onemkl-sycl-rng =
      pypi "2025.3.0"
        "94/6a/3fc34f47c69bdfbfce1f6d02f18e0fd41459bb4e1204e2a5cae179c0986e/onemkl_sycl_rng-2025.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-5EBkG3waAhxJdblbmYKLgBVQSNiQ6/0k80Bg/qpbM3U=";
    onemkl-sycl-sparse =
      pypi "2025.3.0"
        "a9/5f/4f0b81e5f83f5e42c549bd29a9398b507890ec24080d27cd7afada61521e/onemkl_sycl_sparse-2025.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-kwzS0UquWhv+wH+hC4F8REeDRTqhplVA3kbgy/nQDeY=";
    dpcpp-cpp-rt =
      pypi "2025.3.1"
        "9a/1f/ff1b20fe45c1a2077f1a11e2447826881987a76983facab763a72ee29fc8/dpcpp_cpp_rt-2025.3.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-ZWTxncV0XAC0nqdJUt8TwmxOI6ogtykpKKMNdeOE+YY=";
    intel-opencl-rt =
      pypi "2025.3.1"
        "8b/de/6a4fa1e6e1ff1441a4197f08c92798367074f98e4f43ce0d94f36913ae90/intel_opencl_rt-2025.3.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-9Ux5f9g5ueXkQciU6rDhrcg5SgazxN84BFItYAWmYdk=";
    mkl =
      pypi "2025.3.0"
        "6d/b4/ef531295ed33b929c6c5214421eeebe370f1be22536b6956b4aaf18fdbc5/mkl-2025.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-e4H10uA0Y3sYfKWGZoeMToiJmIp4454LbukuhGVo9mA=";
    intel-openmp =
      pypi "2025.3.1"
        "da/ad/72e2fb7e30f5fd2b7650b721c5979cf2a614538fd99afb45672b31157fb9/intel_openmp-2025.3.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-LDVB6idfDoQXJDYSoWtvH00Vwen8yWZn2wgk0HNfFBM=";
    tbb =
      pypi "2022.3.0"
        "e3/9e/b7f1f7af53580e4e8cf39cf51b14c8e295d767b3ae9d78b5007d6058cfc8/tbb-2022.3.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-p+Eiy5im+II5QDQaoyPc3/+nfjZxKiKhrjp2Qw+p9BI=";
    tcmlib =
      pypi "1.4.1"
        "a1/a4/38e8b5a27b66ab286168ba6c449771ed71d71ec76524e7f12401474a5151/tcmlib-1.4.1-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-DVvZjbSNMb7H/tulwjWZv5rkPHAW1MOUbSUkLTIM7ok=";
    umf =
      pypi "1.0.2"
        "27/8e/4a90b6aa955268988e7491f502b7ac2bd65cb954b4979bfcc892cf019b50/umf-1.0.2-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-700USiAHpzoaIu5XXuT1oYlKIGUyxvbXe0z1SGQ1Avs=";
    intel-pti =
      pypi "0.15.0"
        "f4/f0/56874c288e637e1b8619813d5a928778a712e96456f19a2ca1f52b4c9eb0/intel_pti-0.15.0-py2.py3-none-manylinux_2_28_x86_64.whl"
        "sha256-Yp+9+0wXAZh9zJ+OLAP8GLPsmrXIRi7p3nHJbGK4Lsw=";
    triton-xpu =
      torchWhl "3.6.0" "triton_xpu-3.6.0-{py}-{py}-manylinux_2_27_x86_64.manylinux_2_28_x86_64.whl"
        {
          cp312 = "sha256-e6neluXTZAC5lrn7nrOEQxlkU678Efr+GnuyJrxfuLs=";
          cp313 = "sha256-b2i0GTEJkACA6I8I7jXV/ifboM91BOu+7HS/6sBmrJU=";
        };
  };

  customNodes = {
    impact-pack =
      gh "8.28" "ltdrdata" "ComfyUI-Impact-Pack" "8.28"
        "sha256-V/gMPqo9Xx21+KpG5LPzP5bML9nGlHHMyVGoV+YgFWE=";
    rgthree-comfy =
      gh "git-2026-09-01-2c5342a8cb0e" "rgthree" "rgthree-comfy"
        "2c5342a8cb0eaecaabf61435a5f37dd594c510ba"
        "sha256-Z3yKY+6VW5wfsOkI+LrNFd3oZMXKVITtinsNXVXFNec=";
    kjnodes =
      gh "git-2026-09-07-c9869eade992" "kijai" "ComfyUI-KJNodes"
        "c9869eade9920a1b949de07c4a197156006bcceb"
        "sha256-8jhXmMmIdf99bkxZjPXcorPUIpEPEIjFthSTwJUVj+Y=";
    gguf =
      gh "git-2026-02-04-6ea2651e7df6" "city96" "ComfyUI-GGUF" "6ea2651e7df66d7585f6ffee804b20e92fb38b8a"
        "sha256-/ZwecgxTTMo9J1whdEJci8lEkOy/yP+UmjbpOAA3BvU=";
    ltxvideo =
      gh "git-2026-08-20-15d09abb5a18" "Lightricks" "ComfyUI-LTXVideo"
        "15d09abb5a187a8dcaea2fc31fe51ee96e6c9d0d"
        "sha256-gIe9PgtRS+B7L3DR0stH1VTUhRxOSMf5W7THB/kGHsw=";
    florence2 =
      gh "git-2026-05-06-9ece3de91421" "kijai" "ComfyUI-Florence2"
        "9ece3de914214c5f581d725167bc9d0eeb0d1120"
        "sha256-TlAntRh6US5IkLzY32K5qTpr8KMQQmEQzUeExAHgDJA=";
    bitsandbytes-nf4 =
      gh "2024-08-15" "comfyanonymous" "ComfyUI_bitsandbytes_NF4"
        "6c65152bc48b28fc44cec3aa44035a8eba400eb9"
        "sha256-akwKtwW3uDOe/anox5B/WT7Fx2n+7hP0elaYO2cyJFk=";
    x-flux =
      gh "2024-10-30" "XLabs-AI" "x-flux-comfyui" "00328556efc9472410d903639dc9e68a8471f7ac"
        "sha256-9487Ijtwz0VZGOHknMTbrJgZHsNjDHJnLK9NtohpO0A=";
    mmaudio =
      gh "git-2026-02-04-8eaeb72edc3a" "kijai" "ComfyUI-MMAudio"
        "8eaeb72edc3aaf2059b57f2d96a1f6f689f19ae2"
        "sha256-kN2Q4j3z0Z8uSZCh4sK/1f2cVa9Ymw7fOtTYl5MDEv8=";
    pulid =
      gh "2025-04-14" "cubiq" "PuLID_ComfyUI" "93e0c4c226b87b23c0009d671978bad0e77289ff"
        "sha256-gzAqb8rNIKBOR41tPWMM1kUoKOQTOHtPIdS0Uv1Keac=";
    wanvideo =
      gh "git-2026-05-24-088128b22424" "kijai" "ComfyUI-WanVideoWrapper"
        "088128b224242e110d3906c6750e9a3a348a659b"
        "sha256-/S6sr/6VXx3UxticdE+oxzRtbs+LiG54egMdqIYuB1M=";
  };
}

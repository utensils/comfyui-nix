# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- `comfyui-smoke-test` check in `nix/checks.nix` and CI verifying offline
  `pip install --dry-run --no-index` against `requirements.txt` and
  `manager_requirements.txt`, plus `comfy-ui --cpu --quick-test-for-ci`.
- Declarative `services.comfyui.models` option in the NixOS module (fetching
  pinned models via `fetchurl`, symlinking into `models/<installPath>/<name>`,
  validating filenames/duplicates, and tracking managed links in
  `models/.comfy-declarative-models` so manually placed models are untouched).
- Multi-address `services.comfyui.listenAddress` support (accepting either a
  single string or a list such as `[ "127.0.0.1" "::1" ]`, backwards-compatible
  with existing string configs).
- Tighter systemd sandboxing in `nix/modules/comfyui.nix` (`CapabilityBoundingSet`,
  `ProtectClock`, `ProtectHostname`, `ProtectKernelLogs`,
  `RestrictAddressFamilies` including `AF_NETLINK`, `SystemCallArchitectures`,
  `StateDirectoryMode = "0750"`, `RemoveIPC` for the dedicated `comfyui:comfyui`
  user/group, and `ProtectHome = "tmpfs"` + `BindPaths` for `/home/`, `/root`,
  or `/run/user` dataDirs under the dedicated `comfyui` user).
- Incremental, parallel prefetching in `scripts/update-template-inputs.sh`
  (reusing hashes for unchanged git blob OIDs via blobless partial fetch and
  prefetching only new/changed files in parallel; pass `--full` for a full
  refresh).
- ComfyUI source is now a `comfyui` non-flake input in `flake.nix` (`flake = false`),
  allowing users to point at any ComfyUI fork, branch, or commit via
  `inputs.comfyui-nix.inputs.comfyui.follows` or `--override-input comfyui ...`
  without forking `comfyui-nix`. Packages also expose `passthru.withComfyuiSrc`
  (supporting both a source directly and `{ src, patches ? ... }`) for
  per-package source and patch overrides while preserving the cached Python/GPU
  runtime.
  ([#135](https://github.com/utensils/comfyui-nix/issues/135))
- `services.comfyui.bundledTemplateInputs` (and `COMFY_SKIP_TEMPLATE_INPUTS=1`)
  to opt out of placing bundled workflow template input files in `input/` (for
  example on non-CoW filesystems). Disabling it removes files previously placed
  by the launcher and any legacy `/nix/store` template symlinks while leaving
  user files untouched.
  ([#110](https://github.com/utensils/comfyui-nix/issues/110))
- `services.comfyui.bundledCustomNodes` (and the `COMFY_SKIP_BUNDLED_NODES=1`
  environment variable it sets) to leave `custom_nodes/` under your own
  management. With the bundled set enabled the launcher deletes any real
  directory sharing a bundled node's name, which destroyed checkouts installed
  through ComfyUI-Manager or git. The project's own `model_downloader` node is
  still linked when opted out, since nothing else provides its API routes.
  ([#92](https://github.com/utensils/comfyui-nix/issues/92))

### Fixed
- Launcher now executes ComfyUI through the PEP 405 `.venv/bin/python` symlink
  instead of exporting `PIP_TARGET`, reorders `sys.path` in `sitecustomize.py`
  to preserve Nix-first precedence by default, removes the stale
  `huggingface-hub<2.0` pip constraint, and defaults ComfyUI-Manager's
  `use_uv = False` so `pip` recognizes Nix-provided packages instead of
  re-downloading gigabytes of duplicate PyTorch/CUDA wheels into `.venv`.
  ([#132](https://github.com/utensils/comfyui-nix/issues/132))
- Workflow template input files in `input/` are now copied as real files using
  `cp -L --reflink=auto --no-preserve=mode` (replacing legacy `/nix/store`
  symlinks and tracking managed files in `input/.comfy-template-inputs`), so
  ComfyUI's `is_within_directory` validation (`GHSA-779p-m5rp-r4h4`) no longer
  rejects them with `Invalid image file`.
  ([#110](https://github.com/utensils/comfyui-nix/issues/110))
- Intel XPU (and MPS) builds no longer fall back to CPU in
  `comfy/model_management.py`: `nix/patches/comfyui-cpu-fallback.patch` now
  checks `xpu_available` and `torch.backends.mps.is_available()` before
  clobbering `cpu_state` to `CPUState.CPU`.
  ([#56](https://github.com/utensils/comfyui-nix/issues/56))
- CUDA builds point Triton's `TRITON_PTXAS_BLACKWELL_PATH` at the bundled CUDA
  13 `ptxas`. Triton looks up a separate `ptxas-blackwell` for sm_100 and newer
  architectures, so every Triton kernel failed on Blackwell GPUs with
  `Cannot find ptxas-blackwell`. Since v0.37.0, text encoding also runs through
  Triton when the comfy-kitchen Triton backend is enabled, which made image
  generation fail as well.
- macOS packages evaluate again. The nixpkgs update in #119 marks filterpy
  broken on Darwin because its tests crash there; our override already skips
  those tests, so it now also clears the broken flag. Without this, every
  `aarch64-darwin` output failed with `Refusing to evaluate package
  'python3.12-filterpy-2.0.0'`.
- The model downloader now subscribes to `model_download_progress` through
  ComfyUI's API client (`window.comfyAPI.api.api`). It previously registered
  only through the legacy `window.api`, which current frontends don't define,
  so progress arrived solely through a WebSocket monkey-patch and frontend
  1.57 logged `Unknown message type model_download_progress`. The socket patch
  remains as a fallback when no API client is found.
- Apple Silicon comfy-kitchen operators use list annotations supported by
  PyTorch 2.5.1, preventing an import failure during operator registration.
- Apple Silicon PyTorch shared-memory helpers close inherited resource-tracker
  pipes, preventing DataLoader shutdown from hanging after tests or inference.
- Apple Silicon PyTorch uses nixpkgs' OpenMP runtime alongside OpenCV, fixing
  CPU matrix multiplication crashes when OpenCV is imported first.
- macOS InsightFace builds use the Nix compiler without probing Homebrew,
  avoiding a missing `which` executable in the build sandbox.
- macOS builds skip Valkey's test suite. Many of its tests connect to a
  hard-coded `127.0.0.1:6379`, which the shared host network can't isolate, so
  the previous random-port workaround left 14 tests failing after the nixpkgs
  update in #119. Valkey is only a check input of narwhals here.
- Uncached Valkey builds skip the timing-sensitive
  `test_cwe_404.py::test_standalone_pipeline`, which hit pytest-timeout under
  sandbox load and failed the whole build via narwhals' check inputs.
- Apple Silicon builds no longer run Accelerate's FSDP2 parameter-mapping test
  against the intentionally pinned PyTorch 2.5.1, which lacks FSDP2 support.
  ([#105](https://github.com/utensils/comfyui-nix/issues/105))
- Uncached Ultralytics builds skip the dataset utility test that downloads
  fixture archives from GitHub inside the offline Nix sandbox. All other
  existing dependency checks remain enabled.
  ([#99](https://github.com/utensils/comfyui-nix/issues/99))
- `nixosModules.default` no longer sets `nixpkgs.overlays`, so it composes with
  `nixpkgs.nixosModules.readOnlyPkgs` instead of failing with
  `The option 'nixpkgs.overlays' is defined multiple times`. The module gets its
  packages directly from this flake, so importing it is enough; add
  `comfyui-nix.overlays.default` yourself only if you also want `pkgs.comfy-ui*`
  elsewhere in your configuration.
  ([#101](https://github.com/utensils/comfyui-nix/issues/101))
- ComfyUI no longer crashes at startup in containers with
  `KeyError: 'getpwuid(): uid not found: 0'`. The launcher now sets
  `TORCHINDUCTOR_CACHE_DIR`, which stops torch from deriving a cache path from
  `getpass.getuser()`, and the Docker images gained `fakeNss` plus `USER`/
  `LOGNAME` so uid 0 resolves to a name.
  ([#41](https://github.com/utensils/comfyui-nix/issues/41))
- `nixos-rebuild` no longer fails on torchsde's statistical
  `test_normality_conditional`, which asserts a p-value above a threshold that
  borderline draws fall under. Its test suite is disabled, also removing about
  3.5 minutes from every build.
  ([#91](https://github.com/utensils/comfyui-nix/issues/91))

### Changed
- Updated ComfyUI to upstream `v0.50.0` (from `v0.49.0`). Updated its pinned
  dependencies: frontend `1.61.21` -> `1.62.3`, workflow templates `0.11.135`
  -> `0.11.145` (core `0.3.425` -> `0.3.433`, JSON `0.1.160` -> `0.1.168`,
  media assets 03 `0.1.16` -> `0.1.20`, and the new media assets 04 `0.1.2`),
  embedded docs `0.5.20` -> `0.5.21`, ComfyUI-Manager `4.6` -> `4.7`,
  comfy-kitchen `0.2.44` -> `0.2.45`, and added `tokenizers>=0.22.2` to pip
  constraints.
- Updated ComfyUI to upstream `v0.49.0` (from `v0.48.0`). Updated its pinned
  dependencies: frontend `1.61.13` -> `1.61.21`, workflow templates `0.11.130`
  -> `0.11.135` (core `0.3.420` -> `0.3.425`, JSON `0.1.155` -> `0.1.160`,
  media assets 03 `0.1.12` -> `0.1.16`), embedded docs `0.5.19` -> `0.5.20`,
  and comfy-kitchen `0.2.43` -> `0.2.44`.
- Docker images now use `pkgs.dockerTools.streamLayeredImage` (`maxLayers = 100`)
  instead of single-layer `buildImage`, eliminating monolithic tar.gz builds and
  enabling GHCR layer caching across releases.
- Unified CI workflow into per-backend runners with parallel disk cleanup,
  shared `.github/actions/setup-nix`, minimal `pyright-check` environment, and
  direct `streamLayeredImage | skopeo` pushes, reducing CI wall-clock and compute
  times by >80%.
- Refactored Nix modules, shell scripts, and `model_downloader` (and removed
  unused `src/patches/` and historical PR docs), cutting codebase size by >50%
  with no behavioral regressions.
- Updated ComfyUI to upstream `v0.48.0` (from `v0.44.0`). Updated its pinned
  dependencies: frontend `1.57.6` -> `1.61.13`, workflow templates `0.11.101`
  -> `0.11.130` (core `0.3.392` -> `0.3.420`, JSON `0.1.127` -> `0.1.155`,
  media assets 02 `0.1.27` -> `0.1.36`, and the new media assets 03 `0.1.12`),
  embedded docs `0.5.16` -> `0.5.19`, ComfyUI-Manager `4.2.2` -> `4.6` (adding
  its `nh3` and `packaging` runtime deps), comfy-kitchen `0.2.40` -> `0.2.43`
  (patching its new `vsa2_attn` eager op for macOS PyTorch 2.5.1), comfy-aimdo
  `0.6.0` -> `0.6.2`, and PyAV `17.0.1` -> `17.1.0` (`av>=17.1.0`).
- Regenerated template input files from the current upstream manifest (902
  files, up from 816).
- Linux now runs on Python 3.13 (from 3.12),
  the version upstream ComfyUI recommends and ships in its portable builds.
  macOS stays on 3.12 because the pinned PyTorch 2.5.1 has no Python 3.13 wheel for macOS.
  Packages that ComfyUI-Manager installed into `<data-dir>/.venv/lib/python3.12` are not visible to Python 3.13,
  so the launcher prints a note asking to reinstall them.
- PyTorch wheel pins in `nix/versions.nix` are now a URL template plus one hash per interpreter tag,
  so moving to another Python only requires adding hashes.
  The new `wheel-pins` check fails evaluation when a pin lacks the hash for the selected Python.
- Updated the bundled PyAV wheel `17.0.0` -> `17.0.1`,
  because `17.0.0` hangs imageio's fork regression test on Python 3.13.
- Reduced the Python package overrides that Linux no longer needs on nixpkgs' default Python.
  The overrides for open-clip-torch, torchmetrics, inline-snapshot, backrefs, jupyter-server, ultralytics, valkey, mss, httpcore2 and filterpy
  now apply to macOS only,
  so on Linux those packages come from the binary cache or build with their test suites enabled.
  The timm and torchsde overrides now apply only where PyTorch comes from a pre-built wheel,
  and timm no longer skips `test_kron` now that `openssl` is provided to its checks.
  The albumentations and bitsandbytes overrides and the `allowBrokenPredicate` for open-clip-torch are removed,
  since nixpkgs dropped albumentations, already builds bitsandbytes with ninja,
  and no longer marks open-clip-torch as broken.
- torchaudio is now listed as a dependency of the bundled ComfyUI-MMAudio and
  ComfyUI-WanVideoWrapper nodes rather than of ComfyUI itself, since upstream
  ComfyUI dropped it (Comfy-Org/ComfyUI#16457). It is still shipped while those
  nodes are bundled, so the package contents are unchanged.
  ([#121](https://github.com/utensils/comfyui-nix/issues/121))
- Updated ComfyUI to upstream `v0.44.0` (from `v0.37.0`). Updated its pinned
  dependencies: frontend `1.52.7` -> `1.57.6`, workflow templates `0.11.66`
  -> `0.11.101` (core `0.3.357` -> `0.3.392`, JSON `0.1.92` -> `0.1.127`,
  media assets 01 `0.1.47` -> `0.1.48`, media assets 02 `0.1.3` -> `0.1.27`),
  embedded docs `0.5.12` -> `0.5.16`, comfy-kitchen `0.2.35` -> `0.2.40`, and
  comfy-aimdo `0.5.5` -> `0.6.0`.
- Updated flake inputs: nixpkgs (2026-09-07 -> 2026-11-07) and flake-parts.
- Regenerated template input files from the current upstream manifest (816
  files, up from 728).
- Updated ComfyUI to upstream `v0.37.0` (from `v0.34.0`). Updated its pinned
  dependencies: frontend `1.49.6` -> `1.52.7`, workflow templates `0.11.48`
  -> `0.11.66` (core `0.3.322` -> `0.3.357`, JSON `0.1.57` -> `0.1.92`,
  media assets 01 `0.1.35` -> `0.1.47`, and the new media assets 02 `0.1.3`),
  embedded docs `0.5.10` -> `0.5.12`, comfy-kitchen `0.2.31` -> `0.2.35`, and
  comfy-aimdo `0.4.15` -> `0.5.5`.
- Regenerated template input files from the current upstream manifest (728
  files, up from 673).
- Updated ComfyUI to upstream `v0.34.0` (from `v0.30.2`). Updated its pinned
  dependencies: frontend `1.47.12` -> `1.49.6`, workflow templates `0.11.31`
  -> `0.11.48` (core `0.3.295` -> `0.3.322`, JSON `0.1.30` -> `0.1.57`,
  media assets `0.1.19` -> `0.1.35`), embedded docs `0.5.9` -> `0.5.10`,
  comfy-kitchen `0.2.26` -> `0.2.31`, and comfy-aimdo `0.4.11` -> `0.4.15`.
- Updated PyAV `16.0.1` -> `17.0.0`, using its CPython stable-ABI wheels on
  Linux and macOS, to satisfy ComfyUI's new `av>=17.0.0` requirement.
- Regenerated template input files from the current upstream manifest (673
  files, 34 added since `v0.30.2`).
- Upgraded Linux CUDA builds from PyTorch cu128 to cu130 and switched the
  runtime toolchain and libraries from CUDA 12.8 to CUDA 13.0.
  NVIDIA driver 580 or newer is now required.

### Upstream Highlights (v0.35.0 - v0.37.0)
- Added native support for Qwen-Image 2.1, MoGe 3, Marigold v2, YuE2 music,
  SenseNova U1.5, and WAN3-Prime, plus Qwen3 CUDA graphs and w4a8 GEMV.
- Added the Comfy Compiler, generic loops in the graph
  executor, and automatic `--fast-disk` detection (disable with
  `--disable-fast-disk`).
- Added Video Trim, Video Crop, and Video Concatenate nodes, a File3DToMesh
  node, AVIF output in Save Image Advanced, and linear color space in
  ImageColorSpace.
- Memory limits now follow the container's cgroup limit instead of host RAM,
  and TRELLIS, MiniMax-H3, and Wan workflows use less peak VRAM.
- Added or expanded partner nodes for Recraft V4, Gemini 3.8 Flash, Tripo P2,
  Bria, Flux Video Edit, Pruna P-Video-2, GPT Image 2, and Meshy 7.1.

### Upstream Highlights (v0.31.0 - v0.34.0)
- Added native support for LTX 2.5, Wan-Animate2, MiniMax Music 3, TRELLIS2,
  Pixal3D, SAM3D Body, and taeh3.
- Added HDR video output, AV1 encoding, MKV/WebM containers, H.264 color-space
  selection, and per-token MiniMax-H3 video/audio latent noise masks.
- Added or expanded partner nodes for Wan 3.0, Fish Audio, Seedance 2.5,
  Seedream, Flux Video Upscale, Meshy 7, Gemini 3.7 Flash, and PixVerse V6.
- Improved Gemma4 text generation, MiniMax-H3 conditioning, DynamicVRAM error
  reporting, and enabled DynamicVRAM by default on ROCm 7.14 and newer.
- Fixed temporary and external asset preview handling, custom user database
  paths, nested-latent sampling without added noise, and several model-specific
  decoding and text-generation regressions.

### Removed
- CUDA support for Pascal and Volta GPUs, the pre-Turing architectures supported
  by previous releases. CUDA 13 no longer provides compiler or library support
  for pre-Turing GPUs. Pascal and Volta users must remain on an earlier
  comfyui-nix release; Maxwell and older architectures were already unsupported.

## [0.30.2] - 2026-08-05

### Fixed
- Updated the bundled rgthree-comfy extension so its frontend-only nodes load
  with ComfyUI v0.30.0 instead of being replaced by the incompatible 2023
  v1.0.0 bundle (#76)
- Resolved macOS startup failures: kornia is now included in the macOS Python
  runtime and the bundled ComfyUI-LTXVideo extension was updated to a revision
  compatible with current ComfyUI, replacing the local compatibility patch (#75)
- model_downloader no longer logs download URLs, request headers, or request
  bodies, so credentials such as HuggingFace tokens stay out of the logs (#75)

### Changed
- Upgraded ComfyUI from v0.30.0 to v0.30.2
- Updated `comfyui-frontend-package` 1.47.11 -> 1.47.12
- Updated `comfyui-workflow-templates` 0.11.27 -> 0.11.31
- Updated `comfyui-workflow-templates-core` 0.3.292 -> 0.3.295
- Updated `comfyui-workflow-templates-json` 0.1.27 -> 0.1.30
- Updated `comfyui-workflow-templates-media-assets-01` 0.1.17 -> 0.1.19
- Regenerated template input files

### Upstream Highlights (v0.30.1 - v0.30.2)
- Partner nodes: TopazAI Bloom 2 and Wonder 3.5 model support, BFL Flux 3
  video model
- Kling partner nodes: removed retired legacy models and the Virtual Try-On API

## [0.30.0] - 2026-08-04

### Added
- Added `services.comfyui.extraPythonPackages` for reproducibly including
  custom-node dependencies in the selected CPU, CUDA, ROCm, or XPU Python
  runtime without replacing pinned core packages (#58)

### Changed
- Upgraded ComfyUI from v0.28.2 to v0.30.0
- Updated `comfyui-frontend-package` 1.45.21 -> 1.47.11
- Updated `comfyui-workflow-templates` 0.11.12 -> 0.11.27
- Updated `comfyui-workflow-templates-core` 0.3.275 -> 0.3.292
- Updated `comfyui-workflow-templates-json` 0.1.9 -> 0.1.27
- Updated `comfyui-workflow-templates-media-assets-01` 0.1.5 -> 0.1.17
- Updated `comfyui-embedded-docs` 0.5.8 -> 0.5.9
- Updated `comfy-kitchen` 0.2.20 -> 0.2.26
- Updated `comfy-aimdo` 0.4.10 -> 0.4.11
- Regenerated template input files

### Upstream Highlights (v0.29.0 - v0.30.0)
- Model weights load to process RAM with an MRU pinning policy for faster model switching
- New model support: MiniMax-H3, MageFlow, Gemma4 12B, JoyImageEdit, PrunaVAED (faster LTX 2.3 decoder), anima lllite control models
- Native Uni3C ControlNet support for Wan models
- comfy-kitchen int8/rms-rope optimizations across many models, plus AMD support
- Fallback to cudnn attention on Linux when flash attention fails
- Security hardening: dataset folder isolation, SVG preview fix, stricter path containment checks
- Save video node CRF option, mp4 metadata written at start of file, CSV output for the save text node

## [0.28.2] - 2026-07-19

### Changed
- Upgraded ComfyUI from v0.28.1 to v0.28.2
- Updated `comfyui-workflow-templates` 0.11.11 -> 0.11.12
- Updated `comfyui-workflow-templates-core` 0.3.274 -> 0.3.275
- Updated `comfyui-workflow-templates-json` 0.1.8 -> 0.1.9
- Regenerated template input files

### Upstream Highlights (v0.28.2)
- Google partner nodes switched to the Interactions API for the Omni model

## [0.28.1] - 2026-07-17

### Fixed
- `comfy-aimdo` and `comfy-kitchen` now use platform wheels with their native
  libraries (`aimdo.so`, `_C.abi3.so`) on Linux instead of the pure-Python
  `py3-none-any` wheels, enabling DynamicVRAM support and the comfy-kitchen
  CUDA backend (#66)
- model_downloader now resolves model directories dynamically from ComfyUI's
  `folder_paths` via a new `/model-downloader/folders` endpoint instead of a
  stale hardcoded list, so models for newer folder types (e.g.
  `latent_upscale_models`) no longer land in `checkpoints/` (#65)

### Changed
- Upgraded ComfyUI from v0.25.0 to v0.28.1
- Updated `comfyui-frontend-package` 1.45.15 -> 1.45.21
- Updated `comfyui-workflow-templates` 0.10.0 -> 0.11.11
- Updated `comfyui-workflow-templates-core` 0.3.255 -> 0.3.274
- Updated `comfyui-workflow-templates-media-api` 0.3.80 -> 0.3.84
- Updated `comfyui-workflow-templates-media-video` 0.3.92 -> 0.3.101
- Updated `comfyui-workflow-templates-media-image` 0.3.152 -> 0.3.160
- Updated `comfyui-workflow-templates-media-other` 0.3.220 -> 0.3.229
- Updated `comfyui-embedded-docs` 0.5.4 -> 0.5.8
- Updated `comfy-kitchen` 0.2.10 -> 0.2.20
- Regenerated template input files (618 files)

### Added
- Vendored new workflow template subpackages: `comfyui-workflow-templates-json` 0.1.8 and `comfyui-workflow-templates-media-assets-01` 0.1.5
- Vendored `comfy-angle` 0.1.0 (ANGLE libEGL/libGLESv2 for the new GLSL shader nodes) with platform-specific wheels for x86_64-linux, aarch64-linux, and aarch64-darwin; autoPatchelf'd against Nix-provided X11 libs on Linux

### Removed
- Dropped `glfw` from the Python runtime (replaced upstream by `comfy-angle` in v0.28)

### Upstream Highlights (v0.25.1 - v0.28.1)
- Security fixes for four vulnerabilities (GHSA-779p-m5rp-r4h4)
- int8 convrot model support (v0.27)
- New GLSL shader nodes backed by ANGLE
- Qwen3-VL text generation support and flux2 klein text encoder integration
- SCAIL-2 multireference, Boogu-Image, Seed Audio 1.0, SeeDance 2.0 Mini/4K, Kling V3-Turbo, Krea 2 model merging
- Removal of deprecated IdeogramV1/V2 and StabilityAI partner nodes

## [0.25.0] - 2026-06-18

### Changed
- Upgraded ComfyUI from v0.19.3 to v0.25.0
- Updated `comfyui-frontend-package` 1.42.11 -> 1.45.15
- Updated `comfyui-workflow-templates` 0.9.57 -> 0.10.0
- Updated `comfyui-workflow-templates-core` 0.3.209 -> 0.3.255
- Updated `comfyui-workflow-templates-media-api` 0.3.69 -> 0.3.80
- Updated `comfyui-workflow-templates-media-video` 0.3.78 -> 0.3.92
- Updated `comfyui-workflow-templates-media-image` 0.3.127 -> 0.3.152
- Updated `comfyui-workflow-templates-media-other` 0.3.176 -> 0.3.220
- Updated `comfyui-embedded-docs` 0.4.3 -> 0.5.4
- Updated `comfyui-manager` 4.1 -> 4.2.2
- Updated `comfy-kitchen` 0.2.8 -> 0.2.10
- Updated `comfy-aimdo` 0.2.12 -> 0.4.10
- Updated PyAV wheel override 14.2.0 -> 16.0.1 to satisfy ComfyUI's `av>=16.0.0` requirement
- Regenerated template input files (589 files)
- Aligned runtime package constraints with upstream ComfyUI v0.25.0 requirements
- Removed obsolete unused LTXVideo rotary embedding compatibility patch

### Upstream Highlights (v0.20.1 - v0.25.0)
- New and updated 3D, video, audio, asset-management, and API node features
- Cursor-based asset pagination, image dimension metadata, asset IDs in execution messages, and `/system_stats` deploy environment reporting
- New flags including `--debug-hang`, `--high-ram`, dynamic `--reserve-vram`, and `--vram-headroom`
- SCAIL-2, Bernini-R, Depth Anything 3, LTX/Wan/Qwen/Ideogram improvements, and 10-bit video support
- Multiple fixes for video decode edge cases, pinned-memory pressure, quantized weights, dtype handling, and manager enablement behavior

### Fixed
- Escaped the `awk` snippet printed by `nix run .#update` so it no longer fails under `set -u`

## [0.19.3] - 2026-04-22

### Changed
- Upgraded ComfyUI from v0.18.2 to v0.19.3
- Updated `comfyui-frontend-package` 1.41.21 → 1.42.11
- Updated `comfyui-workflow-templates` 0.9.36 → 0.9.57
- Updated `comfyui-workflow-templates-core` 0.3.185 → 0.3.209
- Updated `comfyui-workflow-templates-media-api` 0.3.67 → 0.3.69
- Updated `comfyui-workflow-templates-media-video` 0.3.67 → 0.3.78
- Updated `comfyui-workflow-templates-media-image` 0.3.113 → 0.3.127
- Updated `comfyui-workflow-templates-media-other` 0.3.158 → 0.3.176
- Updated `comfyui-manager` 4.1b6 → 4.1 (GA release per upstream PR #13156)
- Regenerated template input files (510 files)

### Upstream Highlights (v0.19.0 – v0.19.3)
- New models: LongCat-Image edit, Qwen3.5 text generation, Ace Step 1.5 XL, small flux.2 decoder, RT-DETRv4 detection, LTX2 reference audio (ID-LoRA)
- New nodes: CURVE, Number Convert, Image Histogram, JsonExtractString; Text-prefixed string/util nodes with search aliases
- API nodes: xAI Grok updates, Topaz, WAN2.7, Sonilo Audio, arrow-1.1/-max SVG, Tencent3D update, 1080p for SeeDance 2.0
- RAM cache integrated with model RAM management; fp8-scaled checkpoint fix; OOM regression fix for quantized models
- Intel XPU portable release and standalone package
- Output files registered as assets after prompt execution; image/svg+xml MIME registered
- Fixes: blur/sharpen fp16 intermediates, ernie image and fp64-less devices, LTX text-gen regression, canny fp16, crash paths for Train LoRA

## [0.18.2] - 2026-04-06

### Changed
- Upgraded ComfyUI from v0.18.0 to v0.18.2
- Updated `comfyui-workflow-templates` 0.9.26 → 0.9.36
- Updated `comfyui-workflow-templates-core` 0.3.175 → 0.3.185
- Updated `comfyui-workflow-templates-media-api` 0.3.64 → 0.3.67
- Updated `comfyui-workflow-templates-media-video` 0.3.63 → 0.3.67
- Updated `comfyui-workflow-templates-media-image` 0.3.107 → 0.3.113
- Updated `comfyui-workflow-templates-media-other` 0.3.148 → 0.3.158
- Regenerated template input files (497 files)

### Upstream Highlights (v0.18.1 – v0.18.2)
- Fix canny node not working with fp16
- Fix sampling issue with fp16 intermediates
- Fix fp16 intermediates giving different results
- Fix Wan VAE light/color issue
- Updated xAI Grok API nodes

## [0.18.0] - 2026-03-21

### Changed
- Upgraded ComfyUI from v0.17.2 to v0.18.0
- Updated `comfyui-frontend-package` 1.41.20 → 1.41.21
- Updated `comfyui-workflow-templates` 0.9.21 → 0.9.26
- Updated `comfyui-workflow-templates-core` 0.3.168 → 0.3.175
- Updated `comfyui-workflow-templates-media-video` 0.3.60 → 0.3.63
- Updated `comfyui-workflow-templates-media-image` 0.3.104 → 0.3.107
- Updated `comfyui-workflow-templates-media-other` 0.3.141 → 0.3.148
- Updated `comfyui-manager` 4.1b2 → 4.1b6
- Updated `comfy-aimdo` 0.2.10 → 0.2.12

### Fixed
- Replace deprecated `system` overlay attribute with `stdenv.hostPlatform.system` (#42)

### Upstream Highlights (v0.18.0)
- mxfp8 quantization format support
- `--fp16-intermediates` flag for fp16 intermediate values between operations
- `--enable-dynamic-vram` flag to force-enable dynamic VRAM management
- CacheProvider API for external distributed caching (re-landed)
- FP4/8/16 native dtype training support with quant linear autograd
- Essentials tab with `essentials_category` for nodes and blueprints
- Quiver SVG API nodes; `slice_cond` and per-model context window conditioning
- Major VRAM reductions: LTX VAE chunked encoder, WAN VAE, tiled decode, inplace output processing
- Improved RAM pressure release strategies (Windows speedups via comfy-aimdo 0.2.12)
- PyTorch Attention enabled for AMD gfx1150 (Strix Point)
- Atomic writes for userdata to prevent data loss on crash
- No-store cache headers to prevent stale frontend chunks

## [0.17.2] - 2026-03-20

### Changed
- Upgraded ComfyUI from v0.16.4 to v0.17.2 (3 upstream releases)
- Updated `comfyui-frontend-package` 1.39.19 → 1.41.20
- Updated `comfyui-workflow-templates` 0.9.11 → 0.9.21
- Updated `comfyui-workflow-templates-core` 0.3.159 → 0.3.168
- Updated `comfyui-workflow-templates-media-api` 0.3.59 → 0.3.64
- Updated `comfyui-workflow-templates-media-video` 0.3.57 → 0.3.60
- Updated `comfyui-workflow-templates-media-image` 0.3.98 → 0.3.104
- Updated `comfyui-workflow-templates-media-other` 0.3.131 → 0.3.141
- Updated `comfyui-manager` 4.0.5 → 4.1b2
- Updated `comfy-kitchen` 0.2.7 → 0.2.8
- Updated `comfy-aimdo` 0.2.7 → 0.2.10

### Added
- `blake3` Python dependency (new upstream requirement)

### Upstream Highlights (v0.16.5 – v0.17.2)
- Assets refactor: modular architecture with async two-phase scanner and background seeder
- Flux 2 Klein KV Cache model support (new `FluxKVCache` node) with lower memory usage
- Pre-attention patches API for Flux models; post-input patches for Qwen image model
- New nodes: Painter node, Reve Image API nodes
- Lora fix for text encoder loading on wrapped models
- `torch.AcceleratorError` guard for torch < 2.8.0 compatibility
- Python faulthandler enabled by default for better crash diagnostics
- Bug fixes: batch_size > 1, OOM handling, audio extraction/truncation, Float gradient_stops

## [0.16.4] - 2026-03-20

### Added
- RTX 5090 (Blackwell / `sm_120`) CUDA support via PyTorch cu128 wheels (#39)
- New Python dependencies: `simpleeval`, `pyopengl`, `glfw` for ComfyUI core features
- CUDA library dependencies: `libcusparseLt`, `libcufile`, `libnvshmem` for cu128 wheels

### Changed
- Upgraded ComfyUI from v0.14.2 to v0.16.4 (7 upstream releases) (#40)
- Upgraded CUDA PyTorch wheels from cu124 (2.5.1) to cu128 (2.10.0), supporting Pascal through Blackwell
- Updated ROCm PyTorch wheels to 2.10.0+rocm7.1
- Updated `comfyui-frontend-package` 1.38.14 → 1.39.19
- Updated `comfyui-workflow-templates` 0.8.43 → 0.9.11
- Updated `comfyui-workflow-templates-core` 0.3.147 → 0.3.159
- Updated `comfyui-workflow-templates-media-api` 0.3.54 → 0.3.59
- Updated `comfyui-workflow-templates-media-video` 0.3.49 → 0.3.57
- Updated `comfyui-workflow-templates-media-image` 0.3.90 → 0.3.98
- Updated `comfyui-workflow-templates-media-other` 0.3.123 → 0.3.131
- Updated `comfyui-embedded-docs` 0.4.1 → 0.4.3
- Updated `comfy-aimdo` 0.1.8 → 0.2.7
- Updated `spandrel` 0.4.1 → 0.4.2
- Updated custom nodes: ComfyUI-KJNodes, ComfyUI-LTXVideo, ComfyUI-Florence2, ComfyUI-WanVideoWrapper

### Upstream Highlights (v0.14.3 – v0.16.4)
- Math Expression node using `simpleeval` (replaces JSONata)
- Database support via `alembic` + `SQLAlchemy` (`--database-url`)
- 3D rendering via `PyOpenGL` + `glfw`
- Dynamic VRAM CPU optimization for text encoders

### Fixed
- Pin template input URLs to commit SHA instead of mutable `refs/heads/main` branch ref, preventing hash mismatch errors (#36)
- Fix `sed -re` (GNU-only) → `sed -E` (POSIX-portable) in update script for macOS compatibility (#36)
- xformers OOM during CUDA build by limiting ninja parallelism (`MAX_JOBS=2`) (#39)
## [0.14.2] - 2026-02-19

### Added
- AMD ROCm GPU support via pre-built PyTorch wheels (ROCm 7.1, tested on gfx1100/7900 XTX) (#27)
- `nix run .#rocm` app, `dockerImageRocm`, and NixOS module `gpuSupport = "rocm"` option
- ROCm Docker images and CI pipeline (`ghcr.io/utensils/comfyui-nix:latest-rocm`)
- ROCm dev shell (`nix develop .#rocm`)

### Changed
- Upgraded ComfyUI from v0.12.2 to v0.14.2 (5 upstream releases)
- Replaced `cudaSupport` boolean with `gpuSupport` enum (`"cuda"`, `"rocm"`, `"none"`) across flake, packages, and NixOS module
- Updated `comfyui-frontend-package` 1.37.11 → 1.38.14
- Updated `comfyui-workflow-templates` 0.8.31 → 0.8.43
- Updated `comfyui-workflow-templates-core` 0.3.124 → 0.3.147
- Updated `comfyui-workflow-templates-media-api` 0.3.47 → 0.3.54
- Updated `comfyui-workflow-templates-media-video` 0.3.43 → 0.3.49
- Updated `comfyui-workflow-templates-media-image` 0.3.77 → 0.3.90
- Updated `comfyui-workflow-templates-media-other` 0.3.106 → 0.3.123
- Updated `comfyui-embedded-docs` 0.4.0 → 0.4.1
- Updated `comfyui-manager` 4.0.4 → 4.0.5
- Updated `comfy-aimdo` 0.1.7 → 0.1.8

### Upstream Highlights (v0.12.3 – v0.14.2)
- LoRA training with proper offloading (works on Anima models)
- NAG (Normalized Attention Guidance) for all Flux-based models
- Node Replacement API for custom node authors
- VideoSlice node, Create List node
- Qwen 2512 ControlNet (Fun ControlNet) support
- ACE-Step 1.5 improvements (works without LLM, low VRAM fixes, audio VAE tiled decode)
- EasyCache support for LTX2 video model
- fp16 support for Cosmos-Predict2 and Anima
- Removed unsafe pickle loading (security hardening, requires PyTorch ≥ 2.4)
- Dynamic VRAM improvements (fp8 LoRA quality, LLM performance, training fixes)
- More efficient rope implementation for LLaMA, torch RMSNorm for Flux models
- New API nodes: Magnific Upscalers, Bria RMBG, Recraft V4, Vidu Q3 Turbo, Kling V3/O3, Tencent 3D

### Fixed
- Pin template input URLs to commit SHA instead of mutable `refs/heads/main` branch ref, preventing `hash mismatch in fixed-output derivation` errors when upstream changes files (#25)

## [0.12.2] - 2026-02-07

### Changed
- Upgraded ComfyUI to v0.12.2 (tracking `Comfy-Org/ComfyUI`)
- Vendored new upstream deps: `comfy-kitchen`, `comfy-aimdo`
- Added `gradio` (vendored wheel) to satisfy custom nodes that import it (e.g. ComfyUI-LLaMA-Mesh)
- Added `sageattention` + runtime `triton` so SageAttention is available for nodes that use it
- Consolidated `AGENTS.md` and `.github/copilot-instructions.md` as symlinks to `CLAUDE.md`

### Fixed
- Manager venv no longer overrides Nix-pinned core packages by default (prevents torch/numpy ABI conflicts)
- Included missing X11/XCB libs in the runtime closure (fixes `libxcb.so.1` import errors)
- Patched `mergekit` (from existing `~/AI/.venv`) at launcher-time to avoid pydantic v2 `torch.Tensor` schema crash
- Patched `comfyui-custom-scripts` to avoid writes into the read-only Nix store
- Model downloader: HF auth headers now cover `*.hf.co` subdomains (e.g. `cdn-lfs.hf.co`)
- Model downloader: parse `stored_tokens` as JSON instead of plain text for correct HF token extraction
- Model downloader: only send `Authorization` headers over HTTPS to prevent token leakage
- Model downloader: unified disabled-button style constants across init, CSS injection, and status updates

## [0.7.0-2] - 2025-01-10

### Changed
- Migrated from `flake-utils` to `flake-parts` for better modularity and composability
- Restructured `flake.nix` to use flake-parts module system with `perSystem` and `flake` attributes
- Improved inline documentation for flake architecture

## [0.7.0-1] - 2025-01-04

### Added
- `services.comfyui.cudaCapabilities` option for NixOS module to specify CUDA compute capabilities

### Fixed
- Bundle fonts and patch Comfyroll for NixOS compatibility (#18)

## [0.7.0] - 2024-12-28

### Changed
- Update ComfyUI to v0.7.0 with PyTorch optimizations (#16)

### Fixed
- Disable albumentations tests to fix build issues

## [0.6.0] - 2024-12-15

### Added
- InsightFace/PuLID support on macOS Apple Silicon (#14)
- Pure Nix template input files for workflow templates
- CUDA architecture-specific builds with unified GPU support (Pascal through Hopper)
- Cachix push script for CI caching improvements
- `enableManager` option in NixOS module
- `requiresMounts` option with auto-detect home directory in NixOS module
- CUDA support in overlay and NixOS module
- Shellcheck to dev dependencies and flake checks
- GitHub issue templates
- FlakeHub publishing workflow

### Changed
- Refactored to pure Nix flake architecture (#12)
- Switch Docker builds from buildLayeredImage to buildImage for better compatibility
- Unify CUDA builds to use all GPU architectures in single build
- Consolidate CI build and cache into single job

### Fixed
- Use pre-built PyAV wheels for FFmpeg 8.x compatibility
- CPU fallback and cross-platform Docker builds
- Skip Linux-only custom nodes on macOS
- Make Linux-only packages conditional on platform
- Patch rgthree-comfy for Nix store compatibility
- Various CI improvements for CUDA builds and Cachix caching

### Documentation
- Add NixOS/nix-darwin package installation instructions
- Add 'Why a Nix Flake?' section explaining project rationale
- Update README with macOS platform and ComfyUI Manager integration info
- Add AGENTS.md for AI coding assistants

## [0.5.1] - 2024-11-20

### Added
- comfy-cli wrapper script for CLI access
- Podman instructions alongside Docker

### Changed
- Update to ComfyUI v0.5.1

### Fixed
- Docker model_downloader and pip availability
- Docker container improvements for persistence and dependencies
- Add glib and libGL to LD_LIBRARY_PATH for OpenCV support
- Prevent ComfyUI-Manager from updating model_downloader node

## [0.4.0] - 2024-11-10

### Added
- Multi-arch Docker builds (x86_64 and aarch64) (#8)
- Auto-download template inputs feature
- Proper `--base-directory` support for custom data locations (#7)
- Complete Docker support with CI/CD and public registry (#5)
- Cross-platform Linux support

### Changed
- Modernize with ComfyUI v0.3.76 and flake improvements (#3)
- Rename project from nix-comfyui to comfyui-nix
- Code quality overhaul and modernization (#6)

### Fixed
- Docker container HOME environment and cross-compilation support (#10)
- Code review security and robustness concerns (#9)
- Replace deprecated substituteAll with replaceVars
- Symlink verification errors on startup

## [0.3.0] - 2024-10-15

### Added
- Modular script architecture for launcher
- Model downloader with detailed progress reporting
- Persistence for models, workflows, and generated images

### Changed
- Reorganize custom_nodes and patches into src directory structure
- Convert launcher into modular script architecture

## [0.2.0] - 2024-10-01

### Added
- ComfyUI-Manager integration
- Python 3.12 environment with full dependency management

### Fixed
- Memory handling for SDXL models on Apple Silicon
- Advanced model loading patches for Apple Silicon

## [0.1.0] - 2024-09-15

### Added
- Initial Nix flake setup for ComfyUI
- Python 3.12 support
- Apple Silicon (M-series) support
- Basic persistence for user data

[Unreleased]: https://github.com/utensils/comfyui-nix/compare/v0.30.2...HEAD
[0.30.2]: https://github.com/utensils/comfyui-nix/compare/v0.30.0...v0.30.2
[0.30.0]: https://github.com/utensils/comfyui-nix/compare/v0.28.2...v0.30.0
[0.28.2]: https://github.com/utensils/comfyui-nix/compare/v0.28.1...v0.28.2
[0.28.1]: https://github.com/utensils/comfyui-nix/compare/v0.25.0...v0.28.1
[0.25.0]: https://github.com/utensils/comfyui-nix/compare/v0.19.3...v0.25.0
[0.19.3]: https://github.com/utensils/comfyui-nix/compare/v0.18.2...v0.19.3
[0.18.2]: https://github.com/utensils/comfyui-nix/compare/v0.18.0...v0.18.2
[0.18.0]: https://github.com/utensils/comfyui-nix/compare/v0.17.2...v0.18.0
[0.17.2]: https://github.com/utensils/comfyui-nix/compare/v0.16.4...v0.17.2
[0.16.4]: https://github.com/utensils/comfyui-nix/compare/v0.14.2...v0.16.4
[0.14.2]: https://github.com/utensils/comfyui-nix/compare/v0.12.2...v0.14.2
[0.12.2]: https://github.com/utensils/comfyui-nix/compare/v0.7.0-2...v0.12.2
[0.7.0-2]: https://github.com/utensils/comfyui-nix/compare/v0.7.0-1...v0.7.0-2
[0.7.0-1]: https://github.com/utensils/comfyui-nix/compare/v0.7.0...v0.7.0-1
[0.7.0]: https://github.com/utensils/comfyui-nix/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/utensils/comfyui-nix/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/utensils/comfyui-nix/compare/v0.4.0...v0.5.1
[0.4.0]: https://github.com/utensils/comfyui-nix/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/utensils/comfyui-nix/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/utensils/comfyui-nix/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/utensils/comfyui-nix/releases/tag/v0.1.0

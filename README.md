# ComfyUI Nix Flake

[![FlakeHub](https://img.shields.io/endpoint?url=https://flakehub.com/f/utensils/comfyui/badge)](https://flakehub.com/flake/utensils/comfyui)
[![CI](https://github.com/utensils/comfyui-nix/actions/workflows/build.yml/badge.svg)](https://github.com/utensils/comfyui-nix/actions/workflows/build.yml)
[![Cachix](https://img.shields.io/badge/cachix-comfyui-blue.svg)](https://comfyui.cachix.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![NixOS](https://img.shields.io/badge/NixOS-unstable-blue.svg?logo=nixos)](https://nixos.org)

A slightly opinionated, pure Nix flake for [ComfyUI] with Python 3.13 (3.12 on macOS) and curated custom nodes. Supports macOS (Apple Silicon) and Linux.

<p align="center">
  <img src="comfyui-demo.gif" alt="ComfyUI Demo" />
</p>

## Quick Start

```bash
nix run github:utensils/comfyui-nix -- --open
```

For CUDA (Linux/NVIDIA):

```bash
nix run github:utensils/comfyui-nix#cuda
```

CUDA builds use pre-built PyTorch wheels from pytorch.org, so builds are fast (~2GB download) and support NVIDIA GPU architectures from Turing (RTX 20 series) through Blackwell (RTX 50 series) in a single package.

For ROCm (Linux/AMD):

```bash
nix run github:utensils/comfyui-nix#rocm
```

ROCm builds use pre-built PyTorch wheels from pytorch.org, so builds are fast (~2GB download); so far, GPU support has only been validated on `gfx1100`.

For Intel XPU (Linux/Intel GPU):

```bash
nix run github:utensils/comfyui-nix#xpu
```

XPU builds use pre-built PyTorch wheels from pytorch.org's XPU channel (oneAPI / SYCL, no IPEX required). Officially supports Intel Arc A/B series and Core Ultra iGPUs (Meteor Lake+). Older Xe-LP iGPUs (UHD 770) are not officially supported.

## Options

All [ComfyUI CLI options] are supported. Common examples:

| Flag                    | Description                                      |
| ----------------------- | ------------------------------------------------ |
| `--open`                | Open browser when ready                          |
| `--port=XXXX`           | Custom port (default: 8188)                      |
| `--base-directory PATH` | Data directory for models, outputs, custom nodes |
| `--listen 0.0.0.0`      | Allow network access                             |
| `--enable-manager`      | Enable built-in ComfyUI Manager                  |
| `--lowvram`             | Reduce VRAM usage for limited GPUs               |
| `--disable-api-nodes`   | Disable built-in API nodes                       |

[ComfyUI CLI options]: https://docs.comfy.org/comfyui-cli/reference

**Default data locations:**

- Linux: `~/.config/comfy-ui`
- macOS: `~/Library/Application Support/comfy-ui`

## CUDA GPU Support

CUDA builds are available for Linux with NVIDIA GPUs. The `#cuda` package uses pre-built PyTorch wheels from pytorch.org which:

- **Fast builds**: Downloads ~2GB of pre-built wheels instead of compiling for hours
- **Low memory**: No 30-60GB RAM requirement for compilation
- **Current architectures**: Supports Turing (RTX 20 series) through Blackwell (RTX 50 series) in one package
- **Included runtime**: CUDA 13.0 libraries provided by nixpkgs in the Nix closure (no separate toolkit needed)
- **Driver requirement**: NVIDIA driver 580 or newer

```bash
nix run github:utensils/comfyui-nix#cuda
```

CUDA 13 no longer supports pre-Turing GPUs. Pascal and Volta users must use an older comfyui-nix release; earlier architectures were already unsupported.

## ROCm GPU Support

ROCm builds are available for Linux with AMD GPUs. The `#rocm` package uses pre-built PyTorch wheels from pytorch.org which:

- **Fast builds**: Downloads ~2GB of pre-built wheels instead of compiling for hours
- **Low memory**: No 30-60GB RAM requirement for compilation
- **Supported architectures**: To date, only `gfx1100` (7900XTX) has been tested
- **Bundled runtime**: ROCm 7.1 libraries included in wheels (no separate toolkit needed)

```bash
nix run github:utensils/comfyui-nix#rocm
```

> ROCm support contributed by [@pyqlsa](https://github.com/pyqlsa) — thank you!

## Intel XPU (oneAPI / SYCL) Support

Intel XPU builds are available for Linux x86_64 with Intel GPUs. The `#xpu` package uses pre-built PyTorch wheels from pytorch.org's XPU channel which:

- **Fast builds**: Downloads ~2.5GB of pre-built wheels instead of compiling for hours
- **No IPEX required**: In-tree `torch.xpu` backend is sufficient; ComfyUI auto-detects XPU
- **Bundled runtime**: SYCL / oneAPI / MKL / TBB included in wheels

### Officially supported hardware

- Intel Arc A-series (Alchemist) and B-series (Battlemage) discrete GPUs
- Core Ultra iGPUs: Meteor Lake, Arrow Lake, Lunar Lake, Panther Lake (Xe-LPG / Xe2)
- Data Center GPU Max (Ponte Vecchio)

Older Xe-LP iGPUs (UHD 770 on Alder/Raptor Lake) are **not officially supported** by Intel/PyTorch and may not work even if detected.

### Host driver setup

The XPU wheels bundle the SYCL runtime, but the host must provide:

- Kernel driver: `i915` (Arc Alchemist) or `xe` (Battlemage, newer iGPUs)
- Userland: Level Zero loader + Intel compute-runtime + OpenCL ICD

**On NixOS** (recommended — keeps userland ICD in sync with the kernel DRM driver):

```nix
hardware.graphics = {
  enable = true;
  extraPackages = [
    pkgs.intel-compute-runtime
    pkgs.level-zero
  ];
};
```

The launcher prefers `/run/opengl-driver/lib` when present. On non-NixOS Linux (Ubuntu, Arch, etc.), the package bundles `level-zero` and `intel-compute-runtime` as a fallback, so `nix run .#xpu` works without additional system setup — but keep kernel drivers up to date for your GPU generation.

### Running

```bash
nix run github:utensils/comfyui-nix#xpu
```

### iGPU FP64 emulation

iGPUs (UHD 770, older Xe-LP) lack native FP64 hardware. If you hit `"double precision not supported"` errors, enable emulation:

```bash
COMFY_ENABLE_XPU_FP64_EMULATION=1 nix run github:utensils/comfyui-nix#xpu
```

This sets `OverrideDefaultFP64Settings=1` + `IGC_EnableDPEmulation=1`. Off by default so discrete Arc users surface real errors rather than silently emulating.

### SYCL kernel cache

JIT-compiled SYCL kernels are cached under `<data-directory>/.cache/libsycl_cache/` via `SYCL_CACHE_PERSISTENT=1`. First generation is slower while kernels compile; subsequent runs reuse the cache.

### Status

XPU support has not been tested on real Intel hardware by the project maintainers. Feedback, bug reports, and benchmarks from Intel GPU users are very welcome — please open an issue describing your hardware, kernel version, and what works / doesn't work.

## Why a Nix Flake?

ComfyUI's standard installation relies on pip and manual dependency management, which doesn't integrate well with NixOS's declarative approach. This flake provides:

- **NixOS compatibility**: A first-class option for NixOS users who previously had no clean way to run ComfyUI
- **Reproducible builds**: Pinned dependencies ensure the same environment across machines and over time
- **No Python conflicts**: Isolated environment avoids polluting system Python or conflicting with other projects
- **Declarative configuration**: NixOS module for running ComfyUI as a system service with declarative custom nodes
- **Cross-platform**: Works on NixOS, non-NixOS Linux, and macOS (Apple Silicon)

<p align="center">
  <img src="https://media1.tenor.com/m/gMN1vJ8ILUwAAAAC/every-time-60percent.gif" alt="60% of the time, it works every time" />
</p>

## ComfyUI Manager

[ComfyUI Manager] is now officially part of ComfyUI (integrated into [Comfy-Org](https://github.com/Comfy-Org/ComfyUI-Manager) in March 2025). We include the manager package and it can be enabled with `--enable-manager`:

```bash
nix run github:utensils/comfyui-nix#cuda -- --enable-manager
```

**How it stays pure:** The Nix store remains read-only. When custom nodes require additional Python dependencies, they install into a PEP 405 venv at `<data-directory>/.venv/` instead of the Nix store. By default Nix-provided packages take precedence; set `COMFY_VENV_PRECEDENCE=prefer-venv` to let venv packages override.

```
Nix packages (read-only):     torch, pillow, numpy, transformers, etc.
Runtime packages (mutable):   <data-directory>/.venv/
```

A default manager config is created on first run with sensible defaults for personal use (`security_level=normal`, `network_mode=personal_cloud`).

## Known Issues

### Custom Nodes Requiring Patching

Some custom nodes have hardcoded paths that don't exist on NixOS. We automatically patch these at startup, but **a full service restart is required after installing them via Manager**.

| Node Pack | Issue | Fix |
|-----------|-------|-----|
| Comfyroll Studio (`ComfyUI_Comfyroll_CustomNodes`) | Hardcoded `/usr/share/fonts/truetype` | Patched to use bundled fonts |

**After installing these nodes:** Stop ComfyUI completely (Ctrl+C) and restart with `nix run` or `systemctl restart comfyui`. Manager's internal restart does not trigger the patching.

## Bundled Custom Nodes

The following custom nodes are bundled and automatically linked on first run:

To manage `custom_nodes/` yourself instead — through ComfyUI-Manager, git
clones, or `services.comfyui.customNodes` — set `COMFY_SKIP_BUNDLED_NODES=1`
(`services.comfyui.bundledCustomNodes = false` on NixOS). The third-party nodes
below are then left unlinked, and links from a previous run are removed.
Model Downloader stays linked either way: it is this project's own node and
provides the API endpoints below. Note that with the bundled set enabled the
launcher deletes any real directory in `custom_nodes/` whose name matches one
of these nodes.

### Model Downloader

A non-blocking async download node with WebSocket progress updates. Download models directly within ComfyUI without blocking the UI.

**API Endpoints:**

- `POST /api/download_model` - Start a download
- `GET /api/download_progress/{id}` - Check progress
- `GET /api/list_downloads` - List all downloads

### ComfyUI Impact Pack

[Impact Pack] (v8.28) - Detection, segmentation, and more. _License: GPL-3.0_

- **SAM (Segment Anything Model)** - Meta AI's segmentation models
- **SAM2** - Next-generation segmentation
- **Detection nodes** - Face detection, object detection
- **Masking tools** - Advanced mask manipulation

### rgthree-comfy

[rgthree-comfy] (v1.0.2607232129) - Quality of life nodes. _License: MIT_

- **Reroute nodes** - Better workflow organization
- **Context nodes** - Pass multiple values through a single connection
- **Power Lora Loader** - Advanced LoRA management
- **Bookmark nodes** - Quick navigation in large workflows

### ComfyUI-KJNodes

[KJNodes] - Utility nodes for advanced workflows. _License: GPL-3.0_

- **Batch processing** - Efficient batch image handling
- **Conditioning tools** - Advanced prompt manipulation
- **Image utilities** - Resize, crop, color matching
- **Mask operations** - Create and manipulate masks

### ComfyUI-GGUF

[ComfyUI-GGUF] - GGUF quantization support for native ComfyUI models. _License: Apache-2.0_

- **GGUF model loading** - Load quantized GGUF models directly in ComfyUI
- **Low VRAM support** - Run large models on GPUs with limited memory
- **Flux compatibility** - Optimized for transformer/DiT models like Flux
- **T5 quantization** - Load quantized T5 text encoders for additional VRAM savings

### ComfyUI-LTXVideo

[ComfyUI-LTXVideo] - LTX-Video support for ComfyUI. _License: Apache-2.0_

- **Video generation** - Generate videos with LTX-Video models
- **Frame conditioning** - Interpolation between given frames
- **Sequence conditioning** - Motion interpolation for video extension
- **Prompt enhancer** - Optimized prompts for best model performance

### ComfyUI-Florence2

[ComfyUI-Florence2] - Microsoft Florence2 vision-language model. _License: MIT_

- **Image captioning** - Generate detailed captions from images
- **Object detection** - Detect and locate objects in images
- **OCR** - Extract text from images
- **Visual QA** - Answer questions about image content

### ComfyUI_bitsandbytes_NF4

[ComfyUI_bitsandbytes_NF4] - NF4 quantization for Flux models. _License: AGPL-3.0_

- **NF4 checkpoint loading** - Load NF4 quantized Flux checkpoints
- **Memory efficiency** - Run Flux models with reduced VRAM usage
- **Flux Dev/Schnell support** - Compatible with both Flux variants

### x-flux-comfyui

[x-flux-comfyui] - XLabs Flux LoRA and ControlNet. _License: Apache-2.0_

- **Flux LoRA support** - Load and apply LoRA models for Flux
- **ControlNet integration** - Canny, Depth, HED ControlNets for Flux
- **IP Adapter** - Image-prompt adaptation for Flux
- **12GB VRAM support** - Optimized for consumer GPUs

### ComfyUI-MMAudio

[ComfyUI-MMAudio] - Synchronized audio generation from video. _License: MIT_

- **Video-to-audio** - Generate audio that matches video content
- **Text-to-audio** - Create audio from text descriptions
- **Multi-modal training** - Trained on audio-visual and audio-text data
- **High-quality output** - 44kHz audio generation

### PuLID_ComfyUI

[PuLID_ComfyUI] - PuLID face ID for identity preservation. _License: Apache-2.0_ | [Setup Guide](./docs/pulid-setup.md)

- **Face ID transfer** - Transfer identity from reference images
- **Fidelity control** - Adjust resemblance to reference
- **Style options** - Multiple projection methods available
- **Flux compatible** - Works with Flux models via PuLID-Flux

### ComfyUI-WanVideoWrapper

[ComfyUI-WanVideoWrapper] - WanVideo and related video models. _License: Apache-2.0_

- **WanVideo support** - Wrapper for WanVideo model family
- **SkyReels support** - Compatible with SkyReels models
- **Video generation** - Text-to-video and image-to-video
- **Story mode** - Generate coherent video sequences

All Python dependencies (segment-anything, sam2, scikit-image, opencv, color-matcher, gguf, diffusers, librosa, bitsandbytes, etc.) are pre-built and included in the Nix environment.

## Installation

### NixOS / nix-darwin Configuration (Recommended)

Add ComfyUI as a package in your system configuration:

```nix
# flake.nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    comfyui-nix.url = "github:utensils/comfyui-nix";
  };

  outputs = { nixpkgs, comfyui-nix, ... }: {
    # NixOS
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [{
        nixpkgs.overlays = [ comfyui-nix.overlays.default ];
        environment.systemPackages = [ pkgs.comfy-ui ];
        # Or for CUDA: pkgs.comfy-ui-cuda
        # Or for ROCm: pkgs.comfy-ui-rocm
        # Or for Intel XPU: pkgs.comfy-ui-xpu
      }];
    };

    # nix-darwin (macOS)
    darwinConfigurations.myhost = darwin.lib.darwinSystem {
      system = "aarch64-darwin";
      modules = [{
        nixpkgs.overlays = [ comfyui-nix.overlays.default ];
        environment.systemPackages = [ pkgs.comfy-ui ];
      }];
    };
  };
}
```

**Without overlay** (reference the package directly):

```nix
{ pkgs, inputs, ... }: {
  environment.systemPackages = [
    inputs.comfyui-nix.packages.${pkgs.stdenv.hostPlatform.system}.default  # CPU
    # inputs.comfyui-nix.packages.${pkgs.stdenv.hostPlatform.system}.cuda   # CUDA (Linux)
    # inputs.comfyui-nix.packages.${pkgs.stdenv.hostPlatform.system}.rocm   # ROCm (Linux)
    # inputs.comfyui-nix.packages.${pkgs.stdenv.hostPlatform.system}.xpu    # Intel XPU (Linux)
  ];
}
```

### Available Overlay Packages

The overlay provides these packages:

| Package              | Description                                          |
| -------------------- | ---------------------------------------------------- |
| `pkgs.comfy-ui`      | CPU + Apple Silicon (Metal) - use this for macOS     |
| `pkgs.comfy-ui-cuda` | NVIDIA GPUs (Linux x86_64 only, all architectures)   |
| `pkgs.comfy-ui-rocm` | AMD GPUs (Linux x86_64 only, `gfx1100`)              |
| `pkgs.comfy-ui-xpu`  | Intel GPUs (Linux x86_64 only, Arc + Core Ultra iGPU) |

> **Note:** On macOS with Apple Silicon, the base `comfy-ui` package automatically uses Metal for GPU acceleration. No separate CUDA package is needed.

### Profile Installation (Ad-hoc)

For quick testing without modifying your system configuration:

```bash
# CPU / Apple Silicon
nix profile add github:utensils/comfyui-nix

# CUDA (Linux/NVIDIA only)
nix profile add github:utensils/comfyui-nix#cuda

# ROCm (Linux/AMD only)
nix profile add github:utensils/comfyui-nix#rocm

# Intel XPU (Linux, Intel Arc / Core Ultra iGPU only)
nix profile add github:utensils/comfyui-nix#xpu
```

> **Note:** Profile installation is convenient for trying ComfyUI but isn't declarative. For reproducible setups, add the package to your NixOS/nix-darwin configuration instead.

## NixOS Module

```nix
{
  imports = [ comfyui-nix.nixosModules.default ];

  services.comfyui = {
    enable = true;
    gpuSupport = "cuda";  # Enable NVIDIA GPU acceleration (recommended for most users)
    # gpuSupport = "rocm";  # Enable AMD GPU acceleration
    # cudaCapabilities = [ "8.9" ];  # Optional: optimize system CUDA packages for RTX 40xx
    #   Note: Pre-built PyTorch wheels already include every supported GPU architecture
    enableManager = true;  # Enable the built-in ComfyUI Manager
    port = 8188;
    listenAddress = "127.0.0.1";  # Use "0.0.0.0" for network access
    dataDir = "/var/lib/comfyui";
    openFirewall = false;
    # extraArgs = [ "--lowvram" ];
    # environment = { };
  };
}
```

> **Note:** The module brings its own packages, so `nixpkgs.overlays` does not need
> `comfyui-nix.overlays.default` for the service to work. Add the overlay only if you also
> want `pkgs.comfy-ui*` available elsewhere in your configuration. Because the module never
> defines `nixpkgs.overlays` itself, it composes with `nixpkgs.nixosModules.readOnlyPkgs`
> (the one exception is `services.comfyui.cudaCapabilities`, which writes to
> `nixpkgs.config`; leave it unset under `readOnlyPkgs`).

> **Note:** nixpkgs ships its own `services.comfyui` module
> (`nixos/modules/services/misc/comfyui.nix`). Importing this module automatically disables
> the nixpkgs one, so the two no longer collide with
> `error: The option 'services.comfyui.enable' ... is already declared`. All
> `services.comfyui.*` options come from this flake. To use the nixpkgs service instead,
> simply do not import `comfyui-nix.nixosModules.default`.

### Module Options

| Option          | Default              | Description                                      |
| --------------- | -------------------- | ------------------------------------------------ |
| `enable`        | `false`              | Enable the ComfyUI service                       |
| `gpuSupport`    | `"none"`             | Enable NVIDIA or AMD GPU acceleration            |
| `cudaCapabilities` | `null`           | Optional CUDA compute capability list            |
| `enableManager` | `false`              | Enable the built-in ComfyUI Manager              |
| `port`          | `8188`               | Port for the web interface                       |
| `listenAddress` | `"127.0.0.1"`        | Listen address or list (e.g. `"0.0.0.0"`, `[ "127.0.0.1" "::1" ]`) |
| `dataDir`       | `"/var/lib/comfyui"` | Data directory for models, outputs, custom nodes |
| `user`          | `"comfyui"`          | User account to run ComfyUI under                |
| `group`         | `"comfyui"`          | Group to run ComfyUI under                       |
| `createUser`    | `true`               | Create the comfyui system user/group             |
| `openFirewall`  | `false`              | Open the port in the firewall                    |
| `extraArgs`     | `[]`                 | Additional CLI arguments                         |
| `environment`   | `{}`                 | Environment variables for the service            |
| `extraPythonPackages` | `null`          | Extra declarative Python dependencies             |
| `customNodes`   | `{}`                 | Declarative custom nodes (see below)             |
| `models`        | `[]`                 | Declarative pinned model files (see below)       |
| `bundledCustomNodes` | `true`          | Link the bundled custom nodes into `custom_nodes/` |
| `bundledTemplateInputs` | `true`       | Copy bundled workflow template inputs into `input/` (uses reflinks when supported) |
| `requiresMounts`| `[]`                 | Mount units to wait for before starting          |

`cudaCapabilities` maps to `nixpkgs.config.cudaCapabilities`, so setting it will
apply to other CUDA packages in the system configuration as well.

**Note:** When `dataDir` is under `/home/`, the dedicated `comfyui` user uses `ProtectHome = "tmpfs"` with `BindPaths = [ dataDir ]`, while custom users disable `ProtectHome` to preserve their `$HOME`.

### Using a Home Directory

To run ComfyUI with data in a user's home directory:

```nix
services.comfyui = {
  enable = true;
  gpuSupport = "cuda";
  dataDir = "/home/myuser/comfyui-data";
  user = "myuser";
  group = "users";
  createUser = false;  # Use existing user
  # If dataDir is on a separate mount (NFS, ZFS dataset, etc.):
  # requiresMounts = [ "home-myuser-comfyui\\x2ddata.mount" ];
};
```

### Declarative Models

Pin and symlink model files declaratively with `services.comfyui.models` (stale `/nix/store` links are cleaned automatically on restart without touching manually placed models; note that fetched files live in the world-readable `/nix/store`, so avoid embedding private tokens in `url`):

```nix
services.comfyui = {
  enable = true;
  models = [
    {
      name = "RealESRGAN_x4plus_anime_6B.pth";
      url = "https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.2.4/RealESRGAN_x4plus_anime_6B.pth";
      hash = "sha256-+HLYN9PJDtLgUie+1xGvVnGm/RyffX6RyRGmHxVemdo=";
      installPaths = "upscale_models"; # or a list, e.g. [ "upscale_models" ]
    }
  ];
};
```

### Declarative Custom Nodes

Install custom nodes reproducibly using `customNodes`:

```nix
services.comfyui = {
  enable = true;
  customNodes = {
    # Fetch from GitHub (pinned version)
    comfyui_controlnet_aux = pkgs.fetchFromGitHub {
      owner = "Fannovel16";
      repo = "comfyui_controlnet_aux";
      rev = "v1.0.0";
      hash = "sha256-...";  # nix-prefetch-github Fannovel16 comfyui_controlnet_aux --rev v1.0.0
    };
    # Local path (for development)
    my-node = /path/to/node;
  };
};
```

Nodes are symlinked at service start. This is the pure Nix approach - fully reproducible and version-pinned.

Pick names that do not collide with the [bundled nodes](#bundled-custom-nodes).
The launcher relinks those on every start, so an entry named after one of them
(`ComfyUI-Impact-Pack`, `ComfyUI-KJNodes`, ...) is overwritten before ComfyUI
reads it. To override a bundled node with your own pin, also set
`bundledCustomNodes = false`.

Custom nodes with additional Python dependencies can extend the selected
CPU/CUDA/ROCm/XPU runtime declaratively:

```nix
services.comfyui = {
  customNodes.ComfyUI-Usgromana = pkgs.fetchFromGitHub {
    owner = "DayMan84";
    repo = "ComfyUI-Usgromana";
    rev = "2.0.0";
    hash = "sha256-vzb0GX3hYpER4Xqmc7bkbx5AiMDgWRyIcLapJefD71Q=";
  };

  extraPythonPackages = ps: with ps; [
    bcrypt
    pyjwt
    bleach
  ];
};
```

`extraPythonPackages` uses the same overridden Python package set as ComfyUI,
so GPU-specific packages such as Torch are not replaced by dependencies from a
separate environment. Requirements files are not installed automatically: list
each required nixpkgs package explicitly so the result remains reproducible.
The option cannot be combined with a custom `services.comfyui.package`; include
the dependencies directly when supplying a fully custom package.

Declarative node sources are read-only. Nodes that write databases, logs, or
configuration beneath their own source directory must support a separate
writable data directory or be patched accordingly. Usgromana 2.0.0 writes state
beneath its extension directory, so its Python dependencies can be declared as
above, but the node still needs writable-state handling before it is suitable
for a fully declarative deployment.

### Using a ComfyUI Fork

ComfyUI's upstream source is declared as the `comfyui` flake input (`flake = false`), so you can point at any fork, PR branch, or commit without forking this repository or computing hashes:

```bash
# Run directly from a fork or branch
nix run github:utensils/comfyui-nix#cuda --override-input comfyui github:<owner>/ComfyUI/<branch-or-rev>
```

In a NixOS or downstream flake:

```nix
{
  inputs = {
    comfyui-fork = {
      url = "github:<owner>/ComfyUI/<branch-or-rev>";
      flake = false;
    };
    comfyui-nix = {
      url = "github:utensils/comfyui-nix";
      inputs.comfyui.follows = "comfyui-fork";
    };
  };
}
```

All packages, apps, overlays, and `services.comfyui` automatically build against the overridden `comfyui` input while reusing the cached Python/PyTorch environment.

If you need to override the source per-package or adjust the applied patches (for example, if a fork diverges from `nix/patches/comfyui-cpu-fallback.patch`), use `withComfyuiSrc`:

```nix
# Keep default patches
comfyui-nix.packages.${system}.cuda.withComfyuiSrc inputs.comfyui-fork

# Or override patches (e.g. disable default patches; `src` may be omitted when using `inputs.comfyui.follows`)
comfyui-nix.packages.${system}.cuda.withComfyuiSrc {
  src = inputs.comfyui-fork;
  patches = [ ];
}
```

When setting a custom `services.comfyui.package = ...withComfyuiSrc ...`, chain `.withExtraPythonPackages` on `services.comfyui.package` directly (or override `inputs.comfyui.follows` instead if you want to keep using `services.comfyui.extraPythonPackages`).

## Docker / Podman

Pre-built images on GitHub Container Registry:

**Docker:**

```bash
# CPU (multi-arch: amd64 + arm64)
docker run -p 8188:8188 -v "$PWD/data:/data" ghcr.io/utensils/comfyui-nix:latest

# CUDA (x86_64 only, requires nvidia-container-toolkit)
# Supports Turing, Ampere, Ada, Hopper, and Blackwell
docker run --gpus all -p 8188:8188 -v "$PWD/data:/data" ghcr.io/utensils/comfyui-nix:latest-cuda

# ROCm (x86_64 only)
# Supports `gfx1100` (and possibly others)
docker run --gpus all -p 8188:8188 -v "$PWD/data:/data" ghcr.io/utensils/comfyui-nix:latest-rocm

# Intel XPU (x86_64 only)
# Arc A/B + Core Ultra iGPUs (Meteor Lake+). Host needs i915 or xe kernel driver.
docker run --device /dev/dri -p 8188:8188 -v "$PWD/data:/data" ghcr.io/utensils/comfyui-nix:latest-xpu
```

**Podman:**

```bash
# CPU
podman run -p 8188:8188 -v "$PWD/data:/data:Z" ghcr.io/utensils/comfyui-nix:latest

# CUDA (requires nvidia-container-toolkit and CDI configured)
podman run --device nvidia.com/gpu=all -p 8188:8188 -v "$PWD/data:/data:Z" ghcr.io/utensils/comfyui-nix:latest-cuda

# ROCm
podman run --device /dev/kfd --device /dev/dri -p 8188:8188 -v "$PWD/data:/data:rw" -v "/etc/passwd:/etc/passwd:ro" ghcr.io/utensils/comfyui-nix:latest-rocm

# Intel XPU (host must have i915 or xe kernel driver + firmware)
podman run --device /dev/dri -p 8188:8188 -v "$PWD/data:/data:Z" ghcr.io/utensils/comfyui-nix:latest-xpu

```

**Passing additional arguments:**

When passing custom arguments, include `--listen 0.0.0.0` to maintain network access:

```bash
# Docker with manager enabled
docker run --gpus all -p 8188:8188 -v "$PWD/data:/data" \
  ghcr.io/utensils/comfyui-nix:latest-cuda --listen 0.0.0.0 --enable-manager

# Podman with manager enabled
podman run --device nvidia.com/gpu=all -p 8188:8188 -v "$PWD/data:/data:Z" \
  ghcr.io/utensils/comfyui-nix:latest-cuda --listen 0.0.0.0 --enable-manager

# Podman and ROCm with manager enabled and some recommended settings
podman run \
  --device /dev/kfd \
  --device /dev/dri \
  -p 8188:8188 \
  -v "$PWD/data:/data:rw" \
  -v "/etc/passwd:/etc/passwd:ro" \
  ghcr.io/utensils/comfyui-nix:latest-rocm \
  --listen 0.0.0.0 \
  --enable-manager \
  --disable-xformers \
  --use-pytorch-cross-attention
```

**Build locally:**

```bash
nix build .#dockerImage      # CPU
nix build .#dockerImageCuda  # CUDA
nix build .#dockerImageRocm  # ROCm
nix build .#dockerImageXpu   # Intel XPU

# Load into Docker/Podman
docker load < result
podman load < result
```

**Build locally and load in a single step:**

```bash
# builds image and loads into docker
nix run .#buildDocker      # CPU
nix run .#buildDockerCuda  # CUDA
nix run .#buildDockerRocm  # ROCm
nix run .#buildDockerXpu   # Intel XPU
```

**Note:** Docker/Podman on macOS runs CPU-only. For GPU acceleration on Apple Silicon, use `nix run` directly.

## Development

```bash
nix develop              # Dev shell with Python 3.13, ruff, pyright
nix flake check          # Run all checks (build, lint, type-check, nixfmt)
nix run .#update         # Check for ComfyUI updates
```


## Data Structure

```
<data-directory>/
├── models/        # checkpoints, loras, vae, controlnet, etc.
├── output/        # Generated images
├── input/         # Input files
├── user/          # Workflows, settings, manager config
├── custom_nodes/  # Extensions (bundled nodes auto-linked)
├── fonts/         # Bundled fonts for nodes requiring system fonts
├── .venv/         # PEP 405 venv for Manager package installs
├── .cache/        # Redirected caches (torch hub, HuggingFace, facexlib)
└── temp/
```

ComfyUI runs from the Nix store; only user data lives in your data directory.

## Binary Cache

The binary cache speeds up builds by downloading pre-built packages instead of compiling from source.

**Quick setup (recommended):**

```bash
# Install cachix if you don't have it
nix-env -iA cachix -f https://cachix.org/api/v1/install

# Add the ComfyUI cache
cachix use comfyui

# For CUDA builds, add the nix-community cache (has CUDA packages)
cachix use nix-community
```

**Manual NixOS configuration:**

```nix
{
  nix.settings = {
    substituters = [
      "https://cache.nixos.org"
      "https://comfyui.cachix.org"
      "https://nix-community.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "comfyui.cachix.org-1:33mf9VzoIjzVbp0zwj+fT51HG0y31ZTK3nzYZAX0rec="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
  };
}
```

**Non-NixOS systems** (`~/.config/nix/nix.conf`):

```
substituters = https://cache.nixos.org https://comfyui.cachix.org https://nix-community.cachix.org
trusted-public-keys = cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= comfyui.cachix.org-1:33mf9VzoIjzVbp0zwj+fT51HG0y31ZTK3nzYZAX0rec= nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs=
```

The flake automatically configures these caches, but your Nix daemon must trust them. If you see packages building from source instead of downloading, check that your keys match exactly.

## License

MIT (this flake). ComfyUI is GPL-3.0.

<!-- Link references -->

[ComfyUI]: https://github.com/Comfy-Org/ComfyUI
[ComfyUI Manager]: https://github.com/Comfy-Org/ComfyUI-Manager
[Impact Pack]: https://github.com/ltdrdata/ComfyUI-Impact-Pack
[rgthree-comfy]: https://github.com/rgthree/rgthree-comfy
[KJNodes]: https://github.com/kijai/ComfyUI-KJNodes
[ComfyUI-GGUF]: https://github.com/city96/ComfyUI-GGUF
[ComfyUI-LTXVideo]: https://github.com/Lightricks/ComfyUI-LTXVideo
[ComfyUI-Florence2]: https://github.com/kijai/ComfyUI-Florence2
[ComfyUI_bitsandbytes_NF4]: https://github.com/comfyanonymous/ComfyUI_bitsandbytes_NF4
[x-flux-comfyui]: https://github.com/XLabs-AI/x-flux-comfyui
[ComfyUI-MMAudio]: https://github.com/kijai/ComfyUI-MMAudio
[PuLID_ComfyUI]: https://github.com/cubiq/PuLID_ComfyUI
[ComfyUI-WanVideoWrapper]: https://github.com/kijai/ComfyUI-WanVideoWrapper

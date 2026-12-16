# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## IMPORTANT WORKFLOW RULES

**ALWAYS run `git add` after making file changes!** The Nix flake requires this for proper operation.
**NEVER commit changes unless explicitly requested by the user.**

## Build/Run Commands

- **Run application**: `nix run` (default)
- **Run with browser**: `nix run -- --open` (automatically opens browser)
- **Run with CUDA**: `nix run .#cuda` (Linux/NVIDIA only, uses pre-built PyTorch CUDA wheels)
- **Run with ROCm**: `nix run .#rocm` (Linux/AMD only, uses pre-built PyTorch ROCm 7.1 wheels)
- **Run with Intel XPU**: `nix run .#xpu` (Linux/Intel only, uses pre-built PyTorch XPU wheels — oneAPI/SYCL, no IPEX)
- **Run with custom port**: `nix run -- --port=8080`
- **Run with network access**: `nix run -- --listen 0.0.0.0`
- **Run with debug logging**: `nix run -- --debug` or `nix run -- --verbose`
- **Build with Nix**: `nix build`
- **Check for updates**: `nix run .#update` (shows latest ComfyUI version and update instructions)
- **Develop with Nix**: `nix develop` (provides ruff, pyright, nixfmt, shellcheck)

### Docker Commands

- **Build Docker image**: `nix run .#buildDocker` (creates `comfy-ui:latest`)
- **Build CUDA Docker**: `nix run .#buildDockerCuda` (creates `comfy-ui:cuda`)
- **Build ROCm Docker**: `nix run .#buildDockerRocm` (creates `comfy-ui:rocm`)
- **Build XPU Docker**: `nix run .#buildDockerXpu` (creates `comfy-ui:xpu`)
- **Cross-build Linux images from macOS**: `nix run .#buildDockerLinux`, `nix run .#buildDockerLinuxCuda`, `nix run .#buildDockerLinuxRocm`, `nix run .#buildDockerLinuxXpu`, `nix run .#buildDockerLinuxArm64`
- **Pull pre-built**: `docker pull ghcr.io/utensils/comfyui-nix:latest` (or `:latest-cuda`, `:latest-rocm`, `:latest-xpu`)
- **Run container**: `docker run -p 8188:8188 -v $PWD/data:/data comfy-ui:latest`
- **Run CUDA container**: `docker run --gpus all -p 8188:8188 -v $PWD/data:/data comfy-ui:cuda`
- **Run ROCm container**: `docker run --device /dev/kfd --device /dev/dri -p 8188:8188 -v $PWD/data:/data comfy-ui:rocm`
- **Run XPU container**: `docker run --device /dev/dri -p 8188:8188 -v $PWD/data:/data comfy-ui:xpu`

## Linting and Code Quality

- **Run all checks**: `nix flake check` — this is the quality gate (there are no unit tests)
- **Individual checks run by `nix flake check`**:
  - `ruff-check`: Lint Python with ruff (`ruff check --no-cache src/`)
  - `pyright-check`: Type-check Python with pyright
  - `nixfmt`: Verify Nix formatting (nixfmt-rfc-style)
  - `shellcheck`: Lint shell scripts in `scripts/`
  - `package`: Full build of the default package
  - `wheel-pins`: Every interpreter-specific wheel pin in `nix/versions.nix` has a hash for the selected Python (evaluation only)
- **Manual linting in dev shell** (`nix develop`):
  - `ruff check src/` — lint Python (or `ruff check src/path/to/file.py` for a single file)
  - `ruff format src/` — format Python (or `ruff format src/path/to/file.py`)
  - `pyright src/` — type-check Python (or `pyright src/path/to/file.py`)
  - `shellcheck scripts/*.sh` — lint shell scripts (or `shellcheck scripts/path/to/script.sh`)
  - `nix fmt` — format Nix files

## Version Management

- Current ComfyUI version: read `comfyui.version` in `nix/versions.nix` — that file is the single source of truth; do not restate the version here (it drifts)
- To update ComfyUI: update `inputs.comfyui.url` in `flake.nix`, run `nix flake lock --update-input comfyui`, and update `comfyui.version` and `comfyui.releaseDate` in `nix/versions.nix`
- Vendored wheels (spandrel, frontend, docs, etc.) also pinned in `nix/versions.nix`
- Template input files: auto-generated in `nix/template-inputs.nix`
  - Update with: `./scripts/update-template-inputs.sh && git add nix/template-inputs.nix`
- Python version: 3.13 on Linux, 3.12 on macOS (torch 2.5.1 has no cp313 macOS wheel) — selected in `nix/python.nix`
- PyTorch: macOS uses pre-built wheels (2.5.1, pinned to work around MPS bugs on macOS 26); CUDA uses pre-built wheels from pytorch.org (cu130); ROCm uses pre-built wheels from pytorch.org (rocm7.1); Intel XPU uses pre-built wheels from pytorch.org (xpu, oneAPI/SYCL — no IPEX); Linux CPU uses nixpkgs

## Project Architecture

### Directory Structure

- **src/custom_nodes/**: Bundled custom node extensions (`model_downloader`)
- **nix/**: Flake modules and helpers
  - **versions.nix**: All version pins (ComfyUI, vendored wheels, custom nodes, PyTorch wheels)
  - **packages.nix**: Package definitions and the inline launcher script (`writeShellApplication`)
  - **python-overrides.nix**: Python package overrides (platform-specific PyTorch, dependency fixes)
  - **vendored-packages.nix**: Wheel-based packages (spandrel, frontend, docs, etc.) built from pins in `versions.nix`
  - **template-inputs.nix**: Pre-fetched template input files (auto-generated, do not edit manually)
  - **apps.nix**: Flake app definitions (run, update, Docker build commands)
  - **docker.nix**: Layered Docker image streamers (`streamLayeredImage`, `maxLayers = 100`)
  - **checks.nix**: CI check definitions (ruff, pyright, nixfmt, shellcheck)
  - **custom-nodes.nix**: Bundled custom node package definitions
  - **patches/**: Build-time `.patch` files applied to upstream ComfyUI source
  - **modules/comfyui.nix**: NixOS service module with declarative custom nodes
  - **lib/custom-nodes.nix**: Helper functions for custom node management
- **scripts/**: Maintenance scripts (update-template-inputs.sh, push-to-cachix.sh, download-pulid-models.sh)

### GPU Support Architecture

The `gpuSupport` parameter is a string enum (`"none"`, `"cuda"`, `"rocm"`, `"xpu"`) that flows through the entire build:

`flake.nix` → `packages.nix` / `python-overrides.nix` / `docker.nix` / `apps.nix` / `modules/comfyui.nix`

Each module branches on this value to select platform-specific PyTorch wheels, runtime libraries, environment variables, and launcher behavior. When adding a new GPU backend, every file in this chain needs updates.

**XPU-specific notes** (Intel oneAPI / SYCL):

- Wheel channel: `https://download.pytorch.org/whl/xpu` — `torch 2.10.0+xpu`, `torchvision 0.25.0+xpu`, `torchaudio 2.10.0+xpu` (cp313, Linux x86_64 only)
- No IPEX required — ComfyUI uses `torch.xpu.is_available()` auto-detection
- Host must provide Level Zero loader + Intel compute-runtime at runtime. The launcher prefers `/run/opengl-driver/lib` (NixOS `hardware.graphics.extraPackages`) and falls back to Nix-bundled `pkgs.level-zero` + `pkgs.intel-compute-runtime` + `pkgs.ocl-icd` for non-NixOS Linux
- Runtime env vars set by launcher: `SYCL_CACHE_PERSISTENT=1`, `SYCL_CACHE_DIR=<data-dir>/.cache/libsycl_cache`. Opt-in: `COMFY_ENABLE_XPU_FP64_EMULATION=1` enables `OverrideDefaultFP64Settings` + `IGC_EnableDPEmulation` for iGPUs without native FP64
- Gated on `stdenv.isLinux && stdenv.hostPlatform.isx86_64` in every module (aarch64 support does not exist upstream)
- XPU support is untested on real hardware by maintainers — issue triage requires the reporter's hardware details (GPU model, kernel version, `clinfo`/`sycl-ls` output)

### Key Components

**Launcher Script** (`nix/packages.nix` — defined inline via `writeShellApplication`):
The launcher does significant work beyond just starting ComfyUI:

- Creates data directory structure and subdirectories on first run
- Symlinks bundled custom nodes and copies template input files (via `cp --reflink=auto`, tracked in `input/.comfy-template-inputs`) into the data directory
- Sets up a PEP 405 venv at `<data-dir>/.venv` for ComfyUI-Manager package installs
- Writes `sitecustomize.py` to control Nix vs venv package precedence
- Patches custom nodes that have hardcoded paths (fonts, read-only store workarounds)
- Removes Linux-only nodes on macOS (e.g., bitsandbytes_NF4)
- Creates default ComfyUI-Manager config at `<data-dir>/user/__manager/config.ini`
- Increases file descriptor limit to 10240 (macOS default is 256, too low for Manager)
- Redirects model/cache paths via environment variables to keep data directory organized
- Runs ComfyUI from the Nix store with `--base-directory` and `--front-end-root`

**Environment variables set by launcher** (important for debugging):

- `COMFYUI_BASE_DIR`, `COMFYUI_MODEL_PATH` — prevent custom nodes from writing to Nix store
- `TORCH_HOME`, `HF_HOME`, `FACEXLIB_MODELPATH`, `TORCHINDUCTOR_CACHE_DIR` — redirect cache/model downloads into data dir (`TORCHINDUCTOR_CACHE_DIR` also avoids torch's `getpass.getuser()` fallback, which crashes in containers with no passwd entry)
- `VIRTUAL_ENV` — PEP 405 venv (`.venv/bin/python`, `include-system-site-packages = true`) so Manager `pip` installs reuse Nix packages and write only missing deps into `.venv`
- `COMFY_VENV_PRECEDENCE` — set to `prefer-venv` to let venv packages override Nix packages (default: Nix takes precedence)
- `LD_LIBRARY_PATH` (Linux) / `DYLD_LIBRARY_PATH` (macOS) — set automatically for system libraries
- `SYCL_CACHE_PERSISTENT`, `SYCL_CACHE_DIR` — set on XPU builds to cache JIT kernels under `<data-dir>/.cache/libsycl_cache`
- `COMFY_SKIP_TEMPLATE_INPUTS` — opt-in env var (`=1`) to skip placing bundled template input files into `input/` (also controlled via `services.comfyui.bundledTemplateInputs = false`)
- `COMFY_ENABLE_XPU_FP64_EMULATION` — opt-in env var (user-provided); when `=1`, launcher sets `OverrideDefaultFP64Settings=1` + `IGC_EnableDPEmulation=1` for iGPUs without native FP64

**Model Downloader** (`src/custom_nodes/model_downloader/`):
Non-blocking async download system using aiohttp with WebSocket progress updates.

- API endpoints: `POST /api/download_model`, `GET /api/download_progress/{id}`, `GET /api/list_downloads`
- Supports HuggingFace auth headers for gated models

**Template Input Files**: Pre-fetched at Nix build time with pinned hashes, symlinked to user's input directory on startup. Update with `./scripts/update-template-inputs.sh`.

### Data Persistence Structure

All data stored in the configurable base directory:

- **Linux**: `~/.config/comfy-ui/` (XDG)
- **macOS**: `~/Library/Application Support/comfy-ui/`

```text
models/        - Model files (checkpoints, loras, vae, controlnet, embeddings, etc.)
output/        - Generated images and outputs
input/         - Input files for processing
user/          - User configuration, workflows, Manager config
custom_nodes/  - Custom node installations (bundled nodes auto-linked here)
temp/          - Temporary files
fonts/         - Bundled fonts for nodes requiring system fonts
.venv/         - PEP 405 venv for ComfyUI-Manager package installs
.cache/        - Redirected caches (torch hub, HuggingFace, facexlib)
```

### Platform-Specific Notes

- macOS: PyTorch pinned to 2.5.1 to work around MPS bugs on macOS 26 (Tahoe); browser opens via `/usr/bin/open`
- CUDA: Pre-built wheels from pytorch.org with CUDA 13.0 runtime supplied by nixpkgs (no separate toolkit needed); supports Turing through Blackwell and requires NVIDIA driver 580 or newer
- ROCm: Pre-built wheels from pytorch.org with ROCm 7.1 runtime bundled; tested on gfx1100 (7900 XTX); `/run/opengl-driver/lib` provides AMD drivers on NixOS
- Intel XPU: Pre-built wheels from pytorch.org (oneAPI / SYCL, no IPEX); supports Arc A/B series + Core Ultra iGPUs (Meteor Lake+); untested on maintainer hardware — treat external user reports as authoritative; `/run/opengl-driver/lib` preferred, Nix-bundled `level-zero`/`intel-compute-runtime` as non-NixOS fallback
- Linux CPU: Uses nixpkgs PyTorch; browser opens via `xdg-open`
- Cross-platform Docker builds work from any system via `nix run .#buildDockerLinux` etc.

## CI/CD and Automation

### GitHub Actions Workflows

**Docker Image Publishing** (`.github/workflows/build.yml`):

- Triggers: push to main, version tags (v*), pull requests
- CPU images: multi-arch (amd64 + arm64 via QEMU)
- CUDA images: x86_64 only
- ROCm images: x86_64 only
- Published to `ghcr.io/utensils/comfyui-nix` (`:latest`, `:latest-cuda`, `:X.Y.Z`)

**Claude Code Integration** (`.github/workflows/claude.yml`, `.github/workflows/claude-code-review.yml`):

- AI-assisted code review and issue responses via @claude mentions

### Required Secrets

- `CLAUDE_CODE_OAUTH_TOKEN`: Claude Code GitHub integration
- `CACHIX_AUTH_TOKEN`: Publishing to Cachix binary cache
- `GITHUB_TOKEN`: Automatically provided for registry access

## Code Style Guidelines

### Python

- Formatted with `ruff format`; 100-char line length, 4-space indentation, double quotes, trailing commas
- Imports: stdlib first, third-party second, local last (ruff enforces isort ordering); unused imports allowed in `__init__.py` only; star imports allowed only under `src/custom_nodes/**`
- Naming: `snake_case` for functions/variables, `PascalCase` for classes, `UPPER_SNAKE_CASE` for constants
- Use specific exceptions with `raise ... from err`; avoid bare `except:`; configure loggers at module level; `print` is acceptable (ComfyUI convention, ruff ignores `T20`)
- Type hints: `basic` pyright mode; add hints to public APIs; prefer `typing` generics (`Iterable`, `Mapping`, `Sequence`) over concrete types; use `from __future__ import annotations` when it improves readability
- Google-style docstrings for public functions/classes when behavior is non-obvious
- `os.path` is acceptable; `pathlib.Path` only when it improves clarity
- Prefer small functions, early returns, comprehensions when readable
- For custom nodes: follow ComfyUI conventions with `__init__.py` and `setup_js_api` for API routes; frontend JS in `js/` directory

### Ruff and Pyright Config Notes

- Ruff ignores `T20` (print statements) and `G004` (f-strings in logging); `max-complexity = 15` (McCabe)
- Pyright uses `basic` type checking; lenient on missing imports (warn, not fail); uses `typings/` as stub path

### Nix

- Format with `nix fmt` (nixfmt-rfc-style)
- Keep attrsets aligned; avoid reformatting unrelated sections
- Use `writeShellApplication` for shell scripts (provides shellcheck validation)
- Pin all external dependencies with hashes in `nix/versions.nix`

### Shell

- All scripts must pass `shellcheck`
- Prefer `set -euo pipefail` for new scripts
- Keep scripts small and focused; add new helpers in `scripts/`

### Commits

- Use conventional prefixes: `feat:`, `fix:`, `docs:`, `ci:`, `refactor:`, `chore:`, etc.
- Keep commit messages short and specific to the change

### NixOS Module: Declarative Custom Nodes

The NixOS module supports declarative custom node management via `services.comfyui.customNodes`:

```nix
services.comfyui = {
  enable = true;
  customNodes = {
    ComfyUI-Impact-Pack = pkgs.fetchFromGitHub {
      owner = "ltdrdata";
      repo = "ComfyUI-Impact-Pack";
      rev = "v1.0.0";
      hash = "sha256-...";
    };
  };
};
```

Nodes are symlinked at service start. Fully reproducible and version-pinned.

## Binary Cache (Cachix)

Speed up builds with the public Cachix cache:

```bash
cachix use comfyui
```

Automatically configured in the flake's `nixConfig`. CI publishes artifacts on main branch pushes.

"""Custom node for downloading models in ComfyUI."""

from __future__ import annotations

import importlib.util
import logging
import os
import sys
from typing import Any

logger = logging.getLogger("model_downloader")

NODE_CLASS_MAPPINGS: dict[str, type[Any]] = {}
NODE_DISPLAY_NAME_MAPPINGS: dict[str, str] = {}

_CURRENT_DIR = os.path.dirname(os.path.realpath(__file__))
WEB_DIRECTORY = os.path.join(_CURRENT_DIR, "js")
if not os.path.exists(WEB_DIRECTORY):
    os.makedirs(WEB_DIRECTORY, exist_ok=True)
if _CURRENT_DIR not in sys.path:
    sys.path.insert(0, _CURRENT_DIR)

_patch: Any = None
try:
    _spec = importlib.util.spec_from_file_location(
        "model_downloader_patch", os.path.join(_CURRENT_DIR, "model_downloader_patch.py")
    )
    if _spec is None or _spec.loader is None:
        msg = "Failed to load model_downloader_patch module"
        raise ImportError(msg)
    _patch = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(_patch)
except ImportError:
    logger.exception("Error importing model_downloader_patch")


def _delegate(attr: str):
    async def _handler(request: Any) -> Any:
        if _patch is not None:
            return await getattr(_patch, attr)(request)
        from aiohttp import web

        return web.json_response({"success": False, "error": "Model downloader not available"})

    _handler.__name__ = attr
    return _handler


download_model = _delegate("download_model")
get_download_progress = _delegate("get_download_progress")
list_downloads = _delegate("list_downloads")
resolve_folder = _delegate("resolve_folder")
list_folders = _delegate("list_folders")

_ROUTES = (
    ("POST", "/model-downloader/download", "/model-downloader/download", download_model),
    (
        "GET",
        "/model-downloader/progress/",
        "/model-downloader/progress/{download_id}",
        get_download_progress,
    ),
    ("GET", "/model-downloader/downloads", "/model-downloader/downloads", list_downloads),
    (
        "GET",
        "/model-downloader/resolve-folder/",
        "/model-downloader/resolve-folder/{filename}",
        resolve_folder,
    ),
    ("GET", "/model-downloader/folders", "/model-downloader/folders", list_folders),
)


def setup_js_api(app: Any, *args: Any, **kwargs: Any) -> Any:
    """Register model downloader API routes on the aiohttp app."""
    existing = " ".join(str(r) for r in app.router.routes())
    for method, pattern, path, handler in _ROUTES:
        if pattern not in existing:
            app.router.add_route(method, path, handler)
    return app


try:
    from server import PromptServer  # type: ignore[import-not-found]

    if getattr(PromptServer, "instance", None) is not None and hasattr(
        PromptServer.instance, "app"
    ):
        setup_js_api(PromptServer.instance.app)
except (ImportError, AttributeError):
    logger.debug("PromptServer not available, will register via setup_js_api")

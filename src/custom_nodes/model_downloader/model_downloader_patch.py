"""Model downloader patch for ComfyUI."""

from __future__ import annotations

import asyncio
import json
import logging
import os
import time
from http import HTTPStatus
from pathlib import Path
from typing import TYPE_CHECKING, Any
from urllib.parse import urlparse

import aiohttp
import folder_paths  # type: ignore[import-not-found]
from aiohttp import ClientSession, ClientTimeout, web
from server import PromptServer  # type: ignore[import-not-found]

_CLIENT_ERROR: type[BaseException] = getattr(aiohttp, "ClientError", OSError)

if TYPE_CHECKING:
    from aiohttp import ClientResponse

logging.basicConfig(
    level=logging.INFO, format="%(asctime)s - %(name)s - %(levelname)s - %(message)s"
)
logger = logging.getLogger("model_downloader")

DownloadData = dict[str, Any]
active_downloads: dict[str, DownloadData] = {}


def _get_hf_token() -> str | None:
    """Best-effort Hugging Face token lookup from env or cache files (never logged)."""
    for key in ("HF_TOKEN", "HUGGINGFACE_HUB_TOKEN", "HUGGINGFACE_TOKEN"):
        if val := os.getenv(key):
            return val.strip()

    candidates: list[Path] = []
    if hf_home := os.getenv("HF_HOME"):
        candidates.extend((Path(hf_home) / "token", Path(hf_home) / "stored_tokens"))
    home = Path.home()
    candidates.extend(
        (
            home / ".cache" / "huggingface" / "token",
            home / ".cache" / "huggingface" / "stored_tokens",
            home / ".huggingface" / "token",
        )
    )

    for path in candidates:
        try:
            if not path.is_file() or not (text := path.read_text(encoding="utf-8").strip()):
                continue
            if path.name == "stored_tokens":
                data = json.loads(text)
                if isinstance(data, dict):
                    for entry in data.values():
                        if isinstance(entry, dict) and entry.get("token"):
                            return str(entry["token"]).strip()
            else:
                return text.splitlines()[-1].strip()
        except Exception:
            continue
    return None


def _auth_headers_for_url(url: str) -> dict[str, str]:
    """Return Bearer auth headers for HTTPS Hugging Face URLs when a token is available."""
    try:
        parsed = urlparse(url)
        scheme, host = (parsed.scheme or "").lower(), (parsed.hostname or "").lower()
    except Exception:
        return {}
    if (
        scheme == "https"
        and (host in ("huggingface.co", "hf.co") or host.endswith((".huggingface.co", ".hf.co")))
        and (token := _get_hf_token())
    ):
        return {"Authorization": f"Bearer {token}"}
    return {}


def _find_writable_path(folder_paths_list: list[str], filename: str) -> str | None:
    """Return full path inside the first writable (or creatable) directory."""
    for directory in folder_paths_list:
        if os.path.isdir(directory) and os.access(directory, os.W_OK):
            return os.path.join(directory, filename)
    for directory in folder_paths_list:
        if os.path.isdir(directory):
            continue
        try:
            os.makedirs(directory, exist_ok=True)
            if os.access(directory, os.W_OK):
                return os.path.join(directory, filename)
        except OSError:
            continue
    return None


async def _parse_request_data(request: web.Request) -> dict[str, Any]:
    """Parse JSON, form, query, or plain-text request payloads without logging secrets."""
    content_type = request.headers.get("Content-Type", "")
    if "application/json" in content_type:
        return await request.json()
    if "application/x-www-form-urlencoded" in content_type:
        return dict(await request.post())
    body = await request.text()
    data: dict[str, Any] = dict(request.query) if request.query else {}
    if not data and body:
        try:
            data = json.loads(body)
        except json.JSONDecodeError:
            for param in body.split("&"):
                if "=" in param:
                    k, v = param.split("=", 1)
                    data[k] = v
    return data


def _is_safe_filename(filename: str) -> bool:
    return (
        bool(filename)
        and filename not in (".", "..")
        and "/" not in filename
        and "\\" not in filename
        and os.path.basename(filename) == filename
    )


async def download_model(request: web.Request) -> web.Response:
    """Queue a non-blocking background model download and return immediately."""
    try:
        data = await _parse_request_data(request)
        url, folder, filename = data.get("url"), data.get("folder"), data.get("filename")
        if not url or not folder or not filename:
            return web.json_response({"success": False, "error": "Missing required parameters"})
        if not _is_safe_filename(str(filename)):
            return web.json_response({"success": False, "error": f"Invalid filename: {filename}"})

        try:
            paths = folder_paths.get_folder_paths(folder)
        except KeyError:
            paths = []
        full_path = _find_writable_path(paths, filename) if paths else None
        if not paths or full_path is None:
            err = (
                f"Invalid folder: {folder}"
                if not paths
                else f"No writable directory for folder: {folder}"
            )
            return web.json_response({"success": False, "error": err})

        download_id = f"{folder}_{filename}_{int(time.time())}"
        active_downloads[download_id] = {
            "url": url,
            "folder": folder,
            "filename": filename,
            "path": full_path,
            "total_size": 0,
            "downloaded": 0,
            "percent": 0,
            "status": "downloading",
            "error": None,
            "start_time": time.time(),
            "download_id": download_id,
        }
        PromptServer.instance.loop.create_task(_start_download(download_id, url, full_path))
        return web.json_response(
            {
                "success": True,
                "download_id": download_id,
                "status": "queued",
                "message": "Download has been queued and will start automatically",
            }
        )
    except json.JSONDecodeError:
        return web.json_response({"success": False, "error": "Invalid JSON"})
    except (KeyError, TypeError) as err:
        return web.json_response({"success": False, "error": str(err)})


async def _start_download(download_id: str, url: str, full_path: str) -> None:
    try:
        await download_file(download_id, url, full_path)
    except (OSError, TimeoutError) as err:
        logger.exception("Error in start_download")
        if dl := active_downloads.get(download_id):
            dl["status"], dl["error"] = "error", str(err)
            await send_download_update(download_id)


async def download_file(download_id: str, url: str, full_path: str) -> None:
    """Background task to fetch a file via aiohttp with skip-if-exists and WS progress."""
    try:
        headers = _auth_headers_for_url(url)
        timeout = ClientTimeout(total=None, connect=30, sock_connect=30, sock_read=30)
        async with ClientSession(timeout=timeout) as session:
            await _fetch_content_length(session, download_id, url, headers=headers)
            remote_size = active_downloads.get(download_id, {}).get("total_size", 0)
            prepared_path = await _prepare_download_path(download_id, full_path, remote_size)
            if prepared_path is not None:
                await _download_with_progress(
                    session, download_id, url, prepared_path, headers=headers
                )
        await asyncio.sleep(60)
        active_downloads.pop(download_id, None)
    except (OSError, TimeoutError, _CLIENT_ERROR):
        logger.exception("Error downloading file")
        if dl := active_downloads.get(download_id):
            dl.update(status="error", error="Download failed", end_time=time.time())
            await send_download_update(download_id)


async def _prepare_download_path(download_id: str, full_path: str, remote_size: int) -> str | None:
    """Ensure parent dir exists; skip if existing file matches remote_size, else rename."""
    try:
        target_dir = os.path.dirname(full_path)
        os.makedirs(target_dir, exist_ok=True)
        if os.path.exists(full_path):
            local_size = os.path.getsize(full_path)
            if remote_size > 0 and local_size == remote_size:
                if dl := active_downloads.get(download_id):
                    dl.update(
                        status="skipped",
                        total_size=local_size,
                        downloaded=local_size,
                        percent=100,
                        end_time=time.time(),
                    )
                    await send_download_update(download_id)
                return None
            stem, ext = os.path.splitext(os.path.basename(full_path))
            new_name = f"{stem}_{int(time.time())}{ext}"
            full_path = os.path.join(target_dir, new_name)
            if dl := active_downloads.get(download_id):
                dl.update(path=full_path, filename=new_name)
    except OSError as err:
        logger.exception("Error preparing download directory")
        if dl := active_downloads.get(download_id):
            dl.update(status="error", error=f"Failed to create directory: {err}")
            await send_download_update(download_id)
        return None
    return full_path


async def _fetch_content_length(
    session: ClientSession, download_id: str, url: str, headers: dict[str, str] | None = None
) -> None:
    try:
        async with session.head(url, allow_redirects=True, headers=headers) as resp:
            if (
                resp.status == HTTPStatus.OK
                and (cl := resp.headers.get("content-length"))
                and (dl := active_downloads.get(download_id))
            ):
                dl.update(total_size=int(cl), content_type=resp.headers.get("content-type", ""))
    except (OSError, TimeoutError, _CLIENT_ERROR) as err:
        logger.warning("HEAD request failed: %s", err)


async def _download_with_progress(
    session: ClientSession,
    download_id: str,
    url: str,
    full_path: str,
    headers: dict[str, str] | None = None,
) -> None:
    async with session.get(url, allow_redirects=True, headers=headers) as response:
        if response.status != HTTPStatus.OK:
            raise OSError(f"HTTP error {response.status}: {response.reason}")
        total_size = _get_or_update_total_size(download_id, response)
        downloaded = 0
        last_update = 0.0
        start_time = time.time()
        with open(full_path, "wb") as f:
            async for chunk in response.content.iter_chunked(1024 * 1024):
                if not chunk:
                    break
                f.write(chunk)
                downloaded += len(chunk)
                _update_download_progress(download_id, downloaded, total_size, start_time)
                now = time.time()
                if download_id in active_downloads and now - last_update >= 1.0:
                    last_update = now
                    await send_download_update(download_id)
        _finalize_download(download_id, downloaded, total_size, full_path)
        await send_download_update(download_id)


def _get_or_update_total_size(download_id: str, response: ClientResponse) -> int:
    total_size = active_downloads.get(download_id, {}).get("total_size", 0)
    if total_size == 0 and (cl := response.headers.get("content-length")):
        total_size = int(cl)
        if dl := active_downloads.get(download_id):
            dl.update(total_size=total_size, content_type=response.headers.get("content-type", ""))
    return total_size


def _update_download_progress(
    download_id: str, downloaded: int, total_size: int, start_time: float
) -> None:
    if not (dl := active_downloads.get(download_id)):
        return
    dl["downloaded"] = downloaded
    if total_size > 0:
        dl["percent"] = int((downloaded / total_size) * 100)
    elapsed = time.time() - start_time
    if downloaded > 0 and elapsed > 0:
        speed = downloaded / (1024 * 1024) / elapsed
        dl["speed"] = round(speed, 2)
        if total_size > 0 and speed > 0:
            dl["eta"] = int((total_size - downloaded) / (speed * 1024 * 1024))


def _finalize_download(download_id: str, downloaded: int, total_size: int, full_path: str) -> None:
    if not (dl := active_downloads.get(download_id)):
        return
    dl.update(
        status="completed",
        end_time=time.time(),
        downloaded=downloaded,
        percent=100 if total_size > 0 else 0,
    )
    logger.info("[%s] Downloaded %.2f MB to %s", download_id, downloaded / (1024 * 1024), full_path)


async def send_download_update(download_id: str) -> None:
    if not (dl := active_downloads.get(download_id)):
        return
    try:
        PromptServer.instance.send_sync(
            "model_download_progress",
            {
                "download_id": download_id,
                "status": dl["status"],
                "percent": dl.get("percent", 0),
                "downloaded": dl.get("downloaded", 0),
                "total_size": dl.get("total_size", 0),
                "speed": dl.get("speed", 0),
                "eta": dl.get("eta", 0),
                "error": dl.get("error"),
            },
        )
    except (OSError, RuntimeError):
        logger.exception("WebSocket error")


async def get_download_progress(request: web.Request) -> web.Response:
    download_id = request.match_info.get("download_id")
    if download_id and download_id in active_downloads:
        return web.json_response({"success": True, "download": active_downloads[download_id]})
    return web.json_response({"success": False, "error": "Download not found"})


async def list_downloads(request: web.Request) -> web.Response:
    return web.json_response({"success": True, "downloads": active_downloads})


async def resolve_folder(request: web.Request) -> web.Response:
    """Return the registered model folder containing *filename*, or success=False."""
    filename = request.match_info.get("filename", "")
    if not filename:
        return web.json_response({"success": False, "error": "Missing filename"})
    if not _is_safe_filename(filename):
        return web.json_response({"success": False, "error": f"Invalid filename: {filename}"})
    for folder_name, (paths, _exts) in folder_paths.folder_names_and_paths.items():
        if folder_name != "custom_nodes" and any(
            os.path.isfile(os.path.join(d, filename)) for d in paths
        ):
            return web.json_response({"success": True, "folder": folder_name})
    return web.json_response({"success": False, "error": f"File not found: {filename}"})


async def list_folders(request: web.Request) -> web.Response:
    """Return sorted ComfyUI model folder names excluding custom_nodes."""
    try:
        folders = sorted(n for n in folder_paths.folder_names_and_paths if n != "custom_nodes")
        return web.json_response({"success": True, "folders": folders})
    except (TypeError, ValueError) as err:
        return web.json_response({"success": False, "error": str(err)})


def setup_js_api(app: Any, *args: Any, **kwargs: Any) -> Any:
    """Compatibility stub; routes are registered in __init__.py."""
    return app

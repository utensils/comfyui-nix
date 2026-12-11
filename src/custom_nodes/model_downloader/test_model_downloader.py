"""Tests for model_downloader_patch."""

from __future__ import annotations

import asyncio
import json
import logging
import os
import sys
import types
from typing import Any
from unittest.mock import AsyncMock, MagicMock, patch

import pytest  # type: ignore[import-not-found]

_folder_paths_mock = types.ModuleType("folder_paths")
_folder_paths_mock.get_folder_paths = MagicMock(return_value=["/data/models/checkpoints"])  # type: ignore[attr-defined]

_prompt_server_instance = MagicMock(send_sync=MagicMock(), loop=asyncio.new_event_loop())
_server_mock = types.ModuleType("server")
_server_mock.PromptServer = MagicMock(instance=_prompt_server_instance)  # type: ignore[attr-defined]

if "aiohttp" not in sys.modules:
    _aiohttp = types.ModuleType("aiohttp")
    _aiohttp.ClientSession = MagicMock()  # type: ignore[attr-defined]
    _aiohttp.ClientTimeout = MagicMock()  # type: ignore[attr-defined]
    _web = types.ModuleType("aiohttp.web")
    _web.Request = MagicMock()  # type: ignore[attr-defined]
    _web.Response = MagicMock()  # type: ignore[attr-defined]
    _web.json_response = lambda data, **_: MagicMock(body=json.dumps(data).encode())  # type: ignore[attr-defined]
    _aiohttp.web = _web  # type: ignore[attr-defined]
    sys.modules["aiohttp"] = _aiohttp
    sys.modules["aiohttp.web"] = _web

sys.modules["folder_paths"] = _folder_paths_mock
sys.modules["server"] = _server_mock

import model_downloader_patch as mdp  # noqa: E402

_CLEAR_HF_ENV = dict.fromkeys(
    ("HF_HOME", "HF_TOKEN", "HUGGINGFACE_HUB_TOKEN", "HUGGINGFACE_TOKEN"), ""
)


@pytest.fixture(autouse=True)
def _clear_downloads():
    mdp.active_downloads.clear()
    yield
    mdp.active_downloads.clear()


@pytest.fixture
def tmp_model_dir(tmp_path):
    d = tmp_path / "models" / "checkpoints"
    d.mkdir(parents=True)
    return d


@pytest.fixture
def tmp_readonly_dir(tmp_path):
    d = tmp_path / "readonly"
    d.mkdir(parents=True)
    d.chmod(0o555)
    yield d
    d.chmod(0o755)


def _json_req(data: dict[str, Any]) -> MagicMock:
    req = MagicMock(headers={"Content-Type": "application/json"})
    req.json = AsyncMock(return_value=data)
    return req


class TestFindWritablePath:
    def test_returns_first_writable_dir(self, tmp_model_dir):
        assert mdp._find_writable_path([str(tmp_model_dir)], "model.safetensors") == os.path.join(
            str(tmp_model_dir), "model.safetensors"
        )

    def test_skips_readonly_dir(self, tmp_model_dir, tmp_readonly_dir):
        assert mdp._find_writable_path(
            [str(tmp_readonly_dir), str(tmp_model_dir)], "model.safetensors"
        ) == os.path.join(str(tmp_model_dir), "model.safetensors")

    def test_returns_none_when_all_readonly(self, tmp_readonly_dir):
        assert mdp._find_writable_path([str(tmp_readonly_dir)], "model.safetensors") is None

    def test_returns_none_for_empty_list(self):
        assert mdp._find_writable_path([], "model.safetensors") is None

    def test_creates_missing_first_dir(self, tmp_path):
        new_dir = str(tmp_path / "new" / "dir")
        assert mdp._find_writable_path([new_dir], "model.safetensors") == os.path.join(
            new_dir, "model.safetensors"
        )
        assert os.path.isdir(new_dir)

    def test_skips_nonexistent_prefers_existing_writable(self, tmp_model_dir):
        assert mdp._find_writable_path(
            ["/nonexistent/path", str(tmp_model_dir)], "model.safetensors"
        ) == os.path.join(str(tmp_model_dir), "model.safetensors")


class TestPrepareDownloadPath:
    def test_returns_path_when_file_does_not_exist(self, tmp_model_dir):
        full = str(tmp_model_dir / "new_model.safetensors")
        assert asyncio.run(mdp._prepare_download_path("dl_1", full, remote_size=1000)) == full

    def test_skips_when_file_exists_with_matching_size(self, tmp_model_dir):
        f = tmp_model_dir / "existing.safetensors"
        f.write_bytes(b"x" * 5000)
        mdp.active_downloads["dl_skip"] = {
            "status": "downloading",
            "total_size": 0,
            "downloaded": 0,
            "percent": 0,
        }
        with patch.object(mdp, "send_download_update", new_callable=AsyncMock):
            assert (
                asyncio.run(mdp._prepare_download_path("dl_skip", str(f), remote_size=5000)) is None
            )
        dl = mdp.active_downloads["dl_skip"]
        assert (dl["status"], dl["percent"], dl["total_size"]) == ("skipped", 100, 5000)

    @pytest.mark.parametrize("remote_size", [5000, 0])
    def test_renames_when_size_differs_or_unknown(self, tmp_model_dir, remote_size):
        f = tmp_model_dir / "existing.safetensors"
        f.write_bytes(b"x" * 3000)
        mdp.active_downloads["dl_r"] = {
            "status": "downloading",
            "path": str(f),
            "filename": "existing.safetensors",
        }
        result = asyncio.run(mdp._prepare_download_path("dl_r", str(f), remote_size=remote_size))
        assert result is not None
        assert result != str(f)
        assert "existing_" in result
        assert result.endswith(".safetensors")

    def test_creates_missing_directory(self, tmp_path):
        new_dir = tmp_path / "new_folder"
        full = str(new_dir / "model.safetensors")
        assert asyncio.run(mdp._prepare_download_path("dl_mkdir", full, remote_size=1000)) == full
        assert new_dir.is_dir()


class TestGetHfToken:
    @pytest.mark.parametrize(
        ("env", "expected"),
        [
            ({"HF_TOKEN": "hf_test123"}, "hf_test123"),
            ({"HF_TOKEN": "hf_first", "HUGGINGFACE_HUB_TOKEN": "hf_second"}, "hf_first"),
        ],
    )
    def test_env_tokens(self, env, expected):
        with patch.dict(os.environ, env, clear=False):
            assert mdp._get_hf_token() == expected

    @pytest.mark.parametrize(
        ("filename", "content", "expected"),
        [
            (None, None, None),
            ("token", "hf_from_file\n", "hf_from_file"),
            (
                "stored_tokens",
                json.dumps({"huggingface.co": {"token": "hf_stored_json"}}),
                "hf_stored_json",
            ),
        ],
    )
    def test_file_tokens(self, tmp_path, filename, content, expected):
        if filename and content:
            d = tmp_path / ".cache" / "huggingface"
            d.mkdir(parents=True)
            (d / filename).write_text(content)
        with (
            patch.dict(os.environ, _CLEAR_HF_ENV, clear=False),
            patch("pathlib.Path.home", return_value=tmp_path),
        ):
            assert mdp._get_hf_token() == expected


class TestAuthHeadersForUrl:
    @pytest.mark.parametrize(
        ("url", "token", "expected"),
        [
            (
                "https://huggingface.co/model/resolve/main/m.st",
                "hf_abc",
                {"Authorization": "Bearer hf_abc"},
            ),
            (
                "https://cdn-lfs.huggingface.co/repos/abc",
                "hf_abc",
                {"Authorization": "Bearer hf_abc"},
            ),
            ("https://civitai.com/api/download/models/123", "hf_abc", {}),
            ("http://huggingface.co/model", "hf_abc", {}),
            ("https://huggingface.co/model", None, {}),
            ("not-a-url", "hf_abc", {}),
        ],
    )
    def test_auth_headers(self, url, token, expected):
        with patch.object(mdp, "_get_hf_token", return_value=token):
            assert mdp._auth_headers_for_url(url) == expected


class TestParseRequestData:
    def test_does_not_log_json_headers_or_payload(self, caplog):
        req = _json_req({"url": "https://example.com/model?token=secret-query-token"})
        req.headers.update(
            {"Authorization": "Bearer secret-header-token", "Cookie": "session=secret-cookie"}
        )
        caplog.set_level(logging.DEBUG, logger="model_downloader")
        data = asyncio.run(mdp._parse_request_data(req))
        assert data["url"].startswith("https://example.com/model")
        for secret in ("secret-header-token", "secret-cookie", "secret-query-token"):
            assert secret not in caplog.text

    def test_does_not_log_text_body(self, caplog):
        req = MagicMock(headers={"Content-Type": "text/plain"}, query={})
        req.text = AsyncMock(return_value="token=secret-body-token")
        caplog.set_level(logging.DEBUG, logger="model_downloader")
        assert asyncio.run(mdp._parse_request_data(req)) == {"token": "secret-body-token"}
        assert "secret-body-token" not in caplog.text


class TestProgressAndFinalize:
    @pytest.mark.parametrize(("total", "expected_pct"), [(1000, 50), (0, 0)])
    def test_update_download_progress(self, total, expected_pct):
        mdp.active_downloads["dl"] = {"downloaded": 0, "percent": 0, "total_size": total}
        mdp._update_download_progress("dl", 500, total, mdp.time.time() - 1.0)
        assert mdp.active_downloads["dl"]["downloaded"] == 500
        assert mdp.active_downloads["dl"]["percent"] == expected_pct
        if total:
            assert "speed" in mdp.active_downloads["dl"]
            assert "eta" in mdp.active_downloads["dl"]

    def test_update_ignores_missing(self):
        mdp._update_download_progress("nonexistent", 500, 1000, mdp.time.time())

    @pytest.mark.parametrize(("total", "expected_pct"), [(5000, 100), (0, 0)])
    def test_finalize_download(self, tmp_model_dir, total, expected_pct):
        mdp.active_downloads["dl"] = {"start_time": mdp.time.time() - 2, "status": "downloading"}
        mdp._finalize_download("dl", 5000, total, str(tmp_model_dir / "model.st"))
        assert mdp.active_downloads["dl"]["status"] == "completed"
        assert mdp.active_downloads["dl"]["percent"] == expected_pct
        assert "end_time" in mdp.active_downloads["dl"]

    def test_finalize_ignores_missing(self):
        mdp._finalize_download("nonexistent", 5000, 5000, "/path")


class TestDownloadModelHandler:
    def test_rejects_missing_params_without_logging_url_secrets(self, caplog):
        req = _json_req({"url": "https://example.com/model.st?token=secret-query-token"})
        caplog.set_level(logging.DEBUG, logger="model_downloader")
        body = json.loads(asyncio.run(mdp.download_model(req)).body)  # type: ignore[arg-type]
        assert body["success"] is False
        assert "Missing required parameters" in body["error"]
        assert "secret-query-token" not in caplog.text

    def test_rejects_invalid_folder(self):
        with patch.object(_folder_paths_mock, "get_folder_paths", side_effect=KeyError("bad")):
            req = _json_req(
                {"url": "https://example.com/m.st", "folder": "bad", "filename": "m.st"}
            )
            body = json.loads(asyncio.run(mdp.download_model(req)).body)  # type: ignore[arg-type]
            assert body["success"] is False
            assert "Invalid folder" in body["error"]

    def test_rejects_no_writable_path(self, tmp_readonly_dir):
        with patch.object(
            _folder_paths_mock, "get_folder_paths", return_value=[str(tmp_readonly_dir)]
        ):
            req = _json_req(
                {"url": "https://example.com/m.st", "folder": "checkpoints", "filename": "m.st"}
            )
            body = json.loads(asyncio.run(mdp.download_model(req)).body)  # type: ignore[arg-type]
            assert body["success"] is False
            assert "No writable directory" in body["error"]

    def test_queues_download_successfully_without_logging_url_secrets(self, tmp_model_dir, caplog):
        with patch.object(
            _folder_paths_mock, "get_folder_paths", return_value=[str(tmp_model_dir)]
        ):
            _prompt_server_instance.loop.create_task = MagicMock(side_effect=lambda c: c.close())
            req = _json_req(
                {
                    "url": "https://huggingface.co/model/resolve/main/m.safetensors?token=secret-query-token",
                    "folder": "checkpoints",
                    "filename": "m.safetensors",
                }
            )
            caplog.set_level(logging.DEBUG, logger="model_downloader")
            body = json.loads(asyncio.run(mdp.download_model(req)).body)  # type: ignore[arg-type]
            assert body["success"] is True
            assert body["status"] == "queued"
            assert "download_id" in body
            assert "secret-query-token" not in caplog.text


class TestDownloadFileAndWs:
    def test_download_file_does_not_log_url_secrets(self, caplog):
        caplog.set_level(logging.DEBUG, logger="model_downloader")
        with patch.object(mdp, "ClientSession", side_effect=OSError("stop")):
            asyncio.run(
                mdp.download_file(
                    "dl_s", "https://example.com/m.st?token=secret-query-token", "/tmp/m.st"
                )
            )
        assert "secret-query-token" not in caplog.text

    def test_sends_skipped_status(self):
        mdp.active_downloads["dl_ws"] = {
            "status": "skipped",
            "filename": "m.st",
            "percent": 100,
            "downloaded": 5000,
            "total_size": 5000,
            "speed": 0,
            "eta": 0,
            "error": None,
        }
        asyncio.run(mdp.send_download_update("dl_ws"))
        args = _prompt_server_instance.send_sync.call_args[0]
        assert args[0] == "model_download_progress"
        assert args[1]["status"] == "skipped"

    def test_ignores_missing_download(self):
        asyncio.run(mdp.send_download_update("nonexistent"))

    def test_list_folders_sorted_excluding_custom_nodes(self):
        mdp.folder_paths.folder_names_and_paths = {
            k: ([], set())
            for k in ("loras", "custom_nodes", "checkpoints", "latent_upscale_models")
        }
        data = json.loads(asyncio.run(mdp.list_folders(MagicMock())).body)  # type: ignore[arg-type]
        assert data == {
            "success": True,
            "folders": ["checkpoints", "latent_upscale_models", "loras"],
        }

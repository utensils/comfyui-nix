// ComfyUI Model Downloader Extension
function forwardProgress(event) {
  window.modelDownloader?.handleMessageEvent?.(event);
}

function registerMessageHandler() {
  try {
    const api = window.comfyAPI?.api?.api || window.app?.api || window.api;
    if (typeof api?.addEventListener === 'function') {
      api.addEventListener('model_download_progress', forwardProgress);
      return;
    }
    const patchWs = () => {
      const sock = [window.app?.socket, window.app?.api?.socket].find(s => s instanceof WebSocket);
      if (!sock) return setTimeout(patchWs, 500);
      const orig = sock.onmessage;
      sock.onmessage = function(ev) {
        orig?.call(this, ev);
        try {
          const msg = JSON.parse(ev.data);
          if (msg.type === 'model_download_progress') forwardProgress(msg);
        } catch (_) {}
      };
    };
    patchWs();
  } catch (err) {
    console.error('[MODEL_DOWNLOADER] Error registering message handler:', err);
  }
}

function loadMainScript() {
  const cur = [...document.getElementsByTagName('script')].find(s => s.src?.includes('model_downloader.js'));
  const base = cur
    ? cur.src.slice(0, cur.src.lastIndexOf('/') + 1)
    : `${window.location.origin}/extensions/model_downloader/`;
  const s = document.createElement('script');
  s.src = base + 'backend_download.js';
  document.head.appendChild(s);
}

const init = () => { registerMessageHandler(); loadMainScript(); };
if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
else init();

// Model Downloader Core Functionality
(function() {
  if (window.modelDownloaderCoreLoaded && typeof window.modelDownloader?.interceptBrowserDownloads === 'function') return;
  window.modelDownloaderCoreLoaded = true;

  const TRUSTED = ['huggingface.co', 'civitai.com', 'github.com', 'cdn.discordapp.com', 'pixeldrain.com', 'replicate.delivery'];
  const KNOWN_DIRS = new Set([
    'audio_encoders', 'background_removal', 'checkpoints', 'classifiers', 'clip', 'clip_vision',
    'configs', 'controlnet', 'detection', 'diffusers', 'diffusion_models', 'embeddings',
    'frame_interpolation', 'geometry_estimation', 'gligen', 'hypernetworks', 'latent_upscale_models',
    'loras', 'mmdets', 'model_patches', 'optical_flow', 'photomaker', 'style_models',
    't2i_adapter', 'text_encoders', 'unet', 'upscale_models', 'vae', 'vae_approx'
  ]);
  const ALIASES = { lora: 'loras', embedding: 'embeddings', checkpoint: 'checkpoints' };
  const dirCache = {};
  let panelEl = null, panelBodyEl = null, autoHideTimer = null;

  const isTrustedDomain = url => {
    try {
      const h = new URL(url).hostname;
      return TRUSTED.some(d => h === d || h.endsWith('.' + d));
    } catch { return false; }
  };

  function ensurePanel() {
    if (panelEl) return;
    if (!document.getElementById('mdl-panel-style')) {
      const css = document.createElement('style');
      css.id = 'mdl-panel-style';
      css.textContent =
        '#mdl-panel{position:fixed;bottom:16px;right:16px;z-index:99999;width:380px;max-height:50vh;overflow:hidden;background:#1e1e2e;border:1px solid #444;border-radius:10px;box-shadow:0 8px 32px rgba(0,0,0,.5);font-family:system-ui,sans-serif;display:flex;flex-direction:column;color:#cdd6f4}' +
        '#mdl-panel-header{display:flex;align-items:center;justify-content:space-between;padding:10px 14px;border-bottom:1px solid #333;flex-shrink:0}' +
        '#mdl-panel-header span{font-size:13px;font-weight:600}' +
        '#mdl-panel-close{background:none;border:none;color:#888;cursor:pointer;font-size:18px;line-height:1;padding:0 4px}#mdl-panel-close:hover{color:#cdd6f4}' +
        '#mdl-panel-body{overflow-y:auto;padding:8px 14px 12px;flex:1}' +
        '.mdl-row{display:flex;flex-direction:column;gap:4px;padding:8px 0;border-bottom:1px solid #333}.mdl-row:last-child{border-bottom:none}' +
        '.mdl-row-name{font-size:12px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:#cdd6f4}' +
        '.mdl-row-bar-bg{height:6px;border-radius:3px;background:#313244;overflow:hidden}' +
        '.mdl-row-bar{height:100%;border-radius:3px;background:#89b4fa;transition:width .3s ease}.mdl-row-bar.done{background:#a6e3a1}.mdl-row-bar.fail{background:#f38ba8}' +
        '.mdl-row-info{display:flex;justify-content:space-between;font-size:11px;color:#888}';
      document.head.appendChild(css);
    }
    panelEl = document.createElement('div');
    panelEl.id = 'mdl-panel';
    panelEl.innerHTML = '<div id="mdl-panel-header"><span>Model Downloads</span><button id="mdl-panel-close" title="Minimize">&minus;</button></div><div id="mdl-panel-body"></div>';
    document.body.appendChild(panelEl);
    panelBodyEl = panelEl.querySelector('#mdl-panel-body');
    panelEl.querySelector('#mdl-panel-close').addEventListener('click', () => { panelEl.style.display = 'none'; });
  }

  function getOrCreateRow(downloadId, filename) {
    ensurePanel();
    panelEl.style.display = '';
    let row = panelBodyEl.querySelector(`[data-dl-id="${downloadId}"]`);
    if (!row) {
      row = document.createElement('div');
      row.className = 'mdl-row';
      row.setAttribute('data-dl-id', downloadId);
      const nameEl = document.createElement('div');
      nameEl.className = 'mdl-row-name';
      nameEl.title = filename;
      nameEl.textContent = filename;
      row.appendChild(nameEl);
      row.insertAdjacentHTML('beforeend',
        '<div class="mdl-row-bar-bg"><div class="mdl-row-bar" style="width:0%"></div></div>' +
        '<div class="mdl-row-info"><span class="mdl-pct">0%</span><span class="mdl-speed"></span></div>');
      panelBodyEl.appendChild(row);
    }
    return row;
  }

  function updateRow(downloadId, data) {
    const row = panelBodyEl?.querySelector(`[data-dl-id="${downloadId}"]`);
    if (!row) return;
    const bar = row.querySelector('.mdl-row-bar');
    const pctEl = row.querySelector('.mdl-pct');
    const speedEl = row.querySelector('.mdl-speed');
    if (data.status === 'completed' || data.status === 'skipped') {
      bar.style.width = '100%';
      bar.classList.add('done');
      pctEl.textContent = data.status === 'completed' ? 'Complete' : 'Already exists';
      speedEl.textContent = data.status === 'skipped' ? 'Skipped' : '';
    } else if (data.status === 'error') {
      bar.classList.add('fail');
      pctEl.textContent = 'Failed';
      speedEl.textContent = data.error || '';
    } else {
      const pct = Math.round(data.percent || 0);
      bar.style.width = pct + '%';
      pctEl.textContent = pct + '%';
      speedEl.textContent = data.speed ? `${data.speed} MB/s` : '';
    }
  }

  function checkAllDone() {
    const all = Object.values(window.modelDownloader?.activeDownloads || {});
    if (!all.length || !all.every(d => ['completed', 'skipped', 'error'].includes(d.status)) || autoHideTimer) return;
    autoHideTimer = setTimeout(() => { if (panelEl) panelEl.style.display = 'none'; autoHideTimer = null; }, 8000);
  }

  async function refreshKnownDirs() {
    try {
      const resp = await fetch('/model-downloader/folders');
      const data = resp.ok ? await resp.json() : null;
      if (data?.success && Array.isArray(data.folders)) data.folders.forEach(n => KNOWN_DIRS.add(n));
    } catch (_) {}
  }

  function scanMissingModelsPanel() {
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const headers = [];
    for (let node; (node = walker.nextNode()); ) {
      const m = node.textContent.trim().match(/^(\w+)\s*\(\d+\)$/);
      if (m && KNOWN_DIRS.has(m[1])) headers.push({ dir: m[1], el: node.parentElement });
    }
    for (const h of headers) {
      let c = h.el?.parentElement;
      while (c && c !== document.body && !c.querySelector('p[title]')) c = c.parentElement;
      if (!c || c === document.body) continue;
      for (const p of c.querySelectorAll('p[title]')) {
        const name = p.getAttribute('title');
        if (name?.includes('.')) dirCache[name] = h.dir;
      }
      for (const fn of c.textContent.match(/[\w\-\.]+\.(?:safetensors|ckpt|pt|bin|pth|onnx)/g) || []) {
        dirCache[fn] ??= h.dir;
      }
    }
  }

  function observeMissingModelsPanel() {
    let scanned = false;
    const obs = new MutationObserver(() => {
      if (!scanned && document.body.textContent.includes('Missing Models')) {
        scanMissingModelsPanel();
        scanned = true;
        obs.disconnect();
      }
    });
    obs.observe(document.body, { childList: true, subtree: true });
    const iv = setInterval(() => {
      if (document.body.textContent.includes('Missing Models')) {
        scanMissingModelsPanel();
        if (Object.keys(dirCache).length) clearInterval(iv);
      }
    }, 2000);
    setTimeout(() => clearInterval(iv), 60000);
  }

  function guessDirectoryFromUrl(url) {
    try {
      const segs = new URL(url).pathname.toLowerCase().split('/');
      return segs.find(s => KNOWN_DIRS.has(s)) || segs.map(s => (Object.hasOwn(ALIASES, s) ? ALIASES[s] : '')).find(Boolean) || '';
    } catch { return ''; }
  }

  async function resolveDirectoryFromBackend(filename) {
    try {
      const resp = await fetch(`/model-downloader/resolve-folder/${encodeURIComponent(filename)}`);
      const data = resp.ok ? await resp.json() : null;
      if (data?.success && data.folder) return (dirCache[filename] = data.folder);
    } catch (_) {}
    return '';
  }

  async function detectDirectory(url, filename) {
    if (dirCache[filename]) return dirCache[filename];
    const resolved = (await resolveDirectoryFromBackend(filename)) || guessDirectoryFromUrl(url);
    if (resolved) return resolved;
    scanMissingModelsPanel();
    return dirCache[filename] || 'checkpoints';
  }

  function handleMessageEvent(event) {
    try {
      let msg = event.data || event;
      if (msg?.type === 'model_download_progress' && msg.data) msg = msg.data;
      if (msg?.detail) msg = msg.detail.data || msg.detail;
      if (!msg?.download_id || !window.modelDownloader) return;

      const downloads = window.modelDownloader.activeDownloads || {};
      const dl = downloads[msg.download_id] || Object.values(downloads).find(d => d.server_download_id === msg.download_id);
      if (dl) Object.assign(dl, { percent: msg.percent || 0, speed: msg.speed || 0, status: msg.status || 'downloading', error: msg.error || null });
      updateRow(msg.download_id, msg);

      if (['completed', 'skipped', 'error'].includes(msg.status)) {
        window.modelDownloader.completedDownloads ??= {};
        window.modelDownloader.completedDownloads[msg.download_id] = msg;
        checkAllDone();
      }
    } catch (err) {
      console.error('[MODEL_DOWNLOADER] Error handling message event:', err);
    }
  }

  async function downloadModelWithBackend(url, folder, filename, button) {
    const clientId = `${folder}_${filename}_${Date.now()}`;
    getOrCreateRow(clientId, filename);
    window.modelDownloader ??= {};
    window.modelDownloader.activeDownloads ??= {};
    window.modelDownloader.completedDownloads ??= {};
    window.modelDownloader.activeDownloads[clientId] = { button, url, folder, filename, status: 'downloading' };

    try {
      const resp = await fetch('/model-downloader/download', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ url, folder, filename })
      });
      if (!resp.ok) throw new Error(`Server responded with ${resp.status}: ${await resp.text()}`);
      const res = await resp.json();
      if (res.success) {
        delete window.modelDownloader.activeDownloads[clientId];
        window.modelDownloader.activeDownloads[res.download_id] = { button, url, folder, filename, status: 'downloading', client_id: clientId };
        panelBodyEl?.querySelector(`[data-dl-id="${clientId}"]`)?.setAttribute('data-dl-id', res.download_id);
        return res;
      }
      if (res.error) throw new Error(res.error);
      return res;
    } catch (err) {
      updateRow(clientId, { status: 'error', error: err.message });
      const entry = window.modelDownloader.activeDownloads[clientId] ||
        Object.values(window.modelDownloader.activeDownloads).find(d => d.client_id === clientId);
      if (entry) entry.status = 'error';
      throw err;
    }
  }

  function interceptBrowserDownloads() {
    if (HTMLAnchorElement.prototype.click._mdlPatched) return;
    const origClick = HTMLAnchorElement.prototype.click;
    HTMLAnchorElement.prototype.click = function() {
      if (this.download && this.href && !this.isConnected && isTrustedDomain(this.href)) {
        const url = this.href, filename = this.download || url.split('/').pop() || 'model', self = this;
        detectDirectory(url, filename)
          .then(folder => downloadModelWithBackend(url, folder, filename, null))
          .catch(() => origClick.call(self));
        return;
      }
      return origClick.call(this);
    };
    HTMLAnchorElement.prototype.click._mdlPatched = true;
  }

  function initialize() {
    interceptBrowserDownloads();
    observeMissingModelsPanel();
    refreshKnownDirs();
    return true;
  }

  window.modelDownloaderCore = {
    isTrustedDomain, downloadModelWithBackend, interceptBrowserDownloads, initialize,
    handleMessageEvent, getOrCreateRow, updateRow, scanMissingModelsPanel,
    detectDirectory, resolveDirectoryFromBackend, refreshKnownDirs, dirCache
  };
  window.modelDownloader ??= { activeDownloads: {} };
  Object.assign(window.modelDownloader, window.modelDownloaderCore);
})();

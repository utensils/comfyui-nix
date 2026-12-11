// ComfyUI Model Downloader bootstrap
(function() {
  window.modelDownloader ??= { activeDownloads: {} };
  if (window.modelDownloaderCoreLoaded && typeof window.modelDownloader.initialize === 'function') {
    window.modelDownloader.initialize();
    return;
  }
  const scripts = [...document.getElementsByTagName('script')];
  const cur = scripts.find(s => s.src?.includes('backend_download.js')) || scripts.find(s => s.src?.includes('model_downloader'));
  const base = cur ? cur.src.slice(0, cur.src.lastIndexOf('/') + 1) : `${window.location.origin}/extensions/model_downloader/`;
  const s = document.createElement('script');
  s.src = base + 'model_downloader_core.js';
  s.onload = () => window.modelDownloader?.initialize?.();
  document.head.appendChild(s);
})();

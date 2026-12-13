// Small adapter for players that use the public Hls.js attachMedia/loadSource API.
// On WebKit without Media Source, the existing <video> can play HLS directly.
// Keep all media and URL handling inside the frame and let WebKit perform the
// requests, decoding and adaptive bitrate selection. No media is sent to Swift.
function installNativeHLS(allowURL) {
  "use strict";
  const video = document.createElement("video");
  const supported = () => Boolean(video.canPlayType("application/vnd.apple.mpegurl") ||
    video.canPlayType("application/x-mpegURL"));
  if (!supported()) return;

  function install() {
    const original = window.Hls;
    if (typeof original !== "function" || typeof original.isSupported !== "function" ||
        original.isSupported() || !original.Events?.MANIFEST_PARSED) return;

    const events = original.Events;
    class WebKitHLS {
      static isSupported() { return supported(); }
      constructor(config = {}) {
        this.config = config;
        this.listeners = new Map();
        this.media = null;
        this.url = null;
        this.levels = [];
        this.ready = () => {
          this.levels = [{width: this.media.videoWidth, height: this.media.videoHeight}];
          this.trigger(events.MANIFEST_PARSED, {levels: this.levels, firstLevel: 0, audioTracks: []});
        };
        this.fail = () => {
          const network = this.media?.error?.code === 2;
          this.trigger(events.ERROR, {
            type: network ? original.ErrorTypes?.NETWORK_ERROR : original.ErrorTypes?.MEDIA_ERROR,
            details: network ? original.ErrorDetails?.MANIFEST_LOAD_ERROR : original.ErrorDetails?.BUFFER_APPEND_ERROR,
            fatal: true
          });
        };
      }

      on(event, fn, ctx = this) {
        const entries = this.listeners.get(event) || [];
        entries.push({fn, ctx});
        this.listeners.set(event, entries);
      }
      once(event, fn, ctx = this) {
        const one = (...args) => { this.off(event, one); fn.apply(ctx, args); };
        this.on(event, one);
      }
      off(event, fn) {
        if (!fn) this.listeners.delete(event);
        else this.listeners.set(event, (this.listeners.get(event) || []).filter(e => e.fn !== fn));
      }
      trigger(event, data) {
        if (!event) return;
        for (const entry of [...(this.listeners.get(event) || [])]) {
          entry.fn.call(entry.ctx, event, data);
        }
      }
      attachMedia(target) {
        this.detachMedia();
        const media = target?.media || target;
        if (!(media instanceof HTMLVideoElement)) throw new TypeError("Expected video");
        this.media = media;
        media.playsInline = true;
        media.preload = "auto";
        media.addEventListener("loadedmetadata", this.ready);
        media.addEventListener("error", this.fail);
        // The regular MediaSource attachment is asynchronous. Give the page
        // a chance to register its MEDIA_ATTACHED handler before notifying it.
        queueMicrotask(() => {
          if (this.media === media) this.trigger(events.MEDIA_ATTACHED, {media});
        });
        this.startLoad();
      }
      loadSource(value) {
        // Direct playlists only. Do not replace a custom fetch or DRM pipeline.
        const cfg = this.config;
        let url;
        try { url = new URL(value, document.baseURI); } catch { url = null; }
        if (!url || url.username || url.password || !allowURL(url) ||
            cfg.emeEnabled || cfg.drmSystems && Object.keys(cfg.drmSystems).length ||
            cfg.xhrSetup || cfg.fetchSetup || cfg.fLoader || cfg.pLoader || cfg.loader) {
          this.stopLoad();
          this.url = null;
          this.fail();
          return;
        }
        this.url = url.href;
        this.startLoad();
      }
      startLoad() {
        if (this.url && this.media && this.media.src !== this.url) this.media.src = this.url;
      }
      stopLoad() {
        if (this.media && this.url && this.media.src === this.url) {
          this.media.pause();
          this.media.removeAttribute("src");
          this.media.load();
        }
      }
      recoverMediaError() {
        this.stopLoad();
        this.startLoad();
      }
      detachMedia() {
        if (!this.media) return;
        this.media.removeEventListener("loadedmetadata", this.ready);
        this.media.removeEventListener("error", this.fail);
        this.stopLoad();
        this.media = null;
        this.trigger(events.MEDIA_DETACHED, {});
      }
      destroy() {
        this.detachMedia();
        this.listeners.clear();
        this.url = null;
      }
    }
    // Preserve the library's public event names, error constants and version.
    Object.setPrototypeOf(WebKitHLS, original);
    window.Hls = WebKitHLS;
  }

  install();
  document.addEventListener("load", event => {
    if (event.target.tagName === "SCRIPT") install();
  }, true);
  document.addEventListener("DOMContentLoaded", install, {once:true});
}

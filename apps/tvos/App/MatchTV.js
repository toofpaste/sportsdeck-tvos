// Runs in the dedicated tvOS player only. Never send a URL or page text across frames.
(() => {
  "use strict";
  const host = "https://toofpaste.github.io";
  const provider = "https://embedse.com";
  const failure = "sportsdeck-video-format";
  if (window === top) {
    if (location.origin !== host || location.pathname !== "/sportsdeck-tvos/") return;
    const route = location.hash.slice(1);
    if (!/^[A-Za-z0-9_-]{1,80}(?:\/[1-9]\d{0,2})?$/.test(route)) return;
    addEventListener("message", event => {
      if (event.origin !== provider || event.data !== failure) return;
      const frame = document.querySelector("#surface iframe");
      if (!frame || frame.contentWindow !== event.source || frame.src !== provider + "/m/" + route) return;
      // A late error or a background preload cannot interrupt confirmed playback.
      if (document.title !== "SportsDeck • playing") document.title = "SportsDeck • format";
    });
    return;
  }
  if (location.origin !== provider || parent !== top || !location.pathname.startsWith("/m/")) return;

  addEventListener("message", event => {
    if (event.source !== parent || event.origin !== host || event.data !== "deck-toggle") return;
    const video = document.querySelector("video");
    if (video) {
      if (video.paused) video.play().catch(() => {});
      else video.pause();
    } else {
      document.querySelector('button[aria-label="Play"]')?.click();
    }
  });

  // Some players render an error instead of emitting an unavailable event.
  // Confirm visible text twice so we ignore markup, hidden text and transient errors.
  const incompatible = /(?:your\s+)?browser\s+(?:can(?:not|['’]t|\s+not)\s+play\s+this\s+(?:stream|video)|(?:is\s+)?(?:not\s+supported|unsupported)|does\s+not\s+support\s+(?:the\s+)?playback)/i;
  let strikes = 0;
  let checks = 0;
  const timer = setInterval(() => {
    const videos = Array.from(document.querySelectorAll("video"));
    if (videos.some(v => !v.paused && v.readyState >= 2 && v.videoWidth > 0) || ++checks > 40) {
      clearInterval(timer);
      return;
    }
    const failed = incompatible.test(document.body?.innerText || "") ||
      (videos.length === 1 && videos[0].error?.code === 4);
    strikes = failed ? strikes + 1 : 0;
    if (strikes >= 2) {
      clearInterval(timer);
      parent.postMessage(failure, host);
    }
  }, 750);
})();

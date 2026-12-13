// Only the current game frame receives commands. Only fixed state names come back.
function connectTVPlayer(startMuted) {
  "use strict";
  const host = "https://toofpaste.github.io";
  const provider = "https://embedse.com";
  const failure = "sportsdeck-video-format";
  if (window === top) {
    if (location.origin !== host || location.pathname !== "/sportsdeck-tvos/") return;
    const route = location.hash.slice(1);
    if (!/^[A-Za-z0-9_-]{1,80}(?:\/[1-9]\d{0,2})?$/.test(route)) return;
    let muted = startMuted;
    let full = false;
    let sound = "waiting";
    function target() {
      const frame = document.querySelector("#surface iframe");
      return frame?.src === provider + "/m/" + route ? frame.contentWindow : null;
    }
    window.deckTV = command => {
      switch (command) {
        case "deck-mute": case "deck-unmute":
          muted = command === "deck-mute";
          sound = "waiting";
          break;
        case "deck-full": case "deck-inline":
          full = command === "deck-full";
          break;
        case "deck-toggle": break;
        case "status": return sound;
        default: return;
      }
      target()?.postMessage(command, provider);
    };
    addEventListener("message", event => {
      if (event.origin !== provider || !event.source || event.source !== target()) return;
      switch (event.data) {
        case "deck-ready":
          // The provider may need to start muted for autoplay to succeed.
          sound = "waiting";
          event.source.postMessage(muted ? "deck-mute" : "deck-sound-on-play", provider);
          window.deckTV(full ? "deck-full" : "deck-inline");
          break;
        case "deck-user-unmute": muted = false; break;
        case "deck-muted": sound = "muted"; break;
        case "deck-sound": sound = "sound"; break;
        case failure:
          if (document.title !== "SportsDeck • playing") document.title = "SportsDeck • format";
          break;
      }
    });
    return;
  }
  if (location.origin !== provider || parent !== top || !location.pathname.startsWith("/m/")) return;

  const control = connectTVMedia(value => parent.postMessage(value, host), startMuted);
  addEventListener("message", event => {
    if (event.source === parent && event.origin === host) control(event.data);
  });
  window.deckTVUnmute = () => {
    parent.postMessage("deck-user-unmute", host);
    control("deck-unmute");
    return true;
  };
  parent.postMessage("deck-ready", host);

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
}

// Works for the provider's video and for the native HLS adapter. Never replace
// or reparent a playing element. tvOS has no reliable DOM fullscreen gesture.
function connectTVMedia(report, startMuted) {
  "use strict";
  let muted = startMuted;
  let full = false;
  let active;
  let restore;
  let settle;
  let needsGesture;
  let audioChange = 0;
  const fill = {
    position: "fixed", inset: "0", width: "100vw", height: "100vh",
    "max-width": "none", "max-height": "none", "object-fit": "contain",
    transform: "none", margin: "0", "z-index": "2147483647", background: "black"
  };

  function size(video) {
    if (restore && (!full || active !== video)) {
      restore();
      restore = null;
    }
    active = video;
    if (!full || !video || restore) return;
    const style = video.style;
    const before = Object.keys(fill).map(name => [name, style.getPropertyValue(name),
      style.getPropertyPriority(name)]);
    restore = () => {
      for (const entry of before) style.setProperty(...entry);
    };
    for (const [name, value] of Object.entries(fill)) style.setProperty(name, value, "important");
  }

  function current() {
    const videos = Array.from(document.querySelectorAll("video"));
    return videos.find(v => !v.paused && !v.ended && v.videoWidth > 0) ||
      (videos.includes(active) ? active : videos[0]);
  }

  function state(video) {
    report(video.muted || video.volume === 0 ? "deck-muted" : "deck-sound");
  }

  function sound(video) {
    if (!video) return;
    const change = ++audioChange;
    if (video === needsGesture && !muted) {
      state(video);
      return;
    }
    // Wait for playback before lifting an autoplay mute. Some players set it
    // again on startup. Never resume a video that the viewer paused.
    const running = !video.paused && !video.ended;
    if (video.muted !== muted) video.muted = muted;
    if (!muted && video.volume === 0) {
      try { video.volume = 1; } catch { /* Hardware volume on some TVs. */ }
    }
    if (running && video.paused && !video.ended) {
      video.play().catch(() => {
        if (audioChange !== change || video !== current() || muted || video.ended) return;
        // WebKit may require user interaction for audible playback. Keep the
        // picture running and allow an explicit Unmute, without a retry loop.
        needsGesture = video;
        video.muted = true;
        state(video);
        video.play().catch(() => {});
      });
    }
    state(video);
  }

  document.addEventListener("playing", event => {
    const video = current();
    if (!video || event.target !== video) return;
    size(video);
    sound(video);
    clearTimeout(settle);
    settle = setTimeout(() => {
      if (current() === video && !video.paused) sound(video);
    }, 450);
  }, true);
  document.addEventListener("volumechange", event => {
    if (event.target === current()) state(event.target);
  }, true);
  document.addEventListener("loadedmetadata", event => {
    if (event.target !== current()) return;
    size(event.target);
    if (muted) sound(event.target);
  }, true);

  return command => {
    const video = current();
    switch (command) {
      case "deck-sound-on-play":
        muted = false;
        if (video && !video.paused && video.currentTime > 0) sound(video);
        break;
      case "deck-mute": case "deck-unmute":
        needsGesture = null;
        muted = command === "deck-mute";
        sound(video);
        break;
      case "deck-full": case "deck-inline":
        full = command === "deck-full";
        size(video);
        break;
      case "deck-toggle":
        if (video) {
          if (video.paused) video.play().catch(() => {});
          else video.pause();
        } else {
          document.querySelector('button[aria-label="Play"]')?.click();
        }
        break;
    }
  };
}

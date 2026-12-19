// Evaluated only on the device page, account check and approved mirror pages.
// Never export cookies, tokens, account fields, media addresses or sign-in URLs.
function streamEast(command, fill) {
  "use strict";
  const page = new URL(location.protocol === "https:" ? location.href : document.baseURI);
  const one = (selector, root = document) => root.querySelector(selector);
  const text = node => (node?.textContent || "").trim().slice(0, 160);
  if (document.readyState === "loading") return {state:"wait"};
  if (page.hostname === "auth.streamea.st") {
    if (/^\/login\/?$/.test(page.pathname)) return {state:"login"};
    if (/^\/my-account\/?$/.test(page.pathname)) {
      if (one('input[type=password][autocomplete="current-password"]') && one('a[href*="/auth/google"]')) return {state:"login"};
      if (one('a[href*="/logout"],form[action*="/logout"],a[href*="tab=devices"],[data-tab="devices"]') ||
          /sign out|log out|qr sign in|my account/i.test(document.title + " " + (document.body?.innerText || "")))
        return {state:"account"};
    }
    if (/^\/tv\/?$/.test(page.pathname)) {
      const code = one("#code-display");
      if (code?.classList.contains("success")) return {state:"approving"};
      const clock = text(one("#countdown-text")).match(/\b\d{1,2}:\d{2}\b/);
      if (one("#refresh-btn")?.getClientRects().length) return {state:"expired"};
      return {state:"device", code:text(code), countdown:clock?.[0]};
    }
    return {state:"wait"};
  }

  // Extract only links already present on this mirror. Discard query strings and fragments.
  function path(link) {
    if (!link?.href) return "";
    const url = new URL(link.href, page);
    if (url.origin !== page.origin || url.username || url.password || url.search || url.hash) return "";
    return url.pathname;
  }
  const membership = one("[data-se-stream-user-premium]")?.dataset.seStreamUserPremium;
  const login = one('a.se-chrome__cta[href*="/login/"],a.se-mob-auth-login[href*="/login/"]');
  const signedIn = membership === "1" ||
    Boolean(one('a[href*="/my-account"],a[href*="/logout"],form[action*="/logout"]'));
  const guest = Boolean(login && !signedIn);
  // A public schedule (including a mobile Sign In link) is not a membership check.
  if (command === "home" && one("#se-live-matches,.m-card--live")) {
    const cards = Array.from(document.querySelectorAll(".m-card--live")).slice(0,500);
    return {state:"home",signedIn,guest,rows:cards.map(card => {
      const link = card.matches("a") ? card : one("a.m-card__link",card);
      const teams = (card.dataset.teamNames || "").split("|").map(t => t.trim().slice(0,100));
      const name = teams.length === 2 ? teams.join(" vs ") : text(one(".m-card__title",card)) || link?.getAttribute("aria-label");
      return {path:path(link), name:(name || "").slice(0,160), teams, start:Number(card.dataset.time) || 0};
    })};
  }
  if (command === "connect") {
    // The mirror's silent iframe may not see the device session. Follow only its
    // regular Sign In link with an exact same-page return, in the top-level browser.
    const back = page.origin + "/connect.php?redirect=" + encodeURIComponent(page.pathname);
    const expected = "https://auth.streamea.st/login/?return_to=" + encodeURIComponent(back);
    if (!guest || login.href !== expected || page.search || page.hash) return {state:"unavailable"};
    location.assign(expected);
    return {state:"wait"};
  }
  // The site lists member-only links even on free pages. Always honor its gate.
  if (guest) return {state:"guest"};
  if (membership === "0") return {state:"membership"};
  if (command === "game") {
    const sources = Array.from(document.querySelectorAll('.se-stream.is-pro a.se-stream__link, [data-stream-alt-list="b"] a.stream-alt-item-pro'));
    if (sources.length || one(".se-stream, #se-player-root")) {
      return {state:"game", rows:sources.slice(0,200).map(link => ({
        name:text(one(".se-stream__name,.stream-alt-name", link)) || text(link), path:path(link)
      }))};
    }
  }
  if (command === "home" || command === "game" || command === "auth") return {state:"wait"};
  // Let the first-party player keep handling the broadcast, including all access checks.
  const root = one("#se-player-root") || one(".se-player");
  const frame = one("iframe#iframe",root || document) ||
    (root && one('iframe[allowfullscreen],iframe[allow*="fullscreen"]',root));
  const video = frame?.contentDocument?.querySelector("video") ||
    (root ? one("video",root) : one(".streameast-video-page video"));
  // Use the video element in its own frame. iOS can move this same player
  // from system fullscreen to PiP without a second stream or a copied URL.
  function presentation() {
    const doc = video.ownerDocument;
    if (video.webkitPresentationMode === "picture-in-picture" || doc.pictureInPictureElement === video)
      return "pip";
    if (video.webkitPresentationMode === "fullscreen" || video.webkitDisplayingFullscreen ||
        doc.fullscreenElement === video || doc.webkitFullscreenElement === video)
      return "system";
    return "inline";
  }
  if (command === "iosFullscreen" || command === "pip" || command === "restore" || command === "pipStatus") {
    if (!video) return {state:"unavailable"};
    const doc = video.ownerDocument;
    const mode = "picture-in-picture";
    try {
      const state = presentation();
      if (command === "pipStatus") return {state};
      if (command === "restore") {
        if (state !== "pip") return {state};
        if (video.webkitPresentationMode === mode) video.webkitSetPresentationMode("inline");
        else if (doc.exitPictureInPicture) doc.exitPictureInPicture().catch(() => {});
        return {state:"inline"};
      }
      if (state !== "inline") return {state};
      if (video.paused || video.ended || !video.videoWidth) return {state:"paused"};
      if (command === "iosFullscreen") {
        if (typeof video.webkitEnterFullscreen === "function") video.webkitEnterFullscreen();
        else if (video.webkitSetPresentationMode && video.webkitSupportsPresentationMode?.("fullscreen"))
          video.webkitSetPresentationMode("fullscreen");
        else if (video.requestFullscreen && doc.fullscreenEnabled)
          video.requestFullscreen().catch(() => {});
        else return {state:"unavailable"};
        return {state:"requested"};
      }
      if (video.disablePictureInPicture || doc.pictureInPictureEnabled === false)
        return {state:"unavailable"};
      if (video.webkitSetPresentationMode && video.webkitSupportsPresentationMode?.(mode)) {
        video.webkitSetPresentationMode(mode);
      } else if (video.requestPictureInPicture) {
        video.requestPictureInPicture().catch(() => {});
      } else return {state:"unavailable"};
      return {state:"requested"};
    } catch { return {state:"unavailable"}; }
  }
  // Do not keep forcing inline playback or resize the layer owned by iOS.
  if (video && (command === "status" || command === "fullscreen")) {
    const state = presentation();
    if (state !== "inline") return {state, playing:!video.paused, muted:video.muted || video.volume === 0};
  }
  if (!root && !frame && !video) return {state:"wait"};
  // The website can restyle or replace its player after it starts. Repair just
  // the changed declarations on each check, without moving or restarting media.
  function apply(node, rules) {
    const style = node.style;
    for (const [key, value] of Object.entries(rules)) {
      if (style.getPropertyValue(key) !== value || style.getPropertyPriority(key) !== "important")
        style.setProperty(key, value, "important");
    }
  }
  function fit(surface) {
    const doc = surface.ownerDocument;
    for (const bar of doc.querySelectorAll(".se-chrome,.se-chrome-drawer,.se-mob-header,nav.se-chrome__prime")) {
      if (!bar.contains(surface)) apply(bar, {display:"none"});
    }
    // A fixed child is still clipped by transformed or paint-contained parents.
    // Flatten those containing blocks in both the page and the player document.
    const bounds = {
      display:"block", position:"fixed", inset:"0px", margin:"0px", padding:"0px",
      "border-width":"0px", "border-radius":"0px", "box-sizing":"border-box",
      width:"100vw", height:"100vh", "min-width":"0px", "min-height":"0px",
      "max-width":"none", "max-height":"none", "aspect-ratio":"auto",
      transform:"none", translate:"none", scale:"none", filter:"none", perspective:"none",
      "will-change":"auto", contain:"none", "clip-path":"none", overflow:"hidden",
      "z-index":"2147483647"
    };
    for (let node = surface; node; node = node.parentElement) apply(node, bounds);
    apply(surface, {"object-fit":fill ? "cover" : "contain", "object-position":"50% 50%", "background-color":"black"});
  }
  if (frame) fit(frame);
  else if (!video) fit(root);
  if (!video) return {state:"player"};
  fit(video);
  if (!video.playsInline) video.playsInline = true;
  if (command === "toggle") {
    if (video.paused) video.play().catch(()=>{});
    else video.pause();
  } else if (command === "mute" || command === "unmute") {
    const running = !video.paused;
    video.muted = command === "mute";
    if (!video.muted && video.volume === 0) {
      try { video.volume = 1; } catch {}
    }
    if (running && video.paused) video.play().catch(()=>{
      video.muted = true;
      video.play().catch(()=>{});
    });
  }
  return {state:"video", playing:!video.paused && video.videoWidth > 0, muted:video.muted || video.volume === 0};
}

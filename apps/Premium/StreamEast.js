// Evaluated only on the device page, account check and approved mirror pages.
// Never read cookies, tokens, account fields, media addresses or redirect parameters.
function streamEast(command) {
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
  // The site can list member-only links even on free pages. Honor its access indicator.
  const membership = one("[data-se-stream-user-premium]")?.dataset.seStreamUserPremium;
  if (membership !== "1" && one('a.se-mob-auth-login[href*="/login/"],a.se-chrome__cta[href*="/login/"]')) return {state:"guest"};
  if (membership === "0") return {state:"membership"};
  if (command === "home" && one("#se-live-matches")) {
    const cards = Array.from(document.querySelectorAll(".m-card--live")).slice(0,500);
    const signedIn = Boolean(one('a[href*="/my-account"],a[href*="/logout"],form[action*="/logout"]'));
    return {state:"home",signedIn,rows:cards.map(card => {
      const link = card.matches("a") ? card : one("a.m-card__link",card);
      const teams = (card.dataset.teamNames || "").split("|").map(t => t.trim().slice(0,100));
      const name = teams.length === 2 ? teams.join(" vs ") : text(one(".m-card__title",card)) || link?.getAttribute("aria-label");
      return {path:path(link), name:(name || "").slice(0,160), teams, start:Number(card.dataset.time) || 0};
    })};
  }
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
  const root = one("#se-player-root");
  const frame = one("iframe#iframe",root || document);
  if (!root && !frame) return {state:"wait"};
  function fit(element) {
    if (!element || element.dataset.deckSized) return;
    element.dataset.deckSized = "1";
    element.style.cssText += ";position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;object-fit:contain!important;margin:0!important;padding:0!important;z-index:2147483645!important;background:black!important;transform:none!important";
  }
  fit(root);
  fit(frame);
  const video = frame?.contentDocument?.querySelector("video") || one("video",root || document);
  if (!video) return {state:"player"};
  fit(video);
  video.playsInline = true;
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

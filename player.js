"use strict";
const originURL = "https://embedse.com";
const surface = document.getElementById("surface");
const panel = document.querySelector("section");
const retry = document.querySelector("button");
let timer;
let current;

function state(value) {
  document.title = "SportsDeck • " + value;
}
function stop(value, title, message) {
  clearTimeout(timer);
  current = null;
  surface.replaceChildren();
  state(value);
  panel.className = "";
  panel.querySelector("h1").textContent = title;
  panel.querySelector("p").textContent = message;
  retry.hidden = value !== "unavailable";
  panel.hidden = false;
}
function openPlayer() {
  clearTimeout(timer);
  const route = location.hash.slice(1);
  if (!/^[a-zA-Z0-9_-]{1,80}(\/[1-9]\d{0,2})?$/.test(route)) {
    stop("idle", "Choose a game in SportsDeck", "Open a game or scan its QR code to launch the player here.");
    return;
  }
  state("loading");
  panel.hidden = true;
  const frame = document.createElement("iframe");
  frame.title = "EmbedSE live player";
  frame.allow = "autoplay; fullscreen; encrypted-media; picture-in-picture";
  frame.allowFullscreen = true;
  frame.referrerPolicy = "origin";
  frame.src = originURL + "/m/" + route;
  current = {frame, id:route.split("/")[0]};
  surface.replaceChildren(frame);
  timer = setTimeout(() => {
    state("unconfirmed");
    panel.querySelector("p").textContent = "No playback signal yet. Tap play or choose another server in SportsDeck.";
    panel.className = "hint";
    panel.hidden = false;
  }, 17000);
}
window.addEventListener("message", e => {
  if (!current || e.origin !== originURL || e.source !== current.frame.contentWindow ||
      e.data?.type !== "embedse" || e.data.match !== current.id) return;
  switch (e.data.event) {
    case "unavailable":
      stop("unavailable", "This feed is unavailable", "Try another server or return to SportsDeck for other feeds.");
      break;
    case "ended":
      stop("ended", "This event has ended", "Return to SportsDeck for live games.");
      break;
    case "playing":
      clearTimeout(timer);
      panel.hidden = true;
      state("playing");
      break;
    case "ready":
    case "server":
      state(e.data.event);
      break;
  }
});
retry.addEventListener("click", openPlayer);
window.addEventListener("hashchange", openPlayer);
openPlayer();

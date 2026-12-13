const {test} = require("node:test");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const path = require("node:path");

const code = fs.readFileSync(path.join(__dirname, "../../apps/tvos/App/MatchTV.js"), "utf8");
const home = "https://toofpaste.github.io";
const site = "https://embedse.com";
function viewer({origin = site, route = "game/2", nested = false} = {}) {
  const callbacks = new Map();
  const provider = {postMessage(data, target) {
    assert.equal(target, site);
    callbacks.get(provider)?.({origin: home, source: top, data});
  }};
  const top = {};
  const frame = {contentWindow: provider, src: site + "/m/" + route};
  const page = {querySelector: () => frame, title: "SportsDeck • server"};
  const handlers = {};
  const player = {body: {innerText: ""}, querySelectorAll: () => [],
    addEventListener: (name,cb) => handlers[name] = cb};
  const reports = [];
  let tick;
  function install(win, location, document, parent) {
    vm.runInNewContext(code + "\nconnectTVPlayer(false);", {
      setTimeout: cb => { handlers.settle = cb; }, clearTimeout: () => {},
      window: win, location, document, top, parent,
      addEventListener: (_, cb) => callbacks.set(win, cb),
      setInterval: cb => { tick = cb; return 1; },
      clearInterval: () => { tick = null; },
    });
  }
  install(top, {origin: home, pathname: "/sportsdeck-tvos/", hash: "#game/2"}, page, top);
  top.postMessage = (data, target) => {
    assert.equal(target, home);
    if (data === "sportsdeck-video-format") reports.push(data);
    callbacks.get(top)({origin, source: provider, data});
  };
  install(provider, {origin, pathname: "/m/" + route}, player, nested ? {} : top);
  return {page, player, frame, handlers, reports, tick: () => tick?.(), send: callbacks.get(top),
    toggle: callbacks.get(provider), top};
}

test("Detect the TV message even when line wrapped. Report once without game data.", () => {
  const v = viewer();
  v.player.body.innerText = "Your browser cannot play\nthis stream. Please update your browser.";
  v.tick();
  assert.equal(v.page.title, "SportsDeck • server");
  v.tick();
  v.tick();
  assert.equal(v.page.title, "SportsDeck • format");
  assert.deepEqual(v.reports, ["sportsdeck-video-format"]);
});

test("Ignore unrelated messages, temporary errors and playing media", () => {
  for (const text of ["This stream has ended", "Server unavailable", "Please sign in"]) {
    const v = viewer();
    v.player.body.innerText = text;
    v.tick(); v.tick();
    assert.equal(v.reports.length, 0);
  }
  const v = viewer();
  v.player.body.innerText = "Browser not supported";
  v.tick();
  v.player.body.innerText = "";
  v.tick();
  v.player.body.innerText = "Browser not supported";
  v.tick();
  v.player.querySelectorAll = () => [{paused: false, readyState: 4, videoWidth: 1280}];
  v.tick(); v.tick();
  assert.equal(v.reports.length, 0);
});

test("Decline wrong host, frame, server, late error or nested player", () => {
  for (const config of [{origin: "https://example.org"}, {nested: true}, {route: "game/1"}]) {
    const v = viewer(config);
    v.player.body.innerText = "Your browser cannot play this stream.";
    v.tick(); v.tick();
    assert.equal(v.page.title, "SportsDeck • server");
  }
  const v = viewer();
  v.send({origin: site, data: "sportsdeck-video-format", source: {}});
  v.send({origin: site + ".invalid", data: "sportsdeck-video-format", source: v.frame.contentWindow});
  assert.equal(v.page.title, "SportsDeck • server");
  v.page.title = "SportsDeck • playing";
  v.player.querySelectorAll = () => [{paused: true, error: {code: 4}}];
  v.tick(); v.tick();
  assert.equal(v.page.title, "SportsDeck • playing");
});

test("Only a persistent unsupported media source triggers recovery", () => {
  for (const code of [1, 2, 3, 4]) {
    const v = viewer();
    v.player.querySelectorAll = () => [{paused: true, error: {code}}];
    v.tick(); v.tick();
    assert.equal(v.reports.length, code === 4 ? 1 : 0);
  }
});

test("Play/pause still responds only to the parent on the app origin", () => {
  const v = viewer();
  let count = 0;
  v.player.querySelectorAll = () => [{paused: false, pause: () => count++}];
  v.toggle({origin: home, source: {}, data: "deck-toggle"});
  v.toggle({origin: site, source: v.top, data: "deck-toggle"});
  assert.equal(count, 0);
  v.toggle({origin: home, source: v.top, data: "deck-toggle"});
  assert.equal(count, 1);
});

const nativeCode = fs.readFileSync(path.join(__dirname, "../../apps/tvos/App/NativeHLS.js"), "utf8");
function engine({hls = true, source = false, delayed = false} = {}) {
  class Video extends EventTarget {
    canPlayType(type) { return hls && type === "application/vnd.apple.mpegurl" ? "maybe" : ""; }
    pause() { this.paused = true; }
    load() { this.reloaded = true; }
    removeAttribute(name) { delete this[name]; }
  }
  class Library {
    static isSupported() { return source; }
    static Events = {MANIFEST_PARSED:"ready", MEDIA_ATTACHED:"attached", ERROR:"error"};
    static ErrorTypes = {NETWORK_ERROR:"network", MEDIA_ERROR:"media"};
  }
  const container = new EventTarget();
  container.createElement = () => new Video();
  container.baseURI = "https://example.org/path/";
  const window = delayed ? {} : {Hls:Library};
  vm.runInNewContext("(" + nativeCode + ")(url=>url.protocol==='https:')", {
    window, HTMLVideoElement:Video, document:container, URL, queueMicrotask
  });
  if (delayed) {
    window.Hls = Library;
    container.dispatchEvent(new Event("DOMContentLoaded"));
  }
  return {Video, Library, Hls:window.Hls};
}

test("Use native HLS only if Hls.js is unsupported and native playback exists", () => {
  for (const config of [{hls:false}, {source:true}]) {
    const {Library,Hls} = engine(config);
    assert.equal(Hls, Library);
  }
  const {Library,Hls} = engine({delayed:true});
  assert.notEqual(Hls, Library);
  assert.equal(Hls.Events, Library.Events);
  assert.equal(Hls.isSupported(), true);
});

test("Native playback supports both attachment orders and releases owned media", () => {
  for (const attachFirst of [false, true]) {
    const {Video,Hls} = engine();
    const v = new Video();
    const player = new Hls();
    let ready = 0;
    player.once(Hls.Events.MANIFEST_PARSED, () => ++ready);
    if (attachFirst) player.attachMedia(v);
    player.loadSource("game.m3u8");
    if (!attachFirst) player.attachMedia({media:v});
    assert.equal(v.src, "https://example.org/path/game.m3u8");
    assert.equal(v.playsInline, true);
    assert.equal(ready, 0);
    v.dispatchEvent(new Event("loadedmetadata"));
    v.dispatchEvent(new Event("loadedmetadata"));
    assert.equal(ready, 1);
    player.stopLoad();
    assert.equal(v.src, undefined);
    player.startLoad();
    assert.equal(v.src, "https://example.org/path/game.m3u8");
    player.destroy();
    assert.equal(v.paused, true);
    assert.equal(v.src, undefined);
    assert.equal(player.url, null);
    assert.equal(player.media, null);
  }
});

test("Custom loaders, DRM, non-HTTPS URLs and credentials never become video sources", () => {
  for (const [config,url] of [[{emeEnabled:true}], [{drmSystems:{key:{}}}], [{xhrSetup(){}}],
      [{pLoader:class{}}], [{loader:class{}}], [{}, "data:video/mp4,test"],
      [{}, "blob:https://example.org/foo"], [{}, "http://example.org/game.m3u8"],
      [{}, "https://example@example.org/game.m3u8"]]) {
    const {Video,Hls} = engine();
    const v = new Video();
    const player = new Hls(config);
    let failed = false;
    player.on(Hls.Events.ERROR, (_,data) => { failed = data.fatal; });
    player.attachMedia(v);
    player.loadSource(url || "game.m3u8");
    assert.equal(v.src, undefined);
    assert.equal(failed, true);
  }
});

test("Late attachment listeners can start a feed and cancelled players stay stopped", async () => {
  for (const cancel of [false, true]) {
    const {Video,Hls} = engine();
    const v = new Video();
    const player = new Hls();
    player.attachMedia(v);
    player.on(Hls.Events.MEDIA_ATTACHED, () => player.loadSource("/live.m3u8"));
    if (cancel) player.destroy();
    await Promise.resolve();
    assert.equal(v.src, cancel ? undefined : "https://example.org/live.m3u8");
  }
});

function movie() {
  const properties = new Map();
  const style = {
    getPropertyValue: key => properties.get(key)?.[0] || "",
    getPropertyPriority: key => properties.get(key)?.[1] || "",
    setProperty: (key, value, priority = "") => properties.set(key, [value, priority]),
  };
  style.setProperty("width", "320px", "important");
  return {style, muted:true, volume:0, videoWidth:640, readyState:4, paused:false};
}

test("Muted autoplay gets sound, then a manual mute survives startup and video replacement", () => {
  const v = viewer();
  const first = movie();
  v.player.querySelectorAll = () => [first];
  v.handlers.playing({target:first});
  assert.equal(first.muted, false);
  assert.equal(first.volume, 1);
  assert.equal(v.top.deckTV("status"), "sound");
  v.top.deckTV("deck-mute");
  v.handlers.settle();
  assert.equal(first.muted, true);
  const second = movie();
  second.muted = false;
  second.volume = 0.5;
  v.player.querySelectorAll = () => [second];
  v.handlers.loadedmetadata({target:second});
  v.handlers.playing({target:second});
  assert.equal(second.muted, true);
  assert.equal(v.top.deckTV("status"), "muted");
  v.top.deckTV("deck-unmute");
  assert.equal(second.muted, false);
  assert.equal(second.volume, 0.5);
  assert.equal(v.top.deckTV("status"), "sound");
  second.muted = true;
  v.handlers.volumechange({target:second});
  assert.equal(v.top.deckTV("status"), "muted");
});

test("Fullscreen fills the video viewport and restores the original inline styles", () => {
  const v = viewer();
  const first = movie();
  v.top.deckTV("deck-full");
  v.player.querySelectorAll = () => [first];
  v.handlers.playing({target:first});
  assert.equal(first.style.getPropertyValue("width"), "100vw");
  assert.equal(first.style.getPropertyValue("height"), "100vh");
  assert.equal(first.style.getPropertyValue("object-fit"), "contain");
  const second = movie();
  v.player.querySelectorAll = () => [second];
  v.handlers.playing({target:second});
  assert.equal(first.style.getPropertyValue("width"), "320px");
  assert.equal(first.style.getPropertyPriority("width"), "important");
  assert.equal(second.style.getPropertyValue("width"), "100vw");
  v.top.deckTV("deck-inline");
  assert.equal(second.style.getPropertyValue("width"), "320px");
  assert.equal(second.style.getPropertyValue("position"), "");
});

test("Only control the playing video and ignore commands and reports from other windows", () => {
  const v = viewer();
  const spare = movie(), playing = movie();
  spare.paused = true;
  v.player.querySelectorAll = () => [spare,playing];
  v.toggle({origin:home, source:{}, data:"deck-unmute"});
  v.toggle({origin:site, source:v.top, data:"deck-full"});
  assert.equal(playing.muted,true);
  assert.equal(playing.style.getPropertyValue("width"),"320px");
  v.top.deckTV("deck-unmute");
  assert.equal(playing.muted,false);
  assert.equal(spare.muted,true);
  v.send({origin:site,source:{},data:"deck-muted"});
  v.send({origin:"https://invalid.example",source:v.frame.contentWindow,data:"deck-muted"});
  assert.equal(v.top.deckTV("status"),"sound");
});

test("If automatic sound pauses playback, stay muted until a direct Unmute press", async () => {
  const v = viewer();
  const media = movie();
  let silent = true;
  let allowed = false;
  let requests = 0;
  Object.defineProperty(media, "muted", {
    get() { return silent; },
    set(value) {
      silent = value;
      if (!silent && !allowed) this.paused = true;
    },
  });
  media.play = async () => {
    requests++;
    if (!silent && !allowed) throw new Error("Interaction required");
    media.paused = false;
  };
  v.player.querySelectorAll = () => [media];
  v.handlers.playing({target:media});
  await Promise.resolve();
  assert.equal(media.paused,false);
  assert.equal(media.muted,true);
  v.handlers.playing({target:media});
  v.handlers.settle();
  assert.equal(requests,2);
  assert.equal(v.top.deckTV("status"),"muted");
  allowed = true;
  assert.equal(v.frame.contentWindow.deckTVUnmute(),true);
  assert.equal(media.muted,false);
  assert.equal(media.paused,false);
  assert.equal(v.top.deckTV("status"),"sound");
});

test("Unmute never starts a paused video and readiness doesn't lift an autoplay mute", () => {
  const v = viewer();
  const media = movie();
  media.paused = true;
  v.player.querySelectorAll = () => [media];
  v.send({origin:site, source:v.frame.contentWindow, data:"deck-ready"});
  assert.equal(media.muted,true);
  v.frame.contentWindow.deckTVUnmute();
  assert.equal(media.muted,false);
  assert.equal(media.paused,true);
});

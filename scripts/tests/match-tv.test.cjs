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
  const provider = {};
  const top = {};
  const frame = {contentWindow: provider, src: site + "/m/" + route};
  const page = {querySelector: () => frame, title: "SportsDeck • server"};
  const player = {body: {innerText: ""}, querySelectorAll: () => []};
  const reports = [];
  let tick;
  function install(win, location, document, parent) {
    vm.runInNewContext(code, {
      window: win, location, document, top, parent,
      addEventListener: (_, cb) => callbacks.set(win, cb),
      setInterval: cb => { tick = cb; return 1; },
      clearInterval: () => { tick = null; },
    });
  }
  install(top, {origin: home, pathname: "/sportsdeck-tvos/", hash: "#game/2"}, page, top);
  top.postMessage = (data, target) => {
    assert.equal(target, home);
    reports.push(data);
    callbacks.get(top)({origin, source: provider, data});
  };
  install(provider, {origin, pathname: "/m/" + route}, player, nested ? {} : top);
  return {page, player, frame, reports, tick: () => tick?.(), send: callbacks.get(top),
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
  v.player.querySelector = () => ({paused: false, pause: () => count++});
  v.toggle({origin: home, source: {}, data: "deck-toggle"});
  v.toggle({origin: site, source: v.top, data: "deck-toggle"});
  assert.equal(count, 0);
  v.toggle({origin: home, source: v.top, data: "deck-toggle"});
  assert.equal(count, 1);
});

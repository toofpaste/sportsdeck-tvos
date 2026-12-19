const {test} = require("node:test");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
const path = require("node:path");
const source = fs.readFileSync(path.join(__dirname, "../../apps/Premium/StreamEast.js"), "utf8");
const origin = "https://v2.streameast.ph";
const game = "/nba/stars-waves/";
const signIn = "https://auth.streamea.st/login/?return_to=https%3A%2F%2Fv2.streameast.ph%2Fconnect.php%3Fredirect%3D%252Fnba%252Fstars-waves%252F";

function site({pathname = game, login, account, membership} = {}) {
  const navigations = [];
  const location = {protocol: "https:", href: origin + pathname, assign: url => navigations.push(url)};
  const document = {
    readyState: "complete",
    querySelector(selector) {
      if (selector.startsWith("#se-live-matches")) return {};
      if (selector.includes("se-chrome__cta") && login) return {href:login};
      if (selector.includes("/my-account") && account) return {};
      if (selector.includes("data-se-stream-user-premium") && membership)
        return {dataset:{seStreamUserPremium:membership}};
    },
    querySelectorAll(selector) {
      if (selector === ".m-card--live") return [{
        href:game, dataset:{teamNames:"Stars|Waves"}, matches:() => true
      }];
      return [{href:game + "4", querySelector:() => null, textContent:"Stars HD"}];
    }
  };
  const read = vm.runInNewContext("(" + source + ")", {URL, location, document});
  return {read, navigations};
}

test("A mobile login link cannot suppress the public schedule or prove sign-in", () => {
  for (const account of [true, false]) {
    const page = site({pathname:"/", login:signIn, account}).read("home");
    assert.equal(page.state, "home");
    assert.equal(page.signedIn, account);
    assert.equal(page.guest, !account);
    assert.equal(page.rows[0].path, game);
  }
});

test("Guest links and inactive memberships do not unlock Premium", () => {
  for (const command of ["game", "status", "fullscreen", "toggle", "unmute", "pip", "pipStatus", "restore", "iosFullscreen"]) {
    assert.equal(site({login:signIn, membership:"0"}).read(command).state, "guest");
    assert.equal(site({account:true, membership:"0"}).read(command).state, "membership");
  }
  const feeds = site({membership:"1", login:signIn}).read("game");
  assert.equal(feeds.state, "game");
  assert.equal(feeds.rows[0].path, game + "4");
});

test("Only the published first-party login link back to this exact game can be followed", () => {
  const allowed = site({login:signIn});
  allowed.read("connect");
  assert.deepEqual(allowed.navigations, [signIn]);
  for (const login of [undefined, signIn.replace("stars", "other"), signIn + "&extra=1",
    signIn.replace("auth.streamea.st", "other.test"), signIn.replace("streameast.ph", "other.test")]) {
    const page = site({login});
    page.read("connect");
    assert.deepEqual(page.navigations, []);
  }
});

test("Premium fullscreen clears both headers, repairs clipped parents and preserves the running video", () => {
  function element(doc, parent) {
    const rules = new Map();
    return {ownerDocument:doc, parentElement:parent, contains:() => false, style:{
      setProperty(name, value, priority) {rules.set(name, [value, priority]);},
      getPropertyValue(name) {return rules.get(name)?.[0];},
      getPropertyPriority(name) {return rules.get(name)?.[1];}
    }};
  }
  const outer = {}, inner = {};
  const nav = element(outer), bar = element(inner);
  const main = element(outer);
  const root = element(outer, main);
  const frame = element(outer, root);
  const wrapper = element(inner);
  const video = Object.assign(element(inner, wrapper), {paused:false, videoWidth:1920, volume:1});
  outer.querySelector = selector => selector === "#se-player-root" ? root : null;
  outer.querySelectorAll = () => [nav];
  root.querySelector = selector => selector === "iframe#iframe" ? frame : null;
  frame.contentDocument = inner;
  inner.querySelector = selector => selector === "video" ? video : null;
  inner.querySelectorAll = () => [bar];
  const read = vm.runInNewContext("(" + source + ")", {
    URL, document:outer, location:{protocol:"https:", href:origin + game + "3"}
  });
  assert.equal(read("status").playing, true);
  assert.equal(video.style.getPropertyValue("object-fit"), "contain");
  main.style.setProperty("transform", "translateY(90px)", "important");
  nav.style.setProperty("display", "block", "important");
  video.style.setProperty("height", "50vh", "important");
  assert.equal(read("fullscreen", true).playing, true);
  for (const node of [main, root, frame, wrapper, video]) {
    assert.equal(node.style.getPropertyValue("transform"), "none");
    assert.equal(node.style.getPropertyValue("contain"), "none");
    assert.equal(node.style.getPropertyValue("inset"), "0px");
    assert.equal(node.style.getPropertyValue("width"), "100vw");
    assert.equal(node.style.getPropertyValue("height"), "100vh");
  }
  for (const header of [nav, bar]) assert.equal(header.style.getPropertyValue("display"), "none");
  assert.equal(video.style.getPropertyValue("object-fit"), "cover");
  assert.equal(read("fullscreen").playing, true);
  assert.equal(video.style.getPropertyValue("object-fit"), "contain");
});

function picturePlayer(overrides = {}) {
  const doc = {pictureInPictureEnabled:true};
  const changes = [];
  const video = {
    ownerDocument: doc, paused:false, ended:false, videoWidth:1920, webkitPresentationMode:"inline",
    webkitSupportsPresentationMode: mode => mode === "picture-in-picture",
    webkitSetPresentationMode(mode) { changes.push(mode); this.webkitPresentationMode = mode; },
    ...overrides
  };
  doc.querySelector = selector => selector === "video" ? video : null;
  const frame = {contentDocument:doc};
  const root = {querySelector:selector => selector === "iframe#iframe" ? frame : null};
  const document = {querySelector:selector => selector === "#se-player-root" ? root : null};
  const read = vm.runInNewContext("(" + source + ")", {
    URL, document, location:{protocol:"https:", href:origin + game + "3"}
  });
  return {read, doc, video, frame, changes};
}

test("PiP enters and restores the same playing video once, including a nested player", () => {
  const {read, changes, video} = picturePlayer();
  assert.equal(read("pipStatus").state, "inline");
  assert.equal(read("pip").state, "requested");
  assert.equal(read("pipStatus").state, "pip");
  assert.equal(read("pip").state, "pip");
  assert.equal(read("restore").state, "inline");
  read("restore");
  assert.deepEqual(changes, ["picture-in-picture", "inline"]);
  assert.equal(video.paused, false);
});

test("iOS can still open system fullscreen on the original video when direct PiP fails", () => {
  let calls = 0;
  const {read, video, changes} = picturePlayer({
    webkitEnterFullscreen() { calls++; this.webkitDisplayingFullscreen = true; },
    webkitSupportsPresentationMode: () => false
  });
  assert.equal(read("pip").state, "unavailable");
  assert.equal(read("iosFullscreen").state, "requested");
  assert.equal(read("pipStatus").state, "system");
  for (const command of ["iosFullscreen", "status", "fullscreen", "pip", "restore"])
    assert.equal(read(command).state, "system");
  assert.equal(calls, 1);
  assert.equal(video.playsInline, undefined);
  assert.equal(video.paused, false);
  assert.deepEqual(changes, []);
  video.webkitPresentationMode = "picture-in-picture";
  assert.equal(read("status").state, "pip");
  video.webkitPresentationMode = "inline";
  video.webkitDisplayingFullscreen = false;
  assert.equal(read("pipStatus").state, "inline");
});

test("iOS fullscreen detects a refused request and never starts paused video", () => {
  const {read, video, changes} = picturePlayer({
    webkitSupportsPresentationMode: mode => mode === "fullscreen"
  });
  video.paused = true;
  assert.equal(read("iosFullscreen").state, "paused");
  video.paused = false;
  video.webkitEnterFullscreen = () => { throw Error("denied"); };
  assert.equal(read("iosFullscreen").state, "unavailable");
  assert.equal(read("pipStatus").state, "inline");
  delete video.webkitEnterFullscreen;
  assert.equal(read("iosFullscreen").state, "requested");
  assert.equal(read("pipStatus").state, "system");
  assert.deepEqual(changes, ["fullscreen"]);
});

test("PiP respects pause, missing media, permissions and unsupported frames", () => {
  for (const options of [{paused:true}, {ended:true}, {videoWidth:0}]) {
    const {read, changes} = picturePlayer(options);
    assert.equal(read("pip").state, "paused");
    assert.deepEqual(changes, []);
  }
  for (const options of [{disablePictureInPicture:true}, {webkitSupportsPresentationMode:() => false},
    {webkitSetPresentationMode:() => {throw Error("denied");}}]) {
    const {read, changes} = picturePlayer(options);
    assert.equal(read("pip").state, "unavailable");
    assert.deepEqual(changes, []);
  }
  const {read, doc, frame, changes} = picturePlayer();
  doc.pictureInPictureEnabled = false;
  assert.equal(read("pip").state, "unavailable");
  frame.contentDocument = null;
  assert.equal(read("pip").state, "unavailable");
  assert.deepEqual(changes, []);
});

test("PiP also uses the standard API and detects an asynchronous refusal", async () => {
  const {read, doc, video} = picturePlayer({webkitSetPresentationMode:undefined});
  video.requestPictureInPicture = async () => {throw Error("denied");};
  assert.equal(read("pip").state, "requested");
  await Promise.resolve();
  assert.equal(read("pipStatus").state, "inline");
  video.requestPictureInPicture = async () => {doc.pictureInPictureElement = video;};
  doc.exitPictureInPicture = async () => {doc.pictureInPictureElement = null;};
  assert.equal(read("pip").state, "requested");
  assert.equal(read("pipStatus").state, "pip");
  read("restore");
  assert.equal(read("pipStatus").state, "inline");
});

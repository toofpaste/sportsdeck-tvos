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
  for (const command of ["game", "status", "toggle", "unmute"]) {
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

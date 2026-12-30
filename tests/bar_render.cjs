// Lays out the bar's page (tests/bar_test.lua writes it to the file named on
// the command line) in Chromium, standing in for WebKit, and checks the
// layout's zones where only a real browser lays them out: a side wider
// than its half keeps its whole width, and the center zone moves over to
// clear it, so nothing overlaps; only the title gives way. A hover lights
// only the item's own cell, not the rest of its click target.
//
// Needs Playwright with Chromium, and skips with a note without it.

const assert = require("assert");
const path = require("path");

let chromium;
try {
  ({ chromium } = require("playwright"));
} catch {
  console.log("SKIP the bar's zones in a browser: no Playwright");
  process.exit(0);
}

const workspaces = ["in", "design doc", "dotfiles", "planning", "standup", "recipes"].map((n, i) => ({ n, occupied: true, current: i === 1 }));
const icons = {
  source: { label: "DVO", name: "Dvorak" },
  awake: { on: true },
  mic: { muted: false },
  volume: { level: "mid", muted: false, text: "45%" },
  wifi: { on: true, bars: 3, name: "home" },
  network: { kind: "wifi" },
  battery: { percent: 84, charging: true, text: "84%" },
  sysmon: { text: "23%", tone: "normal" },
};
// Four clocks, so the right side is wide.
const clockFiles = [{ path: "clocks.json", text: JSON.stringify({ clocks: ["America/Los_Angeles", "America/New_York", "Asia/Tokyo"] }) }];

(async () => {
  const browser = await chromium.launch();
  try {
    const context = await browser.newContext({ viewport: { width: 1100, height: 36 }, timezoneId: "Europe/Dublin", locale: "en-US" });
    const tab = await context.newPage();
    const errors = [];
    tab.on("pageerror", (e) => errors.push(e.message));
    await tab.clock.setFixedTime(new Date("2026-10-26T09:30:00Z"));
    await tab.goto("file://" + path.resolve(process.argv[2]));
    // An element's box, and how far its content runs: the boxes of every
    // element in it (not their click targets, which reach past it).
    const box = (id) => tab.evaluate((i) => {
      const e = document.getElementById(i);
      const r = e.getBoundingClientRect();
      const inner = [...e.querySelectorAll("*")].map((c) => c.getBoundingClientRect()).filter((b) => b.width > 0);
      return {
        left: r.left,
        right: r.right,
        width: r.width,
        height: r.height,
        from: Math.min(r.left, ...inner.map((b) => b.left)),
        to: Math.max(r.right, ...inner.map((b) => b.right)),
        content: e.scrollWidth,
      };
    }, id);
    const update = (s) => tab.evaluate((st) => window.tide.update(st), s);

    // The workspaces centered, the title at the left, and a right side
    // wider than its half.
    await update({
      uuid: "A",
      workspaces,
      title: "A long document title that has to give way — Notes",
      icons,
      clockFiles,
      barLayout: [
        { id: "logo", zone: "left", shown: true },
        { id: "title", zone: "left", shown: true },
        { id: "workspaces", zone: "center", shown: true },
        { id: "icons", zone: "right", shown: true },
      ],
    });
    const left = await box("left");
    const center = await box("center");
    const right = await box("right");
    const title = await box("title-text");
    assert.ok(right.width > (1100 - center.width) / 2 - 24, `the right side is wider than its half (${right.width})`);
    assert.ok(right.from >= right.left - 0.5 && right.to <= right.right + 0.5,
      `the right side keeps its whole width (${right.from}..${right.to} in ${right.left}..${right.right})`);
    assert.ok((await box("clocks")).height <= 26, "its clocks on one line");
    assert.ok(Math.round(right.right) <= 1100, "and stays on the bar");
    assert.ok(center.to <= right.from, `the center clears the right side (${center.right} > ${right.left})`);
    assert.ok(center.from >= left.to, `and the left (${center.left} < ${left.right})`);
    assert.ok(center.width >= (await box("workspaces")).width, "every chip shows");
    assert.ok(title.content > title.width, "the title gives way, cut short");

    // The default layout: the title centered between the sides.
    await update({ uuid: "A", workspaces: workspaces.slice(0, 2), title: "Notes", icons: {}, clockFiles });
    const c = await box("center");
    assert.ok(Math.abs((c.left + c.right) / 2 - 550) < 1, `centered (${c.left}..${c.right})`);
    // Two centered items (workspaces and title): workspaces stays right-
    // aligned from the bar's middle whether the title is shown or empty.
    const pairLayout = [
      { id: "logo", zone: "left", shown: true },
      { id: "workspaces", zone: "center", shown: true },
      { id: "title", zone: "center", shown: true },
      { id: "icons", zone: "right", shown: true },
      { id: "clocks", zone: "right", shown: true },
    ];
    await update({ uuid: "A", workspaces: workspaces.slice(0, 2), title: "Notes — Document", icons: {}, clockFiles, barLayout: pairLayout });
    const wsWithTitle = await box("workspaces");
    assert.ok(Math.abs(550 - 4 - wsWithTitle.right) <= 1, `workspaces (${wsWithTitle.right}) should end 4px before middle (550)`);
    await update({ uuid: "A", workspaces: workspaces.slice(0, 2), title: "", icons: {}, clockFiles, barLayout: pairLayout });
    const wsEmptyTitle = await box("workspaces");
    assert.ok(Math.abs(wsEmptyTitle.left - wsWithTitle.left) <= 0.5 && Math.abs(wsEmptyTitle.right - wsWithTitle.right) <= 0.5,
      `workspaces shifted with empty title: ${wsWithTitle.left}..${wsWithTitle.right} -> ${wsEmptyTitle.left}..${wsEmptyTitle.right}`);
    // The clocks' click target reaches the bar's right edge, but their
    // hover lights only their own cell, as every item's does.
    await update({ uuid: "A", workspaces: workspaces.slice(0, 2), title: "Notes", icons: {}, clockFiles });
    const [hit, lit] = await tab.evaluate(() => {
      const clocks = document.getElementById("clocks");
      const at = (pseudo) => -parseFloat(getComputedStyle(clocks, pseudo).right);
      return [at("::before"), at("::after")];
    });
    assert.ok(hit > 4, `the clocks' click target reaches the bar's edge (${hit}px)`);
    assert.ok(lit <= 4, `but their hover stops by their cell (${lit}px)`);

    // An attention icon's expanded ::before target spans the chip's full height
    // and halfway across the 5px gap to its neighbors, focusing the window.
    await tab.evaluate(() => {
      window.__sent = [];
      window.webkit = { messageHandlers: { tide: { postMessage: (m) => window.__sent.push(m) } } };
    });
    const iconSvg = "data:image/svg+xml," + encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16"><rect width="16" height="16" fill="#2f7de1"/></svg>');
    await update({
      uuid: "A",
      workspaces: [{ n: "in", occupied: true, current: true, urgent: true, apps: ["com.a", "com.b"], wins: [11, 22] }],
      app_icons: { "com.a": iconSvg },
      title: "",
      icons: {},
      clockFiles,
    });
    const targets = await tab.evaluate(() => {
      const [first, second] = document.querySelectorAll("#workspaces button .app.win");
      const r1 = first.getBoundingClientRect();
      const r2 = second.getBoundingClientRect();
      const hitAt = (x, y) => {
        const el = document.elementFromPoint(x, y);
        const app = el?.closest(".app.win");
        return app === first ? 1 : app === second ? 2 : 0;
      };
      return {
        ringW: Math.round(r1.width),
        ringH: Math.round(r1.height),
        above: hitAt((r1.left + r1.right) / 2, r1.top - 2),
        below: hitAt((r1.left + r1.right) / 2, r1.bottom + 2),
        rightGap: hitAt(r1.right + 2, (r1.top + r1.bottom) / 2),
        leftGap2: hitAt(r2.left - 2, (r2.top + r2.bottom) / 2),
        clickX: (r1.left + r1.right) / 2,
        clickY: r1.top - 2,
      };
    });
    assert.strictEqual(targets.ringW, 20, "ring box is 20px wide");
    assert.strictEqual(targets.ringH, 20, "ring box is 20px tall");
    assert.strictEqual(targets.above, 1, "2px above ring hits icon 1");
    assert.strictEqual(targets.below, 1, "2px below ring hits icon 1");
    assert.strictEqual(targets.rightGap, 1, "2px into gap hits icon 1");
    assert.strictEqual(targets.leftGap2, 2, "2px left of icon 2 hits icon 2");
    await tab.mouse.click(targets.clickX, targets.clickY);
    const sent = await tab.evaluate(() => window.__sent);
    assert.deepStrictEqual(sent, [{ uuid: "A", focus: 11 }], "clicking above the ring focuses window 11, not the workspace");

    // In macOS's non-key bar window, clicking latches WebKit's :hover until
    // another click lands in the bar. Hover must follow bar.js's .hover class
    // alone, so :hover without .hover stays unhighlighted and .hover lights up.
    await update({
      uuid: "A",
      workspaces: [{ n: "in", occupied: true, current: true, urgent: true, apps: ["com.a"], wins: [11] }],
      app_icons: { "com.a": iconSvg },
      title: "Notes",
      icons,
      clockFiles,
    });
    for (const [selector, pseudo] of [
      ["#clocks", "::after"],
      ["#logo", "::after"],
      ["#workspaces button", "::after"],
      ["#icons > button.icon", "::after"],
      ["#workspaces button .app.win", "::before"],
    ]) {
      const pt = await tab.evaluate((sel) => {
        const el = document.querySelector(sel);
        const r = el.getBoundingClientRect();
        // On a chip with an app icon, click its label so the chip itself takes :hover.
        const box = sel === "#workspaces button" ? el.querySelector(".n").getBoundingClientRect() : r;
        return { x: (box.left + box.right) / 2, y: (box.top + box.bottom) / 2 };
      }, selector);
      await tab.evaluate(() => window.tide.pointer(null));
      await tab.mouse.click(pt.x, pt.y);
      const state = await tab.evaluate(({ sel, ps, x, y }) => {
        const el = document.querySelector(sel);
        const bg = () => getComputedStyle(el, ps).backgroundColor;
        const latched = { matchedHover: el.matches(":hover"), hasClass: el.classList.contains("hover"), bg: bg() };
        window.tide.pointer(x, y);
        const lit = { hasClass: el.classList.contains("hover"), bg: bg() };
        window.tide.pointer(null);
        const cleared = { matchedHover: el.matches(":hover"), hasClass: el.classList.contains("hover"), bg: bg() };
        return { latched, lit, cleared };
      }, { sel: selector, ps: pseudo, x: pt.x, y: pt.y });
      assert.strictEqual(state.latched.matchedHover, true, `${selector} should match :hover after click`);
      assert.strictEqual(state.latched.hasClass, false, `${selector} should not have .hover before tide.pointer`);
      assert.strictEqual(state.latched.bg, "rgba(0, 0, 0, 0)", `${selector}${pseudo} should stay clear on :hover alone`);
      assert.strictEqual(state.lit.hasClass, true, `${selector} should get .hover from tide.pointer`);
      assert.notStrictEqual(state.lit.bg, "rgba(0, 0, 0, 0)", `${selector}${pseudo} should light up on .hover`);
      assert.strictEqual(state.cleared.matchedHover, true, `${selector} still matches :hover while pointer sits there`);
      assert.strictEqual(state.cleared.hasClass, false, `${selector} loses .hover on tide.pointer(null)`);
      assert.strictEqual(state.cleared.bg, "rgba(0, 0, 0, 0)", `${selector}${pseudo} should clear on tide.pointer(null) even while :hover is latched`);
    }

    // Double-clicking the title (which maximizes) or dragging across the clocks
    // must not leave text selected in the bar.
    const titleBox = await box("title-text");
    await tab.mouse.dblclick((titleBox.left + titleBox.right) / 2, 18);
    const clocksBox = await box("clocks");
    await tab.mouse.move(clocksBox.left + 4, 18);
    await tab.mouse.down();
    await tab.mouse.move(clocksBox.right - 4, 18);
    await tab.mouse.up();
    const sel = await tab.evaluate(() => ({
      text: window.getSelection().toString(),
      userSelect: getComputedStyle(document.body).userSelect,
    }));
    assert.strictEqual(sel.userSelect, "none", "bar body disables text selection");
    assert.strictEqual(sel.text, "", "double-clicking title or dragging clocks selects no text");

    assert.deepStrictEqual(errors, []);
    await context.close();
  } finally {
    await browser.close();
  }
  console.log("bar zones: ok");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});

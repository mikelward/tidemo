// Runs the settings page's bundled script (tests/settings_test.lua writes it
// to the file named on the command line) against a small fake DOM, and
// checks its changes reach tide as clocks.local.json's new text.

const fs = require("fs");
const vm = require("vm");
const assert = require("assert");

class Element {
  constructor(tag) {
    this.tag = tag;
    this.children = [];
    this.textContent = "";
    this.value = "";
    this.disabled = false;
    this.attrs = {};
    this.listeners = {};
  }
  append(...xs) {
    for (const x of xs) this.children.push(x);
  }
  replaceChildren() {
    this.children = [];
  }
  setAttribute(k, v) {
    this.attrs[k] = v;
  }
  addEventListener(type, fn) {
    this.listeners[type] = fn;
  }
  getAttribute(k) {
    return this.attrs[k] ?? null;
  }
  // The keyboard's on it, as the document's activeElement says. A browser
  // won't focus a disabled control.
  focus() {
    if (!this.disabled) sandbox.document.activeElement = this;
  }
}

// The first element under any of the page's ids whose `name` attribute is
// `value`, as querySelector('[name="value"]') finds it.
function find(name, value) {
  const walk = (e) => {
    if (!e || typeof e !== "object") return null;
    if (e.attrs?.[name] === value) return e;
    for (const c of e.children ?? []) {
      const got = walk(c);
      if (got) return got;
    }
    return null;
  };
  for (const root of Object.values(ids)) {
    const got = walk(root);
    if (got) return got;
  }
  return null;
}

const ids = {};
const sent = [];
// The document's own listeners, such as keydown for Up and Down.
const docListeners = {};
const sandbox = {
  document: {
    createElement: (tag) => new Element(tag),
    getElementById: (id) => (ids[id] ??= new Element(id)),
    addEventListener: (type, fn) => {
      docListeners[type] = fn;
    },
    activeElement: null,
    querySelector: (sel) => {
      const m = sel.match(/^\[([\w-]+)="((?:\\.|[^"\\])*)"\]$/);
      if (!m) throw new SyntaxError(`Invalid selector: ${sel}`);
      return find(m[1], m[2].replace(/\\(.)/g, "$1"));
    },
  },
  Intl,
  Date,
  Math,
  JSON,
  Number,
  String,
  Object,
  Array,
  Error,
  Map,
  Set,
};
sandbox.window = sandbox;
// The window's own listeners, such as focus for the Setup checklist.
const windowListeners = {};
sandbox.addEventListener = (type, fn) => {
  windowListeners[type] = fn;
};
sandbox.webkit = { messageHandlers: { tide: { postMessage: (m) => sent.push(JSON.parse(JSON.stringify(m))) } } };
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[2], "utf8"), sandbox);

const rows = () => ids["clock-list"].children.filter((li) => li.className !== "local");
const zones = () => rows().map((li) => li.children[0].textContent);
const press = (input, key) => input.listeners.keydown({ key, target: input });
const lastWrite = () => JSON.parse(sent[sent.length - 1].write);

// No files: tide's defaults, and local last.
sandbox.tide.update({ clockFiles: [] });
assert.deepStrictEqual(zones(), ["America/Los_Angeles", "America/New_York", "Europe/London"]);
assert.match(ids.source.textContent, /tide's defaults/);
assert.match(ids["clock-list"].children.at(-1).textContent, /\(local\)$/);

// Adding a zone copies the defaults into clocks.local.json, with the new
// one last, labeled with its city.
const add = ids["add-zone"];
add.value = "Asia/Tokyo";
press(add, "Enter");
assert.deepStrictEqual(lastWrite().map((c) => c.zone).at(-1), "Asia/Tokyo");
assert.deepStrictEqual(lastWrite().at(-1), { zone: "Asia/Tokyo", label: "Tokyo" });
assert.strictEqual(add.value, "", "the box empties once it's added");

// A zone Intl doesn't know, or one listed already, is refused, and nothing
// is written.
const before = sent.length;
add.value = "Mars/Base";
press(add, "Enter");
assert.match(ids.error.textContent, /unknown time zone Mars\/Base/);
add.value = "Europe/London";
press(add, "Enter");
assert.match(ids.error.textContent, /listed already/);
assert.strictEqual(sent.length, before);

// tide hands the saved file back; the page shows it.
const saved = JSON.stringify({ clocks: [{ zone: "Asia/Tokyo", label: "TYO" }, { zone: "Europe/London", label: "LON" }], hour24: false });
sandbox.tide.update({ clockFiles: { local: saved } });
assert.deepStrictEqual(zones(), ["Asia/Tokyo", "Europe/London"]);
assert.match(ids.source.textContent, /clocks\.local\.json/);
assert.strictEqual(ids.error.textContent, "");

// Relabel, move and remove, each keeping the file's switches. Each change
// redraws the rows, so each is found afresh.
const row = (zone) => rows().find((li) => li.children[0].textContent === zone);
for (const li of rows()) assert.strictEqual(li.children.length, 6, "a zone, its label, Bar, left, right and remove");
assert.strictEqual(row("Asia/Tokyo").children[3].disabled, true, "the first can't move left");
row("Asia/Tokyo").children[1].value = "abbr";
press(row("Asia/Tokyo").children[1], "Enter");
assert.deepStrictEqual(lastWrite(), { clocks: [{ zone: "Asia/Tokyo", label: "abbr" }, { zone: "Europe/London", label: "LON" }], hour24: false });
// Bar takes a clock out of the bar, keeping it in the dashboard's panel,
// and puts it back (tide SPEC.md §7.3).
const barBox = (zone) => row(zone).children[2].children[0];
assert.strictEqual(barBox("Asia/Tokyo").checked, true, "every clock is in the bar to start with");
barBox("Asia/Tokyo").checked = false;
barBox("Asia/Tokyo").listeners.change();
assert.deepStrictEqual(lastWrite(), { clocks: [{ zone: "Asia/Tokyo", label: "abbr", bar: false }, { zone: "Europe/London", label: "LON" }], hour24: false });
assert.strictEqual(barBox("Asia/Tokyo").checked, false);
barBox("Asia/Tokyo").checked = true;
barBox("Asia/Tokyo").listeners.change();
assert.deepStrictEqual(lastWrite(), { clocks: [{ zone: "Asia/Tokyo", label: "abbr" }, { zone: "Europe/London", label: "LON" }], hour24: false });
row("Europe/London").children[3].listeners.click();
assert.deepStrictEqual(lastWrite().clocks.map((c) => c.zone), ["Europe/London", "Asia/Tokyo"]);
row("Asia/Tokyo").children[5].listeners.click();
assert.deepStrictEqual(lastWrite(), { clocks: [{ zone: "Europe/London", label: "LON" }], hour24: false });

// Two changes before tide hands the saved file back both stick: the page
// shows the first at once, and the second builds on it.
const three = [
  { zone: "Asia/Tokyo", label: "TYO" },
  { zone: "Europe/London", label: "LON" },
  { zone: "America/Denver", label: "DEN" },
];
sandbox.tide.update({ clockFiles: { local: JSON.stringify(three) } });
row("Asia/Tokyo").children[5].listeners.click();
row("Europe/London").children[5].listeners.click();
assert.deepStrictEqual(lastWrite(), [{ zone: "America/Denver", label: "DEN" }]);
assert.deepStrictEqual(zones(), ["America/Denver"]);

// A shared clocks.json, with no local file, is the list to start from.
sandbox.tide.update({ clockFiles: { shared: '[{"zone": "America/Denver", "label": "DEN"}]' } });
assert.deepStrictEqual(zones(), ["America/Denver"]);
assert.match(ids.source.textContent, /shared with tide/);

// A file that doesn't parse can't be changed here, and the page says so.
sandbox.tide.update({ clockFiles: { local: "[{" } });
assert.deepStrictEqual(zones(), []);
assert.match(ids.error.textContent, /clocks\.local\.json: line 1/);
assert.strictEqual(add.disabled, true);

// The muted apps and sites, each with an Unmute button that tells tide.
const muted = () => ids["muted-list"].children;
sandbox.tide.update({ clockFiles: [], muted: [] });
assert.strictEqual(muted().length, 1);
assert.strictEqual(muted()[0].textContent, "Nothing is muted.");
sandbox.tide.update({ clockFiles: [], muted: ["com.example.chat", "site:chat.example.com"] });
assert.deepStrictEqual(muted().map((li) => li.children[0].textContent), ["com.example.chat", "chat.example.com"]);
for (const li of muted()) assert.strictEqual(li.children.length, 2, "an entry and Unmute");
sent.length = 0;
muted()[1].children[1].listeners.click();
assert.deepStrictEqual(sent, [{ unmute: "site:chat.example.com" }]);
assert.strictEqual(muted()[1].children[1].attrs["aria-label"], "Unmute chat.example.com");

// Start at login: tide's startup.json and startup.local.json, through
// tide's own functions. No files: nothing runs, and the first command
// added saves startup.local.json.
const commands = () => ids["startup-list"].children.map((li) => li.children[0]?.textContent ?? li.textContent);
const lastStartup = () => JSON.parse(sent.filter((m) => m.writeStartup).at(-1).writeStartup);
sandbox.tide.update({ clockFiles: [], startupFiles: [], muted: [] });
assert.deepStrictEqual(commands(), ["Nothing runs at login."]);
assert.match(ids["startup-source"].textContent, /startup\.local\.json/);
const addCommand = ids["add-command"];
addCommand.value = "  google-calendar  ";
press(addCommand, "Enter");
assert.deepStrictEqual(lastStartup(), { commands: ["google-calendar"] });
assert.strictEqual(addCommand.value, "", "the box empties once it's added");
assert.deepStrictEqual(commands(), ["google-calendar"], "shown at once");

// A command with shell syntax, or one listed already, is refused, says
// why, and writes nothing.
sent.length = 0;
addCommand.value = "open -a $HOME/x";
press(addCommand, "Enter");
assert.match(ids["startup-error"].textContent, /no shell/);
addCommand.value = "google-calendar";
press(addCommand, "Enter");
assert.match(ids["startup-error"].textContent, /listed already/);
assert.deepStrictEqual(sent, []);

// A shared startup.json is the list to start from; the first change copies
// it into startup.local.json, keeping that file's other keys.
sandbox.tide.update({
  clockFiles: [],
  startupFiles: { shared: '{"commands": ["google-calendar", "google-chat"]}', local: '{"note": 1}' },
});
assert.deepStrictEqual(commands(), ["google-calendar", "google-chat"]);
assert.match(ids["startup-source"].textContent, /shared with tide/);
// settings_test.lua checks the stylesheet gives a row this many columns.
for (const li of ids["startup-list"].children) assert.strictEqual(li.children.length, 4, "a command, up, down and remove");
const cmdRow = (c) => ids["startup-list"].children.find((li) => li.children[0].textContent === c);
// Up, down and remove each drawn as tide's icon for it.
assert.deepStrictEqual(cmdRow("google-calendar").children.slice(1).map((b) => b.attrs["data-icon"]), ["up", "down", "delete"]);
assert.strictEqual(cmdRow("google-calendar").children[1].disabled, true, "the first can't move up");
cmdRow("google-chat").children[1].listeners.click();
assert.deepStrictEqual(lastStartup(), { note: 1, commands: ["google-chat", "google-calendar"] });
cmdRow("google-calendar").children[3].listeners.click();
assert.deepStrictEqual(lastStartup(), { note: 1, commands: ["google-chat"] });

// A startup file that doesn't parse can't be changed here.
sandbox.tide.update({ clockFiles: [], startupFiles: { local: "{" } });
assert.match(ids["startup-error"].textContent, /startup\.local\.json/);
assert.strictEqual(addCommand.disabled, true);

// Clipboard: tide's clipboard.json and clipboard.local.json, through
// tide's own functions. No files: tide's defaults.
const clip = (id) => sandbox.document.getElementById(id);
const lastClipboard = () => JSON.parse(sent.filter((m) => m.writeClipboard).at(-1).writeClipboard);
sandbox.tide.update({ clockFiles: [], startupFiles: [], clipboardFiles: [], clipboardCount: 3 });
assert.strictEqual(clip("clipboard-summary").textContent, "Keeps the newest 100 copies, for 7 days. 3 copies kept now.");
assert.strictEqual(clip("clipboard-history").textContent, "History on");
assert.strictEqual(clip("clipboard-max").textContent, "100");
assert.strictEqual(clip("clipboard-age").textContent, "7 days");
assert.strictEqual(clip("clipboard-clear").disabled, false);
clip("clipboard-more").listeners.click();
assert.strictEqual(JSON.stringify(lastClipboard()), JSON.stringify({ maxItems: 200 }), "+ steps to the next mark");
assert.strictEqual(clip("clipboard-max").textContent, "200", "shown at once");
clip("clipboard-longer").listeners.click();
assert.strictEqual(JSON.stringify(lastClipboard()), JSON.stringify({ maxItems: 200, maxAgeDays: 14 }), "the days step to their next mark");
assert.strictEqual(clip("clipboard-age").textContent, "14 days");
clip("clipboard-history").listeners.click();
assert.strictEqual(JSON.stringify(lastClipboard()), JSON.stringify({ maxItems: 200, maxAgeDays: 14, history: false }), "builds on the changes before");
assert.match(clip("clipboard-summary").textContent, /^Off: new copies aren't kept/);
// A shared file's keys apply, and the local file overrides them one by one.
sandbox.tide.update({ clockFiles: [], clipboardFiles: { shared: '{"maxItems": 25, "history": false, "maxAgeDays": 1}', local: '{"history": true}' }, clipboardCount: 0 });
assert.strictEqual(clip("clipboard-max").textContent, "25");
assert.strictEqual(clip("clipboard-age").textContent, "1 day");
assert.strictEqual(clip("clipboard-shorter").disabled, true, "a day is the fewest");
assert.strictEqual(clip("clipboard-history").textContent, "History on");
assert.strictEqual(clip("clipboard-fewer").disabled, true, "25 is the lowest mark");
assert.strictEqual(clip("clipboard-clear").disabled, true, "nothing to clear");
clip("clipboard-fewer").listeners.click();
// A file that's wrong is said, and nothing can change until it's fixed.
sandbox.tide.update({ clockFiles: [], clipboardFiles: { local: '{"maxItems": 0}' }, clipboardCount: 1 });
assert.match(clip("clipboard-error").textContent, /clipboard\.local\.json: maxItems must be a whole number/);
assert.strictEqual(clip("clipboard-more").disabled, true);
assert.strictEqual(clip("clipboard-history").disabled, true);
assert.strictEqual(clip("clipboard-longer").disabled, true);
assert.strictEqual(clip("clipboard-summary").textContent, "Keeps the newest 100 copies, for 7 days. 1 copy kept now.", "no settings from tide: the defaults");
// tide keeps the last good settings in effect, and the page shows those,
// opened after the error or not.
sandbox.tide.update({ clockFiles: [], clipboardFiles: { local: "{" }, clipboardCount: 1, clipboardSettings: { history: false, maxItems: 25, maxAgeDays: 30 } });
assert.match(clip("clipboard-error").textContent, /clipboard\.local\.json/);
assert.strictEqual(clip("clipboard-history").textContent, "History off");
assert.strictEqual(clip("clipboard-max").textContent, "25");
assert.strictEqual(clip("clipboard-age").textContent, "30 days");
assert.match(clip("clipboard-summary").textContent, /^Off: new copies aren't kept/);
sent.length = 0;
clip("clipboard-clear").listeners.click();
assert.strictEqual(JSON.stringify(sent), JSON.stringify([{ clearClipboard: true }]));

// A copy made while the window is open: tide sends the count alone, and
// only the Clipboard section redraws, so a label being edited stays.
sandbox.tide.update({ clockFiles: { local: '[{"zone": "Asia/Tokyo", "label": "TYO"}]' }, clipboardFiles: [], clipboardCount: 0 });
assert.strictEqual(clip("clipboard-clear").disabled, true);
const editing = rows()[0];
editing.children[1].value = "Tok";
sandbox.tide.count(2);
assert.strictEqual(clip("clipboard-clear").disabled, false, "Clear is offered once there's something to clear");
assert.match(clip("clipboard-summary").textContent, /2 copies kept now/);
assert.strictEqual(rows()[0], editing, "the clocks aren't redrawn");
assert.strictEqual(rows()[0].children[1].value, "Tok");
sandbox.tide.count(0);
assert.strictEqual(clip("clipboard-clear").disabled, true);

// Sound, as tide's page: the output's mute, slider and level, then each
// output, the one in use lit; then the input's; and what each control asks.
{
  const out = () => ids["sound-output-volume"].children;
  const outputs = () => ids["sound-outputs"].children.map((li) => li.children[0]);
  const state = {
    output: {
      name: "MacBook Speakers", volume: 40, muted: false, can_mute: true, live: true,
      devices: [{ uid: "a", name: "MacBook Speakers", current: true }, { uid: "b", name: "Studio Display", current: false }],
    },
    input: { name: "MacBook Microphone", volume: 70, muted: true, can_mute: true, live: true, devices: [] },
  };
  sandbox.tide.update({ clockFiles: [], sound: state });
  assert.deepStrictEqual(out().map((c) => c.tag), ["button", "input", "span"]);
  assert.strictEqual(out()[0].attrs["data-icon"], "speaker-on");
  assert.strictEqual(out()[1].value, "40");
  assert.strictEqual(out()[2].textContent, "40%");
  assert.deepStrictEqual(outputs().map((b) => [b.textContent, b.attrs["aria-current"], b.attrs["data-icon"]]),
    [["MacBook Speakers", "true", "output"], ["Studio Display", "false", "output"]]);
  // The input's muted, and with no inputs listed, its heading goes.
  assert.strictEqual(ids["sound-input-volume"].children[0].attrs["data-icon"], "mic-off");
  assert.strictEqual(ids["sound-input-volume"].children[2].textContent, "0%");
  assert.strictEqual(ids["sound-input-heading"].hidden, true);
  sent.length = 0;
  outputs()[1].listeners.click();
  outputs()[0].listeners.click();
  out()[0].listeners.click();
  assert.deepStrictEqual(sent, [{ soundOutput: "b" }, { soundMute: true }], "the device in use isn't asked for again");
  // The slider sets it as it moves, and once more as it's let go; an
  // update meanwhile doesn't move it under you.
  sent.length = 0;
  const slider = out()[1];
  slider.value = "55";
  slider.listeners.input();
  assert.strictEqual(out()[2].textContent, "55%");
  sandbox.tide.sound({ ...state, output: { ...state.output, volume: 41 } });
  assert.strictEqual(out()[1], slider, "not redrawn while it's held");
  slider.listeners.change();
  assert.deepStrictEqual(sent, [{ soundVolume: 55 }, { soundVolume: 55 }]);
  sandbox.tide.sound({ ...state, output: { ...state.output, volume: 55 } });
  assert.strictEqual(out()[1].value, "55");
  // A monitor over DDC is set only once it's let go.
  sent.length = 0;
  sandbox.tide.sound({ ...state, output: { ...state.output, live: false } });
  out()[1].value = "20";
  out()[1].listeners.input();
  out()[1].listeners.change();
  assert.deepStrictEqual(sent, [{ soundVolume: 20 }]);
  // The same again draws nothing; a change draws again, keeping the
  // keyboard on the slider it was on, so arrow keys go on stepping it.
  const now = { ...state, output: { ...state.output, volume: 20, live: false } };
  sandbox.tide.sound(now);
  const before = out()[1];
  sandbox.tide.sound(JSON.parse(JSON.stringify(now)));
  assert.strictEqual(out()[1], before, "nothing new, nothing drawn");
  before.focus();
  sandbox.tide.sound({ ...now, output: { ...now.output, volume: 25 } });
  assert.notStrictEqual(out()[1], before);
  assert.strictEqual(sandbox.document.activeElement, out()[1], "the keyboard stays on the slider");
  outputs()[1].focus();
  sandbox.tide.sound({ ...now, output: { ...now.output, volume: 30 } });
  assert.strictEqual(sandbox.document.activeElement, outputs()[1], "and on a device");
  sandbox.document.activeElement = null;
  // A change while the slider's held is drawn once it's let go, even when
  // tide's answer is that same change: muted by a key mid-drag.
  out()[1].listeners.input();
  sandbox.tide.sound({ ...now, output: { ...now.output, volume: 30, muted: true } });
  assert.strictEqual(out()[0].textContent, "Mute", "held: not redrawn yet");
  out()[1].listeners.change();
  sandbox.tide.sound({ ...now, output: { ...now.output, volume: 30, muted: true } });
  assert.strictEqual(out()[0].textContent, "Unmute", "let go: the mute shows");
  // A level macOS refuses goes back to what it says, though that's what
  // was drawn before.
  const settled = { ...now, output: { ...now.output, volume: 40, muted: false, live: true } };
  sandbox.tide.sound(settled);
  out()[1].value = "41";
  out()[1].listeners.input();
  out()[1].listeners.change();
  sandbox.tide.sound(JSON.parse(JSON.stringify(settled)));
  assert.strictEqual(out()[1].value, "40", "back to macOS's level");
  assert.strictEqual(out()[2].textContent, "40%");
  // No volume control: no slider.
  sandbox.tide.sound({ output: { name: "HDMI", can_mute: false, devices: [] }, input: { devices: [] } });
  assert.strictEqual(ids["sound-output-volume"].hidden, true);
}

// Displays, as tide's page: each display's name, then its resolution and
// where it goes, ‹ and ›, Make main, and its brightness.
{
  const box = () => ids["display-list"].children;
  const row = (label) => box().find((r) => r.children?.[0]?.textContent === label);
  const state = {
    places: [
      { place: "right", label: "To the right" }, { place: "left", label: "To the left" },
      { place: "above", label: "Above" }, { place: "below", label: "Below" },
    ],
    displays: [
      { uuid: "mac", name: "Built-in", main: true, sizes: [{ w: 1147, h: 745 }, { w: 1512, h: 982, current: true }], brightness: 60 },
      { uuid: "ext", name: "LG", main: false, place: "right", sizes: [{ w: 2560, h: 1440, current: true }] },
    ],
  };
  sandbox.tide.update({ clockFiles: [], displays: state });
  assert.deepStrictEqual(box().filter((r) => r.tag === "h2").map((h) => h.textContent), ["Built-in · main", "LG"]);
  const sizeRows = box().filter((r) => r.children?.[0]?.textContent === "Resolution");
  assert.deepStrictEqual(sizeRows.map((r) => r.children[2].textContent), ["1512 × 982", "2560 × 1440"]);
  assert.deepStrictEqual(sizeRows.map((r) => [r.children[1].disabled, r.children[3].disabled]), [[false, true], [true, true]]);
  sent.length = 0;
  sizeRows[0].children[1].listeners.click();
  assert.deepStrictEqual(sent.at(-1), { displaySize: { uuid: "mac", w: 1147, h: 745 } });
  // Only the other display has a place, stepping round the four.
  assert.strictEqual(row("Place").children[2].textContent, "To the right");
  row("Place").children[3].listeners.click();
  assert.deepStrictEqual(sent.at(-1), { displayPlace: { uuid: "ext", place: "left" } });
  row("Place").children[1].listeners.click();
  assert.deepStrictEqual(sent.at(-1), { displayPlace: { uuid: "ext", place: "below" } });
  row("Main display").children[1].listeners.click();
  assert.deepStrictEqual(sent.at(-1), { displayMain: "ext" });
  // Brightness, where macOS can set it: the built-in display's alone.
  const bright = box().filter((r) => r.className === "row volume");
  assert.strictEqual(bright.length, 1);
  bright[0].children[1].value = "35";
  bright[0].children[1].listeners.input();
  assert.deepStrictEqual(sent.at(-1), { displayBrightness: { uuid: "mac", level: 35 } });
  sandbox.tide.displays({ ...state, displays: [] });
  assert.ok(box().length > 0, "not redrawn while the slider's held");
  bright[0].children[1].listeners.change();
  sandbox.tide.displays({ ...state, displays: [{ ...state.displays[1], place: undefined }] });
  assert.strictEqual(row("Place").children[2].textContent, "Elsewhere", "a mirror of the main display");
  // The same again draws nothing; a change draws again, keeping the
  // keyboard on the control it was on, so › and arrow keys go on working.
  sandbox.tide.displays(state);
  const next = row("Place").children[3];
  sandbox.tide.displays(JSON.parse(JSON.stringify(state)));
  assert.strictEqual(row("Place").children[3], next, "nothing new, nothing drawn");
  next.focus();
  sandbox.tide.displays({ ...state, displays: [state.displays[0], { ...state.displays[1], place: "left" }] });
  assert.notStrictEqual(row("Place").children[3], next);
  assert.strictEqual(sandbox.document.activeElement, row("Place").children[3], "the keyboard stays on ›");
  const brightness = () => box().find((r) => r.className === "row volume").children[1];
  brightness().focus();
  sandbox.tide.displays({ ...state, displays: [{ ...state.displays[0], brightness: 65 }, state.displays[1]] });
  assert.strictEqual(brightness().value, "65");
  assert.strictEqual(sandbox.document.activeElement, brightness(), "and on the brightness slider");
  sandbox.document.activeElement = null;
  // A level macOS refuses goes back to what it says.
  const lit = { ...state, displays: [{ ...state.displays[0], brightness: 65 }, state.displays[1]] };
  brightness().value = "70";
  brightness().listeners.input();
  brightness().listeners.change();
  sandbox.tide.displays(JSON.parse(JSON.stringify(lit)));
  assert.strictEqual(brightness().value, "65", "back to macOS's level");
  // A monitor's over DDC is set once let go.
  sandbox.tide.displays({ ...state, displays: [state.displays[0], { ...state.displays[1], brightness: 30, over_ddc: true }] });
  const ext = () => box().filter((r) => r.className === "row volume")[1].children[1];
  sent.length = 0;
  ext().value = "50";
  ext().listeners.input();
  assert.deepStrictEqual(sent, [], "not while it moves");
  ext().listeners.change();
  assert.deepStrictEqual(sent, [{ displayBrightness: { uuid: "ext", level: 50 } }]);
}

// Bluetooth, as tide's popover: On or Off, then the paired devices while
// it's on, each lit while connected, and what a click asks.
{
  const power = () => ids["bluetooth-power"].children;
  const devices = () => ids["bluetooth-devices"].children.map((li) => li.children[0]);
  const state = {
    on: true, switching: false,
    devices: [
      { address: "aa-bb-cc-dd-ee-ff", name: "Buds", connected: true, busy: false, status: "Connected" },
      { address: "11-22-33-44-55-66", name: "Mouse", connected: false, busy: false, status: "" },
    ],
  };
  sandbox.tide.update({ clockFiles: [], bluetooth: state });
  assert.strictEqual(ids["bluetooth-power"].hidden, false);
  assert.deepStrictEqual(power().map((c) => c.textContent), ["Bluetooth", "On"]);
  assert.strictEqual(power()[1].attrs["aria-pressed"], "true");
  assert.deepStrictEqual(devices().map((b) => [b.textContent, b.attrs["aria-current"], b.attrs["data-icon"]]),
    [["Buds · Connected", "true", "bluetooth"], ["Mouse", "false", "bluetooth"]]);
  assert.strictEqual(ids["bluetooth-devices-heading"].hidden, false);
  sent.length = 0;
  devices()[0].listeners.click();
  devices()[1].listeners.click();
  power()[1].listeners.click();
  assert.deepStrictEqual(sent, [
    { bluetoothDisconnect: "aa-bb-cc-dd-ee-ff" }, { bluetoothConnect: "11-22-33-44-55-66" }, { bluetoothPower: false },
  ]);
  // One connecting waits, and keeps the keyboard across the redraw.
  devices()[1].focus();
  sandbox.tide.bluetooth({ ...state, devices: [state.devices[0], { ...state.devices[1], busy: true, status: "Connecting…" }] });
  assert.strictEqual(devices()[1].textContent, "Mouse · Connecting…");
  assert.strictEqual(devices()[1].attrs["aria-disabled"], "true", "waiting, but still focusable");
  assert.strictEqual(sandbox.document.activeElement, devices()[1], "the keyboard stays on the device");
  const before = sent.length;
  devices()[1].listeners.click();
  assert.strictEqual(sent.length, before, "a busy device asks nothing");
  sandbox.document.activeElement = null;
  // Off: no devices; unread: no switch, and why.
  sandbox.tide.bluetooth({ on: false, switching: false, devices: [] });
  assert.strictEqual(power()[1].textContent, "Off");
  assert.strictEqual(devices().length, 0);
  assert.strictEqual(ids["bluetooth-devices-heading"].hidden, true);
  // A change that failed says why.
  sandbox.tide.bluetooth({ ...state, problem: "Couldn't connect Mouse: Failed to connect" });
  assert.strictEqual(ids["bluetooth-error"].textContent, "Couldn't connect Mouse: Failed to connect");
  sandbox.tide.bluetooth({ switching: false, devices: [], problem: "blueutil isn't installed" });
  assert.strictEqual(ids["bluetooth-power"].hidden, true);
  assert.strictEqual(ids["bluetooth-error"].textContent, "blueutil isn't installed");
}

// Keyboard's input sources: each one macOS has on, the one in use lit, and
// a click on another asking for it.
{
  const sources = () => ids["input-sources"].children.map((li) => li.children[0]);
  sandbox.tide.update({ clockFiles: [], inputSources: { sources: [
    { name: "U.S.", method: false, current: true }, { name: "Irish", method: false, current: false },
  ] } });
  assert.deepStrictEqual(sources().map((b) => [b.textContent, b.attrs["aria-current"]]), [["U.S.", "true"], ["Irish", "false"]]);
  assert.strictEqual(ids["input-sources-heading"].hidden, false);
  sent.length = 0;
  sources()[0].listeners.click();
  sources()[1].listeners.click();
  assert.deepStrictEqual(sent, [{ inputSource: "Irish" }], "the one in use isn't asked for again");
  sandbox.tide.inputSources({ sources: [] });
  assert.strictEqual(ids["input-sources-heading"].hidden, true);
}

// Network and Power: Wi-Fi's switch and where it's joined, how the Mac's
// online, and the battery.
{
  const power = () => ids["wifi-power"].children;
  const state = {
    network: { wifi: { on: true, line: "Joined to Home" }, online: "Online over Wi-Fi" },
    power: { battery: "Battery 84%, 2:15 left" },
  };
  sandbox.tide.update({ clockFiles: [], netpower: state });
  assert.deepStrictEqual(power().map((c) => c.textContent), ["Wi-Fi", "On"]);
  assert.strictEqual(ids["network-status"].textContent, "Joined to Home. Online over Wi-Fi.");
  assert.strictEqual(ids["battery-status"].textContent, "Battery 84%, 2:15 left");
  sent.length = 0;
  power()[1].listeners.click();
  assert.deepStrictEqual(sent, [{ wifiPower: false }]);
  power()[1].focus();
  sandbox.tide.netpower({ network: { wifi: { on: false, line: "Off" }, online: "Online over a wire" }, power: {} });
  assert.strictEqual(power()[1].textContent, "Off");
  assert.strictEqual(sandbox.document.activeElement, power()[1], "the keyboard stays on the switch");
  sandbox.document.activeElement = null;
  assert.strictEqual(ids["network-status"].textContent, "Online over a wire.", "no line for Wi-Fi that's off");
  assert.strictEqual(ids["battery-status"].textContent, "This Mac has no battery");
  sandbox.tide.netpower({ network: { online: "Offline" }, power: {} });
  assert.strictEqual(ids["wifi-power"].hidden, true, "no Wi-Fi, no switch");
}

// Notifications' Do Not Disturb on a schedule, as tide's page: Off by
// default; On shows its times and days, each change to the local file.
{
  const last = () => JSON.parse(sent.filter((m) => m.writeNotifications).at(-1).writeNotifications);
  const row = () => ids["dnd-scheduled"].children;
  const times = () => ids["dnd-times"].children;
  const days = () => ids["dnd-days"].children.slice(1);
  sandbox.tide.update({ clockFiles: [], notificationFiles: {} });
  assert.deepStrictEqual(row().map((c) => c.textContent), ["Do not disturb on a schedule", "Off"]);
  assert.strictEqual(times().length, 0);
  row()[1].listeners.click();
  assert.deepStrictEqual(last(), { dndScheduled: true });
  assert.deepStrictEqual(times().map((li) => [li.children[0].textContent, li.children[2].textContent]), [["From", "22:00"], ["To", "07:00"]]);
  times()[0].children[3].listeners.click();
  assert.strictEqual(last().dndFrom, "22:15");
  assert.deepStrictEqual(days().map((b) => [b.textContent, b.attrs["aria-pressed"]]),
    [["M", "true"], ["T", "true"], ["W", "true"], ["T", "true"], ["F", "true"], ["S", "true"], ["S", "true"]]);
  days()[6].listeners.click();
  assert.deepStrictEqual(last().dndDays, ["mon", "tue", "wed", "thu", "fri", "sat"]);
  sandbox.tide.update({ clockFiles: [], notificationFiles: { local: '{"dndFrom": "noon"}' } });
  assert.match(ids["dnd-error"].textContent, /notifications\.local\.json/);
  sandbox.tide.update({ clockFiles: [], notificationFiles: {} });
  assert.strictEqual(ids["dnd-error"].textContent, "");
  // Focus on a control whose data-key contains quotes and backslashes survives a redraw.
  const quoted = { getAttribute: (k) => (k === "data-key" ? 'grid-wallpaperLight-/tmp/my "wall"\\1.png' : null) };
  sandbox.document.activeElement = quoted;
  sandbox.tide.update({ clockFiles: [], notificationFiles: {} });
  sandbox.document.activeElement = null;
}

// Idle, as tide's page: tide's timeline Off with nothing set; On writes
// its timings, each stepped along tide's ladder, and Sleep when plugged in.
{
  const lastIdle = () => JSON.parse(sent.filter((m) => m.writeIdle).at(-1).writeIdle);
  const timeline = () => ids["idle-timeline"].children;
  const steps = () => ids["idle-steps"].children;
  sandbox.tide.update({ clockFiles: [], idleFiles: {} });
  assert.deepStrictEqual(timeline().map((c) => c.textContent), ["Use tide's idle settings", "Off"]);
  assert.strictEqual(steps().length, 0, "macOS's own has no steps");
  timeline()[1].listeners.click();
  assert.deepStrictEqual(lastIdle(), { dim: 150, lock: 300, displaysOff: 330, suspend: 1800, suspendOnAC: false });
  assert.deepStrictEqual(steps().map((li) => [li.children[0].textContent, li.children[2]?.textContent ?? li.children[1].textContent]), [
    ["Dim screens", "2 min 30 s"], ["Lock", "5 min"], ["Screens off", "5 min 30 s"], ["Sleep (on battery)", "30 min"],
    ["Sleep when plugged in", "Off"],
  ]);
  steps()[1].children[3].listeners.click();
  assert.strictEqual(lastIdle().lock, 330);
  steps()[4].children[1].listeners.click();
  assert.strictEqual(lastIdle().suspendOnAC, true);
  timeline()[1].listeners.click();
  assert.deepStrictEqual(lastIdle(), {}, "Off empties this Mac's file");
  // What the shared file sets can't be turned off here.
  sandbox.tide.update({ clockFiles: [], idleFiles: { shared: '{"lock": 600}' } });
  assert.strictEqual(timeline()[1].textContent, "On");
  assert.strictEqual(timeline()[1].disabled, true);
  assert.strictEqual(steps()[1].children[2].textContent, "10 min");
  // A file that's wrong is said, and nothing changes until it's fixed.
  sandbox.tide.update({ clockFiles: [], idleFiles: { local: '{"lock": 0}' } });
  assert.match(ids["idle-error"].textContent, /lock must be a whole number/);
  sandbox.tide.update({ clockFiles: [], idleFiles: {} });
}

// Stay awake when plugged in: off with nothing set, whether tide's
// timeline runs or not, and a click writes this Mac's awake.local.json.
{
  const lastAwake = () => JSON.parse(sent.filter((m) => m.writeAwake).at(-1).writeAwake);
  const awake = () => ids["idle-awake"].children;
  sandbox.tide.update({ clockFiles: [], idleFiles: {} });
  assert.deepStrictEqual(awake().map((c) => c.textContent), ["Stay awake when plugged in", "Off"]);
  const idleWrites = sent.filter((m) => m.writeIdle).length;
  awake()[1].listeners.click();
  assert.deepStrictEqual(lastAwake(), { pluggedIn: true });
  assert.strictEqual(awake()[1].textContent, "On");
  assert.strictEqual(sent.filter((m) => m.writeIdle).length, idleWrites, "the timeline's file untouched");
  awake()[1].listeners.click();
  assert.deepStrictEqual(lastAwake(), { pluggedIn: false });
  sandbox.tide.update({ clockFiles: [], idleFiles: { awake: '{"pluggedIn": "yes"}' } });
  assert.match(ids["idle-error"].textContent, /pluggedIn must be true or false/);
  assert.strictEqual(awake()[1].disabled, true);
  sandbox.tide.update({ clockFiles: [], idleFiles: {} });
}

// Appearance's wallpapers, light and dark, in tide's appearance files: the
// one set shows, Enter sets a typed path, the choose button asks tide for
// macOS's file dialog, and its answer is set as a typed one.
{
  const lastAppearance = () => JSON.parse(sent.filter((m) => m.writeAppearance).at(-1).writeAppearance);
  const walls = () => ids.wallpapers.children.filter((li) => li.className !== "position");
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { shared: '{"darkWallpaper": "~/night.png"}' } });
  assert.deepStrictEqual(walls().map((li) => li.children[0].textContent), ["Light wallpaper", "Dark wallpaper"]);
  assert.deepStrictEqual(walls().map((li) => li.children[1].value), ["", "~/night.png"]);
  assert.strictEqual(walls()[0].children[1].placeholder, "macOS's own");
  sent.length = 0;
  walls()[0].children[1].value = " ~/Pictures/day.jpg ";
  walls()[0].children[1].listeners.keydown({ key: "Enter" });
  assert.deepStrictEqual(lastAppearance(), { lightWallpaper: "~/Pictures/day.jpg" }, "only this Mac's own, in appearance.local.json");
  assert.strictEqual(walls()[0].children[1].value, "~/Pictures/day.jpg", "shown at once");
  // The grid's Other… asks for the file dialog, closing the grid.
  assert.strictEqual(walls()[1].children[3].attrs["data-icon"], "grid");
  walls()[1].children[3].listeners.click();
  assert.deepStrictEqual(sent.at(-1), { listWallpapers: true });
  const other = walls()[2].children[0].children.at(-1);
  assert.strictEqual(other.textContent, "Other…");
  other.listeners.click();
  assert.deepStrictEqual(sent.slice(-2), [{ wallpapersClosed: true }, { pickWallpaper: "darkWallpaper" }]);
  assert.strictEqual(walls().length, 2, "the grid's closed");
  sandbox.tide.setWallpaper("darkWallpaper", "/Library/Desktop Pictures/Sky.heic");
  assert.deepStrictEqual(lastAppearance(), { lightWallpaper: "~/Pictures/day.jpg", darkWallpaper: "/Library/Desktop Pictures/Sky.heic" });
  // A path tide wouldn't take is refused, saying why, and nothing's saved.
  const before = sent.length;
  walls()[0].children[1].value = "day.jpg";
  walls()[0].children[1].listeners.keydown({ key: "Enter" });
  assert.strictEqual(sent.length, before);
  assert.match(ids["appearance-error"].textContent, /lightWallpaper must be a file's path/);
  // A color, as tide takes one, is set: tide draws it.
  walls()[0].children[1].value = "#1a1d2e";
  walls()[0].children[1].listeners.keydown({ key: "Enter" });
  assert.strictEqual(lastAppearance().lightWallpaper, "#1a1d2e");
  // A file that's wrong is said, and nothing can be changed until it's fixed.
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: "{" } });
  assert.match(ids["appearance-error"].textContent, /appearance\.local\.json/);
  assert.strictEqual(walls()[0].children[1].disabled, true);
  assert.strictEqual(walls()[0].children[2].disabled, true, "nor its colors");
  assert.strictEqual(walls()[0].children[3].disabled, true);
}

// The wallpaper grid, as tide's: the pictures tide lists, your screen's
// shape first, filtered by light or dark, opening on the row's own, and by
// collection; a thumbnail lands as it's drawn; choosing one sets it.
{
  const lastAppearance = () => JSON.parse(sent.filter((m) => m.writeAppearance).at(-1).writeAppearance);
  const walls = () => ids.wallpapers.children.filter((li) => li.className !== "position");
  const grid = () => ids.wallpapers.children.find((li) => li.className === "gallery");
  const controls = () => grid().children[0].children;
  const pictures = () => grid().children.filter((c) => c.className?.startsWith("pictures"));
  const headings = () => grid().children.filter((c) => c.className === "heading").map((c) => c.textContent);
  const names = () => pictures().flatMap((p) => p.children.map((b) => b.attrs.title));
  const SYS = "/System/Library/Desktop Pictures";
  const image = (path, name, mode, collection, width, height, setting = path) => ({ path, name, mode, collection, width, height, setting });
  const images = [
    image("/Users/u/Pictures/Wallpapers/city-day.jpg", "city-day", "light", "Yours", 3024, 1964, "~/Pictures/Wallpapers/city-day.jpg"),
    image("/Users/u/Pictures/Wallpapers/city-night.jpg", "city-night", "dark", "Yours", 3024, 1964, "~/Pictures/Wallpapers/city-night.jpg"),
    image(`${SYS}/Sonoma.heic`, "Sonoma", "", "macOS", 6016, 6016),
    image(`${SYS}/Solid Colors/Teal.png`, "Teal", "", "Solid Colors", 0, 0),
  ];
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"darkWallpaper": "/System/Library/Desktop Pictures/Sonoma.heic"}' } });
  sent.length = 0;
  walls()[1].children[3].listeners.click();
  assert.deepStrictEqual(sent, [{ listWallpapers: true }], "listed afresh each time it opens");
  assert.strictEqual(walls()[1].children[3].attrs["aria-expanded"], "true");
  assert.strictEqual(grid().children[1].textContent, "Looking for wallpapers");
  assert.strictEqual(controls()[0].value, "dark", "on the row's own mode");
  assert.strictEqual(sandbox.document.activeElement, controls()[0]);
  sandbox.tide.wallpaperGrid({ images: images.map((i) => ({ ...i })), screens: [{ width: 1512, height: 982 }], problems: [] });
  assert.deepStrictEqual(headings(), ["Fits your screen", "Other shapes"]);
  assert.deepStrictEqual(pictures().map((p) => p.className), ["pictures fits", "pictures others"]);
  assert.deepStrictEqual(names(), ["city-night", "Sonoma", "Teal"], "no light one of a pair, in dark");
  assert.strictEqual(pictures()[1].children[0].attrs["aria-current"], "true", "the one set");
  assert.strictEqual(pictures()[0].children[0].children[0].textContent, "city-night", "its name until its thumbnail");
  // Light and dark shows both of the pair.
  controls()[0].value = "any";
  controls()[0].listeners.change();
  assert.deepStrictEqual(names(), ["city-day", "city-night", "Sonoma", "Teal"]);
  // Chips pick a collection, Yours last.
  assert.deepStrictEqual(controls().slice(1, -1).map((c) => c.textContent), ["All", "macOS", "Solid Colors", "Yours"]);
  controls()[4].listeners.click();
  assert.deepStrictEqual(names(), ["city-day", "city-night"]);
  assert.deepStrictEqual(headings(), [], "every one fits: no heading");
  controls()[1].listeners.click();
  // A thumbnail lands in place; one that brings the size the header
  // didn't say moves its picture.
  sandbox.tide.wallpaperThumb({ path: `${SYS}/Sonoma.heic`, url: "data:sonoma", width: 320, height: 320 });
  const sonoma = pictures()[1].children.find((b) => b.attrs.title === "Sonoma");
  assert.strictEqual(sonoma.children[0].tag, "img");
  assert.strictEqual(sonoma.children[0].src, "data:sonoma");
  sandbox.tide.wallpaperThumb({ path: `${SYS}/Solid Colors/Teal.png`, url: "data:teal", width: 1512, height: 982 });
  assert.deepStrictEqual(names(), ["city-day", "city-night", "Teal", "Sonoma"], "Teal's the screen's shape");
  // Choosing one sets it, as the row's field would, and closes the grid.
  sent.length = 0;
  pictures()[0].children[0].listeners.click();
  assert.deepStrictEqual(sent[0], { wallpapersClosed: true });
  assert.deepStrictEqual(lastAppearance(), { darkWallpaper: "~/Pictures/Wallpapers/city-day.jpg" });
  assert.strictEqual(grid(), undefined);
  assert.strictEqual(sandbox.document.activeElement, walls()[1].children[3], "back on its button");
  // Escape closes it with nothing set, and not the window; so does a click
  // elsewhere. Reopened, it says what it couldn't list.
  walls()[0].children[3].listeners.click();
  assert.strictEqual(controls()[0].value, "light");
  sent.length = 0;
  docListeners.keydown({ key: "Escape" });
  assert.strictEqual(grid(), undefined);
  assert.deepStrictEqual(sent, [{ wallpapersClosed: true }]);
  walls()[0].children[3].listeners.click();
  sandbox.tide.wallpaperGrid({ images: [], screens: [], problems: ["couldn't read /Users/u/Pictures/Wallpapers/Locked: Permission denied"] });
  assert.strictEqual(grid().children[1].textContent,
    "No wallpapers in Desktop Pictures or ~/Pictures/Wallpapers. Couldn't list every wallpaper: couldn't read /Users/u/Pictures/Wallpapers/Locked: Permission denied");
  docListeners.click({ target: { closest: () => null } });
  assert.strictEqual(grid(), undefined);
  // A list for a grid that's closed is left alone.
  sandbox.tide.wallpaperGrid({ images, screens: [], problems: [] });
  assert.strictEqual(grid(), undefined);
}

// A wallpaper's colors, as tide's page has them: its swatch shows the color
// set, or the colors' icon for a picture or none, and opens tide's
// palette's backgrounds under its row, the one set marked, with a field for
// any color. Choosing one sets it and closes them; Escape, or a click
// anywhere else, closes them with nothing set.
{
  const lastAppearance = () => JSON.parse(sent.filter((m) => m.writeAppearance).at(-1).writeAppearance);
  const walls = () => ids.wallpapers.children.filter((li) => li.className !== "position");
  const swatch = (i) => walls()[i].children[2];
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"darkWallpaper": "#ABC"}' } });
  assert.strictEqual(swatch(0).attrs["data-icon"], "color", "a picture or none: the colors' icon");
  assert.strictEqual(swatch(1).attrs.style, "--swatch: #aabbcc", "the color set");
  assert.strictEqual(swatch(1).attrs["data-icon"], undefined);
  assert.strictEqual(walls().length, 2, "shut");
  swatch(0).listeners.click();
  assert.strictEqual(swatch(0).attrs["aria-expanded"], "true");
  const colors = () => walls()[1];
  const choices = () => colors().children[1].children;
  assert.strictEqual(colors().className, "colors");
  assert.strictEqual(colors().children[0].textContent, "Light wallpaper");
  assert.deepStrictEqual(choices().map((b) => b.attrs["aria-label"]),
    ["Night", "Charcoal", "Teal", "Violet", "Dusk", "Sky", "Mist", "Paper"]);
  assert.strictEqual(sandbox.document.activeElement, colors().children[2], "the field, to type one");
  choices()[2].listeners.mouseenter();
  assert.strictEqual(colors().children[0].textContent, "Teal", "the one pointed at, named");
  choices()[2].listeners.mouseleave();
  assert.strictEqual(colors().children[0].textContent, "Light wallpaper");
  sent.length = 0;
  choices()[2].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { darkWallpaper: "#ABC", lightWallpaper: "#13303a" });
  assert.strictEqual(walls().length, 2, "closed once chosen");
  assert.strictEqual(sandbox.document.activeElement, swatch(0), "back on its swatch");
  assert.strictEqual(swatch(0).attrs.style, "--swatch: #13303a");
  // The one set is marked, and in the field.
  swatch(0).listeners.click();
  assert.deepStrictEqual(choices().map((b) => b.attrs["aria-current"]),
    ["false", "false", "true", "false", "false", "false", "false", "false"]);
  assert.strictEqual(colors().children[2].value, "#13303a");
  // Any color typed is set as the row's field sets one; one tide wouldn't
  // take is refused, saying why.
  colors().children[2].value = " #F0F ";
  colors().children[2].listeners.keydown({ key: "Enter" });
  assert.strictEqual(lastAppearance().lightWallpaper, "#F0F");
  swatch(0).listeners.click();
  const before = sent.length;
  colors().children[2].value = "#12";
  colors().children[2].listeners.keydown({ key: "Enter" });
  assert.strictEqual(sent.length, before);
  assert.match(ids["appearance-error"].textContent, /lightWallpaper must be a color/);
  // Escape closes them, and not the window; a click elsewhere does too, and
  // one on them doesn't.
  swatch(1).listeners.click();
  assert.strictEqual(walls().length, 3);
  sent.length = 0;
  docListeners.keydown({ key: "Escape" });
  assert.strictEqual(walls().length, 2);
  assert.deepStrictEqual(sent, [], "the window stays open");
  assert.strictEqual(sandbox.document.activeElement, swatch(1));
  swatch(1).listeners.click();
  docListeners.click({ target: { closest: () => colors() } });
  assert.strictEqual(walls().length, 3, "a click on them leaves them open");
  docListeners.click({ target: { closest: () => null } });
  assert.strictEqual(walls().length, 2);
  // A click on another field closes them and leaves the keyboard there, to
  // type in it, not back on the swatch.
  swatch(0).listeners.click();
  walls()[2].children[1].focus();
  docListeners.click({ target: { closest: () => null } });
  assert.strictEqual(walls().length, 2);
  assert.strictEqual(sandbox.document.activeElement, walls()[1].children[1], "the dark wallpaper's field, drawn again");
  // Its swatch again closes them.
  swatch(0).listeners.click();
  swatch(0).listeners.click();
  assert.strictEqual(walls().length, 2);
  // Drawn again as the files change, they stay open, with what's typed and
  // the keyboard still in the field.
  swatch(0).listeners.click();
  colors().children[2].value = "#ab";
  colors().children[2].listeners.input();
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"lightWallpaper": "#F0F", "darkWallpaper": "#ABC"}' } });
  assert.strictEqual(colors().className, "colors");
  assert.strictEqual(colors().children[2].value, "#ab");
  assert.strictEqual(sandbox.document.activeElement, colors().children[2]);
  docListeners.keydown({ key: "Escape" });
  swatch(0).listeners.click();
  assert.strictEqual(colors().children[2].value, "#ff00ff", "opened afresh: the color set");
  docListeners.keydown({ key: "Escape" });
}

// Each wallpaper's position, as tide's page has it: a row under its
// wallpaper, ‹ and › stepping through tide's positions into
// appearance.local.json, each mode its own; wallpaperPosition is both
// modes' where a mode sets none, and a color has no position.
{
  const lastAppearance = () => JSON.parse(sent.filter((m) => m.writeAppearance).at(-1).writeAppearance);
  const positions = () => ids.wallpapers.children.filter((li) => li.className === "position");
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { shared: '{"wallpaperPosition": "fit", "darkWallpaper": "#abc"}' } });
  assert.deepStrictEqual(ids.wallpapers.children.map((li) => li.className || li.children[0].textContent),
    ["Light wallpaper", "position", "Dark wallpaper"], "under its wallpaper; dark's a color, so none");
  assert.deepStrictEqual(positions().map((li) => [li.children[0].textContent, li.children[2].textContent]),
    [["Light wallpaper position", "Fit whole picture"]], "wallpaperPosition's, as light sets none");
  positions()[0].children[3].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { lightWallpaperPosition: "stretch" }, "only light's, in this Mac's own file");
  assert.strictEqual(positions()[0].children[2].textContent, "Stretch to fill", "shown at once");
  assert.strictEqual(positions()[0].children[3].disabled, true, "the last");
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"darkWallpaper": "~/n.png", "darkWallpaperPosition": "fill-top"}' } });
  assert.deepStrictEqual(positions().map((li) => li.children[2].textContent), ["Fill, centered", "Fill, keep top"]);
  positions()[1].children[1].listeners.click();
  assert.strictEqual(lastAppearance().darkWallpaperPosition, "fill", "dark's own");
  assert.strictEqual(lastAppearance().lightWallpaperPosition, undefined);
  assert.strictEqual(positions()[1].children[1].disabled, true, "the first");
  // A new wallpaper goes back to Fill, centered: the position was the
  // picture before's. The same one again keeps it.
  const walls = () => ids.wallpapers.children.filter((li) => li.className !== "position");
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"darkWallpaper": "~/n.png", "darkWallpaperPosition": "fill-top", "lightWallpaperPosition": "fit"}' } });
  sandbox.tide.setWallpaper("darkWallpaper", "~/n.png");
  assert.strictEqual(lastAppearance().darkWallpaperPosition, "fill-top", "the same picture");
  sandbox.tide.setWallpaper("darkWallpaper", "~/Pictures/Wallpapers/city.jpg");
  assert.deepStrictEqual(lastAppearance(), { darkWallpaper: "~/Pictures/Wallpapers/city.jpg", lightWallpaperPosition: "fit" }, "dark's goes, light's stays");
  assert.strictEqual(positions()[1].children[2].textContent, "Fill, centered", "shown at once");
  walls()[0].children[1].value = "~/day.jpg";
  walls()[0].children[1].listeners.keydown({ key: "Enter" });
  assert.strictEqual(lastAppearance().lightWallpaperPosition, undefined, "typed, too");
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: "{" } });
  assert.strictEqual(positions()[0].children[1].disabled, true, "a file that's wrong: nothing changes");
  assert.strictEqual(positions()[0].children[3].disabled, true);
}

// Shadows, as tide's Borders page steps them: tide's Focused window until a
// file says, ‹ and › into appearance.local.json, and the size only for the
// one tide paints. Floating says what macOS does instead.
{
  const lastAppearance = () => JSON.parse(sent.filter((m) => m.writeAppearance).at(-1).writeAppearance);
  sandbox.tide.update({ clockFiles: [], appearanceFiles: {} });
  assert.strictEqual(ids["shadows-choice"].textContent, "Focused window");
  assert.strictEqual(ids["shadow-size-row"].hidden, false);
  assert.strictEqual(ids["shadow-size"].textContent, "16 px");
  ids["shadow-more"].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { shadowSize: 17 });
  ids["shadows-prev"].listeners.click();
  assert.strictEqual(lastAppearance().shadows, "floating");
  assert.strictEqual(ids["shadows-choice"].textContent, "Floating windows", "shown at once");
  assert.strictEqual(ids["shadow-size-row"].hidden, true, "macOS's own shadows have no size tide sets");
  assert.ok(ids["shadows-mac"].textContent.includes("every window casts one"));
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { shared: '{"shadows": "none"}' } });
  assert.strictEqual(ids["shadows-choice"].textContent, "None");
  assert.strictEqual(ids["shadows-prev"].disabled, true, "None is the first");
  assert.strictEqual(ids["shadows-mac"].textContent, "");
}

// Appearance's dim, as tide's page has it: tide's 12% until a file sets it,
// − and + a point at a time into appearance.local.json, keeping what else
// it says, and none at the bottom.
{
  const lastAppearance = () => JSON.parse(sent.filter((m) => m.writeAppearance).at(-1).writeAppearance);
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"lightWallpaper": "~/day.jpg"}' } });
  assert.strictEqual(ids["dim-strength"].textContent, "12%");
  ids["dim-more"].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { lightWallpaper: "~/day.jpg", dimStrength: 0.13 });
  assert.strictEqual(ids["dim-strength"].textContent, "13%", "shown at once");
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { shared: '{"dimStrength": 0.01}' } });
  assert.strictEqual(ids["dim-strength"].textContent, "1%", "the shared file's");
  assert.strictEqual(ids["dim-less"].disabled, false);
  ids["dim-less"].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { dimStrength: 0 });
  assert.strictEqual(ids["dim-strength"].textContent, "0%");
  assert.strictEqual(ids["dim-less"].disabled, true, "none is the least");
  // A file that's wrong holds both until it's fixed.
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: "{" } });
  assert.strictEqual(ids["dim-more"].disabled, true);
}

// Appearance's light or dark, as tide's page: what shows now and until
// when, with its switch; the mode, macOS's own first, then tide's; By the
// clock's times; and the place Sunrise and sunset needs.
{
  const lastAppearance = () => JSON.parse(sent.filter((m) => m.writeAppearance).at(-1).writeAppearance);
  const mode = () => ids["theme-mode"].children;
  const times = () => ids["theme-times"].children;
  const place = () => ids["theme-place"].children;
  ids["appearance-error"].textContent = "";
  sandbox.tide.update({ clockFiles: [], appearanceFiles: {}, theme: { chosen: false, dark: true } });
  assert.deepStrictEqual(ids["theme-now"].children.map((c) => c.textContent), ["Dark", "Light now"]);
  assert.deepStrictEqual(mode().map((c) => c.textContent), ["Mode", "‹", "macOS's own", "›"]);
  assert.strictEqual(mode()[1].disabled, true, "nothing before macOS's own");
  assert.strictEqual(times().length + place().length, 0, "macOS's own has no times or place");
  sent.length = 0;
  ids["theme-now"].children[1].listeners.click();
  assert.deepStrictEqual(sent, [{ themeFlip: true }]);
  // › chooses tide's first, By the clock, with its times.
  mode()[3].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { mode: "schedule" });
  assert.strictEqual(mode()[2].textContent, "By the clock");
  assert.deepStrictEqual(times().map((li) => [li.children[0].textContent, li.children[2].textContent]),
    [["Light from", "07:00"], ["Dark from", "19:00"]]);
  times()[0].children[1].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { mode: "schedule", light: "06:45" });
  // A time steps past the other one, as the same time isn't a schedule.
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"mode": "schedule", "light": "18:45", "dark": "19:00"}' } });
  times()[0].children[3].listeners.click();
  assert.strictEqual(lastAppearance().light, "19:15");
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { local: '{"mode": "schedule", "light": "06:45"}' } });
  // Sunrise and sunset is stepped past until there's a place.
  mode()[3].listeners.click();
  assert.strictEqual(lastAppearance().mode, "light");
  // With no location, the Location row shows in every mode of tide's, as
  // Sunrise and sunset needs one; its Change opens the city picker, which
  // asks tide for the list the first time.
  assert.deepStrictEqual(place().map((li) => li.children.map((c) => c.textContent)),
    [["Location for sunrise and sunset", "None", "Change"]]);
  sent.length = 0;
  place()[0].children[2].listeners.click();
  assert.deepStrictEqual(sent, [{ readCities: true }]);
  const picker = () => place()[1];
  const search = () => picker().children[0].children[0];
  const cityRows = () => picker().children[1].children.map((li) => li.children[0]);
  const cityNote = () => picker().children[2].textContent;
  assert.strictEqual(picker().className, "cities");
  assert.strictEqual(cityNote(), "Reading the city list");
  sandbox.tide.cities({ text: fs.readFileSync("hammerspoon/tide/cities.tsv", "utf8") });
  assert.deepStrictEqual(cityRows(), [], "nothing typed and nowhere to be near");
  assert.strictEqual(sandbox.document.activeElement, search(), "the search keeps the keyboard");
  search().value = "dublin";
  search().listeners.input();
  assert.deepStrictEqual(cityRows().map((b) => b.textContent), ["Dublin, Leinster, Ireland", "South Dublin, Leinster, Ireland"]);
  assert.strictEqual(cityRows()[0].getAttribute("aria-current"), "true");
  search().listeners.keydown({ key: "ArrowDown" });
  assert.strictEqual(cityRows()[1].getAttribute("aria-current"), "true");
  search().listeners.keydown({ key: "ArrowUp" });
  search().value = "dublinx";
  search().listeners.input();
  assert.strictEqual(cityNote(), "No cities match");
  search().value = "dublin";
  search().listeners.input();
  const pressed = { key: "Enter" };
  search().listeners.keydown(pressed);
  assert.deepStrictEqual(lastAppearance(), { mode: "light", light: "06:45", city: "Dublin, Leinster, Ireland", latitude: 53.33, longitude: -6.25 });
  assert.deepStrictEqual(place(), [], "a location, and a mode that doesn't need it");
  mode()[1].listeners.click();
  assert.strictEqual(lastAppearance().mode, "sun");
  assert.deepStrictEqual(place().map((li) => li.children.map((c) => c.textContent)), [["Location", "Dublin, Leinster, Ireland", "Change"]]);
  // Reopened, it lists the cities nearest the one set, and is read once.
  sent.length = 0;
  place()[0].children[2].listeners.click();
  assert.deepStrictEqual(sent, []);
  assert.deepStrictEqual(cityRows().slice(0, 3).map((b) => b.textContent),
    ["Dublin, Leinster, Ireland", "South Dublin, Leinster, Ireland", "Swords, Leinster, Ireland"]);
  // Escape closes it with nothing set, and isn't the window's.
  const escape = { key: "Escape" };
  search().listeners.keydown(escape);
  assert.strictEqual(escape.handled, true);
  assert.strictEqual(place().length, 1);
  assert.deepStrictEqual(sent, []);
  // Find asks tide; its answer lists the cities nearest it, and says how
  // close it is.
  place()[0].children[2].listeners.click();
  picker().children[0].children[1].listeners.click();
  assert.deepStrictEqual(sent, [{ findLocation: true }]);
  assert.strictEqual(picker().children[0].children[1].textContent, "Finding");
  sandbox.tide.foundLocation({ latitude: 54.6, longitude: -5.93, accuracyKm: 3 });
  assert.strictEqual(cityRows()[0].textContent, "Belfast, Northern Ireland, United Kingdom");
  assert.strictEqual(cityNote(), "Nearest to you first, to within about 3 km");
  picker().children[0].children[1].listeners.click();
  sandbox.tide.foundLocation({ error: "Location Services is off for Hammerspoon" });
  assert.strictEqual(cityNote(), "Couldn't find your location: Location Services is off for Hammerspoon");
  search().listeners.keydown({ key: "Escape" });
  // Once appearance.json sets a location, the first row goes back to it.
  sandbox.tide.update({
    clockFiles: [],
    appearanceFiles: {
      shared: '{"latitude": 51.51, "longitude": -0.13}',
      local: '{"mode": "sun", "city": "Dublin, Leinster, Ireland", "latitude": 53.33, "longitude": -6.25}',
    },
  });
  place()[0].children[2].listeners.click();
  assert.strictEqual(cityRows()[0].textContent, "Back to 51.51, -0.13, from appearance.json");
  cityRows()[0].listeners.click();
  assert.deepStrictEqual(lastAppearance(), { mode: "sun" });
  assert.strictEqual(place()[0].children[1].textContent, "51.51, -0.13");
  // Back to macOS's own takes the mode out of appearance.local.json.
  mode()[1].listeners.click();
  mode()[1].listeners.click();
  assert.strictEqual("mode" in lastAppearance(), false);
  assert.strictEqual(mode()[2].textContent, "macOS's own");
  // A mode in the shared file can't be taken out here.
  sandbox.tide.update({ clockFiles: [], appearanceFiles: { shared: '{"mode": "schedule"}' } });
  assert.strictEqual(mode()[1].disabled, true);
  // Until a change, from tide.
  sandbox.tide.theme({ chosen: true, dark: false, next: Date.UTC(2026, 10, 4, 18, 0) });
  assert.match(ids["theme-now"].children[0].textContent, /^Light until \d\d:\d\d$/);
  assert.strictEqual(ids["theme-now"].children[1].textContent, "Dark now");
}

// The sidebar, as tide's settings panel's: each group's heading, then its
// pages, with one page showing at a time.
{
  const sidebar = {
    rows: [
      { heading: "Hardware" },
      { page: "displays", label: "Displays" },
      { page: "keyboard", label: "Keyboard" },
      { heading: "General" },
      { page: "clocks", label: "Clocks" },
      { page: "startup", label: "Start at login" },
    ],
    parts: { shortcuts: "keyboard" },
  };
  const nav = () => ids.sidebar.children;
  const showing = () => ["displays", "keyboard", "clocks", "startup"].filter((p) => !ids[`page-${p}`].hidden);
  // The launcher's row for a page shows it, even when it comes before the
  // sidebar does.
  sandbox.tide.reveal("startup");
  sandbox.tide.update({ clockFiles: [], sidebar });
  assert.deepStrictEqual(nav().map((c) => `${c.tag} ${c.textContent}`), [
    "h3 Hardware", "button Displays", "button Keyboard", "h3 General", "button Clocks", "button Start at login",
  ]);
  assert.deepStrictEqual(showing(), ["startup"]);
  // Each page with its icon, as tide's sidebar has them.
  assert.deepStrictEqual(nav().filter((c) => c.tag === "button").map((c) => c.attrs["data-icon"]),
    ["displays", "keyboard", "clocks", "startup"]);
  assert.deepStrictEqual(nav().filter((c) => c.attrs["aria-current"] === "page").map((c) => c.textContent), ["Start at login"]);
  // A click on a page shows it alone, at its top.
  ids.content.scrollTop = 40;
  nav()[4].listeners.click();
  assert.deepStrictEqual(showing(), ["clocks"]);
  assert.strictEqual(ids.content.scrollTop, 0);
  // Up and Down pass over the headings and stop at either end, but are a
  // field's own while typing there.
  const key = (k, target = {}) => docListeners.keydown({ key: k, target, preventDefault() {} });
  key("ArrowUp");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  key("ArrowUp");
  key("ArrowUp");
  assert.deepStrictEqual(showing(), ["displays"]);
  key("ArrowDown", { tagName: "INPUT" });
  assert.deepStrictEqual(showing(), ["displays"]);
  for (let i = 0; i < 4; i++) key("ArrowDown");
  assert.deepStrictEqual(showing(), ["startup"]);
  // A part of a page shows its page, scrolled to the part.
  let revealed = null;
  sandbox.document.getElementById("shortcuts").scrollIntoView = () => {
    revealed = "shortcuts";
  };
  sandbox.tide.reveal("shortcuts");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  assert.strictEqual(revealed, "shortcuts");
  // A new update keeps the page showing; an id it doesn't have shows the
  // first page.
  sandbox.tide.update({ clockFiles: [], sidebar });
  assert.deepStrictEqual(showing(), ["keyboard"]);
  sandbox.tide.reveal("nothing-by-this-id");
  assert.deepStrictEqual(showing(), ["displays"]);
  // A right-click on the bar asks for the first page by "", from any page.
  sandbox.tide.reveal("clocks");
  sandbox.tide.reveal("");
  assert.deepStrictEqual(showing(), ["displays"]);
}

// The search over the sidebar keeps the pages a query finds, by their
// terms, with tide's matcher.
{
  const sidebar = {
    rows: [
      { heading: "Hardware" },
      { page: "displays", label: "Displays", terms: ["Displays", "screens monitors"] },
      {
        page: "keyboard", label: "Keyboard", terms: ["Keyboard", "keys"],
        parts: [{ id: "shortcuts", terms: ["Keyboard shortcuts", "bindings hotkeys"] }],
      },
      { page: "network", label: "Network", terms: ["Network", "wifi wi-fi internet"] },
      { heading: "General" },
      { page: "clocks", label: "Clocks", terms: ["Clocks", "time zones"] },
      { page: "startup", label: "Start at login", terms: ["Start at login", "autostart"] },
    ],
    parts: { shortcuts: "keyboard" },
  };
  const field = ids["settings-search"];
  const nav = () => ids.sidebar.children;
  const listed = () => nav().map((c) => c.textContent);
  const showing = () => ["displays", "keyboard", "network", "clocks", "startup"].filter((p) => !ids[`page-${p}`].hidden);
  const type = (q) => {
    field.value = q;
    field.listeners.input();
  };
  // Escape and the arrows in the field, then on to the window's own keys,
  // as a key bubbles up from it.
  const press = (k) => {
    const e = { key: k, target: { tagName: "INPUT" }, preventDefault() {} };
    field.listeners.keydown(e);
    docListeners.keydown(e);
  };
  sandbox.tide.update({ clockFiles: [], sidebar });
  sandbox.tide.reveal("clocks");
  // The keyboard's in it as the window opens, and it's empty.
  assert.strictEqual(sandbox.document.activeElement, field);
  assert.strictEqual(listed().length, 7, "every page and heading");
  // A part's terms find its page, and a heading left with none hides.
  type("shortcuts");
  assert.deepStrictEqual(listed(), ["Hardware", "Keyboard"]);
  // The page showing isn't kept: the first kept shows.
  assert.deepStrictEqual(showing(), ["keyboard"]);
  assert.deepStrictEqual(nav().filter((c) => c.attrs["aria-current"] === "page").map((c) => c.textContent), ["Keyboard"]);
  // "wifi" finds Wi-Fi, and a query matching more keeps them in order.
  type("wifi");
  assert.deepStrictEqual(listed(), ["Hardware", "Network"]);
  type("s");
  assert.deepStrictEqual(listed(), ["Hardware", "Displays", "Keyboard", "General", "Start at login"]);
  assert.deepStrictEqual(showing(), ["displays"], "Network isn't kept");
  // A page showing that's kept stays, first or not.
  type("ke");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  type("s");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  // Up and Down in the field move among the pages kept, past headings.
  press("ArrowDown");
  assert.deepStrictEqual(showing(), ["startup"], "over Network and Clocks, which aren't kept");
  press("ArrowDown");
  assert.deepStrictEqual(showing(), ["startup"], "stopping at the end");
  press("ArrowUp");
  press("ArrowUp");
  assert.deepStrictEqual(showing(), ["displays"]);
  press("ArrowUp");
  assert.deepStrictEqual(showing(), ["displays"], "stopping at the top");
  press("ArrowDown");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  // Nothing found: the sidebar says so, and the page showing stays.
  type("zzz");
  assert.deepStrictEqual(listed(), ["No settings match"]);
  assert.strictEqual(nav()[0].className, "none");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  // Escape with a query clears it, every page back, and the window stays.
  sent.length = 0;
  press("Escape");
  assert.strictEqual(field.value, "");
  assert.strictEqual(listed().length, 7);
  assert.deepStrictEqual(showing(), ["keyboard"], "clearing keeps the page showing");
  assert.deepStrictEqual(sent, []);
  // From another of the window's fields too, Escape clears a query first.
  type("clocks");
  sent.length = 0;
  docListeners.keydown({ key: "Escape", target: { tagName: "INPUT" }, preventDefault() {} });
  assert.strictEqual(field.value, "");
  assert.strictEqual(listed().length, 7);
  assert.deepStrictEqual(sent, [], "a query outside the field still clears before the window closes");
  // With it empty, Escape closes the window, as it did.
  press("Escape");
  assert.deepStrictEqual(sent, [{ close: true }]);
  // Clearing by hand shows every page too, keeping the page showing.
  type("clocks");
  assert.deepStrictEqual(showing(), ["clocks"]);
  type("");
  assert.strictEqual(listed().length, 7);
  assert.deepStrictEqual(showing(), ["clocks"]);
  // A reveal from the launcher, or the window brought forward, starts it
  // empty with the keyboard in it.
  type("key");
  sandbox.document.activeElement = null;
  sandbox.tide.reveal("startup");
  assert.strictEqual(field.value, "");
  assert.strictEqual(listed().length, 7);
  assert.deepStrictEqual(showing(), ["startup"]);
  assert.strictEqual(sandbox.document.activeElement, field);
  type("key");
  sandbox.document.activeElement = null;
  sandbox.tide.opened();
  assert.strictEqual(field.value, "");
  assert.strictEqual(listed().length, 7);
  assert.strictEqual(sandbox.document.activeElement, field);
  // A page found only by a part shows scrolled to it, as tide's does; one
  // found by its own terms stays at its top.
  let scrolledTo = [];
  sandbox.document.getElementById("shortcuts").scrollIntoView = () => scrolledTo.push("shortcuts");
  type("short");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  assert.deepStrictEqual(scrolledTo, ["shortcuts"]);
  // Typing on, still found by it, leaves the page where it is.
  type("shortc");
  assert.deepStrictEqual(scrolledTo, ["shortcuts"]);
  type("");
  type("key");
  assert.deepStrictEqual(scrolledTo, ["shortcuts"], "Keyboard's own terms find it");
  // The page showing, kept, scrolls to the part a query finds it by.
  type("");
  nav().find((c) => c.textContent === "Displays").listeners.click();
  press("ArrowDown");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  type("hotkeys");
  assert.deepStrictEqual(scrolledTo, ["shortcuts", "shortcuts"]);
  // So do Up and Down, and a click, onto a page found only by a part.
  type("s");
  scrolledTo = [];
  press("ArrowUp");
  assert.deepStrictEqual(showing(), ["displays"]);
  assert.deepStrictEqual(scrolledTo, []);
  press("ArrowDown");
  assert.deepStrictEqual(showing(), ["keyboard"]);
  assert.deepStrictEqual(scrolledTo, ["shortcuts"]);
  press("ArrowUp");
  nav().find((c) => c.textContent === "Keyboard").listeners.click();
  assert.deepStrictEqual(showing(), ["keyboard"]);
  assert.deepStrictEqual(scrolledTo, ["shortcuts", "shortcuts"]);
  assert.strictEqual(sandbox.document.activeElement, field, "a click keeps the keyboard in the field");
  // Off the field too, Up and Down do.
  press("ArrowUp");
  docListeners.keydown({ key: "ArrowDown", target: { tagName: "BODY" }, preventDefault() {} });
  assert.deepStrictEqual(scrolledTo, ["shortcuts", "shortcuts", "shortcuts"]);
  // The decision alone: a page's own terms first, then each part's.
  const { searchedPart, termsOf } = vm.runInContext('modules["./settings-page.js"]', sandbox);
  const keyboard = sidebar.rows[2];
  assert.strictEqual(searchedPart(keyboard, "shortcuts"), "shortcuts");
  assert.strictEqual(searchedPart(keyboard, "keyboard short"), "shortcuts", "every word in one part");
  assert.strictEqual(searchedPart(keyboard, "keys bindings"), "shortcuts", "a page's word and a part's together");
  assert.strictEqual(searchedPart(keyboard, "keyboard"), "", "its own name finds it");
  assert.strictEqual(searchedPart(keyboard, ""), "", "nothing typed finds every page by its own");
  assert.strictEqual(searchedPart(keyboard, "zzz"), "");
  assert.strictEqual(searchedPart(sidebar.rows[1], "screens"), "", "a page with no parts");
  assert.deepStrictEqual([...termsOf(keyboard)], ["Keyboard", "keys", "Keyboard shortcuts", "bindings hotkeys"]);
  assert.strictEqual(searchedPart({ page: "x", parts: [{ id: 3 }, null] }, "x"), "", "a malformed part is passed over");
  type("");

  // Enter opens the page's first button out, as tide's opens its app, but
  // only with the field empty: mid-search it would open what the query
  // never named.
  sandbox.tide.update({
    clockFiles: [], sidebar,
    links: [{ section: "keyboard", name: "keyboard", label: "Keyboard settings" },
      { section: "keyboard", name: "karabiner", label: "Karabiner settings" }],
  });
  sent.length = 0;
  press("Enter");
  assert.deepStrictEqual(sent, [{ open: "keyboard" }]);
  type("k");
  press("Enter");
  assert.deepStrictEqual(sent, [{ open: "keyboard" }]);
  type("");
  // Off the field, the same; a button's Enter is its own.
  const body = (k, extra = {}) => docListeners.keydown({ key: k, target: { tagName: "BODY" }, preventDefault() {}, ...extra });
  body("Enter");
  docListeners.keydown({ key: "Enter", target: { tagName: "BUTTON" }, preventDefault() {} });
  assert.deepStrictEqual(sent, [{ open: "keyboard" }, { open: "keyboard" }]);
  // A page with none opens nothing.
  sandbox.tide.reveal("clocks");
  sent.length = 0;
  press("Enter");
  assert.deepStrictEqual(sent, []);
  // Typed off any field, a key goes to the search, as tide's field keeps
  // the keyboard; a shortcut, a field's own key and a button's Space don't.
  sandbox.document.activeElement = null;
  body("w");
  body("i");
  assert.strictEqual(field.value, "wi");
  assert.strictEqual(sandbox.document.activeElement, field);
  assert.deepStrictEqual(listed(), ["Hardware", "Network"]);
  assert.deepStrictEqual(showing(), ["network"]);
  body("Backspace");
  assert.strictEqual(field.value, "w");
  body("c", { metaKey: true });
  docListeners.keydown({ key: "x", target: { tagName: "INPUT" }, preventDefault() {} });
  docListeners.keydown({ key: " ", target: { tagName: "BUTTON" }, preventDefault() {} });
  assert.strictEqual(field.value, "w");
  press("Escape");
  assert.strictEqual(field.value, "");

  // A row with no terms is found by its name.
  sandbox.tide.update({ clockFiles: [], sidebar: { rows: [{ page: "clocks", label: "Clocks" }], parts: {} } });
  type("clo");
  assert.deepStrictEqual(listed(), ["Clocks"]);
  type("");
}

// An app or site typed at the Muted list's foot goes to tide, which
// checks it with the mute module and mutes it, or says why not.
{
  const input = sandbox.document.getElementById("add-muted");
  sandbox.tide.update({ clockFiles: [], muted: [] });
  sent.length = 0;
  input.value = "  site:mail.example.com ";
  press(input, "Enter");
  assert.strictEqual(JSON.stringify(sent), JSON.stringify([{ mute: "site:mail.example.com" }]));
  assert.strictEqual(input.value, "", "the box empties once it's sent");
  input.value = "";
  press(input, "Enter");
  assert.strictEqual(sent.length, 1, "nothing typed: nothing sent");
  sandbox.tide.mutedError("com.example.chat is muted already", "com.example.chat");
  assert.strictEqual(sandbox.document.getElementById("muted-error").textContent, "com.example.chat is muted already");
  assert.strictEqual(input.value, "com.example.chat", "back in the box to fix");
  sandbox.tide.update({ clockFiles: [], muted: ["com.example.chat"] });
  assert.strictEqual(sandbox.document.getElementById("muted-error").textContent, "", "new files: the error was about the old ones");
}

// Layouts: tide's layouts.json and layouts.local.json, through tide's own
// rows and steps; only layouts.local.json is written, key by key.
{
  const box = () => sandbox.document.getElementById("layout-rows");
  // Each row is [name, less, value, more]; headings are h2s.
  const layoutRow = (name) => box().children.find((r) => r.tag === "div" && r.children[0].textContent === name);
  const lastLayouts = () => JSON.parse(sent.filter((m) => m.writeLayouts).at(-1).writeLayouts);
  sandbox.tide.update({ clockFiles: [], layoutFiles: [] });
  assert.match(sandbox.document.getElementById("layouts-source").textContent, /tide's defaults/);
  assert.strictEqual(layoutRow("Ultrawides start in").children[2].textContent, "Three columns");
  assert.strictEqual(layoutRow("Other monitors start in").children[2].textContent, "Tile");
  assert.strictEqual(layoutRow("New windows go").children[2].textContent, "End of stack");
  assert.ok(box().children.some((r) => r.tag === "h2" && r.textContent === "MASTER WIDTH"));
  // "Tile" names a master width and a master count; the first is the width.
  const tile = () => box().children.filter((r) => r.tag === "div" && r.children[0].textContent === "Tile");
  assert.strictEqual(tile()[0].children[2].textContent, "55%");
  assert.strictEqual(tile()[1].children[2].textContent, "1");
  sent.length = 0;
  tile()[0].children[3].listeners.click();
  assert.deepStrictEqual(lastLayouts(), { modes: { tile: { mfact: 0.6 } } }, "+ steps the master width to the next mark");
  assert.strictEqual(tile()[0].children[2].textContent, "60%", "shown at once");
  layoutRow("New windows go").children[3].listeners.click();
  assert.deepStrictEqual(lastLayouts(), { modes: { tile: { mfact: 0.6 } }, newWindow: "top" }, "builds on the change before");
  layoutRow("Ultrawides start in").children[1].listeners.click();
  assert.strictEqual(lastLayouts().defaultMode.ultrawide, "tile", "‹ steps back through the modes");
  // A lone window's width sets the whole list, as a list is set whole.
  layoutRow("Aspect 2.1 and up").children[1].listeners.click();
  assert.deepStrictEqual(lastLayouts().single, [{ minAspect: 2.1, width: 0.75 }, { minAspect: 3.2, width: 0.6 }]);

  // The shared file's settings show, and a change keeps them out of the
  // local file, which says only what it changes.
  sandbox.tide.update({ clockFiles: [], layoutFiles: { shared: '{"modes": {"twocol": {"nmaster": 3}}}' } });
  assert.match(sandbox.document.getElementById("layouts-source").textContent, /layouts\.json, shared with tide/);
  const twocol = () => box().children.filter((r) => r.tag === "div" && r.children[0].textContent === "Two columns");
  assert.strictEqual(twocol()[1].children[2].textContent, "3");
  sent.length = 0;
  twocol()[1].children[1].listeners.click();
  assert.deepStrictEqual(lastLayouts(), { modes: { twocol: { nmaster: 2 } } });
  // Two columns takes one master at fewest, so − stops there.
  sandbox.tide.update({ clockFiles: [], layoutFiles: { local: '{"modes": {"twocol": {"nmaster": 1}}}' } });
  assert.match(sandbox.document.getElementById("layouts-source").textContent, /layouts\.local\.json/);
  assert.strictEqual(twocol()[1].children[1].disabled, true);

  // start()'s own layout is what the files lay over: the page shows it, and
  // steps from it, writing only the change.
  const base = { modes: { tile: { mfact: 0.7, nmaster: 1 } }, single: [{ minAspect: 2.5, width: 0.9 }] };
  sandbox.tide.update({ clockFiles: [], layoutFiles: [], layoutBase: base });
  assert.strictEqual(tile()[0].children[2].textContent, "70%");
  sent.length = 0;
  tile()[0].children[3].listeners.click();
  assert.deepStrictEqual(lastLayouts(), { modes: { tile: { mfact: 0.75 } } }, "+ widens from what's in effect");
  layoutRow("Aspect 2.5 and up").children[1].listeners.click();
  assert.deepStrictEqual(lastLayouts().single, [{ minAspect: 2.5, width: 0.85 }], "the base's lone-window rules, not tide's");
  sandbox.tide.update({ clockFiles: [], layoutFiles: { local: '{"modes": {"tile": {"mfact": 0.6}}}' }, layoutBase: base });
  assert.strictEqual(tile()[0].children[2].textContent, "60%", "the files over the base");

  // A file that's wrong is named, and nothing can change until it's fixed.
  sandbox.tide.update({ clockFiles: [], layoutFiles: { local: '{"modes": {"tile": {"mfact": 2}}}' } });
  assert.match(sandbox.document.getElementById("layouts-error").textContent, /layouts\.local\.json: modes\.tile\.mfact must be a number from 0\.1 to 0\.9/);
  assert.strictEqual(layoutRow("New windows go").children[3].disabled, true);
}

// Floating: the rules tide hands over, each with up, down and remove,
// which ask tide to make the change; Floating now's Always float fills
// the fields, and Enter or Add asks tide to add it.
{
  const get = (id) => sandbox.document.getElementById(id);
  const rules = () => get("floating-list").children;
  const now = () => get("floating-now").children;
  const fill = {
    app: "com.example.viewer",
    name: "Viewer",
    title: "^Info %(1%)$",
    covered: "rule 1",
    about: [{ label: "Role", value: "AXWindow" }, { label: "Subrole", value: "AXDialog" }],
  };
  sandbox.tide.update({ clockFiles: [], floating: { rules: [], now: [] } });
  assert.strictEqual(rules().length, 0);
  assert.match(now()[0].textContent, /^None/);
  assert.match(get("floating-source").textContent, /None yet/);
  sandbox.tide.update({
    clockFiles: [],
    floating: {
      rules: [{ app: "com.example.a", title: "" }, { app: "com.example.b", title: "^Save" }],
      source: "floating-macos.local.json",
      now: [
        { ...fill, shown: "Info (1)", covered: undefined, about: [] },
        { app: "com.example.c", name: "Chrome", title: "^Leave site%?$", shown: "Leave site?", covered: "it's modal", builtIn: true,
          about: [{ label: "Modal", value: "yes" }] },
      ],
    },
  });
  assert.match(get("floating-source").textContent, /this Mac's own list/);
  assert.deepStrictEqual(rules().map((li) => li.children.map((c) => c.textContent)),
    [["com.example.a", "every window", "↑", "↓", "✕"], ["com.example.b", "^Save", "↑", "↓", "✕"]]);
  assert.strictEqual(rules()[0].children[2].disabled, true, "the first can't move up");
  assert.strictEqual(rules()[1].children[3].disabled, true, "the last can't move down");
  sent.length = 0;
  rules()[1].children[2].listeners.click();
  rules()[1].children[4].listeners.click();
  assert.deepStrictEqual(sent, [
    { floatMove: { index: 2, app: "com.example.b", title: "^Save", step: -1 } },
    { floatRemove: { index: 2, app: "com.example.b", title: "^Save" } },
  ]);
  // Always float fills the fields, adding nothing yet.
  assert.deepStrictEqual(now()[0].children.map((c) => c.textContent), ["Viewer", "Info (1)", "Always float"]);
  assert.strictEqual(now().length, 1, "only those floated by hand");
  // One a rule floats already is listed apart, saying whose rule; Details
  // fills the fields and says what floats it and what macOS says of it.
  const also = get("floating-default").children;
  assert.deepStrictEqual(also.map((li) => li.children.map((c) => c.textContent)),
    [["Chrome", "Leave site?", "Built in", "Details"]]);
  assert.strictEqual(also[0].children[2].title, "it's modal");
  also[0].children[3].listeners.click();
  assert.strictEqual(get("floating-app").value, "com.example.c");
  assert.strictEqual(get("floating-covered").textContent, "Already floats (it's modal).");
  assert.strictEqual(get("floating-about").hidden, false);
  sandbox.tide.update({
    clockFiles: [],
    floating: {
      rules: [{ app: "com.example.a", title: "" }, { app: "com.example.b", title: "^Save" }],
      source: "floating-macos.local.json",
      now: [{ ...fill, shown: "Info (1)", covered: undefined, about: [] }],
    },
  });
  sent.length = 0;
  now()[0].children[2].listeners.click();
  assert.deepStrictEqual(sent, []);
  assert.strictEqual(get("floating-app").value, "com.example.viewer");
  assert.strictEqual(get("floating-title").value, "^Info %(1%)$");
  assert.strictEqual(get("floating-about").hidden, true, "nothing more to say, no section");
  // Enter adds it; tide answers, and the fields clear.
  get("floating-title").listeners.keydown({ key: "Enter", target: get("floating-title") });
  assert.deepStrictEqual(sent, [{ floatAdd: { app: "com.example.viewer", title: "^Info %(1%)$" } }]);
  sandbox.tide.floatingDone(true);
  assert.strictEqual(get("floating-app").value, "");
  // The key's fill-in: what covers it and what macOS says of it.
  sandbox.tide.floatingFill(fill);
  assert.strictEqual(get("floating-covered").textContent, "Already floats (rule 1).");
  assert.strictEqual(get("floating-about").hidden, false);
  assert.deepStrictEqual(get("floating-about-rows").children.map((c) => c.textContent), ["Role", "AXWindow", "Subrole", "AXDialog"]);
  // An error from tide shows; Esc clears the fields, and doesn't close.
  sandbox.tide.floatingError("the title isn't a Lua pattern: malformed pattern");
  assert.match(get("floating-error").textContent, /isn't a Lua pattern/);
  const esc = { key: "Escape", target: get("floating-app") };
  get("floating-app").listeners.keydown(esc);
  assert.strictEqual(esc.handled, true);
  assert.strictEqual(get("floating-title").value, "");
  assert.strictEqual(get("floating-error").textContent, "");
  assert.strictEqual(get("floating-about").hidden, true);
  // An empty app is refused here, sending nothing.
  sent.length = 0;
  get("floating-add-button").listeners.click();
  assert.deepStrictEqual(sent, []);
  assert.match(get("floating-error").textContent, /bundle ID/);
  // A file that's wrong: named, and nothing changes here until it's fixed.
  sandbox.tide.update({ clockFiles: [], floating: { rules: [{ app: "com.example.a", title: "" }], now: [], error: "floating-macos.local.json: rules[2] names no app" } });
  assert.match(get("floating-error").textContent, /rules\[2\] names no app\. Fix the file/);
  assert.strictEqual(get("floating-app").disabled, true);
  assert.strictEqual(rules()[0].children[4].disabled, true);
}

// Each section's buttons, as tide lists them: shown in its row, by
// label, and a click sends back only the button's name.
{
  const links = [
    { section: "mouse", name: "mouse", label: "Mouse settings" },
    { section: "mouse", name: "linearmouse", label: "LinearMouse settings" },
    { section: "idle", name: "lock_screen", label: "Lock settings" },
  ];
  sandbox.tide.update({ clockFiles: [], links, mouse: { problem: "" } });
  const mouse = ids["mouse-links"].children;
  assert.deepStrictEqual(mouse.map((b) => b.textContent), ["Mouse settings", "LinearMouse settings"]);
  assert.deepStrictEqual(ids["idle-links"].children.map((b) => b.textContent), ["Lock settings"]);
  // Each a row that opens another window, as tide's advanced row.
  assert.deepStrictEqual(mouse.map((b) => b.attrs["data-icon"]), ["open", "open"]);
  sent.length = 0;
  mouse[1].listeners.click();
  assert.deepStrictEqual(sent, [{ open: "linearmouse" }]);
  // Drawn again, not added to.
  sandbox.tide.update({ clockFiles: [], links, mouse: { problem: "" } });
  assert.strictEqual(ids["mouse-links"].children.length, 2);
  // What's wrong with LinearMouse shows only when something is.
  assert.strictEqual(ids["mouse-error"].textContent, "");
  sandbox.tide.update({ clockFiles: [], links, mouse: { problem: "LinearMouse isn't running." } });
  assert.strictEqual(ids["mouse-error"].textContent, "LinearMouse isn't running.");
  sandbox.tide.update({ clockFiles: [], links, mouse: { problem: "" } });
  assert.strictEqual(ids["mouse-error"].textContent, "");
}

// The Keyboard section: each of conf's Karabiner rules with On or Off, and a
// click asks tide to switch it; what's wrong shows only when something is.
{
  const rules = [
    { description: "Ctrl+Tab goes to the next tab, not the application switcher (PC)", label: "Ctrl+Tab goes to the next tab, not the application switcher", on: false },
    { description: "tide: Win is Super", label: "tide: Win is Super", on: true },
  ];
  sandbox.tide.update({ clockFiles: [], keyboard: { rules, problem: "" } });
  const rows = ids["karabiner-rules"].children;
  assert.deepStrictEqual(rows.map((li) => li.children.map((c) => c.textContent)), [
    ["Ctrl+Tab goes to the next tab, not the application switcher", "Off"],
    ["tide: Win is Super", "On"],
  ]);
  assert.strictEqual(rows[0].children[1].attrs["aria-pressed"], "false");
  assert.strictEqual(rows[1].children[1].attrs["aria-pressed"], "true");
  sent.length = 0;
  rows[0].children[1].listeners.click();
  assert.deepStrictEqual(sent, [{ karabinerRule: { description: rules[0].description, on: true } }]);
  sent.length = 0;
  rows[1].children[1].listeners.click();
  assert.deepStrictEqual(sent, [{ karabinerRule: { description: rules[1].description, on: false } }]);
  assert.strictEqual(ids["keyboard-error"].textContent, "");
  sandbox.tide.update({ clockFiles: [], keyboard: { rules: [], problem: "Karabiner-Elements isn't running." } });
  assert.strictEqual(ids["karabiner-rules"].children.length, 0);
  assert.strictEqual(ids["keyboard-error"].textContent, "Karabiner-Elements isn't running.");
  sandbox.tide.keyboardError("karabiner.json isn't JSON");
  assert.strictEqual(ids["keyboard-error"].textContent, "karabiner.json isn't JSON");
}

// Keyboard's Shortcuts: each binding's keys and what it does, in tide's
// order, resize mode's prefixed, one with no description saying so; then
// the keys that didn't register, and why. Nothing is sent: they're
// read-only.
{
  sent.length = 0;
  sandbox.tide.update({
    clockFiles: [],
    shortcuts: {
      binds: [
        { keys: "Super+J", does: "Focus down the stack", submap: "" },
        { keys: "Super+Q", does: "", submap: "" },
        { keys: "H", does: "Narrower", submap: "Resize mode" },
      ],
      failed: [{ keys: "Super+Print", does: "Screenshot of a region", why: "the same keys as Alt+Print (Screenshot of the window)" }],
    },
  });
  const rows = ids["shortcut-list"].children;
  assert.deepStrictEqual(rows.map((li) => li.children.map((c) => c.textContent)), [
    ["Super+J", "Focus down the stack"],
    ["Super+Q", "no description"],
    ["Resize mode: H", "Narrower"],
  ]);
  assert.strictEqual(rows[1].className, "undescribed");
  assert.match(ids["shortcuts-error"].textContent, /didn't register/);
  assert.deepStrictEqual(ids["shortcut-failed"].children.map((li) => li.children.map((c) => c.textContent)), [
    ["Super+Print", "Screenshot of a region: the same keys as Alt+Print (Screenshot of the window)"],
  ]);
  assert.deepStrictEqual(sent.filter((m) => !m.write), []);
  // Every key registered: no failures, and nothing said.
  sandbox.tide.update({ clockFiles: [], shortcuts: { binds: [], failed: [] } });
  assert.strictEqual(ids["shortcut-list"].children.length, 0);
  assert.strictEqual(ids["shortcuts-error"].textContent, "");
  assert.strictEqual(ids["shortcut-failed"].children.length, 0);
}

// Your keys for the named bindings: Start from's presets, each named
// binding's keys, a button that records, Off and Reset, and the swap
// question; the read-only list leaves the named ones out.
{
  const yours = (more) => ({
    rows: [
      { name: "terminal", does: "Terminal", label: "Super+T", off: false, changed: false },
      { name: "lock", does: "Lock", label: "Off", off: true, changed: true },
    ],
    preset: "tide",
    presets: [{ value: "tide", label: "tide" }, { value: "dwm", label: "dwm" }],
    own: false,
    recording: "",
    refused: "",
    error: "",
    ...more,
  });
  const show = (y) => sandbox.tide.update({
    clockFiles: [],
    shortcuts: {
      binds: [
        { keys: "Super+T", does: "Terminal", submap: "", named: true },
        { keys: "Super+1", does: "Workspace 1 on the bar", submap: "", named: false },
      ],
      failed: [],
      yours: y,
    },
  });
  sent.length = 0;
  show(yours());
  assert.deepStrictEqual(ids["shortcut-list"].children.map((li) => li.children[0].textContent), ["Super+1"]);
  const named = ids["keys-named"].children;
  assert.deepStrictEqual(named.map((li) => [li.children[0].textContent, li.children[1].textContent]),
    [["Super+T", "Terminal"], ["Off", "Lock"]]);
  assert.deepStrictEqual(named[0].children[2].children.map((b) => b.textContent), ["Off"]);
  assert.deepStrictEqual(named[1].children[2].children.map((b) => b.textContent), ["Reset"]);
  named[0].children[0].listeners.click();
  named[1].children[2].children[0].listeners.click();
  const presets = ids["keys-presets"].children;
  assert.strictEqual(presets[1].getAttribute("aria-pressed"), "true");
  presets[2].listeners.click();
  assert.deepStrictEqual(sent, [{ keys: { record: "terminal" } }, { keys: { reset: "lock" } }, { keys: { preset: "dwm" } }]);
  // Recording: the row says so, and a second click stops it.
  sent.length = 0;
  show(yours({ recording: "terminal" }));
  assert.strictEqual(ids["keys-named"].children[0].children[0].textContent, "Press keys…");
  ids["keys-named"].children[0].children[0].listeners.click();
  assert.deepStrictEqual(sent, [{ keys: { stop: true } }]);
  // Keys another shortcut has: swap or cancel.
  sent.length = 0;
  show(yours({ pending: { label: "Super+L", does: "Lock" } }));
  const ask = ids["keys-ask"];
  assert.strictEqual(ask.hidden, false);
  assert.strictEqual(ask.children[0].textContent, "Super+L is Lock. Swap them?");
  ask.children[1].listeners.click();
  ask.children[2].listeners.click();
  assert.deepStrictEqual(sent, [{ keys: { swap: true } }, { keys: { cancel: true } }]);
  // With keys of your own, a preset asks first.
  sent.length = 0;
  show(yours({ own: true }));
  ids["keys-presets"].children[2].listeners.click();
  assert.deepStrictEqual(sent, []);
  assert.strictEqual(ids["keys-ask"].children[0].textContent, "Your own keys go. Start from dwm?");
  ids["keys-ask"].children[1].listeners.click();
  assert.deepStrictEqual(sent, [{ keys: { preset: "dwm" } }]);
  // Why a change didn't take.
  show(yours({ refused: "hold Super with it" }));
  assert.strictEqual(ids["keys-error"].textContent, "hold Super with it");
  // Without them (an older tide), the presets hide.
  show(undefined);
  assert.strictEqual(ids["keys-presets"].hidden, true);
}

// The Mouse section: the Mac's own Acceleration switch and sliders, sent
// for LinearMouse's config; then tide's Scroll speed and Natural scrolling
// rows, each change written to input.local.json, keeping what else it says.
{
  const all = () => ids["mouse-rows"].children;
  const labels = () => all().map((r) => r.children[0].textContent);
  // tide's rows, after the Mac's three.
  const rows = () => all().slice(3);
  const lastInput = () => JSON.parse(sent[sent.length - 1].writeInput);
  const slide = (row, value) => {
    const s = row.children[1];
    s.value = String(value);
    s.listeners.input();
    s.listeners.change();
  };
  sandbox.tide.update({ clockFiles: [], mouse: { problem: "" } });
  assert.deepStrictEqual(labels(), ["Acceleration", "Speed", "Amount", "Scroll speed", "Natural scrolling"]);
  // Left to macOS: acceleration on, and each slider says so, starting at
  // setup-macos's.
  assert.strictEqual(all()[0].children[2].textContent, "On");
  assert.strictEqual(all()[1].children[2].textContent, "macOS's");
  assert.strictEqual(all()[1].children[1].value, "0.35");
  assert.strictEqual(all()[2].children[1].value, "1.5");
  assert.strictEqual(all()[1].children[1].step, "0.05");
  assert.strictEqual(all()[2].children[1].max, "4");
  // A slider sends where it's let go, to its step, without float noise.
  sent.length = 0;
  slide(all()[1], 0.15000000000000002);
  slide(all()[2], 1.05);
  assert.deepStrictEqual(sent, [{ mousePointer: { key: "speed", value: 0.15 } }, { mousePointer: { key: "acceleration", value: 1.05 } }]);
  // While one is held, an update doesn't move it.
  all()[1].children[1].value = "0.6";
  all()[1].children[1].listeners.input();
  assert.strictEqual(all()[1].children[2].textContent, "0.6");
  sandbox.tide.update({ clockFiles: [], mouse: { problem: "", pointer: { speed: 0.35 } } });
  assert.strictEqual(all()[1].children[2].textContent, "0.6", "held");
  all()[1].children[1].listeners.change();
  // As LinearMouse has them.
  sandbox.tide.update({ clockFiles: [], mouse: { problem: "", pointer: { speed: 0.35, acceleration: 1.5 } } });
  assert.strictEqual(all()[1].children[2].textContent, "0.35");
  assert.strictEqual(all()[2].children[2].textContent, "1.5");
  // Acceleration off: one Speed slider, the flat tracking speed, which is
  // LinearMouse's acceleration value.
  sent.length = 0;
  all()[0].children[2].listeners.click();
  assert.deepStrictEqual(sent, [{ mousePointer: { key: "disableAcceleration", value: true } }]);
  sandbox.tide.update({ clockFiles: [], mouse: { problem: "", pointer: { speed: 0.35, acceleration: 1.5, disableAcceleration: true } } });
  assert.deepStrictEqual(labels(), ["Acceleration", "Speed", "Scroll speed", "Natural scrolling"]);
  assert.strictEqual(all()[0].children[2].textContent, "Off");
  assert.strictEqual(all()[0].children[2].attrs["aria-pressed"], "false");
  assert.strictEqual(all()[1].children[2].textContent, "1.5");
  sent.length = 0;
  slide(all()[1], 2);
  all()[0].children[2].listeners.click();
  assert.deepStrictEqual(sent, [{ mousePointer: { key: "acceleration", value: 2 } }, { mousePointer: { key: "disableAcceleration", value: false } }]);
  sandbox.tide.update({ clockFiles: [], mouse: { problem: "" } });
  // tide's defaults for a mouse: 1x, natural scrolling off.
  assert.strictEqual(rows()[0].children[2].textContent, "1×");
  assert.strictEqual(rows()[1].children[2].textContent, "Off");
  assert.strictEqual(rows()[1].children[2].attrs["aria-pressed"], "false");
  sent.length = 0;
  rows()[0].children[3].listeners.click();
  assert.deepStrictEqual(lastInput(), { mouse: { scrollSpeed: 1.5 } });
  // Shown at once, and the next change builds on it.
  assert.strictEqual(rows()[0].children[2].textContent, "1.5×");
  rows()[1].children[2].listeners.click();
  assert.deepStrictEqual(lastInput(), { mouse: { scrollSpeed: 1.5, naturalScroll: true } });
  // The local file over the shared one, and the rest of the local file kept.
  const shared = JSON.stringify({ mouse: { scrollSpeed: 1 } });
  const local = JSON.stringify({ keyboard: { repeatDelay: 300 }, mouse: { naturalScroll: true } });
  sandbox.tide.update({ clockFiles: [], inputFiles: { shared, local }, mouse: { problem: "" } });
  assert.strictEqual(rows()[0].children[2].textContent, "1×");
  assert.strictEqual(rows()[1].children[2].textContent, "On");
  rows()[0].children[1].listeners.click();
  assert.deepStrictEqual(lastInput(), { mouse: { scrollSpeed: 0.75, naturalScroll: true }, keyboard: { repeatDelay: 300 } });
  // At the end of the ladder, the button is off.
  sandbox.tide.update({ clockFiles: [], inputFiles: { local: JSON.stringify({ mouse: { scrollSpeed: 5 } }) }, mouse: { problem: "" } });
  assert.strictEqual(rows()[0].children[3].disabled, true);
  // A file that's wrong: named with LinearMouse's problem, and nothing
  // changes here until it's fixed.
  sandbox.tide.update({ clockFiles: [], inputFiles: { local: '{"mouse": {"scrollSpeed": "fast"}}' }, mouse: { problem: "LinearMouse isn't running." } });
  assert.match(ids["mouse-error"].textContent, /^LinearMouse isn't running\. input\.local\.json: mouse\.scrollSpeed must be a number\. Fix the file/);
  assert.strictEqual(rows()[0].children[1].disabled, true);
  assert.strictEqual(rows()[1].children[2].disabled, true);
}

// The Workspaces section, as tide's Workspaces page: the standing
// workspaces and the name patterns, each change written to
// workspaces.local.json with the file's other settings kept.
{
  const items = (key) => ids[`ws-list-${key}`].children.map((li) => li.children.map((c) => c.textContent));
  const lastWs = () => JSON.parse(sent.filter((m) => m.writeWorkspaces).at(-1).writeWorkspaces);
  const base = { standing: ["in", "re", "oc", "me"], inApps: ["Mail", "Gmail"] };
  // No files: what's in effect, start()'s lists or tide's defaults.
  sandbox.tide.update({ clockFiles: [], workspaceBase: base });
  assert.match(ids["workspaces-source"].textContent, /The defaults/);
  assert.deepStrictEqual(items("standing")[0], ["in", "✎", "home", "↑", "↓", "✕"]);
  assert.deepStrictEqual(ids["ws-list-namePatterns"].children.map((li) => li.textContent), ["None yet."]);

  // Moving one first makes it home; taking out the last is refused.
  sandbox.tide.update({ clockFiles: [], workspaceBase: base, workspaceFiles: { shared: '{"standing": ["in", "re"]}' } });
  assert.match(ids["workspaces-source"].textContent, /shared with tide/);
  ids["ws-list-standing"].children[1].children[3].listeners.click();
  assert.deepStrictEqual(lastWs(), { standing: ["re", "in"] });
  assert.deepStrictEqual(items("standing").map((r) => [r[0], r[2]]), [["re", "home"], ["in", ""]]);
  sandbox.tide.update({ clockFiles: [], workspaceBase: base, workspaceFiles: { local: '{"standing": ["in"]}' } });
  ids["ws-list-standing"].children[0].children[5].listeners.click();
  assert.match(ids["workspaces-error"].textContent, /at least one workspace/);

  // Clicking the edit pencil renames a standing workspace inline, carrying
  // over its workspaceSettings, refusing collisions, and Esc cancels without
  // closing the settings window.
  sandbox.tide.update({
    clockFiles: [],
    workspaceBase: base,
    workspaceFiles: {
      local: '{"standing": ["in", "re"], "workspaceSettings": {"in": {"askForName": true, "pinnedApps": ["Mail"]}}}',
    },
  });
  sent.length = 0;
  ids["ws-list-standing"].children[0].children[1].listeners.click();
  let editInput = ids["ws-list-standing"].children[0].children[0];
  assert.strictEqual(editInput.tag, "input");
  assert.strictEqual(editInput.value, "in");
  // Escape cancels editing without sending close.
  const escEv = { key: "Escape" };
  editInput.listeners.keydown(escEv);
  assert.strictEqual(escEv.handled, true);
  assert.strictEqual(sent.length, 0);
  assert.strictEqual(ids["ws-list-standing"].children[0].children[0].textContent, "in");
  // Colliding with another standing workspace is refused.
  ids["ws-list-standing"].children[0].children[1].listeners.click();
  editInput = ids["ws-list-standing"].children[0].children[0];
  editInput.value = "RE";
  press(editInput, "Enter");
  assert.match(ids["workspaces-error"].textContent, /already in the list/);
  assert.strictEqual(sent.length, 0);
  // Valid rename sends renameWorkspace with updated standing and workspaceSettings.
  editInput.value = "home";
  press(editInput, "Enter");
  assert.strictEqual(ids["workspaces-error"].textContent, "");
  const renameMsg = sent.at(-1).renameWorkspace;
  assert.strictEqual(renameMsg.from, "in");
  assert.strictEqual(renameMsg.to, "home");
  assert.deepStrictEqual(JSON.parse(renameMsg.text), {
    standing: ["home", "re"],
    workspaceSettings: { home: { askForName: true, pinnedApps: ["Mail"] } },
  });
  assert.strictEqual(items("standing")[0][0], "home");
  // A live error from tide shows in #workspaces-error.
  sandbox.tide.workspacesError("scratch already exists");
  assert.strictEqual(ids["workspaces-error"].textContent, "scratch already exists");

  // Open ad-hoc workspaces appear under Open workspaces with inline rename.
  sandbox.tide.update({
    clockFiles: [],
    workspaceBase: base,
    workspaceFiles: { local: '{"standing": ["in", "re"]}' },
    openWorkspaces: ["in", "re", "scratch", "notes"],
  });
  assert.strictEqual(ids["ws-open-section"].hidden, false);
  assert.deepStrictEqual(ids["ws-list-open"].children.map((li) => li.children[0].textContent), ["scratch", "notes"]);
  sent.length = 0;
  ids["ws-list-open"].children[0].children[1].listeners.click();
  let openInput = ids["ws-list-open"].children[0].children[0];
  assert.strictEqual(openInput.tag, "input");
  assert.strictEqual(openInput.value, "scratch");
  // Colliding with a standing or open workspace is refused.
  openInput.value = "NOTES";
  press(openInput, "Enter");
  assert.match(ids["workspaces-error"].textContent, /notes already exists/);
  assert.strictEqual(sent.length, 0);
  // Valid ad-hoc rename sends renameWorkspace without text and updates the list.
  openInput.value = "draft";
  press(openInput, "Enter");
  assert.strictEqual(ids["workspaces-error"].textContent, "");
  assert.deepStrictEqual(sent.at(-1).renameWorkspace, { from: "scratch", to: "draft" });
  assert.deepStrictEqual(ids["ws-list-open"].children.map((li) => li.children[0].textContent), ["draft", "notes"]);
  // Section hides when no ad-hoc workspaces are open.
  sandbox.tide.update({
    clockFiles: [],
    workspaceBase: base,
    workspaceFiles: { local: '{"standing": ["in", "re"]}' },
    openWorkspaces: ["in", "re"],
  });
  assert.strictEqual(ids["ws-open-section"].hidden, true);
  // Live openWorkspaces updates show newly created ad-hoc rows, keep an
  // active inline edit draft when another workspace changes, and hide again
  // when all ad-hoc workspaces are pruned.
  sandbox.tide.openWorkspaces(["in", "re", "scratch"]);
  assert.strictEqual(ids["ws-open-section"].hidden, false);
  assert.deepStrictEqual(ids["ws-list-open"].children.map((li) => li.children[0].textContent), ["scratch"]);
  sent.length = 0;
  ids["ws-list-open"].children[0].children[1].listeners.click();
  openInput = ids["ws-list-open"].children[0].children[0];
  openInput.value = "dr";
  openInput.listeners.input();
  sandbox.tide.openWorkspaces(["in", "re", "scratch", "notes"]);
  assert.strictEqual(sent.length, 0);
  assert.strictEqual(ids["ws-list-open"].children.length, 2);
  assert.strictEqual(ids["ws-list-open"].children[0].children[0].tag, "input");
  assert.strictEqual(ids["ws-list-open"].children[0].children[0].value, "dr");
  assert.strictEqual(ids["ws-list-open"].children[1].children[0].textContent, "notes");
  // External rename/pruning of the edited workspace ends editing cleanly.
  sandbox.tide.openWorkspaces(["in", "re", "renamed", "notes"]);
  assert.deepStrictEqual(ids["ws-list-open"].children.map((li) => li.children[0].textContent), ["renamed", "notes"]);
  sandbox.tide.openWorkspaces(["in", "re"]);
  assert.strictEqual(ids["ws-open-section"].hidden, true);

  // A pattern that doesn't compile or has no capture group is refused.
  const pat = ids["ws-add-namePatterns"];
  pat.value = "([A-Z]+";
  press(pat, "Enter");
  assert.notStrictEqual(ids["workspaces-error"].textContent, "");
  pat.value = "[A-Z]+-[0-9]+";
  press(pat, "Enter");
  assert.match(ids["workspaces-error"].textContent, /capture group/);
  pat.value = "\\b([A-Z]+-[0-9]+)\\b";
  press(pat, "Enter");
  assert.deepStrictEqual(lastWs().namePatterns, ["\\b([A-Z]+-[0-9]+)\\b"]);

  // A file that's wrong can't be changed here, and the page says so.
  sandbox.tide.update({ clockFiles: [], workspaceBase: base, workspaceFiles: { local: '{"standing": []}' } });
  assert.match(ids["workspaces-error"].textContent, /workspaces\.local\.json: standing must name/);
  assert.strictEqual(ids["ws-add-standing"].disabled, true);
  assert.deepStrictEqual(items("standing"), []);
  assert.deepStrictEqual(ids["ws-settings"].children, [], "nor each workspace's settings");
}

// Each workspace's own settings, as tide's Workspaces page has them: its
// switch (askForName), its Start here apps (startApps), and its pinned apps
// (pinnedApps), each change written to workspaces.local.json's
// workspaceSettings with the file's other settings kept.
{
  const lastWs = () => JSON.parse(sent.filter((m) => m.writeWorkspaces).at(-1).writeWorkspaces);
  const sections = () => ids["ws-settings"].children;
  // A section's heading, its switch, its Start here list/input, and its pinned list/input.
  const part = (i) => {
    const [heading, row, , startList, startAdd, , list, add] = sections()[i].children;
    return {
      heading: heading.textContent,
      toggle: row.children[1],
      label: row.children[0].textContent,
      startList,
      startInput: startAdd.children[0],
      list,
      input: add.children[0],
    };
  };
  const started = (i) => part(i).startList.children.map((li) => li.children.length > 0 ? li.children[0].textContent : li.textContent);
  const pinned = (i) => part(i).list.children.map((li) => li.children.length > 0 ? li.children[0].textContent : li.textContent);
  const base = { standing: ["in", "re", "oc", "me"], inApps: ["Mail"] };
  // No file sets it: no workspace asks, home inherits legacy inApps, and nothing's pinned.
  sandbox.tide.update({ clockFiles: [], workspaceBase: base, workspaceFiles: { local: '{"muted": ["com.example.chat"]}' } });
  assert.strictEqual(sections().length, 4);
  assert.deepStrictEqual([part(0).heading, part(1).heading], ["in · home", "re"]);
  assert.strictEqual(part(0).label, "New windows ask for a workspace");
  assert.deepStrictEqual([part(0).toggle.textContent, part(0).toggle.getAttribute("aria-pressed")], ["Off", "false"]);
  assert.deepStrictEqual([part(1).toggle.textContent, part(1).toggle.getAttribute("aria-pressed")], ["Off", "false"]);
  assert.deepStrictEqual(started(0), ["Mail"]);
  assert.deepStrictEqual(started(1), ["None yet."]);
  assert.strictEqual(part(0).startInput.placeholder, "Start an app or web address here, such as gmail");
  assert.deepStrictEqual(pinned(0), ["None yet."]);
  assert.strictEqual(part(0).input.placeholder, "Pin an app or web address, such as gmail");

  // Turning on another's writes only that one, and home's stays off.
  sent.length = 0;
  part(1).toggle.listeners.click();
  assert.deepStrictEqual(lastWs(), {
    muted: ["com.example.chat"],
    workspaceSettings: { re: { askForName: true, pinnedApps: [] } },
  });
  assert.deepStrictEqual([part(0).toggle.textContent, part(1).toggle.textContent], ["Off", "On"]);

  // Adding a Start here app on re persists startApps on re and refuses duplicates on another workspace,
  // including Mac space/hyphen/underscore variants that standing.lua folds together.
  part(1).startInput.value = "youtube-music";
  press(part(1).startInput, "Enter");
  assert.deepStrictEqual(lastWs().workspaceSettings.re, { askForName: true, startApps: ["youtube-music"], pinnedApps: [] });
  assert.deepStrictEqual(started(1), ["youtube-music"]);
  const beforeStartDup = sent.length;
  part(0).startInput.value = "YouTube Music";
  press(part(0).startInput, "Enter");
  assert.match(ids["workspaces-error"].textContent, /already on re/);
  assert.strictEqual(sent.length, beforeStartDup);
  // ✕ removes it from re.
  part(1).startList.children[0].children[1].listeners.click();
  assert.deepStrictEqual(lastWs().workspaceSettings.re.startApps, []);

  // Legacy home inApps excludes apps claimed on another workspace under Mac normalization,
  // and editing home's Start here list succeeds without writing the claimed app back.
  sandbox.tide.update({
    clockFiles: [],
    workspaceBase: { standing: ["in", "re"], inApps: ["Mail", "Google Chat"] },
    workspaceFiles: { local: '{"workspaceSettings": {"re": {"startApps": ["google-chat"]}}}' },
  });
  assert.deepStrictEqual(started(0), ["Mail"]);
  part(0).startList.children[0].children[1].listeners.click();
  assert.deepStrictEqual(lastWs().workspaceSettings.in.startApps, []);

  // Restore base state for the askForName / pinnedApps checks below.
  sandbox.tide.update({
    clockFiles: [],
    workspaceBase: base,
    workspaceFiles: { local: '{"muted": ["com.example.chat"], "workspaceSettings": {"re": {"askForName": true, "startApps": [], "pinnedApps": []}}}' },
  });

  // On turns home's question on, and changing another leaves it on.
  part(0).toggle.listeners.click();
  assert.deepStrictEqual(lastWs().workspaceSettings, {
    in: { askForName: true, pinnedApps: [] },
    re: { askForName: true, startApps: [], pinnedApps: [] },
  });
  assert.deepStrictEqual([part(0).toggle.textContent, part(0).toggle.getAttribute("aria-pressed")], ["On", "true"]);
  part(1).toggle.listeners.click();
  assert.deepStrictEqual(lastWs().workspaceSettings, {
    in: { askForName: true, pinnedApps: [] },
    re: { askForName: false, startApps: [], pinnedApps: [] },
  });
  assert.strictEqual(part(0).toggle.textContent, "On");

  // Pinning adds to the workspace's list; one listed already is refused.
  const input = part(0).input;
  input.value = "Gmail";
  press(input, "Enter");
  assert.deepStrictEqual(lastWs().workspaceSettings.in, { askForName: true, pinnedApps: ["Gmail"] });
  assert.deepStrictEqual(pinned(0), ["Gmail"]);
  assert.strictEqual(part(0).input.value, "", "the box empties once it's pinned");
  const before = sent.length;
  part(0).input.value = "gmail";
  press(part(0).input, "Enter");
  assert.match(ids["workspaces-error"].textContent, /already in the list/);
  assert.strictEqual(sent.length, before);
  // ✕ unpins it; Off turns home's question off.
  part(0).list.children[0].children[1].listeners.click();
  assert.deepStrictEqual(lastWs().workspaceSettings.in.pinnedApps, []);
  part(0).toggle.listeners.click();
  assert.deepStrictEqual(lastWs().workspaceSettings.in, { askForName: false, pinnedApps: [] });

  // workspaces.json's askForName true is on, as before.
  sandbox.tide.update({ clockFiles: [], workspaceBase: base, workspaceFiles: { shared: '{"workspaceSettings": {"in": {"askForName": true}}}' } });
  assert.deepStrictEqual([part(0).toggle.textContent, part(0).toggle.getAttribute("aria-pressed")], ["On", "true"]);
  assert.strictEqual(part(1).toggle.textContent, "Off");

  // start()'s workspace_settings stands in where no file sets it.
  sandbox.tide.update({ clockFiles: [], workspaceBase: { ...base, workspaceSettings: { re: { askForName: true, pinnedApps: ["Notes"] } } } });
  assert.deepStrictEqual([part(0).toggle.textContent, part(1).toggle.textContent], ["Off", "On"]);
  assert.deepStrictEqual(pinned(1), ["Notes"]);
}

// The Setup checklist: each permission's state and an Open for its pane;
// each setting with its tick, and a click on either sends only a name.
{
  const setup = {
    permissions: [
      { id: "accessibility", title: "Accessibility for Hammerspoon", how: "Turn it on.", ref: "§11.1", link: "privacy_accessibility", state: "off", label: "Off" },
      { id: "screen_recording", title: "Screen Recording", how: "Leave it off.", ref: "§11.1", link: "privacy_screen_recording", state: "not_needed", label: "Not needed" },
    ],
    items: [
      { id: "lock", title: "Ask for the password at once", how: "Immediately.", ref: "§10", link: "lock_screen", done: true },
      { id: "minimize", title: "Minimize into the app's icon", how: "Scale effect.", ref: "§6", link: "desktop_dock", done: false },
    ],
    left: 1,
  };
  sandbox.tide.update({ clockFiles: [], setup });
  const perms = ids["setup-permissions"].children;
  assert.deepStrictEqual(perms.map((li) => li.children.map((c) => c.textContent)), [
    ["Accessibility for Hammerspoon", "Off", "Open", "Turn it on. (§11.1)"],
    ["Screen Recording", "Not needed", "Open", "Leave it off. (§11.1)"],
  ]);
  assert.strictEqual(perms[0].children[1].className, "off");
  const items = ids["setup-items"].children;
  assert.deepStrictEqual(items.map((li) => [li.children[0].checked, li.children[1].textContent]), [
    [true, "Ask for the password at once"],
    [false, "Minimize into the app's icon"],
  ]);
  assert.strictEqual(ids["setup-summary"].textContent, "1 of 2 still to do.");
  sent.length = 0;
  perms[0].children[2].listeners.click();
  items[1].children[2].listeners.click();
  assert.deepStrictEqual(sent, [{ open: "privacy_accessibility" }, { open: "desktop_dock" }]);
  sent.length = 0;
  items[1].children[0].checked = true;
  items[1].children[0].listeners.change();
  assert.deepStrictEqual(sent, [{ setupTick: { id: "minimize", on: true } }]);
  // tide answers with the checklist alone, drawn again, not added to.
  sandbox.tide.setup({ ...setup, items: setup.items.map((i) => ({ ...i, done: true })), left: 0 });
  assert.strictEqual(ids["setup-items"].children.length, 2);
  assert.strictEqual(ids["setup-summary"].textContent, "All done.");
  // Coming back to the window asks for the permissions as they are now.
  sent.length = 0;
  windowListeners.focus();
  assert.deepStrictEqual(sent, [{ setupRefresh: true }]);
}

// The Switcher row: the launcher in use, with ‹ and › to the other, which
// asks tide to switch.
{
  const choices = [
    { value: "chooser", label: "tide's switcher" },
    { value: "dashboard", label: "tileco's launcher" },
  ];
  sandbox.tide.update({ clockFiles: [], launcher: { value: "chooser", choices } });
  const row = ids["launcher-choice"].children;
  assert.deepStrictEqual(row.map((c) => c.textContent), ["Switcher", "‹", "tide's switcher", "›"]);
  sent.length = 0;
  row[3].listeners.click();
  assert.deepStrictEqual(sent, [{ launcher: "dashboard" }]);
  sent.length = 0;
  row[1].listeners.click();
  assert.deepStrictEqual(sent, [{ launcher: "dashboard" }], "two choices: either way is the other");
  sandbox.tide.update({ clockFiles: [], launcher: { value: "dashboard", choices } });
  assert.strictEqual(ids["launcher-choice"].children[2].textContent, "tileco's launcher");
}

// Your app keys: each row's keys and app, New window and Remove, and the
// add row, which sends what's typed and is cleared once it's in.
{
  const shortcuts = (apps) => ({ binds: [], failed: [], yours: { rows: [], presets: [], apps } });
  sandbox.tide.update({ clockFiles: [], shortcuts: shortcuts({ rows: [{ label: "Super+M", app: "Spotify", new: false }], refused: "", error: "" }) });
  const row = ids["app-keys-list"].children[0].children;
  assert.deepStrictEqual(row.map((c) => c.textContent), ["Super+M", "Spotify", "Bring forward", "Remove"]);
  sent.length = 0;
  row[2].listeners.click();
  assert.deepStrictEqual(sent, [{ keys: { appNew: { index: 1, on: true } } }]);
  sent.length = 0;
  row[3].listeners.click();
  assert.deepStrictEqual(sent, [{ keys: { appRemove: 1 } }]);
  sent.length = 0;
  ids["app-keys-keys"].value = " Super+S ";
  ids["app-keys-app"].value = "Safari";
  ids["app-keys-add-button"].listeners.click();
  assert.deepStrictEqual(sent, [{ keys: { appAdd: { keys: "Super+S", app: "Safari", new: false } } }]);
  sent.length = 0;
  ids["app-keys-app"].listeners.keydown({ key: "Enter" });
  assert.deepStrictEqual(sent, [{ keys: { appAdd: { keys: "Super+S", app: "Safari", new: false } } }], "Enter adds too");
  // Refused: the fields stay, and the page says why.
  sandbox.tide.update({ clockFiles: [], shortcuts: shortcuts({ rows: [{ label: "Super+M", app: "Spotify", new: false }], refused: "no app is called Safri", error: "" }) });
  assert.strictEqual(ids["app-keys-error"].textContent, "no app is called Safri");
  assert.strictEqual(ids["app-keys-app"].value, "Safari");
  // Added: the list has it, and the fields are cleared.
  sandbox.tide.update({ clockFiles: [], shortcuts: shortcuts({ rows: [
    { label: "Super+M", app: "Spotify", new: false }, { label: "Super+S", app: "Safari", new: true }], refused: "", error: "" }) });
  assert.strictEqual(ids["app-keys-list"].children.length, 2);
  assert.strictEqual(ids["app-keys-list"].children[1].children[2].textContent, "New window");
  assert.strictEqual(ids["app-keys-keys"].value, "");
  assert.strictEqual(ids["app-keys-error"].textContent, "");
}

// The Keyboard page's Super key: the one in use, with ‹ and › to the
// others, which asks tide to swap its Karabiner rule.
{
  const choices = [
    { value: "option", label: "Left Option" },
    { value: "win", label: "Win, with the PC keyboard rotation" },
    { value: "none", label: "Option, without Karabiner" },
  ];
  sandbox.tide.update({ clockFiles: [], keyboard: { super: { value: "option", choices }, rules: [], problem: "" } });
  const row = ids["super-choice"].children;
  assert.deepStrictEqual(row.map((c) => c.textContent), ["Super key", "‹", "Left Option", "›"]);
  sent.length = 0;
  row[3].listeners.click();
  assert.deepStrictEqual(sent, [{ superKey: "win" }]);
  sent.length = 0;
  row[1].listeners.click();
  assert.deepStrictEqual(sent, [{ superKey: "none" }], "‹ wraps round to the last");
  // Without Karabiner's rules to switch, there's no row.
  sandbox.tide.update({ clockFiles: [], keyboard: { rules: [], problem: "" } });
  assert.strictEqual(ids["super-choice"].children.length, 0);
}

// The Bar page's Menu bar switch: on unless tide says it's off, named for
// what it does to a hidden menu bar, and a click asks for the other.
{
  sandbox.tide.update({ clockFiles: [], menuBar: { hidden: true } });
  const toggle = ids["menubar-hidden"];
  assert.strictEqual(toggle.textContent, "Hidden menu bar stays hidden");
  assert.strictEqual(toggle.attrs["aria-pressed"], "true");
  sent.length = 0;
  toggle.listeners.click();
  assert.deepStrictEqual(sent, [{ keepMenuBarHidden: false }]);
  sandbox.tide.update({ clockFiles: [], menuBar: { hidden: false } });
  assert.strictEqual(toggle.textContent, "Hidden menu bar slides in at the top edge");
  sent.length = 0;
  toggle.listeners.click();
  assert.deepStrictEqual(sent, [{ keepMenuBarHidden: true }]);
}

// The Bar page's Position row: Top unless tide says Bottom or Menu bar,
// Top and Bottom named as tide's Bar page names them, and ‹ or › asks for
// the one before or after.
{
  sandbox.tide.update({ clockFiles: [], bar: { position: "top" } });
  const row = () => ids["bar-position"].children;
  assert.deepStrictEqual(row().map((c) => c.textContent), ["Position", "‹", "Top", "›"]);
  sent.length = 0;
  row()[3].listeners.click();
  assert.deepStrictEqual(sent, [{ barPosition: "bottom" }]);
  sandbox.tide.update({ clockFiles: [], bar: { position: "bottom" } });
  assert.strictEqual(row()[2].textContent, "Bottom");
  sent.length = 0;
  row()[1].listeners.click();
  assert.deepStrictEqual(sent, [{ barPosition: "top" }], "‹ goes back to Top");
  assert.strictEqual(ids["bar-drawn"].hidden, false, "a bar has icons to choose");
  sent.length = 0;
  row()[3].listeners.click();
  assert.deepStrictEqual(sent, [{ barPosition: "menubar" }], "› goes on to Menu bar");
  sandbox.tide.update({ clockFiles: [], bar: { position: "menubar" } });
  assert.strictEqual(row()[2].textContent, "Menu bar");
  assert.strictEqual(ids["bar-drawn"].hidden, true, "no bar, so no icons or menu bar switch");
  sent.length = 0;
  row()[3].listeners.click();
  assert.deepStrictEqual(sent, [{ barPosition: "menubar-middle" }], "› goes on to Middle of menu bar");
  sandbox.tide.update({ clockFiles: [], bar: { position: "menubar-middle" } });
  assert.strictEqual(row()[2].textContent, "Middle of menu bar");
  assert.strictEqual(ids["bar-drawn"].hidden, true, "no bar there either");
  sent.length = 0;
  row()[3].listeners.click();
  assert.deepStrictEqual(sent, [{ barPosition: "top" }], "› wraps round to Top");
  sandbox.tide.update({ clockFiles: [], bar: { position: "top" } });
  assert.strictEqual(ids["bar-drawn"].hidden, false);
}

// The Bar page's Icons list: each icon in tide's order with ↑, ↓ and a
// switch; any of them sends the whole list back, changed.
{
  const icons = [
    { id: "source", label: "Keyboard", shown: true },
    { id: "tray", label: "Other apps' icons", shown: false },
    { id: "session", label: "Lock and power", shown: true },
  ];
  sandbox.tide.update({ clockFiles: [], bar: { position: "top", icons } });
  const rows = () => ids["bar-icons"].children;
  assert.deepStrictEqual(rows().map((li) => li.children.map((c) => c.textContent)), [
    ["Keyboard", "↑", "↓", "On"],
    ["Other apps' icons", "↑", "↓", "Off"],
    ["Lock and power", "↑", "↓", "On"],
  ]);
  assert.strictEqual(rows()[0].children[1].disabled, true, "the first can't go up");
  assert.strictEqual(rows()[2].children[2].disabled, true, "the last can't go down");
  const list = (...pairs) => [{ barIcons: pairs.map(([id, shown]) => ({ id, shown })) }];
  sent.length = 0;
  rows()[1].children[3].listeners.click();
  assert.deepStrictEqual(sent, list(["source", true], ["tray", true], ["session", true]), "a switch turns its icon on");
  sent.length = 0;
  rows()[1].children[1].listeners.click();
  assert.deepStrictEqual(sent, list(["tray", false], ["source", true], ["session", true]), "↑ swaps it with the one above");
  sent.length = 0;
  rows()[0].children[2].listeners.click();
  assert.deepStrictEqual(sent, list(["tray", false], ["source", true], ["session", true]), "↓ with the one below");
  // The keyboard follows the icon it moved, so ↓ can be pressed again.
  rows()[0].children[2].focus();
  sandbox.tide.update({ clockFiles: [], bar: { position: "top", icons: [icons[1], icons[0], icons[2]] } });
  assert.strictEqual(sandbox.document.activeElement, rows()[1].children[2], "the keyboard stays on Keyboard's ↓");
  sandbox.document.activeElement = null;
}

// The Bar page's Layout list: the items by zone, each with its zone, ↑, ↓
// and a switch; ↑ and ↓ move one past its zone's end into the next, and
// any of them sends the whole list back, changed.
{
  sandbox.tide.update({ clockFiles: [], bar: { position: "top", layout: [
    { id: "logo", label: "Logo", zone: "left", shown: true },
    { id: "workspaces", label: "Workspaces", zone: "left", shown: true },
    { id: "title", label: "Window title", zone: "center", shown: true },
    { id: "icons", label: "Status icons", zone: "right", shown: true },
  ] } });
  const rows = () => ids["bar-layout"].children;
  assert.deepStrictEqual(rows().map((li) => li.children.map((c) => c.textContent)), [
    ["Logo", "Left", "↑", "↓", "On"],
    ["Workspaces", "Left", "↑", "↓", "On"],
    ["Window title", "Center", "↑", "↓", "On"],
    ["Status icons", "Right", "↑", "↓", "On"],
    ["Clocks", "Right", "↑", "↓", "On"],
  ]);
  assert.strictEqual(rows()[0].children[2].disabled, true, "the first can't go left");
  assert.strictEqual(rows()[4].children[3].disabled, true, "the last can't go right");
  assert.strictEqual(rows()[1].children[3].disabled, false);
  const list = (...items) => [{ barLayout: items.map(([id, zone, shown]) => ({ id, zone, shown })) }];
  sent.length = 0;
  rows()[1].children[3].listeners.click();
  assert.deepStrictEqual(sent, list(["logo", "left", true], ["workspaces", "center", true], ["title", "center", true], ["icons", "right", true], ["clocks", "right", true]),
    "↓ past the left zone's end starts the center");
  sent.length = 0;
  rows()[0].children[3].listeners.click();
  assert.deepStrictEqual(sent, list(["workspaces", "left", true], ["logo", "left", true], ["title", "center", true], ["icons", "right", true], ["clocks", "right", true]),
    "within a zone, ↓ swaps it with the next");
  sent.length = 0;
  rows()[2].children[4].listeners.click();
  assert.deepStrictEqual(sent, list(["logo", "left", true], ["workspaces", "left", true], ["title", "center", false], ["icons", "right", true], ["clocks", "right", true]),
    "a switch turns it off");
  // tide's list shows by zone, and what it leaves out goes after the item
  // it follows by default.
  sandbox.tide.update({ clockFiles: [], bar: { position: "bottom", layout: [{ id: "icons", zone: "left", shown: false }] } });
  assert.deepStrictEqual(rows().map((li) => li.children.slice(0, 2).map((c) => c.textContent).join(" ")),
    ["Logo Left", "Workspaces Left", "Status icons Left", "Window title Center", "Clocks Right"]);
  assert.strictEqual(rows()[2].children[4].textContent, "Off");
  // With no bar, the Layout list hides with the rest.
  sandbox.tide.update({ clockFiles: [], bar: { position: "menubar-middle" } });
  assert.strictEqual(ids["bar-drawn"].hidden, true);
  sandbox.tide.update({ clockFiles: [], bar: { position: "top" } });
  sent.length = 0;
}

// The Bar page's Colors: each mode's picker shows its color or the bar's
// own; a change sends it, and Default, only with a color set, takes it out.
{
  sandbox.tide.update({ clockFiles: [], bar: { position: "top", colors: { darkBarColor: "#13303a" } } });
  const rows = () => ids["bar-colors"].children;
  assert.deepStrictEqual(rows().map((li) => [li.children[0].textContent, li.children[1].value, li.children[2].disabled]), [
    ["Light background", "#ffffff", true],
    ["Dark background", "#13303a", false],
  ]);
  sent.length = 0;
  rows()[0].children[1].value = "#dfe3ee";
  rows()[0].children[1].listeners.change();
  assert.deepStrictEqual(sent, [{ barColor: { mode: "light", color: "#dfe3ee" } }]);
  sent.length = 0;
  rows()[1].children[2].listeners.click();
  assert.deepStrictEqual(sent, [{ barColor: { mode: "dark", color: null } }]);
  sent.length = 0;
}

// The Appearance page's Overview switch: icons unless tide says pictures
// are on, a click asks for the other, and pictures on without Screen
// Recording say so.
{
  sandbox.tide.update({ clockFiles: [], overview: { pictures: false } });
  const toggle = ids["overview-pictures"];
  assert.strictEqual(toggle.textContent, "App icons");
  assert.strictEqual(toggle.attrs["aria-pressed"], "false");
  assert.strictEqual(ids["overview-access"].textContent, "");
  sent.length = 0;
  toggle.listeners.click();
  assert.deepStrictEqual(sent, [{ overviewPictures: true }]);
  sandbox.tide.update({ clockFiles: [], overview: { pictures: true, granted: false } });
  assert.strictEqual(toggle.textContent, "Window pictures");
  assert.strictEqual(toggle.attrs["aria-pressed"], "true");
  assert.match(ids["overview-access"].textContent, /Screen Recording is off/);
  sandbox.tide.update({ clockFiles: [], overview: { pictures: true, granted: true } });
  assert.strictEqual(ids["overview-access"].textContent, "");
  sandbox.tide.update({ clockFiles: [], overview: { pictures: true } });
  assert.strictEqual(ids["overview-access"].textContent, "", "can't tell isn't off");
  sent.length = 0;
  toggle.listeners.click();
  assert.deepStrictEqual(sent, [{ overviewPictures: false }]);
}

// The macOS page: a switch, a choice and a folder, each sending the change;
// one tide sets gives it back to macOS; when one shows is said if it's not
// at once.
{
  sandbox.tide.update({ clockFiles: [], macos: { error: "", groups: [
    { label: "Finder", rows: [
      { name: "finder.showPathBar", label: "Show the path bar", kind: "bool", value: false, set: false, when: "now" },
    ] },
    { label: "Text", rows: [
      { name: "text.smoothing", label: "Font smoothing", kind: "choice", value: "light", set: true,
        when: "as apps reopen", choices: ["off", "light", "medium", "strong"] },
      { name: "screenshots.folder", label: "Save screenshots to", kind: "folder", value: "~/Desktop", set: false, when: "now" },
    ] },
  ] } });
  const box = ids["mac-groups"];
  assert.deepStrictEqual(box.children.map((c) => c.tag), ["h2", "p", "h2", "p", "p"]);
  const [, finder, , smoothing, folder] = box.children;
  sent.length = 0;
  const toggle = finder.children[1];
  assert.strictEqual(toggle.textContent, "Off");
  toggle.listeners.click();
  assert.deepStrictEqual(sent, [{ macSet: { name: "finder.showPathBar", value: true } }]);
  assert.strictEqual(finder.children.length, 2, "macOS's own: nothing to give back");
  assert.strictEqual(smoothing.children[1].textContent, "As apps reopen");
  assert.strictEqual(smoothing.children[3].textContent, "Light");
  sent.length = 0;
  smoothing.children[4].listeners.click();
  smoothing.children[2].listeners.click();
  smoothing.children[5].listeners.click();
  assert.deepStrictEqual(sent, [
    { macSet: { name: "text.smoothing", value: "medium" } },
    { macSet: { name: "text.smoothing", value: "off" } },
    { macReset: "text.smoothing" },
  ]);
  sent.length = 0;
  const input = folder.children[1];
  input.value = " ~/Pictures/Shots ";
  input.listeners.keydown({ key: "Enter" });
  assert.deepStrictEqual(sent, [{ macSet: { name: "screenshots.folder", value: "~/Pictures/Shots" } }]);

  // The same again draws nothing, so the keyboard stays where it was and a
  // folder being typed is kept; a change keeps the keyboard on its control.
  const macos = (smoothingValue, folderValue) => ({ error: "", groups: [
    { label: "Text", rows: [
      { name: "text.smoothing", label: "Font smoothing", kind: "choice", value: smoothingValue, set: true,
        when: "as apps reopen", choices: ["off", "light", "medium", "strong"] },
      { name: "screenshots.folder", label: "Save screenshots to", kind: "folder", value: folderValue, set: false, when: "now" },
    ] },
  ] });
  sandbox.tide.update({ clockFiles: [], macos: macos("light", "~/Desktop") });
  let [, smoothRow, folderRow] = box.children;
  smoothRow.children[4].focus();
  folderRow.children[1].value = "~/Pic";
  folderRow.children[1].listeners.input();
  sandbox.tide.update({ clockFiles: [], macos: macos("light", "~/Desktop") });
  assert.strictEqual(box.children[1], smoothRow, "unchanged: not drawn again");
  sandbox.tide.update({ clockFiles: [], macos: macos("medium", "~/Desktop") });
  [, smoothRow, folderRow] = box.children;
  assert.strictEqual(smoothRow.children[3].textContent, "Medium");
  assert.strictEqual(sandbox.document.activeElement, smoothRow.children[4], "the keyboard stays on ›");
  assert.strictEqual(folderRow.children[1].value, "~/Pic", "what's typed is kept");
  sandbox.tide.update({ clockFiles: [], macos: macos("medium", "~/Pictures") });
  assert.strictEqual(box.children[2].children[1].value, "~/Pictures", "a new folder set replaces it");

  // A percentage steps by 10, stopping at 0 and 100.
  const glass = (value) => ({ error: "", groups: [
    { label: "Appearance", rows: [
      { name: "appearance.liquidGlassTint", label: "Liquid Glass tint", kind: "percent", value, set: false,
        when: "as apps reopen" },
    ] },
  ] });
  sandbox.tide.update({ clockFiles: [], macos: glass(37) });
  let tint = box.children[1];
  assert.strictEqual(tint.children[3].textContent, "37%");
  sent.length = 0;
  tint.children[2].listeners.click();
  tint.children[4].listeners.click();
  assert.deepStrictEqual(sent, [
    { macSet: { name: "appearance.liquidGlassTint", value: 30 } },
    { macSet: { name: "appearance.liquidGlassTint", value: 50 } },
  ]);
  sandbox.tide.update({ clockFiles: [], macos: glass(0) });
  tint = box.children[1];
  assert.strictEqual(tint.children[2].disabled, true, "no less than 0");
  assert.strictEqual(tint.children[4].disabled, false);
  sandbox.tide.update({ clockFiles: [], macos: glass(100) });
  assert.strictEqual(box.children[1].children[4].disabled, true, "no more than 100");

  sandbox.tide.update({ clockFiles: [], macos: { error: "macos.json doesn't parse", groups: [] } });
  assert.strictEqual(ids["mac-error"].textContent, "macos.json doesn't parse");

  // Use macOS's clears an unsaved folder draft even when macOS's default matches the old base.
  const folderOnly = (set) => ({ error: "", groups: [
    { label: "Screenshots", rows: [
      { name: "screenshots.folder", label: "Save screenshots to", kind: "folder", value: "~/Desktop", set, when: "now" },
    ] },
  ] });
  sandbox.tide.update({ clockFiles: [], macos: folderOnly(true) });
  box.children[1].children[1].value = "~/Shots";
  box.children[1].children[1].listeners.input();
  box.children[1].children[2].listeners.click();
  sandbox.tide.update({ clockFiles: [], macos: folderOnly(false) });
  assert.strictEqual(box.children[1].children[1].value, "~/Desktop", "macReset clears unsaved draft");
}

// Bar Position buttons keep keyboard focus across redraws.
{
  sandbox.tide.update({ clockFiles: [], bar: { position: "top" } });
  const next = ids["bar-position"].children[3];
  next.focus();
  sandbox.tide.update({ clockFiles: [], bar: { position: "bottom" } });
  assert.strictEqual(sandbox.document.activeElement, ids["bar-position"].children[3], "bar position button keeps focus");
}

// Stale askingPreset does not shadow yours.pending or persist once yours.own is false.
{
  const presets = [{ value: "tide", label: "tide" }, { value: "dwm", label: "dwm" }];
  const showKeys = (yours) => sandbox.tide.update({
    clockFiles: [],
    shortcuts: { binds: [], failed: [], yours },
  });
  showKeys({ preset: "tide", own: true, presets, rows: [] });
  ids["keys-presets"].children[2].listeners.click();
  assert.strictEqual(ids["keys-ask"].hidden, false);
  assert.ok(ids["keys-ask"].children[0].textContent.includes("Start from dwm"));
  // A pending swap replaces the stale preset prompt.
  showKeys({ preset: "tide", own: true, presets, rows: [], pending: { label: "Super+T", does: "Terminal" } });
  assert.strictEqual(ids["keys-ask"].hidden, false);
  assert.ok(ids["keys-ask"].children[0].textContent.includes("Swap them?"), "pending swap not shadowed by askingPreset");
  // Trigger askingPreset again, then clear own.
  ids["keys-presets"].children[2].listeners.click();
  showKeys({ preset: "tide", own: false, presets, rows: [] });
  assert.strictEqual(ids["keys-ask"].hidden, true, "askingPreset cleared when own becomes false");
}

// Dragging a Mouse slider and releasing without a value change (pointerup, no change) unfreezes updates.
{
  sandbox.tide.update({ clockFiles: [], mouse: { problem: "", pointer: { speed: 0.35 } } });
  const slider = ids["mouse-rows"].children[1].children[1];
  slider.value = "0.6";
  slider.listeners.input();
  slider.listeners.pointerup();
  sandbox.tide.update({ clockFiles: [], mouse: { problem: "", pointer: { speed: 0.5 } } });
  assert.strictEqual(ids["mouse-rows"].children[1].children[2].textContent, "0.5", "pointerup unfreezes mouse slider");
}

// Switching away from Appearance closes an open wallpaper grid so Escape closes the window.
{
  sandbox.tide.update({
    clockFiles: [],
    appearance: { chosen: true, dark: false },
    appearanceFiles: { shared: JSON.stringify({ mode: "light" }), local: "{}" },
  });
  sandbox.tide.reveal("appearance");
  const walls = ids.wallpapers.children.filter((li) => li.className !== "position");
  walls[0].children[3].listeners.click();
  sent.length = 0;
  sandbox.tide.reveal("clocks");
  assert.ok(sent.some((m) => m.wallpapersClosed === true), "switching page closes wallpaper grid");
  sent.length = 0;
  docListeners.keydown({ key: "Escape" });
  assert.ok(sent.some((m) => m.close === true), "Escape on new page closes settings window");
}

console.log("settings page: ok");

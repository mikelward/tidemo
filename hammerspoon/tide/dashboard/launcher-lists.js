// The dashboard launcher's stand-in for tileco's launcher.js (SPEC.md §9.2):
// tileco's own, with two lists that are chromeOS's swapped for tide's. The
// Actions scope's rows are the switcher's Actions tab, and the settings
// sections are Tide Settings' (launcher.lua's SETTINGS_SECTIONS), from the
// feed. The rest is tileco's matching, ranking and footer, unchanged.

import {
  arrowStep as tilecoArrowStep,
  attentionRows as tilecoAttentionRows,
  barAtBottom as tilecoBarAtBottom,
  emptyText as tilecoEmptyText,
  footerKeys as tilecoFooterKeys,
  footerText as tilecoFooterText,
  items as tilecoItems,
  limitFor as tilecoLimitFor,
  logoTapped as tilecoLogoTapped,
  nextScope as tilecoNextScope,
  opening as tilecoOpening,
  rank as tilecoRank,
  renameRow as tilecoRenameRow,
  SCOPE_ORDER as TILECO_SCOPE_ORDER,
  SECTION_KEY as TILECO_SECTION_KEY,
  workspaceRows as tilecoWorkspaceRows,
} from "./launcher.js";
import { feed } from "./launcher-chrome.js";

export const arrowStep = tilecoArrowStep;
export const attentionRows = tilecoAttentionRows;
export const barAtBottom = tilecoBarAtBottom;
export const emptyText = tilecoEmptyText;
export const footerKeys = tilecoFooterKeys;
export const footerText = tilecoFooterText;
export const items = tilecoItems;
export const limitFor = tilecoLimitFor;
export const logoTapped = tilecoLogoTapped;
export const nextScope = tilecoNextScope;
export const opening = tilecoOpening;
export const rank = tilecoRank;
export const renameRow = tilecoRenameRow;
export const SCOPE_ORDER = TILECO_SCOPE_ORDER;
export const SECTION_KEY = TILECO_SECTION_KEY;
export const workspaceRows = tilecoWorkspaceRows;

// The page a right-click on each bar item opens, by Tide Settings' ids in
// place of tileco's sections: the cup opens Idle, as on tide's own bar,
// and the logo and the bar off its items the Bar page.
export const BAR_SECTIONS = Object.freeze({
  bar: "bar",
  logo: "bar",
  workspaces: "workspaces",
  title: "workspaces",
  "keep-awake": "idle",
  clocks: "clocks",
});

export function actions() {
  return feed.actions.map((a) => ({ ...a }));
}

export function settingsSections() {
  return feed.sections.map((s) => ({ ...s }));
}

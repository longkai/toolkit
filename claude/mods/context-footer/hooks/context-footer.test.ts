import { expect, test } from "claude-code/testing";

import { footerLayout, visibleCache } from "./context-footer.mjs";

const READING = {
  model: "deepseek-v4.1-flash",
  effort: "max",
  percent: 61,
  cache: 85,
  speed: 52,
};

const MODES = ["auto mode on"];

const MODEL = "🤖 deepseek-v4.1-flash max";
const CONTEXT = "☂️ 61%";
const CACHE = "🎯 85%";
const SPEED = "⚡️ 52t/s";

const ALL = ["auto mode on", MODEL, CONTEXT, CACHE, SPEED];
const DATA = [MODEL, CONTEXT, CACHE, SPEED];
const SHED = [MODEL, CACHE, SPEED];
const SHED_NO_CACHE = [MODEL, SPEED];

function rows(columns?: number, isFullscreen?: boolean): string[][] {
  const viewport = columns === undefined ? undefined : { columns, isFullscreen };
  return footerLayout(READING, MODES, viewport).rows.map((row) =>
    row.map((segment) => segment.parts.map((part) => part.text).join("")),
  );
}

test("shows every item on one row when it fits", () => {
  expect(rows(140, true)).toEqual([ALL]);
  expect(rows(100, false)).toEqual([ALL]);
  expect(rows(80, true)).toEqual([ALL]);
  expect(rows(80, false)).toEqual([ALL]);
});

test("drops the mode labels next", () => {
  expect(rows(68, false)).toEqual([DATA]);
  expect(rows(67, false)).toEqual([DATA]);
});

test("keeps the whole row at the narrow main-screen width", () => {
  expect(rows(62, false)).toEqual([DATA]);
  expect(rows(60, true)).toEqual([DATA]);
});

test("drops the context percentage before the cache rate", () => {
  expect(rows(50, false)).toEqual([SHED]);
});

test("drops the cache rate when the context-free row is still too wide", () => {
  expect(rows(40, true)).toEqual([SHED_NO_CACHE]);
});

test("folds onto two rows before dropping the cache rate", () => {
  expect(rows(28, true)).toEqual([["deepseek-v4.1-flash max"], ["🎯85%", "⚡️52t/s"]]);
});

test("keeps the context percentage alone at the smallest width", () => {
  expect(rows(12, true)).toEqual([["☂️61%"]]);
});

test("left-aligns narrow layouts at the prompt edge", () => {
  expect(footerLayout(READING, MODES, { columns: 50 }).width).toBe(46);
  expect(footerLayout(READING, MODES, { columns: 80 }).width).toBe(76);
  expect(footerLayout(READING, MODES, { columns: 120 }).width).toBeUndefined();
});

test("shows the cache rate only on a real drop", () => {
  expect(visibleCache({ input: 0, create: 0, read: 0 })).toBeUndefined();
  expect(visibleCache({ input: 99_000, create: 0, read: 0 })).toBeUndefined();
  expect(visibleCache({ input: 100_000, create: 0, read: 0 })).toBe(0);
  expect(visibleCache({ input: 1_000, create: 1_000, read: 98_000 })).toBeUndefined();
  expect(visibleCache({ input: 11_000, create: 0, read: 89_000 })).toBe(89);
});

test("shows every item when the width is unknown", () => {
  expect(rows()).toEqual([ALL]);
});

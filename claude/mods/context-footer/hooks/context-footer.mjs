// Adds the context-window percentage to the footer's SessionMode line.

let reading = null;
let totals = { input: 0, create: 0, read: 0 };
let sessionKey = null;
let currentEffort;
let lastSpeed;

export function register(on) {
  on("session.start", async ($, e, next) => {
    const result = await next(e);
    reading = null;
    currentEffort = await lastEffort($);
    await loadTotals($);
    await takeReading($);
    return result;
  });

  on("session.end", async ($, e, next) => {
    const result = await next(e);
    if (e.reason === "clear") {
      reading = null;
      await clearTotals($);
    }
    return result;
  });

  on("turn.start", async ($, e, next) => {
    const result = await next(e);
    if (!e.agentId) {
      await takeReading($);
    }
    return result;
  });

  on("classic.PostModelSwitch", async ($, e, next) => {
    const result = await next(e);
    currentEffort = await lastEffort($);
    await takeReading($);
    return result;
  }).catch(($, e, next) => next(e));

  on("turn.step", async function* ($, e, next) {
    if (!e.agentId) {
      const effort = e.effort === undefined ? undefined : String(e.effort);
      await rememberEffort($, e.model, effort);
      if (effort !== currentEffort) {
        currentEffort = effort;
        if (reading) reading.effort = effort;
        $.ui.invalidate("ui.render");
      }
    }
    yield* next(e);
  });

  on("turn.complete", async ($, e, next) => {
    const result = await next(e);
    if (!e.agentId) {
      const usage = result.usage ?? e.usage;
      if (usage) {
        totals.input += usage.input_tokens ?? 0;
        totals.create += usage.cache_creation_input_tokens ?? 0;
        totals.read += usage.cache_read_input_tokens ?? 0;
        const speed = tokensPerSecond(usage.output_tokens, e.durationMs);
        if (speed !== undefined) {
          lastSpeed = speed;
        }
      }
      await saveTotals($);
      await takeReading($);
    }
    return result;
  });

  on("ui.render", { component: "SessionMode" }, ($, e, next) => {
    if (!reading) {
      return next(e);
    }
    const { Box, Text } = $.ui.resolve(e);
    const modes = Array.isArray(e.props.modes) ? e.props.modes : [];
    const { rows, width } = footerLayout(reading, modes, e.viewport);

    const rowNodes = rows.map((row) => {
      const children = [];
      for (const segment of row) {
        if (children.length > 0) {
          children.push(Text({ color: "subtle", children: SEPARATOR }));
        }
        for (const part of segment.parts) {
          const props = { children: part.text, wrap: "truncate-end" };
          if (part.color) props.color = part.color;
          if (part.bold) props.bold = true;
          children.push(Text(props));
        }
      }
      return Box({ flexDirection: "row", flexWrap: "nowrap", children });
    });

    if (width === undefined) {
      return rowNodes[0];
    }
    return Box({
      flexDirection: rows.length === 1 ? "row" : "column",
      alignItems: "flex-start",
      width,
      children: rowNodes,
    });
  });
}

const SEPARATOR = " · ";

// The token counts repeat the context percentage's numbers; kept for a wider
// layout or a quick look, but off by default.
const SHOW_TOKENS = false;

// The engine lays this row out in the prompt's width: no padding in fullscreen,
// two cells each side on the main screen.
const MAIN_SCREEN_RESERVE = 4;
const FULLSCREEN_RESERVE = 0;
const NARROW_COLUMNS = 100;

const RANK = {
  context: 0,
  modes: 1,
  model: 2,
  cache: 3,
  tokens: 4,
  speed: 5,
};

// The items in display order. The model, context, cache rate, token counts, and
// speed are this mod's own data and keep a line together when they can. The mode
// labels, which other plugins may make long, are the first to go. The context
// percentage goes next; then spacing and the robot icon tighten; the cache rate
// goes after that, and only then does the data fold onto two rows or drop items.
export function footerLayout(state, modes, viewport) {
  const budget = widthBudget(viewport);
  const width = Number.isFinite(budget) ? budget : undefined;
  const narrow = typeof viewport?.columns === "number" && viewport.columns <= NARROW_COLUMNS;
  const segments = footerSegments(state, modes);
  const withoutModes = segments.filter((segment) => !segment.modes);
  const shed = withoutModes.filter((segment) => !segment.context);
  let compactShed;
  let leanShed;
  let compactNoCache;
  let leanNoCache;
  const stages = [
    { rows: () => segments, tight: false },
    { rows: () => withoutModes, tight: false },
    { rows: () => shed, tight: true },
    { rows: () => (compactShed ??= compactSegments(shed)), tight: true },
    { rows: () => (leanShed ??= dropModelIcon(compactShed)), tight: true },
    { rows: () => shed.filter((segment) => !segment.cache), tight: true },
    { rows: () => (compactNoCache ??= compactShed.filter((segment) => !segment.cache)), tight: true },
    { rows: () => (leanNoCache ??= leanShed.filter((segment) => !segment.cache)), tight: true },
  ];
  for (const stage of stages) {
    const rows = stage.rows();
    if (rowWidth(rows) <= budget) {
      return { rows: [rows], width: stage.tight || narrow ? width : undefined };
    }
  }
  const split = splitRows(leanShed, budget) ?? splitRows(leanNoCache, budget);
  if (split) {
    return { rows: split, width };
  }
  return { rows: [fitRow(dropModelIcon(compactSegments(withoutModes)), budget)], width };
}

function widthBudget(viewport) {
  const columns = viewport?.columns;
  if (typeof columns !== "number" || columns <= 0) {
    return Infinity;
  }
  const reserve = viewport?.isFullscreen === true ? FULLSCREEN_RESERVE : MAIN_SCREEN_RESERVE;
  return Math.max(12, columns - reserve);
}

// The model's robot adds no meaning once the name reads on its own, so it is
// the second thing to give up.
function dropModelIcon(segments) {
  return rewriteParts(
    segments,
    (text) => text.replace(/^\p{Extended_Pictographic}\uFE0F?/u, ""),
    (segment) => segment.rank === RANK.model,
  );
}

// The emoji already separate each field, so the space after one is the first
// thing to give up when a row is a few cells too wide.
function compactSegments(segments) {
  return rewriteParts(
    segments,
    (text) => text.replace(/^(\p{Extended_Pictographic}\uFE0F?) /u, "$1"),
  );
}

function rewriteParts(segments, rewrite, match = () => true) {
  return segments.map((segment) => {
    if (!match(segment)) {
      return segment;
    }
    let changed = false;
    const parts = segment.parts.map((part) => {
      const text = rewrite(part.text);
      if (text === part.text) {
        return part;
      }
      changed = true;
      return { ...part, text };
    });
    return changed ? makeSegment(segment.rank, parts, segment) : segment;
  });
}

function splitRows(segments, budget) {
  let best = null;
  for (let index = 1; index < segments.length; index++) {
    const top = segments.slice(0, index);
    const bottom = segments.slice(index);
    const topWidth = rowWidth(top);
    const bottomWidth = rowWidth(bottom);
    if (topWidth > budget || bottomWidth > budget) {
      continue;
    }
    const widest = Math.max(topWidth, bottomWidth);
    const imbalance = Math.abs(topWidth - bottomWidth);
    if (best === null || widest < best.widest || (widest === best.widest && imbalance < best.imbalance)) {
      best = { rows: [top, bottom], widest, imbalance };
    }
  }
  return best === null ? null : best.rows;
}

function fitRow(segments, budget) {
  const chosen = new Set();
  let used = 0;
  for (const segment of [...segments].sort((a, b) => a.rank - b.rank)) {
    const gap = chosen.size > 0 ? SEPARATOR.length : 0;
    if (segment.rank === RANK.context || used + gap + segment.width <= budget) {
      chosen.add(segment);
      used += gap + segment.width;
    }
  }
  return segments.filter((segment) => chosen.has(segment));
}

function rowWidth(segments) {
  return segments.reduce((sum, segment) => sum + segment.width, 0)
    + Math.max(0, segments.length - 1) * SEPARATOR.length;
}

function footerSegments(state, modes) {
  const segments = [];

  if (modes.length > 0) {
    const parts = [];
    modes.forEach((mode, index) => {
      if (index > 0) parts.push({ text: " & ", color: "subtle" });
      parts.push({ text: String(mode), color: modeColor(mode) ?? "subtle" });
    });
    segments.push({ ...makeSegment(RANK.modes, parts), modes: true });
  }

  if (state.model) {
    const parts = [{ text: `🤖 ${state.model}`, color: "autoAccept", bold: true }];
    if (state.effort) {
      parts.push({ text: ` ${state.effort}`, color: effortColor(state.effort) });
    }
    segments.push(makeSegment(RANK.model, parts));
  }

  const ctxColor = state.percent >= 75 ? "error" : state.percent >= 50 ? "warning" : state.percent >= 25 ? "suggestion" : "success";
  segments.push({
    ...makeSegment(RANK.context, [
      { text: `${weatherIcon(state.percent)} ` },
      { text: `${state.percent}%`, color: ctxColor },
    ]),
    context: true,
  });

  if (SHOW_TOKENS && state.tokens !== undefined && state.window !== undefined) {
    segments.push(makeSegment(RANK.tokens, [
      { text: `🎟️ ${short(state.tokens)}/${short(state.window)}`, color: "subtle" },
    ]));
  }
  if (state.cache !== undefined) {
    const cacheColor = state.cache < 75 ? "error" : "warning";
    segments.push({
      ...makeSegment(RANK.cache, [
        { text: `🎯 ${cacheText(state.cache)}%`, color: cacheColor },
      ]),
      cache: true,
    });
  }

  if (state.speed !== undefined) {
    segments.push(makeSegment(RANK.speed, [
      { text: `⚡️ ${state.speed}t/s`, color: "success" },
    ]));
  }

  return segments;
}

// `.length` approximates terminal cells: names are ASCII, and the emoji
// overcount by at most one cell.
function makeSegment(rank, parts, base) {
  const width = parts.reduce((sum, part) => sum + part.text.length, 0);
  return { ...base, rank, parts, width };
}

// No API reports the effort level before a request, so the footer shows the
// level of the last main request each model made, kept across sessions.
async function lastEffort($) {
  try {
    const table = await efforts($);
    return table[modelKey(await $.session.model())];
  } catch {
    return undefined;
  }
}

async function rememberEffort($, model, effort) {
  try {
    if (effort === undefined) return;
    const table = await efforts($);
    const key = modelKey(model);
    if (table[key] === effort) return;
    await $.store.set("effort-by-model", { ...table, [key]: effort });
  } catch {
    // Best-effort.
  }
}

async function efforts($) {
  return (await $.store.get("effort-by-model")) ?? {};
}

function modelKey(model) {
  return String(model ?? "").toLowerCase().replace(/\[1m\]$/, "");
}

async function takeReading($) {
  try {
    const { context } = await $.session.usage();
    if (!context || !context.window) {
      return;
    }
    let model = reading?.model ?? "";
    try {
      const m = await $.session.model();
      model = typeof m === "string" ? m : (m?.id ?? m?.display_name ?? model);
    } catch {
      // Keep the previous model name when the session cannot report it.
    }
    reading = {
      model: shortModel(model),
      effort: currentEffort,
      tokens: typeof context.tokens === "number" ? context.tokens : undefined,
      window: context.window,
      percent: Math.round(context.percent ?? ((context.tokens ?? 0) / context.window) * 100),
      cache: visibleCache(totals),
      speed: lastSpeed,
    };
    $.ui.invalidate("ui.render");
  } catch {
    // Keep the last reading when usage is unavailable.
  }
}

async function loadTotals($) {
  try {
    sessionKey = `cache:${await $.session.id()}`;
    const saved = await $.store.get(sessionKey);
    if (saved && typeof saved === "object") {
      totals = {
        input: Number(saved.input) || 0,
        create: Number(saved.create) || 0,
        read: Number(saved.read) || 0,
      };
      lastSpeed = typeof saved.speed === "number" ? saved.speed : (await seedFromTranscript($)).speed;
      return;
    }
    const seeded = await seedFromTranscript($);
    totals = seeded.totals;
    lastSpeed = seeded.speed;
    if (totals.input + totals.create + totals.read > 0) {
      await saveTotals($);
    }
  } catch {
    totals = { input: 0, create: 0, read: 0 };
  }
}

// The totals sum every main response in the tail; the speed covers its last
// real prompt and the assistant responses that followed it.
async function seedFromTranscript($) {
  const zero = { input: 0, create: 0, read: 0 };
  const lines = await transcriptLines($);
  if (lines === null) {
    return { totals: zero, speed: undefined };
  }
  let input = 0;
  let create = 0;
  let read = 0;
  let startAt;
  let output = 0;
  let lastAt;
  for (const line of lines) {
    if (!line) continue;
    let entry;
    try {
      entry = JSON.parse(line);
    } catch {
      continue;
    }
    if (entry.isSidechain) continue;
    if (entry.type === "user") {
      if (entry.isMeta || !isPrompt(entry)) continue;
      const at = Date.parse(entry.timestamp);
      if (Number.isFinite(at)) {
        startAt = at;
        output = 0;
        lastAt = undefined;
      }
      continue;
    }
    if (entry.type !== "assistant") continue;
    const usage = entry.message?.usage;
    if (!usage) continue;
    input += usage.input_tokens ?? 0;
    create += usage.cache_creation_input_tokens ?? 0;
    read += usage.cache_read_input_tokens ?? 0;
    output += usage.output_tokens ?? 0;
    const at = Date.parse(entry.timestamp);
    if (Number.isFinite(at)) {
      lastAt = at;
    }
  }
  const elapsed = startAt !== undefined && lastAt !== undefined && lastAt > startAt
    ? lastAt - startAt
    : 0;
  return {
    totals: { input, create, read },
    speed: tokensPerSecond(output, elapsed),
  };
}

async function transcriptLines($) {
  try {
    const home = await $.env.get("HOME");
    const configDir = (await $.env.get("CLAUDE_CONFIG_DIR")) ?? (home ? `${home}/.claude` : "");
    const id = await $.session.id();
    const root = await $.session.root();
    if (!configDir || !id || !root) {
      return null;
    }
    const dir = root.replace(/[^a-zA-Z0-9]/g, "-");
    const file = String(id).endsWith(".jsonl") ? String(id) : `${id}.jsonl`;
    const path = `${configDir}/projects/${dir}/${file}`;
    const { stdout, exitCode } = await $.process.run(
      ["tail", "-c", "4194304", path],
      { timeoutMs: 30000 },
    );
    if (exitCode !== 0 || !stdout) {
      return null;
    }
    const lines = stdout.split("\n");
    lines.shift();
    return lines;
  } catch {
    return null;
  }
}

function isPrompt(entry) {
  const content = entry.message?.content;
  if (typeof content === "string") {
    return content.trim() !== "";
  }
  if (Array.isArray(content)) {
    return content.some((block) => block?.type === "text");
  }
  return false;
}

function sessionState() {
  return { ...totals, speed: lastSpeed };
}

async function saveTotals($) {
  try {
    sessionKey = `cache:${await $.session.id()}`;
    await $.store.set(sessionKey, sessionState());
  } catch {
    // Cache stats are best-effort.
  }
}

async function clearTotals($) {
  totals = { input: 0, create: 0, read: 0 };
  lastSpeed = undefined;
  try {
    if (sessionKey) await $.store.set(sessionKey, sessionState());
  } catch {
    // Best-effort.
  }
}

function tokensPerSecond(output, ms) {
  if (!(output > 0) || !(ms > 0)) {
    return undefined;
  }
  return Math.round(output / (ms / 1000));
}

function effortColor(effort) {
  switch (String(effort)) {
    case "low": return "subtle";
    case "medium": return "success";
    case "high": return "warning";
    case "xhigh": return "suggestion";
    case "max": return "claude";
    default: return "subtle";
  }
}

function weatherIcon(percent) {
  if (percent < 25) return "☀️";
  if (percent < 50) return "☁️";
  if (percent < 75) return "☂️";
  if (percent < 90) return "⛈️";
  return "🚨";
}

function modeColor(mode) {
  const text = String(mode);
  if (/auto/i.test(text)) return "warning";
  if (/accept/i.test(text)) return "autoAccept";
  if (/plan/i.test(text)) return "planMode";
  return undefined;
}

function cacheText(cache) {
  return cache.toFixed(1).replace(/\.0$/, "");
}

const CACHE_ALERT_BELOW = 90;
const CACHE_MIN_TOKENS = 100_000;

// A healthy harness keeps this near 100%; only a drop is worth a footer item.
export function visibleCache(totals) {
  const total = totals.input + totals.create + totals.read;
  if (total < CACHE_MIN_TOKENS) {
    return undefined;
  }
  const percent = (100 * totals.read) / total;
  return percent < CACHE_ALERT_BELOW ? percent : undefined;
}

function shortModel(model) {
  return String(model ?? "").replace(/^claude-/, "").replace(/\[1m\]$/, "");
}

function short(n) {
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(n % 1_000_000 === 0 ? 0 : 1)}M`;
  if (n >= 1_000) return `${(n / 1_000).toFixed(n % 1_000 === 0 ? 0 : 1)}k`;
  return String(n);
}

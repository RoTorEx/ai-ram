// Sample data, shared state, the five views and the agent terminal. All names and tasks are invented.
const PAGES = [["index", "Overview"], ["01-list", "1 List"], ["02-breakdown", "2 Breakdown"], ["03-lanes", "3 Lanes"], ["04-journal", "4 Journal"], ["05-menu-bar", "5 Menu bar"]];
const root = document.documentElement, page = document.body.dataset.page;
root.dataset.theme = new URLSearchParams(location.search).get("theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
const bar = document.createElement("header");
bar.className = "bar";
document.body.prepend(bar);
function drawBar() {
  bar.innerHTML = `<b>AI Board</b><nav>${PAGES.map(([id, name]) => `<a href="${id}.html?theme=${root.dataset.theme}"${id === page ? ' aria-current="page"' : ""}>${name}</a>`).join("")}</nav><button type="button">Light / dark</button>`;
  bar.querySelector("button").onclick = () => { root.dataset.theme = root.dataset.theme === "dark" ? "light" : "dark"; drawBar(); };
}
drawBar();

const ISSUES = { "ORC-41": "Harvest log works offline", "ORC-38": "Faster start on old phones", "LAN-12": "Lantern 2.0 config format" };
// n, project, issue, title, brief, state, by, log of [minutes ago, author, text], oldest first
const seed = () => [
  [14, "orchard", "ORC-41", "Store new entries in a local queue", "Entries saved without a connection go to a queue table.\nCheck: turn the network off, add three entries, restart, all three are there.", "done", "codex", [[205, "codex", "Queue table added, writes go through it."], [171, "codex", "Done. Three offline entries survive a restart. 12 tests pass."]]],
  [15, "orchard", "ORC-41", "Send the queue when the connection returns", "Send oldest first. Keep an entry in the queue until the server confirms it.\nCheck: no duplicates after a dropped connection.", "taken", "claude", [[34, "claude", "Sending works. Now covering a connection lost mid-request."], [8, "claude", "Found a duplicate when the reply is lost. Adding a request ID."]]],
  [23, "orchard", "ORC-41", "Show how many entries are waiting to send", "Small counter next to the sync icon. Hidden at zero.\nCheck: goes 3, 2, 1, hidden while the queue drains.", "free", "", []],
  [24, "orchard", "ORC-41", "Resolve edits made on two devices", "Last edit wins per field, not per entry.\nCheck: edit weight on one device and notes on another, both stay.", "free", "", []],
  [19, "orchard", "ORC-38", "Load the photo list after the first screen", "The photo list blocks the first screen for about a second.\nCheck: first screen appears before any photo request.", "taken", "codex", [[12, "codex", "Moved loading out of startup. Measuring on the test phone."]]],
  [20, "orchard", "ORC-38", "Remove the unused chart library", "Nothing imports it since the redesign.\nCheck: build passes, bundle gets smaller.", "done", "kimi", [[96, "kimi", "Done. Removed, build passes, bundle is 214 KB smaller."]]],
  [21, "lantern", "LAN-12", "Read the old and the new config file", "Prefer the new file when both exist, and say so once.\nCheck: fixtures for old, new, both and neither.", "done", "claude", [[140, "claude", "Done. Four fixtures pass, the notice prints once."]]],
  [22, "lantern", "LAN-12", "Write the migrate command", "Print the new file by default. Write it only with --write.\nCheck: never changes the old file.", "free", "", [[62, "kimi", "Put back: needs the final key names from #25 first."]]],
  [25, "lantern", "LAN-12", "Settle key names in the new config", "Pick one style for all keys and list every rename.\nCheck: table of renames in docs/config.md.", "free", "", []],
  [26, "lantern", "", "Fix the broken link in the install guide", "The Linux section points to a page that moved.", "free", "", []],
  [27, "atlas-web", "", "Find out why the nightly test fails", "Fails about one night in four, always in the map test.\nCheck: a cause, or 20 clean runs.", "free", "", []],
].map(([n, p, from, title, body, s, by, log]) => ({ n, p, from, title, body, s, by, log }));

let tasks, step, out, ui;
const esc = (v) => String(v).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const svg = (d) => `<svg class="i" viewBox="0 0 16 16" aria-hidden="true">${d}</svg>`;
const PLUS = svg('<path d="M8 3.25v9.5M3.25 8h9.5"/>'), LISTI = svg('<path d="M6 4h8M6 8h8M6 12h8M2.5 4h.01M2.5 8h.01M2.5 12h.01"/>');
const ago = (m) => m < 1 ? "just now" : m < 60 ? `${m} min` : `${Math.floor(m / 60)} h ${m % 60 ? `${m % 60} min` : ""}`.trim();
const get = (n) => tasks.find((t) => t.n === n);
const is = (s) => tasks.filter((t) => t.s === s);
const last = (t) => t.log.at(-1);
const projects = () => [...new Set(tasks.map((t) => t.p))];
const doneOrder = (a, b) => (last(a)?.[0] ?? 0) - (last(b)?.[0] ?? 0);

// Changes, used by both the window and the terminal
const add = (title, p, from = "", body = "") => { const n = Math.max(0, ...tasks.map((t) => t.n)) + 1; tasks.push({ n, p, from, title, body, s: "free", by: "", log: [] }); return n; };
const change = (n, s, by, text) => { const t = get(n); if (!t) return; if (text) t.log.push([0, by, text]); t.s = s; t.by = s === "free" ? "" : by; };

const dot = (t) => `<span class="dot ${t.s}" role="img" aria-label="${t.s}"></span>`;
const key = (t) => t.from ? `<span class="key">${t.from}</span>` : "";
const who = (t) => t.s === "taken" ? `<span class="who">${esc(t.by)}${last(t) ? ` · ${ago(last(t)[0])}` : ""}</span>` : "";
const row = (t, attr, withKey = true) => `<button class="row ${t.s}" data-sel="${t.n}" ${attr}>${dot(t)}<span class="num">#${t.n}</span><span class="t trunc">${esc(t.title)}</span>${who(t)}${withKey ? key(t) : ""}</button>`;
const log = (t) => t.log.length ? `<ul class="log">${[...t.log].reverse().map(([m, by, text]) => `<li><time>${ago(m)}</time><span><b>${esc(by)}</b> ${esc(text)}</span></li>`).join("")}</ul>` : "";
const acts = (t) => `<div class="acts">${t.s === "done" ? `<button class="btn" data-set="free">Reopen</button>` : `<button class="btn" data-set="done">Mark done</button>`}${t.s === "taken" ? `<button class="btn" data-set="free">Put back</button>` : ""}<button class="btn" data-set="delete">Delete</button></div>`;
const detail = (t) => `<p class="body">${esc(t.body) || '<span class="mu">No brief.</span>'}</p>${log(t)}${acts(t)}`;
const form = (p) => `<form class="new">${PLUS}<input class="f" id="title" aria-label="New task" placeholder="New task" autocomplete="off">${p ? "" : `<select id="project" aria-label="Project">${projects().map((x) => `<option${x === ui.project ? " selected" : ""}>${esc(x)}</option>`).join("")}</select>`}</form>`;
const seg = (name, opts) => `<div class="seg">${opts.map(([v, label]) => `<button data-ui="${name}:${v}" aria-pressed="${ui[name] === v}">${label}</button>`).join("")}</div>`;
const win = (w, inner) => `<div class="win" style="width:${w}px"><div class="tb">AI Board</div>${inner}</div>`;
const counts = () => [["open", `Open ${tasks.length - is("done").length}`], ["done", `Done ${is("done").length}`]];

function grouped(fold) {
  const list = tasks.filter((t) => (t.s === "done") === (ui.show === "done"));
  return projects().map((p) => {
    const mine = list.filter((t) => t.p === p).sort((a, b) => (b.s === "taken") - (a.s === "taken") || a.n - b.n);
    return mine.length ? `<h3 class="group">${esc(p)}<span>${mine.length}</span></h3>${mine.map((t) => fold
      ? row(t, `aria-expanded="${ui.sel === t.n}"`) + (ui.sel === t.n ? `<div class="open">${detail(t)}</div>` : "")
      : row(t, "", false)).join("")}` : "";
  }).join("") || '<p class="none">Nothing here.</p>';
}

const VIEWS = {
  "01-list": () => win(760, `<div style="display:flex;gap:12px;padding:4px 20px 14px"><div style="flex:1">${form()}</div>${seg("show", counts())}</div><div class="sheet scroll" data-keep style="height:560px">${grouped(true)}</div>`),

  "02-breakdown": () => {
    const issues = [...Object.keys(ISSUES), ""];
    const mine = tasks.filter((t) => t.from === ui.issue).sort((a, b) => a.n - b.n);
    return win(860, `<div class="split" style="grid-template-columns:290px 1fr;height:600px"><div class="issues scroll" data-keep>${issues.map((k) => {
      const kids = tasks.filter((t) => t.from === k), done = kids.filter((t) => t.s === "done").length;
      const order = { done: 0, taken: 1, free: 2 };
      return `<button class="issue" data-ui="issue:${k}" aria-pressed="${ui.issue === k}"><strong>${ISSUES[k] || "No issue"}</strong><span class="mu">${k ? `${k} · ` : ""}${done} of ${kids.length} done</span><span class="bits">${[...kids].sort((a, b) => order[a.s] - order[b.s]).map((t) => `<i class="${t.s}"></i>`).join("")}</span></button>`;
    }).join("")}</div><div class="pane scroll" data-keep><header><h3>${ISSUES[ui.issue] || "No issue"}</h3><p class="mu">${ui.issue || "Tickets that did not come from Linear"}</p></header>${mine.map((t) => row(t, `aria-expanded="${ui.sel === t.n}"`, false) + (ui.sel === t.n ? `<div class="open">${detail(t)}</div>` : "")).join("")}<div style="padding:12px 20px">${form(!!ui.issue)}</div></div></div>`);
  },

  "03-lanes": () => {
    const card = (t) => `<button class="card" data-sel="${t.n}" aria-pressed="${ui.sel === t.n}"><span>${esc(t.title)}</span>${t.s !== "free" && last(t) ? `<q>${esc(last(t)[2])}</q>` : ""}<span class="meta"><span class="num">#${t.n}</span>${key(t) || `<span class="key">${esc(t.p)}</span>`}${who(t)}</span></button>`;
    const lane = (s, name, list) => `<section class="lane"><h3>${name}<span>${list.length}</span></h3><div data-keep>${list.map(card).join("")}</div></section>`;
    const t = get(ui.sel);
    return win(900, `<div style="padding:4px 16px 12px">${form()}</div><div class="lanes" style="height:390px">${lane("free", "Free", is("free"))}${lane("taken", "Taken", is("taken"))}${lane("done", "Done", is("done").sort(doneOrder))}</div><div class="drawer scroll">${t ? `<h3>#${t.n} ${esc(t.title)}</h3>${detail(t)}` : '<p class="mu">Choose a ticket to read it.</p>'}</div>`);
  },

  "04-journal": () => {
    const all = tasks.flatMap((t) => t.log.map((l, i) => ({ t, l, i }))).sort((a, b) => a.l[0] - b.l[0] || b.i - a.i);
    const q = (name, list) => `<h3>${name} <span>${list.length}</span></h3>${list.map((t) => `<button class="row" data-sel="${t.n}" aria-pressed="${ui.sel === t.n}">${dot(t)}<span class="t trunc">${esc(t.title)}</span></button>${ui.sel === t.n ? `<div class="brief"><p class="body">${esc(t.body) || "No brief."}</p>${acts(t)}</div>` : ""}`).join("")}`;
    return win(900, `<div class="split" style="grid-template-columns:1fr 310px;height:600px"><div class="feed scroll" data-keep>${all.map(({ t, l, i }) => `<article class="entry${ui.sel === t.n ? " hit" : ""}"><time>${ago(l[0])}</time><div><button class="h" data-sel="${t.n}">${i === t.log.length - 1 && t.s === "done" ? dot(t) : ""}<b class="trunc">${esc(t.title)}</b><span class="num">#${t.n}</span></button><p>${esc(l[2])}</p><p class="mu">${esc(l[1])} · ${esc(t.p)}</p></div></article>`).join("")}</div><div class="queue scroll" data-keep><div style="padding:2px 14px 8px">${form()}</div>${q("Taken", is("taken"))}${q("Free", is("free"))}</div></div>`);
  },

  "05-menu-bar": () => {
    const t = get(ui.sel);
    const inner = t
      ? `<div class="top"><button class="back" data-sel="${t.n}">‹ All tasks</button></div><div class="sheet scroll" style="height:470px;padding:14px"><p class="mu">#${t.n} · ${esc(t.p)}${t.from ? ` · ${t.from}` : ""}</p><h3 style="font-size:15px;margin:2px 0 8px">${esc(t.title)}</h3>${detail(t)}</div>`
      : `<div class="top">${form()}</div><div class="sheet scroll" data-keep style="height:470px;padding-bottom:8px">${grouped(false)}</div>`;
    return `<div class="mb"><span class="me">${LISTI}${is("free").length}</span><span class="mu">Wed 23 Dec 14:32</span></div><div class="win pop">${inner}<div class="bottom"><span>${is("taken").length} taken, ${is("free").length} free</span><button data-ui="show:${ui.show === "done" ? "open" : "done"}">${ui.show === "done" ? "Back to open" : `Done today ${is("done").length}`}</button></div></div>`;
  },
};

// The agent's side: a fixed run of commands acting on the same tasks
const SCRIPT = [
  ["ai-board list -p orchard", () => tasks.filter((t) => t.p === "orchard" && t.s === "free").map((t) => `#${t.n}  ${t.title}${t.from ? `  ${t.from}` : ""}`).join("\n") || "Nothing free."],
  ["ai-board take 19", () => refuse(19) || take(19)],
  ["ai-board take 23", () => refuse(23) || take(23)],
  ['ai-board note 23 "Counter is in place. Checking that it hides at zero."', () => report(23, "taken", "Counter is in place. Checking that it hides at zero.", "Report added to #23.")],
  ['ai-board add "Counter overlaps the title on small phones" -p orchard --from ORC-41', () => `#${add("Counter overlaps the title on small phones", "orchard", "ORC-41", "Seen at 320 pt wide while working on #23.")} added.`],
  ['ai-board done 23 "Counts 3, 2, 1 and hides. Overlap on small phones is a separate task."', () => report(23, "done", "Counts 3, 2, 1 and hides. Overlap on small phones is a separate task.", "#23 done.")],
];
const refuse = (n) => { const t = get(n); return !t ? `!No task #${n}.` : t.s === "free" ? "" : `!#${n} is ${t.s === "done" ? "already done" : `taken by ${t.by}`}.`; };
const take = (n) => { change(n, "taken", "claude"); return `#${n} is yours.\n${get(n).title}\n${get(n).body}`; };
const report = (n, s, text, ok) => { if (get(n)?.s !== "taken") return `!#${n} is not taken.`; change(n, s, "claude", text); return ok; };
function run() {
  const [cmd, fn] = SCRIPT[step++], res = fn();
  out += `<b>$ ${esc(cmd)}</b>\n${res[0] === "!" ? `<i>${esc(res.slice(1))}</i>` : esc(res)}\n\n`;
}
function drawTerm() {
  const el = document.getElementById("term"), next = SCRIPT[step];
  el.innerHTML = `<pre tabindex="0" aria-label="Agent terminal">${out}</pre><div><span class="trunc">${next ? `$ ${esc(next[0])}` : "End of the example"}</span><button type="button">${next ? "Run" : "Start over"}</button></div>`;
  el.querySelector("pre").scrollTop = 1e6;
  el.querySelector("button").onclick = () => { if (next) run(); else reset(); draw(); el.querySelector("button").focus(); };
}

const app = document.getElementById("app");
function draw() {
  const keep = [...app.querySelectorAll("[data-keep]")].map((e) => e.scrollTop);
  app.innerHTML = VIEWS[page]();
  app.querySelectorAll("[data-keep]").forEach((e, i) => { e.scrollTop = keep[i] || 0; });
  drawTerm();
}
function reset() {
  tasks = seed(); step = 0; out = "";
  ui = { show: "open", project: "orchard", issue: "ORC-41", sel: page === "05-menu-bar" ? 0 : 15 };
  run(); run();
}
if (app) {
  app.onclick = (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    let back;
    if (b.dataset.sel) { const n = +b.dataset.sel; ui.sel = ui.sel === n ? 0 : n; back = `[data-sel="${n}"]`; }
    else if (b.dataset.ui) { const [k, v] = b.dataset.ui.split(":"); ui[k] = v; ui.sel = 0; back = `[data-ui="${b.dataset.ui}"]`; }
    else if (b.dataset.set === "delete") { tasks = tasks.filter((t) => t.n !== ui.sel); ui.sel = 0; }
    else if (b.dataset.set) { change(ui.sel, b.dataset.set, "you", { done: "Marked done.", free: get(ui.sel).s === "done" ? "Reopened." : "Put back." }[b.dataset.set]); back = `[data-sel="${ui.sel}"]`; }
    draw();
    if (back) app.querySelector(back)?.focus();
  };
  app.onsubmit = (e) => {
    e.preventDefault();
    const title = app.querySelector("#title").value.trim();
    if (!title) return;
    const from = page === "02-breakdown" ? ui.issue : "";
    ui.project = app.querySelector("#project")?.value || tasks.find((t) => from && t.from === from)?.p || ui.project;
    add(title, ui.project, from);
    draw();
    app.querySelector("#title")?.focus();
  };
  reset();
  draw();
}

// The list and the task beside it, five sketches. State changes go through the same functions for you and for agents.
const PAGES = [["index", "Overview"], ["01-three-tabs", "1 Three tabs"], ["02-postscript", "2 Postscript"], ["03-asked-and-done", "3 Asked and done"], ["04-tab-per-request", "4 Tab per request"], ["05-in-the-list", "5 In the list"]];
const root = document.documentElement, page = document.body.dataset.page;
root.dataset.theme = new URLSearchParams(location.search).get("theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
const bar = document.createElement("header");
bar.className = "bar";
document.body.prepend(bar);
function drawBar() {
  bar.innerHTML = `<b>AI Board, round 4</b><nav>${PAGES.map(([id, name]) => `<a href="${id}.html?theme=${root.dataset.theme}"${id === page ? ' aria-current="page"' : ""}>${name}</a>`).join("")}</nav><button type="button">Light / dark</button>`;
  bar.querySelector("button").onclick = () => { root.dataset.theme = root.dataset.theme === "dark" ? "light" : "dark"; drawBar(); };
  document.querySelectorAll(".five a").forEach((a) => { a.href = a.getAttribute("href").split("?")[0] + `?theme=${root.dataset.theme}`; });
}
drawBar();

const STATUS = ["draft", "to-do", "in-progress", "in-review", "done"], FLOW = ["in-review", "in-progress", "to-do", "draft", "done"];
const name = (s) => s.replace("in-", "in ");
const Cap = (s) => s[0].toUpperCase() + s.slice(1);
const esc = (v) => String(v).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const tasks = page === "index" ? [] : SEED;
const get = (k) => tasks.find((t) => t.key === k);
const PROJECTS = [...new Set(tasks.map((t) => t.p))];
const ui = { task: "", add: 0, tab: "", project: "", edit: "" };
const at = (m) => { const t = 900 - m; return m === 0 ? "now" : t >= 0 ? `${String(Math.floor(t / 60)).padStart(2, "0")}:${String(t % 60).padStart(2, "0")}` : `${23 - Math.ceil(-t / 1440)} Dec`; };
const agent = (w) => w === "you" ? "You" : w.split(" ")[0];
const last = (t) => t.log.at(-1);

// ---- Rules ----
const amendments = (t) => t.log.filter((e) => e.k === "amend").map((e) => ({ n: e.a, text: e.text, m: e.m, who: e.who,
  s: t.log.some((x) => x.k === "closed" && x.a === e.a) ? "done" : t.log.some((x) => x.k === "taken" && (x.a === e.a || x.also?.includes(e.a))) ? "taken" : "open" }));
const pending = (t) => amendments(t).filter((a) => a.s !== "done");
const waiting = (t) => amendments(t).filter((a) => a.s === "open");
const note = (t, who, k, text = "", more = {}) => t.log.push({ m: 0, who, k, text, ...more });
function setStatus(t, s, who) {
  if (t.s === s || (pending(t).length && (s === "in-review" || s === "done"))) return;
  t.s = s; note(t, who, "status", "", { to: s });
}
function amend(t, text, who = "you") {
  const more = { a: amendments(t).length + 1 };
  if (t.s === "in-review" || t.s === "done") more.to = t.s = "to-do";
  note(t, who, "amend", text, more);
}
function take(t, who, a) {
  const also = a ? [] : waiting(t).map((x) => x.n);
  t.s = "in-progress"; note(t, who, "taken", "", a ? { a } : also.length ? { also } : {});
}
function close(t, who, a, text) {
  const more = { a };
  if (pending(t).length === 1) more.to = t.s = "in-review";
  note(t, who, "closed", text, more);
}
function create(title) {
  const p = ui.project || PROJECTS[0], letter = tasks.find((t) => t.p === p).key[0];
  const n = Math.max(...tasks.filter((t) => t.p === p).map((t) => +t.key.slice(2))) + 1;
  const hex = [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, "0")).join("");
  tasks.push({ key: `${letter}-${n}`, id: `01a4b0ff-${hex.slice(0, 4)}-7${hex.slice(4, 7)}-8${hex.slice(7, 10)}-${hex.slice(10, 22)}`, p, s: "draft", title, desc: "", log: [{ m: 0, who: "you", k: "created", text: "" }] });
  return tasks.at(-1).key;
}

// ---- What came of a request: n is 0 for the task itself ----
const own = (t, n) => { let latest = 0; return t.log.filter((e) => { if (e.k === "amend") latest = e.a; return (e.a ?? (e.k === "report" ? 0 : latest)) === n || e.also?.includes(n); }); };
function outcome(t, n) {
  const log = own(t, n), took = log.findLast((e) => e.k === "taken"), who = took && agent(took.who);
  const end = took && log.findLast((e) => e.text && e.k !== "amend" && e.who === took.who);
  const s = n ? amendments(t).find((a) => a.n === n).s : !took ? "open" : log.some((e) => e.to === "in-review") || t.s === "done" ? "done" : "taken";
  const closed = log.findLast((e) => e.k === "closed" || e.to === "in-review");
  return { s, who, text: end?.text || "", when: closed ? at(closed.m) : "" };
}
const state = (t, n) => { const o = outcome(t, n); return o.s === "done" ? `done by ${o.who}, ${o.when}` : o.s === "taken" ? `${o.who} is on it` : "nobody has taken it yet"; };

// ---- Shared pieces ----
const open1 = (t) => waiting(t).length;
const addDrag = (t, n) => `draggable="true" data-drag="${t.key}.${n}"`;
const editor = (kind, label) => `<form class="ed" data-kind="${kind}"><textarea id="field" aria-label="${label}"></textarea><p class="sub">Enter saves, Esc cancels.</p></form>`;
const adding = (label = "Add to this task") => ui.edit === "add" ? editor("add", "Addition") : `<button type="button" class="q act" data-edit="add">${label}</button>`;
const describe = (t) => t.desc ? `<p class="txt">${esc(t.desc)}</p>` : ui.edit === "desc" ? editor("desc", "Description") : `<button type="button" class="q" data-edit="desc">Write a description</button>`;
function said(e) {
  if (e.k === "created") return "Created the task";
  if (e.k === "taken") return e.a ? `Took addition ${e.a}` : e.also ? `Took the task and addition ${e.also.join(", ")}` : "Took the task";
  if (e.k === "status") return `Moved it to ${name(e.to)}`;
  if (e.k === "closed") return `Finished addition ${e.a}.`;
  return `Addition ${e.a}:`;
}
function activity(log, newest = true) {
  const groups = [];
  for (const e of newest ? [...log].reverse() : log) groups.at(-1)?.who === e.who ? groups.at(-1).items.push(e) : groups.push({ who: e.who, items: [e] });
  return groups.map((g) => `<section class="g1"><div><b>${agent(g.who)}</b>${g.who === "you" ? "" : `<span>${esc(g.who.split(" ")[1])}</span>`}</div><ol>${g.items.map((e) => `<li><p>${e.k === "report" ? esc(e.text) : `<span class="ev">${said(e)}</span> ${esc(e.text)}`}</p><time>${at(e.m)}</time></li>`).join("")}</ol></section>`).join("");
}
const tabs = (list) => `<div class="tabs" role="tablist">${list.map(([id, label, hot]) => `<button type="button" role="tab" id="tab-${id}" data-tab="${id}" aria-selected="${ui.tab === id}"${hot ? ' class="new"' : ""}>${label}</button>`).join("")}</div>`;
const statusOf = (t) => { const held = pending(t).length > 0; return `<select id="status" aria-label="Status">${STATUS.map((s) => `<option value="${s}"${s === t.s ? " selected" : ""}${held && (s === "in-review" || s === "done") ? " disabled" : ""}>${Cap(name(s))}</option>`).join("")}</select>`; };
const keyOf = (t, n) => `<button type="button" class="q key" data-copy draggable="true" data-drag="${t.key}${n ? `.${n}` : ""}" title="Click to copy the UUID. Drag into a terminal or chat.">${t.key}${n ? `.${n}` : ""}</button>`;
const header = (t) => `<h2>${esc(t.title)}</h2><div class="meta">${statusOf(t)}<span>${t.p}</span>${keyOf(t)}<span class="sp"></span><button type="button" class="q" data-close>Close</button></div>`;

// ---- Five ways to keep the three apart ----
const VIEWS = {
  "01-three-tabs": {
    first: () => "task",
    body: (t) => {
      const n = open1(t), all = [...amendments(t)].reverse();
      return tabs([["task", "Task"], ["additions", n ? `Additions, ${n} open` : "Additions", n], ["activity", "Activity"]])
        + (ui.tab === "task" ? describe(t) : ui.tab === "activity" ? activity(t.log)
        : adding().replace(" act", "") + all.map((a) => `<div class="ask" ${addDrag(t, a.n)} style="margin-top:20px"><p class="txt">${esc(a.text)}</p><p class="sub${a.s === "open" ? " new" : ""}">${Cap(state(t, a.n))}</p></div>`).join(""));
    },
  },
  "02-postscript": {
    first: () => "task",
    body: (t) => tabs([["task", "Task", ui.tab !== "task" && open1(t)], ["activity", "Activity"]]) + (ui.tab === "activity" ? activity(t.log)
      : describe(t) + amendments(t).map((a) => `<div class="ps" ${addDrag(t, a.n)}><p class="sub${a.s === "open" ? " new" : ""}">Added ${at(a.m)}, ${state(t, a.n)}</p><p class="txt">${esc(a.text)}</p></div>`).join("") + (t.desc || amendments(t).length ? adding() : "")),
  },
  "03-asked-and-done": {
    first: () => "task",
    body: (t) => {
      const cell = (n) => { const o = outcome(t, n); return o.s === "open" ? `<p class="${n ? "new" : "mu"}">${n ? "Nobody has taken it yet" : "Not started"}</p>` : `<p>${esc(o.text) || "Taken, no report yet."}</p><p class="sub">${o.s === "done" ? `${o.who}, ${o.when}` : `${o.who} is on it`}</p>`; };
      return tabs([["task", "Task", ui.tab !== "task" && open1(t)], ["activity", "Activity"]]) + (ui.tab === "activity" ? activity(t.log)
        : `<div class="pair h"><span>Asked</span><span>Done</span></div><div class="pair"><div>${describe(t)}</div><div>${cell(0)}</div></div>${amendments(t).map((a) => `<div class="pair" ${addDrag(t, a.n)}><p class="txt">${esc(a.text)}</p><div>${cell(a.n)}</div></div>`).join("")}${t.desc || amendments(t).length ? adding() : ""}`);
    },
  },
  "04-tab-per-request": {
    first: () => "0",
    body: (t) => {
      const all = amendments(t), n = +ui.tab, a = all.find((x) => x.n === n);
      const head = tabs([["0", "Task"], ...all.map((x) => [String(x.n), `Addition ${x.n}`, x.s === "open"]), ["add", "Add"], ["activity", "All activity"]]);
      if (ui.tab === "activity") return head + activity(t.log);
      if (ui.tab === "add") return head + editor("add", "Addition");
      const log = own(t, n).filter((e) => e.k !== "amend" && e.k !== "created");
      return `${head}${a ? `<p class="txt" ${addDrag(t, n)}>${esc(a.text)}</p>` : describe(t)}<div class="work">${log.length ? `<h4>Work on this</h4>${activity(log)}` : `<p class="${a ? "new" : "mu"}">${a ? "Nobody has taken it yet" : "Not started"}</p>`}</div>`;
    },
  },
  "05-in-the-list": {
    first: () => "description",
    kids: true,
    body: (t) => {
      const a = amendments(t).find((x) => x.n === ui.add), row = tabs([["description", "Description"], ["activity", "Activity"]]);
      if (a) return row + (ui.tab === "activity" ? activity(own(t, a.n)) : `<p class="txt">${esc(a.text)}</p><p class="sub${a.s === "open" ? " new" : ""}" style="margin-top:10px">${Cap(state(t, a.n))}</p>`);
      return row + (ui.tab === "activity" ? activity(t.log) : describe(t) + (t.desc ? `<div>${adding()}</div>` : ""));
    },
    header: (t) => { const a = amendments(t).find((x) => x.n === ui.add); return a ? `<h2>Addition ${a.n}</h2><div class="meta"><button type="button" class="q" data-open="${t.key}">to ${esc(t.title)}</button><span class="sp"></span>${keyOf(t, a.n)}<button type="button" class="q" data-close>Close</button></div>` : header(t); },
  },
};
const view = VIEWS[page];

function list() {
  const on = !!ui.task, mine = tasks.filter((t) => !ui.project || t.p === ui.project);
  const row = (t) => {
    const n = open1(t), kids = view.kids ? amendments(t).filter((a) => a.s !== "done" || t.key === ui.task) : [];
    const mark = !n || view.kids ? "" : on ? `<span class="dot1" role="img" aria-label="Open addition"></span>` : `<span class="new">${n > 1 ? `${n} additions` : "1 addition"}</span>`;
    return `<button type="button" class="r${t.s === "draft" || t.s === "done" ? " quiet" : ""}${t.key === ui.task && !ui.add ? " at" : ""}" data-open="${t.key}" draggable="true" data-drag="${t.key}"${on ? ` title="${esc(t.title)}"` : ""}><span class="t">${esc(t.title)}</span>${mark}${ui.project ? "" : `<span class="pj">${t.p}</span>`}<span class="tm">${at(last(t).m)}</span></button>`
      + kids.map((a) => `<button type="button" class="r kid${a.s === "open" ? " live" : ""}${t.key === ui.task && ui.add === a.n ? " at" : ""}" data-open="${t.key}" data-add="${a.n}" ${addDrag(t, a.n)}><span class="t">${esc(a.text)}</span><span class="tm">${at(a.m)}</span></button>`).join("");
  };
  return `${ui.edit === "new" ? `<input class="newt" id="field" aria-label="New task" placeholder="New draft in ${ui.project || PROJECTS[0]}">` : ""}${FLOW.map((s) => [s, mine.filter((t) => t.s === s)]).filter(([, l]) => l.length).map(([s, l]) => `<h3>${Cap(name(s))}</h3>${l.map(row).join("")}`).join("")}`;
}

const app = document.getElementById("app");
function draw(move = "", focus = "") {
  const t = get(ui.task), keep = app.querySelector(".list")?.scrollTop || 0;
  app.innerHTML = `<div class="win app ${t ? "on" : ""} ${move}"><div class="head"><select id="project" aria-label="Project"><option value="">All projects</option>${PROJECTS.map((p) => `<option${p === ui.project ? " selected" : ""}>${p}</option>`).join("")}</select><button type="button" class="q" data-edit="new">New task</button></div><div class="cols"><nav class="list" aria-label="Tasks">${list()}</nav>${t ? `<article class="task">${(view.header || header)(t)}<div id="body">${view.body(t)}</div></article>` : ""}</div></div>`;
  app.querySelector(".list").scrollTop = keep;
  if (t && move) app.querySelector(".r.at")?.scrollIntoView({ block: "nearest" });
  app.querySelector(focus || (ui.edit ? "#field" : "none"))?.focus({ preventScroll: true });
  drawAgent();
}
function open(k, n = 0) {
  const move = ui.task ? "" : "opening";
  Object.assign(ui, { task: k, add: n, edit: "", tab: view.first() });
  draw(move, n ? `[data-open="${k}"][data-add="${n}"]` : `.r[data-open="${k}"]`);
}
function shut() { const k = ui.task; Object.assign(ui, { task: "", add: 0, edit: "" }); draw("closing", `[data-open="${k}"]`); }
function save(text) {
  const t = get(ui.task), kind = ui.edit || (ui.tab === "add" ? "add" : "");
  if (!text) return;
  ui.edit = "";
  if (kind === "new") { open(create(text)); return; }
  if (kind === "desc") t.desc = text;
  else { amend(t, text); if (page === "04-tab-per-request") ui.tab = String(amendments(t).length); }
  draw("", '[aria-selected="true"]');
}

// ---- The agent's next command for the open task ----
function next(t) {
  if (!t) return null;
  const w = waiting(t)[0], p = pending(t).find((a) => a.s === "taken"), done = t.log.some((e) => e.to === "in-review");
  if (t.s === "to-do" && w && done) return [`ai-board take ${t.key}.${w.n}`, () => take(t, "claude 41be", w.n)];
  if (t.s === "to-do") return [`ai-board take ${t.key}`, () => take(t, "claude 41be")];
  if (t.s !== "in-progress") return null;
  const who = t.log.findLast((e) => e.k === "taken")?.who || "claude 41be";
  if (p) return [`ai-board report ${t.key}.${p.n} "Done and checked." --done`, () => close(t, who, p.n, "Done and checked.")];
  if (w) return [`ai-board take ${t.key}.${w.n}`, () => take(t, who, w.n)];
  return [`ai-board status ${t.key} in-review`, () => setStatus(t, "in-review", who)];
}
function drawAgent() {
  const t = get(ui.task), step = next(t), el = document.getElementById("agent");
  el.innerHTML = step ? `<button type="button" class="cmd">${esc(step[0])}</button><p style="margin-top:8px">Click to run it and watch the window.</p>`
    : `<p>${!t ? "Open a task to see its next command." : t.s === "draft" ? "Nothing. A draft waits until you move it to to-do." : t.s === "in-review" ? "Nothing. The task waits for you." : "Nothing. The task is done. An addition would bring it back."}</p>`;
  if (step) el.querySelector("button").onclick = () => { step[1](); draw(); el.querySelector("button")?.focus(); };
}

async function copyText(text) {
  try { await navigator.clipboard.writeText(text); return true; } catch {
    const el = document.createElement("textarea");
    el.value = text; document.body.append(el); el.select();
    const ok = document.execCommand("copy"); el.remove(); return ok;
  }
}

if (app) {
  app.addEventListener("click", async (e) => {
    const el = e.target.closest("[data-open],[data-close],[data-tab],[data-edit],[data-copy]");
    if (!el) return;
    const d = el.dataset;
    if (d.open) { const n = +(d.add || 0); if (d.open === ui.task && n === ui.add) shut(); else open(d.open, n); }
    else if ("close" in d) shut();
    else if (d.tab) { ui.tab = d.tab; ui.edit = ""; draw("", d.tab === "add" ? "#field" : `#tab-${d.tab}`); }
    else if (d.edit) { ui.edit = d.edit; if (d.edit === "new") app.querySelector(".list").scrollTop = 0; draw(); }
    else {
      const was = el.textContent;
      el.style.minWidth = `${el.offsetWidth}px`; el.textContent = await copyText(get(ui.task).id + (ui.add ? `.${ui.add}` : "")) ? "Copied" : "Failed";
      setTimeout(() => { el.textContent = was; }, 1100);
    }
  });
  app.addEventListener("change", (e) => {
    if (e.target.id === "project") { ui.project = e.target.value; app.querySelector(".list").scrollTop = 0; draw("", "#project"); }
    if (e.target.id === "status") { setStatus(get(ui.task), e.target.value, "you"); draw("", "#status"); }
  });
  document.addEventListener("keydown", (e) => {
    if (e.target.id === "field" && e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); save(e.target.value.trim()); }
    else if (e.key === "Escape" && (ui.edit || ui.tab === "add")) { ui.edit = ""; if (ui.tab === "add") ui.tab = "0"; draw("", '[aria-selected="true"]'); }
    else if (e.key === "Escape" && ui.task) shut();
  });
  document.addEventListener("dragstart", (e) => {
    const el = e.target.closest?.("[data-drag]");
    if (!el) return;
    const [k, n] = el.dataset.drag.split(".");
    e.dataTransfer.setData("text/plain", `ai-board show ${get(k).id}${n ? `.${n}` : ""}`);
    e.dataTransfer.effectAllowed = "copy";
  });
  draw();
}

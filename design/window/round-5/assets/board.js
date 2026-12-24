// Five compact windows over one set of tasks. State changes go through the same functions for you and for agents.
const PAGES = [["index", "Overview"], ["01-drawer", "1 Drawer"], ["02-rail", "2 Rail"], ["03-timetable", "3 Timetable"], ["04-notebook", "4 Notebook"], ["05-folders", "5 Folders"]];
const root = document.documentElement, page = document.body.dataset.page;
root.dataset.theme = new URLSearchParams(location.search).get("theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
const bar = document.createElement("header");
bar.className = "bar";
document.body.prepend(bar);
function drawBar() {
  bar.innerHTML = `<b>AI Board, round 5</b><nav>${PAGES.map(([id, name]) => `<a href="${id}.html?theme=${root.dataset.theme}"${id === page ? ' aria-current="page"' : ""}>${name}</a>`).join("")}</nav><button type="button">Light / dark</button>`;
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
const projects = [["orchard", "#2b7a4b"], ["lantern", "#a8560f"], ["atlas-web", "#2a5fc4"], ["ferry", "#a13468"]].map(([id, color]) => ({ id, color, letter: id[0].toUpperCase() }));
const SPARE = ["#5a4bb0", "#0f7480", "#8a3b2c", "#4d6b1f"], INK = "#343a42";
const color = (p) => projects.find((x) => x.id === p)?.color || INK;
const ui = { task: "", tab: "task", project: "", edit: "", menu: "", done: false, notes: new Set(), sort: "time" };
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
function create(title, p) {
  const { letter } = projects.find((x) => x.id === p), n = Math.max(0, ...tasks.filter((t) => t.p === p).map((t) => +t.key.split("-")[1])) + 1;
  const hex = [...crypto.getRandomValues(new Uint8Array(16))].map((b) => b.toString(16).padStart(2, "0")).join("");
  tasks.push({ key: `${letter}-${n}`, id: `01a4b0ff-${hex.slice(0, 4)}-7${hex.slice(4, 7)}-8${hex.slice(7, 10)}-${hex.slice(10, 22)}`, p, s: "draft", title, desc: "", log: [{ m: 0, who: "you", k: "created", text: "" }] });
  return tasks.at(-1).key;
}
function createProject(text) {
  const id = text.trim();
  if (!projects.some((p) => p.id === id)) {
    let letter = id[0].toUpperCase();
    for (let i = 2; projects.some((p) => p.letter === letter); i++) letter = id.slice(0, i).toUpperCase() + (i > id.length ? i : "");
    projects.push({ id, letter, color: SPARE[(projects.length - 4) % SPARE.length] });
  }
  return id;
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

// ---- Activity: turning points stand out, notes between them fold ----
function events(t) {
  const list = [];
  for (const e of t.log) {
    const base = { m: e.m, who: e.who, text: e.text, k: e.k };
    if (e.k === "report") list.push(base);
    else if (e.k === "created") list.push({ ...base, text: "Created the task" });
    else if (e.k === "taken") list.push({ ...base, big: e.a ? `took addition ${e.a}` : e.also ? `took the task and addition ${e.also.join(", ")}` : "took the task" });
    else if (e.k === "closed") list.push({ ...base, big: `finished addition ${e.a}` });
    else if (e.k === "amend") list.push({ ...base, big: `added to the task` });
    else if (e.to === "done") list.push({ ...base, k: "done", big: "marked it done" });
    else if (e.to === "in-review") { const p = list.at(-1), own = p?.k === "report" && p.who === e.who ? list.pop() : null; list.push({ ...base, k: "review", big: "finished the task", text: own?.text || "" }); }
    else list.push({ ...base, text: `Moved it to ${name(e.to)}` });
  }
  const rows = [];
  for (const e of list.reverse()) { if (e.big) rows.push(e); else if (rows.at(-1)?.notes) rows.at(-1).notes.push(e); else rows.push({ notes: [e] }); }
  return rows;
}
const who1 = (w) => w === "you" ? "y" : w[0] === "k" ? "k" : w.startsWith("codex") ? "x" : "c";
const minor = (e) => `<li class="min"><time>${at(e.m)}</time><span class="sym"></span><div>${esc(e.text)}</div></li>`;
const activity = (t) => `<ol class="act">${events(t).map((e, i) => e.notes
  ? e.notes.length < 3 || ui.notes.has(i) ? e.notes.map(minor).join("") : `<li class="min"><time></time><span class="sym"></span><div><button type="button" data-notes="${i}">${e.notes.length} notes by ${[...new Set(e.notes.map((n) => agent(n.who).replace("You", "you")))].join(", ")}</button></div></li>`
  : `<li class="maj k-${e.k} a-${who1(e.who)}"><time>${at(e.m)}</time><span class="sym" data-i="${agent(e.who)[0].toUpperCase()}"></span><div><p class="hd" data-at="${at(e.m)}"><b>${agent(e.who)}</b> ${e.big}${e.k === "taken" ? ` <span class="ses">session ${esc(e.who.split(" ")[1] || "")}</span>` : ""}</p>${e.text ? `<p>${esc(e.text)}</p>` : ""}</div></li>`).join("")}</ol>`;

// ---- Shared pieces ----
const SHAPE = {
  "draft": '<circle cx="8" cy="8" r="6" stroke-dasharray="2.4 2.31"/>', "to-do": '<circle cx="8" cy="8" r="6"/>',
  "in-progress": '<circle cx="8" cy="8" r="6"/><path class="on" d="M8 4.2a3.8 3.8 0 0 1 0 7.6z"/>',
  "in-review": '<path d="M1.3 8C3 5.1 5.3 3.7 8 3.7S13 5.1 14.7 8C13 10.9 10.7 12.3 8 12.3S3 10.9 1.3 8Z"/><circle class="on" cx="8" cy="8" r="2.3"/>',
  "done": '<circle class="on" cx="8" cy="8" r="6.8"/><path class="ck" d="m5 8.2 2.1 2.1L11.1 6"/>',
};
const glyph = (s) => `<svg class="gl ${s}" viewBox="0 0 16 16" role="img" aria-label="${Cap(name(s))}"><title>${Cap(name(s))}</title>${SHAPE[s]}</svg>`;
const CHEV = '<svg class="chev" viewBox="0 0 10 10" aria-hidden="true"><path d="m1.5 3.3 3.5 3.5 3.5-3.5"/></svg>';
const COPY = '<svg viewBox="0 0 16 16" aria-hidden="true"><rect x="5.5" y="5.5" width="8.5" height="8.5" rx="1.8"/><path d="M10.5 2.5H4A1.5 1.5 0 0 0 2.5 4v6.5"/></svg>';
const plus = (t) => { const n = waiting(t).length; return n ? `<span class="plus" title="${n > 1 ? `${n} additions` : "1 addition"} waiting for an agent">+${n}</span>` : ""; };
const keyOf = (t) => `<button type="button" class="key" data-copy draggable="true" data-drag="${t.key}" title="Click to copy the UUID. Drag into a terminal or chat.">${t.key}${COPY}</button>`;
const statusOf = (t) => `<button type="button" class="stb" data-menu="status" aria-haspopup="menu">${glyph(t.s)}${Cap(name(t.s))}${CHEV}</button>`;
const where = (t) => `<span class="trunc" title="Repository">~/code/${esc(t.p)}</span>`;
const switcher = () => `<button type="button" class="sw" data-menu="project" aria-haspopup="menu"><span class="trunc">${esc(ui.project || "All projects")}</span>${CHEV}</button>`;
const newButton = (label = "New task") => `<button type="button" class="b1 nb" data-edit="new">${label}</button>`;
const X = '<button type="button" class="x" data-close aria-label="Close the task"><svg viewBox="0 0 10 10" aria-hidden="true"><path d="m1.5 1.5 7 7M8.5 1.5l-7 7"/></svg></button>';
const tabs = () => `<div class="tabs" role="tablist">${[["task", "Task"], ["activity", "Activity"]].map(([id, label]) => `<button type="button" role="tab" id="tab-${id}" data-tab="${id}" aria-selected="${ui.tab === id}">${label}${id === "task" && ["02-rail", "04-notebook", "05-folders"].includes(page) ? ` ${plus(get(ui.task))}` : ""}</button>`).join("")}</div>`;
const meta = (t) => `<div class="mt">${statusOf(t)}${where(t)}${keyOf(t)}</div>`;
const form = (kind, label) => `<form class="addf" data-form="${kind}"><textarea id="field" aria-label="${label}" placeholder="${label}"></textarea><div><button class="b1">Save</button><button type="button" class="b2" data-cancel>Cancel</button></div></form>`;
function asks(t) {
  const line = (n, text) => {
    const o = outcome(t, n), s = o.s === "open" ? (n ? "to-do" : t.s === "draft" ? "draft" : "to-do") : o.s === "taken" ? "in-progress" : "done";
    const tail = o.s === "done" ? `<p class="res"><b>${esc(o.text || "Finished.")}</b> <span>${o.who}, ${o.when}</span></p>` : o.s === "taken" ? `<p class="busy">${Cap(o.who)} is working on it</p>` : n ? '<p class="wait">Waiting for an agent</p>' : "";
    return `<li class="${n ? "more1" : "first"}"${n ? ` draggable="true" data-drag="${t.key}.${n}"` : ""}>${glyph(s)}<div>${text}${tail}</div></li>`;
  };
  const desc = t.desc ? `<p class="tx">${esc(t.desc)}</p>` : ui.edit === "desc" ? form("desc", "What should be done?") : '<button type="button" class="addb" style="margin:0" data-edit="desc">Write a description</button>';
  return `<ol class="asks">${line(0, desc)}${amendments(t).map((a) => line(a.n, `<p class="tx">${esc(a.text)}</p>`)).join("")}</ol>${ui.edit === "add" ? form("add", "What should be added?") : t.desc ? '<button type="button" class="addb" data-edit="add">Add to this task</button>' : ""}`;
}
const body = (t) => `<div class="in" id="body">${ui.tab === "task" ? asks(t) : activity(t)}</div>`;

const visible = () => tasks.filter((t) => !ui.project || t.p === ui.project);
const flow = (list) => FLOW.flatMap((s) => list.filter((t) => t.s === s).sort((a, b) => last(a).m - last(b).m));
const recent = (list) => [...list].sort((a, b) => last(a).m - last(b).m);
const shown = (list) => list.filter((t) => ui.done || t.s !== "done" || t.key === ui.task);
function more() { const n = visible().filter((t) => t.s === "done").length; return n ? `<button type="button" class="more" data-done>${ui.done ? "Hide" : "Show"} ${n} done</button>` : ""; }
const rowAttr = (t) => `type="button" data-open="${t.key}" draggable="true" data-drag="${t.key}" title="${esc(t.title)}" class="r${t.key === ui.task ? " at" : ""}" style="--p:${color(t.p)};--q:${color(t.p)}"`;
const newForm = () => ui.edit === "new" ? `<form class="new1" data-form="new"><input id="field" aria-label="New task" placeholder="What needs doing?" autocomplete="off">${ui.project ? "" : `<select id="in" aria-label="Project">${projects.map((p) => `<option>${esc(p.id)}</option>`).join("")}</select>`}</form>` : "";
const empty = () => visible().length ? "" : '<p class="nil">No tasks here yet.</p>';
const groups = (row, head) => projects.map((p) => [p, shown(flow(visible().filter((t) => t.p === p.id)))]).filter(([, l]) => l.length).map(([p, l]) => (ui.project ? "" : head(p)) + l.map(row).join("")).join("");
const list1 = (html) => `<div class="sc" data-list>${newForm()}${html}${empty()}${more()}</div>`;
const newProject = (cls = "") => ui.edit === "project" ? '<input id="field" data-project-name aria-label="Name of the new project" placeholder="Name" autocomplete="off">' : `<button type="button" class="np${cls}" data-edit="project">New project</button>`;

const VIEWS = {
  "01-drawer": { cls: "s1", size: (t) => [t ? 740 : 320, 500], draw: (t) => `<div class="lst"><div class="hd1">${switcher()}${newButton("New")}</div>${list1(groups((x) => `<button ${rowAttr(x)}>${glyph(x.s)}<span class="t trunc">${esc(x.title)}</span>${plus(x)}<span class="tm">${at(last(x).m)}</span></button>`, (p) => `<h3 class="grp" style="--p:${p.color}"><span class="mono">${esc(p.id[0].toUpperCase())}</span>${esc(p.id)}</h3>`))}</div>${t ? `<article class="tsk" style="--p:${color(t.p)};position:relative"><div class="band">${X}<h2>${esc(t.title)}</h2>${meta(t)}${tabs()}</div><div class="sc" data-body>${body(t)}</div></article>` : ""}` },
  "02-rail": { cls: "s2", size: () => [440, 500], draw: (t) => t
    ? `<div class="lst"><div class="top2"><button type="button" class="bk" data-close aria-label="Back to the list" title="Back to the list"><svg class="chev" viewBox="0 0 10 10" aria-hidden="true"><path d="M3.3 1.5 6.8 5 3.3 8.5"/></svg></button></div><div class="sc" data-list>${projects.map((p) => shown(flow(visible().filter((x) => x.p === p.id)))).filter((l) => l.length).map((l) => l.map((x) => `<button ${rowAttr(x)} aria-label="${esc(x.title)}"><span title="${esc(x.title)}, ${esc(x.p)}">${glyph(x.s).replace(/<title>.*?<\/title>/, "")}</span>${waiting(x).length ? '<span class="dt"></span>' : ""}</button>`).join("")).join('<div class="rl"></div>')}</div></div><article class="tsk"><div class="hd2"><h2>${esc(t.title)}</h2>${meta(t)}${tabs()}</div><div class="sc" data-body>${body(t)}</div></article>`
    : `<div class="lst"><div class="top2">${switcher()}${newButton()}</div>${list1(groups((x) => `<button ${rowAttr(x)}>${glyph(x.s)}<span class="t trunc">${esc(x.title)}</span>${plus(x) || "<span></span>"}<span class="tm">${at(last(x).m)}</span></button>`, (p) => `<h3 class="grp">${esc(p.id)}</h3>`))}</div>` },
  "03-timetable": { cls: "s3", size: () => [460, 560], draw: () => {
    const sorted = ui.sort === "time" ? recent(visible()) : projects.flatMap((p) => recent(visible().filter((x) => x.p === p.id)));
    const head = (id, label) => `<button type="button" data-sort="${id}" aria-pressed="${ui.sort === id}">${label}</button>`;
    return `<div class="lst"><div class="top3"><div class="ln1">${switcher()}${newButton()}</div><div class="ch">${head("time", "Time")}<span>Task</span>${head("place", "Repository")}<span></span></div></div>${list1(shown(sorted).map((x) => `<button ${rowAttr(x)} aria-expanded="${x.key === ui.task}"><span class="tm">${at(last(x).m)}</span><span class="tt"><span class="t trunc">${esc(x.title)}</span>${plus(x)}</span><span class="rp trunc">${esc(x.p)}</span>${glyph(x.s)}</button>${x.key === ui.task ? `<article class="fold"><div class="mt">${statusOf(x)}${keyOf(x)}${tabs()}</div>${body(x)}</article>` : ""}`).join(""))}</div>`; } },
  "04-notebook": { cls: "s4", size: (t) => [t ? 620 : 420, 440], draw: (t) => {
    const pick = (id, label) => `<button type="button" data-project="${esc(id)}" aria-pressed="${ui.project === id}"><span class="trunc">${esc(label)}</span><span class="n">${tasks.filter((x) => (!id || x.p === id) && x.s !== "done").length}</span></button>`;
    return `${t ? "" : `<nav class="idx" aria-label="Projects">${pick("", "All")}${projects.map((p) => pick(p.id, p.id)).join("")}${newProject()}</nav>`}<div class="lst"><div class="top4">${t ? switcher() : `<h2 class="trunc">${esc(ui.project || "All tasks")}</h2>${newButton("New task")}`}</div>${list1(groups((x) => `<button ${rowAttr(x)}>${glyph(x.s)}<span class="t">${esc(x.title)}</span>${plus(x)}<span class="sb">${esc(x.p)}, ${at(last(x).m)}</span></button>`, () => ""))}</div>${t ? `<article class="tsk" style="position:relative">${X}<div class="sc sc4" data-body><h2>${esc(t.title)}</h2>${meta(t)}${tabs()}${body(t)}</div></article>` : ""}`; } },
  "05-folders": { cls: "s5", size: () => [560, 440], draw: (t) => {
    const tab = (id, label) => `<button type="button" data-project="${esc(id)}" aria-pressed="${ui.project === id}" style="--q:${color(id)}">${esc(label)}</button>`;
    return `<nav class="strip" aria-label="Projects">${tab("", "All")}${projects.map((p) => tab(p.id, p.id)).join("")}${ui.edit === "project" ? newProject() : '<button type="button" class="np" data-edit="project" title="New project" aria-label="New project">+</button>'}</nav><div class="hd5"><h2 class="trunc">${esc(ui.project || "All projects")}</h2>${newButton()}</div><div class="bd"><div class="lst">${list1(shown(ui.project ? flow(visible()) : recent(visible())).map((x) => `<button ${rowAttr(x)}>${glyph(x.s)}<span class="t trunc">${esc(x.title)}</span>${plus(x)}${t ? "" : `${ui.project ? "" : `<span class="rp trunc">${esc(x.p)}</span>`}<span class="tm">${at(last(x).m)}</span>`}</button>`).join(""))}</div>${t ? `<article class="tsk" style="--q:${color(t.p)}">${X}<div class="tk"><h2>${esc(t.title)}</h2>${meta(t)}${tabs()}</div><div class="sc" data-body>${body(t)}</div></article>` : ""}</div>`; } },
};
const view = VIEWS[page];

function menu(t) {
  if (ui.menu === "status") { const held = pending(t).length > 0; return STATUS.map((s) => `<button type="button" role="menuitem" data-status="${s}" class="${s === t.s ? "cur" : ""}"${held && (s === "in-review" || s === "done") ? ' disabled title="An addition is not finished"' : ""}>${glyph(s)}${Cap(name(s))}</button>`).join(""); }
  const item = (id, label) => `<button type="button" role="menuitem" data-project="${esc(id)}" class="${ui.project === id ? "cur" : ""}"><span class="sq" style="--p:${color(id)}"></span><span class="trunc">${esc(label)}</span><span class="n">${tasks.filter((x) => (!id || x.p === id) && x.s !== "done").length}</span></button>`;
  return `${item("", "All projects")}${projects.map((p) => item(p.id, p.id)).join("")}<hr>${newProject()}`;
}

const app = document.getElementById("app");
let win;
function draw(focus = "", fresh = false) {
  const t = get(ui.task), keep = win.querySelector("[data-list]")?.scrollTop || 0, bodyAt = win.querySelector("[data-body]")?.scrollTop || 0;
  const [w, h] = view.size(t);
  win.style.width = `${w}px`; win.style.height = `${h}px`;
  win.className = `w ${view.cls}${t ? " on" : ""}${fresh ? " go" : ""}`;
  win.style.setProperty("--p", color(ui.project));
  win.innerHTML = `<span class="lights"></span>${view.draw(t)}`;
  const list = win.querySelector("[data-list]");
  list.scrollTop = keep;
  if (!fresh && win.querySelector("[data-body]")) win.querySelector("[data-body]").scrollTop = bodyAt;
  if (fresh && t) { const row = win.querySelector(".r.at"); if (page === "03-timetable") list.scrollTop = row.offsetTop - list.offsetTop; else row.scrollIntoView({ block: "nearest" }); }
  if (ui.menu) {
    const from = win.querySelector(`[data-menu="${ui.menu}"]`).getBoundingClientRect(), box = win.getBoundingClientRect(), el = document.createElement("div");
    el.className = "mn"; el.setAttribute("role", "menu"); el.innerHTML = menu(t); win.append(el);
    el.style.left = `${Math.max(8, Math.min(from.left - box.left - 8, w - el.offsetWidth - 8))}px`;
    el.style.top = `${Math.min(from.bottom - box.top + 5, h - el.offsetHeight - 8)}px`;
  }
  const target = ui.edit ? "#field" : focus;
  if (target) win.querySelector(target)?.focus({ preventScroll: true });
  if (ui.edit === "add" || ui.edit === "desc") win.querySelector(".addf").scrollIntoView({ block: "nearest" });
  drawAgent();
}
function open(k) { Object.assign(ui, { task: k, tab: "task", edit: "", menu: "", notes: new Set() }); draw(`.r[data-open="${k}"]`, true); }
function shut() { const k = ui.task; Object.assign(ui, { task: "", edit: "", menu: "" }); draw(`[data-open="${k}"]`); }
function choose(p) { Object.assign(ui, { project: p, menu: "", edit: "" }); if (ui.task && p && get(ui.task).p !== p) ui.task = ""; win.querySelector("[data-list]").scrollTop = 0; draw(page === "04-notebook" && !ui.task || page === "05-folders" ? `[data-project="${CSS.escape(p)}"]` : '[data-menu="project"]'); }
function save(kind, text) {
  if (!text) return;
  const t = get(ui.task), p = ui.project || win.querySelector("#in")?.value;
  ui.edit = "";
  if (kind === "project") return choose(createProject(text));
  if (kind === "new") return open(create(text, p));
  if (kind === "desc") t.desc = text; else amend(t, text);
  draw('[data-edit="add"]');
  win.querySelector('[data-edit="add"]')?.scrollIntoView({ block: "nearest" });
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
let said1 = `<b>~/code/orchard $</b> claude\nReady. Tasks come from AI Board.\n\n`;
function drawAgent() {
  const t = get(ui.task), step = next(t), el = document.getElementById("agent");
  el.innerHTML = `<pre tabindex="0" aria-label="Terminal">${said1}</pre><div class="run"><span>${step ? `$ ${esc(step[0])}` : !t ? "Open a task to see the agent's next command." : t.s === "draft" ? "A draft waits until you move it to to-do." : t.s === "in-review" ? "Nothing to do. The task waits for you." : "Nothing to do. The task is done."}</span>${step ? '<button type="button">Run</button>' : ""}</div>`;
  el.querySelector("pre").scrollTop = 1e6;
  if (step) el.querySelector("button").onclick = () => { step[1](); said1 += `<b>$ ${esc(step[0])}</b>\n${t.key} is ${name(t.s)}.\n\n`; draw(); el.querySelector("button")?.focus(); };
}

async function copyText(text) {
  try { await navigator.clipboard.writeText(text); return true; } catch {
    const el = document.createElement("textarea");
    el.value = text; document.body.append(el); el.select();
    const ok = document.execCommand("copy"); el.remove(); return ok;
  }
}

if (app) {
  win = document.createElement("div");
  app.append(win);
  win.addEventListener("click", async (e) => {
    const el = e.target.closest("button");
    if (!el) { if (ui.menu && !e.target.closest(".mn")) { ui.menu = ""; ui.edit = ""; draw(); } return; }
    const d = el.dataset;
    if (d.menu) { ui.menu = ui.menu === d.menu ? "" : d.menu; ui.edit = ""; draw(ui.menu ? ".mn button" : `[data-menu="${d.menu}"]`); }
    else if (d.open) d.open === ui.task ? shut() : open(d.open);
    else if ("close" in d) shut();
    else if (d.tab) { ui.tab = d.tab; ui.edit = ""; draw(`#tab-${d.tab}`); if (win.querySelector("[data-body]")) win.querySelector("[data-body]").scrollTop = 0; }
    else if (d.status) { setStatus(get(ui.task), d.status, "you"); ui.menu = ""; draw('[data-menu="status"]'); }
    else if ("project" in d) choose(d.project);
    else if (d.edit) { if (d.edit === "new" && page === "02-rail") ui.task = ""; if (d.edit !== "project") ui.menu = ""; ui.edit = d.edit; if (d.edit === "new") win.querySelector("[data-list]").scrollTop = 0; draw(); }
    else if ("cancel" in d) { ui.edit = ""; draw('[data-edit="add"]'); }
    else if (d.notes) { ui.notes.add(+d.notes); draw(`#tab-activity`); }
    else if ("done" in d) { ui.done = !ui.done; draw("[data-done]"); }
    else if (d.sort) { ui.sort = d.sort; draw(`[data-sort="${d.sort}"]`); }
    else if ("copy" in d) {
      const html = el.innerHTML;
      el.style.minWidth = `${el.offsetWidth}px`; el.textContent = await copyText(get(ui.task).id) ? "Copied" : "Failed";
      setTimeout(() => { el.innerHTML = html; }, 1100);
    }
  });
  win.addEventListener("submit", (e) => { e.preventDefault(); save(e.target.dataset.form, win.querySelector("#field").value.trim()); });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Enter" && !e.shiftKey && !e.isComposing && e.target.id === "field") { e.preventDefault(); save("projectName" in e.target.dataset ? "project" : e.target.closest("form").dataset.form, e.target.value.trim()); }
    else if (e.key === "Escape") { if (ui.menu || ui.edit) { const m = ui.menu; ui.menu = ui.edit = ""; draw(m ? `[data-menu="${m}"]` : ""); } else if (ui.task) shut(); }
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

// One window, five sketches. State changes go through the same functions for you and for agents.
const PAGES = [["index", "Overview"], ["01-plain", "1 Plain"], ["02-thread", "2 Thread"], ["03-unfold", "3 Unfold"], ["04-rounds", "4 Rounds"], ["05-one-field", "5 One field"]];
const root = document.documentElement, page = document.body.dataset.page;
root.dataset.theme = new URLSearchParams(location.search).get("theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
const bar = document.createElement("header");
bar.className = "bar";
document.body.prepend(bar);
function drawBar() {
  bar.innerHTML = `<b>AI Board, round 3</b><nav>${PAGES.map(([id, name]) => `<a href="${id}.html?theme=${root.dataset.theme}"${id === page ? ' aria-current="page"' : ""}>${name}</a>`).join("")}</nav><button type="button">Light / dark</button>`;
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
const ui = { task: "", project: "", scroll: 0, all: false, rounds: null, q: "", at: 0 };
const at = (m) => { const t = 900 - m; return m === 0 ? "now" : t >= 0 ? `${String(Math.floor(t / 60)).padStart(2, "0")}:${String(t % 60).padStart(2, "0")}` : `${23 - Math.ceil(-t / 1440)} Dec`; };
const agent = (w) => w.split(" ")[0];
const By = (w) => w === "you" ? "<b>You</b>" : `<b>${esc(agent(w))}</b> <span class="ses">${esc(w.split(" ")[1])}</span>`;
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
}

// ---- Shared pieces ----
const icon = (s) => `<span class="st ${s}" role="img" aria-label="${name(s)}"></span>`;
const plus = (t) => waiting(t).length ? `<span class="am" title="Open amendments">+${waiting(t).length}</span>` : "";
const shown = () => tasks.filter((t) => !ui.project || t.p === ui.project);
const flow = (list) => FLOW.flatMap((s) => list.filter((t) => t.s === s));
const pick = () => `<select id="project" aria-label="Project"><option value="">All projects</option>${PROJECTS.map((p) => `<option${p === ui.project ? " selected" : ""}>${p}</option>`).join("")}</select>`;
const status = (t) => { const held = pending(t).length > 0; return `<select id="status" aria-label="Status">${STATUS.map((s) => `<option value="${s}"${s === t.s ? " selected" : ""}${held && (s === "in-review" || s === "done") ? " disabled" : ""}>${Cap(name(s))}</option>`).join("")}</select>`; };
const COPY = `<svg class="i" viewBox="0 0 16 16" aria-hidden="true"><rect x="5.5" y="5.5" width="8" height="8" rx="1.8"/><path d="M10.5 3.2A1.6 1.6 0 0 0 9 2.5H4A1.5 1.5 0 0 0 2.5 4v5c0 .7.3 1.2.8 1.5"/></svg>`;
const key = (t) => `<button type="button" class="quiet key" data-copy draggable="true" data-drag="${t.key}" aria-label="Copy UUID of ${t.key}" title="Click to copy the UUID. Drag into a terminal or chat.">${t.key}${COPY}</button>`;
const back = `<button type="button" class="quiet back" data-back>‹ Tasks</button>`;
const field = (t) => `<form class="foot1"><input class="f" id="field" autocomplete="off" aria-label="${t ? "New amendment" : "New draft"}" placeholder="${t ? "Add an amendment" : `New draft in ${ui.project || PROJECTS[0]}`}"></form>`;
const row = (t, extra = "") => `<button type="button" class="r ${t.s}" data-open="${t.key}" draggable="true" data-drag="${t.key}">${icon(t.s)}<span class="t trunc">${esc(t.title)}</span>${plus(t)}${extra}</button>`;
const amBox = (t, n) => { const a = amendments(t).find((x) => x.n === n); return `<div class="a ${a.s}" draggable="true" data-drag="${t.key}.${n}"><span class="top1">Amendment ${n}, ${a.s}</span><p>${esc(a.text)}</p></div>`; };
// One plain sentence for an event that is not a report
function said(e) {
  if (e.k === "created") return "created the task";
  if (e.k === "taken") return e.a ? `took amendment ${e.a}` : e.also ? `took the task with ${e.also.length > 1 ? "amendments" : "amendment"} ${e.also.join(", ")}` : "took the task";
  if (e.k === "status") return `moved it to ${name(e.to)}`;
  if (e.k === "closed") return `closed amendment ${e.a}`;
  return `added amendment ${e.a}`;
}
const moved = (e) => e.to && e.k !== "status" ? ` <span class="ev">Now ${name(e.to)}.</span>` : "";
const entry = (t, e, who = true) => `<li class="e"><time>${at(e.m)}</time><div>${e.k === "amend" ? amBox(t, e.a) + (e.to ? `<span class="ses">Moved the task back to ${name(e.to)}</span>` : "")
  : e.k === "report" ? `${who ? By(e.who) + " " : ""}${esc(e.text)}`
  : `<span class="ev">${who ? By(e.who) + " " : ""}${who ? said(e) : Cap(said(e))}.</span>${e.text ? ` ${esc(e.text)}` : ""}${moved(e)}`}</div></li>`;
const oneLine = (e) => e.k === "report" ? e.text : e.k === "amend" ? `Amendment ${e.a}: ${e.text}` : e.k === "closed" ? `Closed amendment ${e.a}. ${e.text}` : Cap(said(e));
const describe = (t) => t.desc ? `<p class="desc">${esc(t.desc)}</p>` : `<p class="ev">No description yet.</p>`;
const headline = (t) => `<h2 class="title">${esc(t.title)}</h2><div class="meta">${icon(t.s)}${status(t)}<span>in ${t.p}</span></div>${describe(t)}`;
const sections = (list, label) => label.map(([id, text, mine]) => mine.length ? `<h3 class="sec">${text}<span>${mine.length}</span></h3>${mine.map((t) => row(t, id)).join("")}` : "").join("");

const VIEWS = {
  "01-plain": {
    list: () => `<div class="head">${pick()}</div><div class="main">${sections(null, FLOW.map((s) => [ "", Cap(name(s)), shown().filter((t) => t.s === s) ]))}</div>${field()}`,
    task: (t) => {
      const log = [...t.log].reverse(), some = ui.all ? log : log.slice(0, 6), rest = log.length - some.length;
      return `<div class="head">${back}<span class="gap"></span>${key(t)}</div><div class="main"><div class="pad1">${headline(t)}<h3 class="logh">Log</h3><ol>${some.map((e) => entry(t, e)).join("")}</ol>${rest > 0 ? `<button type="button" class="more" data-all>Show ${rest} earlier</button>` : ""}</div></div>${field(t)}`;
    },
  },

  "02-thread": {
    list: () => `<div class="head">${pick()}</div><div class="main">${[...shown()].sort((a, b) => last(a).m - last(b).m).map((t) => `<button type="button" class="p" data-open="${t.key}" draggable="true" data-drag="${t.key}">${icon(t.s)}<b class="trunc">${esc(t.title)}</b><time>${at(last(t).m)}</time><span class="last trunc">${last(t).who === "you" ? "You" : esc(agent(last(t).who))}: ${esc(oneLine(last(t)))}</span></button>`).join("")}</div>${field()}`,
    task: (t) => {
      let prev = "";
      return `<div class="head">${back}<span class="gap"></span>${status(t)}${key(t)}</div><div class="main" data-end><div class="talk"><div class="bub first"><h2 class="title">${esc(t.title)}</h2>${describe(t)}</div>${t.log.map((e) => {
        if (e.k === "amend") { prev = ""; return amBox(t, e.a) + (e.to ? `<p class="mid">Back to ${name(e.to)}, ${at(e.m)}</p>` : ""); }
        if (e.k !== "report" && e.k !== "closed") { prev = ""; return `<p class="mid">${e.who === "you" ? "You" : esc(e.who)} ${said(e)}, ${at(e.m)}</p>`; }
        const head = prev === e.who ? "" : `<p class="name">${esc(e.who)}, ${at(e.m)}</p>`;
        prev = e.who;
        return `${head}<div class="bub">${esc(e.text)}</div>${e.k === "closed" ? `<p class="mid">Amendment ${e.a} done${e.to ? `, now ${name(e.to)}` : ""}</p>` : ""}`;
      }).join("")}</div></div>${field(t)}`;
    },
  },

  "03-unfold": {
    order: () => PROJECTS.flatMap((p) => flow(shown().filter((t) => t.p === p))),
    list: () => `<div class="head">${pick()}</div><div class="main">${PROJECTS.map((p) => { const mine = flow(shown().filter((t) => t.p === p)); return mine.length ? `<h3 class="sec">${p}<span>${mine.length}</span></h3>${mine.map((t) => row(t, t.s === "in-progress" ? `<small>${esc(agent(t.log.findLast((e) => e.k === "taken").who))}</small>` : "")).join("")}` : ""; }).join("")}</div>${field()}`,
    task: (t) => {
      const all = VIEWS["03-unfold"].order(), i = all.indexOf(t);
      const edge = (x, low) => x ? `<button type="button" class="edge${low ? " low" : ""}" data-open="${x.key}">${icon(x.s)}<span class="t trunc">${esc(x.title)}</span></button>` : "";
      const groups = [];
      for (const e of t.log) { const g = groups.at(-1); if (e.who !== "you" && g?.who === e.who) g.items.push(e); else groups.push({ who: e.who, items: [e] }); }
      return `<div class="head">${back}<span class="gap"></span>${key(t)}</div>${edge(all[i - 1])}<div class="main"><div class="pad1"><button type="button" class="self" data-back aria-label="Fold back into the list">${icon(t.s)}<span class="title">${esc(t.title)}</span></button><div class="meta">${status(t)}<span>in ${t.p}</span></div>${describe(t)}<h3 class="logh">Log by session</h3>${groups.map((g, n) => g.who === "you" ? `<ol class="solo">${entry(t, g.items[0])}</ol>`
        : `<details class="s"${n === groups.length - 1 ? " open" : ""}><summary><span class="l1"><span>${By(g.who)}</span><span class="ses">${g.items.length} ${g.items.length > 1 ? "entries" : "entry"}</span><time>${at(g.items[0].m)}</time></span><span class="sum trunc ev">${esc(oneLine(g.items.findLast((e) => e.text) || g.items.at(-1)))}</span></summary><ol class="in1">${g.items.map((e) => entry(t, e, false)).join("")}</ol></details>`).join("")}</div></div>${edge(all[i + 1], true)}${field(t)}`;
    },
  },

  "04-rounds": {
    list: () => `<div class="head wide"><div class="chips"><button type="button" data-project="" aria-pressed="${!ui.project}">All</button>${PROJECTS.map((p) => `<button type="button" data-project="${p}" aria-pressed="${ui.project === p}">${p}</button>`).join("")}</div></div><div class="main" style="padding:6px 0">${flow(shown()).map((t) => row(t, `<small>${name(t.s)}</small>`)).join("")}</div>${field()}`,
    task: (t) => {
      const rounds = [{ n: 0, items: [] }, ...amendments(t).map((a) => ({ ...a, items: [] }))];
      let latest = 0;
      for (const e of t.log) { if (e.k === "amend") latest = e.a; rounds[e.a ?? (e.k === "report" ? 0 : latest)].items.push(e); }
      const first = t.s === "draft" || t.s === "to-do" && !t.log.some((e) => e.k === "taken") ? t.s : rounds.length > 1 && t.log.some((e) => e.to === "in-review") ? "done" : t.s;
      ui.rounds ??= new Set([rounds.at(-1).n]);
      return `<div class="head">${back}<span class="gap"></span>${key(t)}</div><div class="main"><div class="pad1">${headline(t)}<div style="height:8px"></div>${rounds.map((r) => {
        const s = r.n ? { open: "to-do", taken: "in-progress", done: "done" }[r.s] : first, open = ui.rounds.has(r.n);
        const items = r.items.filter((e) => e.k !== "amend"), doer = items.find((e) => e.k === "taken")?.who, end = items.findLast((e) => e.text && (!doer || e.who === doer));
        const res = end ? `${agent(end.who)}: ${end.text}` : r.n && r.s === "open" ? "Open. Any agent can take it." : items.length ? `${items.at(-1).who === "you" ? "You" : agent(items.at(-1).who)} ${said(items.at(-1))}` : "Taken with the task";
        return `<section class="round ${r.s || ""}"${r.n ? ` draggable="true" data-drag="${t.key}.${r.n}"` : ""}><button type="button" data-round="${r.n}" aria-expanded="${open}">${icon(s)}<span>${r.n ? `<b>Amendment ${r.n}.</b> ${esc(r.text)}` : "<b>First request</b>"}</span><span class="res${open && items.length ? "" : " trunc"}">${open && items.length ? `${r.items.length} ${r.items.length > 1 ? "entries" : "entry"}` : esc(res)}</span></button>${open ? `<div><ol>${r.n ? `<li class="e"><time>${at(r.m)}</time><span class="ev">${By(r.who)} added it.${r.items[0].to ? ` Task back to ${name(r.items[0].to)}.` : ""}</span></li>` : ""}${items.map((e) => entry(t, e)).join("")}</ol></div>` : ""}</section>`;
      }).join("")}</div></div>${field(t)}`;
    },
  },

  "05-one-field": {
    found: () => { const words = ui.q.toLowerCase().split(/\s+/).filter(Boolean); return flow(tasks).filter((t) => words.every((w) => `${t.key} ${t.p} ${t.s} ${name(t.s)} ${t.title} ${last(t).who}`.toLowerCase().includes(w))); },
    list: () => `<div class="head"><b>Tasks</b></div><form class="field"><input class="f" id="field" autocomplete="off" value="${esc(ui.q)}" aria-label="Find a task" placeholder="Project, status or words"></form><div class="main" id="found" style="padding:5px 0"></div><p class="hint">↑ ↓ and Enter to open. Start with + for a new draft.</p>`,
    rows: () => { const list = VIEWS[page].found(); ui.at = Math.max(0, Math.min(ui.at, list.length - 1)); return list.map((t, i) => `<div class="r d ${t.s}${i === ui.at ? " at" : ""}" draggable="true" data-drag="${t.key}" data-open="${t.key}">${icon(t.s)}<span class="num">${t.key}</span><span class="t trunc">${esc(t.title)}</span>${plus(t)}<button type="button" class="pj" data-word="${t.p}" title="Show only ${t.p}">${t.p}</button></div>`).join("") || `<p class="hint" style="border:0;background:none">${ui.q[0] === "+" ? "Enter adds this draft." : "Nothing found."}</p>`; },
    task: (t) => {
      const am = Object.fromEntries(amendments(t).map((a) => [a.n, a.s]));
      return `<div class="head">${back}<span class="gap"></span>${status(t)}${key(t)}</div><form class="field"><input class="f" id="field" autocomplete="off" aria-label="New amendment" placeholder="Add an amendment"></form><div class="main"><div class="pad1" style="padding-bottom:6px"><h2 class="title" style="margin-bottom:7px">${esc(t.title)}</h2>${describe(t)}</div>${t.log.map((e, i) => [e, i]).reverse().map(([e, i]) => `<button type="button" class="line ${e.k === "amend" ? { open: "hot", taken: "busy", done: "" }[am[e.a]] : e.k === "report" || e.k === "closed" ? "" : "dim"}" data-line="${i}"${e.k === "amend" ? ` draggable="true" data-drag="${t.key}.${e.a}"` : ""}><time>${at(e.m)}</time><span class="trunc">${esc(agent(e.who))}</span><span class="x">${e.k === "amend" ? `+${e.a} ${am[e.a]}: ${esc(e.text)}` : esc(oneLine(e))}</span></button>`).join("")}</div><p class="hint">Click a line to read all of it. Esc goes back.</p>`;
    },
  },
};

const app = document.getElementById("app");
const main = () => app.querySelector(".main");
function draw(move = "", focus = "") {
  const t = get(ui.task), view = VIEWS[page], keep = main()?.scrollTop || 0;
  app.innerHTML = `<div class="win one ${move}">${t ? view.task(t) : view.list()}</div>`;
  if (view.rows && !t) app.querySelector("#found").innerHTML = view.rows();
  main().scrollTop = move === "" ? keep : t ? ("end" in main().dataset ? 1e6 : 0) : ui.scroll;
  if (focus) app.querySelector(focus)?.focus({ preventScroll: true });
  drawAgent();
}
function open(k, from) {
  if (!ui.task) ui.scroll = main().scrollTop;
  const box = app.firstElementChild.getBoundingClientRect(), r = from?.getBoundingClientRect();
  Object.assign(ui, { task: k, all: false, rounds: null });
  draw(page === "03-unfold" ? "grow" : page === "05-one-field" ? "still" : "push", page === "05-one-field" ? "#field" : "[data-back]");
  if (r) { app.firstElementChild.style.setProperty("--t", `${Math.max(0, r.top - box.top - 46)}px`); app.firstElementChild.style.setProperty("--b", `${Math.max(0, box.bottom - r.bottom - 52)}px`); }
}
function goBack() { const k = ui.task; ui.task = ""; draw(page === "05-one-field" ? "still" : "pop", page === "05-one-field" ? "#field" : `[data-open="${k}"]`); }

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
    : `<p>${!t ? "Open a task to see its next command." : t.s === "draft" ? "Nothing. A draft waits until you move it to to-do." : t.s === "in-review" ? "Nothing. The task waits for you: move it to done, or add an amendment." : "Nothing. The task is done. An amendment would bring it back."}</p>`;
  if (step) el.querySelector("button").onclick = () => { step[1](); ui.rounds = null; draw(); if ("end" in main().dataset) main().scrollTop = 1e6; el.querySelector("button")?.focus(); };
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
    const el = e.target.closest("[data-open],[data-word],[data-back],[data-copy],[data-all],[data-project],[data-round],[data-line]");
    if (!el) return;
    const d = el.dataset;
    if ("word" in d) { ui.q = d.word + " "; ui.at = 0; draw("", "#field"); app.querySelector("#field").setSelectionRange(99, 99); }
    else if (d.open) open(d.open, el);
    else if ("back" in d) goBack();
    else if ("all" in d) { ui.all = true; draw(); }
    else if ("project" in d) { ui.project = d.project; draw("", `[data-project="${d.project}"]`); main().scrollTop = 0; }
    else if (d.round) { const n = +d.round; ui.rounds.has(n) ? ui.rounds.delete(n) : ui.rounds.add(n); draw("", `[data-round="${n}"]`); }
    else if (d.line) el.classList.toggle("full");
    else if ("copy" in d) {
      const html = el.innerHTML, w = el.offsetWidth;
      el.style.minWidth = `${w}px`; el.textContent = await copyText(get(ui.task).id) ? "Copied" : "Failed";
      setTimeout(() => { el.innerHTML = html; }, 1100);
    }
  });
  app.addEventListener("change", (e) => {
    if (e.target.id === "project") { ui.project = e.target.value; draw("", "#project"); main().scrollTop = 0; }
    if (e.target.id === "status") { setStatus(get(ui.task), e.target.value, "you"); draw("", "#status"); }
  });
  app.addEventListener("input", (e) => {
    if (page === "05-one-field" && !ui.task && e.target.id === "field") { ui.q = e.target.value; ui.at = 0; app.querySelector("#found").innerHTML = VIEWS[page].rows(); }
  });
  app.addEventListener("submit", (e) => {
    e.preventDefault();
    const text = app.querySelector("#field").value.trim(), t = get(ui.task);
    if (page === "05-one-field" && !t) {
      if (text[0] === "+") { const title = text.slice(1).trim(); if (title) { create(title); ui.q = ""; draw("", "#field"); } }
      else { const hit = VIEWS[page].found()[ui.at]; if (hit) open(hit.key); }
      return;
    }
    if (!text) return;
    if (t) { amend(t, text); ui.rounds = null; } else create(text);
    draw("", "#field");
    if (t) main().scrollTop = page === "01-plain" || page === "05-one-field" ? 0 : 1e6;
    else app.querySelector(`[data-open="${tasks.at(-1).key}"]`)?.scrollIntoView({ block: "nearest" });
  });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && ui.task) { e.preventDefault(); goBack(); }
    if (page === "05-one-field" && !ui.task && (e.key === "ArrowDown" || e.key === "ArrowUp")) {
      e.preventDefault(); ui.at += e.key === "ArrowDown" ? 1 : -1;
      app.querySelector("#found").innerHTML = VIEWS[page].rows();
      app.querySelector(".r.at")?.scrollIntoView({ block: "nearest" });
    }
  });
  document.addEventListener("dragstart", (e) => {
    const el = e.target.closest?.("[data-drag]");
    if (!el) return;
    const [k, n] = el.dataset.drag.split("."), text = `ai-board show ${get(k).id}${n ? `.${n}` : ""}`;
    e.dataTransfer.setData("text/plain", text);
    e.dataTransfer.effectAllowed = "copy";
  });
  draw("still");
}

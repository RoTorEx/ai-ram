// Sample data, shared state, five views and the chat to drop into. All names and tasks are invented.
const PAGES = [["index", "Overview"], ["01-brief", "1 Brief"], ["02-handover", "2 Handover"], ["03-neighbours", "3 Neighbours"], ["04-story", "4 Story"], ["05-edge-shelf", "5 Edge shelf"]];
const root = document.documentElement, page = document.body.dataset.page;
root.dataset.theme = new URLSearchParams(location.search).get("theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
const bar = document.createElement("header");
bar.className = "bar";
document.body.prepend(bar);
function drawBar() {
  bar.innerHTML = `<b>AI Board, round 2</b><nav>${PAGES.map(([id, name]) => `<a href="${id}.html?theme=${root.dataset.theme}"${id === page ? ' aria-current="page"' : ""}>${name}</a>`).join("")}</nav><button type="button">Light / dark</button>`;
  bar.querySelector("button").onclick = () => { root.dataset.theme = root.dataset.theme === "dark" ? "light" : "dark"; drawBar(); };
}
drawBar();

const ISSUES = {
  "ORC-41": { title: "Harvest log works offline", goal: "Pickers lose signal between the rows. They must be able to log a harvest all day and have it arrive later, once.", rules: ["The phone is the source of truth until the server confirms.", "No new dependencies for sync."], repo: "~/code/orchard", branch: "offline-log" },
  "ORC-38": { title: "Faster start on old phones", goal: "The app takes four seconds to open on the oldest phones in use. The target is under two.", rules: ["Measure on the test phone, not in the simulator."], repo: "~/code/orchard", branch: "fast-start" },
  "LAN-12": { title: "Lantern 2.0 config format", goal: "One readable config file in place of three, without breaking anyone who upgrades.", rules: ["Never change the user's old file.", "Every rename is listed in docs/config.md."], repo: "~/code/lantern", branch: "config-v2" },
};
const NONE = { title: "No Linear issue", goal: "", rules: [], branch: "main" };
// log: [minutes ago, author, kind, text], oldest first. needs: tasks that come first.
const TASKS = [
  { n: 14, id: "01a4b0c2-7d10-7a31-9c44-5e0b7f2d6a18", p: "orchard", from: "ORC-41", s: "done", by: "codex", needs: [], title: "Store new entries in a local queue",
    now: "Finished. Entries saved without a signal survive a restart.", why: "Everything else in offline mode reads from this queue.", check: "Turn the network off, add three entries, restart. All three are there.",
    files: ["src/sync/queue.ts", "src/db/schema.ts"], log: [[1500, "claude", "decided", "One queue table for all entry types."], [171, "codex", "report", "Three offline entries survive a restart. 12 tests pass."]] },
  { n: 15, id: "01a4b0c2-91e4-7f02-8b6d-c3a9105e47f2", p: "orchard", from: "ORC-41", s: "taken", by: "codex", needs: [14], title: "Send the queue when the connection returns",
    now: "Sending works. A request ID is being added to stop duplicates.", why: "Queued entries are useless until they reach the server.", check: "Drop the connection mid-request. Nothing is lost and nothing arrives twice.",
    files: ["src/sync/queue.ts", "src/sync/sender.ts"], log: [[95, "codex", "decided", "Send oldest first, one at a time."], [34, "codex", "tried", "Deleting an entry right after sending loses it when the reply never comes."], [8, "codex", "report", "Found a duplicate when the reply is lost. Adding a request ID."]] },
  { n: 23, id: "01a4b0c3-02b7-7c58-a1f9-84d26be0937c", p: "orchard", from: "ORC-41", s: "free", by: "", needs: [14], title: "Show how many entries are waiting to send",
    now: "Ready to start. The queue already reports its length; nothing shows it yet.", why: "Pickers do not trust the app offline. They log the same crate twice because they cannot see that it was saved.", check: "With three entries queued, the counter goes 3, 2, 1 and disappears as they are sent.",
    files: ["src/sync/queue.ts", "src/ui/StatusBar.tsx"], log: [[1490, "claude", "decided", "The counter sits next to the sync icon and is hidden at zero."], [130, "kimi", "tried", "Asking the queue for its length every second drains the battery. Listen for changes instead."], [122, "kimi", "report", "Put back unfinished. queue.ts now has an onChange event to listen to."]] },
  { n: 24, id: "01a4b0c3-1f6a-7e93-b027-f16c58a3d40e", p: "orchard", from: "ORC-41", s: "free", by: "", needs: [15], title: "Resolve edits made on two devices",
    now: "Waiting for #15, which decides how entries are identified.", why: "Two people often correct the same crate, one the weight and one the variety.", check: "Edit weight on one device and variety on another. Both changes stay.",
    files: ["src/sync/merge.ts"], log: [[1480, "claude", "decided", "The last edit wins for each field, not for the whole entry."]] },
  { n: 19, id: "01a4b0c2-c8d5-7b46-93ea-207f9d41bc65", p: "orchard", from: "ORC-38", s: "taken", by: "claude", needs: [], title: "Load the photo list after the first screen",
    now: "Loading has moved out of startup. Measuring on the test phone.", why: "The photo list holds back the first screen for about a second.", check: "The first screen appears before any photo request.",
    files: ["src/app/start.ts", "src/photos/list.ts"], log: [[12, "claude", "report", "Moved loading out of startup. Measuring on the test phone."]] },
  { n: 25, id: "01a4b0c3-3a09-7d14-8e52-6b9fc07a21d8", p: "lantern", from: "LAN-12", s: "free", by: "", needs: [], title: "Settle key names in the new config",
    now: "Ready to start. 31 keys are listed, 9 of them mix two styles.", why: "The migrate command and the docs both need the final names.", check: "docs/config.md has a table of every old and new name.",
    files: ["docs/config.md", "config/schema.json"], log: [[300, "claude", "report", "Listed all 31 keys in docs/config.md. 9 use a different style."]] },
  { n: 22, id: "01a4b0c2-f4e1-7093-ad7b-98c5e3061f2b", p: "lantern", from: "LAN-12", s: "free", by: "", needs: [25], title: "Write the migrate command",
    now: "Waiting for #25. The reader is done, the names are not final.", why: "People should be able to upgrade without editing files by hand.", check: "The command prints the new file, writes it only with --write, and never touches the old one.",
    files: ["src/cli/migrate.ts", "config/schema.json"], log: [[240, "kimi", "decided", "Print by default, write only when asked."], [62, "kimi", "report", "Put back. Needs the final key names from #25 first."]] },
  { n: 27, id: "01a4b0c3-58cc-72af-b9d0-4a7e16f3829d", p: "atlas-web", from: "", s: "free", by: "", needs: [], title: "Find out why the nightly test fails",
    now: "Cause unknown. It fails about one night in four, always in the map test.", why: "A red build that means nothing teaches everyone to ignore red builds.", check: "Either a cause with a fix, or 20 clean runs in a row.",
    files: ["tests/map.spec.ts"], log: [[700, "codex", "tried", "A longer timeout changes nothing. It still failed two nights later."]] },
];

const ui = { sel: 23, parts: { issue: true, files: true, known: true, reports: true }, all: false };
const chat = [["", "Drag a task here, then press Send."]];
const $ = (id) => document.getElementById(id);
const esc = (v) => String(v).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const get = (n) => TASKS.find((t) => t.n === n);
const issue = (t) => ISSUES[t.from] || { ...NONE, repo: `~/code/${t.p}` };
const kind = (t, k) => t.log.filter((l) => l[2] === k);
const ago = (m) => m < 1 ? "just now" : m < 60 ? `${m} min ago` : m < 1440 ? `${Math.floor(m / 60)} h ago` : "yesterday";
const command = (t) => `ai-board show ${t.id}`;
const STATE = (t) => t.s === "taken" ? `taken by ${t.by}` : t.s;

// The full text an agent receives in sketch 2
function packet(t) {
  const i = issue(t), on = ui.parts, out = [`# ${t.title}`, `Task: ${t.id}`, `Project: ${t.p}`, "", `Now: ${t.now}`, `Why: ${t.why}`, `Done when: ${t.check}`];
  const list = (title, items) => items.length && out.push("", `## ${title}`, ...items.map((x) => `- ${x}`));
  if (on.issue && t.from) out.push("", `## Part of ${t.from}: ${i.title}`, i.goal, ...i.rules.map((x) => `- ${x}`));
  if (on.files) list(`Work in ${i.repo}, branch ${i.branch}`, t.files);
  if (on.known) { list("Decided", kind(t, "decided").map((l) => l[3])); list("Tried, did not work", kind(t, "tried").map((l) => l[3])); }
  if (on.reports) list("Reports", kind(t, "report").map((l) => `${l[1]}, ${ago(l[0])}: ${l[3]}`));
  return out.join("\n");
}
const payload = (t) => page === "02-handover" ? packet(t) : command(t);

const GRIP = `<span class="grip" aria-hidden="true"><svg viewBox="0 0 10 16">${[3, 8, 13].map((y) => `<circle cx="2.5" cy="${y}" r="1.35"/><circle cx="7.5" cy="${y}" r="1.35"/>`).join("")}</svg></span>`;
const dot = (t) => `<span class="dot ${t.s}" role="img" aria-label="${t.s}"></span>`;
const drag = (t) => `draggable="true" data-drag="${t.n}" title="Drag into a terminal or chat"`;
const row = (t, extra = "") => `<div class="row ${t.s}${t.n === ui.sel ? " sel" : ""}" ${drag(t)}>${GRIP}<button type="button" data-sel="${t.n}" aria-pressed="${t.n === ui.sel}">${dot(t)}<span class="num">#${t.n}</span><span class="t${page === "05-edge-shelf" ? "" : " trunc"}">${esc(t.title)}</span>${extra}</button></div>`;
const who = (t) => t.s === "taken" ? `<span class="who">${esc(t.by)}</span>` : "";
const copy = (t) => `<button type="button" class="btn" data-copy="${t.id}">Copy UUID</button>`;
const tile = (t) => `<div class="tile" ${drag(t)}>${GRIP}<span>${command(t)}</span></div>`;
const hand = (t) => `<div class="hand">${tile(t)}${copy(t)}</div>`;
const ul = (items) => `<ul>${items.map((x) => `<li>${x}</li>`).join("")}</ul>`;
const block = (title, html) => html ? `<h4>${title}</h4>${html}` : "";
const lines = (t, k) => kind(t, k).length ? ul(kind(t, k).map((l) => esc(l[3]))) : "";
const files = (t) => ul(t.files.map((f) => `<span class="path">${esc(f)}</span>`));
const reports = (t) => kind(t, "report").length ? ul([...kind(t, "report")].reverse().map((l) => `${esc(l[3])} <span class="mu">${esc(l[1])}, ${ago(l[0])}</span>`)) : "";
const win = (w, html) => `<div class="win" style="width:${w}px"><div class="tb">AI Board</div>${html}</div>`;
const byState = () => [...TASKS].sort((a, b) => ["free", "taken", "done"].indexOf(a.s) - ["free", "taken", "done"].indexOf(b.s) || a.n - b.n);

const VIEWS = {
  "01-brief": (t) => {
    const i = issue(t);
    const groups = [...Object.keys(ISSUES), ""].map((k) => [k, TASKS.filter((x) => x.from === k)]);
    return win(930, `<div class="split" style="grid-template-columns:350px 1fr;height:660px"><div class="left scroll" data-keep>${groups.map(([k, kids]) => `<h3 class="grp"><b class="trunc">${(ISSUES[k] || NONE).title}</b><span>${k}</span></h3>${kids.map((x) => row(x, who(x))).join("")}`).join("")}</div>
<article class="pane scroll doc"><h3>${esc(t.title)}</h3><p class="mu">#${t.n}, ${STATE(t)}, ${t.p}</p>${hand(t)}
<p class="now">${esc(t.now)}</p>${block("Why", `<p>${esc(t.why)}</p>`)}${block("Done when", `<p>${esc(t.check)}</p>`)}${block("Files", files(t))}${block("Decided", lines(t, "decided"))}${block("Tried, did not work", lines(t, "tried"))}${block("Reports", reports(t))}
<section class="shared">${t.from ? `${block(`Shared by all ${t.from} tasks`, `<p>${esc(i.goal)}</p>`)}<div style="margin-top:7px">${ul(i.rules.map(esc))}</div>` : ""}${block("Repository", `<p class="path">${i.repo}, branch ${i.branch}</p>`)}</section></article></div>`);
  },

  "02-handover": (t) => {
    const text = packet(t), names = { issue: "Linear issue", files: "Files", known: "Decided and tried", reports: "Reports" };
    return win(930, `<div class="split" style="grid-template-columns:320px 1fr;height:600px"><div class="left scroll" data-keep style="padding-top:8px">${byState().map((x) => row(x, who(x))).join("")}</div>
<div class="pane scroll"><div class="parts">${Object.entries(names).map(([k, v]) => `<label><input type="checkbox" id="part-${k}" data-part="${k}"${ui.parts[k] ? " checked" : ""}>${v}</label>`).join("")}</div>
<div class="paper" ${drag(t)}><header>${GRIP}<span>What the agent will read</span><span>${text.split(/\s+/).length} words</span></header><pre>${esc(text)}</pre></div>
<div class="hand" style="padding:0 20px 18px">${copy(t)}<button type="button" class="btn" data-copy-text>Copy text</button></div></div></div>`);
  },

  "03-neighbours": (t) => {
    const i = issue(t), after = TASKS.filter((x) => x.needs.includes(t.n));
    const task = (x, note) => `<button type="button" class="node" data-sel="${x.n}" data-node><span class="mu">${note}</span><span class="hd">${dot(x)}<b class="trunc">${esc(x.title)}</b></span></button>`;
    const touch = (f) => TASKS.filter((x) => x !== t && x.p === t.p && x.files.includes(f)).map((x) => `#${x.n}`).join(", ");
    return win(930, `<div class="scroll" data-keep style="height:222px;border-top:1px solid var(--line)">${byState().map((x) => row(x, `${who(x)}<span class="mu">${x.from || x.p}</span>`)).join("")}</div>
<div class="map" id="map"><div class="col"><h4>Comes from</h4><div class="node" data-node><span class="mu">${t.from || "Project"}</span><b>${t.from ? i.title : t.p}</b>${i.goal ? `<span>${esc(i.goal)}</span>` : ""}</div>${t.needs.map((n) => task(get(n), get(n).s === "done" ? `#${n} came first, done` : `#${n} must come first`)).join("")}</div>
<div class="col"><div class="node me" data-me><b class="big">${esc(t.title)}</b><span>${esc(t.now)}</span><span><span class="mu">Done when: </span>${esc(t.check)}</span>${hand(t)}</div></div>
<div class="col"><h4>Affects</h4>${after.map((x) => task(x, `#${x.n} is waiting for this`)).join("")}${t.files.map((f) => `<div class="node" data-node><span class="path">${esc(f)}</span>${touch(f) ? `<span class="mu">also in ${touch(f)}</span>` : ""}</div>`).join("")}</div></div>`);
  },

  "04-story": (t) => {
    const label = { decided: "decided", tried: "tried, did not work", report: "reported" }, i = issue(t);
    const open = `<div class="stay sel"><p class="now">${esc(t.now)}</p>${hand(t)}<ol class="story"><li><b>${t.from ? `Cut from ${t.from}, ${i.title}` : `Added to ${t.p}`}</b><p>${esc(t.why)}</p></li>${t.log.map((l) => `<li class="${l[2]}"><b>${esc(l[1])} ${label[l[2]]}</b><time>${ago(l[0])}</time><p>${esc(l[3])}</p></li>`).join("")}</ol>${block("Done when", `<p>${esc(t.check)}</p>`)}${block("Files", files(t))}</div>`;
    return win(780, `<div class="pane scroll" data-keep style="height:690px;border-top:1px solid var(--line);padding:6px 0">${byState().map((x) => row(x, `${who(x)}<span class="mu">${x.log.length} ${x.log.length === 1 ? "event" : "events"}</span>`) + (x === t ? open : "")).join("")}</div>`);
  },

  "05-edge-shelf": (t) => {
    const last = kind(t, "report").at(-1), i = issue(t);
    $("peek").innerHTML = `<div class="peek"><h3>${esc(t.title)}</h3><h4>Now</h4><p>${esc(t.now)}</p><h4>Done when</h4><p>${esc(t.check)}</p><h4>Start in</h4><p class="path">${esc(t.files.at(-1))}</p>${ui.all ? `${block("Why", `<p>${esc(t.why)}</p>`)}${block("Decided", lines(t, "decided"))}${block("Tried, did not work", lines(t, "tried"))}${last ? block("Last report", `<p>${esc(last[3])}</p>`) : ""}${block("Repository", `<p class="path">${i.repo}, branch ${i.branch}</p>`)}` : ""}<div class="hand">${tile(t)}${copy(t)}<button type="button" class="link" data-all>${ui.all ? "Show less" : "Show all"}</button></div></div>`;
    return `<div class="shelf">${[...new Set(TASKS.map((x) => x.p))].map((p) => `<h3 class="grp">${p}</h3>${byState().filter((x) => x.p === p && x.s !== "done").map((x) => row(x, who(x))).join("")}`).join("")}</div>`;
  },
};

function wires() {
  const map = $("map");
  if (!map) return;
  map.querySelector(".lines")?.remove();
  const b = map.getBoundingClientRect(), m = map.querySelector("[data-me]").getBoundingClientRect();
  const d = [...map.querySelectorAll("[data-node]")].map((el) => {
    const r = el.getBoundingClientRect(), left = r.right < m.left;
    const x1 = (left ? r.right : m.right) - b.left, x2 = (left ? m.left : r.left) - b.left, c = (x1 + x2) / 2;
    const y = r.top + r.height / 2 - b.top, mid = m.top + m.height / 2 - b.top;
    return left ? `M${x1} ${y}C${c} ${y} ${c} ${mid} ${x2} ${mid}` : `M${x1} ${mid}C${c} ${mid} ${c} ${y} ${x2} ${y}`;
  }).join("");
  map.insertAdjacentHTML("beforeend", `<svg class="lines" aria-hidden="true"><path d="${d}"/></svg>`);
}

function draw() {
  const keep = [...document.querySelectorAll("[data-keep]")].map((e) => e.scrollTop);
  $("app").innerHTML = VIEWS[page](get(ui.sel));
  document.querySelectorAll("[data-keep]").forEach((e, i) => { e.scrollTop = keep[i] || 0; });
  wires();
}

// Agent chat. Send acts on the first task UUID in the message.
function drawChat() {
  $("log").innerHTML = chat.map(([c, text]) => `<li class="${c}">${esc(text)}</li>`).join("");
  $("log").scrollTop = 1e6;
}
function send() {
  const text = $("message").value.trim();
  if (!text) return;
  $("message").value = "";
  chat.push(["you", text]);
  const t = TASKS.find((x) => text.includes(x.id));
  if (!t) chat.push(["", "No task UUID in this message."]);
  else if (t.s !== "free") chat.push(["", t.s === "done" ? `#${t.n} is already done.` : `#${t.n} is taken by ${t.by}. Leaving it alone.`]);
  else {
    const first = t.files.at(-1);
    Object.assign(t, { s: "taken", by: "claude", now: `Started by claude, first in ${first}.` });
    t.log.push([0, "claude", "report", `Read the context. Starting in ${first}.`]);
    ui.sel = t.n;
    chat.push(["", `Took #${t.n}, “${t.title}”. Read the context, starting in ${first}.\nReport added to the board.`]);
    draw();
  }
  drawChat();
}

async function copyText(text) {
  try { await navigator.clipboard.writeText(text); return true; } catch {
    const el = document.createElement("textarea");
    el.value = text; document.body.append(el); el.select();
    const ok = document.execCommand("copy"); el.remove(); return ok;
  }
}

if ($("app")) {
  $("chat").innerHTML = `<h3>claude in ~/code/orchard</h3><ol id="log" tabindex="0" aria-label="Chat"></ol><form><textarea id="message" aria-label="Message to the agent" placeholder="Drop a task here"></textarea><div class="foot"><button type="button" class="btn" id="clear">Clear</button><button class="btn go">Send</button></div></form>`;
  $("chat").querySelector("form").onsubmit = (e) => { e.preventDefault(); send(); };
  $("clear").onclick = () => { $("message").value = ""; };
  document.querySelector("main").addEventListener("click", async (e) => {
    const b = e.target.closest("button");
    if (!b) return;
    if (b.dataset.sel) { ui.sel = +b.dataset.sel; draw(); document.querySelector(`.row [data-sel="${ui.sel}"]`).focus({ preventScroll: true }); }
    else if ("all" in b.dataset) { ui.all = !ui.all; draw(); document.querySelector("[data-all]").focus(); }
    else if (b.dataset.copy || "copyText" in b.dataset) {
      const name = b.dataset.name ||= b.textContent;
      b.style.minWidth = `${b.offsetWidth}px`;
      b.textContent = await copyText(b.dataset.copy || packet(get(ui.sel))) ? "Copied" : "Copy failed";
      setTimeout(() => { b.textContent = name; }, 1200);
    }
  });
  document.addEventListener("change", (e) => {
    const k = e.target.dataset.part;
    if (k) { ui.parts[k] = e.target.checked; draw(); $(`part-${k}`).focus(); }
  });
  document.addEventListener("dragstart", (e) => {
    const el = e.target.closest?.("[data-drag]");
    if (!el) return;
    const t = get(+el.dataset.drag), text = payload(t);
    e.dataTransfer.setData("text/plain", text);
    e.dataTransfer.effectAllowed = "copy";
    const ghost = document.createElement("div");
    ghost.className = "ghost";
    ghost.innerHTML = `#${t.n} ${esc(t.title)}<code>${page === "02-handover" ? `${text.split(/\s+/).length} words of context` : esc(text)}</code>`;
    document.body.append(ghost);
    e.dataTransfer.setDragImage(ghost, 14, 14);
    setTimeout(() => { ghost.remove(); document.body.classList.add("dragging"); });
  });
  document.addEventListener("dragend", () => document.body.classList.remove("dragging"));
  addEventListener("resize", wires);
  draw();
  drawChat();
}

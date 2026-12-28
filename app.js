"use strict";
// GN Assignments in the browser. Works like the addon's window: left-click
// changes things while Edit is on, right-click opens menus.
// The plan is in plan.js next to this file. Save writes that file back to the
// GitHub repository the page is served from, with the editor key typed in once.
(() => {
const ART = window.GNA_ART || {}, CDS = window.GNA_CDS || {};
const WEB = "GNW1:", PARTIAL = "GNW2:", PARTS = [["assign", "Assignments"], ["group", "Group reminders"], ["personal", "My reminders"], ["roster", "Rosters"]], SHARED = { assign: true, group: true, roster: true };
const GRID = 24, GAP = 8, ROWH = 22;
const $ = s => document.querySelector(s);
const esc = v => String(v ?? "").replace(/[&<>"']/g, c => "&#" + c.charCodeAt(0) + ";");
const copy = v => JSON.parse(JSON.stringify(v));
const VERSION = "3.0.2"; // the addon version this page matches
const now = () => Math.floor(Date.now() / 1000);
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));
const mem = {
  get(k, d) { try { const v = localStorage.getItem("gna-" + k); return v == null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { v == null ? localStorage.removeItem("gna-" + k) : localStorage.setItem("gna-" + k, JSON.stringify(v)); } catch {} },
};

const CLASSES = {
  dk: ["DEATHKNIGHT", "#c41f3b", "Dk", "Death Knight"], dh: ["DEMONHUNTER", "#a330c9", "Dh", "Demon Hunter"], dr: ["DRUID", "#ff7d0a", "Dr", "Druid"],
  ev: ["EVOKER", "#33937f", "Ev", "Evoker"], h: ["HUNTER", "#abd473", "H", "Hunter"], ma: ["MAGE", "#3fc7eb", "Ma", "Mage"], mo: ["MONK", "#00ff98", "Mo", "Monk"],
  pa: ["PALADIN", "#f58cba", "Pa", "Paladin"], pr: ["PRIEST", "#ffffff", "Pr", "Priest"], ro: ["ROGUE", "#fff569", "Ro", "Rogue"], sh: ["SHAMAN", "#0070de", "Sh", "Shaman"],
  wa: ["WARLOCK", "#8788ee", "Wa", "Warlock"], war: ["WARRIOR", "#c79c6e", "War", "Warrior"],
};
const ROLES = [["tank", "Tanks"], ["melee", "Melee"], ["range", "Ranged"], ["healer", "Healers"]];
const TOKENS = ["Everyone", "Tank", "Healer", "Damager"];
const SEASONS = [
  ["Midnight Season 2", [["Nek'zali", 3470], ["Lost Explorers", 3497], ["Sentinels", 3445], ["Sszorak", 3420], ["Vashnik", 3455], ["Twin Fangs", 3421], ["Coiled Altar", 3429], ["Ula'tek", 3492], ["Wavecaller", 3379], ["Kith'ix", 3513]]],
  ["Midnight Season 3", [["Noctinaxx", 3549], ["Azhemoth", 3540], ["Keth'rezar", 3541], ["Eccutus", 3542], ["Vixilath", 3543], ["Gemellus Prime", 3545], ["The Oracle", 3544], ["Archaedas", 3546], ["Xal'atath", 3547]]],
];
const TYPES = [["names", "Normal"], ["note", "Normal, and printed as text in the note"], ["kicks", "Kick order for NSRT's kick display"], ["soakgroups", "Ula'tek intermission soaks for NSRT (rows = group 1, 2, 3)"], ["immune", "Immunities (warns about classes without one)"]];
const TYPE_MARK = { note: "in note", kicks: "kicks, in note", soakgroups: "soak groups, in note", immune: "immunities" };
// Classes with an immunity: Ice Block, Divine Shield, Aspect of the Turtle, Cloak of Shadows.
const IMMUNE = new Set(["MAGE", "PALADIN", "HUNTER", "ROGUE"]);
// When each diagram pops up in the fight (set in the game): { s, ph, at, dur }, at in its phase.
function popTimes(b, tl) {
  const out = [];
  for (const s of b.sections) for (const p of s.pic && Array.isArray(s.pops) ? s.pops : []) {
    if (!p || typeof p !== "object") continue; const dur = +p.dur || 0, lead = +p.lead || 0;
    if (p.spell) { for (const a of tl.abilities) if (a.spell === +p.spell && a.ph === (+p.ph || 1)) for (const c of a.casts) if (!+p.n || +p.n === c.n) out.push({ s, p, ph: a.ph, at: c.t - lead, dur }); }
    else out.push({ s, p, ph: +p.ph || 1, at: (+p.t || 0) - lead, dur });
  }
  return out.sort((x, y) => x.ph - y.ph || x.at - y.at);
}
function noImmunity(b) {
  const out = new Map();
  for (const s of b.sections) if (s.type === "immune") for (const l of s.lines || []) for (const n of l.names) { const c = CLASSES[cls(n)]?.[0]; if (c && !IMMUNE.has(c) && !out.has(key(n))) out.set(key(n), [n, s.title + (l.label ? ": " + l.label : "")]); }
  return [...out.values()];
}

/* ------------------------------------------------------------------ plan */
let plan = null, dirty = false, undo = [];
let group = 1, enc = 0, tab = "boss", edit = false, sel = null;
let me = mem.get("me", ""), folded = mem.get("folded", {});

const list = v => Array.isArray(v) ? v : v && typeof v === "object" ? Object.values(v) : [];
const isFollow = f => f && typeof f === "object" && [f.sec, f.line, f.i].every(Number.isFinite) && (f.name == null || typeof f.name === "string");
const newBoss = (name, id) => ({ name, enc: id, rev: 1, nextId: 0, roster: [], sections: [], events: [], custom: [], extra: "" });
function fillBosses(d) {
  for (const g of d.groups) for (const [, bs] of SEASONS) for (const [n, id] of bs) if (!g.bosses.some(b => b.enc === id)) g.bosses.push(newBoss(n, id));
}
function tidy(p) {
  if (!p || !p.data || p.data.v !== 2 || !list(p.data.groups).length) return null;
  const d = p.data;
  d.players = list(d.players); d.groups = list(d.groups);
  if (d.order) { d.order = list(d.order).map(Number).filter(x => x > 0); d.orderRev = +d.orderRev || 1; }
  for (const x of d.players) { x.chars = list(x.chars).map(String); delete x.rows; x.sub = Math.floor(+x.sub); if (!(x.sub >= 1 && x.sub <= 8)) delete x.sub; x.at = Math.floor(+x.at); if (!(x.at >= 1 && x.at <= 5)) delete x.at; }
  for (const g of d.groups) {
    g.bosses = list(g.bosses);
    for (const b of g.bosses) {
      for (const k of ["roster", "sections", "events", "custom"]) b[k] = list(b[k]);
      if (b.phases) b.phases = list(b.phases);
      if (b.segments) b.segments = list(b.segments).map(String);
      if (b.starts) { b.starts = Object.fromEntries(Object.entries(b.starts).map(([k, t]) => [k, +t]).filter(x => x[1] >= 0)); if (!Object.keys(b.starts).length) delete b.starts; }
      if (b.rows) b.rows = list(b.rows).map(q => ({ name: String(q.name), spells: list(q.spells) }));
      b.extra = typeof b.extra === "string" ? b.extra : "";
      b.roster = b.roster.map(String);
      if (b.subs) b.subs = list(b.subs).filter(e => e && e.n && +e.g >= 1 && +e.g <= 8).map(e => ({ n: String(e.n), g: Math.floor(+e.g), ...(+e.at >= 1 && +e.at <= 5 ? { at: Math.floor(+e.at) } : {}) }));
      for (const s of b.sections) {
        s.title = String(s.title ?? ""); s.phase = String(s.phase ?? "");
        if (s.type === "diagram" || s.pic) { s.pic ||= { bg: "dark", h: 600 }; s.pic.objs = list(s.pic.objs); }
        else if (s.type !== "link") s.lines = list(s.lines);
        for (const l of s.lines || []) { l.names = list(l.names).map(String); if (l.links) { l.links = list(l.links); for (const k of l.links) k.at = list(k.at); } if (l.fol) { l.fol = list(l.fol).filter(isFollow); if (!l.fol.length) delete l.fol; } }
        for (const o of s.pic?.objs || []) if (o.fol && !(o.k === "player" && isFollow(o.fol))) delete o.fol;
      }
      for (const e of b.events) e.names = list(e.names).map(String);
      for (const c of b.custom) c.times = list(c.times);
    }
  }
  fillBosses(d);
  const casts = {}; for (const [k, v] of Object.entries(p.casts || {})) casts[k] = list(v).map(c => ({ ...c, at: list(c.at), color: list(c.color) }));
  const art = {}; for (const [k, v] of Object.entries(p.art || {})) art[k] = { npcs: list(v?.npcs), spells: list(v?.spells) };
  return { data: d, made: +p.made || 0, spells: { ...p.spells }, times: { ...p.times }, casts, art };
}
const G = () => plan.data.groups[group - 1];
const B = (id = enc, g = G()) => g && g.bosses.find(b => b.enc === id && !b.gone);
const seasonOf = b => { const i = SEASONS.findIndex(s => s[1].some(x => x[1] === b.enc)); return i >= 0 ? i + 1 : SEASONS[(b.season || 1) - 1] ? b.season || 1 : 1; };
const season = () => B() ? seasonOf(B()) : 1;
// In the order the planner gave them (data.order, the same for every group). Others come after, as they are in the plan.
// normal: the raid's own order, for the list on the left.
const seasonBosses = (n = season(), g = G(), normal) => { const o = !normal && plan.data.order || [], at = b => { const i = o.indexOf(b.enc); return i < 0 ? o.length + g.bosses.indexOf(b) : i; }; return g.bosses.filter(b => !b.gone && seasonOf(b) === n).sort((a, b) => at(a) - at(b)); };
function moveBoss(id, to) {
  const bs = seasonBosses(), from = bs.findIndex(b => b.enc === id), over = bs.findIndex(b => b.enc === to); if (from < 0 || over < 0 || from === over) return;
  change(() => {
    const d = plan.data, o = [...new Set([...(d.order || []), ...G().bosses.map(b => b.enc), ...d.groups.flatMap(g => g.bosses.map(b => b.enc))])].filter(x => x !== id);
    o.splice(o.indexOf(to) + (over > from ? 1 : 0), 0, id); d.order = o; d.orderRev = Math.max(now(), (d.orderRev || 0) + 1);
  }, []);
}

// Newest version of each boss wins, as in the game. Returns how many changed.
function merge(into, from) {
  let n = 0;
  from.groups.forEach((g, i) => {
    const mine = into.groups[i] ||= { name: g.name, bosses: [] };
    for (const b of g.bosses) {
      const at = mine.bosses.findIndex(x => x.enc === b.enc);
      if (at < 0) { mine.bosses.push(b); n++; } else if (b.rev > mine.bosses[at].rev) { mine.bosses[at] = b; n++; }
    }
    if (from.playersRev > into.playersRev) mine.name = g.name;
  });
  if (from.playersRev > into.playersRev) { into.players = from.players; into.playersRev = from.playersRev; into.difficulty = from.difficulty; n++; }
  if ((from.orderRev || 0) > (into.orderRev || 0)) { into.order = from.order; into.orderRev = from.orderRev; n++; }
  return n;
}
function mergePlan(into, from) {
  const n = merge(into.data, from.data);
  const newer = from.made > into.made, [a, z] = newer ? [into, from] : [from, into];
  for (const k of ["spells", "times", "casts", "art"]) into[k] = { ...a[k], ...z[k] };
  if (newer) into.made = from.made;
  return n || +newer;
}
/* The reader's own reminders: encounter -> { events, rows }, for whoever is picked under I am. Only in this browser, never in the plan, the draft or what Save writes.
   ownB(b) looks enough like a boss for everything that edits cooldowns. */
let own = {}; const ownBoss = {};
const cleanOwn = v => ({ events: list(v?.events).filter(e => e && typeof e === "object").map(e => ({ ...e, t: +e.t || 0, ph: +e.ph || 1, names: list(e.names).map(String), ...(e.spell ? { spell: +e.spell } : {}) })), ...(list(v?.rows).length ? { rows: list(v.rows).filter(q => q?.name).map(q => ({ name: String(q.name), spells: list(q.spells).map(Number) })) } : {}) });
const readOwn = v => Object.fromEntries(Object.entries(v && typeof v === "object" ? v : {}).filter(([k]) => +k > 0).map(([k, x]) => [+k, cleanOwn(x)]));
// Kept per person: { v: 2, by: { name under I am: { encounter: ... } } }. The old kind held everyone's
// in one, so it is split by whose characters the reminders are for.
let ownAll = null, ownFor = null;
function ownStore() {
  if (ownAll) return ownAll;
  const s = mem.get("mine"), who = n => { const p = person(n); return p ? personName(p) : nm(n); }; ownAll = {};
  if (s?.v === 2) { for (const [k, v] of Object.entries(s.by || {})) ownAll[k] = readOwn(v); return ownAll; }
  for (const [enc, v] of Object.entries(readOwn(s))) {
    const at = n => (ownAll[who(n)] ||= {})[enc] ||= { events: [] };
    for (const e of v.events) if (e.names[0]) at(e.names[0]).events.push(e);
    for (const r of v.rows || []) (at(r.name).rows ||= []).push(r);
  }
  return ownAll;
}
// The reminders of whoever is picked now. Undo steps of somebody else's are dropped.
function pickOwn() {
  if (ownAll && ownFor === me) return;
  ownStore(); if (ownFor !== null && ownFor !== me) undo = undo.map(u => u.mine ? u.data : u).filter(Boolean);
  own = copy(ownAll[me] || {}); ownFor = me; for (const k in ownBoss) delete ownBoss[k];
}
function renameOwn(from, to) { ownStore(); if (from === to || !ownAll[from]) return; ownAll[to] = ownAll[from]; delete ownAll[from]; if (ownFor === from) ownFor = to; keepOwn(); }
// Only what is for this person's characters.
const onlyMine = v => Object.fromEntries(Object.entries(v).map(([k, x]) => {
  const is = n => mine && person(n) === mine, events = x.events.map(e => ({ ...e, names: e.names.filter(is) })).filter(e => e.names.length), rows = (x.rows || []).filter(r => is(r.name));
  return [k, { events, ...(rows.length ? { rows } : {}) }];
}).filter(([, x]) => x.events.length || x.rows));
function ownB(b) { b = b.of || b; const p = ownBoss[b.enc] ||= { personal: true, enc: b.enc, sections: [], custom: [] }, v = own[b.enc] ||= { events: [] }; return Object.assign(p, { of: b, name: b.name, roster: b.roster, events: v.events, rows: v.rows }); }
const here = b => b === (b.personal ? ownB(B()) : B()); // is b still the boss on screen?
// A boss without any is left out, so it never empties the other side's.
const fullOwn = () => Object.fromEntries(Object.entries(own).filter(([, v]) => v.events.length || v.rows?.length)), keepOwn = () => {
  ownStore(); if (me) { const f = fullOwn(); if (Object.keys(f).length) ownAll[me] = f; else delete ownAll[me]; }
  mem.set("mine", { v: 2, by: ownAll });
};
// "I am": the characters, whoever is on this boss first.
const myChars = b => [...(mine?.chars || [])].sort((x, y) => (onRoster(b, y) >= 0) - (onRoster(b, x) >= 0));
// Every edit goes through here. bosses: what changed; players: the player list did too.
function change(fn, bosses = [B()], players = false) {
  const p = bosses[0]; if (p?.personal) { undo.push({ mine: copy(own) }); if (undo.length > 50) undo.shift(); const out = fn(); own[p.enc] = { events: p.events, ...(p.rows ? { rows: p.rows } : {}) }; keepOwn(); render(); return out; }
  undo.push(copy(plan.data)); if (undo.length > 50) undo.shift();
  // Every segment is kept from the first edit on, so one does not vanish with its last box.
  for (const b of bosses) if (b && (b.segments || b.sections.length)) b.segments = segments(b);
  const out = fn();
  for (const b of bosses) if (b) follow(b);
  for (const b of bosses) if (b) b.rev = Math.max(now(), (b.rev || 0) + 1);
  if (players) plan.data.playersRev = Math.max(now(), (plan.data.playersRev || 0) + 1);
  changed(); return out;
}
/* An assignment can follow a place in another box (box, row, position) and then always shows whoever is there. The name is also kept in the follower, so everything else reads it like any other.
   diagram player: o.fol = { sec, line, i }; row: l.fol = [{ sec, line, i, name, at }], name and at say which name in the row it is, no name = nobody is there now. */
const nameAt = (b, f) => find(b, f.sec, f.line).l?.names[f.i - 1];
function follow(b) {
  const rows = b.sections.flatMap(s => s.lines || []).filter(l => l.fol);
  // Someone put in or taken out by hand ends it. So does deleting the other row.
  for (const l of rows) {
    const used = new Set();
    l.fol = l.fol.filter(f => {
      const src = find(b, f.sec, f.line).l, fits = i => !used.has(i) && l.names[i - 1] != null && key(l.names[i - 1]) === key(f.name);
      if (f.name) {
        const at = fits(f.at) ? f.at : l.names.findIndex((_, i) => fits(i + 1)) + 1;
        if (at) { used.add(at); f.at = at; } else { const now = nameAt(b, f), same = now && key(now) === key(f.name); delete f.name; if (same) return false; }
      }
      return !!src;
    });
    if (!l.fol.length) delete l.fol;
  }
  // More than once, for followers of followers.
  for (let n = 0, again = true; again && n < 8; n++) {
    again = false;
    for (const l of rows) {
      const slots = l.names.map((name, i) => ({ name, f: l.fol?.find(f => f.name && f.at === i + 1) }));
      for (const f of (l.fol || []).filter(f => !f.name).sort((x, y) => (x.at || 99) - (y.at || 99))) slots.splice(Math.min((f.at || 99) - 1, slots.length), 0, { f });
      const names = [];
      for (let { name, f } of slots) { if (f) { name = nameAt(b, f); if (name !== f.name) again = true; if (name) { f.name = name; f.at = names.length + 1; } else delete f.name; } if (name) names.push(name); }
      l.names = names;
    }
  }
  for (const s of b.sections) for (const o of s.pic?.objs || []) if (o.fol) { if (!find(b, o.fol.sec, o.fol.line).l) delete o.fol; else { const n = nameAt(b, o.fol); n ? o.text = n : delete o.text; } }
}
const followOf = (l, i) => l.fol?.find(f => f.name && f.at === i + 1);
function setFollow(l, i, to) { const f = followOf(l, i); l.fol = (l.fol || []).filter(x => x !== f); if (to) l.fol.push({ sec: to.sec, line: to.line, i: to.i, name: l.names[i], at: i + 1 }); if (!l.fol.length) delete l.fol; }
const leadsTo = (b, l, own, n = 0) => l === own || n > 8 || (l.fol || []).some(f => { const x = find(b, f.sec, f.line).l; return x && leadsTo(b, x, own, n + 1); });
const rowName = (s, l) => l.label || (s.lines.length > 1 ? "Row " + (s.lines.indexOf(l) + 1) : "");
function placeText(b, f) { const { s, l } = find(b, f.sec, f.line); if (!l) return "?"; const r = rowName(s, l); return s.title + (r ? ": " + (l.label ? r : r.toLowerCase()) : "") + (l.names.length > 1 || f.i > 1 ? ", place " + f.i : ""); }
// Which place in another box an assignment follows. name: who it is now, own: its row, if it is in one.
function followSub(b, name, now, own, set) {
  const rad = (t, p) => RAD(t, () => !!now && now.sec === p.sec && now.line === p.line && now.i === p.i, () => set(p)), here = [];
  const boxes = b.sections.map(s => ({ s, rows: (s.lines || []).filter(l => !own || !leadsTo(b, l, own)).map(l => ({ l, places: Array.from({ length: Math.max(1, l.names.length) }, (_, i) => ({ sec: s.id, line: l.id, i: i + 1 })) })) })).filter(x => x.rows.length);
  for (const { rows } of boxes) for (const { l, places } of rows) for (const p of places) if (name && l.names[p.i - 1] && key(l.names[p.i - 1]) === key(name)) here.push(p);
  const who = (l, p) => l.names[p.i - 1] ? cname(l.names[p.i - 1]) : `<span class="dim">nobody yet</span>`;
  return [RAD("Nothing", () => !now, () => set()), ...(here.length ? ["-", { title: `Where ${esc(nm(name))} is now` }, ...here.map(p => rad(esc(placeText(b, p)), p))] : []), "-",
    ...(boxes.length ? boxes.map(({ s, rows }) => { const many = rows.some(r => r.places.length > 1); return SUB(esc((s.phase ? s.phase + ": " : "") + s.title), () => rows.flatMap(({ l, places }) => { const r = rowName(s, l), all = () => places.map(p => rad(`${many || !r ? "Place " + p.i : esc(r)} ${who(l, p)}`, p)); return many && r ? [SUB(esc(r), all)] : all(); })); }) : [{ title: "No other rows on this boss yet" }])];
}
// Makes players follow their own place in a box. Returns how many are in it; without go it only counts.
function followBox(s, players, own, go) {
  const used = new Set(); let n = 0;
  for (const p of players) for (const l of (s.lines || []).filter(l => !own?.(l))) { const i = l.names.findIndex((x, i) => p.name && !used.has(l.id + ":" + i) && key(x) === key(p.name)); if (i < 0) continue; used.add(l.id + ":" + i); n++; if (go) p.set({ sec: s.id, line: l.id, i: i + 1 }); break; }
  return n;
}
function followAllSub(b, players, own, go) {
  const l = b.sections.map(s => [s, followBox(s, players, own)]).filter(x => x[1]);
  return [...(l.length ? l.map(([s, n]) => B1(`${esc((s.phase ? s.phase + ": " : "") + s.title)} <span class="dim">${n} of ${players.length}</span>`, () => go(() => followBox(s, players, own, true)))) : [{ title: "Nobody here is in another box" }]), "-", B1("Nothing", () => go(() => players.forEach(p => p.set())))];
}
function changed() { dirty = true; mem.set("draft", plan); say(""); render(); }
function takeBack() {
  let was = undo.pop(); if (!was) return;
  if (was.mine) { own = was.mine; keepOwn(); was = was.data; if (!was) return render(); }
  const cur = plan.data; plan.data = was;
  if (cur.orderRev !== was.orderRev) { was.orderRev = Math.max(now(), (cur.orderRev || 0) + 1); was.order ||= []; }
  // What comes back still has to count as the newest.
  was.groups.forEach((g, i) => g.bosses.forEach(b => { const c = cur.groups[i]?.bosses.find(x => x.enc === b.enc); if (c && c.rev !== b.rev) b.rev = Math.max(now(), c.rev + 1); }));
  if (cur.playersRev !== was.playersRev) was.playersRev = Math.max(now(), cur.playersRev + 1);
  changed();
}

/* ------------------------------------------------------------------ names */
function base(t) { const m = /^(.+?)\(([a-z]+)\)$/i.exec(t); return m && CLASSES[m[2].toLowerCase()] ? [m[1], m[2].toLowerCase()] : [t, null]; }
const nm = t => base(t)[0], key = t => base(t)[0].toLowerCase();
const isToken = t => TOKENS.some(x => x.toLowerCase() === key(t));
let chars, nicks, order, mine;
function index() {
  chars = new Map(); nicks = new Map(); order = new Map(); mine = null;
  plan.data.players.forEach((p, i) => {
    const r = ROLES.findIndex(x => x[0] === p.role);
    p.chars.forEach((c, k) => { chars.set(key(c), { p, c }); order.set(key(c), (r < 0 ? 9 : r + 1) * 1000 + i + k / 100); });
    if (p.nick) nicks.set(p.nick.toLowerCase(), p);
    if (personName(p) === me) mine = p;
  });
}
const personName = p => p.nick || nm(p.chars[0] || "?");
const person = t => chars.get(key(t))?.p || nicks.get(key(t));
const cls = t => base(t)[1] || base(chars.get(key(t))?.c || "")[1];
const color = t => CLASSES[cls(t)]?.[1] || "#d9d9d9";
function isMe(t) {
  const k = key(t); if (!mine) return false;
  if (isToken(t)) return k === "everyone" || k === mine.role || k === "damager" && (mine.role === "melee" || mine.role === "range");
  return person(t) === mine;
}
const cname = t => `<span style="color:${color(t)}">${esc(nm(t))}</span>`;
const nameText = t => isMe(t) ? `<span class="meName">${cname(t)}</span>` : cname(t); // a box behind mine, class color kept
const sorted = ns => [...ns].sort((a, b) => (order.get(key(a)) ?? 9e6) - (order.get(key(b)) ?? 9e6));
const onRoster = (b, n) => b.roster.findIndex(x => key(x) === key(n));
const makeName = (v, c) => { const n = v.replace(/-.*/, "").replace(/[\s|;^~`+=()]/g, ""); return n && `${n}(${CLASSES[c][2]})`; };

/* ------------------------------------------------------------------ spells: names and icons from Wowhead */
const ICONS = "https://wow.zamimg.com/images/wow/icons/large/", known = mem.get("spells", {}), asked = {};
const listed = {}; for (const l of Object.values(CDS)) for (const [id, , , n, ic] of l) listed[id] = [ic, n];
const spellName = id => plan?.spells[id] || known[id]?.[1] || listed[id]?.[1] || (id ? "Spell " + id : "");
const iconUrl = id => ICONS + (known[id]?.[0] || listed[id]?.[0] || "inv_misc_questionmark") + ".jpg";
function spellImg(id, cl = "") {
  if (id > 0 && !known[id]) ask(id);
  return `<img alt="" class="${cl}" data-sp="${+id || 0}" src="${iconUrl(id)}" draggable="false">`;
}
async function ask(id) {
  if (asked[id]) return; asked[id] = 1;
  try {
    const r = await fetch("https://nether.wowhead.com/tooltip/spell/" + id); if (!r.ok) return;
    const j = await r.json(); if (!/^[\w.-]+$/.test(j.icon || "")) return;
    known[id] = [j.icon, String(j.name || "")]; clearTimeout(ask.t); ask.t = setTimeout(() => mem.set("spells", known), 500);
    document.querySelectorAll(`img[data-sp="${id}"]`).forEach(i => { i.src = iconUrl(id); });
  } catch { /* offline: the question mark stays */ }
}
const classImg = c => `<img alt="" src="${ICONS}classicon_${CLASSES[c][0].toLowerCase()}.jpg" draggable="false">`;

/* ------------------------------------------------------------------ times */
const time = t => { const s = Math.floor(Math.abs(t) + .5); return (t < 0 ? "-" : "") + Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0"); };
const parseTime = s => { const m = /^\s*(\d+):(\d+(?:\.\d+)?)\s*$/.exec(s); return m ? +m[1] * 60 + +m[2] : String(s).trim() !== "" && isFinite(s) ? +s : null; };
const parseTimes = s => s.split(/[\s,]+/).map(parseTime).filter(t => t != null && t >= 0).sort((a, b) => a - b);
const phName = p => "P" + p;

// Boss casts come along with the game's export. The ones added by hand are in the plan.
function timeline(b) {
  const ownE = ownB(b).events, by = new Map(), tl = { abilities: [] }; b = b.of || b;
  const add = ph => by.get(ph) || by.set(ph, { ph, len: 50 }).get(ph);
  const times = list(plan.times[b.enc]);
  for (const p of times) Object.assign(add(p.ph), { start: p.at, finish0: p.finish });
  const ability = (spell, name, ph, col, custom) => {
    let a = tl.abilities.find(x => x.spell === spell && x.name === name && x.ph === ph);
    if (!a) tl.abilities.push(a = { spell, name, ph, color: col, custom, casts: [] });
    return a;
  };
  const cast = (a, n, t) => { if (!a.casts.some(c => c.n === n)) a.casts.push({ n, t }); };
  for (const c of plan.casts[b.enc] || []) { const a = ability(c.spell, c.name, c.ph, c.color); a.of = c.of; a.less = c.less; a.dur = c.dur; a.cast = c.cast; for (const x of c.at) cast(a, x.n, x.t); }
  for (const s of b.sections) for (const l of s.lines || []) for (const k of l.links || []) {
    const a = ability(k.spell, k.name, k.ph); if (a.casts.length && k.n === 0) continue;
    k.at.forEach((t, i) => cast(a, k.n || i + 1, t));
  }
  for (const c of b.custom) { const a = ability(c.spell, c.name, c.ph, [.4, .8, .9], c); c.times.forEach((t, i) => cast(a, i + 1, t)); }
  for (const a of tl.abilities) a.casts.sort((x, y) => x.t - y.t);
  const grow = (ph, t) => { const p = add(ph); p.len = Math.max(p.len, t + 10); p.used = true; };
  for (const e of b.events) grow(e.ph, e.t);
  for (const a of tl.abilities) for (const c of a.casts) grow(a.ph, c.t);
  if (!by.size) add(1).used = true;
  const stops = tl.stops = [...by.values()].sort((x, y) => x.ph - y.ph), moved = new Map((b.phases || []).map(m => [m.ph, m.at]));
  stops.forEach((p, i) => {
    const q = stops[i - 1];
    p.at = q ? Math.max(q.at + 1, moved.get(p.ph) ?? p.start ?? q.at + q.len) : 0;
    p.moved = q && moved.has(p.ph);
    if (q) q.ends = p.at - q.at;
  });
  const last = stops.at(-1); last.finish = stops.length > 1 && !last.used && (last.finish0 || !times.length);
  tl.phases = stops.filter(p => !p.finish); tl.total = last.at + (last.finish ? 5 : last.len);
  for (const e of ownE) { const p = stops.find(x => x.ph === e.ph); if (p) tl.total = Math.max(tl.total, p.at + e.t + 10); } // no phase moves because of them
  return tl;
}
const fight = (tl, ph, t) => { const p = tl.stops.find(x => x.ph === ph); return { at: (p?.at || 0) + t, over: p?.ends != null && t >= p.ends }; };
const phaseAt = (tl, t) => { let f = tl.phases[0]; for (const p of tl.phases) if (p.at <= t + .001) f = p; return [f.ph, Math.max(0, t - f.at)]; };
const same = (k, a) => k.spell === a.spell && k.name === a.name && k.ph === a.ph;
function linkTimes(k, tl) { const a = tl.abilities.find(x => same(k, x)); return a ? a.casts.filter(c => !k.n || c.n === k.n).map(c => c.t) : k.at; }
const linkText = (k, tl) => { const t = linkTimes(k, tl); return `${phName(k.ph)} ${k.name}, ${k.n ? `cast ${k.n}${t.length ? " at " + time(t[0]) : ""}` : "every cast"}`; };
function castOf(e, tl) {
  if (e.on === false) return null;
  if (e.on) { const a = tl.abilities.find(x => same(e.on, x)), c = a?.casts.find(x => x.n === e.on.n); return c ? { a, c, picked: true } : null; }
  let best = null, gap = 1.001;
  for (const a of tl.abilities) if (a.ph === e.ph) for (const c of a.casts) { const g = Math.abs(c.t - e.t) + (a.less ? .5 : 0); if (g < gap) { best = { a, c }; gap = g; } }
  return best;
}
// The same rules as in the addon: whole seconds, and a change in one player's row is only for that player.
const second = (tl, t) => { const [ph, at] = phaseAt(tl, Math.max(0, Math.round(t))); return [ph, Math.round(at * 100) / 100]; };
function moveEvent(e, tl, time) {
  const on = e.on; [e.ph, e.t] = second(tl, time); if (!on) return;
  const c = castOf(e, tl), gap = c && c.a.ph === e.ph ? Math.abs(c.c.t - e.t) : Infinity; if (gap <= 5) return;
  delete e.on; if (gap <= 30 && !castOf(e, tl)) e.on = on;
}
function ownEvent(b, e, name) {
  if (e.names.length < 2) return e;
  const own = { ...copy(e), names: [name] }; e.names = e.names.filter(n => key(n) !== key(name)); b.events.splice(b.events.indexOf(e) + 1, 0, own); return own;
}
function switchEvent(b, e, name, on) { if (!e.off === on) return e; e = ownEvent(b, e, name); if (on) delete e.off; else e.off = true; return e; }
const eventsOf = (b, name) => b.events.filter(e => e.names.some(n => key(n) === key(name)));
const cdLen = (id, e) => e?.cd || cdOf[id];
// Reminder options are kept the way NSRT writes them: "TTS:true;dur:5".
const getField = (x, k) => { for (const p of (x || "").split(";")) { const m = /^\s*([A-Za-z]+):(.*)$/.exec(p); if (m && m[1] === k) return m[2]; } };
// Words it reads out, or a sound: enough for a reminder without a spell or text.
// Spells known by name: the plan's, every listed cooldown, and ones looked up before.
function findSpells(q, most = 6) {
  q = String(q || "").trim().toLowerCase(); if (!q) return [];
  const ids = new Set([...Object.keys(plan?.spells || {}), ...Object.keys(listed), ...Object.keys(known)].map(Number)), out = [];
  if (+q > 0) ids.add(Math.floor(+q));
  for (const id of ids) { const n = spellName(id), at = n.toLowerCase().indexOf(q); if (id > 0 && at >= 0) out.push({ id, name: n, start: at === 0 }); }
  return out.sort((a, b) => b.start - a.start || a.name.length - b.name.length || a.id - b.id).slice(0, most);
}
const spellPick = (title, done) => prompt1(title, "", async v => { const id = +v > 0 ? Math.floor(+v) : findSpells(v, 1)[0]?.id; if (!id) return say(`No spell found for "${v}".`, true); if (!known[id] && !listed[id]) await ask(id); done(id); }, "A spell ID (the number in its Wowhead address) or part of its name.", t => findSpells(t).map(s => [`${spellImg(s.id, "ic")} ${esc(s.name)} <span class="dim">${s.id}</span>`, s.id]));
// Northern Sky skips a line with neither text nor spell: a hidden one, or one that only speaks or plays, gets the words read out (or a dot) as an invisible text.
const noteParts = e => e.hide || !e.text && !e.spell ? [e.text || spoken(e.x) || ".", setField(setField(e.x, "DisplayType", "Text"), "colors", "1 1 1 0")] : [e.text, e.x];
const spoken = x => { const t = getField(x, "TTS"); return t && t !== "true" && t !== "false" ? t : ""; };
const remindable = e => e.spell || e.text || spoken(e.x) || getField(e.x, "sound");
const evLabel = e => e.text || spellName(e.spell) || (spoken(e.x) ? `"${spoken(e.x)}"` : getField(e.x, "sound") ? "Sound only" : "Reminder");
function setField(x, k, v) {
  const out = []; let done = false;
  for (const p of (x || "").split(";").filter(Boolean)) { const m = /^\s*([A-Za-z]+):/.exec(p); if (m?.[1] !== k) out.push(p); else if (v && !done) { out.push(k + ":" + v); done = true; } }
  if (v && !done) out.push(k + ":" + v); return out.join(";");
}
// Marks uses of one spell, sorted by time, that come before it is ready.
function markEarly(uses) {
  let left, next;
  for (const u of uses) {
    const e = u.e; u.cd = e.spell && cdLen(e.spell, e); if (!u.cd || u.over || e.off) continue;
    const most = e.ch || 1; left = next == null ? most : Math.min(left, most);
    while (left < most && next <= u.at) { left++; next += u.cd; }
    if (!left) u.early = true; else { if (left === most) next = u.at + u.cd; left--; }
  }
}
// Spells picked for a character on one boss, so their line is there before anything is planned. 0 = text reminders.
const picked = (b, name) => b.rows?.find(r => key(r.name) === key(name))?.spells || [];
function pickSpell(b, name, id, on) {
  change(() => {
    b.rows ||= []; let r = b.rows.find(r => key(r.name) === key(name)); if (!r) b.rows.push(r = { name: nm(name), spells: [] });
    if (on) r.spells.includes(id) || r.spells.push(id); else r.spells = r.spells.filter(x => x !== id);
    b.rows = b.rows.filter(r => r.spells.length); if (!b.rows.length) delete b.rows;
  }, [b]);
}
const makeLink = (a, n) => ({ spell: a.spell, name: a.name, ph: a.ph, n, at: n ? a.casts.filter(c => c.n === n).map(c => c.t) : a.casts.map(c => c.t) });
const hasLink = (l, a, n) => (l.links || []).findIndex(k => same(k, a) && k.n === n);
function toggleLink(l, a, n) {
  const i = hasLink(l, a, n); l.links ||= [];
  if (i >= 0) l.links.splice(i, 1);
  else { l.links = l.links.filter(k => !(same(k, a) && (!k.n || !n))); l.links.push(makeLink(a, n)); }
  if (!l.links.length) delete l.links;
}

/* ------------------------------------------------------------------ menus, prompts, tooltips, dragging */
// Items: "-" | {title} | {html, fn} | {html, sub: () => items} | {html, on: () => bool, fn, radio}
const layer = $("#layer"); let menus = [];
function closeMenus(from = 0) { menus.splice(from).forEach(m => m.remove()); }
function menu(x, y, items, depth = 0, beside) {
  closeMenus(depth); tip();
  const m = document.createElement("div"); m.className = "menu"; m.setAttribute("role", "menu");
  for (const it of items) {
    if (!it) continue;
    const d = document.createElement("div"); m.append(d);
    if (it === "-") { d.className = "sep"; continue; }
    if (it.title != null) { d.className = "tt"; d.innerHTML = it.title; continue; }
    d.innerHTML = it.html; d.setAttribute("role", "menuitem"); if (it.red) d.classList.add("red");
    if (it.on) { d.classList.add("ck"); if (it.radio) d.classList.add("rd"); d.classList.toggle("y", !!it.on()); }
    if (it.sub) {
      d.classList.add("sb");
      const open = () => {
        if (d.classList.contains("open")) return;
        m.querySelectorAll(".open").forEach(o => o.classList.remove("open")); d.classList.add("open");
        const r = d.getBoundingClientRect(); menu(r.right - 2, r.top - 5, it.sub(), depth + 1, r);
      };
      d.onmouseenter = open; d.onclick = open;
    } else {
      d.onmouseenter = () => { closeMenus(depth + 1); m.querySelectorAll(".open").forEach(o => o.classList.remove("open")); };
      d.onclick = () => {
        it.fn?.();
        // Checkboxes stay open, like in the game.
        if (it.on && !it.radio) { if (document.contains(d)) d.classList.toggle("y", !!it.on()); } else closeMenus();
      };
    }
  }
  layer.append(m); menus[depth] = m;
  const w = m.offsetWidth, h = m.offsetHeight;
  if (beside && x + w > innerWidth) x = beside.left - w > 0 ? beside.left - w + 2 : innerWidth - w - 4;
  m.style.left = clamp(x, 2, Math.max(2, innerWidth - w - 4)) + "px"; m.style.top = clamp(y, 2, Math.max(2, innerHeight - h - 4)) + "px";
}
document.addEventListener("pointerdown", e => { if (menus.length && !e.target.closest(".menu")) closeMenus(); }, true);
const B1 = (html, fn) => ({ html, fn }), RED = (html, fn) => ({ html, fn, red: 1 }), SUB = (html, sub) => ({ html, sub }), CHK = (html, on, fn) => ({ html, on, fn }), RAD = (html, on, fn) => ({ html, on, fn, radio: 1 });

function dialog(html, big) {
  const v = document.createElement("div"); v.className = "veil"; v.innerHTML = `<form class="dlg${big ? " big" : ""}">${html}</form>`; layer.append(v);
  const f = v.firstChild, close = () => v.remove();
  v.onpointerdown = e => { if (e.target === v) close(); }; v.onkeydown = e => { e.stopPropagation(); if (e.key === "Escape") close(); };
  f.querySelector("[data-x]")?.addEventListener("click", close);
  return { f, close, $: s => f.querySelector(s) };
}
// suggest(text) -> [[html, value]...]: matches to click, shown while typing.
function prompt1(title, value, done, hint, suggest) {
  const d = dialog(`<h2>${esc(title)}</h2><input autocomplete="off"><p class="dim small">${esc(hint || "")}</p><div class="sugg"></div><div class="bt"><button>OK</button><button type="button" data-x>Cancel</button></div>`), i = d.$("input");
  i.value = value ?? ""; d.f.onsubmit = e => { e.preventDefault(); d.close(); done(i.value.trim()); };
  if (suggest) { const box = d.$(".sugg"); i.oninput = () => { box.innerHTML = suggest(i.value).map(([h, v]) => `<button type="button" data-v="${esc(v)}">${h}</button>`).join(""); }; box.onclick = e => { const b = e.target.closest("[data-v]"); if (b) { d.close(); done(b.dataset.v); } }; } i.focus(); i.select();
}
function textDialog(title, hint, text, action, fn) {
  const d = dialog(`<h2>${esc(title)}</h2><p>${hint}</p><textarea spellcheck="false"></textarea><div class="bt"><button class="go">${esc(action)}</button><button type="button" data-x>Close</button></div>`, true), t = d.$("textarea");
  t.value = text; t.focus(); t.select(); d.f.onsubmit = e => { e.preventDefault(); fn(t.value, d, t); };
}
let tipEl;
function tip(lines, x, y) {
  tipEl?.remove(); tipEl = null; if (!lines || menus.length) return;
  tipEl = document.createElement("div"); tipEl.id = "tip"; tipEl.innerHTML = lines.map(l => `<div>${l}</div>`).join(""); layer.append(tipEl);
  tipEl.style.left = clamp(x - tipEl.offsetWidth / 2, 4, innerWidth - tipEl.offsetWidth - 4) + "px"; tipEl.style.top = (y - tipEl.offsetHeight - 6 < 2 ? y + 28 : y - tipEl.offsetHeight - 6) + "px";
}
let dragged = false;
// move(event) runs once the pointer has moved a little; done(event, moved) at the end.
function drag(e, move, done) {
  const x0 = e.clientX, y0 = e.clientY; let moved = false; dragged = false;
  const mv = ev => { if (ev.pointerId !== e.pointerId) return; if (!moved && Math.hypot(ev.clientX - x0, ev.clientY - y0) < 4) return; moved = dragged = true; tip(); move(ev); };
  const up = ev => {
    if (ev.pointerId !== e.pointerId) return;
    removeEventListener("pointermove", mv); removeEventListener("pointerup", up); removeEventListener("pointercancel", up);
    if (done) done(ev, moved && ev.type === "pointerup"); setTimeout(() => { dragged = false; });
  };
  addEventListener("pointermove", mv); addEventListener("pointerup", up); addEventListener("pointercancel", up);
}
// Drags a label along and calls drop(element under the pointer).
function carry(e, html, drop) {
  let g;
  drag(e, ev => {
    if (!g) { g = document.createElement("div"); g.id = "ghost"; g.innerHTML = html; layer.append(g); }
    g.style.left = ev.clientX + 12 + "px"; g.style.top = ev.clientY - 10 + "px";
  }, (ev, moved) => { g?.remove(); if (moved) drop(document.elementFromPoint(ev.clientX, ev.clientY), ev); });
}
let saidTimer;
function say(text, warn) {
  clearTimeout(saidTimer); const s = $("#status"); if (!s) return;
  s.className = warn ? "warn" : ""; s.textContent = text || (dirty ? "Not saved yet: only you can see your changes" : plan ? "" : "");
  if (!text && dirty) s.className = "warn";
  if (text) saidTimer = setTimeout(() => say(""), warn ? 12000 : 5000);
}

/* ------------------------------------------------------------------ shared menus */
const playersSub = pick => ROLES.flatMap(([r, label]) => {
  const ps = plan.data.players.filter(p => (p.role || "range") === r && p.chars.length);
  return ps.length ? [{ title: label }, ...ps.map(p => p.chars.length === 1 ? B1(cname(p.chars[0]), () => pick(p.chars[0])) : SUB(esc(personName(p)), () => p.chars.map(c => B1(cname(c), () => pick(c)))))] : [];
});
const assignSub = (b, pick, tokens) => [...sorted(b.roster).map(n => B1(cname(n), () => pick(n))), ...(tokens ? ["-", ...TOKENS.map(t => B1(t, () => pick(t)))] : []), "-", SUB("Not on this boss", () => playersSub(pick))];
function castSub(tl, pick, on, extra) {
  if (!tl.abilities.length) return [{ title: "No casts here yet." }, { title: "Link one in the game, or add it with + Boss cast." }];
  const spells = ph => tl.abilities.filter(a => a.ph === ph).map(a => SUB(`${spellImg(a.spell, "ic")} ${esc(a.name)}`, () => {
    const it = (t, n) => on ? CHK(t, () => on(a, n), () => pick(a, n)) : B1(t, () => pick(a, n));
    return [...(extra ? extra(a) : []), it("Every cast", 0), ...a.casts.map(c => it(`Cast ${c.n} at ${time(c.t)}`, c.n))];
  }));
  const phs = tl.phases.filter(p => tl.abilities.some(a => a.ph === p.ph));
  return phs.length > 1 ? phs.map(p => SUB(phName(p.ph), () => spells(p.ph))) : spells(phs[0].ph);
}
const newId = b => (b.nextId = (b.nextId || 0) + 1);
const newLine = (b, label) => ({ id: newId(b), ...(label ? { label } : {}), names: [] });
function newSection(b, type, title, phase) {
  const s = { id: newId(b), type, title, phase: phase || "" };
  if (type === "diagram") s.pic = { bg: "dark", h: 600, objs: [] }; else if (type === "link") s.value = ""; else s.lines = [newLine(b)];
  return s;
}
// The headings on the Assignments tab, in order. "" is for boxes outside any segment. The same as ns.Segments in the addon.
function segments(b) { return [...new Set([...(b.segments || []), ...b.sections.map(s => s.phase)])].filter(n => n || b.sections.some(s => !s.phase)); }
const segTitle = n => n || "Whole fight", SEGHINT = "For example P1, Intermission or Downstairs group.", segName = v => v.replace(/[|\x00-\x1f]/g, "").trim().slice(0, 40);
const newSegment = (b, after, done) => prompt1("Segment name", "", v => {
  const n = segName(v); if (!n) return;
  if (!segments(b).includes(n)) change(() => { b.segments ||= []; const i = after == null ? -1 : b.segments.indexOf(after); b.segments.splice(i < 0 ? b.segments.length : i + 1, 0, n); }, [b]);
  done?.(n);
}, SEGHINT);
// Asks which segment a new box goes in, when there is a choice.
const segPick = (b, text, done) => { const ss = segments(b); return ss.length < 2 ? B1(text, () => done(ss[0] || "")) : SUB(text, () => [...ss.map(n => B1(esc(segTitle(n)), () => done(n))), "-", B1("New segment", () => newSegment(b, null, done))]); };
function segmentMenu(b, n) {
  const ss = segments(b), at = ss.indexOf(n), own = b.sections.filter(s => s.phase === n).length, c = fn => change(fn, [b]); if (at < 0) return null;
  const move = by => c(() => { const i = b.segments.indexOf(n); b.segments.splice(i + by, 0, b.segments.splice(i, 1)[0]); });
  const remove = to => c(() => { b.sections = to == null ? b.sections.filter(s => s.phase !== n) : b.sections.map(s => { if (s.phase === n) s.phase = to; return s; }); b.segments = b.segments.filter(x => x !== n); if (b.starts) { delete b.starts[n]; if (!Object.keys(b.starts).length) delete b.starts; } });
  return [{ title: esc(segTitle(n)) },
    B1("Rename", () => prompt1("Segment name", n, v => { v = segName(v); if (!v || v === n) return; c(() => { b.segments = b.segments.includes(v) ? b.segments.filter(x => x !== n) : b.segments.map(x => x === n ? v : x); b.sections.forEach(s => { if (s.phase === n) s.phase = v; }); if (b.starts && n in b.starts) { b.starts[v] ??= b.starts[n]; delete b.starts[n]; } }); }, SEGHINT)),
    at > 0 && B1("Move up", () => move(-1)), at < ss.length - 1 && B1("Move down", () => move(1)), B1("New segment below", () => newSegment(b, n)),
    // Only where Northern Sky has no phases to go by.
    n && timeline(b).phases.length < 2 && B1("Starts at" + (b.starts?.[n] != null ? ` <span class="dim">${time(b.starts[n])}</span>` : ""), () => prompt1(n + " starts at", b.starts?.[n] != null ? time(b.starts[n]) : "", v => { const t = parseTime(v); if (v && t == null) return; c(() => { b.starts ||= {}; if (t == null) delete b.starts[n]; else b.starts[n] = clamp(t, 0, 7200); if (!Object.keys(b.starts).length) delete b.starts; }); }, "Fight time, for example 2:45. My jobs in the game uses it to show only the current phase in a fight. Empty = no time.")), "-",
    own ? SUB(`<span style="color:#ff6060">Remove segment</span>`, () => [...ss.filter(x => x !== n).map(x => B1("Move its boxes to " + esc(segTitle(x)), () => remove(x))), n && !ss.includes("") && B1("Keep its boxes without a segment", () => remove("")), RED(`Delete its ${own} ${own === 1 ? "box" : "boxes"} too`, () => remove())]) : RED("Remove segment", () => remove())];
}
const addName = (s, l, n, at) => { if (s.type !== "kicks" && l.names.some(x => key(x) === key(n))) return; l.names.splice(at ?? l.names.length, 0, n); };
function copySections(from, b, at) {
  const ids = {}, rows = {}, same = b.sections.includes(from[0]);
  const out = from.map(s => { const c = copy(s); c.id = ids[s.id] = newId(b); if (from.length === 1) delete c.lay; for (const l of c.lines || []) { const old = l.id; l.id = rows[old] = newId(b); } return c; });
  for (const c of out) for (const o of c.pic?.objs || []) if (o.k === "row" && rows[o.line]) { o.sec = ids[o.sec]; o.line = rows[o.line]; }
  // What they follow stays the same when only they are copied on the same boss. On another one it ends.
  const fol = f => rows[f.line] ? { ...f, sec: ids[f.sec], line: rows[f.line] } : same ? f : null;
  for (const c of out) { for (const l of c.lines || []) if (l.fol) { l.fol = l.fol.map(fol).filter(Boolean); if (!l.fol.length) delete l.fol; } for (const o of c.pic?.objs || []) if (o.fol && !(o.fol = fol(o.fol))) delete o.fol; }
  b.sections.splice(at ?? b.sections.length, 0, ...out);
}
const find = (b, s, l) => { const S = b.sections.find(x => x.id === +s); return { s: S, l: S?.lines?.find(x => x.id === +l) }; };
const pickRow = (s, l) => { sel = { enc, group, s: s.id, l: l.id }; };
// A hidden box (s.hide) is not on the page. While editing it is only its title, until it is opened (just here, until the page is closed).
const opened = new Set(), openKey = s => [group, enc, s.id].join(":"), closed = s => !!s.hide && !opened.has(openKey(s));
const selRow = b => { const f = sel && sel.enc === enc && sel.group === group ? find(b, sel.s, sel.l) : {}; return f.s && closed(f.s) ? {} : f; };

function newFromCast(b, a, mode, segment) {
  change(() => {
    const s = newSection(b, "names", a.name + (mode > 0 ? " " + mode : ""), segment);
    if (mode === "each") s.lines = a.casts.map(c => ({ ...newLine(b, String(c.n)), links: [makeLink(a, c.n)] })); else s.lines[0].links = [makeLink(a, mode)];
    b.sections.push(s); pickRow(s, s.lines[0]);
  });
}
function rowMenu(b, s, l) {
  const tl = timeline(b), i = s.lines.indexOf(l), c = fn => change(fn, [b]);
  return [{ title: esc(s.title + (l.label ? ": " + l.label : "")) },
    l.links && B1("Options", () => cooldownOptions(b, l, "", s)),
    B1(l.note ? "Change note" : "Add note", () => prompt1("Note for this row", l.note, v => c(() => { v ? l.note = v : delete l.note; }), "Shown under the names and in those players' jobs.")),
    SUB("Link to a spell", () => castSub(tl, (a, n) => c(() => toggleLink(l, a, n)), (a, n) => hasLink(l, a, n) >= 0)),
    ...(l.links ? [
      SUB("Remove link", () => l.links.map((k, j) => B1(`${spellImg(k.spell, "ic")} ${esc(linkText(k, tl))}`, () => c(() => { l.links.splice(j, 1); if (!l.links.length) delete l.links; })))),
      CHK("Remind these players in the note", () => !l.mute, () => c(() => { l.mute ? delete l.mute : l.mute = true; })),
    ] : []),
    CHK("Show in Your jobs", () => l.job === true, () => c(() => { l.job ? delete l.job : l.job = true; })), "-",
    B1(l.label ? "Rename row" : "Name this row", () => prompt1("Row name", l.label, v => c(() => { v ? l.label = v : delete l.label; }))),
    i > 0 && B1("Move up", () => c(() => s.lines.splice(i - 1, 0, s.lines.splice(i, 1)[0]))), i < s.lines.length - 1 && B1("Move down", () => c(() => s.lines.splice(i + 1, 0, s.lines.splice(i, 1)[0]))),
    B1("Duplicate row", () => c(() => s.lines.splice(i + 1, 0, { ...copy(l), id: newId(b) }))), l.fol?.some(f => !f.name) && B1("Stop following empty places", () => c(() => { l.fol = l.fol.filter(f => f.name); if (!l.fol.length) delete l.fol; })), l.names.length > 0 && B1("Clear players", () => c(() => { l.names = []; })), RED("Delete row", () => c(() => s.lines.splice(i, 1)))];
}
function chipMenu(b, s, l, i) {
  const n = l.names[i], now = followOf(l, i);
  return [{ title: cname(n) }, SUB(now ? "Follows " + esc(placeText(b, now)) : "Follow", () => followSub(b, n, now, l, to => change(() => setFollow(l, i, to)))), B1("Remove from this row", () => change(() => l.names.splice(i, 1))), "-", ...rowMenu(b, s, l)];
}
function boxMenu(b, s) {
  const c = fn => change(fn, [b]), tl = timeline(b), all = () => s.lines.length > 0 && s.lines.every(l => l.job);
  const move = step => { const from = b.sections.indexOf(s); let to = from + step; while (b.sections[to] && b.sections[to].phase !== s.phase) to += step; if (b.sections[to]) c(() => b.sections.splice(to, 0, b.sections.splice(from, 1)[0])); };
  return [{ title: esc(s.title) }, B1("Rename", () => prompt1("Box title", s.title, v => v && c(() => { s.title = v; }))),
    CHK(s.lines ? "Hide this box (it stays in the note)" : "Hide this box", () => s.hide === true, () => { opened.delete(openKey(s)); c(() => { s.hide ? delete s.hide : s.hide = true; }); if (s.hide && !edit) say(`"${s.title}" is hidden. Press Edit to see its title and bring it back.`); }),
    SUB("Segment", () => [...segments(b).filter(Boolean).map(p => RAD(esc(p), () => s.phase === p, () => c(() => { s.phase = p; }))), RAD("None", () => !s.phase, () => c(() => { s.phase = ""; })), B1("New segment", () => newSegment(b, s.phase, n => c(() => { s.phase = n; })))]),
    ...(s.lines ? [B1("Add row", () => c(() => s.lines.push(newLine(b)))), CHK("Show all rows in Your jobs", all, () => { const on = !all(); c(() => s.lines.forEach(l => { on ? l.job = true : delete l.job; })); }),
      SUB("Everyone here follows", () => followAllSub(b, s.lines.flatMap(l => l.names.map((name, i) => ({ name, set: to => setFollow(l, i, to) }))), l => s.lines.some(m => leadsTo(b, l, m)), c)),
      SUB("Type", () => TYPES.map(([k, t]) => RAD(t, () => s.type === k, () => c(() => { s.type = k; })))),
      SUB("Link all rows to a spell", () => castSub(tl, (a, n) => c(() => s.lines.forEach(l => { if (hasLink(l, a, n) < 0) toggleLink(l, a, n); })), null, a => [B1("In order: row 1 = cast 1, row 2 = cast 2", () => c(() => s.lines.forEach((l, i) => { if (a.casts.some(x => x.n === i + 1) && hasLink(l, a, i + 1) < 0) toggleLink(l, a, i + 1); })))]))]
      : s.pic ? [B1("Open diagram", () => openDiagram(s.id))] : [B1("Change link", () => prompt1("Web link", s.value, v => c(() => { s.value = v; })))]), "-",
    ...(s.lay ? [B1("Reset the layout of this segment", () => c(() => b.sections.forEach(x => { if (x.phase === s.phase) delete x.lay; })))] : [B1("Move earlier", () => move(-1)), B1("Move later", () => move(1))]),
    B1("Duplicate", () => c(() => copySections([s], b, b.sections.indexOf(s) + 1))),
    ...plan.data.groups.map((g, i) => i !== group - 1 && B(enc, g) && B1("Copy to " + esc(g.name), () => { change(() => copySections([s], B(enc, g)), [B(enc, g)]); say(`Copied "${s.title}" to ${g.name}.`); })),
    RED("Delete box", () => c(() => b.sections.splice(b.sections.indexOf(s), 1)))];
}
function newBoxMenu(b, phase) {
  const into = phase ?? segments(b).at(-1) ?? "", open = () => { delete folded[b.enc + ":" + into]; mem.set("folded", folded); };
  const add = (type, title, then) => { let s; open(); change(() => { s = newSection(b, type, title, into); b.sections.push(s); if (s.lines) pickRow(s, s.lines[0]); then?.(s); }, [b]); return s; };
  return [SUB("From a boss spell", () => castSub(timeline(b), (a, n) => { open(); newFromCast(b, a, n, into); }, null, a => a.casts.length > 1 ? [B1("One row for each cast", () => { open(); newFromCast(b, a, "each", into); })] : [])),
    B1("Empty box", () => prompt1("Title", "", v => v && add("names", v))), B1("Kick order", () => prompt1("Title", "Kick order", v => v && add("kicks", v))),
    B1("Diagram", () => prompt1("Diagram title", "Positions", v => {
      if (!v) return;
      const room = Object.keys(ART).filter(k => ART[k].enc === b.enc && ART[k].room).sort((x, y) => ART[x].label.localeCompare(ART[y].label))[0];
      edit = true; openDiagram(add("diagram", v, s => { if (room) { s.pic.bg = room; s.pic.h = Math.round(1000 * ART[room].h / ART[room].w); } }).id);
    })), B1("Web link", () => prompt1("Web link", "https://", v => v && add("link", "Link", s => { s.value = v; })))];
}
// Everybody with a place in a box or a diagram on this boss. Places that follow another one aren't counted, they come along.
function jobHolders(b) {
  const by = new Map(), add = t => {
    if (isToken(t)) return; const p = person(t), n = p && !chars.has(key(t)) ? p.chars.find(c => onRoster(b, c) >= 0) || p.chars[0] || t : t, k = key(n);
    if (!by.has(k)) by.set(k, { name: n, n: 0, on: onRoster(b, n) >= 0 }); by.get(k).n++;
  };
  for (const s of b.sections) { for (const l of s.lines || []) l.names.forEach((n, i) => { if (!followOf(l, i)) add(n); }); for (const o of s.pic?.objs || []) if (o.k === "player" && o.text && !o.fol) add(o.text); }
  return by;
}
// "Take over from" and "Trade assignments with": only the jobs move, the roster stays as it is.
function jobsSub(b, name) {
  const by = jobHolders(b), me1 = by.get(key(name)), all = sorted([...by.values()].map(h => h.name)).map(n => by.get(key(n))).filter(h => h !== me1), label = (n, c) => `${cname(n)} <span class="dim">${c} ${c === 1 ? "place" : "places"}</span>`;
  const take = (from, bs) => { change(() => bs.forEach(x => swapOnBoss(x, from, name, "take")), bs); say(`${nm(name)} took over ${nm(from)}'s assignments on ${bs.length === 1 ? bs[0].name : bs.length + " bosses"}.`); };
  const part = (t, l) => l.length ? [{ title: t }, ...l.map(h => {
    const bs = G().bosses.filter(x => !x.gone && onRoster(x, name) >= 0 && (h.on || onRoster(x, h.name) < 0) && jobHolders(x).has(key(h.name)));
    return bs.length > 1 ? SUB(label(h.name, h.n), () => [B1("On " + esc(b.name), () => take(h.name, [b])), B1(`On all ${bs.length} bosses with both`, () => take(h.name, bs))]) : B1(label(h.name, h.n), () => take(h.name, [b]));
  })] : [];
  const others = sorted(b.roster).filter(o => key(o) !== key(name) && (me1 || by.has(key(o))));
  return [!me1 && all.length > 0 && SUB("Take over from", () => [...part("No longer on this boss", all.filter(h => !h.on)), ...part("On this boss", all.filter(h => h.on))]),
    others.length > 0 && SUB("Trade assignments with", () => others.map(o => B1(label(o, by.get(key(o))?.n || 0), () => { change(() => swapOnBoss(b, o, name, "trade")); say(`${nm(name)} and ${nm(o)} traded assignments on ${b.name}.`); })))];
}
// how: "take" (inn gets out's jobs on top of their own) or "trade" (both ways) leave the roster as it is.
function swapOnBoss(b, out, inn, how) {
  const ok = key(out), ik = key(inn); if (ok === ik) return 0;
  const trade = how === "trade" || !how && onRoster(b, out) >= 0 && onRoster(b, inn) >= 0, op = person(out), ip = person(inn); let n = 0;
  const is = (t, k, p) => key(t) === k || p?.nick && key(t) === p.nick.toLowerCase() && !chars.has(key(t));
  const conv = t => { const to = is(t, ok, op) ? inn : trade && is(t, ik, ip) ? out : null; if (!to) return t; n++; return base(t)[1] ? to : nm(to); };
  for (const s of b.sections) { for (const l of s.lines || []) { l.names = l.names.map(conv); const k = n; for (const f of l.fol || []) if (f.name) f.name = conv(f.name); n = k; } for (const o of s.pic?.objs || []) if (o.k === "player" && o.text) o.text = conv(o.text); }
  if (!trade && !how) { b.roster = b.roster.map(x => key(x) === ok ? (n++, inn) : x); if (b.subs) { const { g, at } = groupSpots(b)(out); setSpot(b, out); setSpot(b, inn, g, at); } }
  return n;
}
function swapDialog(out) {
  let inn = null; const b = B();
  const d = dialog(`<h2>Swap a player</h2><p>The new player takes every job, the roster spot and diagram spots. If both are already on the boss, they trade. Timeline cooldowns stay with the character they were made for.</p><div class="two"><div>Out<br><button type="button" data-o style="width:100%">${cname(out)}</button></div><div>In<br><button type="button" data-i style="width:100%">Choose</button></div></div><div class="bt"><button class="go" type="button" data-1>On ${esc(b.name)}</button><button type="button" data-2>On every boss</button><button type="button" data-x>Cancel</button></div>`);
  const at = (el, pick) => e => { const r = el.getBoundingClientRect(); menu(r.left, r.bottom, pick); };
  d.$("[data-o]").onclick = e => at(e.target.closest("button"), assignSub(b, n => { out = n; d.$("[data-o]").innerHTML = cname(n); }))();
  d.$("[data-i]").onclick = e => at(e.target.closest("button"), assignSub(b, n => { inn = n; d.$("[data-i]").innerHTML = cname(n); }))();
  const go = bs => { if (!inn) return; d.close(); let n = 0; change(() => bs.forEach(x => { n += swapOnBoss(x, out, inn); }), bs); say(`${nm(inn)} took ${n} spot(s) from ${nm(out)}.`); };
  d.$("[data-1]").onclick = () => go([b]); d.$("[data-2]").onclick = () => go(G().bosses.filter(x => !x.gone));
}

/* ------------------------------------------------------------------ frame */
// The bar along the top: the name, the version and every button.
function bar(buttons) {
  let el = $("#bar"); if (!el) { el = document.createElement("div"); el.id = "bar"; $("#app").prepend(el); }
  el.innerHTML = `<b class="brand">GN Assignments <span class="dim">${VERSION}</span></b><div class="btns">${buttons}<button data-a="theme" title="Switches between the classic slate colors and the GN logo's indigo and violet. Only in this browser.">${mem.get("theme") === "gn" ? "Classic colors" : "GN colors"}</button></div>`;
}
function render() {
  tip(); document.body.classList.toggle("gn", mem.get("theme") === "gn");
  document.body.classList.toggle("arr", edit); document.body.classList.toggle("ed", edit || canSave());
  if (!plan) {
    bar(`<button data-a="paste">Import</button>`); $("#side").innerHTML = $("#head").innerHTML = ""; $("#foot").innerHTML = `<span id="status"></span>`;
    $("#main").innerHTML = `<div class="start"><h1>No plan here yet</h1><span>In WoW type /gna, choose More, then Export and press Ctrl+C.</span><div><button class="go" data-a="paste">Import</button></div></div>`; return;
  }
  if (!G()) group = 1;
  index(); pickOwn();
  if (!B()) { const bs = seasonBosses(1); enc = (bs.find(b => b.sections.length) || bs[0] || G().bosses.find(b => !b.gone))?.enc; }
  const b = B(), s = season(), keep = document.querySelector("#bosses")?.scrollLeft;
  $("#side").innerHTML = `<button data-a="group">${esc(G().name)} &#9662;</button><div id="bosses">${seasonBosses(s, G(), true).map(x => `<button data-a="boss" data-m="boss" data-enc="${+x.enc}" class="${x.enc === enc ? "on" : ""}${x.sections.length ? "" : " none"}">${esc(x.name)}</button>`).join("")}</div>
<div class="season"><button data-a="season" data-by="-1" class="${SEASONS[s - 2] ? "" : "off"}" aria-label="Season before">&lt;</button><button class="name" data-m="season" data-a="none">${SEASONS[s - 1][0]}</button><button data-a="season" data-by="1" class="${SEASONS[s] ? "" : "off"}" aria-label="Next season">&gt;</button></div>`;
  if (keep) $("#bosses").scrollLeft = keep;
  $("#head").innerHTML = `<h1>${b ? esc(b.name) : "No bosses"} <span class="dim">${esc(G().name)}</span></h1><div class="tabs">${[["boss", "Assignments"], ["timeline", "Timeline"], ["roster", "Roster"], ["players", "Players"]].map(([k, n]) => `<button data-a="tab" data-tab="${k}" class="${tab === k ? "on" : ""}">${n}</button>`).join("")}</div>`;
  bar(`${dirty ? `<button class="go" data-a="save">Save for everyone</button><button data-a="discard">Discard</button>` : ""}${B() ? `<button data-a="note">Export note</button>` : ""}<button data-a="copy">Export</button><button data-a="paste">Import</button><label>I am <select id="me" aria-label="I am"><option value="">nobody</option>${plan.data.players.map(personName).sort((x, y) => x.localeCompare(y)).map(n => `<option${n === me ? " selected" : ""}>${esc(n)}</option>`).join("")}</select></label>${undo.length ? `<button data-a="undo">Undo</button>` : ""}<button data-a="edit" class="${edit ? "on" : ""}">${edit ? "Editing" : "Edit"}</button>`);
  $("#foot").innerHTML = `<span id="status"></span>`;
  say("");
  const scroll = $(".page")?.scrollTop, side = $(".rost .l")?.scrollTop, where = enc + tab + group;
  if (!b) $("#main").innerHTML = ""; else ({ boss: bossPage, timeline: timePage, roster: rosterPage, players: playersPage })[tab](b);
  if (render.at === where) { if ($(".page")) $(".page").scrollTop = scroll || 0; if ($(".rost .l")) $(".rost .l").scrollTop = side || 0; }
  render.at = where;
  drawDiagram();
  try { history.replaceState(null, "", `#g${group}-${enc}${tab === "boss" ? "" : "-" + tab}`); } catch {}
}
const foldBtn = k => `<button class="fold" data-a="fold" data-k="${esc(k)}" title="Minimize or open, only for you">${folded[k] ? "+" : "-"}</button>`;

/* ------------------------------------------------------------------ roster panel */
// Raid groups: 4 in Mythic (20 players), 6 in Heroic (30). Whoever was given a group stands there, the others fill
// the free places in role order. The last list is whoever doesn't fit. The game sorts the raid the same way.
const maxGroups = () => plan.data.difficulty === "Heroic" ? 6 : 4;
// Each boss has its own (b.subs: { n, g, at }). Without it: the ones in the player list, the same everywhere before 3.0.2.
const who1 = n => person(n) || key(n);
function groupSpots(b) {
  if (!b?.subs) return n => { const p = person(n); return p?.sub ? { g: p.sub, at: p.at } : {}; };
  const m = new Map(b.subs.map(e => [who1(e.n), e])); return n => m.get(who1(n)) || {};
}
const ownSpots = b => b.subs ? copy(b.subs) : plan.data.players.filter(p => p.sub && p.chars[0]).map(p => ({ n: p.chars[0], g: p.sub, ...(p.at ? { at: p.at } : {}) }));
function setSpot(b, n, g, at) { b.subs = ownSpots(b).filter(e => who1(e.n) !== who1(n)); if (g) b.subs.push({ n, g, ...(at ? { at } : {}) }); }
function raidGroups(names, b) {
  const spot = groupSpots(b), max = maxGroups(), groups = Array.from({ length: max + 1 }, () => []), rest = [], where = new Map();
  for (const n of sorted(names)) { const g = spot(n).g; g && g <= max && groups[g - 1].length < 5 ? groups[g - 1].push(n) : rest.push(n); }
  let i = 0; for (const n of rest) { while (i < max && groups[i].length >= 5) i++; groups[i].push(n); }
  groups.forEach((l, i) => {
    l.forEach(n => where.set(key(n), i + 1)); l = groups[i] = sorted(l); if (i === max) return;
    // Places in a group work the same way: the ones given, then role order.
    const place = [], free = []; for (const n of l) { const at = spot(n).at; at && !place[at - 1] ? place[at - 1] = n : free.push(n); }
    groups[i] = [0, 1, 2, 3, 4].map(k => place[k] || free.shift()).filter(Boolean);
  });
  return { groups, where };
}
function moveToGroup(b, n, g, other) {
  const max = maxGroups(), { groups, where } = raidGroups(b.roster, b), from = where.get(key(n));
  if (!from || other === n || from === g && (!other || g > max) || !other && (g > max || groups[g - 1].length >= 5)) return;
  const place = new Map(groups.flatMap(l => l.map((who, i) => [who, i + 1])));
  const spot = groupSpots(b);
  change(() => {
    const set = (who, sub, at) => setSpot(b, who, sub <= max ? sub : 0, at || spot(who).at && place.get(who));
    // Places given earlier, maybe for another roster, become the ones on screen.
    for (const i of new Set([from, g])) if (i <= max) for (const who of groups[i - 1]) { const s = spot(who); if (s.at) setSpot(b, who, s.g, place.get(who)); }
    // A trade leaves the others where they are by itself. Anything else would let them move up.
    if (!other || from > max || g > max) groups.slice(0, max).forEach((l, i) => l.forEach(who => set(who, i + 1)));
    const to = other ? place.get(other) : groups[g - 1].length + 1; set(n, g, to); if (other) set(other, from, place.get(n));
  }, [b]);
}
function raidGroupSub(b, p) {
  const max = maxGroups(), { groups, where } = raidGroups(b?.roster || [], b), now = p.chars.map(c => where.get(key(c))).find(Boolean), c = p.chars[0], given = () => groupSpots(b)(c).g;
  if (!b || !c) return false;
  return SUB("Raid group on " + esc(b.name) + (now && now <= max ? ` <span class="dim">${now}</span>` : ""), () => [...groups.slice(0, max).map((l, i) => RAD(`Group ${i + 1}${l.length ? ` <span class="dim">${l.length} of 5 on this boss</span>` : ""}`, () => given() === i + 1, () => change(() => setSpot(b, c, i + 1), [b]))), RAD("Automatic", () => !given() || given() > max, () => change(() => setSpot(b, c), [b]))]);
}
function rosterPanel(b, tokens) {
  const jobs = new Map(); for (const s of b.sections) for (const l of s.lines || []) for (const k of new Set(l.names.map(key))) jobs.set(k, (jobs.get(k) || 0) + 1);
  const on = new Set(tokens && edit ? (selRow(b).l?.names || []).map(key) : []), by = mem.get("bygroup"); let last;
  const item = (n, gap) => `<div class="rp${on.has(key(n)) ? " on" : ""}${gap ? " gap" : ""}" data-a="pick" data-m="rp" data-n="${esc(n)}">${cname(n)}${isToken(n) ? "" : jobs.get(key(n)) ? `<i>${jobs.get(key(n))}</i>` : `<i class="no">no job</i>`}</div>`;
  return `<div class="rost"><div class="gold">Roster (${b.roster.length})<button data-a="bygroup" title="Lists the players by role or by raid group.">${by ? "By group" : "By role"}</button></div><div class="l">${by ? raidGroups(b.roster, b).groups.map((ns, i) => i < maxGroups() || ns.length ? `<div class="grp" data-g="${i + 1}"><div class="gh">${i < maxGroups() ? "Group " + (i + 1) : `<span style="color:#ff6060">More than ${maxGroups() * 5} players</span>`}</div>${ns.map(n => item(n)).join("")}${edit && i < maxGroups() && ns.length < 5 ? `<div class="rp free">${5 - ns.length} free</div>` : ""}</div>` : "").join("") : sorted(b.roster).map(n => { const r = Math.floor((order.get(key(n)) ?? 9e6) / 1000), g = last != null && r !== last; last = r; return item(n, g); }).join("")}${tokens ? TOKENS.map((t, i) => item(t, !i)).join("") : ""}</div>${edit ? `<div class="b"><button data-a="addto">+ Player</button><button data-a="copyroster">Copy to...</button></div>` : ""}</div>`;
}

/* ------------------------------------------------------------------ Assignments tab */
function jobsHtml(b) {
  const tl = timeline(b), out = []; let ph = null;
  for (const s of segments(b).flatMap(n => b.sections.filter(s => s.phase === n))) for (const l of s.lines || []) {
    if (!l.job || !l.names.some(isMe)) continue;
    if (s.phase !== (ph || "")) { ph = s.phase; out.push(`<span class="gold">${esc(segTitle(ph))}</span>`); }
    const slots = l.names.map((n, i) => isMe(n) ? i + 1 : 0).filter(Boolean), others = l.names.filter(n => !isMe(n));
    out.push(`  <span style="color:var(--me)">${esc(s.title)}</span>${l.label ? ": " + esc(l.label) : ""}${s.type === "kicks" && l.names.length > 1 ? ` - kick ${slots.join(", ")} of ${l.names.length}` : ""}${others.length && others.length <= 4 ? ` <span class="dim">with ${others.map(n => esc(nm(n))).join(", ")}</span>` : ""}`);
    if (l.note) out.push(`      <span class="note">${esc(l.note)}</span>`);
    for (const k of l.links || []) out.push(`      ${spellImg(k.spell, "ic")} <span class="lk">${esc(linkText(k, tl))}</span>`);
  }
  for (const e of [...b.events, ...ownB(b).events]) if (e.job && !e.off && e.names.some(isMe)) out.push(`  <span class="lk">${phName(e.ph)} ${time(e.t)}</span> ${e.spell ? spellImg(e.spell, "ic") : ""} ${esc(e.text || spellName(e.spell))}`);
  return out;
}
function checkHtml(b) {
  if (!b.roster.length) return [];
  const on = new Map(b.roster.map(n => [person(n), n])), has = new Set(b.roster.map(key)), miss = new Map(), wrong = new Map();
  for (const s of b.sections) for (const l of s.lines || []) for (const n of l.names) {
    const k = key(n), p = person(n); if (isToken(n) || has.has(k)) continue;
    const c = p && on.get(p); if (!c) { const w = miss.get(nm(n)) || new Map(); w.set(s, [...(w.get(s) || []), l.label || ""]); miss.set(nm(n), w); } else if (chars.has(k) && p.nick?.toLowerCase() !== k) wrong.set(nm(n), nm(c));
  }
  return [miss.size ? `<span style="color:#ff6060">Assigned but not on this boss's roster:</span> ${[...miss].map(([x, m]) => { const w = [...m].map(([s, ls]) => ls.length === 1 && ls[0] && ls[0].length <= 14 ? `${s.title}: ${ls[0]}` : s.title); return `${esc(x)} <span class="dim">(${esc(w.length > 3 ? w.slice(0, 3).join(", ") + `, ${w.length - 3} more` : w.join(", "))})</span>`; }).join(", ")}` : "", wrong.size ? `<span style="color:#ffb040">Assigned on a different character:</span> ${esc([...wrong].map(([x, y]) => `${x} (roster has ${y})`).join(", "))}` : "",
    ...(() => { const ni = noImmunity(b); return ni.length ? [`<span style="color:#ff6060">On an immunity but their class has none:</span> ${ni.map(([n, w]) => `${cname(n)} <span class="dim">(${esc(w)})</span>`).join(", ")}`] : []; })()].filter(Boolean);
}
function boxHtml(b, s, tl) {
  const shut = closed(s), mark = [s.hide && "hidden", TYPE_MARK[s.type]].filter(Boolean).join(", ");
  const head = `<div class="bh" data-d="box" data-m="box"><span class="ttl">${esc(s.title)}</span>${edit && mark ? `<span class="mark">${mark}</span>` : ""}${edit && s.lines && !shut ? `<button data-a="addrow">+ Row</button>` : ""}${s.hide ? `<button data-a="peek" title="This box is hidden: raiders don't see it, and it stays in the note. Right-click its title to change that.">${shut ? "Show" : "Fold"}</button>` : ""}</div>`;
  let body = "";
  if (shut) return `<div class="card shut" data-s="${+s.id}">${head}</div>`;
  if (s.pic) body = `<div class="pic" data-a="open" data-m="box" style="aspect-ratio:1000/${num(s.pic.h, 600)}">${picture(b, s)}</div>`;
  else if (!s.lines) body = `<div class="row">${/^https?:\/\//.test(s.value || "") ? `<a href="${esc(s.value)}" target="_blank" rel="noopener noreferrer">${esc(s.value)}</a>` : esc(s.value)}</div>`;
  else body = s.lines.map(l => {
    const f = selRow(b), ex = [];
    if (l.note) ex.push(`<span class="note">${esc(l.note)}</span>`);
    // One icon per spell, however many of its casts are linked. Hover it for the casts.
    const by = new Map(); for (const k of l.links || []) by.set(k.spell, [...by.get(k.spell) || [], linkText(k, tl)]);
    const icons = [...by].map(([sp, t]) => `<span class="sp${l.mute ? " off" : ""}" title="${esc(t.join("\n") + (l.mute ? "\nNo reminder" : ""))}">${spellImg(sp, "ic")}</span>`).join("");
    return `<div class="row${l.job ? " job" : ""}${edit && f.l === l ? " sel" : ""}" data-a="row" data-m="row" data-l="${+l.id}"><div class="nm">${l.label ? `<span class="lb">${esc(l.label)}</span>` : ""}<span class="chips">${l.names.map((n, i) => `<span class="chip" data-a="row" data-m="chip" data-d="chip" data-i="${i}">${edit && followOf(l, i) ? `<span class="fw">&raquo;</span>` : ""}${nameText(n)}</span>`).join("") || `<span class="none1">${edit ? "Nobody yet" : ""}</span>`}${icons}</span></div>${ex.length ? `<div class="ex">${ex.join("<br>")}</div>` : ""}</div>`;
  }).join("");
  return `<div class="card" data-s="${+s.id}">${head}${body}${edit ? `<div class="grip" data-d="size"></div>` : ""}</div>`;
}
let placed = new Map(), held = null, heights = new Map(), lastPhase, unit = 1, K = 1; // where boxes are, in the addon's own pixels
function bossPage(b) {
  const tl = timeline(b), jobs = edit ? [] : jobsHtml(b), check = checkHtml(b), phases = new Map();
  // An empty segment only matters to whoever is building.
  for (const n of segments(b)) { const ss = b.sections.filter(s => s.phase === n && (edit || !s.hide)); if (edit || ss.length) phases.set(n, ss); }
  const full = (t, lines, cl, k) => `<div class="card full ${cl}">${k ? `<span style="float:right">${foldBtn(k)}</span>` : ""}<div class="ttl">${t}${k && folded[k] && lines.length ? ` <span class="dim">minimized</span>` : ""}</div>${k && folded[k] ? "" : `<div class="body">${lines.join("\n")}</div>`}</div>`;
  $("#main").innerHTML = `<div class="split"><div class="page" data-m="page"><p class="hint">${edit ? "Click a row, then players on the right to add or remove them. Drag names, or a box by its title. Pull a box's bottom right corner to resize it." : canSave() ? "Right-click anything to change it. Press Edit to click and drag." : me ? "" : "Choose your name at the top right to see your own jobs."}</p>${
    b.sections.length && !edit && mine ? full("Your jobs", jobs.length ? jobs : ["Nothing flagged for you on this boss."], "jobs", "jobs") : ""}${check.length ? full("Check", check, "check") : ""}${
    [...phases].map(([ph, ss]) => { const k = enc + ":" + ph, f = folded[k]; return `${ph || edit || f || phases.size > 1 ? `<div class="phase">${foldBtn(k)}<span data-m="seg" data-ph="${esc(ph)}"${edit || canSave() ? ` title="Right-click to rename, move or remove it."` : ""}>${esc(segTitle(ph))}</span>${f ? `<span class="dim">${ss.length} ${ss.length === 1 ? "box" : "boxes"}</span>` : edit ? `<button data-a="newbox" data-ph="${esc(ph)}">+ Box</button>` : ""}</div>` : ""}${f ? "" : `<div class="stage" data-ph="${esc(ph)}">${ss.map(s => boxHtml(b, s, tl)).join("")}</div>`}`; }).join("")}${
    edit ? `<p><button data-a="newbox">+ New box</button> <button data-a="newseg">+ Segment</button></p>` : ""}${!b.sections.length ? `<div class="card full"><div class="ttl">Assignments</div><div class="body">None yet for this boss.</div></div>` : ""}</div>${rosterPanel(b, true)}</div>`;
  placeAll(b);
}
// Same rules as the addon: a box keeps its own place unless something is already there.
function placeAll(b) {
  placed.clear();
  const page = $(".page"); if (!page) return;
  const width = page.clientWidth - 8; K = clamp(width / 792, .75, 1.7); unit = (width / K + GAP) / GRID;
  page.style.setProperty("--fs", (12.5 * Math.min(K, 1.35)).toFixed(2) + "px");
  if (innerWidth <= 820) { // one column, in reading order
    for (const st of page.querySelectorAll(".stage")) [...st.children].sort((x, y) => { const q = c => find(b, c.dataset.s).s.lay; const a = q(x), z = q(y); return (a ? a.y * 100 + a.x : 1e9) - (z ? z.y * 100 + z.x : 1e9); }).forEach(c => st.append(c));
    return;
  }
  for (const st of page.querySelectorAll(".stage")) {
    const done = []; let bottom = 0;
    const items = [...st.children].map((el, i) => { const s = find(b, el.dataset.s).s, lay = s.lay; return { el, s, lay, i, sort: held === s ? -1 : lay ? lay.y : 1e6 }; }).sort((x, y) => x.sort - y.sort || x.i - y.i);
    for (const o of items) {
      const lay = o.lay, p = { x: lay?.x, y: lay?.y, w: lay ? lay.w : o.s.pic && o.s.pic.h < 480 ? GRID : 8, h: lay?.h };
      o.el.style.width = (p.w * unit - GAP) * K + "px"; o.el.style.height = "";
      p.content = o.el.offsetHeight / K; p.full = closed(o.s) ? p.content : Math.max(p.content, p.h || 0); o.el.style.height = p.full * K + "px";
      if (lay) { let again = true; while (again) { again = false; for (const q of done) if (q.x < p.x + p.w && p.x < q.x + q.w && q.y < p.y + p.full + GAP && p.y < q.y + q.full + GAP) { p.y = q.y + q.full + GAP; again = true; } } }
      else for (let x = 0; x <= GRID - p.w; x += 8) { let y = 0; for (const q of done) if (q.x < x + p.w && x < q.x + q.w) y = Math.max(y, q.y + q.full + GAP); if (p.y == null || y < p.y) { p.x = x; p.y = y; } }
      done.push(p); placed.set(o.s, p);
      o.el.style.left = p.x * unit * K + "px"; o.el.style.top = p.y * K + "px"; bottom = Math.max(bottom, p.y + p.full + GAP);
    }
    // While a box is dragged the phases stay where they are, or the next one would run away from the pointer.
    st.style.height = (held && st.dataset.ph !== lastPhase && heights.get(st.dataset.ph) || bottom * K || 42) + "px";
  }
}
function arrange(e, s, how) {
  const b = B(), start = placed.get(s); if (!start || innerWidth <= 820) return;
  const before = new Map(b.sections.map(x => [x, { lay: x.lay, phase: x.phase, p: placed.get(x) }])), phase0 = s.phase, x0 = e.clientX, y0 = e.clientY;
  const restore = () => before.forEach((v, x) => { v.lay ? x.lay = v.lay : delete x.lay; x.phase = v.phase; });
  heights = new Map([...document.querySelectorAll(".stage")].map(x => [lastPhase = x.dataset.ph, x.offsetHeight]));
  const grabY = e.clientY - e.target.closest(".card").getBoundingClientRect().top;
  drag(e, ev => {
    const lay = { x: start.x, y: start.y, w: start.w, ...(start.h ? { h: start.h } : {}) }; let ph = phase0;
    if (how === "size") {
      lay.w = clamp(Math.round(start.w + (ev.clientX - x0) / K / unit), 4, GRID - lay.x);
      if (Math.abs(ev.clientY - y0) >= GAP) lay.h = Math.max(0, Math.round((start.full + (ev.clientY - y0) / K) / GAP) * GAP);
    } else {
      lay.x = clamp(Math.round(start.x + (ev.clientX - x0) / K / unit), 0, GRID - lay.w);
      let top = 0; for (const st of document.querySelectorAll(".stage")) { const r = st.getBoundingClientRect(); if (ev.clientY >= r.top - 14 || !top) { top = r.top; ph = st.dataset.ph; } }
      lay.y = Math.max(0, Math.round((ev.clientY - grabY - top) / K / GAP) * GAP);
    }
    if (held && JSON.stringify([s.lay, s.phase]) === JSON.stringify([lay, ph])) return;
    before.forEach((v, x) => { if (v.p && (v.phase === phase0 || v.phase === ph)) x.lay = { x: v.p.x, y: v.p.y, w: v.p.w, ...(v.p.h ? { h: v.p.h } : {}) }; });
    s.lay = lay; s.phase = ph; held = s;
    const st = [...document.querySelectorAll(".stage")].find(x => x.dataset.ph === ph), el = document.querySelector(`.card[data-s="${s.id}"]`);
    if (st && el.parentNode !== st) st.append(el);
    el.style.zIndex = 3; placeAll(b);
  }, (ev, moved) => {
    const was = held; held = null; const after = [...before.keys()].filter(x => x.lay && placed.get(x)).map(x => { const p = placed.get(x); return [x, { x: p.x, y: p.y, w: p.w, ...(p.h > p.content ? { h: p.h } : {}) }, x.phase]; });
    restore(); if (was && moved) change(() => after.forEach(([x, lay, p]) => { x.lay = lay; x.phase = p; })); else if (was) render();
  });
}

/* ------------------------------------------------------------------ diagrams: 1000 units wide, 1 unit = 0.1cqw */
const COLORS = [[255, 255, 255], [230, 38, 38], [255, 140, 26], [255, 230, 51], [64, 217, 89], [64, 153, 255], [166, 77, 242], [13, 13, 13]], CNAMES = ["White", "Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Black"];
const num = (v, d) => typeof v === "number" && isFinite(v) ? v : d, u = v => (v * .1).toFixed(3) + "cqw", rgb = (c, a = 1) => `rgba(${(COLORS[(c || 1) - 1] || COLORS[0]).join()},${a})`;
const MARK = [["#ffe23b", "M16 1l4.4 10.4L31 12l-8.400 7.200L25.500 31 16 24.800 6.500 31l2.900-11.800L1 12l10.600-.6z"], ["#ff8a1c", "M16 2a14 14 0 100 28 14 14 0 000-28z"], ["#c64cf0", "M16 1l10 15-10 15L6 16z"], ["#35d24a", "M2 4h28L16 30z"], ["#b9d3ea", "M20 2a14 14 0 108 23A12 12 0 0120 2z"], ["#2f9bff", "M4 4h24v24H4z"], ["#f23b3b", "M6 2l10 10L26 2l4 4-10 10 10 10-4 4-10-10L6 30l-4-4 10-10L2 6z"], ["#f2f2ee", "M16 2C8 2 4 7 4 14c0 4 2 6 4 8v4l3 2v-3h2v4h2v-4h2v4h2v-4h2v3l3-2v-4c2-2 4-4 4-8 0-7-4-12-12-12zM11 12a3 3 0 110 6 3 3 0 010-6zm10 0a3 3 0 110 6 3 3 0 010-6z"]];
const markSvg = n => { const [c, d] = MARK[clamp(Math.floor(n || 8), 1, 8) - 1]; return `<svg viewBox="0 0 32 32"><path d="${d}" fill="${c}" stroke="#0009" stroke-width="1.500" fill-rule="evenodd"/></svg>`; };
function picture(b, s, live) {
  const p = s.pic, h = num(p.h, 600), a = ART[p.bg], W = 1000 * num(p.z, 1); let lines = "";
  const back = a ? `<img alt="" src="art/${p.bg}.jpg" style="left:${u(num(p.bx, 0))};top:${u(num(p.by, 0))};width:${u(W)};height:${u(W * a.h / a.w)}" draggable="false">` : p.bg === "grid" ? `<div class="grid"></div>` : /^map:/.test(p.bg || "") ? `<div class="o t dim" style="left:50%;top:4%;font-size:2cqw">This background is the game's own map. It only shows in the game.</div>` : "";
  const objs = p.objs.map((o, i) => {
    const S = num(o.s, 40), x = num(o.x, 500), y = num(o.y, 300), size = `width:${u(S)};height:${u(S)};`;
    const at = (css, inner, cl = "") => `<div class="o ${cl}" data-o="${i}" style="left:${u(x)};top:${u(y)};--r:${num(o.r, 0)}deg;${css}">${inner}</div>`;
    const word = (f, a2, inner) => at(`font-size:${u(f)};background:rgba(0,0,0,${a2})`, inner, "t");
    switch (o.k) {
      case "mark": return at(size, markSvg(o.n));
      case "boss": return at(size, markSvg(8));
      case "npc": { const d = Math.floor(num(o.n, 0)); return at(size, `<img alt="${esc(o.text)}" src="https://wow.zamimg.com/modelviewer/live/webthumbs/npc/${d % 256}/${d}.webp" style="object-position:50% 20%;transform:scale(1.250)" draggable="false" onerror="this.replaceWith(this.alt||'Boss')">`, "npc"); }
      case "icon": return at(size, spellImg(num(o.n, 0)));
      case "num": return at(size + `background:${rgb(o.c)};border-radius:50%;display:grid;place-items:center;font-size:${u(S * .6)};text-shadow:0 0 2px #000,0 0 2px #000`, Math.floor(num(o.n, 1)));
      case "player": {
        if (o.fol && !o.text) { if (!live) return ""; o = { ...o, text: "nobody" }; }
        const c = cls(o.text || "?"), f = num(o.f, Math.max(10, S * .42)), name = o.show === "icon" ? "" : nameText(o.text || "?");
        if (o.show === "name") return word(f, num(o.a, .5), name);
        return at(size, (c ? classImg(c) : `<div style="width:100%;height:100%;border-radius:50%;background:${color(o.text || "")}"></div>`) + `<span class="n" style="font-size:${u(f)}">${name}</span>`);
      }
      case "text": return word(S * .6, num(o.a, .6), `<span style="color:${rgb(o.c)}">${esc(o.text)}</span>`);
      case "row": {
        const l = find(b, o.sec, o.line).l, t = l ? [...(l.label && !o.bare ? [`<span class="gold">${esc(l.label)}</span>`] : []), ...l.names.map(nameText), ...(live && !l.names.length ? [`<span style="color:#ff9040">nobody</span>`] : [])] : live ? [`<span style="color:#ff6060">row deleted</span>`] : [];
        return t.length ? word(S * .6, num(o.a, .65), t.join("\n")) : "";
      }
      case "disc": return at(size + `background:${rgb(o.c, num(o.a, .45))};border-radius:50%`, "");
      case "ring": return at(size + `border:${u(S * .05)} solid ${rgb(o.c, num(o.a, 1))};border-radius:50%`, "");
      case "cone": return at(size + `background:${rgb(o.c, num(o.a, .45))};-webkit-mask:url(art/shape_cone.png) 0 0/100% 100%;mask:url(art/shape_cone.png) 0 0/100% 100%`, "");
      case "box": return at(`width:${u(num(o.w, 200))};height:${u(num(o.h, 100))};background:${rgb(o.c, num(o.a, .45))}`, "");
      case "arrow": {
        const x2 = num(o.x2, x + 100), y2 = num(o.y2, y), g = Math.atan2(y2 - y, x2 - x), H = Math.max(8, S * 3), w = Math.max(2, S), bx = x2 - Math.cos(g) * H * .9, by = y2 - Math.sin(g) * H * .9;
        lines += `<g opacity="${num(o.a, 1)}" data-o="${i}" ${live ? `style="pointer-events:all;cursor:move"` : ""}><path d="M${x} ${y}L${bx} ${by}" stroke="${rgb(o.c)}" stroke-width="${w}"/><path d="M${x2} ${y2}L${bx - Math.sin(g) * H / 2} ${by + Math.cos(g) * H / 2}L${bx + Math.sin(g) * H / 2} ${by - Math.cos(g) * H / 2}Z" fill="${rgb(o.c)}"/>${live ? `<path d="M${x} ${y}L${x2} ${y2}" stroke="#0000" stroke-width="${w + 24}"/>` : ""}</g>`;
      }
    }
    return "";
  }).join("");
  return `${back}${objs}<svg viewBox="0 0 1000 ${h}" preserveAspectRatio="none">${lines}</svg>`;
}

/* ---- editor window */
let dia = null; // { enc, group, id, sel, moveBg }
const diaNow = () => { const b = dia && B(dia.enc, plan.data.groups[dia.group - 1]), s = b?.sections.find(x => x.id === dia.id && x.pic); return s ? { b, s, p: s.pic, o: s.pic.objs[dia.sel] } : null; };
const TURNS = { box: 1, cone: 1, mark: 1, boss: 1, icon: 1 }, COLORED = { disc: 1, ring: 1, box: 1, cone: 1, arrow: 1, num: 1, text: 1 }, SHAPES = { disc: 1, ring: 1, box: 1, cone: 1, arrow: 1 };
// dia.sel: the selected object. dia.also: every selected one, when it is more than one.
const chooseMany = l => { dia.sel = l[0] ?? null; dia.also = l.length > 1 ? new Set(l) : null; };
const chosen = () => (dia.also ? [...dia.also] : dia.sel != null ? [dia.sel] : []).sort((x, y) => x - y);
const isChosen = i => dia.sel === i || !!dia.also?.has(i);
const takeChosen = p => { const l = chosen(), out = l.map(i => p.objs[i]); p.objs = p.objs.filter((_, i) => !l.includes(i)); return out; };
const DO = {
  copy: p => chooseMany(chosen().map(i => { const n = copy(p.objs[i]); n.x += 30; n.y += 30; if (n.x2 != null) { n.x2 += 30; n.y2 += 30; } if (n.k === "num") n.n++; return p.objs.push(n) - 1; })),
  front: p => { const t = takeChosen(p); chooseMany(t.map(o => p.objs.push(o) - 1)); }, back: p => { const t = takeChosen(p); p.objs.unshift(...t); chooseMany(t.map((_, i) => i)); },
  del: p => { takeChosen(p); chooseMany([]); },
};
const doMenu = () => [B1("Duplicate", () => diaChange(DO.copy)), B1("Bring to front", () => diaChange(DO.front)), B1("Send to back", () => diaChange(DO.back)), RED("Delete", () => diaChange(DO.del))];
function openDiagram(id) { dia = { enc, group, id, v: { z: 1, x: 0, y: 0 } }; render(); }
// Looking closer while Edit is off. dia.v: zoom, and how far the picture is moved, in parts of the frame's width.
function placeView() {
  const c = $("#canvas.look"), v = dia.v; if (!c) return; const p = c.querySelector(".pic"), h = diaNow().p.h / 1000;
  v.x = clamp(v.x, 1 - v.z, 0); v.y = clamp(v.y, h * (1 - v.z), 0); c.classList.toggle("in", v.z > 1);
  p.style.width = v.z * 100 + "%"; p.style.left = v.x * 100 + "%"; p.style.top = v.y / h * 100 + "%";
}
function zoomView(e) {
  const v = dia.v, r = $("#canvas").getBoundingClientRect(), x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.width; let z = clamp(v.z * (e.deltaY < 0 ? 1.2 : 1 / 1.2), 1, 6); if (z < 1.01) z = 1;
  v.x = x - (x - v.x) * z / v.z; v.y = y - (y - v.y) * z / v.z; v.z = z; placeView();
}
function panView(e) { const v = dia.v, w = $("#canvas").clientWidth, { x, y } = v; e.preventDefault(); drag(e, ev => { v.x = x + (ev.clientX - e.clientX) / w; v.y = y + (ev.clientY - e.clientY) / w; placeView(); }); }
function closeDiagram() { dia = null; $("#diagram").hidden = true; $("#diagram").innerHTML = ""; }
const diaChange = fn => { const d = diaNow(); return change(() => fn(d.p), [d.b]); };
function addObject(o, x, y) { diaChange(p => { const st = p.objs.length % 8 * 22; o.x = x ?? 440 + st; o.y = y ?? Math.min(p.h - 40, p.h / 2 - 60 + st); o.s ||= 60; if (o.k === "arrow") { o.x2 = o.x + 160; o.y2 = o.y; } chooseMany([p.objs.push(o) - 1]); }); }
const nameSize = o => o.f || Math.max(10, o.s * .42);
const MAKE = {
  num: () => ({ k: "num", n: diaNow().p.objs.reduce((m, o) => o.k === "num" ? Math.max(m, o.n || 0) : m, 0) + 1, s: 46, c: 3 }), disc: () => ({ k: "disc", s: 180, c: 6 }), ring: () => ({ k: "ring", s: 180, c: 2 }),
  box: () => ({ k: "box", w: 220, h: 100, s: 40, c: 5 }), cone: () => ({ k: "cone", s: 220, c: 2 }), arrow: () => ({ k: "arrow", s: 8, c: 1 }),
};
function drawDiagram() {
  const box = $("#diagram"), d = diaNow(); if (!d) { if (dia) closeDiagram(); return; }
  if (chosen().some(i => !d.p.objs[i])) chooseMany([]);
  const keep = $("#tools")?.scrollTop, { b, s, p } = d, narrow = innerWidth <= 820;
  const w = Math.min(narrow ? innerWidth - 42 : innerWidth - (edit ? 250 : 50), (innerHeight - 90) * 1000 / p.h, 1500);
  const art = plan.art[b.enc] || { npcs: [], spells: [] };
  const spells = [...new Set([...(art.spells.length ? [...art.spells, ...b.custom.map(c => c.spell)] : timeline(b).abilities.map(a => a.spell)), ...b.sections.flatMap(x => (x.pic?.objs || []).filter(o => o.k === "icon").map(o => o.n))])].filter(x => x > 0), npcs = new Map([...art.npcs.map(o => [o.n, o]), ...G().bosses.filter(x => x.enc === b.enc).flatMap(x => x.sections).flatMap(x => (x.pic?.objs || []).filter(o => o.k === "npc").map(o => [o.n, o]))]);
  box.hidden = false;
  box.innerHTML = `<div id="win"><header><b>${esc(b.name)}: ${esc(s.title)}</b>${edit ? `<span class="dim small">Drag to move, Shift-click to select several. Square corner: size. Round point: turn. Right-click: more. Wheel: size, Shift: turn, Ctrl: name size.</span>` : `<span class="dim small">Mouse wheel: zoom. Drag: move the view.</span>`}${undo.length && edit ? `<button data-a="undo">Undo</button>` : ""}<button data-a="edit" class="${edit ? "on" : ""}">${edit ? "Editing" : "Edit"}</button><button data-a="dclose">Close</button></header>${edit ? `<div id="tools"><span class="w dim small">Click to add, or drag onto the picture</span><div class="w mk">${MARK.map((_, i) => `<button data-a="dmark" data-d="tool" data-n="${i + 1}" aria-label="Raid icon ${i + 1}">${markSvg(i + 1)}</button>`).join("")}</div>
<button data-a="drow">Assignment</button><button data-a="dplayer">Player</button><button data-a="dadd" data-d="tool" data-k="num">Number</button><button data-a="dtext">Text</button><button data-a="dadd" data-d="tool" data-k="disc">Circle</button><button data-a="dadd" data-d="tool" data-k="ring">Ring</button><button data-a="dadd" data-d="tool" data-k="box">Box</button><button data-a="dadd" data-d="tool" data-k="cone">Cone</button><button data-a="dadd" data-d="tool" data-k="arrow">Arrow</button><button data-a="dspell">Other spell</button>
<span class="w dim small">Picture</span><button data-a="dbg">Background</button><button data-a="dmove" class="${dia.moveBg ? "on" : ""}">Move it</button>${spells.length + npcs.size ? `<span class="w dim small">${esc(b.name)}</span><div class="w sp">${[...npcs.values()].map(o => `<button data-a="dnpc" data-d="tool" data-n="${+o.n}" title="${esc(o.text)}"><img alt="" src="https://wow.zamimg.com/modelviewer/live/webthumbs/npc/${o.n % 256}/${+o.n}.webp" draggable="false" onerror="this.replaceWith(this.parentNode.title.slice(0, 5))"></button>`).join("")}${spells.map(x => `<button data-a="dicon" data-d="tool" data-n="${+x}" title="${esc(spellName(x))}">${spellImg(x)}</button>`).join("")}</div>` : ""}</div>` : ""}<div id="canvas" class="${edit ? "" : "look"}" style="width:${w}px${edit ? "" : `;aspect-ratio:1000/${p.h}`}"><div class="pic" data-d="canvas" style="aspect-ratio:1000/${p.h}">${picture(b, s, edit)}</div></div></div>`;
  placeView();
  if (keep) $("#tools") && ($("#tools").scrollTop = keep);
  handles();
}
function handles() {
  const c = $("#canvas"), d = diaNow(); if (!c) return; c.querySelectorAll(".hd,.ol").forEach(x => x.remove());
  const o = d?.o; if (!o || !edit || dia.moveBg) return;
  const k = c.clientWidth / 1000;
  if (dia.also) {
    for (const i of chosen()) {
      const o = d.p.objs[i], el = c.querySelector(`.o[data-o="${i}"]`), ol = document.createElement("div"), g = o.k === "arrow"; if (!el && !g) continue;
      const w = g ? Math.abs(o.x2 - o.x) * k + 16 : el.offsetWidth + 4, h = g ? Math.abs(o.y2 - o.y) * k + 16 : el.offsetHeight + 4;
      ol.className = "ol"; ol.style.cssText = `left:${(g ? (o.x + o.x2) / 2 : o.x) * k}px;top:${(g ? (o.y + o.y2) / 2 : o.y) * k}px;width:${w}px;height:${h}px;--r:${TURNS[o.k] ? num(o.r, 0) : 0}deg`; c.append(ol);
    }
    return;
  }
  const put = (n, x, y, cl, title) => { const h = document.createElement("div"); h.className = "hd " + cl; h.dataset.d = "h"; h.dataset.h = n; h.title = title; h.style.left = x * k + "px"; h.style.top = y * k + "px"; c.append(h); };
  if (o.k === "arrow") { put("tail", o.x, o.y, "rd", "Drag to aim"); put("tip", o.x2, o.y2, "rd", "Drag to aim"); return; }
  const el = c.querySelector(`.o[data-o="${dia.sel}"]`); if (!el) return;
  const w = el.offsetWidth / k, h = el.offsetHeight / k, r = TURNS[o.k] ? num(o.r, 0) : 0, a = r * Math.PI / 180, cos = Math.cos(a), sin = Math.sin(a);
  const ol = document.createElement("div"); ol.className = "ol"; ol.style.cssText = `left:${o.x * k}px;top:${o.y * k}px;width:${w * k + 4}px;height:${h * k + 4}px;--r:${r}deg`; c.append(ol);
  put("size", o.x + (w * cos - h * sin) / 2, o.y + (w * sin + h * cos) / 2, "", "Drag to resize");
  if (TURNS[o.k]) { const far = h / 2 + 24 / k; put("turn", o.x + sin * far, o.y - cos * far, "rd", "Drag to turn, Shift for steps of 15 degrees"); }
}
// Follows the pointer with a copy of the object; the plan changes on release.
function dragObject(e, apply) {
  const d = diaNow(), o = d.o, i = dia.sel, c = $("#canvas"), r = c.getBoundingClientRect(), k = 1000 / r.width; let cp;
  const at = ev => [(ev.clientX - r.left) * k, (ev.clientY - r.top) * k], [x0, y0] = at(e);
  drag(e, ev => {
    cp = copy(o); const [x, y] = at(ev); apply(cp, o, x, y, x0, y0, ev);
    d.p.objs[i] = cp; c.querySelector(".pic").innerHTML = picture(d.b, d.s, true); handles(); d.p.objs[i] = o;
  }, (ev, moved) => { if (cp && moved) diaChange(p => { p.objs[i] = cp; }); else if (cp) drawDiagram(); });
}
// Moves everything selected together, as far as all of it stays on the picture. click: released without moving.
function dragChosen(e, click) {
  const d = diaNow(), c = $("#canvas"), k = 1000 / c.getBoundingClientRect().width, l = chosen(), was = d.p.objs, X = l.map(i => was[i].x), Y = l.map(i => was[i].y); let now;
  const within = (v, lo, hi) => Math.max(Math.min(0, lo), Math.min(Math.max(0, hi), v));
  drag(e, ev => {
    const dx = within((ev.clientX - e.clientX) * k, -Math.min(...X), 1000 - Math.max(...X)), dy = within((ev.clientY - e.clientY) * k, -Math.min(...Y), d.p.h - Math.max(...Y));
    now = was.map((o, i) => l.includes(i) ? { ...o, x: o.x + dx, y: o.y + dy, ...(o.x2 != null ? { x2: o.x2 + dx, y2: o.y2 + dy } : {}) } : o);
    d.p.objs = now; c.querySelector(".pic").innerHTML = picture(d.b, d.s, true); handles(); d.p.objs = was;
  }, (ev, moved) => { if (now && moved) diaChange(p => { p.objs = now; }); else if (now) drawDiagram(); else click?.(); });
}
const APPLY = {
  tip: (c, o, x, y) => { c.x2 = x; c.y2 = y; }, tail: (c, o, x, y) => { c.x = x; c.y = y; },
  turn: (c, o, x, y, x0, y0, ev) => { const st = ev.shiftKey ? 15 : 1; c.r = (Math.round(Math.atan2(x - o.x, o.y - y) * 180 / Math.PI / st) * st + 360) % 360; },
  size: (c, o, x, y, x0, y0) => {
    if (o.k === "box") { const a = num(o.r, 0) * Math.PI / 180, dx = x - o.x, dy = y - o.y; c.w = clamp(2 * Math.abs(dx * Math.cos(a) + dy * Math.sin(a)), 10, 1500); c.h = clamp(2 * Math.abs(dy * Math.cos(a) - dx * Math.sin(a)), 10, 1500); return; }
    const f = Math.hypot(x - o.x, y - o.y) / Math.max(4, Math.hypot(x0 - o.x, y0 - o.y)); c.s = clamp(o.s * f, 8, 1200); if (o.show === "name" && o.f) c.f = clamp(o.f * f, 8, 90);
  },
};
function objectMenu(o) {
  const c = fn => diaChange(fn);
  return [o.k === "text" && B1("Change text", () => prompt1("Text", o.text, v => v && c(() => { o.text = v; }))), o.k === "num" && B1("Change number", () => prompt1("Number", o.n, v => isFinite(v) && v !== "" && c(() => { o.n = +v; }))),
    ...(o.k === "player" ? [SUB("Change player", () => assignSub(diaNow().b, n => c(() => { o.text = n; delete o.fol; }))),
      SUB(o.fol ? "Follows " + esc(placeText(diaNow().b, o.fol)) : "Follow", () => followSub(diaNow().b, o.text, o.fol, null, to => c(() => { to ? o.fol = to : delete o.fol; }))),
      SUB("Every player here follows", () => followAllSub(diaNow().b, diaNow().p.objs.filter(x => x.k === "player").map(x => ({ name: x.text, set: to => { to ? x.fol = to : delete x.fol; } })), null, c)),
      SUB("Show", () => [["Icon and name"], ["Only the icon", "icon"], ["Only the name", "name"]].map(([t, v]) => RAD(t, () => o.show === v, () => c(() => { v ? o.show = v : delete o.show; })))),
      o.show !== "icon" && SUB("Name size", () => [RAD("Follows the icon", () => !o.f, () => c(() => { delete o.f; })), ...[12, 16, 20, 24, 30, 36, 48, 64].map(n => RAD(String(n), () => o.f === n, () => c(() => { o.f = n; }))), B1("Other", () => prompt1("Name size", Math.round(nameSize(o)), v => +v && c(() => { o.f = clamp(+v, 8, 90); }), "From 8 to 90. You can also hold Ctrl and turn the mouse wheel over a player."))]),
      B1("Use this look for every player here", () => c(p => p.objs.forEach(x => { if (x.k === "player") { for (const k of ["show", "f"]) o[k] ? x[k] = o[k] : delete x[k]; x.s = o.s; } })))] : []),
    o.k === "row" && CHK("Show the row's name too", () => !o.bare, () => c(() => { o.bare ? delete o.bare : o.bare = true; })),
    COLORED[o.k] && SUB("Color", () => COLORS.map((_, n) => RAD(`<span style="display:inline-block;width:22px;height:11px;background:${rgb(n + 1)}"></span> ${CNAMES[n]}`, () => (o.c || 1) === n + 1, () => c(() => { o.c = n + 1; })))),
    SHAPES[o.k] && SUB("See-through", () => [.15, .3, .45, .7, 1].map(a => RAD(Math.round(a * 100) + "% solid", () => (o.a || .45) === a, () => c(() => { o.a = a; })))),
    TURNS[o.k] && SUB("Rotate to", () => [0, 45, 90, 135, 180, 225, 270, 315].map(r => RAD(r + " degrees", () => (o.r || 0) === r, () => c(() => { o.r = r; })))),
    ...doMenu()];
}
function backgroundSub() {
  const { b } = diaNow(), set = (bg, h) => () => diaChange(p => { p.bg = bg; delete p.z; delete p.bx; delete p.by; if (h) p.h = h; });
  const names = f => Object.keys(ART).filter(k => f(ART[k].enc === b.enc)).sort((x, y) => ART[x].label.localeCompare(ART[y].label)).map(k => B1(esc(ART[k].label), set(k, Math.round(1000 * ART[k].h / ART[k].w))));
  const own = names(x => x);
  return [B1("Plain", set("dark")), B1("Grid", set("grid")), "-", { title: own.length ? "Rooms of " + esc(b.name) : "No room pictures for " + esc(b.name) + " yet" }, ...own, SUB("Rooms of other bosses", () => names(x => !x)), "-", SUB("Shape", () => [["Wide", 400], ["Normal", 600], ["Square", 1000]].map(([t, h]) => RAD(t, () => diaNow().p.h === h, () => diaChange(p => { p.h = h; }))))];
}
const toolObject = t => t.a === "dmark" ? { k: "mark", n: +t.n, s: 60 } : t.a === "dicon" ? { k: "icon", n: +t.n, s: 60 } : t.a === "dnpc" ? { k: "npc", n: +t.n, s: 80, text: t.title } : MAKE[t.k]();

/* ------------------------------------------------------------------ Timeline tab */
const view = { zoom: 1, off: 0 }; let T = null; // T: what is on screen
const cdOf = {}; for (const l of Object.values(CDS)) for (const [id, cd] of l) cdOf[id] = cd;
const KINDS = [["heal", "Healing"], ["raid", "Raid defense"], ["ext", "On other players"], ["move", "Movement"], ["util", "Utility"], ["self", "Own defense"]];
const classSpells = n => CDS[CLASSES[cls(n)]?.[0]] || [];
const addEvent = (b, at, n, spell, text, on) => change(() => { const [ph, t] = second(timeline(b), at); b.events.push({ t, ph, names: [n], ...(spell ? { spell } : {}), ...(text ? { text } : {}), ...(on ? { on } : {}) }); }, [b]);
function spellSub(b, n, done) {
  const it = id => B1(`${spellImg(id, "ic")} ${esc(spellName(id))}`, () => done(n, id));
  const own = [...new Set([...eventsOf(b, n).map(e => e.spell || 0), ...picked(b, n)])].filter(Boolean), rest = classSpells(n).filter(s => !own.includes(s[0])), more = s => s[2] === "util" || s[2] === "self";
  return [...own.map(it), own.length > 0 && "-", ...rest.filter(s => !more(s)).map(s => it(s[0])), rest.some(more) && SUB("Utility and own defense", () => rest.filter(more).map(s => it(s[0]))), "-",
    B1("Other spell", () => spellPick("Spell ID or name", id => done(n, id))), B1("Text only", () => prompt1("Reminder text", "", v => v && done(n, null, v)))];
}
const cooldownSub = (b, done) => b.roster.length ? sorted(b.roster).map(n => SUB(cname(n), () => spellSub(b, n, done))) : [{ title: "Put players on this boss first" }];
// "Remind only me": one's own characters and their spells.
const remindMe = (b, done) => SUB("Remind only me", () => { const cs = myChars(b), o = ownB(b); return !cs.length ? [{ title: "Pick your name under I am first (top right)" }] : cs.length === 1 ? spellSub(o, cs[0], done) : cs.map(n => SUB(cname(n), () => spellSub(o, n, done))); });
const ref = (a, n) => ({ spell: a.spell, name: a.name, ph: a.ph, n });
function castMenu(b, a, c) {
  const tl = timeline(b);
  const atCast = () => { let t = Math.round(fight(tl, a.ph, c.t).at); if (phaseAt(tl, t)[0] < a.ph) t++; return t; }, only = remindMe(b, (n, sp, tx) => addEvent(ownB(b), atCast(), n, sp, tx, ref(a, c.n)));
  if (!edit && !canSave()) return [{ title: `${esc(a.name)} ${c.n}, ${phName(a.ph)} ${time(c.t)}` }, only];
  const go = (text, m) => segPick(b, text, n => { newFromCast(b, a, m, n); tab = "boss"; render(); }), cu = a.custom;
  const here = b.events.flatMap(e => { const x = castOf(e, tl); return x && same(x.a, a) && x.c.n === c.n ? e.names.map(n => ({ e, n })) : []; });
  return [{ title: `${esc(a.name)} ${c.n}, ${phName(a.ph)} ${time(c.t)}` }, go("Assign players to this cast", c.n), ...(a.casts.length > 1 ? [go("Assign players to every cast", 0), go("Assign different players to each cast", "each")] : []),
    SUB("Link an assignment you already have", () => b.sections.filter(s => s.lines?.length).map(s => SUB(esc((s.phase ? s.phase + ": " : "") + s.title), () => s.lines.map((l, i) => CHK(`${esc(l.label || "Row " + (i + 1))} <span class="dim">${esc(l.names.slice(0, 3).map(nm).join(", "))}</span>`, () => hasLink(l, a, c.n) >= 0, () => change(() => toggleLink(l, a, c.n))))))),
    ...(here.length ? [SUB("Cooldowns on this cast", () => here.map(h => CHK(`${h.e.spell ? spellImg(h.e.spell, "ic") : ""} ${esc(h.e.text || spellName(h.e.spell) || "Reminder")} ${cname(h.n)}`, () => !h.e.off, () => change(() => { h.e = switchEvent(b, h.e, h.n, !!h.e.off); }))))] : []),
    SUB("Add a cooldown here", () => cooldownSub(b, (n, sp, tx) => addEvent(b, atCast(), n, sp, tx, ref(a, c.n)))), only,
    ...(cu ? ["-", B1("Change cast times", () => { const st = fight(timeline(b), a.ph, 0).at; prompt1("Cast times", cu.times.map(t => time(t + st)).join(" "), v => change(() => { cu.times = parseTimes(v).map(t => Math.max(0, t - st)); }), "Fight times as on the ruler, with spaces between."); }), RED("Remove this spell", () => change(() => b.custom.splice(b.custom.indexOf(cu), 1)))] : [])];
}
const eventMenu = (b, e, name) => [{ title: `${esc(evLabel(e))}, ${time(fight(timeline(b), e.ph, e.t).at)}` },
  B1("Options", () => cooldownOptions(b, e, name)), RED("Delete", () => change(() => { e = ownEvent(b, e, name); b.events.splice(b.events.indexOf(e), 1); }, [b]))];
function playerMenu(b, n) {
  const own = eventsOf(b, n), any = own.some(e => !e.off), fold = on => { for (const h of document.querySelectorAll("#dn .ph1")) { const k = (h.dataset.own ? "mine:" : "cd:") + key(h.dataset.n); on ? folded[k] = 1 : delete folded[k]; } mem.set("folded", folded); render(); };
  return [{ title: cname(n) }, (edit || b.personal) && !isToken(n) && B1("Choose spells", () => spellWindow(n, b)), own.length > 0 && B1(any ? "Turn all off" : "Turn all on", () => change(() => own.forEach(e => switchEvent(b, e, n, !any)), [b])),
    ...[...strays(b, n)].map(([to, es]) => B1(`Give ${es.length} back to ${cname(to)}`, () => change(() => es.forEach(e => { ownEvent(b, e, n).names = [to]; }), [b]))),
    ...(own.length || isToken(n) || b.personal ? [] : plan.data.groups.filter(g => g !== G()).map(g => [g, eventsOf(B(b.enc, g) || { events: [] }, n)]).filter(([, es]) => es.length).map(([g, es]) => B1(`Copy ${es.length} from ${esc(g.name)}`, () => change(() => es.forEach(e => b.events.push({ ...copy(e), names: [n] })))))),
    "-", B1("Minimize every player", () => fold(true)), B1("Open every player", () => fold(false))];
}
// Cooldowns this class doesn't have, while another character of the same player does. Older versions handed them over on a switch.
function strays(b, n) {
  const can = (c, id) => classSpells(c).some(s => s[0] === id), by = new Map(); if (!cls(n)) return by;
  for (const e of eventsOf(b, n)) { const to = e.spell && !can(n, e.spell) && person(n)?.chars.find(c => can(c, e.spell)); if (to) by.set(to, [...(by.get(to) || []), e]); }
  return by;
}
// A player's spells. Lit ones have a line on the timeline.
function spellWindow(name, b0 = B()) {
  const B = () => b0.personal ? ownB(b0.of) : b0;
  const d = dialog(`<h2>${cname(name)} on ${esc(B().name)}${b0.personal ? ", only for you" : ""}</h2><p class="dim small" data-h></p><div class="sw"></div><div class="bt"><button type="button" data-t>Text reminders</button><button type="button" data-o style="margin-right:auto">Other spell</button><button type="button" data-x>Close</button></div>`, true);
  const hint = t => { d.$("[data-h]").textContent = t; }, HINT = "Click a spell to give it a line on this boss's timeline.";
  const pick = id => {
    const on = picked(B(), name).includes(id); if (!on && eventsOf(B(), name).some(e => (e.spell || 0) === id)) return hint("Already planned on this boss, so its line shows until you delete those.");
    pickSpell(B(), name, id, !on); draw();
  };
  const draw = () => {
    const n = {}, on = picked(B(), name); for (const e of eventsOf(B(), name)) n[e.spell || 0] = (n[e.spell || 0] || 0) + 1;
    const all = classSpells(name), ids = new Set(all.map(s => s[0])), other = [...new Set([...Object.keys(n).map(Number), ...on])].filter(i => i && !ids.has(i));
    hint(all.length ? HINT : "Set this character's class on the Players tab to see its spells. You can always add one by ID or name.");
    const row = (t, l) => l.length ? `<span>${t}</span><div>${l.map(i => `<button type="button" class="${n[i] || on.includes(i) ? "y" : ""}" data-id="${i}" title="${esc(spellName(i))}${cdOf[i] ? `, cooldown ${time(cdOf[i])}` : ""}${n[i] ? `, ${n[i]} planned on this boss` : ""}" aria-pressed="${!!(n[i] || on.includes(i))}">${spellImg(i)}${n[i] ? `<b>${n[i]}</b>` : ""}</button>`).join("")}</div>` : "";
    d.$(".sw").innerHTML = KINDS.map(([k, t]) => row(t, all.filter(s => s[2] === k).map(s => s[0]))).join("") + row("Other", other); d.$("[data-t]").className = n[0] || on.includes(0) ? "on" : "";
  };
  d.f.onsubmit = e => e.preventDefault(); d.f.onclick = e => { const s = e.target.closest("[data-id]"); if (s) pick(+s.dataset.id); };
  d.$("[data-t]").onclick = () => pick(0); d.$("[data-o]").onclick = () => spellPick("Spell ID or name", id => { if (!picked(B(), name).includes(id)) pick(id); });
  draw();
}
const SOUNDS = "01,02,03,04,05,06,07,08,09,10,5seconds321,Adds,Beam,Blue,Bomb,Boss,Boss Buffed,Break,Charge,Clear,Collect,Debuff,Dispel,Done,DropPool,DropStar,East,Feather,Fire,Fixate,Frost,Fung,Gate,Go Light,Green,HealAbsorb,Hide,Interrupt,Large,Left,Light,Linked,Macro,MindControl,Moon,Move,Next,No Star,North,Obelisk,Orange,Orb,Pillar,Purple,Ranged,Red,Right,Root,Rune,RunOut,Safe,Shroom,Skull,Small,Soak,Solo,South,Spread,Stack,Suck,Targeted,Taunt,Void,West,Yellow".split(",");
const TINTS = ["", "1 0.15 0.15 1", "0.15 1 0.15 1", "0.2 0.4 1 1", "1 1 0.2 1", "0 1 1 1", "0.65 0.15 1 1", "1 0.5 0 1", "1 0.4 0.7 1", "1 1 1 1", "0.7 0.4 0.15 1"];
const reminderText = (s, l) => l.say || s.title + (l.label ? " " + l.label : "");
// Options of one cooldown. Nothing changes until Save. With s: of a row of that box which is linked to casts, then e is the row and it counts for all its casts.
function cooldownOptions(b, e, name, s) {
  const was = s ? "" : time(fight(timeline(b), e.ph, e.t).at), linked = s ? s.lines.filter(l => l.links) : [], F = k => getField(e.x, k) || "", tts = F("TTS"), own = tts && tts !== "true" && tts !== "false", units = F("glowunit").split(/\s+/).filter(Boolean), lit = new Set(units.map(x => x.toLowerCase())), ros = sorted(b.roster);
  const strangers = units.filter(x => !ros.some(n => key(n) === x.toLowerCase()));
  const inp = (k, v, w) => `<input name="${k}" value="${esc(v ?? "")}" autocomplete="off" style="width:${w}">`, pickOne = (k, v, l) => l.map(([x, t]) => `<label class="pk"><input type="radio" name="${k}" value="${x}"${x === v ? " checked" : ""}><span>${t}</span></label>`).join("");
  const tick = (k, t, on, val = "on") => `<label class="pk"><input type="checkbox" name="${k}" value="${esc(val)}"${on ? " checked" : ""}><span>${t}</span></label>`;
  const d = dialog(`<h2>${s ? `${spellImg(e.links[0].spell, "ic")} ${esc(s.title + (e.label ? ": " + e.label : ""))}` : `${e.spell ? spellImg(e.spell, "ic") : ""} ${esc(e.text || spellName(e.spell) || "Reminder")}, ${cname(name)}`}</h2><p class="dim small" data-h>Empty means the usual: the spell's own ${s ? "icon" : "name and cooldown"}, and each raider's own settings.</p><div class="op">
${s ? `<b>Casts</b><div class="lk">${e.links.map(k => esc(linkText(k, timeline(b)))).join("<br>")}</div>` : `<b>Cooldown</b><div><i>Fight time</i>${inp("at", was, "58px")}<i>Cooldown</i>${inp("cd", cdLen(e.spell, e) ? time(cdLen(e.spell, e)) : "", "58px")}<i>Lasts</i>${inp("len", e.len ? time(e.len) : "", "58px")}<i>Charges</i>${inp("ch", e.ch || 1, "40px")}</div>`}
<b>Text</b><div>${inp("text", s ? reminderText(s, e) : e.text, "min(230px,100%)")}<i>Show spell ID</i>${inp("sid", e.sid, "90px")}</div>
<b>Looks like</b><div>${pickOne("display", F("DisplayType"), [["", "Their setting"], ["Icon", "Icon"], ["Text", "Text"], ["Bar", "Bar"], ["Circle", "Circle"]])}${s ? "" : `<span title="Nothing shows; it only reads out its words or plays its sound. Northern Sky needs a text to take a reminder at all, so the note gets your words (or a dot) as an invisible text.">${tick("hide", "Hidden", e.hide)}</span>`}</div>
<b>Read out</b><div>${pickOne("tts", own ? "own" : tts, [["", "Their setting"], ["false", "No"], ["true", "The text"], ["own", "These words:"]])}${inp("say", own ? tts : "", "150px")}</div>
<b>Timing</b><div><i>Shows for</i>${inp("dur", s ? e.lead || 8 : F("dur"), "44px")}<i>sec, read out</i>${inp("timer", F("TTSTimer"), "44px")}<i>sec before, count down from</i>${inp("count", F("countdown"), "44px")}</div>
<b>Color</b><div>${[...TINTS, ...(F("colors") && !TINTS.includes(F("colors")) ? [F("colors")] : [])].map(c => `<label class="tint"><input type="radio" name="color" value="${esc(c)}"${c === F("colors") ? " checked" : ""}><span style="background:${c ? `rgb(${c.split(/\s+/).slice(0, 3).map(v => Math.round((+v || 0) * 255)).join()})` : "#1a1a1f"}" title="${c ? "" : "No color"}">${c ? "" : "-"}</span></label>`).join("")}</div>
<b>Sound</b><div>${inp("sound", F("sound"), "170px")}<button type="button" data-snd>Northern Sky sounds</button></div>
<b>Glow on</b><div class="gw">${ros.map(n => tick("glow", cname(n), lit.has(key(n)), nm(n))).join("")}</div>
<b>Your jobs</b><div>${tick("job", "Show in Your jobs", e.job)}${s ? tick("remind", "Remind these players", !e.mute) : tick("allJobs", "Same for all of this player's")}</div>
</div>${linked.length > 1 ? `<div>${tick("same", `Use all of this, except the text, for all ${linked.length} linked rows of ${esc(s.title)}`)}</div>` : e.spell ? `<div>${tick("same", `Use all of this, except time and text, for every ${esc(spellName(e.spell))} of ${esc(nm(name))}`)}</div>` : ""}<div class="bt"><button class="go" style="margin-right:auto">Save</button><button type="button" data-x>Cancel</button></div>`, true);
  d.$("[data-snd]").onclick = ev => menu(...under(ev.target), SOUNDS.map(x => B1(x, () => { d.f.elements.sound.value = x; })));
  // Typing words picks "These words"; another choice empties them.
  d.f.addEventListener("input", ev => { if (ev.target.name === "say" && ev.target.value) { const r = [...d.f.querySelectorAll("[name=tts]")].find(x => x.value === "own"); if (r) r.checked = true; } });
  d.f.addEventListener("change", ev => { if (ev.target.name === "tts" && ev.target.value !== "own" && d.f.elements.say) d.f.elements.say.value = ""; });
  d.f.onsubmit = ev => {
    ev.preventDefault(); const v = new FormData(d.f), T1 = k => (v.get(k) || "").replace(/[|;]/g, "").trim(), sec = k => { const t = parseTime(T1(k)); return t > 0 ? t : undefined; }, bad = t => { d.$("[data-h]").innerHTML = `<span style="color:#ff9040">${t}</span>`; };
    if (!here(b) || !(s ? b.sections.includes(s) && s.lines.includes(e) : b.events.includes(e))) return bad(`This ${s ? "row" : "cooldown"} changed in the meantime. Close this and open it again.`);
    const tts = T1("say") && !T1("tts") ? "own" : T1("tts"); // words typed are meant to be read out
    const text = T1("text"); if (!s && !text && !e.spell && !(tts === "own" && T1("say")) && !T1("sound")) return bad("A reminder without a spell needs a text, words to read out or a sound.");
    let sid = Math.floor(+T1("sid")) || 0; if (!sid && T1("sid")) { sid = findSpells(T1("sid"), 1)[0]?.id; if (!sid) return bad(`No spell found for "${esc(T1("sid"))}". Use its ID or part of its name.`); }
    const cd = sec("cd"), ch = clamp(Math.floor(+T1("ch") || 1), 1, 10), glow = [...v.getAll("glow"), ...strangers], num = k => { const t = sec(k); return t ? String(+t.toFixed(2)) : ""; }, set = (o, k, x) => { if (x) o[k] = x; else delete o[k]; };
    const fields = { DisplayType: T1("display"), TTS: tts === "own" ? T1("say") || "true" : tts, countdown: sec("count") ? String(Math.max(1, Math.floor(sec("count")))) : "", dur: !s && T1("dur") !== "" && parseTime(T1("dur")) === 0 ? "0" : num("dur"), TTSTimer: num("timer"), colors: T1("color"), sound: T1("sound"), glowunit: glow.join(" ") };
    if (s) {
      const same = v.has("same"), dur = sec("dur"); d.close();
      return change(() => {
        delete e.say; if (text && text !== reminderText(s, e)) e.say = text;
        for (const l of same ? linked : [e]) { let x = l.x; for (const k in fields) if (k !== "dur") x = setField(x, k, fields[k]); set(l, "x", x); set(l, "sid", sid > 0 && sid); set(l, "lead", dur && clamp(Math.floor(dur), 1, 60)); set(l, "mute", !v.has("remind")); set(l, "job", v.has("job")); }
      });
    }
    const apply = x => { set(x, "cd", cd !== cdOf[x.spell] && cd); set(x, "len", sec("len")); set(x, "ch", ch > 1 && ch); set(x, "sid", sid > 0 && sid !== x.spell && sid); let f = x.x; for (const k in fields) f = setField(f, k, fields[k]); set(x, "x", f); };
    const tl = timeline(b), at = parseTime(T1("at")), job = v.has("job"), allJobs = v.has("allJobs"), same1 = v.has("same") && e.spell; d.close();
    change(() => {
      const x = ownEvent(b, e, name); set(x, "text", text); set(x, "job", job); set(x, "hide", v.has("hide")); if (at != null && time(at) !== was) moveEvent(x, tl, at); apply(x);
      for (let o of eventsOf(b, name)) if (o !== x && (allJobs || same1 && o.spell === same1)) { o = ownEvent(b, o, name); if (allJobs) set(o, "job", job); if (same1 && o.spell === same1) apply(o); }
    }, [b]);
  };
}
// Close-up around the time a cooldown is dragged to.
const AROUND = 15; let zoomEl;
function closeUp(e, name, at, isCopy, x, y) {
  zoomEl?.remove(); zoomEl = null; if (!e) return;
  const [ph, t] = phaseAt(T.tl, at), rows = [["Boss", []], ["Player", []], ["Others", []], ["Reminders", []]]; let last, next;
  for (const c of T.casts) rows[0][1].push(c);
  for (const u of T.uses) {
    if (u.e === e && !isCopy) continue; const his = key(u.n) === key(name);
    if (his && e.spell && u.e.spell === e.spell && !u.e.off) { if (u.at < at) last = Math.max(last ?? u.at, u.at); else if (u.at > at) next = Math.min(next ?? u.at, u.at); }
    rows[!u.e.spell ? 3 : his ? 1 : 2][1].push({ at: u.at, spell: u.e.spell, edge: color(u.n), off: u.e.off });
  }
  rows[1][1].push({ at, spell: e.spell, edge: "#ffd100", main: 1 });
  const W = Math.min(620, innerWidth - 8), L = 84, k = (W - L - 24) / (AROUND * 2), cd = e.spell && cdLen(e.spell, e), gap = (l, a, z) => `<span class="dim">${l}: </span>${a == null || z == null ? "-" : `<span${cd && z - a < cd && (e.ch || 1) === 1 ? ` style="color:#ff6060"` : ""}>${time(z - a)}</span>`}`;
  let h = `<header><div>${gap("Since the last one", last, at)}</div><div><big>${time(at)}</big>${isCopy ? ` <span style="color:var(--me)">copy</span>` : ""}<br><span class="gold">${time(t)}</span> into ${phName(ph)}</div><div>${gap("Until the next one", at, next)}</div></header><div class="zr"><u style="left:${L + AROUND * k}px"></u>`;
  for (const [title, l] of rows) {
    const here = l.filter(i => Math.abs(i.at - at) <= AROUND).sort((p, q) => p.at - q.at || (q.main || 0) - (p.main || 0)); if (!here.length) continue; const ends = [];
    const ics = here.map(i => { const px = L + (i.at - at + AROUND) * k; let v = 0; while (ends[v] != null && px - ends[v] < 30) v++; ends[v] = px; return `<div class="zi${i.off ? " off" : ""}" style="left:${px}px;top:${v * 40}px">${time(i.at)}<span style="border-color:${i.edge}">${i.spell ? spellImg(i.spell) : `<em>T</em>`}</span></div>`; }).join("");
    h += `<section style="height:${ends.length * 40 + 4}px"><b>${title}</b>${ics}</section>`;
  }
  zoomEl = document.createElement("div"); zoomEl.id = "zoom"; zoomEl.style.width = W + "px"; zoomEl.innerHTML = h + "</div>"; layer.append(zoomEl);
  const H = zoomEl.offsetHeight; zoomEl.style.left = clamp(x - L - AROUND * k, 4, innerWidth - W - 4) + "px"; zoomEl.style.top = (y + 26 + H < innerHeight - 4 ? y + 26 : Math.max(4, y - 26 - H)) + "px";
}
function movedTo(tl, i, t) { const by = t - tl.stops[i].at; return tl.stops.flatMap((p, j) => j >= i ? [{ ph: p.ph, at: p.at + by }] : p.moved ? [{ ph: p.ph, at: p.at }] : []); }
function phaseMenu(b, i) {
  const tl = timeline(b), p = tl.stops[i];
  return [{ title: `${p.finish ? "End" : phName(p.ph)} at ${time(p.at)}` }, i > 0 && B1("Set start time", () => prompt1("Fight time", time(p.at), v => { const t = parseTime(v); if (t != null) change(() => { b.phases = movedTo(tl, i, Math.max(t, tl.stops[i - 1].at + 1)); }); }, "As on the ruler. Later phases move along.")), b.phases && B1("Reset all phases", () => change(() => { delete b.phases; }))];
}
function timePage(b) {
  const at = group + ":" + b.enc; if (view.key !== at) Object.assign(view, { key: at, zoom: 1, off: 0, up: 0, down: 0 });
  const can = edit || canSave();
  $("#main").innerHTML = `<div class="tl"><div class="bar"><p class="hint">${edit ? "Cooldowns: click for on or off, drag to move, Alt-drag to copy, double-click a line for a new one. Click a name to pick spells." : "Wheel over the boss casts: zoom. Wheel below: scroll. Drag: move along. Right-click: a reminder only for you."}</p>${edit ? `<button data-a="addcd">+ Cooldown</button><button data-a="addcast">+ Boss cast</button>` : ""}<button data-a="allcasts" class="${mem.get("all") ? "on" : ""}" title="Also the small boss spells">All casts</button><button data-a="zoom" data-by="0.667" aria-label="Zoom out">-</button><button data-a="zoom" data-by="1.5" aria-label="Zoom in">+</button></div>
<div id="cross" hidden><span></span></div><div class="ruler"><div class="lane" id="rl"></div></div><div class="pane" id="up"><div class="in"><div class="nms"></div><div class="clip" data-d="pan" data-m="lane"><div class="lane"></div></div></div></div><div id="div" data-d="split" title="Drag to resize"></div><div class="pane" id="dn"><div class="in"><div class="nms"></div><div class="clip" data-d="pan" data-m="lane"><div class="lane"></div></div></div></div><div id="hs" data-d="hs"><i></i></div></div>`;
  for (const p of ["#up", "#dn"]) $(p).addEventListener("wheel", e => {
    const x = e.clientX - $(p + " .clip").getBoundingClientRect().left;
    if (e.shiftKey) { e.preventDefault(); pan(view.off + (e.deltaY || e.deltaX)); } else if (x >= 0 && (p === "#up" || e.ctrlKey)) { e.preventDefault(); zoom(Math.exp(-clamp(e.deltaY, -100, 100) * .0022), x); }
    else if (e.deltaX) pan(view.off + e.deltaX);
  }, { passive: false });
  $("#up").onscroll = () => { view.up = $("#up")?.scrollTop ?? view.up; }; $("#dn").onscroll = () => { view.down = $("#dn")?.scrollTop ?? view.down; };
  drawTime(b, can); $("#up").scrollTop = view.up || 0; $("#dn").scrollTop = view.down || 0;
}
function drawTime(b = B(), can = edit || canSave(), length) {
  closeUp(); const tl = timeline(b), W = $("#up .clip").clientWidth, len = length || tl.total, full = W * view.zoom, pps = full / len; view.off = clamp(view.off, 0, full - W);
  T = { b, tl, W, len, full, pps, acts: [], casts: [], uses: [], rows: [] };
  const act = o => T.acts.push(o) - 1, X = t => (t * pps).toFixed(1), links = new Map(), uses = new Map(), lrows = [], kk = (a, n) => [a.spell, a.name, a.ph, n].join("^");
  for (const s of b.sections) for (const l of s.lines || []) {
    const here = [];
    for (const k of l.links || []) { const a = tl.abilities.find(x => same(k, x)); for (const c of a ? a.casts.filter(c => !k.n || c.n === k.n) : []) { const f = fight(tl, a.ph, c.t), id = kk(a, c.n); here.push({ ...f, a, c, id }); (links.get(id) || links.set(id, []).get(id)).push(`<span class="gold">${esc(s.title + (l.label ? " " + l.label : ""))}:</span> ${l.names.map(cname).join(", ") || "nobody yet"}`); } }
    if (here.length) lrows.push({ s, l, here: here.sort((x, y) => x.at - y.at) });
  }
  lrows.sort((x, y) => x.here[0].at - y.here[0].at || x.l.id - y.l.id);
  const castFor = new Map(), pickedFor = new Set();
  for (const e of b.events) { const c = castOf(e, tl); if (!c) continue; const id = kk(c.a, c.c.n); castFor.set(e, { ...c, id }); if (c.picked) pickedFor.add(id); (uses.get(id) || uses.set(id, []).get(id)).push(`${e.names.map(cname).join(", ")}: ${esc(e.text || spellName(e.spell) || "Reminder")}${e.off ? ` <span class="dim">(off)</span>` : ""}`); }
  const ob = ownB(b); for (const e of ob.events) { const c = castOf(e, tl); if (!c) continue; const id = kk(c.a, c.c.n); castFor.set(e, { ...c, id }); if (c.picked) pickedFor.add(id); (uses.get(id) || uses.set(id, []).get(id)).push(`<span style="color:var(--me)">Only you:</span> ${esc(e.text || spellName(e.spell) || "Reminder")}${e.off ? ` <span class="dim">(off)</span>` : ""}`); }
  const icon = (sp, f, y, edge, o, mv) => `<div class="ev${f.over ? " over" : ""}${o.e?.off ? " off" : ""}${mv ? " mv" : ""}" ${mv ? `data-a="ev" ` : ""}data-d="${mv ? "ev" : ""}" data-m="ev" data-t="${act(o)}" style="left:${X(f.at)}px;top:${y + 1}px;border-color:${edge}">${spellImg(sp)}</div>`;
  const OVER = `<span style="color:#ff9040">The phase has ended by then, so this won't happen</span>`, when = (f, ph) => `${time(f.at)} in the fight, ${phName(ph)}`, hint = (t, me) => can || me ? [`<span style="color:var(--me)">${t}</span>`] : [];
  const stripe = (i, y) => i % 2 ? `<i class="st" style="top:${y}px"></i>` : "";
  // Boss casts, one row per spell name.
  const byName = new Map(); let up = "", upN = "", y = 0;
  for (const a of tl.abilities) for (const c of a.casts) {
    const f = fight(tl, a.ph, c.t), id = kk(a, c.n), wanted = links.has(id) || pickedFor.has(id);
    if ((!a.less || wanted || mem.get("all")) && (wanted || !f.over)) (byName.get(a.name) || byName.set(a.name, []).get(a.name)).push({ a, c, ...f, id });
  }
  [...byName].sort((x, z) => Math.min(...x[1].map(c => c.at)) - Math.min(...z[1].map(c => c.at)) || x[0].localeCompare(z[0])).forEach(([n, cs], i) => {
    up += stripe(i, y); upN += `<div>${spellImg(cs[0].a.spell, "ic")} ${esc(n)}</div>`;
    for (const c of cs) {
      const col = c.a.color?.length === 3 ? `rgb(${c.a.color.map(v => Math.round(v * 255)).join()})` : "#b3b3b3", edge = links.has(c.id) ? "#40ff66" : col; T.casts.push({ at: c.at, spell: c.a.spell, edge });
      const long = (from, s, top, h) => { up += `<i class="ab" style="left:${X(from)}px;top:${y + top}px;width:${X(Math.max(0, Math.min(s, len - from)))}px;height:${h}px;background:${col};opacity:.35"></i>`; };
      if (!c.over) { if (c.a.cast > 0) long(c.at - c.a.cast, c.a.cast, 9, 4); if (c.a.dur > 0) long(c.at, c.a.dur, 4, 14); }
      up += icon(c.a.spell, c, y, edge, { tip: [`${esc(n)} ${c.c.n}${c.a.of ? " of " + c.a.of : ""}`, when(c, c.a.ph), ...(c.over ? [OVER] : []), ...(links.get(c.id) || []), ...(uses.get(c.id) || []), ...hint(can ? "Right-click to assign players or add a cooldown" : "Right-click for a reminder only you see", true)], cast: 1, menu: () => castMenu(b, c.a, c.c) });
    }
    y += ROWH;
  });
  if (!y) { upN = `<div class="dim" style="overflow:visible">${tl.abilities.length ? "No boss casts to show. Try All casts." : "No boss casts yet. Press Export in the game and Import here, or add them with + Boss cast."}</div>`; y = ROWH; }
  const upH = y + 2; y = 0; let dn = "", dnN = "";
  const head = (k, t, n) => { dnN += `<div class="h">${foldBtn(k)}${t}${folded[k] ? ` <span class="dim">${n}</span>` : ""}</div>`; y += ROWH; };
  const drawUse = (x, n, bars, o) => {
    const e = x.e, c = castFor.get(e), col = color(n), long = (s, op) => { dn += `<i class="ab" style="left:${X(x.at)}px;top:${y + 4}px;width:${X(Math.min(s, len - x.at))}px;height:${ROWH - 8}px;background:${col};opacity:${op}"></i>`; };
    if (bars && !x.over && !e.off) { if (x.cd) long(x.cd, .2); if (e.len) long(e.len, .45); }
    dn += icon(e.spell, x, y, x.early ? "#ff3333" : "#000", { e, n, y, b: o, tip: [esc(evLabel(e)), `${esc(nm(n))}, ${when(x, e.ph)}`, ...(c ? [`For ${esc(c.a.name)} ${c.c.n}`] : []), ...(x.early ? [`<span style="color:#ff6060">Still on cooldown from the last use</span>`] : []), ...(x.over ? [OVER] : []), ...(e.off ? [`<span style="color:#ff9040">Off: not in the note or in Your jobs</span>`] : e.job ? ["Shows in Your jobs"] : []), ...hint(edit ? `Click to turn ${e.off ? "on" : "off"}, drag to move, Alt-drag to copy, right-click for options` : "Right-click for options", o.personal)], menu: () => eventMenu(o, e, n) }, true);
  };
  const drawPlayer = (n, o = b, all = who.get(key(n))) => {
    const me1 = !!o.personal, uses = all.sort((p, q) => p.at - q.at), by = new Map(), ord = new Map(classSpells(n).map((s, i) => [s[0], i]));
    for (const u of uses) { const id = u.e.spell || 0; if (!by.has(id)) by.set(id, []); by.get(id).push(u); } for (const id of picked(o, n)) if (!by.has(id)) by.set(id, []);
    by.forEach(l => markEarly(l)); const O = id => id ? ord.get(id) ?? 1e8 : 1e9, ids = [...by.keys()].sort((p, q) => O(p) - O(q) || p - q), k = (me1 ? "mine:" : "cd:") + key(n), shut = folded[k], col = color(n);
    dnN += `<div class="ph1" data-a="spells" data-m="player" data-n="${esc(n)}"${me1 ? ` data-own="1" title="Click to choose spells"` : ""} style="background:${col}33">${ids.length ? foldBtn(k) : `<span class="fold0"></span>`}<span>${nameText(n)}</span><i>${uses.length || ""}</i></div>`;
    dn += `<i class="st" style="top:${y + 1}px;height:${ROWH - 2}px;background:${col}1a"></i>`; T.rows.push({ y, n, b: o, spell: shut && ids.length === 1 ? ids[0] : undefined });
    if (shut) uses.forEach(u => drawUse(u, n, false, o)); y += ROWH;
    if (!shut) ids.forEach((id, i) => { dn += stripe(i, y); dnN += `<div class="sp1">${id ? spellImg(id, "ic") + " " + esc(spellName(id)) : "Text reminders"}</div>`; T.rows.push({ y, n, b: o, spell: id }); by.get(id).forEach(u => drawUse(u, n, true, o)); y += ROWH; });
  };
  head("mine", "My reminders (only you)", ob.events.length);
  if (!folded.mine) {
    const cs = myChars(b); if (!cs.length) { dnN += `<div class="dim" style="overflow:visible">Pick your name under I am (top right) to add reminders that only you see.</div>`; y += ROWH; }
    for (const n of cs) { const l = eventsOf(ob, n).map(e => ({ e, n, ...fight(tl, e.ph, e.t) })); T.uses.push(...l); drawPlayer(n, ob, l); }
  }
  dnN += `<div style="height:8px"></div>`; y += 8;
  // Diagrams the game pops up in the fight: a line each, with how long they stay up. Only shown here.
  const pops = popTimes(b, tl), popSecs = [...new Set(pops.map(p => p.s))];
  head("links", "Assignments linked to casts", lrows.length + popSecs.length);
  if (!folded.links) lrows.forEach((r, i) => {
    const t = esc(r.s.title + (r.l.label ? ": " + r.l.label : "")); dn += stripe(i, y); dnN += `<div title="${t}">${t}</div>`;
    for (const h of r.here) { dn += icon(h.a.spell, h, y, r.l.mute ? "#666" : "#40ff66", { tip: [t, `${esc(h.a.name)} at ${time(h.at)}`, r.l.names.map(cname).join(", ") || "Nobody yet", ...(r.l.note ? [esc(r.l.note)] : []), ...(h.over ? [OVER] : []), ...hint("Right-click to change this row")], menu: () => rowMenu(b, r.s, r.l) }); }
    y += ROWH;
  });
  if (!folded.links) popSecs.forEach((s, i) => {
    const t = esc(s.title || "Diagram"); dn += stripe(lrows.length + i, y); dnN += `<div title="${t}"><img alt="" class="ic" src="${ICONS}inv_misc_map_01.jpg"> ${t}</div>`;
    for (const p of pops.filter(p => p.s === s)) {
      const f = fight(tl, p.ph, Math.max(0, p.at)); if (f.over) continue;
      dn += `<i class="ab" style="left:${X(f.at)}px;top:${y + 4}px;width:${X(Math.max(0, Math.min(p.dur, len - f.at)))}px;height:14px;background:#66bfff;opacity:.3"></i>`;
      dn += `<div class="ev" data-d="" data-m="ev" data-t="${act({ tip: [`${t} pops up`, when(f, p.ph), `Stays up for ${p.dur} sec`, (bx => bx ? `Only for the players in ${esc(bx.title)}` : "For everyone")(b.sections.find(x => x.id === +p.p.box && x.lines)), ...(p.p.mine ? ["The picture shows only each player's own name"] : []), `<span class="dim">Set in the game: right-click it on the Timeline tab</span>`], menu: () => null })}" style="left:${X(f.at)}px;top:${y + 1}px;border-color:#66bfff"><img alt="" src="${ICONS}inv_misc_map_01.jpg" draggable="false"></div>`;
    }
    y += ROWH;
  });
  if (!lrows.length && !popSecs.length && !folded.links) { dnN += `<div class="dim">None yet.</div>`; y += ROWH; }
  dnN += `<div style="height:8px"></div>`; y += 8;
  // Every player on the boss, then whoever else still has something here.
  const who = new Map(), ros = [], gone = [], of = (n, l) => { const k = key(n); if (!who.has(k)) { who.set(k, []); l.push(n); } return who.get(k); };
  for (const n of b.roster) of(n, ros);
  for (const e of b.events) for (const n of e.names) { const u = { e, n, ...fight(tl, e.ph, e.t) }; of(n, isToken(n) ? ros : gone).push(u); T.uses.push(u); }
  const planned = l => l.reduce((s, n) => s + who.get(key(n)).length, 0);
  head("cooldowns", "On this boss", planned(ros));
  if (!folded.cooldowns) { sorted(ros).forEach(n => drawPlayer(n)); if (!ros.length) { dnN += `<div class="dim" style="overflow:visible">Nobody yet. Put players on this boss on the Roster tab.</div>`; y += ROWH; } }
  if (gone.length) { dnN += `<div style="height:8px"></div>`; y += 8; head("cooldowns2", "Not on this boss, but planned here", planned(gone)); if (!folded.cooldowns2) sorted(gone).forEach(n => drawPlayer(n)); }
  const step = [1, 2, 5, 10, 15, 30, 60].find(s => s * pps >= 48) || 120; let grid = "", ruler = "";
  for (let t = 0; t <= len; t += step) { grid += `<i class="gl" style="left:${X(t)}px"></i>`; ruler += `<i class="tk" style="left:${+X(t) + 2}px">${time(t)}</i>`; }
  tl.stops.forEach((p, i) => { if (i) grid += `<i class="pl" data-d="ph" data-m="ph" data-i="${i}" style="left:${X(p.at)}px"></i>`; ruler += `<span class="tg" data-d="ph" data-m="ph" data-i="${i}" style="${p.finish ? `left:${+X(p.at) - 44}px` : `left:${X(p.at)}px`}">${p.finish ? "End" : phName(p.ph)}</span>`; });
  $("#rl").innerHTML = ruler; $("#up .nms").innerHTML = upN; $("#dn .nms").innerHTML = dnN;
  $("#up .lane").innerHTML = grid + up; $("#dn .lane").innerHTML = grid + dn;
  for (const l of document.querySelectorAll(".lane")) l.style.width = full + "px";
  $("#up .clip").style.height = upH + "px"; $("#dn .clip").style.minHeight = y + 6 + "px"; T.upH = upH; splitPanes(); pan(view.off);
}
function splitPanes() { const room = $(".tl").clientHeight - $(".tl .bar").offsetHeight - 70; $("#up").style.height = Math.min(T.upH, mem.get("split", room * .62), Math.max(60, room - 80)) + "px"; }
// A line down the whole page at the mouse, or at the cooldown being dragged.
function cross(x, y, at) {
  const c = $("#cross"); if (!c || !T) return; const q = $("#up .clip").getBoundingClientRect(), p = $(".tl").getBoundingClientRect(), top = $(".ruler").getBoundingClientRect().top; if (at != null) x = q.left + at * T.pps - view.off;
  c.hidden = x < q.left || x > q.left + T.W || at == null && (y < top || y > p.bottom - 12); if (c.hidden) return;
  c.style.left = x - p.left + "px"; c.style.top = top - p.top + 34 + "px"; c.firstChild.textContent = time((x - q.left + view.off) / T.pps);
}
// A new cooldown where the mouse is, on the line it is on.
function addOnRow(e) {
  const y = e.clientY - $("#dn .clip").getBoundingClientRect().top, l = T.rows.find(l => y >= l.y && y < l.y + ROWH), b = l?.b, at = laneTime(e); if (!l || !edit && !b.personal) return; // one's own reminders work without Edit
  const add = (n, sp, tx) => addEvent(b, at, n, sp, tx);
  if (l.spell === 0) prompt1("Reminder text", "", v => v && add(l.n, null, v)); else if (l.spell) add(l.n, l.spell); else menu(e.clientX, e.clientY, [{ title: `${cname(l.n)} at ${time(Math.round(at))}` }, ...spellSub(b, l.n, add)]);
}
function pan(off) { view.off = clamp(off, 0, Math.max(0, T.full - T.W)); for (const l of document.querySelectorAll(".lane")) l.style.transform = `translateX(${-view.off}px)`; const t = $("#hs i"); t.style.width = 100 / view.zoom + "%"; t.style.left = view.off / T.full * 100 + "%"; $("#hs").style.visibility = view.zoom > 1.001 ? "" : "hidden"; }
function zoom(f, x = T.W / 2) { const t = (view.off + x) / T.pps, old = view.zoom; view.zoom = clamp(old * f, 1, Math.max(1, T.len / 15)); view.off = t * T.pps * view.zoom / old - x; tip(); drawTime(); }
const laneTime = e => (e.clientX - $("#up .clip").getBoundingClientRect().left + view.off) / T.pps;

/* ------------------------------------------------------------------ Roster tab */
const inOn = (b, p) => b.roster.filter(n => person(n) === p);
const putIn = (b, p, c) => change(() => { let at = b.roster.findIndex(n => person(n) === p); b.roster = b.roster.filter(n => person(n) !== p); if (c) b.roster.splice(at < 0 ? b.roster.length : at, 0, c); }, [b]);
const cellMenu = (b, p) => [{ title: `${esc(personName(p))}, ${esc(b.name)}` }, ...p.chars.map(c => RAD(cname(c), () => onRoster(b, c) >= 0, () => putIn(b, p, c))), RAD("Not on this boss", () => !inOn(b, p).length, () => putIn(b, p)), "-",
  B1("On every boss of this season", () => { const bs = seasonBosses(seasonOf(b)).filter(x => !inOn(x, p).length), c = inOn(b, p)[0] || p.chars[0]; if (c && bs.length) change(() => bs.forEach(x => x.roster.push(c)), bs); })];
function rosterPage(b) {
  const bs = seasonBosses(), ps = plan.data.players;
  $("#main").innerHTML = `<div class="split"><div class="mx" style="--n:${bs.length}"><table><thead><tr><th><span class="dim small">${edit ? "Click a box to put someone in or take them out. Drag a boss to change the order." : "Who is in on which boss"}</span></th>${bs.map(x => `<th><button data-a="boss" data-d="boss" data-enc="${+x.enc}" class="${x === b ? "on" : ""}">${esc(x.name).replace("(", "<br>(")}<br><span class="dim">${x.roster.length}</span></button></th>`).join("")}</tr></thead><tbody>${ROLES.map(([r, label]) => { const l = ps.filter(p => (p.role || "range") === r); return l.length ? `<tr class="g"><td colspan="${bs.length + 1}">${label} <span class="dim">${l.length}</span></td></tr>` + l.map(p => { const on = bs.map(x => inOn(x, p)), n = on.filter(x => x.length).length; return `<tr class="${p === mine ? "me" : ""}"><td>${esc(personName(p))}${n ? `<i>${n}/${bs.length}</i>` : ""}</td>${on.map((c, i) => `<td data-a="cell" data-m="cell" data-p="${ps.indexOf(p)}" data-enc="${+bs[i].enc}" class="${c.length ? "in" : ""}${bs[i] === b ? " col" : ""}">${c.length ? cname(c[0]) + (c.length > 1 ? " +" : "") : ""}</td>`).join("")}</tr>`; }).join("") : ""; }).join("")}</tbody></table></div>${rosterPanel(b)}</div>`;
}

/* ------------------------------------------------------------------ Players tab */
const pchange = fn => change(fn, [], true);
function newChar(x, y, done) { menu(x, y, Object.entries(CLASSES).map(([k, c]) => B1(`<span style="color:${c[1]}">${c[3]}</span>`, () => prompt1("Character name", "", v => { const n = makeName(v, k); if (!n) return; if (chars.has(key(n))) return say(nm(n) + " is already in the player list.", true); done(n); })))); }
function playersPage(b) {
  const ps = plan.data.players;
  $("#main").innerHTML = `<div class="split"><div class="page"><p class="hint">${edit ? `Green = on the ${esc(b.name)} roster. Click a character to put it on or take it off. Drag a player's name to another place or role.` : `Green = on the ${esc(b.name)} roster.`}</p>${ROLES.map(([r, label]) => { const l = ps.filter(p => (p.role || "range") === r); return `<div class="rh" data-r="${r}">${label} <span class="dim">${l.length}</span>${edit ? `<button data-a="newp" data-r="${r}">+ Player</button>` : ""}</div>${l.map(p => { const i = ps.indexOf(p); return `<div class="pp" data-p="${i}" data-m="pp"><b data-d="pp">${esc(personName(p))}</b>${p.chars.map((c, j) => `<button data-a="char" data-m="char" data-p="${i}" data-c="${j}" class="${onRoster(b, c) >= 0 ? "in" : ""}">${cname(c)}</button>`).join("")}</div>`; }).join("")}`; }).join("")}</div>${rosterPanel(b)}</div>`;
}
function personMenu(p, e) {
  return [{ title: esc(personName(p)) }, B1("Add character", () => setTimeout(() => newChar(e.clientX, e.clientY, n => pchange(() => p.chars.push(n))))), SUB("Role", () => ROLES.map(([r, l]) => RAD(l, () => p.role === r, () => pchange(() => { p.role = r; })))), raidGroupSub(B(), p),
    B1(p.nick ? "Change nickname" : "Add nickname", () => prompt1("Nickname", p.nick, v => { const was = personName(p) === me, old = personName(p); pchange(() => { v ? p.nick = v : delete p.nick; }); renameOwn(old, personName(p)); if (was) { me = personName(p); mem.set("me", me); render(); } })), RED("Remove player", () => pchange(() => plan.data.players.splice(plan.data.players.indexOf(p), 1)))];
}
function charMenu(p, j) {
  const c = p.chars[j], all = plan.data.players, drop = () => { if (!p.chars.length) all.splice(all.indexOf(p), 1); };
  return [{ title: cname(c) }, ...plan.data.groups.flatMap(g => { const bs = seasonBosses(season(), g), off = bs.filter(b => onRoster(b, c) < 0), on = bs.filter(b => onRoster(b, c) >= 0); return [B1(`Put on every ${esc(g.name)} boss`, () => change(() => off.forEach(b => b.roster.push(c)), off)), B1(`Take off every ${esc(g.name)} boss`, () => change(() => on.forEach(b => b.roster.splice(onRoster(b, c), 1)), on))]; }), "-",
    p.chars.length > 1 && B1("Split off as another player", () => pchange(() => all.push({ role: p.role, chars: p.chars.splice(j, 1) }))), SUB("Belongs to", () => all.filter(x => x !== p).map(x => B1(esc(personName(x)), () => pchange(() => { x.chars.push(p.chars.splice(j, 1)[0]); drop(); })))), RED("Remove character", () => pchange(() => { p.chars.splice(j, 1); drop(); }))];
}

/* ------------------------------------------------------------------ the Northern Sky note, the same as ns.BuildNote in the addon */
function buildNote(b, g = G()) {
  const tl = timeline(b), out = [`EncounterID:${b.enc};Name:${b.name} ${g.name};Difficulty:${plan.data.difficulty || "Mythic"}`];
  const bare = l => l.names.map(nm).join(" "), num2 = v => String(+(+v).toFixed(2)), plain = t => t.replace(/[;|\n]/g, " ");
  const block = (type, first, last) => {
    const ls = b.sections.filter(s => s.type === type).flatMap(s => (s.lines || []).flatMap(l => l.names.length ? [bare(l)] : type === "soakgroups" ? ["-"] : []));
    if (ls.length) out.push(first, ...ls, last);
  };
  block("kicks", "intstart", "intend"); block("soakgroups", "transitionStart", "transitionEnd");
  for (const s of b.sections) if (s.type === "note") {
    out.push(s.title); for (const l of s.lines || []) if (l.names.length || l.note) out.push((l.label ? l.label + " - " : "") + bare(l) + (l.note ? ` (${l.note})` : ""));
  }
  const by = new Map();
  for (const s of b.sections) for (const l of s.lines || []) if (l.links && !l.mute && l.names.length) for (const k of l.links) for (const t of linkTimes(k, tl)) {
    const text = l.say || s.title + (l.label ? " " + l.label : ""), lead = l.lead || 8, spell = l.sid || k.spell, id = [k.ph, t, text, spell, lead, l.x || ""].join("^");
    if (!by.has(id)) by.set(id, { t, ph: k.ph, text, spell, lead, x: l.x, names: new Set() }); for (const n of l.names) by.get(id).names.add(nm(n));
  }
  for (const r of [...by.values()].sort((x, y) => x.ph - y.ph || x.t - y.t || (x.text < y.text ? -1 : x.text > y.text ? 1 : 0)))
    out.push(`time:${num2(Math.max(1, r.t))};ph:${num2(r.ph)};tag:${[...r.names].join(" ")};text:${plain(r.text)};${r.spell > 0 ? `spellid:${r.spell};` : ""}dur:${Math.floor(r.lead)};${r.x ? r.x + ";" : ""}`);
  for (const e of [...b.events].sort((x, y) => x.ph - y.ph || x.t - y.t)) if (!e.off && e.names.length && remindable(e)) {
    const [nt, nx] = noteParts(e); out.push(`time:${num2(e.t)};ph:${num2(e.ph)};tag:${bare(e)};${nt ? `text:${plain(nt)};` : ""}${e.spell ? `spellid:${e.sid || e.spell};` : ""}${nx ? nx + ";" : ""}`); }
  if (b.extra) out.push(b.extra);
  return out.join("\n") + "\n";
}

/* ------------------------------------------------------------------ text for the game */
async function pipe(bytes, stream) { return new Uint8Array(await new Response(new Blob([bytes]).stream().pipeThrough(stream)).arrayBuffer()); }
const b64 = z => { let s = ""; for (let i = 0; i < z.length; i += 4096) s += String.fromCharCode(...z.subarray(i, i + 4096)); return btoa(s); };
// What goes along: { assign, group, personal, roster }. A text without the whole plan starts differently, so addons before 2.8 refuse it.
const wholePlan = p => !!(p.assign && p.group && p.roster), anyShared = p => !!(p.assign || p.group || p.roster);
// Puts the parts of one boss on another. A boss that is empty there changes nothing. The same as in the addon.
function giveParts(from, to, parts) {
  let got = false; const take = (...ks) => { for (const k of ks) if (from[k] != null) to[k] = from[k]; else delete to[k]; };
  if (parts.assign && (from.sections.length || from.extra)) { take("sections", "segments", "starts", "extra"); to.nextId = Math.max(to.nextId || 0, from.nextId || 0); got = true; }
  if (parts.group && (from.events.length || from.rows?.length)) { take("events", "rows"); got = true; }
  if (got) { for (const c of from.custom) if (!to.custom.some(x => same(x, c))) to.custom.push(c); if (from.phases) to.phases = from.phases; }
  if (parts.roster && from.roster.length) { take("roster", "subs"); got = true; }
  if (got && !from.gone) delete to.gone;
  return got;
}
function partOf(d, parts) {
  const out = { v: 2, id: d.id, difficulty: d.difficulty, players: [], playersRev: d.playersRev };
  if (parts.roster) { out.players = d.players; if (d.order) { out.order = d.order; out.orderRev = d.orderRev; } }
  out.groups = d.groups.map(g => ({ name: g.name, bosses: g.bosses.map(b => { const n = newBoss(b.name, b.enc); giveParts(b, n, parts); n.rev = b.rev; for (const k of ["season", "gone"]) if (b[k] != null) n[k] = b[k]; return n; }) }));
  return out;
}
async function toGame(parts = SHARED) {
  const out = { parts }; if (anyShared(parts)) out.data = wholePlan(parts) ? plan.data : partOf(copy(plan.data), parts); if (parts.personal) out.personal = fullOwn();
  return (wholePlan(parts) ? WEB : PARTIAL) + b64(await pipe(new TextEncoder().encode(JSON.stringify(out)), new CompressionStream("gzip")));
}
// The plan in a text, with .parts and .personal. One with only somebody's own reminders has no .data.
async function fromGame(text) {
  text = text.replace(/\s/g, ""); const start = [WEB, PARTIAL].find(x => text.startsWith(x)); if (!start) return null;
  try {
    const z = Uint8Array.from(atob(text.slice(start.length)), c => c.charCodeAt(0)), kind = z[0] === 0x1f && z[1] === 0x8b ? "gzip" : z[0] === 0x78 ? "deflate" : "deflate-raw";
    const raw = JSON.parse(new TextDecoder().decode(await pipe(z, new DecompressionStream(kind)))), parts = {};
    for (const [k] of PARTS) if (raw.parts ? raw.parts[k] === true : start === WEB && k !== "personal") parts[k] = true;
    const p = anyShared(parts) ? tidy(raw) : {}; if (!p || !Object.keys(parts).length) return null;
    return Object.assign(p, { parts, personal: parts.personal ? readOwn(raw.personal) : {} });
  } catch { return null; }
}
// Returns what to tell the reader, or null when nothing was taken.
function takeIn(p, want) {
  const parts = {}; for (const [k] of PARTS) if (p.parts[k] && want[k]) parts[k] = true;
  if (!Object.keys(parts).length) return ["Nothing you ticked is in that text."];
  if (!plan && !anyShared(parts)) return ["Import a plan first, then your own reminders."];
  const was = plan && copy(plan.data), mineWas = copy(own), said = []; let { parts: _, personal, ...code } = p; let shared = false;
  if (anyShared(parts) && (!plan || wholePlan(parts))) {
    shared = true; if (!wholePlan(parts)) { code.data = partOf(code.data, parts); fillBosses(code.data); }
    if (plan && plan.data.id === code.data.id) { const n = mergePlan(plan, code); said.push(n ? "Imported." : "The page already had the newest version of every boss."); if (!n) shared = "same"; } else { plan = code; enc = 0; said.push("Imported."); }
  } else if (anyShared(parts)) {
    const touched = [], d = code.data;
    d.groups.forEach((g, i) => { const to = plan.data.groups[i] ||= { name: g.name, bosses: [] }; for (const b of g.bosses) { let m = to.bosses.find(x => x.enc === b.enc); const isNew = !m; if (isNew) m = { ...newBoss(b.name, b.enc), ...(b.season ? { season: b.season } : {}) }; if (!giveParts(b, m, parts)) continue; if (isNew) to.bosses.push(m); follow(m); touched.push(m); } });
    for (const b of touched) b.rev = Math.max(now(), (b.rev || 0) + 1);
    if (parts.roster && d.players.length) { plan.data.players = d.players; plan.data.playersRev = Math.max(now(), (plan.data.playersRev || 0) + 1); }
    if (parts.roster && d.order) { plan.data.order = d.order; plan.data.orderRev = Math.max(now(), (plan.data.orderRev || 0) + 1); }
    fillBosses(plan.data); if (parts.assign || parts.group) for (const k of ["spells", "times", "casts", "art"]) plan[k] = code.made > plan.made ? { ...plan[k], ...code[k] } : { ...code[k], ...plan[k] };
    shared = true; said.push(`${touched.length} boss page(s) updated.`);
  }
  if (parts.personal) index(), pickOwn();
  if (parts.personal && !mine) said.push("Pick your name under I am, then import again for your own reminders.");
  else if (parts.personal) { personal = onlyMine(personal); Object.assign(own, copy(personal)); keepOwn(); const got = Object.entries(personal).filter(([, v]) => v.events.length).map(([k, v]) => `${esc(plan.data.groups.flatMap(g => g.bosses).find(x => x.enc === +k)?.name || k)} ${v.events.length}`); said.push(got.length ? `Your own reminders: ${got.join(", ")}.` : "No own reminders in it."); }
  if (was || parts.personal) { const entry = parts.personal ? { mine: mineWas, ...(shared === true && was ? { data: was } : {}) } : shared === true && was; if (entry) undo.push(entry); } if (shared === true && !was) undo = [];
  if (shared) changed(); else render();
  return [said.join(" "), true];
}
const partBoxes = on => `<div class="parts">${PARTS.map(([k, t]) => `<label><input type="checkbox" name="${k}"${on[k] ? " checked" : ""}><span>${t}</span></label>`).join("")}</div>`;
const ticked = f => Object.fromEntries(PARTS.filter(([k]) => f.elements[k].checked).map(([k]) => [k, true]));
function exportDialog() {
  const d = dialog(`<h2>Export</h2><p>Tick what you want to send along, then press Copy. In WoW: /gna, More, Import. It can be imported on this page too.</p>${partBoxes(mem.get("exports", SHARED))}<textarea spellcheck="false" readonly></textarea><div class="bt"><button class="go">Copy</button><button type="button" data-x>Close</button></div>`, true), t = d.$("textarea"); let turn = 0;
  const fill = async () => { const mine1 = ++turn, p = ticked(d.f), text = Object.keys(p).length ? await toGame(p) : ""; if (mine1 === turn) { t.value = text; d.$(".go").disabled = !text; } };
  d.$(".parts").onchange = () => { mem.set("exports", ticked(d.f)); fill(); }; d.f.onsubmit = e => { e.preventDefault(); if (t.value) copyBox(t.value, d, t); };
  return fill();
}
function importDialog() {
  const d = dialog(`<h2>Import</h2><p>In WoW: /gna, More, Export, then Ctrl+C. Tick what to take from it. A whole plan updates each boss where it is newer. Single parts replace yours on the bosses in it.</p>${partBoxes({ ...SHARED, personal: true })}<textarea spellcheck="false"></textarea><div class="bt"><button class="go">Import</button><button type="button" data-x>Close</button></div>`, true), t = d.$("textarea"); t.focus();
  const bad = x => { say(x, true); d.$("p").innerHTML = `<span style="color:#ffb040">${x}</span>`; };
  d.f.onsubmit = async e => { e.preventDefault(); const want = ticked(d.f), p = await fromGame(t.value); if (!p) return bad("That isn't an exported plan, or part of it is missing. Copy it again."); const [text, ok] = takeIn(p, want); if (!ok) return bad(text); d.close(); say(text); };
}

/* ------------------------------------------------------------------ saving to the repository this page is served from */
const REPO = (() => { const m = /^([\w-]+)\.github\.io$/.exec(location.hostname), dir = location.pathname.split("/")[1]; return m ? `${m[1]}/${dir && !dir.includes(".") ? dir : location.hostname}` : null; })();
const canSave = () => !!mem.get("key") || !REPO;
const API = () => `https://api.github.com/repos/${REPO}/contents/plan.js`;
const planFile = () => "// The plan. Written by the page's Save button.\nwindow.GNA_PLAN = " + JSON.stringify(plan) + ";\n";
const readFile = text => { const i = text.indexOf("{"), j = text.lastIndexOf("}"); return i < 0 ? null : tidy(JSON.parse(text.slice(i, j + 1))); };
async function online(auth) {
  const r = await fetch(API() + "?t=" + Date.now(), { headers: { Accept: "application/vnd.github+json", ...(auth ? { Authorization: "Bearer " + auth } : {}) }, cache: "no-store" });
  if (r.status === 404) return { sha: undefined, plan: null }; if (!r.ok) throw r.status;
  const j = await r.json(), bytes = Uint8Array.from(atob((j.content || "").replace(/\s/g, "")), c => c.charCodeAt(0));
  return { sha: j.sha, plan: readFile(new TextDecoder().decode(bytes)) };
}
async function save(tries = 3) {
  if (!REPO) return textDialog("Saving", "This copy isn't online yet, so there is nowhere to save it to. Your changes stay in this browser. To keep them in a file, replace everything in plan.js with this text.", planFile(), "Copy", copyBox);
  const k = mem.get("key");
  if (!k) return prompt1("Editor key", "", v => { if (v) { mem.set("key", v); save(); } }, "Only needed once in this browser. Whoever runs this page can give you one.");
  say("Saving...");
  try {
    const on = await online(k); if (on.plan && on.plan.data.id === plan.data.id) mergePlan(plan, on.plan);
    const r = await fetch(API(), { method: "PUT", headers: { Accept: "application/vnd.github+json", Authorization: "Bearer " + k }, body: JSON.stringify({ message: "Plan update", content: b64(new TextEncoder().encode(planFile())), sha: on.sha }) });
    if (r.status === 409 && tries) return save(tries - 1); if (!r.ok) throw r.status;
    dirty = false; mem.set("draft", null); render(); say("Saved. Everyone sees it when they open or refresh the page.");
  } catch (e) {
    if (e === 401 || e === 403 || e === 404) { mem.set("key", null); say("That editor key doesn't work, or it ran out. Press Save to type another one.", true); } else say("Saving didn't work. Your changes are still here, try again in a moment.", true);
  }
}
function copyBox(text, d, t) {
  t.select(); const ok = () => { d.close(); say("Copied."); };
  navigator.clipboard?.writeText ? navigator.clipboard.writeText(text).then(ok, () => document.execCommand("copy") && ok()) : document.execCommand("copy") && ok();
}
async function refresh() {
  if (!REPO || document.hidden || now() - (refresh.at || 0) < 120) return; refresh.at = now();
  try { const on = await online(mem.get("key")); if (!on.plan) return; if (!plan || !dirty && on.plan.data.id !== plan.data.id) plan = on.plan; else if (on.plan.data.id !== plan.data.id || !mergePlan(plan, on.plan)) return; render(); } catch { /* the copy that came with the page is shown */ }
}

/* ------------------------------------------------------------------ clicks, menus and drags by name */
const secOf = el => find(B(), el.closest("[data-s]")?.dataset.s, el.closest("[data-l]")?.dataset.l);
const under = el => { const r = el.getBoundingClientRect(); return [r.left, r.bottom]; };
const ACT = {
  none() {}, theme() { mem.set("theme", mem.get("theme") === "gn" ? null : "gn"); render(); }, tab(d) { tab = d.tab; render(); }, edit() { edit = !edit; render(); }, undo: takeBack, save: () => save(), zoom: d => zoom(+d.by),
  boss(d) { enc = +d.enc; render(); }, fold(d) { folded[d.k] ? delete folded[d.k] : folded[d.k] = 1; mem.set("folded", folded); render(); },
  peek(d, el) { const k = openKey(secOf(el).s); opened.has(k) ? opened.delete(k) : opened.add(k); render(); },
  season(d) { const to = season() + +d.by; if (!SEASONS[to - 1]) return; const bs = seasonBosses(to, G(), true); if (!bs.length) return; ACT.last = { ...ACT.last, [season()]: enc }; enc = (B(ACT.last[to] || 0) || bs[0]).enc; render(); },
  group(d, el) {
    const gs = plan.data.groups, can = edit || canSave();
    menu(...under(el), [...gs.map((g, i) => RAD(esc(g.name), () => group === i + 1, () => { group = i + 1; render(); })), ...(can ? ["-", gs.length < 8 && SUB("Add G" + (gs.length + 1), () => [["Empty"], ...gs.map(g => ["Copy of " + esc(g.name), g])].map(([t, g]) => B1(t, () => { change(() => { const n = { name: "G" + (gs.length + 1), bosses: (g || gs[0]).bosses.map(b => ({ ...(g ? copy(b) : newBoss(b.name, b.enc)), rev: now(), ...(b.gone ? { gone: true } : {}) })) }; group = plan.data.groups.push(n); }, [], true); }))),
      B1("Rename " + esc(G().name), () => prompt1("Group name", G().name, v => v && change(() => { G().name = v.slice(0, 20); }, [], true)))] : [])]);
  },
  ev(d) { if (!edit) return; const { e, n, b } = T.acts[d.t]; change(() => switchEvent(b, e, n, !!e.off), [b]); },
  spells(d) { if ((edit || d.own) && !isToken(d.n)) spellWindow(d.n, d.own ? ownB(B()) : B()); },
  row(d, el) { if (!edit) return; const { s, l } = secOf(el); if (l) { pickRow(s, l); render(); } },
  pick(d) { if (!edit || tab !== "boss") return; const f = selRow(B()); if (!f.l) return say("Click a row first, then click players to put them in it. Or drag a player onto a row.", true); change(() => { const i = f.s.type === "kicks" ? -1 : f.l.names.findIndex(n => key(n) === key(d.n)); i < 0 ? f.l.names.push(d.n) : f.l.names.splice(i, 1); }); },
  addrow(d, el) { const { s } = secOf(el); change(() => { const l = newLine(B()); s.lines.push(l); pickRow(s, l); }); },
  newseg() { newSegment(B()); }, bygroup() { mem.set("bygroup", mem.get("bygroup") ? null : 1); render(); },
  newbox(d, el) { menu(...under(el), newBoxMenu(B(), d.ph)); }, open(d, el) { openDiagram(secOf(el).s.id); },
  addto(d, el) { const b = B(); menu(...under(el), playersSub(n => { if (onRoster(b, n) < 0) change(() => b.roster.push(n)); })); },
  copyroster(d, el) { const b = B(), o = seasonBosses().filter(x => x !== b), go = bs => { change(() => bs.forEach(x => { x.roster = [...b.roster]; }), bs); say(`Roster copied to ${bs.length} boss(es).`); }; menu(...under(el), [B1("Every boss", () => go(o)), ...o.map(x => B1(esc(x.name), () => go([x])))]); },
  cell(d, el) { if (!edit) return; const p = plan.data.players[d.p], b = B(+d.enc); p.chars.length > 1 ? menu(...under(el), cellMenu(b, p)) : putIn(b, p, inOn(b, p).length ? null : p.chars[0]); },
  char(d) { if (!edit) return; const b = B(), c = plan.data.players[d.p].chars[d.c], i = onRoster(b, c); change(() => { i < 0 ? b.roster.push(c) : b.roster.splice(i, 1); }); },
  newp(d, el) { newChar(...under(el), n => pchange(() => plan.data.players.push({ role: d.r, chars: [n] }))); },
  addcd(d, el) { const b = B(); menu(...under(el), cooldownSub(b, (n, sp, tx) => prompt1("Fight time", "", v => { const t = parseTime(v); if (t != null) addEvent(b, t, n, sp, tx); }, "As on the ruler, for example 4:25."))); },
  addcast() {
    const b = B();
    prompt1("Spell ID or name", "", async v => {
      if (!v) return; const id = +v || 0; if (id && !known[id]) await ask(id); const name = id ? spellName(id) : v;
      prompt1("Cast times of " + name, "", w => { const ts = parseTimes(w), tl = timeline(b); if (ts.length) change(() => { const by = {}; for (const t of ts) { const [ph, at] = phaseAt(tl, t); if (!by[ph]) b.custom.push(by[ph] = { spell: id, name, ph, times: [] }); by[ph].times.push(at); } }); }, "Fight times as on the ruler, with spaces between. For example 0:20 1:05 4:50.");
    }, "For a spell that isn't on the timeline yet.");
  },
  allcasts() { mem.set("all", mem.get("all") ? null : 1); render(); },
  note() { const b = B(); textDialog(`Note: ${b.name} ${G().name}`, "For Northern Sky Raid Tools, the same text as Copy note in the game. Paste it into a new shared reminder there.", buildNote(b), "Copy", copyBox); },
  copy: () => exportDialog(), paste: () => importDialog(),
  discard() { const d = dialog(`<h2>Discard your changes?</h2><p>The page goes back to the last saved version.</p><div class="bt"><button class="go">Discard</button><button type="button" data-x>Cancel</button></div>`); d.f.onsubmit = e => { e.preventDefault(); d.close(); mem.set("draft", null); dirty = false; undo = []; plan = tidy(copy(window.GNA_PLAN || null)); refresh.at = 0; render(); refresh(); }; },
  dclose: closeDiagram, dmark: d => addObject(toolObject(d)), dicon: d => addObject(toolObject(d)), dnpc: (d, el) => addObject(toolObject({ ...d, title: el.title })), dadd: d => addObject(toolObject(d)),
  dtext: () => prompt1("Text", "", v => v && addObject({ k: "text", text: v, s: 46 })), dspell: () => spellPick("Spell ID or name", id => addObject({ k: "icon", n: id, s: 60 })),
  dplayer(d, el) { const like = diaNow().p.objs.filter(o => o.k === "player").at(-1) || {}; menu(...under(el), assignSub(diaNow().b, n => addObject({ k: "player", text: n, s: like.s || 44, ...(like.show ? { show: like.show } : {}), ...(like.f ? { f: like.f } : {}) }))); },
  drow(d, el) { const { b } = diaNow(), ss = b.sections.filter(s => s.lines?.length); menu(...under(el), ss.length ? ss.map(s => SUB(esc((s.phase ? s.phase + ": " : "") + s.title), () => [s.lines.length > 1 && B1("All rows", () => diaChange(p => { s.lines.forEach((l, i) => p.objs.push({ k: "row", x: 120 + Math.floor(i / 10) * 180, y: 50 + i % 10 * Math.min(55, (p.h - 60) / 10), s: 32, sec: s.id, line: l.id })); chooseMany([p.objs.length - 1]); })), ...s.lines.map((l, i) => B1(`${esc(l.label || "Row " + (i + 1))} <span class="dim">${esc(l.names.slice(0, 3).map(nm).join(", "))}</span>`, () => addObject({ k: "row", s: 36, sec: s.id, line: l.id })))])) : [{ title: "This boss has no assignment rows yet" }]); },
  dbg: (d, el) => menu(...under(el), backgroundSub()), dmove() { dia.moveBg = !dia.moveBg; drawDiagram(); },
};
const MENU = {
  boss(d) { const b = B(+d.enc); return [{ title: esc(b.name) }, B1("Rename", () => prompt1("Boss name", b.name, v => v && change(() => { b.name = v; }, [b]))), SUB("Your jobs", () => [["Show every row", true], ["Show none"]].map(([t, v]) => B1(t, () => change(() => b.sections.forEach(s => (s.lines || []).forEach(l => { v ? l.job = true : delete l.job; })), [b])))), ...plan.data.groups.map((g, i) => i !== group - 1 && B(b.enc, g) && B1("Copy all boxes to " + esc(g.name), () => change(() => { const to = B(b.enc, g), ss = [...new Set([...segments(to), ...segments(b)])]; copySections(b.sections, to); to.segments = ss; if (b.starts) to.starts = { ...b.starts, ...to.starts }; }, [B(b.enc, g)]))), RED("Remove boss", () => change(() => { b.gone = true; }, [b]))]; },
  season: () => { const gone = G().bosses.filter(b => b.gone), n = season(); return [{ title: "Add a boss" }, ...gone.map(b => B1(esc(b.name), () => { enc = b.enc; change(() => { delete b.gone; }, [b]); })), B1("By encounter ID", () => prompt1("Encounter ID", "", v => +v && prompt1("Boss name", "", name => { if (!name) return; let b = G().bosses.find(x => x.enc === +v); change(() => { if (!b) G().bosses.push(b = { ...newBoss(name, +v), season: n }); delete b.gone; }, []); b.rev = now(); enc = +v; render(); })))]; },
  page: (d, el, e) => { let ph; for (const s of document.querySelectorAll(".stage")) if (e.clientY >= s.getBoundingClientRect().top - 28) ph = s.dataset.ph; return [{ title: "New box" + (ph ? " in " + esc(ph) : "") }, ...newBoxMenu(B(), ph), "-", B1("New segment", () => newSegment(B(), ph))]; }, seg: d => segmentMenu(B(), d.ph),
  row: (d, el) => { const { s, l } = secOf(el); return rowMenu(B(), s, l); }, chip: (d, el) => { const { s, l } = secOf(el); return chipMenu(B(), s, l, +d.i); }, box: (d, el) => boxMenu(B(), secOf(el).s),
  rp: d => { const b = B(), p = person(d.n); return isToken(d.n) ? null : [{ title: cname(d.n) }, ...jobsSub(b, d.n), B1("Swap this player out", () => swapDialog(d.n)), p?.chars.length > 1 && SUB("Play another character here", () => p.chars.filter(c => key(c) !== key(d.n)).map(c => B1(cname(c), () => change(() => swapOnBoss(b, d.n, c)))))]; },
  lane: (d, el, e) => { const b = B(), t = Math.max(0, Math.round(laneTime(e))), tl = timeline(b), can = edit || canSave(); return [{ title: `${time(t)}, ${phName(phaseAt(tl, t)[0])}` }, remindMe(b, (n, sp, tx) => addEvent(ownB(b), t, n, sp, tx)), ...(can ? ["-", ...cooldownSub(b, (n, sp, tx) => addEvent(b, t, n, sp, tx))] : [])]; },
  player: d => playerMenu(d.own ? ownB(B()) : B(), d.n), ev: d => T.acts[d.t].menu(), ph: d => phaseMenu(B(), +d.i), cell: d => cellMenu(B(+d.enc), plan.data.players[d.p]), pp: (d, el, e) => personMenu(plan.data.players[d.p], e), char: d => charMenu(plan.data.players[d.p], +d.c),
};
const DRAG = {
  boss(e, el) { const id = +el.dataset.enc; carry(e, esc(B(id).name), to => { const t = to?.closest(".mx [data-enc]"); if (t) moveBoss(id, +t.dataset.enc); }); },
  box: (e, el) => e.target.closest("button") || arrange(e, secOf(el).s, "move"), size: (e, el) => arrange(e, secOf(el).s, "size"),
  chip(e, el) { const { s, l } = secOf(el), i = +el.dataset.i; dropName(e, l.names[i], { s, l, i }); },
  ph(e, el) {
    const b = B(), tl = timeline(b), i = +el.dataset.i; if (!i) return;
    const was = b.phases, grab = tl.stops[i].at - laneTime(e), len = T.len; let last;
    drag(e, ev => { const t = Math.max(tl.stops[i - 1].at + 1, Math.round(laneTime(ev) + grab)); if (t === last) return; last = t; b.phases = movedTo(tl, i, t); drawTime(b, true, len); }, (ev, moved) => { was ? b.phases = was : delete b.phases; if (last != null && moved) change(() => { b.phases = movedTo(tl, i, last); }); else drawTime(); });
  },
  ev(e, el) {
    const { e: a, n, b } = T.acts[el.dataset.t], was = fight(T.tl, a.ph, a.t).at, grab = was - laneTime(e), dup = e.altKey; let t, it = el;
    drag(e, ev => {
      const to = Math.max(0, Math.round(laneTime(ev) + grab)); if (to === t) return; t = to;
      if (dup && it === el) { it = el.cloneNode(true); it.classList.add("dup"); el.after(it); } // the original stays where it is
      it.style.left = t * T.pps + "px"; closeUp(a, n, t, dup, ev.clientX, el.getBoundingClientRect().top + 10); cross(0, 0, t);
    }, (ev, moved) => {
      if (t == null) return; closeUp(); $("#cross").hidden = true; if (!moved || dup && t === was || !b.events.includes(a)) return drawTime();
      const tl = T.tl; change(() => { let x = a; if (dup) b.events.push(x = { ...copy(a), names: [n] }); else x = ownEvent(b, a, n); moveEvent(x, tl, t); }, [b]);
    });
  },
  tool(e, el) { const o = toolObject({ ...el.dataset, title: el.title }); carry(e, el.innerHTML.length > 60 ? `<span style="display:block;width:30px;height:30px">${el.innerHTML.replace("<img", `<img width="30"`)}</span>` : el.innerHTML, (to, ev) => { if (!to?.closest("#canvas")) return; const r = $("#canvas").getBoundingClientRect(), k = 1000 / r.width; addObject(o, (ev.clientX - r.left) * k, (ev.clientY - r.top) * k); }); },
  h: (e, el) => dragObject(e, APPLY[el.dataset.h]),
  canvas(e) {
    const d = diaNow(), c = $("#canvas"), k = 1000 / c.clientWidth, p = d.p;
    if (dia.moveBg) { const x0 = p.bx || 0, y0 = p.by || 0, im = c.querySelector(".pic>img"); let x = x0, y = y0; return drag(e, ev => { x = x0 + (ev.clientX - e.clientX) * k; y = y0 + (ev.clientY - e.clientY) * k; if (im) { im.style.left = u(x); im.style.top = u(y); } }, (ev, m) => m && diaChange(q => { q.bx = x; q.by = y; })); }
    const el = e.target.closest("[data-o]"), i = el ? +el.dataset.o : null;
    if (i == null) { if (!e.shiftKey) { chooseMany([]); handles(); } return; }
    if (e.shiftKey) chooseMany(isChosen(i) ? chosen().filter(x => x !== i) : [i, ...chosen()]); else if (!isChosen(i)) chooseMany([i]);
    handles(); if (isChosen(i)) dragChosen(e, () => { if (!e.shiftKey && dia?.also) { chooseMany([i]); handles(); } });
  },
  pp(e, el) {
    const ps = plan.data.players, p = ps[el.closest(".pp").dataset.p];
    carry(e, esc(personName(p)), to => { const at = to?.closest(".pp"), h = to?.closest(".rh"); if (!at && !h) return; const q = at && ps[at.dataset.p]; if (q === p) return; pchange(() => { ps.splice(ps.indexOf(p), 1); ps.splice(q ? ps.indexOf(q) : ps.length, 0, p); p.role = q ? q.role : h.dataset.r; }); });
  },
  split(e) { const h = $("#up").offsetHeight; drag(e, ev => { mem.set("split", Math.max(44, h + ev.clientY - e.clientY)); splitPanes(); }); },
  pan(e, el) { const off = view.off, pane = el.closest(".pane"), top = pane.scrollTop; drag(e, ev => { pan(off - (ev.clientX - e.clientX)); pane.scrollTop = top - (ev.clientY - e.clientY); }); },
  hs(e, el) { const r = el.getBoundingClientRect(), off = view.off; drag(e, ev => pan(off + (ev.clientX - e.clientX) / r.width * T.full)); },
};
const FREE = { split: 1, pan: 1, hs: 1 }; // works without Edit
function dropName(e, n, from) {
  carry(e, cname(n), to => {
    const chip = to?.closest(".chip"), row = to?.closest(".row[data-l]"), grp = !from && !isToken(n) && to?.closest(".grp"); if (grp) return moveToGroup(B(), n, +grp.dataset.g, to.closest(".rp[data-n]")?.dataset.n); if (!row) return; const t = secOf(row), i = chip && +chip.dataset.i;
    if (from && chip && t.l === from.l && i === from.i) return;
    change(() => {
      if (chip) { const other = t.l.names[i]; if (from && t.l === from.l) { from.l.names.splice(from.i, 1); from.l.names.splice(i, 0, n); } else { t.l.names[i] = n; if (from) from.l.names[from.i] = other; } }
      else { if (from) from.l.names.splice(from.i, 1); addName(t.s, t.l, n); }
    });
  });
}
document.addEventListener("dblclick", e => { if (tab === "timeline" && !dragged && e.target.closest("#dn .clip") && !e.target.closest(".ev,.pl")) addOnRow(e); });
document.addEventListener("pointermove", e => { if (tab !== "timeline" || e.pointerType === "touch" || zoomEl || !$("#cross")) return; e.target.closest?.(".tl") ? cross(e.clientX, e.clientY) : $("#cross").hidden = true; });
document.addEventListener("click", e => {
  if (dragged) return; const el = e.target.closest("[data-a]"); if (!el || e.target.closest("a")) return;
  ACT[el.dataset.a]?.(el.dataset, el, e);
});
function context(e) {
  if (e.target.closest(".menu,.dlg,input,textarea,a")) return false;
  if (dia) { const o = e.target.closest?.("#canvas [data-o]"); if (o && edit) { if (!isChosen(+o.dataset.o)) chooseMany([+o.dataset.o]); handles(); menu(e.clientX, e.clientY, dia.also ? [{ title: dia.also.size + " selected" }, ...doMenu()] : objectMenu(diaNow().o)); } return true; }
  const el = e.target.closest("[data-m]"); if (!el || !plan) return false;
  // One's own reminders need no key and no Edit.
  if (!edit && !canSave() && !(tab === "timeline" && (el.dataset.m === "lane" || el.dataset.m === "player" && el.dataset.own || el.dataset.m === "ev" && (T.acts[el.dataset.t].cast || T.acts[el.dataset.t].b?.personal)))) return false;
  if (edit && (el.dataset.m === "row" || el.dataset.m === "chip")) { const { s, l } = secOf(el); pickRow(s, l); const { clientX, clientY } = e, i = el.dataset.i; render(); menu(clientX, clientY, i != null ? chipMenu(B(), s, l, +i) : rowMenu(B(), s, l)); return true; }
  const items = MENU[el.dataset.m](el.dataset, el, e); if (items) menu(e.clientX, e.clientY, items); return true;
}
document.addEventListener("contextmenu", e => { if (context(e)) e.preventDefault(); });
document.addEventListener("pointerdown", e => {
  if (e.button) return;
  // Press and hold opens the menu on a touch screen.
  if (e.pointerType === "touch") { const x = e.clientX, y = e.clientY, t = setTimeout(() => { if (!menus.length && context(e)) dragged = true; }, 550), end = ev => { if (ev.type === "pointermove" && Math.hypot(ev.clientX - x, ev.clientY - y) < 8) return; clearTimeout(t); ["pointermove", "pointerup", "pointercancel"].forEach(n => removeEventListener(n, end)); if (ev.type !== "pointermove") setTimeout(() => { dragged = false; }); }; ["pointermove", "pointerup", "pointercancel"].forEach(n => addEventListener(n, end)); }
  if (e.target.closest(".menu,.veil")) return;
  if (dia && !edit && e.target.closest("#canvas")) return panView(e);
  const rp = edit && e.target.closest(".rp[data-n]"); if (rp && tab === "boss") return dropName(e, rp.dataset.n);
  const el = e.target.closest("[data-d]"); if (!el || !el.dataset.d || !edit && !FREE[el.dataset.d]) { if (!edit && e.target.closest(".clip,.ruler")) DRAG.pan(e, $("#up .clip")); return; }
  if (el.dataset.d !== "chip" && el.dataset.d !== "tool" && el.dataset.d !== "box") e.preventDefault();
  DRAG[el.dataset.d](e, el);
});
document.addEventListener("pointerover", e => { const el = e.target.closest?.(".ev"); if (dragged) return; if (!el || !T) return tip(); const r = el.getBoundingClientRect(); tip(T.acts[el.dataset.t].tip, r.left + 10, r.top); });
document.addEventListener("wheel", e => {
  if (!dia || !e.target.closest("#canvas")) return; e.preventDefault(); if (!edit) return zoomView(e); const up = e.deltaY < 0, f = up ? 1.1 : 1 / 1.1, c = $("#canvas"), k = 1000 / c.clientWidth;
  if (dia.moveBg) { const r = c.getBoundingClientRect(), x = (e.clientX - r.left) * k, y = (e.clientY - r.top) * k; return diaChange(p => { const o = p.z || 1, z = clamp(o * (up ? 1.15 : 1 / 1.15), .2, 12); p.bx = x - (x - (p.bx || 0)) * z / o; p.by = y - (y - (p.by || 0)) * z / o; p.z = z; }); }
  const el = e.target.closest("[data-o]"); if (!el) return; if (!isChosen(+el.dataset.o)) chooseMany([+el.dataset.o]);
  diaChange(p => { for (const i of chosen()) {
    const o = p.objs[i];
    if (e.ctrlKey && o.k === "player" && o.show !== "icon") o.f = clamp(Math.round(nameSize(o) * f * 2) / 2, 8, 90);
    else if (e.shiftKey && TURNS[o.k]) o.r = ((o.r || 0) + (up ? 345 : 15)) % 360;
    else if (o.k === "box") { o.w = clamp((o.w || 200) * f, 10, 1500); o.h = clamp((o.h || 100) * f, 10, 1500); } else { o.s = clamp(o.s * f, 8, 1200); if (o.show === "name" && o.f) o.f = clamp(o.f * f, 8, 90); }
  } });
}, { passive: false });
document.addEventListener("keydown", e => {
  if (e.target.closest?.("input,textarea,select")) return;
  if (e.key === "Escape") { if (menus.length) closeMenus(); else if (dia) closeDiagram(); }
  if ((e.ctrlKey || e.metaKey) && e.key === "z" && undo.length) { e.preventDefault(); takeBack(); }
  if (e.key === "Delete" && dia && edit && diaNow()?.o) diaChange(DO.del);
});
document.addEventListener("change", e => { if (e.target.id === "me") { me = e.target.value; mem.set("me", me || null); render(); } });
let sized; addEventListener("resize", () => { clearTimeout(sized); sized = setTimeout(() => plan && render(), 120); });
const fromHash = () => { const m = /^#g(\d+)-(\d+)(?:-(timeline|roster|players))?$/.exec(location.hash); if (m) { group = +m[1]; enc = +m[2]; tab = m[3] || "boss"; } };
addEventListener("hashchange", () => { fromHash(); render(); });
addEventListener("beforeunload", e => { if (dirty && REPO) e.preventDefault(); });
document.addEventListener("visibilitychange", refresh); setInterval(refresh, 180000);

plan = tidy(copy(window.GNA_PLAN || null));
// Changes from last time that weren't saved: kept where they are newer.
try { const d = tidy(mem.get("draft")); if (d && !plan) { plan = d; dirty = true; } else if (d && d.data.id === plan.data.id) { dirty = mergePlan(plan, d) > 0; if (!dirty) mem.set("draft", null); } } catch {}
fromHash(); render(); refresh();
})();

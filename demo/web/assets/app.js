/* ARES demo front-end. It performs NO orbital mechanics: every value comes from data/*.json, written by
   the ARES Fortran engine (demo/tools/build_demo_data.py). This file only looks values up, formats and
   draws them. Untrusted strings are inserted with textContent. */
"use strict";

const state = { pork: null, transfers: [], orbits: null, opps: null, valid: null, prov: null,
                sel: null, hover: null, cursor: { i: 0, j: 0 }, play: null, t: 0 };
const $ = (id) => document.getElementById(id);
const JD_UNIX0 = 2440587.5, TDB_UTC_S = 69.184;

/* ---------- formatting ---------- */
const utcDate = (jdTdb) => new Date(((jdTdb - JD_UNIX0) * 86400 - TDB_UTC_S) * 1000);
const fmtDate = (jdTdb) => utcDate(jdTdb).toISOString().slice(0, 10);
const fmt = (x, n = 3) => (x === null || x === undefined || !isFinite(x)) ? "—" : Number(x).toFixed(n);
const STATUS_TEXT = { 0: "OK", 1: "invalid input", 2: "did not converge", 3: "no solution",
                      4: "outside ephemeris span", 5: "data error", 8: "ill-conditioned transfer plane (status 8)" };
function el(tag, attrs = {}, text) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  if (text !== undefined) e.textContent = text;
  return e;
}
const svgEl = (tag, attrs = {}) => {
  const e = document.createElementNS("http://www.w3.org/2000/svg", tag);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  return e;
};
const css = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim();
function message(text) { $("msg").textContent = text; }

/* ---------- C3 classes (favourable = highest contrast against the surface, both themes) ---------- */
const C3_EDGES = [10, 11, 12.5, 15, 20, 30];
const C3_LABELS = ["< 10", "10–11", "11–12.5", "12.5–15", "15–20", "20–30"];
function c3Class(c3) { for (let k = 0; k < C3_EDGES.length; k++) if (c3 < C3_EDGES[k]) return k; return -1; }

/* ---------- data load ---------- */
async function load() {
  const names = ["porkchop_2026", "transfers", "orbits", "opportunities", "validation", "provenance"];
  try {
    const res = await Promise.all(names.map((n) => fetch(`data/${n}.json`).then((r) => {
      if (!r.ok) throw new Error(`${n}.json: HTTP ${r.status}`); return r.json(); })));
    [state.pork, , state.orbits, state.opps, state.valid, state.prov] = res;
    state.transfers = res[1].transfers;
  } catch (e) {
    message(`Data load failed: ${e.message}. Nothing is shown rather than placeholder values.`);
    return;
  }
  message(`Loaded engine data: ${state.prov.engine}, commit ${state.prov.git_commit}, built ${state.prov.built_utc}.`);
  initTabs(); initTheme(); initPorkchop(); initTransfers(); initOrbitPlayback(); initOpps(); initValidation();
  initProv(); initCommands();
  selectTransfer(0);
}

/* ---------- tabs ---------- */
function initTabs() {
  const tabs = [...document.querySelectorAll('[role="tab"]')];
  tabs.forEach((t, k) => {
    t.addEventListener("click", () => showTab(t.id));
    t.addEventListener("keydown", (e) => {
      if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
        const n = tabs[(k + (e.key === "ArrowRight" ? 1 : tabs.length - 1)) % tabs.length];
        n.focus(); showTab(n.id);
      }
    });
  });
}
function showTab(id) {
  document.querySelectorAll('[role="tab"]').forEach((t) => {
    const on = t.id === id;
    t.setAttribute("aria-selected", on ? "true" : "false");
    $(t.getAttribute("aria-controls")).hidden = !on;
  });
  if (id === "tab-mission") { drawPorkchop(); drawOrbit($("orbit"), state.sel); }
  if (id === "tab-opps") drawOppOrbit();
}

/* ---------- theme ---------- */
function initTheme() {
  const order = ["system", "dark", "light"];
  let cur = "system";
  try { cur = localStorage.getItem("ares-theme") || "system"; } catch (_) { /* storage unavailable */ }
  const apply = () => {
    if (cur === "system") document.documentElement.removeAttribute("data-theme");
    else document.documentElement.setAttribute("data-theme", cur);
    $("theme-name").textContent = cur;
    drawPorkchop(); drawOrbit($("orbit"), state.sel); drawOppOrbit();
  };
  $("theme-toggle").addEventListener("click", () => {
    cur = order[(order.indexOf(cur) + 1) % order.length];
    try { localStorage.setItem("ares-theme", cur); } catch (_) { /* ignore */ }
    apply();
  });
  matchMedia("(prefers-color-scheme: dark)").addEventListener("change", apply);
  state.applyTheme = apply;
  apply();
}

/* ---------- porkchop ---------- */
const PAD = { l: 64, r: 16, t: 10, b: 44 };
function pcGeom() {
  const cv = $("porkchop"), r = cv.getBoundingClientRect(), P = state.pork;
  return { cv, w: r.width, h: r.height, cw: (r.width - PAD.l - PAD.r) / P.n_dep, ch: (r.height - PAD.t - PAD.b) / P.n_tof };
}
function cell(i, j) {
  const P = state.pork, k = j * P.n_dep + i;
  return { i, j, k, jdDep: P.jd_dep0_tdb + i * P.dep_step_days, tof: P.tof0_days + j * P.tof_step_days,
           c3: P.c3[k], vinf: P.vinf_arr[k], dv: P.dv_total[k], dla: P.dla[k], rla: P.rla[k], angle: P.angle[k],
           status: P.status[k] };
}
function drawPorkchop() {
  if (!state.pork || $("view-mission").hidden) return;
  const g = pcGeom(), P = state.pork, dpr = window.devicePixelRatio || 1;
  g.cv.width = Math.round(g.w * dpr); g.cv.height = Math.round(g.h * dpr);
  const ctx = g.cv.getContext("2d"); ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.fillStyle = css("--surface"); ctx.fillRect(0, 0, g.w, g.h);
  const cols = ["--c1", "--c2", "--c3", "--c4", "--c5", "--c6"].map(css);
  const neutral = css("--axis");
  for (let j = 0; j < P.n_tof; j++) for (let i = 0; i < P.n_dep; i++) {
    const c = cell(i, j);
    const x = PAD.l + i * g.cw, y = g.h - PAD.b - (j + 1) * g.ch;
    if (c.status !== 0) { ctx.fillStyle = neutral; ctx.fillRect(x, y, g.cw + 0.5, g.ch + 0.5); continue; }
    const k = c3Class(c.c3); if (k < 0) continue;            // C3 >= 30: not drawn (legend says so)
    ctx.fillStyle = cols[k]; ctx.fillRect(x, y, g.cw + 0.5, g.ch + 0.5);
  }
  // axes
  ctx.strokeStyle = css("--axis"); ctx.lineWidth = 1;
  ctx.beginPath(); ctx.moveTo(PAD.l, g.h - PAD.b + 0.5); ctx.lineTo(g.w - PAD.r, g.h - PAD.b + 0.5); ctx.stroke();
  ctx.beginPath(); ctx.moveTo(PAD.l - 0.5, PAD.t); ctx.lineTo(PAD.l - 0.5, g.h - PAD.b); ctx.stroke();
  ctx.fillStyle = css("--text-2"); ctx.font = `12px ${css("--font")}`; ctx.textAlign = "center";
  for (let i = 0; i < P.n_dep; i += 15) {
    const x = PAD.l + (i + 0.5) * g.cw;
    ctx.fillText(fmtDate(P.jd_dep0_tdb + i * P.dep_step_days), x, g.h - PAD.b + 16);
  }
  ctx.fillText("Departure date (UTC)", PAD.l + (g.w - PAD.l - PAD.r) / 2, g.h - 6);
  ctx.textAlign = "right";
  for (let j = 0; j < P.n_tof; j += 25) {
    const y = g.h - PAD.b - (j + 0.5) * g.ch;
    ctx.fillText(String(P.tof0_days + j * P.tof_step_days), PAD.l - 6, y + 4);
  }
  ctx.save(); ctx.translate(14, PAD.t + (g.h - PAD.t - PAD.b) / 2); ctx.rotate(-Math.PI / 2); ctx.textAlign = "center";
  ctx.fillText("Time of flight [days]", 0, 0); ctx.restore();
  // highlighted transfers inside this window: ring markers with direct labels
  ctx.textAlign = "left"; ctx.font = `12px ${css("--font")}`;
  state.transfers.forEach((t, n) => {
    const fi = (t.jd_dep_tdb - P.jd_dep0_tdb) / P.dep_step_days, fj = (t.tof_days - P.tof0_days) / P.tof_step_days;
    if (fi < 0 || fi > P.n_dep - 1 || fj < 0 || fj > P.n_tof - 1) return;
    const x = PAD.l + (fi + 0.5) * g.cw, y = g.h - PAD.b - (fj + 0.5) * g.ch;
    ctx.lineWidth = 4; ctx.strokeStyle = css("--marker-ring"); ctx.beginPath(); ctx.arc(x, y, 6, 0, 2 * Math.PI); ctx.stroke();
    ctx.lineWidth = 2; ctx.strokeStyle = css("--marker"); ctx.beginPath(); ctx.arc(x, y, 6, 0, 2 * Math.PI); ctx.stroke();
    const lab = n === 0 ? "ARES Type II optimum" : (t.label.includes("Type I at handbook") ? "Handbook Type I point" : "");
    if (lab) { ctx.fillStyle = css("--text"); ctx.fillText(lab, x + 10, y - 8); }
  });
  // keyboard cursor / selection outline
  const cur = state.cursor;
  ctx.lineWidth = 2; ctx.strokeStyle = css("--focus");
  if (document.activeElement === g.cv) ctx.strokeRect(PAD.l + cur.i * g.cw - 1, g.h - PAD.b - (cur.j + 1) * g.ch - 1, g.cw + 2, g.ch + 2);
  if (state.sel && state.sel.kind === "cell") {
    const s = state.sel.cell; ctx.strokeStyle = css("--text");
    ctx.strokeRect(PAD.l + s.i * g.cw - 1.5, g.h - PAD.b - (s.j + 1) * g.ch - 1.5, g.cw + 3, g.ch + 3);
  }
}
function initPorkchop() {
  const cv = $("porkchop"), tip = $("pc-tooltip"), P = state.pork;
  const at = (ev) => {
    const g = pcGeom(), r = cv.getBoundingClientRect();
    const i = Math.floor((ev.clientX - r.left - PAD.l) / g.cw), j = Math.floor((g.h - PAD.b - (ev.clientY - r.top)) / g.ch);
    return (i < 0 || j < 0 || i >= P.n_dep || j >= P.n_tof) ? null : cell(i, j);
  };
  const showTip = (c, x, y) => {
    tip.replaceChildren();
    const rows = [["C3", `${fmt(c.c3)} km²/s²`], ["Departure", fmtDate(c.jdDep)], ["Arrival", fmtDate(c.jdDep + c.tof)],
                  ["TOF", `${c.tof} d`], ["v∞ arrival", `${fmt(c.vinf)} km/s`], ["Δv total", `${fmt(c.dv)} km/s`],
                  ["Transfer angle", `${fmt(c.angle, 1)}°`], ["Status", STATUS_TEXT[c.status] || String(c.status)]];
    rows.forEach(([l, v], n) => {
      const d = el("div"); d.append(el("span", { class: "v" }, v), document.createTextNode(" "), el("span", { class: "l" }, l));
      if (n === 0 && c3Class(c.c3) < 0 && c.status === 0) d.append(el("span", { class: "l" }, " (≥ 30, not drawn)"));
      tip.append(d);
    });
    tip.hidden = false;
    const wrap = cv.parentElement.getBoundingClientRect();
    tip.style.left = `${Math.min(x + 14, wrap.width - tip.offsetWidth - 4)}px`;
    tip.style.top = `${Math.max(4, y - tip.offsetHeight - 10)}px`;
  };
  cv.addEventListener("pointermove", (ev) => {
    const c = at(ev); if (!c) { tip.hidden = true; return; }
    const r = cv.getBoundingClientRect(); showTip(c, ev.clientX - r.left, ev.clientY - r.top);
  });
  cv.addEventListener("pointerleave", () => { tip.hidden = true; });
  cv.addEventListener("click", (ev) => { const c = at(ev); if (c) { state.cursor = { i: c.i, j: c.j }; selectCell(c); } });
  cv.addEventListener("focus", drawPorkchop); cv.addEventListener("blur", () => { tip.hidden = true; drawPorkchop(); });
  cv.addEventListener("keydown", (e) => {
    const d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, 1], ArrowDown: [0, -1] }[e.key];
    if (d) {
      e.preventDefault();
      state.cursor.i = Math.max(0, Math.min(P.n_dep - 1, state.cursor.i + d[0] * (e.shiftKey ? 5 : 1)));
      state.cursor.j = Math.max(0, Math.min(P.n_tof - 1, state.cursor.j + d[1] * (e.shiftKey ? 5 : 1)));
      drawPorkchop();
      const g = pcGeom(), c = cell(state.cursor.i, state.cursor.j);
      showTip(c, PAD.l + (c.i + 0.5) * g.cw, g.h - PAD.b - (c.j + 0.5) * g.ch);
    } else if (e.key === "Enter" || e.key === " ") { e.preventDefault(); selectCell(cell(state.cursor.i, state.cursor.j)); }
  });
  window.addEventListener("resize", () => { drawPorkchop(); drawOrbit($("orbit"), state.sel); drawOppOrbit(); });
  // legend
  const lg = $("pc-legend"); lg.replaceChildren(el("span", {}, "C3 [km²/s²], lower is better:"));
  ["--c1", "--c2", "--c3", "--c4", "--c5", "--c6"].forEach((v, k) => {
    const s = el("span"); const sw = el("span", { class: "sw" }); sw.style.background = `var(${v})`;
    s.append(sw, document.createTextNode(C3_LABELS[k])); lg.append(s);
  });
  lg.append(el("span", {}, "≥ 30: not drawn"));
  const bad = P.status.filter((s) => s !== 0).length;
  const sb = el("span"); const sw = el("span", { class: "sw" }); sw.style.background = "var(--axis)";
  sb.append(sw, document.createTextNode(`no valid solution / ill-conditioned (${bad} cells)`)); lg.append(sb);
  const mk = el("span"); mk.textContent = "○ highlighted transfer"; lg.append(mk);
  // table view: minimum C3 per departure date
  const tb = $("pc-table").querySelector("tbody");
  for (let i = 0; i < P.n_dep; i++) {
    let best = null;
    for (let j = 0; j < P.n_tof; j++) { const c = cell(i, j); if (c.status === 0 && (!best || c.c3 < best.c3)) best = c; }
    if (!best) continue;
    const tr = el("tr");
    tr.append(el("td", {}, fmtDate(best.jdDep)), el("td", {}, String(best.tof)), el("td", {}, fmtDate(best.jdDep + best.tof)),
              el("td", { class: "num" }, fmt(best.c3)), el("td", { class: "num" }, fmt(best.vinf)),
              el("td", {}, best.angle < 180 ? "I" : "II"));
    tb.append(tr);
  }
  drawPorkchop();
}
function selectCell(c) {
  state.sel = { kind: "cell", cell: c };
  document.querySelectorAll("#transfer-list button").forEach((b) => b.setAttribute("aria-pressed", "false"));
  showResult({
    label: `Grid cell: departure ${fmtDate(c.jdDep)}, TOF ${c.tof} d`,
    values: [["Departure (UTC)", fmtDate(c.jdDep), ""], ["Arrival (UTC)", fmtDate(c.jdDep + c.tof), ""],
             ["Time of flight", String(c.tof), "d"], ["C3", fmt(c.c3), "km²/s²"], ["v∞ arrival", fmt(c.vinf), "km/s"],
             ["Δv total", fmt(c.dv), "km/s"], ["DLA (ICRF)", fmt(c.dla, 2), "°"], ["RLA (ICRF)", fmt(c.rla, 2), "°"],
             ["Transfer angle", fmt(c.angle, 2), `° (Type ${c.angle < 180 ? "I" : "II"})`]],
    note: "Trajectory arc is not precomputed for grid cells; planet positions on the dates are shown. Exact arc: run `ares transfer` locally.",
    adv: [],
  });
  message(`Selected grid cell (${c.i}, ${c.j}): status ${c.status} — ${STATUS_TEXT[c.status] || "unknown"}.`);
  drawPorkchop(); drawOrbit($("orbit"), state.sel); setupSlider();
}

/* ---------- highlighted transfers ---------- */
function initTransfers() {
  const box = $("transfer-list");
  state.transfers.slice(0, 3).forEach((t, n) => {
    const b = el("button", { type: "button", "aria-pressed": "false" }, t.label);
    b.addEventListener("click", () => selectTransfer(n));
    box.append(b);
  });
}
function selectTransfer(n) {
  const t = state.transfers[n];
  state.sel = { kind: "transfer", t };
  document.querySelectorAll("#transfer-list button").forEach((b, k) => b.setAttribute("aria-pressed", k === n ? "true" : "false"));
  showResult({ label: t.label, values: transferValues(t), note: t.note,
               adv: [["Semi-major axis", fmt(t.sma_km / 1e6, 3), "10⁶ km"], ["Eccentricity", fmt(t.ecc, 5), ""],
                     ["Inclination (ecliptic)", fmt(t.inc_deg, 3), "°"], ["Δv departure", fmt(t.dv_dep_kms), "km/s"],
                     ["Δv capture", fmt(t.dv_arr_kms), "km/s"], ["v∞ departure", fmt(t.vinf_dep_kms), "km/s"]] });
  message(`Selected: ${t.label}. Arc: ${t.arc.length} points from the engine's universal-variable propagator.`);
  drawPorkchop(); drawOrbit($("orbit"), state.sel); setupSlider();
}
function transferValues(t) {
  return [["Departure (UTC)", t.departure_utc, ""], ["Arrival (UTC)", t.arrival_utc, ""], ["Time of flight", fmt(t.tof_days, 2), "d"],
          ["C3", fmt(t.c3_km2s2), "km²/s²"], ["v∞ arrival", fmt(t.vinf_arr_kms), "km/s"], ["Δv total", fmt(t.dv_total_kms), "km/s"],
          ["DLA (ICRF)", fmt(t.dla_deg, 2), "°"], ["RLA (ICRF)", fmt(t.rla_deg, 2), "°"],
          ["Transfer angle", fmt(t.transfer_angle_deg, 2), `° (Type ${t.transfer_angle_deg < 180 ? "I" : "II"})`]];
}
function showResult(r) {
  $("result-empty").hidden = true; $("result").hidden = false;
  $("r-label").textContent = r.label; $("r-note").textContent = r.note || "";
  const fill = (dl, rows) => {
    dl.replaceChildren();
    rows.forEach(([k, v, u]) => { const dd = el("dd"); dd.append(document.createTextNode(v + " "), el("span", { class: "unit" }, u));
                                   dl.append(el("dt", {}, k), dd); });
  };
  fill($("r-values"), r.values); fill($("r-adv"), r.adv);
  $("r-adv").parentElement.hidden = r.adv.length === 0;
}

/* ---------- heliocentric view ---------- */
function posAt(name, jdTdb) {
  const O = state.orbits, k = Math.round(jdTdb - O.jd0_tdb);
  return (k < 0 || k >= O[name].length) ? null : O[name][k];
}
function drawOrbit(svg, sel, tFrac) {
  if (!state.orbits || !svg || svg.closest("[hidden]")) return;
  svg.replaceChildren();
  const r = svg.getBoundingClientRect(), W = r.width, H = r.height;
  const R = 260, s = Math.min(W, H) / (2 * R * 1.06), cx = W / 2, cy = H / 2;
  const X = (p) => cx + p[0] * s, Y = (p) => cy - p[1] * s;
  svg.setAttribute("viewBox", `0 0 ${W} ${H}`);
  // scale bar & axes hint
  const g = svgEl("g");
  g.append(svgEl("line", { x1: 16, y1: H - 18, x2: 16 + 100 * s, y2: H - 18, stroke: css("--axis"), "stroke-width": 2 }));
  const tl = svgEl("text", { x: 16, y: H - 24 }); tl.textContent = "100 ×10⁶ km"; g.append(tl);
  const xl = svgEl("text", { x: W - 16, y: cy - 6, "text-anchor": "end" }); xl.textContent = "+x (vernal equinox)"; g.append(xl);
  g.append(svgEl("line", { x1: cx, y1: cy, x2: W - 16, y2: cy, stroke: css("--grid"), "stroke-width": 1 }));
  svg.append(g);
  // sun
  svg.append(svgEl("circle", { cx, cy, r: 5, fill: css("--sun") }));
  const sunL = svgEl("text", { x: cx + 8, y: cy + 14 }); sunL.textContent = "Sun"; svg.append(sunL);
  const jd0 = sel ? (sel.kind === "transfer" ? sel.t.jd_dep_tdb : sel.cell.jdDep) : state.orbits.jd0_tdb + 2400;
  const tof = sel ? (sel.kind === "transfer" ? sel.t.tof_days : sel.cell.tof) : 0;
  const path = (name, days, color, label) => {
    const pts = [];
    for (let d = 0; d <= days; d += 2) { const p = posAt(name, jd0 + d); if (p) pts.push(`${X(p).toFixed(1)},${Y(p).toFixed(1)}`); }
    svg.append(svgEl("polyline", { points: pts.join(" "), fill: "none", stroke: color, "stroke-width": 1.5, opacity: 0.9 }));
    const p = posAt(name, jd0 + days * 0.62);
    if (p) { const t = svgEl("text", { x: X(p) + 6, y: Y(p) - 6, class: "label" }); t.textContent = label; svg.append(t); }
  };
  path("earth", 366, css("--s-earth"), "Earth orbit");
  path("mars", 688, css("--s-mars"), "Mars orbit");
  if (sel && sel.kind === "transfer") {
    const pts = sel.t.arc.map((p) => `${X(p).toFixed(1)},${Y(p).toFixed(1)}`).join(" ");
    svg.append(svgEl("polyline", { points: pts, fill: "none", stroke: css("--s-transfer"), "stroke-width": 2.5 }));
    const m = sel.t.arc[Math.floor(sel.t.arc.length * 0.45)];
    const t = svgEl("text", { x: X(m) + 8, y: Y(m) + 14, class: "label" }); t.textContent = "Transfer arc"; svg.append(t);
  }
  const dot = (p, color, label, dx = 8) => {
    if (!p) return;
    svg.append(svgEl("circle", { cx: X(p), cy: Y(p), r: 6, fill: color, stroke: css("--surface"), "stroke-width": 2 }));
    if (label) { const t = svgEl("text", { x: X(p) + dx, y: Y(p) + 4, class: "label" }); t.textContent = label; svg.append(t); }
  };
  if (sel) {
    dot(posAt("earth", jd0), css("--s-earth"), `Earth at departure ${fmtDate(jd0)}`);
    dot(posAt("mars", jd0 + tof), css("--s-mars"), `Mars at arrival ${fmtDate(jd0 + tof)}`);
    if (tFrac !== undefined && tFrac > 0) {
      const day = tFrac * tof;
      dot(posAt("earth", jd0 + day), css("--s-earth"));
      dot(posAt("mars", jd0 + day), css("--s-mars"));
      if (sel.kind === "transfer") {
        const a = sel.t.arc, q = a[Math.min(a.length - 1, Math.round(tFrac * (a.length - 1)))];
        svg.append(svgEl("circle", { cx: X(q), cy: Y(q), r: 5, fill: css("--text"), stroke: css("--surface"), "stroke-width": 2 }));
      }
    }
  }
}

/* ---------- playback of precomputed positions (no propagation in the browser) ---------- */
function initOrbitPlayback() {
  const sl = $("tslider");
  sl.addEventListener("input", () => { state.t = sl.value / 100; updateT(); });
  $("play").addEventListener("click", () => {
    if (state.play) { stopPlay(); return; }
    $("play").textContent = "Pause"; $("play").setAttribute("aria-pressed", "true");
    const start = performance.now(), t0 = state.t >= 1 ? 0 : state.t;
    const step = (now) => {
      state.t = Math.min(1, t0 + (now - start) / 8000);
      sl.value = Math.round(state.t * 100); updateT();
      if (state.t < 1) state.play = requestAnimationFrame(step); else stopPlay();
    };
    state.play = requestAnimationFrame(step);
  });
}
function stopPlay() { if (state.play) cancelAnimationFrame(state.play); state.play = null;
  $("play").textContent = "Play"; $("play").setAttribute("aria-pressed", "false"); }
function setupSlider() { stopPlay(); state.t = 0; $("tslider").value = 0; updateT(); }
function updateT() {
  const sel = state.sel; if (!sel) return;
  const tof = sel.kind === "transfer" ? sel.t.tof_days : sel.cell.tof;
  const jd0 = sel.kind === "transfer" ? sel.t.jd_dep_tdb : sel.cell.jdDep;
  $("tlabel").textContent = `day ${Math.round(state.t * tof)} of ${Math.round(tof)} · ${fmtDate(jd0 + state.t * tof)}`;
  drawOrbit($("orbit"), sel, state.t);
}

/* ---------- opportunities ---------- */
function initOpps() {
  const tb = $("opp-table").querySelector("tbody");
  state.opps.rows.forEach((r, n) => {
    const ok = Math.abs(r.delta_c3) <= 0.1;
    const tr = el("tr", { tabindex: "0", "aria-selected": n === 0 ? "true" : "false" });
    const st = el("span", { class: `status ${ok ? "pass" : "fail"}` }); st.append(el("span", { class: "dot", "aria-hidden": "true" }), document.createTextNode(ok ? "PASS" : "FAIL"));
    const td = el("td"); td.append(st);
    tr.append(el("td", {}, String(r.year)), el("td", {}, r.type === 1 ? "I" : "II"), el("td", {}, r.departure_utc),
              el("td", {}, r.arrival_utc), el("td", { class: "num" }, fmt(r.tof_days, 1)), el("td", { class: "num" }, fmt(r.c3_km2s2)),
              el("td", { class: "num" }, fmt(r.c3_handbook)), el("td", { class: "num" }, (r.delta_c3 > 0 ? "+" : "") + fmt(r.delta_c3)), td);
    const pick = () => { tb.querySelectorAll("tr").forEach((x) => x.setAttribute("aria-selected", "false"));
                         tr.setAttribute("aria-selected", "true"); state.oppSel = n; drawOppOrbit(); };
    tr.addEventListener("click", pick);
    tr.addEventListener("keydown", (e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); pick(); } });
    tb.append(tr);
  });
  state.oppSel = 0;
}
function drawOppOrbit() {
  if (!state.opps || state.oppSel === undefined || $("view-opps").hidden) return;
  const r = state.opps.rows[state.oppSel];
  const t = state.transfers.find((x) => x.year === r.year);
  $("opp-orbit-title").textContent = `Trajectory: ${r.label} — departure ${r.departure_utc}, C3 ${fmt(r.c3_km2s2)} km²/s²`;
  drawOrbit($("opp-orbit"), t ? { kind: "transfer", t } : null);
}

/* ---------- validation ---------- */
function initValidation() {
  const s = state.valid.suites, sum = (k) => s.reduce((a, x) => a + (x[k] || 0), 0);
  const tiles = $("tiles");
  [["PASS", "pass", "checks passed"], ["FAIL", "fail", "checks failed"], ["WARNING", "warn", "warnings (documented tolerance)"],
   ["NOT_VALIDATED", "", "measured, no independent reference"]].forEach(([k, cls, lab]) => {
    const d = el("div", { class: "tile" }), n = sum(k);
    d.append(el("div", { class: "num" }, String(n)));
    // Alert colours only when the count is non-zero: a zero FAIL count is not an alert (UIR-06).
    const live = cls === "pass" ? n > 0 : (cls !== "" && n > 0);
    const l = el("div", { class: "lab" }); const st = el("span", { class: `status ${live ? cls : ""}` });
    if (live) st.append(el("span", { class: "dot", "aria-hidden": "true" }));
    st.append(document.createTextNode(`${k.replace("_", " ")} — ${lab}`)); l.append(st); d.append(l);
    tiles.append(d);
  });
  const tb = $("suite-table").querySelector("tbody");
  s.forEach((x) => { const tr = el("tr"); tr.append(el("td", {}, x.suite));
    ["PASS", "FAIL", "WARNING", "NOT_VALIDATED"].forEach((k) => tr.append(el("td", { class: "num" }, String(x[k] || 0))));
    tb.append(tr); });
}

/* ---------- provenance ---------- */
function initProv() {
  const p = state.prov, dl = $("prov");
  [["Engine", p.engine], ["Git commit", p.git_commit], ["Data built (UTC)", p.built_utc],
   ["Porkchop grid", `${state.pork.n_dep} × ${state.pork.n_tof} transfers, ${state.pork.dep_step_days}-day steps`],
   ["Ephemeris", state.pork.ephemeris]].forEach(([k, v]) => dl.append(el("dt", {}, k), el("dd", {}, v)));
  const ul = $("sources");
  p.sources.forEach((s) => { const li = el("li"); const a = el("a", { href: s.url, rel: "noopener" }, s.name); li.append(a); ul.append(li); });
}

/* ---------- command search (Ctrl+K) ---------- */
function initCommands() {
  const cmds = [
    { t: "Go to Mission 2026", k: "view", f: () => showTab("tab-mission") },
    { t: "Go to Opportunities 2026–2043", k: "view", f: () => showTab("tab-opps") },
    { t: "Go to Validation", k: "view", f: () => showTab("tab-valid") },
    { t: "Go to Data & provenance", k: "view", f: () => showTab("tab-prov") },
    { t: "Focus C3 plot (arrow keys to move)", k: "action", f: () => { showTab("tab-mission"); $("porkchop").focus(); } },
    { t: "Toggle theme", k: "action", f: () => $("theme-toggle").click() },
    ...state.transfers.slice(0, 3).map((t, n) => ({ t: `Select: ${t.label}`, k: "transfer", f: () => { showTab("tab-mission"); selectTransfer(n); } })),
  ];
  const dlg = $("cmd"), inp = $("cmd-input"), list = $("cmd-list");
  let shown = [], idx = 0;
  const render = () => {
    const q = inp.value.toLowerCase();
    shown = cmds.filter((c) => c.t.toLowerCase().includes(q)); idx = Math.min(idx, Math.max(0, shown.length - 1));
    list.replaceChildren();
    shown.forEach((c, n) => { const li = el("li", { role: "option", "aria-selected": n === idx ? "true" : "false" }, c.t);
      li.append(el("span", { class: "k" }, c.k)); li.addEventListener("click", () => run(n)); list.append(li); });
  };
  const open = () => { dlg.hidden = false; inp.value = ""; idx = 0; render(); inp.focus(); };
  const close = () => { dlg.hidden = true; };
  const run = (n) => { const c = shown[n]; close(); if (c) { c.f(); message(`Command: ${c.t}`); } };
  $("cmd-open").addEventListener("click", open);
  document.addEventListener("keydown", (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") { e.preventDefault(); dlg.hidden ? open() : close(); }
    else if (!dlg.hidden && e.key === "Escape") close();
  });
  inp.addEventListener("input", () => { idx = 0; render(); });
  inp.addEventListener("keydown", (e) => {
    if (e.key === "ArrowDown") { idx = Math.min(shown.length - 1, idx + 1); render(); e.preventDefault(); }
    else if (e.key === "ArrowUp") { idx = Math.max(0, idx - 1); render(); e.preventDefault(); }
    else if (e.key === "Enter") run(idx);
  });
  dlg.addEventListener("click", (e) => { if (e.target === dlg) close(); });
}

load();

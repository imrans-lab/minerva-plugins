/* ---------- editing ---------- */
const lockd = (i) => {
  if (peek != null) {
    stat('You are looking at an older version. Press "Back to now" to edit.');
    return true;
  }
  if (song.parts[i].lock) {
    stat(song.parts[i].name + " is locked. Unlock it to edit.");
    return true;
  }
  return false;
};
function put(p, s, m, d, v = 88, w = 1, str) {
  const ns = p.notes,
    mk = (x) => (str == null ? x : [...x, str]);
  if (isD(p)) {
    if (!ns.some((n) => n[0] == s)) ns.push([s, m, 1, v, w]);
  } else {
    const g = ns.filter((n) => n[0] == s),
      nxt = Math.min(
        song.bars * BS(),
        ...ns.filter((n) => n[0] > s).map((n) => n[0]),
      );
    d = Math.min(d, nxt - s);
    for (const n of ns) if (n[0] < s && n[0] + n[2] > s) n[2] = s - n[0];
    if (g.some((n) => n[1] == m)) return;
    for (const n of g) n[2] = d;
    ns.push(mk([s, m, d, v, w]));
  }
  ns.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
}
const drop = (p, s, m) => {
  const i = p.notes.findIndex((n) => n[0] == s && n[1] == m);
  return i < 0 ? null : p.notes.splice(i, 1)[0];
};
function repitch(i, s, m, to, str) {
  const p = song.parts[i],
    R = rngOf(p);
  if (
    (to == m && str == null) ||
    to < R[0] ||
    to > R[1] ||
    (to != m && p.notes.some((n) => n[0] == s && n[1] == to))
  )
    return;
  const n = drop(p, s, m);
  put(p, s, to, n[2], n[3], 1, str ?? n[5]);
  sel = { p: i, s, m: to };
  changed();
  blip(p, to);
}
const drumIx = () =>
    song.parts.map((p, i) => i).filter((i) => isD(song.parts[i])),
  nearD = (d, pref) =>
    drumIx().reduce((a, i) => {
      const x = Math.abs(I(song.parts[i]).line - d),
        y = Math.abs(I(song.parts[a]).line - d);
      return x < y || (x == y && song.parts[i].id == pref) ? i : a;
    });
function toDrum(from, s, to) {
  if (from == to || lockd(from) || lockd(to)) return;
  const a = song.parts[from],
    b = song.parts[to];
  if (b.notes.some((n) => n[0] == s)) return;
  const n = drop(a, s, I(a).m);
  put(b, s, I(b).m, 1, n[3]);
  sel = { p: to, s, m: I(b).m };
  pickPart(b.id);
  changed();
  blip(b);
}
function assignPitch(note, midi, author = 1) {
  note[1] = midi;
  note[4] = author;
  note.length = 5;
}

function scaleNotes(notes, direction, author = 1) {
  if (!notes.length) return;
  const starts = notes.map(([step]) => step);
  const first = Math.min(...starts), span = Math.max(1, Math.max(...starts) - first);
  for (const note of notes) {
    const progress = (note[0] - first) / span;
    const scale = direction === "soft" ? 0.8 : direction === "loud" ? 1.25
      : 0.12 ** (direction === "fout" ? progress : 1 - progress);
    note[3] = clamp(Math.round(note[3] * scale), 5, 115);
    note[4] = author;
  }
}

function swapInstrument(part, id, stepsPerBar, author = 1) {
  if (part.inst === id) return null;
  const next = INST[id];
  const differentKind = Boolean(next.drum) !== isD(part);
  if (differentKind && part.notes.length) {
    return { message: "Clear " + part.name + " before swapping between drums and pitched instruments." };
  }
  if (next.drum && new Set(part.notes.map(([step]) => step)).size !== part.notes.length) {
    return { message: "A drum part can only have one hit in each slot." };
  }
  const outside = !next.drum && part.notes.find((note) => note[1] < next.lo || note[1] > next.hi);
  if (outside) {
    const bar = Math.floor(outside[0] / stepsPerBar) + 1;
    const range = [noteName(next.lo), noteName(next.hi)];
    return { bar, range, message: `Bar ${bar}: ${noteName(outside[1])} is outside ${next.n}'s range (${range.join("–")}).` };
  }
  const prior = part.k;
  part.inst = id;
  part.k = defK(id);
  for (const key of ["vol", "pan", "room", "echo", "duck"]) {
    if (Number.isFinite(prior[key])) part.k[key] = prior[key];
  }
  delete part.view;
  for (const note of part.notes) assignPitch(note, next.drum ? next.m : note[1], author);
  return null;
}

function where() {
  const P = parts(),
    SV = staves();
  let t = "Nothing selected";
  if (sel && P[sel.p]) {
    const p = P[sel.p];
    t = `Selected: ${p.name}, bar ${Math.floor(sel.s / BS()) + 1}${isD(p) ? "" : ", " + pname(p, sel.m)}`;
  }
  if (bars && SV[bars.b])
    t = `Selected: ${SV[bars.a].name}${bars.a == bars.b ? "" : " to " + SV[bars.b].name}, bar${bars.b0 == bars.b1 ? " " + (bars.b0 + 1) : "s " + (bars.b0 + 1) + " to " + (bars.b1 + 1)}`;
  if (multi) {
    const L = picked(),
      nm = [...new Set(L.map(([i]) => P[i].name))];
    t = `Selected: ${L.length} notes in ${nm.join(", ")}`;
  }
  $("where").textContent = t;
  const L = picked(),
    e = $("bN");
  e.classList.toggle("on", !!L.length);
  e.textContent = L.length
    ? L.length + (L.length == 1 ? " note selected" : " notes selected")
    : "Drag across bars, or Shift+drag around notes";
}
/* ---------- changing many notes at once ---------- */
const mk = (i, n) => i + ":" + n[0] + ":" + n[1];
function picked() {
  const P = parts(),
    o = [];
  if (multi)
    P.forEach((p, i) =>
      p.notes.forEach((n) => {
        if (multi.has(mk(i, n))) o.push([i, n]);
      }),
    );
  else if (bars)
    for (const V of staves().slice(bars.a, bars.b + 1))
      for (const i of V.ix)
        for (const n of P[i].notes)
          if (n[0] >= bars.b0 * BS() && n[0] < (bars.b1 + 1) * BS())
            o.push([i, n]);
  return o;
}
const amt = (x) =>
  ({ 1: "1 step", 3: "1/4 octave", 6: "1/2 octave", 12: "1 octave" })[x];
function bulk(a, by) {
  if (a == "none") {
    sel = bars = multi = null;
    draw();
    return;
  }
  if (a == "all") {
    const i = parts().findIndex((p) => p.id == cs);
    if (i < 0) return;
    sel = bars = null;
    multi = new Set(parts()[i].notes.map((n) => mk(i, n)));
    draw();
    return;
  }
  let L = picked();
  if (!L.length) {
    stat(
      "Select some notes first: drag across bars, or hold Shift and drag around notes",
    );
    return;
  }
  for (const i of new Set(L.map((q) => q[0]))) if (lockd(i)) return;
  const P = song.parts,
    N = L.length;
  let msg = "";
  if (a == "up" || a == "dn") {
    L = L.filter(([i]) => !isD(P[i]));
    if (!L.length) {
      stat("Drums have no high or low notes. Use Tuning on the left instead");
      return;
    }
    const d = a == "up" ? 1 : -1,
      x = by || +$("bAmt").value,
      key = $("bKey").checked && x != 12;
    let stuck = 0;
    const now = new Set(L.map((q) => q[1])),
      nm = new Set();
    for (const [i, n] of L) {
      const [lo, hi] = rngOf(P[i]),
        m = key
          ? d2m(spell(n[1]).d + d * { 1: 1, 3: 2, 6: 3 }[x])
          : n[1] + d * x;
      if (m < lo || m > hi) stuck++;
      else assignPitch(n, m);
    }
    for (const i of new Set(L.map((q) => q[0]))) {
      const seen = new Set();
      P[i].notes = P[i].notes.filter(
        (n) =>
          !now.has(n) ||
          ((k) => (seen.has(k) ? false : (seen.add(k), true)))(
            n[0] + ":" + n[1],
          ),
      );
      const mv = new Set(
        P[i].notes.filter((n) => now.has(n)).map((n) => n[0] + ":" + n[1]),
      );
      P[i].notes = P[i].notes.filter(
        (n) => now.has(n) || !mv.has(n[0] + ":" + n[1]),
      );
      for (const n of P[i].notes) if (now.has(n)) nm.add(mk(i, n));
    }
    if (multi) multi = nm;
    msg =
      `Moved ${L.length - stuck} notes ${d > 0 ? "up" : "down"} ${amt(x)}` +
      (stuck
        ? `. ${stuck} stayed, because this instrument can't play that ${d > 0 ? "high" : "low"}`
        : "");
    blip(P[L[0][0]], L[0][1][1]);
  } else {
    if (a == "del") {
      const s = new Set(L.map((q) => q[1]));
      for (const p of P) p.notes = p.notes.filter((n) => !s.has(n));
      multi = null;
      msg = `Deleted ${N} notes`;
    } else {
      scaleNotes(L.map(([, note]) => note), a);
      msg =
        { soft: "Softer", loud: "Louder", fin: "Fades in", fout: "Fades out" }[
          a
        ] + `: ${N} notes`;
    }
  }
  changed();
  clearTimeout(bulk.t);
  stat(msg);
  bulk.m = msg;
  bulk.t = setTimeout(() => stat(msg), 900);
}
$("bulk").addEventListener("click", (e) => {
  const b = e.target.closest("button");
  if (b && song) {
    bulk(b.dataset.b);
    b.blur();
  }
});
$("bAmt").onchange = () => $("bAmt").blur();
$("bKey").onchange = () => $("bKey").blur();
const stepAt = (x, b) =>
  clamp(
    Math.floor((x - barX(b % bps) - PAD + 4) / ((BW - PAD) / BS())),
    0,
    BS() - 1,
  ) +
  b * BS();
let drag = null;
const xy = (e) => {
  const r = $("score").querySelector("svg").getBoundingClientRect();
  return [(e.clientX - r.left) / ZM, (e.clientY - r.top) / ZM];
};
$("score").addEventListener("pointerdown", (e) => {
  document.activeElement?.blur?.();
  if (!$("score").querySelector("svg")) return;
  const t = e.target,
    [x, y] = xy(e);
  if (e.shiftKey && mode == "sel") {
    const b = new Set(picked().map(([i, n]) => mk(i, n)));
    sel = bars = null;
    multi = b;
    if (t.classList.contains("hd")) {
      const k = t.dataset.p + ":" + t.dataset.s + ":" + t.dataset.m;
      b.has(k) ? b.delete(k) : b.add(k);
      if (!b.size) multi = null;
      draw();
    } else {
      draw();
      const q = document.createElementNS("http://www.w3.org/2000/svg", "rect");
      q.id = "bx";
      q.setAttribute("fill", "#1667d9");
      q.setAttribute("opacity", ".18");
      $("score").querySelector("svg").append(q);
      drag = { k: "x", x, y, q };
    }
    return;
  }
  if (t.classList.contains("hd")) {
    const i = +t.dataset.p,
      s = +t.dataset.s,
      m = +t.dataset.m,
      p = parts()[i];
    sel = { p: i, s, m };
    bars = multi = null;
    cur = { p: i, s };
    if (peek == null && !p.lock)
      drag = { k: "n", i, s, m, x, y, a: J(song.parts), mv: false };
    pickPart(p.id);
    draw();
    blip(p, m);
    return;
  }
  if (t.dataset.sk != null) {
    seek(+t.dataset.sk * BS(), false);
    return;
  }
  if (!t.classList.contains("bg")) {
    sel = bars = multi = null;
    draw();
    return;
  }
  const i = +t.dataset.p,
    b = +t.dataset.b,
    V = staves()[i];
  if (mode == "wr" && peek == null) {
    let s = stepAt(x, b),
      ty = stY(Math.floor(b / bps), i),
      j = V.ix[0],
      m,
      str;
    const d = Math.round(38 - (y - ty) / (S / 2));
    if (V.drum) {
      j = nearD(d, cs);
      m = I(song.parts[j]).m;
    }
    if (lockd(j)) return;
    const p = song.parts[j];
    if (!V.drum) {
      s -= s % Math.min(dur, 4);
      if (tabOn(p)) {
        const F = I(p).fr;
        str = clamp(
          F.length - 1 - Math.round((y - tabTop(p, ty)) / TS),
          0,
          F.length - 1,
        );
        m = F[str];
      } else
        m = clamp(
          d2m(Math.round(topD(p) - (y - ty) / (S / 2))) - wr(p),
          ...rngOf(p),
        );
    }
    put(p, s, m, dur, 88, 1, str);
    sel = { p: j, s, m };
    bars = multi = null;
    cur = { p: j, s: Math.min(song.bars * BS() - 1, s + (V.drum ? 1 : dur)) };
    pickPart(p.id);
    changed();
    blip(p, m);
  } else {
    sel = multi = null;
    bars = { a: i, b: i, b0: b, b1: b };
    drag = { k: "b", i, b };
    if (!V.drum) pickPart(parts()[V.ix[0]].id);
    if (!playing) at = b * BS();
    draw();
  }
});
addEventListener("pointermove", (e) => {
  if (!drag) return;
  const [x, y] = xy(e);
  if (drag.k == "x") {
    const q = drag.q,
      A = [
        Math.min(x, drag.x),
        Math.min(y, drag.y),
        Math.abs(x - drag.x),
        Math.abs(y - drag.y),
      ];
    ["x", "y", "width", "height"].forEach((k, i) => q.setAttribute(k, A[i]));
    drag.A = A;
    return;
  }
  if (drag.k == "b") {
    const el = document
      .elementsFromPoint(e.clientX, e.clientY)
      .find((z) => z.classList?.contains("bg"));
    if (!el) return;
    const i = +el.dataset.p,
      b = +el.dataset.b,
      n = {
        a: Math.min(i, drag.i),
        b: Math.max(i, drag.i),
        b0: Math.min(b, drag.b),
        b1: Math.max(b, drag.b),
      };
    if (J(n) != J(bars)) {
      bars = n;
      if (!playing) at = n.b0 * BS();
      draw();
    }
    return;
  }
  const ds = Math.round((x - drag.x) / ((BW - PAD) / BS())),
    dd = Math.round((drag.y - y) / (S / 2));
  if (drag.last == ds + "/" + dd || (!drag.mv && !ds && !dd)) return;
  drag.last = ds + "/" + dd;
  drag.mv = true;
  song.parts = JSON.parse(drag.a);
  let j = drag.i,
    p = song.parts[j];
  const n = drop(p, drag.s, drag.m),
    s = clamp(drag.s + ds, 0, song.bars * BS() - 1);
  let m = drag.m;
  if (isD(p)) {
    if (dd) {
      const k = nearD(I(p).line + dd, p.id);
      if (!song.parts[k].lock) {
        j = k;
        p = song.parts[k];
        m = I(p).m;
      }
    }
    if (p.notes.some((z) => z[0] == s)) {
      song.parts = JSON.parse(drag.a);
      return;
    }
  } else if (dd)
    m = clamp(
      tabOn(p) ? m + dd : d2m(spell(m + wr(p)).d + dd) - wr(p),
      ...rngOf(p),
    );
  put(p, s, m, n[2], n[3], 1, n[5]);
  sel = { p: j, s, m };
  draw();
});
addEventListener("pointerup", () => {
  if (drag?.k == "x") {
    const A = drag.A;
    drag = null;
    if (A)
      for (const q of $("score").querySelectorAll(".hd")) {
        const x = +q.getAttribute("x") + 9,
          y = +q.getAttribute("y") + 6;
        if (x >= A[0] && x <= A[0] + A[2] && y >= A[1] && y <= A[1] + A[3])
          multi.add(q.dataset.p + ":" + q.dataset.s + ":" + q.dataset.m);
      }
    if (!multi?.size) multi = null;
    draw();
    renderSnapshot();
    return;
  }
  if (drag?.k == "n" && drag.mv && J(song.parts) != drag.a) {
    const p = song.parts[sel.p];
    pickPart(p.id);
    drag = null;
    changed();
    blip(p, sel.m);
  }
  drag = null;
  renderSnapshot();
});
addEventListener("pointercancel", () => {
  if (drag?.k === "n") song.parts = JSON.parse(drag.a);
  drag = null;
  draw();
  renderSnapshot();
});
function setMode(m) {
  if (!song) return;
  mode = m;
  $("mSel").classList.toggle("on", m == "sel");
  $("mWr").classList.toggle("on", m == "wr");
  $("score").style.cursor = m == "wr" ? "crosshair" : "default";
  if (m == "wr" && !sel) {
    const i = song.parts.findIndex((p) => p.id == cs);
    if (i >= 0) cur.p = i;
  }
  draw();
}
function setDur(v) {
  dur = v;
  [...$("durs").children].forEach((b) =>
    b.classList.toggle("on", +b.dataset.v == v),
  );
  if (sel && song?.parts[sel.p] && !isD(song.parts[sel.p]) && mode == "sel") {
    if (lockd(sel.p)) return;
    const p = song.parts[sel.p],
      nxt = Math.min(
        song.bars * BS(),
        ...p.notes.filter((n) => n[0] > sel.s).map((n) => n[0]),
      );
    for (const n of p.notes)
      if (n[0] == sel.s) {
        n[2] = Math.min(v, nxt - sel.s);
        n[4] = 1;
      }
    changed();
  }
}
function del() {
  if (!song) return;
  if (multi) {
    bulk("del");
    return;
  }
  if (bars) {
    const ix = staves()
      .slice(bars.a, bars.b + 1)
      .flatMap((V) => V.ix);
    for (const i of ix) if (lockd(i)) return;
    for (const i of ix)
      song.parts[i].notes = song.parts[i].notes.filter(
        (n) => n[0] < bars.b0 * BS() || n[0] >= (bars.b1 + 1) * BS(),
      );
    changed();
  } else if (sel) {
    if (lockd(sel.p)) return;
    drop(song.parts[sel.p], sel.s, sel.m);
    sel = null;
    changed();
  }
}
let fk = null;
addEventListener("keydown", (e) => {
  const ae = document.activeElement;
  if (/INPUT|TEXTAREA|SELECT/.test(ae?.tagName) && ae.type != "range") return;
  if (!song) return;
  const k = e.key,
    ct = e.ctrlKey || e.metaKey;
  // Minerva routes history keys for the page except while an input has focus.
  if (ae?.type === "range" && ct && !e.altKey && /^[zy]$/i.test(k)) {
    e.preventDefault();
    if (!e.repeat) void requestHistory(e.shiftKey || k.toLowerCase() === "y");
    return;
  }
  let ok = true;
  const sp = sel && parts()[sel.p];
  if ($("pick").classList.contains("open")) {
    if (k == "Escape") $("pick").classList.remove("open");
    return;
  }
  if (k == " ") play();
  else if (k == "Home") seek(0);
  else if ((k == "l" || k == "L") && !ct) loopBtn();
  else if (k == "Escape") {
    if (mode == "wr") setMode("sel");
    else {
      sel = bars = multi = null;
      draw();
    }
  } else if (ct && k.toLowerCase() == "a") bulk("all");
  else if (ct && !/Arrow/.test(k)) ok = false;
  else if (k == "n" || k == "N") setMode("wr");
  else if (k == "Delete" || k == "Backspace") del();
  else if (sp && tabOn(sp) && /^\d$/.test(k)) {
    if (lockd(sel.p)) return;
    const n = sp.notes.find((n) => n[0] == sel.s && n[1] == sel.m),
      str = strs(
        sp,
        sp.notes.filter((z) => z[0] == sel.s),
      ).get(n);
    let f = +k;
    if (fk && Date.now() - fk.t < 900 && fk.s == sel.s && fk.f * 10 + f <= 22)
      f = fk.f * 10 + f;
    fk = { t: Date.now(), s: sel.s, f };
    repitch(sel.p, sel.s, sel.m, I(sp).fr[str] + f, str);
  } else if ({ 3: 1, 4: 2, 5: 4, 6: 8, 7: 16 }[k])
    setDur({ 3: 1, 4: 2, 5: 4, 6: 8, 7: 16 }[k]);
  else if (/^Arrow(Up|Down)$/.test(k) && (multi || bars))
    bulk(k == "ArrowUp" ? "up" : "dn", ct ? 12 : 0);
  else if (/^Arrow(Up|Down)$/.test(k) && sel) {
    if (lockd(sel.p)) return;
    const u = k == "ArrowUp" ? 1 : -1;
    if (isD(sp)) {
      const o = drumIx().sort(
        (a, b) => I(song.parts[a]).line - I(song.parts[b]).line || a - b,
      );
      toDrum(sel.p, sel.s, o[clamp(o.indexOf(sel.p) + u, 0, o.length - 1)]);
    } else repitch(sel.p, sel.s, sel.m, sel.m + u * (ct ? 12 : 1));
  } else if (/^Arrow(Left|Right)$/.test(k)) {
    const u = k == "ArrowRight" ? 1 : -1;
    if (mode == "wr") {
      cur.s = clamp(cur.s + u * dur, 0, song.bars * BS() - 1);
      draw();
    } else if (sel) {
      const L = sp.notes,
        i = L.findIndex((n) => n[0] == sel.s && n[1] == sel.m),
        n = L[clamp(i + u, 0, L.length - 1)];
      sel = { p: sel.p, s: n[0], m: n[1] };
      draw();
    }
  } else if (/^[a-gA-G]$/.test(k) && (mode == "wr" || sel)) {
    const i = mode == "wr" ? cur.p : sel.p,
      p = song.parts[i];
    if (!p || isD(p) || lockd(i)) return;
    const l = "CDEFGAB".indexOf(k.toUpperCase()),
      w = wr(p),
      ref =
        mode == "wr"
          ? (p.notes.filter((n) => n[0] < cur.s).at(-1)?.[1] ?? I(p).hear)
          : sel.m,
      rd = spell(ref + w).d;
    let d = Math.floor(rd / 7) * 7 + l;
    if (d - rd > 3) d -= 7;
    if (rd - d > 3) d += 7;
    const m = clamp(d2m(d) - w, ...rngOf(p));
    if (mode == "wr") {
      const s = cur.s;
      p.notes = p.notes.filter((n) => n[0] != s);
      put(p, s, m, dur);
      sel = { p: i, s, m };
      cur.s = Math.min(song.bars * BS() - 1, s + dur);
      changed();
      blip(p, m);
    } else repitch(i, sel.s, sel.m, m);
  } else ok = false;
  if (ok) e.preventDefault();
});
/* ---------- the band ---------- */
function band() {
  const P = parts(),
    o = [...P.filter(isD), ...P.filter((p) => !isD(p))];
  $("band").innerHTML =
    o
      .map(
        (p) =>
          `<button class="card${p.id == cs ? " sel" : ""}${p.mute ? " off" : ""}" data-c="${p.id}" title="${esc(p.name)}">${icon(p.inst)}<div>${esc(p.name)}</div><div style="color:var(--dim);font-size:11px;height:13px">${[p.mute ? "muted" : "", p.solo ? "solo" : "", p.lock ? "locked" : ""].filter(Boolean).join(", ")}</div></button>`,
      )
      .join("") +
    `<button class="card add" id="add"><span style="font-size:24px">+</span>Add instrument</button>`;
}
function pickPart(id) {
  if (cs == id) return;
  cs = id;
  band();
  side();
}
let swapPartId = null;
function chooseInstrument(part = null) {
  swapPartId = part?.id ?? null;
  const f = {};
  for (const i in INST) if (INST[i].fam) (f[INST[i].fam] ??= []).push(i);
  $("pick").firstElementChild.innerHTML =
    `<div style="display:flex;justify-content:space-between;align-items:center"><b>${part ? "Swap instrument" : "Add an instrument"}</b><button data-x>Close</button></div>` +
    Object.entries(f)
      .map(
        ([n, l]) =>
          `<h3>${n}</h3><div class="g">${l.map((i) => `<button class="card" data-i="${i}">${icon(i)}${esc(INST[i].n)}</button>`).join("")}</div>`,
      )
      .join("");
  $("pick").classList.add("open");
}
$("band").addEventListener("click", (e) => {
  const b = e.target.closest("button");
  if (!b || !song) return;
  if (b.id == "add") {
    if (peek != null) {
      stat('Press "Back to now" first.');
      return;
    }
    chooseInstrument();
    return;
  }
  cs = b.dataset.c;
  band();
  side();
  draw();
  blip(parts().find((p) => p.id == cs));
  document.querySelector(`.card[data-c="${cs}"]`)?.focus();
});
$("pick").addEventListener("click", (e) => {
  const b = e.target.closest("button");
  if (e.target == $("pick") || b?.dataset.x != null) {
    $("pick").classList.remove("open");
    return;
  }
  if (!b?.dataset.i) return;
  $("pick").classList.remove("open");
  if (swapPartId === null) {
    addPart(newPart(b.dataset.i));
    return;
  }
  const part = song.parts.find(({ id }) => id === swapPartId);
  if (!part || part.lock || peek !== null) return;
  const issue = swapInstrument(part, b.dataset.i, BS());
  if (issue) {
    stat(issue.message);
    return;
  }
  if (playing) stop();
  sel = bars = multi = null;
  show();
  changed();
  blip(part);
});
function addPart(p) {
  song.parts.push(p);
  cs = p.id;
  sel = bars = multi = null;
  cur = { p: song.parts.length - 1, s: 0 };
  if (rig) tune(rig);
  show();
  changed();
  blip(p);
  document
    .querySelector(`.card[data-c="${p.id}"]`)
    ?.scrollIntoView({ inline: "nearest" });
}
const KN = [
  ["pitch", "Tuning", "In semitones, up or down"],
  ["bright", "Bright", "Dull to bright"],
  ["bite", "Bite", "Filter resonance"],
  ["drive", "Drive", "Distortion"],
  ["length", "Length", "Short to long"],
  ["room", "80s room", "A big room that cuts off suddenly"],
  ["echo", "Echo", "Repeats"],
  ["duck", "Pump", "How far the kick pushes this part down"],
  ["pan", "Left/right", "Where it sits between your speakers"],
  ["vol", "Volume", "Loudness"],
  [
    "retro",
    "Retro",
    "Like a 1992 computer: low quality, coarser sound and more even hits",
  ],
];
const controlLimits = (key) => key === "pitch" ? [-12, 12] : key === "pan" ? [-50, 50] : key === "wires" ? [0, 1] : [0, 100];
function side() {
  const p = parts().find((p) => p.id == cs);
  if (!p) {
    $("side").innerHTML =
      '<span class="lg">Click an instrument above to adjust it.</span>';
    return;
  }
  const T = I(p),
    dis = p.lock || peek != null ? "disabled" : "";
  $("side").innerHTML =
    `<input id="nm" aria-label="Name" value="${esc(p.name)}" maxlength="24" style="font-weight:600" ${dis}><div class="row" style="margin-top:8px"><button data-a="hear">Hear</button><button data-a="mute" class="${p.mute ? "on" : ""}">Mute</button><button data-a="solo" class="${p.solo ? "on" : ""}">Solo</button><button data-a="lock" class="${p.lock ? "on" : ""}">${p.lock ? "Locked" : "Lock"}</button></div>
 <label>Sound<select id="snd" ${dis}>${soundOptions(p)}</select></label>
 <div id="recorded-sound-status">${soundControls(p)}</div>
 ${p.k.wires != null ? `<label style="display:flex;gap:7px;align-items:center;color:var(--tx)"><input type="checkbox" id="wires" ${p.k.wires ? "checked" : ""} ${dis}> Snare wires on</label>` : ""}
 ${T.fr ? `<label>Written as</label><div class="row" style="margin-top:3px"><button data-a="notes" class="${tabOn(p) ? "" : "on"}">Notes</button><button data-a="tab" class="${tabOn(p) ? "on" : ""}">Tab</button></div>` : ""}
 <div class="kn">${KN.filter((k) => k[0] == "retro" || p.k[k[0]] != null)
   .map(
     (k) =>
       `<span title="${k[2]}">${k[1]}</span><input type="range" data-k="${k[0]}" aria-label="${k[1]}" min="${controlLimits(k[0])[0]}" max="${controlLimits(k[0])[1]}" value="${p.k[k[0]] ?? 0}" ${(p.lock && k[0] != "vol" && k[0] != "pan") || peek != null ? "disabled" : ""}><span>${p.k[k[0]] ?? 0}</span>`,
   )
   .join("")}</div>
 <div class="row"><button data-a="swap" ${dis}>Swap instrument</button><button data-a="dup" ${dis && peek != null ? "disabled" : ""}>Duplicate</button><button data-a="rm" ${dis}>Remove</button></div>`;
}
const me = () => song.parts.find((p) => p.id == cs);

function copyPart(part, existingParts) {
  const { id, name } = newPart(Object.hasOwn(INST, part.inst) ? part.inst : "piano", existingParts);
  return { ...cp(part), id, name, lock: false };
}

function removeSongPart(current, part) {
  current.parts = current.parts.filter((other) => other !== part);
}

function removePart(part) {
  removeSongPart(song, part);
  cs = song.parts[0]?.id;
  sel = bars = multi = null;
  cur = { p: 0, s: 0 };
  show();
  changed();
  stat(part.name + " removed. Undo brings it back.");
}

function renamePart(part, name) {
  part.name = name.trim() || I(part).n;
}

function setPartFlags(targets, flag, enabled) {
  for (const part of targets) {
    if (Boolean(part[flag]) !== enabled) part[flag] = enabled;
  }
}

function togglePartFlag(part, flag) {
  setPartFlags([part], flag, !part[flag]);
  if (rig) tune(rig);
  if (flag === "mute" || flag === "solo") prepareActiveRecordings();
  band();
  side();
  changed();
}

$("side").addEventListener("click", (e) => {
  const a = e.target.dataset.a;
  if (!a) return;
  if (a == "get-sound") {
    const part = parts().find((p) => p.id === cs);
    if (part) void getSound(part.inst);
    return;
  }
  if (a == "hear") {
    blip(parts().find((p) => p.id == cs));
    return;
  }
  if (peek != null) {
    stat('Press "Back to now" to change things.');
    return;
  }
  const p = me();
  if (!p) return;
  if (a == "tab" || a == "notes") {
    p.view = a;
    side();
    changed();
    return;
  }
  if (a === "swap") {
    if (!p.lock) chooseInstrument(p);
    return;
  }
  if (a == "dup") {
    addPart(copyPart(p, song.parts));
    return;
  }
  if (a == "rm") {
    removePart(p);
    return;
  }
  togglePartFlag(p, a);
});
$("side").addEventListener("change", (e) => {
  const t = e.target,
    p = me();
  if (!p || peek != null) return;
  if (t.id == "nm") {
    renamePart(p, t.value);
    band();
    changed();
    return;
  }
  if (t.dataset.k) {
    knobEditing = false;
    changed();
    blip(p);
    return;
  }
  if (p.lock) return;
  if (t.id == "wires") p.k.wires = t.checked ? 1 : 0;
  else if (t.id == "snd") {
    p.k.snd = t.value;
    refreshSoundControls();
    prepareActiveRecordings();
  }
  else return;
  if (rig) tune(rig);
  blip(p);
  changed();
});
$("side").addEventListener("input", (e) => {
  const t = e.target,
    p = me();
  if (!t.dataset.k || !p) return;
  p.k[t.dataset.k] = +t.value;
  t.nextElementSibling.textContent = t.value;
  if (rig) tune(rig);
  knobEditing = true;
});
/* ---------- kept versions ---------- */
const keptVersionLimit = 5;

function vers() {
  const v = song.versions;
  $("ver").innerHTML = v.length
    ? v
        .map((x, i) => `<option value="${i}">${esc(x.label)}</option>`)
        .reverse()
        .join("")
    : "<option>No older version yet</option>";
  if (peek != null) $("ver").value = peek;
  for (const b of ["ab", "back", "ver"]) {
    $(b).disabled = !v.length;
    $(b).style.display = v.length ? "" : "none";
  }
  $("ab").textContent = peek != null ? "Back to now" : "Hear / see it";
  $("ab").classList.toggle("on", peek != null);
}
function keepSongVersion(current, author) {
  const time = new Date().toLocaleTimeString([], {
    hour: "numeric",
    minute: "2-digit",
    second: "2-digit",
  });
  const version = { label: `${author}, ${time}`, bars: current.bars, parts: cp(current.parts) };
  current.versions.push(version);
  const dropped = current.versions.length > keptVersionLimit ? current.versions.shift() : null;
  return { version, dropped };
}

function keepVersion() {
  if (!song || peek != null) return;
  keepSongVersion(song, "Yours");
  vers();
  changed();
  stat("Version kept");
}
$("keep").onclick = keepVersion;
const look = (i) => {
  const previousCount = visibleBars();
  peek = i;
  if (playing && visibleBars() !== previousCount) stop();
  sel = bars = multi = null;
  at = Math.min(at, END() - 1);
  cur.s = Math.min(cur.s, END() - 1);
  if (!parts().some((p) => p.id == cs)) cs = parts()[0]?.id;
  if (rig) tune(rig);
  show();
};
$("ver").onchange = () => {
  if (peek != null) look(+$("ver").value);
};
$("ab").onclick = () => look(peek != null ? null : +$("ver").value);
function restoreSongVersion(current, version) {
  const restoredCount = version.bars ?? current.bars;
  if (restoredCount !== current.bars) {
    current.versions = versionsWithLengths(current.versions, current.bars);
    current.bars = restoredCount;
  }
  current.parts = cp(version.parts);
}

function restoreVersion(version) {
  if (playing && (version.bars ?? song.bars) !== visibleBars()) stop();
  restoreSongVersion(song, version);
  look(null);
  changed();
  stat("Went back. Undo returns to where you were.");
}
$("back").onclick = () => restoreVersion(song.versions[+$("ver").value]);
$("clr").onclick = () => {
  if (!song || peek != null) return;
  for (const p of song.parts) for (const n of p.notes) n[4] = 0;
  changed();
};
$("play").onclick = play;
$("del").onclick = del;
$("undo").onclick = () => requestHistory(false);
$("redo").onclick = () => requestHistory(true);
$("mSel").onclick = () => setMode("sel");
$("mWr").onclick = () => setMode("wr");
$("bpm").onchange = () => {
  if (!song) return;
  song.bpm = clamp(+$("bpm").value || 130, 60, 200);
  $("bpm").value = song.bpm;
  if (rig) tune(rig);
  changed();
};
$("durs").innerHTML = [
  [1, "1/16", "3"],
  [2, "1/8", "4"],
  [4, "1/4", "5"],
  [8, "1/2", "6"],
  [16, "Whole", "7"],
]
  .map((d) => `<button data-v="${d[0]}" title="Key ${d[2]}">${d[1]}</button>`)
  .join("");
$("durs").onclick = (e) => {
  if (e.target.dataset.v) setDur(+e.target.dataset.v);
};
function stat(t) {
  $("st").textContent = t;
}

/* ---------- score drawing ---------- */
const S = 8,
  PAD = 22,
  TS = 9.5;
let bps = 4,
  BW = 250,
  headerWidth = 96,
  out = [],
  ZM = 1,
  UP = [],
  DN = [],
  OFF = [],
  SH = 100;
function rows(SV, P) {
  UP = [];
  DN = [];
  OFF = [];
  let a = -22;
  for (const V of SV) {
    const p = P[V.ix[0]];
    let u = V.drum ? 38 : 30,
      d = V.drum ? 40 : 48;
    if (!V.drum && tabOn(p)) d = 16 + ((I(p).fr.length - 1) * TS) / 2 + 25;
    else if (!V.drum) {
      const td = topD(p),
        c = {};
      for (const j of V.ix)
        for (const n of P[j].notes)
          (c[n[0]] ??= []).push(((td - nD(P[j], n[1])) * S) / 2);
      for (const k in c) {
        const q = c[k],
          lo = Math.min(...q),
          hi = Math.max(...q),
          dn = q.reduce((x, y) => x + y) / q.length <= 2 * S;
        u = Math.max(u, 8 - lo, dn ? 0 : 31 - lo);
        d = Math.max(d, hi + 8, dn ? hi + 31 : 0);
      }
    }
    a += u;
    OFF.push(a);
    UP.push(u);
    DN.push(d);
    a += d;
  }
  SH = a + 22;
}
const barX = (i) => headerWidth + i * BW,
  sysY = (y) => 14 + y * (SH + 16),
  stY = (y, i) => sysY(y) + 22 + OFF[i],
  xOf = (s) =>
    barX(Math.floor(s / BS()) % bps) +
    PAD +
    ((s % BS()) * (BW - PAD)) / BS() +
    5;
const Ln = (x1, y1, x2, y2, w = 1, c = "#333") =>
    out.push(
      `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${c}" stroke-width="${w}"/>`,
    ),
  T = (x, y, t, s, c = "#222", e = "") =>
    out.push(
      `<text x="${x}" y="${y}" font-size="${s}" fill="${c}" ${e}>${t}</text>`,
    );
const okv = (o, v) =>
    v == 16
      ? o == 0
      : v == 12
        ? o == 0 || o == 4
        : v == 8
          ? o % 8 == 0 || o == 4
          : v == 6
            ? o % 8 == 0 || o % 8 == 2
            : v == 4
              ? o % 2 == 0
              : v == 3
                ? o % 4 < 2
                : v == 2
                  ? o % 4 < 3
                  : true,
  VAL = [16, 12, 8, 6, 4, 3, 2, 1],
  restv = (o, v) =>
    v == 16
      ? o == 0
      : v == 8
        ? o % 8 == 0
        : v == 4
          ? o % 4 == 0
          : v == 2
            ? o % 2 == 0
            : v == 1;
function pieces(notes, drum) {
  const g = new Map();
  for (const n of notes) {
    if (!g.has(n.n[0])) g.set(n.n[0], []);
    g.get(n.n[0]).push(n);
  }
  const on = [...g.keys()].sort((a, b) => a - b),
    end = END(),
    r = [];
  let t = 0;
  const cut = (a, b, ns) => {
    let first = true;
    while (a < b) {
      const o = a % BS(),
        room = Math.min(b - a, BS() - o);
      if (!ns && room == BS()) {
        r.push({ s: a, v: 16, ns, first });
        a += room;
        continue;
      }
      const v = VAL.find((v) => v <= room && (ns ? okv(o, v) : restv(o, v)));
      r.push({ s: a, v, ns, tie: ns && a + v < b, first });
      a += v;
      first = false;
    }
  };
  on.forEach((s, i) => {
    const nxt = on[i + 1] ?? end;
    if (t < s) cut(t, s, null);
    let d = drum
      ? Math.min(nxt - s, 4 - (s % 4))
      : Math.min(g.get(s)[0].n[2], nxt - s);
    cut(s, s + d, g.get(s));
    t = s + d;
  });
  if (t < end) cut(t, end, null);
  return r;
}
const COL = ["#1c1c1c", "var(--you)", "var(--cl)"],
  tabTop = (p, t) => t + 16 - ((I(p).fr.length - 1) * TS) / 2;
const FLAT_POSITIONS = {
  bass: [20, 23, 19, 22, 18, 21, 17],
  treble: [34, 37, 33, 36, 32, 35, 31],
};
const SHARP_POSITIONS = {
  bass: [24, 21, 25, 22, 19, 23, 20],
  treble: [38, 35, 39, 36, 33, 37, 34],
};
// Draw the clefs and short rests directly so readers see standard notation
// even when the host system has no music font.
function drawClef(x, y, bass) {
  if (bass) {
    out.push(`<g transform="translate(${x} ${y})" fill="#222">
      <path d="M0 4c1-8 14-10 17-2 5 11-8 18-17 20 7-4 15-12 13-19C12-2 7-3 4 1c6-2 7 6 2 7C3 9 0 7 0 4z"/>
      <circle cx="22" cy="0" r="1.8"/><circle cx="22" cy="8" r="1.8"/>
    </g>`);
  } else {
    out.push(`<path transform="translate(${x} ${y})" fill="none" stroke="#222" stroke-width="2.2"
      stroke-linecap="round" stroke-linejoin="round"
      d="M11 4C1 1 4-9 13-10c11-2 15 12 4 14C0 7-6-10 5-19c5-5 17-11 13-22-8 0-10 16-7 28l6 27c2 9-10 11-11 4-1-3 3-5 5-3"/>`);
    out.push(`<circle cx="${x + 9}" cy="${y + 17}" r="2.4" fill="#222"/>`);
  }
}

function drawShortRest(x, y, length) {
  if (length === 4) {
    out.push(`<path transform="translate(${x} ${y})" fill="#555"
      d="M0-13l9 7-4 6 5 7c-4-3-8 0-4 5 1 1 2 1 4 1-7 4-11-5-7-8-7-4-2-9 0-12z"/>`);
    return;
  }
  const extra =
    length === 1
      ? '<path d="M-2-5q2 5 10 4M7-5L0 17"/><circle cx="-2" cy="-5" r="2.4" fill="#555"/>'
      : "";
  out.push(`<g transform="translate(${x} ${y})" stroke="#555" stroke-width="1.6" fill="none">
    <path d="M0-10q2 4 9 2L3 12"/><circle cx="0" cy="-10" r="2.4" fill="#555"/>
    ${extra}
  </g>`);
}

function draw() {
  if (!song) return;
  const box = $("score"),
    SV = staves(),
    P = parts();
  if (drag?.k != "n") rows(SV, P);
  const zv = +$("zm").value;
  ZM = zv || clamp(box.clientHeight / (SH + 18), 0.05, 1);
  const W = Math.max(300, (box.clientWidth - 2) / ZM),
    barCount = visibleBars(),
    meterX = Math.max(76, 52 + 8 * accidentalCount());
  headerWidth = meterX + 20;
  bps = W >= 1000 ? 4 : W >= 540 ? 2 : 1;
  BW = (W - headerWidth - 14) / bps;
  out = [];
  const ns = Math.ceil(barCount / bps);
  if (!SV.length) {
    box.innerHTML =
      '<p class="t" style="color:#444;padding:30px;font-size:16px">Your band is empty. Press <b>Add instrument</b> above to start.</p>';
    strip();
    where();
    return;
  }
  for (let y = 0; y < ns; y++) {
    const y0 = sysY(y),
      yl = stY(y, SV.length - 1) + 4 * S,
      barsInSystem = Math.min(bps, barCount - y * bps);
    SV.forEach((V, i) => {
      const p = P[V.ix[0]],
        t = stY(y, i),
        x2 = barX(barsInSystem),
        tb = !V.drum && tabOn(p);
      for (let b = 0; b < barsInSystem; b++) {
        const B = y * bps + b;
        if (peek === null && agentBars?.revision === displayedVersion &&
            agentBars.applied.some((item) => item.bars && B + 1 >= item.bars[0] && B + 1 <= item.bars[1] &&
              (!item.id || V.ix.some((index) => P[index].id === item.id))))
          out.push(`<rect x="${barX(b)}" y="${t - UP[i] + 1}" width="${BW}" height="3" fill="var(--cl)"/>`);
        if (bars && B >= bars.b0 && B <= bars.b1 && i >= bars.a && i <= bars.b)
          out.push(
            `<rect x="${barX(b)}" y="${t - UP[i] + 1}" width="${BW}" height="${UP[i] + DN[i] - 2}" fill="#ffd95a" opacity=".32"/>`,
          );
      }
      if (tb)
        for (let k = 0; k < I(p).fr.length; k++)
          Ln(10, tabTop(p, t) + k * TS, x2, tabTop(p, t) + k * TS, 0.8, "#888");
      else
        for (let k = 0; k < 5; k++)
          Ln(10, t + k * S, x2, t + k * S, 0.8, "#777");
      const act = V.ix.some((j) => P[j].id == cs);
      T(
        12,
        t - 20,
        esc(V.name) + (!V.drum && p.lock ? " (locked)" : ""),
        12,
        act ? "#111" : "#666",
        `class="t" font-weight="${act ? 700 : 400}"`,
      );
      if (V.drum)
        out.push(
          `<rect x="20" y="${t + S}" width="4" height="${2 * S}" fill="#222"/><rect x="28" y="${t + S}" width="4" height="${2 * S}" fill="#222"/>`,
        );
      else if (tb)
        "TAB"
          .split("")
          .forEach((c, k) =>
            T(18, t + 8 + k * 13, c, 14, "#222", 'class="t" font-weight="700"'),
          );
      else {
        const bs = I(p).clef == "bass";
        drawClef(15, bs ? t + S : t + 3 * S, bs);
        if (wr(p))
          T(
            24,
            t + 4 * S + (bs ? 6 : 17),
            "8",
            10,
            "#222",
            'class="t" font-style="italic"',
          );
        const signature = song.fifths > 0 ? SHARP_POSITIONS : FLAT_POSITIONS;
        signature[bs ? "bass" : "treble"].slice(0, accidentalCount()).forEach((d, k) => {
          T(44 + k * 8, t + ((topD(p) - d) * S) / 2 + 4, accidentalGlyph(Math.sign(song.fifths)), 19);
        });
      }
      if (y == 0 && BS() % 4 == 0) {
        T(
          meterX,
          t + 2 * S - 1,
          BS() / 4,
          19,
          "#222",
          'class="t" font-weight="800"',
        );
        T(meterX, t + 4 * S - 1, 4, 19, "#222", 'class="t" font-weight="800"');
      }
      for (let b = 0; b < barsInSystem; b++)
        out.push(
          `<rect class="bg" data-p="${i}" data-b="${y * bps + b}" x="${barX(b)}" y="${t - UP[i]}" width="${BW}" height="${UP[i] + DN[i]}" fill="transparent"/>`,
        );
    });
    for (let b = 0; b <= barsInSystem; b++) {
      Ln(
        barX(b),
        stY(y, 0),
        barX(b),
        yl,
        b === barsInSystem && y === ns - 1 ? 3 : 1.1,
      );
      if (b < barsInSystem)
        T(
          barX(b) + 3,
          y0 + 3,
          y * bps + b + 1,
          13,
          "#777",
          `class="t sk" data-sk="${y * bps + b}"`,
        );
    }
    Ln(10, stY(y, 0), 10, yl, 1.6);
  }
  SV.forEach((V, i) => {
    const p0 = P[V.ix[0]],
      tb = !V.drum && tabOn(p0),
      all = V.ix.flatMap((j) => P[j].notes.map((n) => ({ n, j }))),
      pc = pieces(all, V.drum),
      done = new Set(),
      dup = {};
    if (V.drum) {
      const c = {};
      for (const j of V.ix) {
        const k = I(P[j]).line + I(P[j]).hd;
        dup[j] = c[k] = (c[k] ?? -1) + 1;
      }
    }
    let acc = {},
      ab = -1;
    const td = V.drum ? 38 : topD(p0),
      Y = (s) => Math.floor(s / BS() / bps),
      sm = new Map();
    if (tb) {
      const g = {};
      for (const o of all) (g[o.n[0]] ??= []).push(o.n);
      for (const k in g) strs(p0, g[k]).forEach((v, n) => sm.set(n, v));
    }
    const yN = (o, y) =>
      tb
        ? tabTop(p0, stY(y, i)) + (I(p0).fr.length - 1 - sm.get(o.n)) * TS
        : stY(y, i) + ((td - nD(P[o.j], o.n[1])) * S) / 2;
    pc.forEach((e, ix) => {
      const y = Y(e.s),
        x = xOf(e.s),
        t = stY(y, i);
      if (!e.ns) {
        if (e.v == 16)
          out.push(
            `<rect x="${x + BW / 2 - 30}" y="${t + S}" width="12" height="4" fill="#444"/>`,
          );
        else if (e.v == 8)
          out.push(
            `<rect x="${x}" y="${t + 2 * S - 4}" width="12" height="4" fill="#444"/>`,
          );
        else if (e.v != null) drawShortRest(x, t + 2 * S, e.v);
        return;
      }
      const B = Math.floor(e.s / BS());
      if (B != ab) {
        acc = {};
        ab = B;
      }
      for (const o of e.ns) {
        const n = o.n,
          p = P[o.j],
          yy = yN(o, y),
          c = COL[n[4] || 0],
          xx = x + (dup[o.j] || 0) * 8,
          isS =
            (sel && sel.p == o.j && sel.s == n[0] && sel.m == n[1]) ||
            (multi && multi.has(o.j + ":" + n[0] + ":" + n[1]));
        if (tb) {
          if (e.first) {
            const f = n[1] - I(p).fr[sm.get(n)],
              w = f > 9 ? 15 : 9;
            out.push(
              `<rect x="${x - w / 2}" y="${yy - 6}" width="${w}" height="12" fill="${isS ? "#8fc0ff" : "#fbfaf6"}"/>`,
            );
            T(
              x,
              yy + 4.5,
              f,
              13,
              c,
              'class="t" text-anchor="middle" font-weight="600"',
            );
          }
        } else {
          for (let k = -1; t + k * S >= yy - 1; k--)
            Ln(xx - 8, t + k * S, xx + 8, t + k * S, 1, "#555");
          for (let k = 5; t + k * S <= yy + 1; k++)
            Ln(xx - 8, t + k * S, xx + 8, t + k * S, 1, "#555");
          if (isS)
            out.push(
              `<circle cx="${xx}" cy="${yy}" r="10" fill="#8fc0ff" opacity=".6"/>`,
            );
          if (!V.drum && e.first) {
            const sp = spell(n[1] + wr(p)),
              was = acc[sp.d] ?? keyAlt(sp.l);
            if (sp.a != was) {
              T(x - 14, yy + 4, accidentalGlyph(sp.a), 17, c);
              acc[sp.d] = sp.a;
            }
          }
          const ty = V.drum ? I(p).hd : "o";
          if (ty == "o" && dup[o.j])
            out.push(
              `<path d="M${xx - 6} ${yy + 4}L${xx} ${yy - 5}L${xx + 6} ${yy + 4}z" fill="${c}"/>`,
            );
          else if (ty == "o")
            out.push(
              `<ellipse cx="${xx}" cy="${yy}" rx="5.4" ry="3.9" transform="rotate(-20 ${xx} ${yy})" fill="${e.v >= 8 ? "#fbfaf6" : c}" stroke="${c}" stroke-width="1.5"/>`,
            );
          else {
            Ln(xx - 4, yy - 4, xx + 4, yy + 4, 1.8, c);
            Ln(xx - 4, yy + 4, xx + 4, yy - 4, 1.8, c);
            if (ty == "xo")
              out.push(
                `<circle cx="${xx}" cy="${yy - 11}" r="3.2" fill="none" stroke="${c}" stroke-width="1.2"/>`,
              );
          }
          if ([3, 6, 12].includes(e.v))
            out.push(
              `<circle cx="${xx + 10}" cy="${yy - ((td - nD(p, n[1])) % 2 == 0 ? S / 2 : 0)}" r="1.7" fill="${c}"/>`,
            );
        }
        if (e.tie) {
          const nx2 = pc[ix + 1],
            x3 = Y(nx2.s) == y ? xOf(nx2.s) : x + 22;
          out.push(
            `<path d="M${x + 6} ${yy + 6} Q${(x + x3) / 2} ${yy + 15} ${x3 - 6} ${yy + 6}" fill="none" stroke="${c}" stroke-width="1.4"/>`,
          );
        }
        out.push(
          `<rect class="hd" data-p="${o.j}" data-s="${n[0]}" data-m="${n[1]}" x="${xx - 9}" y="${yy - 6}" width="18" height="12" fill="transparent"><title>${esc(p.name)}${V.drum ? "" : " " + pname(p, n[1])}</title></rect>`,
        );
      }
    });
    pc.forEach((e, ix) => {
      if (!e.ns || e.v == 16 || done.has(e)) return;
      let gp = [e];
      if (e.v < 4)
        for (
          let j = ix + 1;
          j < pc.length &&
          pc[j].ns &&
          pc[j].v < 4 &&
          Math.floor(pc[j].s / 4) == Math.floor(e.s / 4);
          j++
        )
          gp.push(pc[j]);
      gp.forEach((z) => done.add(z));
      const y = Y(e.s),
        t = stY(y, i),
        ys = gp.flatMap((z) => z.ns.map((n) => yN(n, y))),
        mid = t + 2 * S,
        up = !tb && (V.drum || ys.reduce((a, b) => a + b) / ys.length > mid),
        bt = tb ? tabTop(p0, t) + (I(p0).fr.length - 1) * TS + 7 : 0,
        tip = tb ? bt + 13 : up ? Math.min(...ys) - 27 : Math.max(...ys) + 27,
        sx = (z) => xOf(z.s) + (tb ? 0 : up ? 5 : -5),
        bm = gp.length > 1;
      for (const z of gp) {
        const a = z.ns.map((n) => yN(n, y));
        Ln(
          sx(z),
          tb ? bt : up ? Math.max(...a) : Math.min(...a),
          sx(z),
          tip,
          1.3,
          "#1c1c1c",
        );
      }
      const D = up ? 1 : -1,
        gap = tb ? 5 : 6;
      if (bm) {
        Ln(
          sx(gp[0]) - 0.6,
          tip,
          sx(gp.at(-1)) + 0.6,
          tip,
          tb ? 3 : 4,
          "#1c1c1c",
        );
        gp.forEach((z, j) => {
          if (z.v != 1) return;
          const n = gp[j + 1],
            pr = gp[j - 1],
            y2 = tip + gap * D;
          if (n && n.v == 1)
            Ln(sx(z) - 0.6, y2, sx(n) + 0.6, y2, tb ? 3 : 4, "#1c1c1c");
          else if (!(pr && pr.v == 1))
            Ln(sx(z), y2, sx(z) + (n ? 8 : -8), y2, tb ? 3 : 4, "#1c1c1c");
        });
      } else if (e.v < 4)
        for (let k = 0; k < (e.v == 1 ? 2 : 1); k++) {
          const a = tip + k * gap * D;
          out.push(
            tb
              ? `<path d="M${sx(e)} ${a} l6 ${-3}" stroke="#1c1c1c" stroke-width="1.8"/>`
              : `<path d="M${sx(e)} ${a} q1 ${6 * D} 6 ${9 * D} q3 ${4 * D} 1 ${9 * D}" fill="none" stroke="#1c1c1c" stroke-width="1.8"/>`,
          );
        }
    });
  });
  if (mode == "wr" && peek == null) {
    const i = SV.findIndex((V) => V.ix.includes(cur.p));
    if (i >= 0) {
      const y = Math.floor(cur.s / BS() / bps);
      out.push(
        `<rect x="${xOf(cur.s) - 8}" y="${stY(y, i) - 24}" width="16" height="${DN[i] + 20}" fill="#1667d9" opacity=".14" pointer-events="none"/>`,
      );
    }
  }
  box.innerHTML = `<svg role="img" aria-label="Sheet for ${SV.length} staves" width="${W * ZM}" height="${(sysY(ns) + 4) * ZM}" viewBox="0 0 ${W} ${sysY(ns) + 4}">${out.filter((x) => !x.includes("data-sk")).join("")}${out.filter((x) => x.includes("data-sk")).join("")}<rect id="ph" width="2.500" height="${SH}" fill="#d22" opacity="0" pointer-events="none"/></svg>`;
  where();
  strip();
}

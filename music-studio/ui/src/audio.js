/* ---------- sound ---------- */
const hz = (m) => 440 * 2 ** ((m - 69) / 12);
let noiseBuf = null;
const curve = (dr) => {
  const a = 1 + (dr / 100) * 14,
    n = 1024,
    cv = new Float32Array(n);
  for (let i = 0; i < n; i++) {
    const x = (i / (n - 1)) * 2 - 1;
    cv[i] = (Math.tanh(a * x) / Math.tanh(a)) * (1 - dr / 260);
  }
  return cv;
};
function makeRig(c, arrangement = null, unbounded = false) {
  let seed = 173;
  const random = arrangement ?
    () => ((seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296) : Math.random;
  let noise = arrangement ? null : noiseBuf;
  if (!noise || noise.sampleRate !== c.sampleRate) {
    noise = new AudioBuffer({ length: c.sampleRate, sampleRate: c.sampleRate });
    const data = noise.getChannelData(0);
    for (let i = 0; i < data.length; i++) data[i] = random() * 2 - 1;
    if (!arrangement) noiseBuf = noise;
  }
  const r = { c, arrangement, random, noise, p: Object.create(null) },
    m = c.createGain();
  m.gain.value = 0.62;
  const k = c.createDynamicsCompressor();
  k.threshold.value = -10;
  k.ratio.value = 6;
  k.attack.value = 0.004;
  k.release.value = 0.12;
  const lv = c.createGain();
  lv.gain.value = 0.6;
  m.connect(k);
  k.connect(lv);
  const ceiling = c.createWaveShaper();
  ceiling.curve = Float32Array.from({ length: 4097 }, (_, i) => {
    const value = (i - 2048) / 2048;
    const magnitude = Math.abs(value);
    return Math.sign(value) * (magnitude <= 0.9 ? magnitude : 0.9 + (magnitude - 0.9) * 0.8);
  });
  if (unbounded) lv.connect(c.destination);
  else {
    lv.connect(ceiling);
    ceiling.connect(c.destination);
  }
  const dl = c.createDelay(1),
    fb = c.createGain(),
    dg = c.createBiquadFilter();
  fb.gain.value = 0.38;
  dg.type = "lowpass";
  dg.frequency.value = 2400;
  dl.connect(dg);
  dg.connect(fb);
  fb.connect(dl);
  dg.connect(m);
  r.dl = dl;
  r.master = m;
  const sr = c.sampleRate,
    gl = Math.floor(sr * 0.34),
    ir = c.createBuffer(2, gl, sr);
  for (let ch = 0; ch < 2; ch++) {
    const d = ir.getChannelData(ch);
    let lp = 0;
    for (let i = 0; i < gl; i++) {
      const t = i / sr,
        w = random() * 2 - 1;
      lp += (w - lp) * 0.62;
      d[i] =
        lp *
        Math.min(1, t / 0.006) *
        (1 - t * 0.9) *
        (t > 0.3 ? Math.max(0, 1 - (t - 0.3) / 0.03) : 1);
    }
  }
  const rh = c.createBiquadFilter(),
    cv = c.createConvolver(),
    rg = c.createGain();
  rh.type = "highpass";
  rh.frequency.value = 170;
  cv.buffer = ir;
  rg.gain.value = 5.5;
  rh.connect(cv);
  cv.connect(rg);
  rg.connect(m);
  r.room = rh;
  return r;
}
function chan(r, p) {
  if (r.p[p.id]) return r.p[p.id];
  const c = r.c,
    G = () => c.createGain(),
    i = G(),
    w = c.createWaveShaper(),
    sp = c.createBiquadFilter(),
    du = G(),
    pn = c.createStereoPanner(),
    v = G(),
    e = G(),
    ro = G();
  w.oversample = "2x";
  sp.type = "lowpass";
  sp.frequency.value = 20000;
  i.connect(w);
  w.connect(sp);
  sp.connect(du);
  du.connect(v);
  const un = G();
  un.gain.value = Math.SQRT2;
  v.connect(pn);
  pn.connect(un);
  un.connect(r.master);
  v.connect(e);
  e.connect(r.dl);
  v.connect(ro);
  ro.connect(r.room);
  v.gain.value = 0;
  return (r.p[p.id] = { i, w, sp, du, pn, v, e, ro, dr: -1, nw: 1 });
}
function tune(r) {
  const P = r.arrangement?.parts ?? parts(),
    solo = P.some((p) => p.solo),
    t = r.c.currentTime;
  r.dl.delayTime.value = (60 / (r.arrangement?.bpm ?? song.bpm)) * 0.75;
  for (const p of P) {
    const b = chan(r, p),
      k = { ...defK(p.inst), ...p.k },
      g = p.mute || (solo && !p.solo) ? 0 : (k.vol / 100) ** 1.5 * 1.3;
    if (b.nw) {
      b.v.gain.value = g;
      b.nw = 0;
    } else b.v.gain.setTargetAtTime(g, t, 0.01);
    b.e.gain.value = (k.echo / 100) * 0.7;
    b.ro.gain.value = (k.room / 100) ** 1.4 * 1.5;
    b.pn.pan.value = (k.pan || 0) / 50;
    const rl = recordingBank(p, r) ? 0 : k.retro || 0;
    b.sp.frequency.value =
      (I(p).amp ? 2600 + k.bright * 45 : 22000) * 2 ** (-rl / 36);
    const dv = k.drive + rl / 1000;
    if (b.dr != dv) {
      b.dr = dv;
      b.w.curve =
        I(p).drum || I(p).syn || k.drive || rl ? curve(k.drive) : null;
      if (rl) {
        const cv = b.w.curve,
          q = 2 ** (7 - rl * 0.045);
        b.w.curve = cv.map((v) => Math.round(v * q) / q);
      }
    }
  }
}
function env(g, t, a, pk, d, s, end, rl) {
  g.setValueAtTime(0, t);
  g.linearRampToValueAtTime(pk, t + a);
  g.setTargetAtTime(pk * s, t + a, d / 3);
  g.setTargetAtTime(0, Math.max(end, t + a), rl / 4);
}
function hit(r, p, m, t, len, vel) {
  const c = r.c,
    b = chan(r, p),
    k = { ...defK(p.inst), ...p.k },
    D = isD(p),
    out = b.i,
    rt = k.retro || 0,
    v = vel / 100 + ((0.9 - vel / 100) * rt) / 100,
    br = k.bright / 100,
    pf = D ? 2 ** (k.pitch / 12) : 1,
    L = 0.4 + (k.length / 100) * 1.2;
  const G = (to) => {
      const g = c.createGain();
      g.gain.value = 0;
      g.connect(to || out);
      return g;
    },
    O = (ty, f, to, end, det = 0) => {
      const o = c.createOscillator();
      o.type = ty;
      o.frequency.setValueAtTime(f * pf, t);
      o.detune.value = det;
      o.connect(to);
      o.start(t);
      o.stop(end);
      return o;
    };
  const N = (ty, f, q, pk, d, at = t) => {
    const s = c.createBufferSource();
    s.buffer = r.noise;
    s.loop = true;
    const fl = c.createBiquadFilter();
    fl.type = ty;
    fl.frequency.value = Math.min(20000, f * pf);
    fl.Q.value = q;
    const g = G();
    s.connect(fl);
    fl.connect(g);
    g.gain.setValueAtTime(pk, at);
    g.gain.exponentialRampToValueAtTime(0.0008, at + d);
    s.start(at, r.random() * 0.5);
    s.stop(at + d + 0.02);
  };
  const n = p.inst;
  if (n === "kick") {
    for (const q of r.arrangement?.parts ?? parts()) {
      if (q.k.duck) {
        const d = chan(r, q).du.gain;
        d.setValueAtTime(1 - q.k.duck / 100, t);
        d.linearRampToValueAtTime(1, t + 0.21);
      }
    }
  }
  if (recordedHit(r, p, m, t, len, v, b, k)) return;
  if (D) {
    if (n === "kick" && k.snd !== "techno") {
      const g = G();
      g.gain.setValueAtTime(0.95 * v, t);
      g.gain.setTargetAtTime(0, t + 0.03, 0.06 * L);
      const o = O("sine", 125, g, t + 0.7);
      o.frequency.exponentialRampToValueAtTime(58 * pf, t + 0.05);
      N("bandpass", 2600 + 1800 * br, 1, 0.5 * v, 0.02);
      N("lowpass", 420, 0.7, 0.35 * v, 0.06);
    } else if (n === "snare" && k.snd !== "techno") {
      for (const [f, a, d] of [
        [196, 0.42, 0.13],
        [331, 0.24, 0.08],
      ]) {
        const g = G();
        g.gain.setValueAtTime(a * v, t);
        g.gain.exponentialRampToValueAtTime(0.001, t + d * L);
        const o = O("sine", f * 1.18, g, t + d * L + 0.05);
        o.frequency.exponentialRampToValueAtTime(f * pf, t + 0.025);
      }
      N("bandpass", 2100 + 1400 * br, 0.6, 0.75 * v, 0.05);
      N("highpass", 2600 + 2000 * br, 0.6, 0.34 * v, 0.2 * L);
    } else if (n == "kick") {
      const g = G();
      g.gain.setValueAtTime(v, t);
      g.gain.setTargetAtTime(0, t + 0.06 * L, 0.085 * L);
      const o = O("sine", 190, g, t + 0.8);
      o.frequency.exponentialRampToValueAtTime(47 * pf, t + 0.085);
      N("highpass", 1800, 0.7, 0.22 * v * br * 2, 0.014);
    } else if (n == "snare") {
      const g = G();
      g.gain.setValueAtTime(0.4 * v, t);
      g.gain.exponentialRampToValueAtTime(0.001, t + 0.12 * L);
      O("triangle", 185, g, t + 0.25 * L);
      N("highpass", 1100 + 2200 * br, 0.7, 0.42 * v, 0.17 * L);
    } else if (n == "clap")
      [0, 0.011, 0.024].forEach((d, i) =>
        N(
          "bandpass",
          1000 + 1000 * br,
          1.1,
          (0.5 + 0.2 * i) * v,
          i < 2 ? 0.012 : 0.18 * L,
          t + d,
        ),
      );
    else if (n == "hat")
      N("highpass", 6500 + 3500 * br, 0.8, 0.2 * v, 0.035 * L);
    else if (n == "ohat")
      N("highpass", 6000 + 3000 * br, 0.8, 0.2 * v, 0.21 * L);
    else {
      const f = c.createBiquadFilter();
      f.type = "bandpass";
      f.frequency.value = (900 + 2600 * br) * pf;
      f.Q.value = 3;
      const g = G();
      g.gain.setValueAtTime(0.42 * v, t);
      g.gain.exponentialRampToValueAtTime(0.001, t + 0.24 * L);
      f.connect(g);
      for (const q of [311, 467, 733, 1103]) O("square", q, f, t + 0.35 * L);
    }
    return;
  }
  const f = hz(m),
    end = t + len * (0.35 + (k.length / 100) * 0.62),
    fl = c.createBiquadFilter(),
    g = G(),
    F = fl.frequency;
  fl.type = "lowpass";
  fl.connect(g);
  fl.Q.value = ((k.bite || 0) / 100) * 17;
  const lo = 70 + f * 0.6,
    hi = Math.min(15000, lo + (200 + br * br * 7800) * (0.45 + v * 0.7));
  if (p.inst == "synthbass") {
    O("sawtooth", f, fl, end + 0.3);
    O("square", f, fl, end + 0.3, -9);
    const s = G();
    O("sine", f, s, end + 0.3);
    env(s.gain, t, 0.004, 0.42 * v, 0.2, 0.8, end, 0.05);
    F.setValueAtTime(hi, t);
    F.setTargetAtTime(lo, t + 0.005, 0.055);
    env(g.gain, t, 0.003, 0.36 * v, 0.15, 0.65, end, 0.05);
  } else if (p.inst == "acid") {
    O("sawtooth", f, fl, end + 0.3);
    O("square", f * 1.005, fl, end + 0.3, -1200);
    F.setValueAtTime(hi, t);
    F.setTargetAtTime(lo + hi * 0.07, t + 0.004, 0.09);
    env(g.gain, t, 0.003, 0.27 * v, 0.18, 0.5, end, 0.07);
  } else if (p.inst == "synhorn") {
    for (const d of [-11, 0, 9]) O("sawtooth", f, fl, end + 0.5, d);
    const top = lo + (hi - lo) * 0.55;
    F.setValueAtTime(lo, t);
    F.linearRampToValueAtTime(top, t + 0.07);
    F.setTargetAtTime(lo + (top - lo) * 0.55, t + 0.08, 0.22);
    env(g.gain, t, 0.035, 0.17 * v, 0.3, 0.75, end, 0.14);
  } else if (
    p.inst === "dulcimer" ||
    p.inst === "chimes" ||
    p.inst === "piano" ||
    I(p).fr
  ) {
    const sustain = Math.min(end, t + 0.8),
      plink = p.inst === "chimes" ? [1, 2.01, 3.98, 5.41] : [1, 2, 3, 4, 5];
    for (const [index, harmonic] of plink.entries()) {
      const partial = G(fl);
      O(
        index === 0 && I(p).fr ? "triangle" : "sine",
        f * harmonic,
        partial,
        sustain + 0.35,
      );
      const gain = v * (index === 0 ? 0.36 : (0.19 + br * 0.12) / (index + 1));
      env(
        partial.gain,
        t,
        0.002,
        gain,
        0.08 / (index + 1),
        0.28,
        sustain,
        0.07,
      );
    }
    F.setValueAtTime(Math.min(12000, hi + 1800), t);
    g.gain.value = 0.65;
  } else if (p.inst === "recorder" || p.inst === "arecorder") {
    O("sine", f, fl, end + 0.3);
    O("triangle", f * 2, fl, end + 0.3);
    F.setValueAtTime(hi * 0.65, t);
    env(g.gain, t, 0.025, 0.13 * v, 0.13, 0.72, end, 0.06);
  } else {
    for (const d of [-14, -5, 6, 13]) O("sawtooth", f, fl, end + 0.7, d);
    F.setValueAtTime(lo + (hi - lo) * 0.4, t);
    env(g.gain, t, 0.09, 0.12 * v, 0.4, 0.85, end, 0.25);
  }
}
let ctx = null,
  rig = null,
  playing = false,
  playingAttempt = null,
  playbackStart = null,
  playbackError = null,
  nx = 0,
  pos = 0,
  late = 0,
  q = [],
  tk = null,
  lit = -1;
const BS = () => song?.spb || 16;
let at = 0,
  lp = null,
  lpOn = false,
  fol = true,
  away = false;
const END = () => visibleBars() * BS();
function fire(r, step, t) {
  const st = 15 / song.bpm;
  for (const p of parts())
    for (const n of p.notes)
      if (n[0] == step) hit(r, p, n[1], t, n[2] * st, n[3]);
}
function tick() {
  if (!playing) return;
  while (nx < ctx.currentTime + 0.24) {
    if (q.length && lpOn && pos == (lp[1] + 1) * BS()) pos = lp[0] * BS();
    if (pos >= END()) pos = 0;
    if (nx < ctx.currentTime) {
      late++;
      nx = ctx.currentTime + 0.06;
    }
    fire(rig, pos, nx);
    q.push([nx, pos]);
    nx += 15 / song.bpm;
    pos++;
  }
}
async function sound() {
  if (!ctx) {
    ctx = new AudioContext({ latencyHint: "playback" });
    rig = makeRig(ctx);
  }
  await ctx.resume();
  tune(rig);
}
function play() {
  if (!song) return;
  if (playing || playbackStart) stop();
  else startPlayback();
}
function startPlayback(deadline = Infinity) {
  if (playbackStart) return playbackStart;
  const attempt = { deadline, failedRecordings: new Set() };
  playbackStart = attempt;
  playbackError = null;
  $("play").textContent = "Preparing…";
  void preparePlayback(attempt).finally(() => {
    if (playbackStart === attempt) {
      playbackStart = null;
      $("play").textContent = playing ? "Pause" : "Play";
    }
  });
  return attempt;
}
function cancelPlaybackStart(attempt = playbackStart) {
  if (!attempt || playbackStart !== attempt) return;
  playbackStart = null;
  $("play").textContent = "Play";
}
function audioClockAdvanced(since) {
  return ctx?.state === "running" && ctx.currentTime > since;
}
const nextAudioClockSample = () => new Promise((resolve) => setTimeout(resolve, 16));
async function waitForAudioClock(since, canWait) {
  while (canWait()) {
    if (audioClockAdvanced(since)) return true;
    await nextAudioClockSample();
  }
  return false;
}
function playbackState() {
  if (playing && ctx?.state === "running") return "playing";
  return playbackStart ? "starting" : "stopped";
}
function playbackRecordings() {
  const required = new Map();
  for (const part of activeParts({ parts: parts() })) {
    const key = recordingKey(part);
    if (key && part.notes.length) required.set(key, part);
  }
  return required;
}
function playbackProgress() {
  if (playbackState() !== "starting") return null;
  const required = playbackRecordings();
  let ready = 0;
  for (const key of required.keys()) {
    if (recordedBanks.has(key) || playbackStart.failedRecordings.has(key)) ready++;
  }
  return { ready, total: required.size };
}
function synthesizedFallbacks() {
  if (!song) return [];
  const failedRecordings = playbackStart?.failedRecordings ?? recordingErrors;
  return activeParts({ parts: parts() }).filter((part) => {
    const offersRecording = Object.hasOwn(soundCatalog, part.inst) || Object.hasOwn(recordedChoices, part.inst);
    if (!part.notes.length || (!chosenPreset(part) && !(offersRecording && wantsRecording(part)))) return false;
    const key = recordingKey(part);
    return !key || (!recordedBanks.has(key) && failedRecordings.has(key));
  }).map(({ id, name }) => ({ id, name }));
}
async function preparePlayback(attempt) {
  const initialTime = ctx?.currentTime ?? 0;
  const canStart = () => playbackStart === attempt && song && performance.now() < attempt.deadline;
  try {
    await sound();
    if (!(await waitForAudioClock(initialTime, canStart))) return;
    while (canStart()) {
      const missing = [...playbackRecordings()].find(([key]) =>
        !recordedBanks.has(key) && !attempt.failedRecordings.has(key));
      if (!missing) break;
      const [key, part] = missing;
      // A canceled start leaves the shared bank load available to the next start.
      await loadRecordedBank(ctx, part);
      if (recordingErrors.has(key)) attempt.failedRecordings.add(key);
    }
    if (!canStart()) return;
    tune(rig);
    if (!canStart()) return;
    beginPlayback(attempt);
  } catch (error) {
    if (playbackStart === attempt) {
      attempt.error = error.message;
      stop();
      playbackError = `Cannot play: ${error.message}`;
      stat(playbackError);
    }
  }
}
window.addEventListener("pagehide", () => cancelPlaybackStart());
function beginPlayback(attempt) {
  refreshSoundControls();
  rig.master.gain.setTargetAtTime(0.62, ctx.currentTime, 0.01);
  playing = true;
  playingAttempt = attempt;
  away = false;
  late = 0;
  q = [];
  lit = -1;
  pos = at;
  nx = ctx.currentTime + 0.12;
  $("play").textContent = "Pause";
  stat("");
  folBtn();
  if (!tk) {
    try {
      tk = new Worker(
        URL.createObjectURL(new Blob(["setInterval(()=>postMessage(0),35)"])),
      );
      tk.onmessage = tick;
    } catch (e) {
      tk = setInterval(tick, 35);
    }
  }
  tick();
  requestAnimationFrame(head);
}
function stop() {
  cancelPlaybackStart();
  if (!playing) return;
  playing = false;
  playingAttempt = null;
  $("play").textContent = "Play";
  away = false;
  folBtn();
  fresh(0.03);
  place(at);
  document
    .querySelectorAll(".card.lit")
    .forEach((c) => c.classList.remove("lit"));
  stat(late ? late + " late notes in that play" : "Played with no late notes");
}
function head() {
  if (!playing) return;
  while (q.length > 1 && q[1][0] <= ctx.currentTime) q.shift();
  if (q.length && q[0][0] <= ctx.currentTime) {
    const s = q[0][1];
    at = s;
    place(s, clamp((ctx.currentTime - q[0][0]) / (15 / song.bpm), 0, 1));
    if (s != lit) {
      lit = s;
      if (fol && !away) view(s);
      for (const p of parts()) {
        const c = document.querySelector(`.card[data-c="${p.id}"]`);
        if (c)
          c.classList.toggle(
            "lit",
            !p.mute &&
              p.notes.some((n) => s >= n[0] && s < n[0] + (isD(p) ? 2 : n[2])),
          );
      }
    }
  }
  requestAnimationFrame(head);
}
/* ---------- getting around while it plays ---------- */
const clock = (s) => {
  const t = Math.floor((s * 15) / song.bpm);
  return Math.floor(t / 60) + ":" + String(t % 60).padStart(2, "0");
};
function place(s, f = 0) {
  const h = $("ph");
  if (h) {
    const y = Math.floor(s / BS() / bps);
    h.setAttribute(
      "x",
      barX(Math.floor(s / BS()) % bps) +
        PAD +
        (((s % BS()) + f) * (BW - PAD)) / BS(),
    );
    h.setAttribute("y", sysY(y) + 8);
    h.setAttribute("opacity", playing ? 0.6 : 0.35);
  }
  const l = $("tlp");
  if (l) l.setAttribute("x", ((s + f) / END()) * tlW());
  const t = "Bar " + (Math.floor(s / BS()) + 1) + ", " + clock(s);
  if ($("tm").textContent != t) $("tm").textContent = t;
}
function view(s, force) {
  const sc = $("score"),
    y = Math.floor(s / BS() / bps),
    top = (sysY(y) - 13) * ZM,
    bot = (sysY(y + 1) - 15) * ZM;
  if (force || top < sc.scrollTop || bot > sc.scrollTop + sc.clientHeight)
    sc.scrollTop = top;
}
function fresh(t) {
  const o = rig;
  o.master.gain.cancelScheduledValues(ctx.currentTime);
  o.master.gain.setTargetAtTime(0, ctx.currentTime, t);
  setTimeout(() => o.master.disconnect(), t * 9000);
  rig = makeRig(ctx);
  tune(rig);
}
function seek(s, show = true) {
  if (!song) return;
  at = clamp(s, 0, END() - 1);
  if (playing) {
    fresh(0.006);
    q = [];
    lit = -1;
    pos = at;
    nx = ctx.currentTime + 0.05;
    tick();
  }
  place(at);
  if (show) view(at);
}
function folBtn() {
  $("fol").classList.toggle("on", fol && !away);
}
function wander() {
  if (playing && fol && !away) {
    away = true;
    folBtn();
    stat("Stopped following so you can look around. Press Follow to catch up");
  }
}
$("fol").onclick = () => {
  if (fol && !away) fol = false;
  else {
    fol = true;
    away = false;
    view(at);
  }
  folBtn();
};
$("score").addEventListener("wheel", wander, { passive: true });
$("score").addEventListener("touchmove", wander, { passive: true });
$("score").addEventListener("pointerdown", wander);
function setLoop(a, b, go = true) {
  lp = [Math.min(a, b), Math.max(a, b)];
  lpOn = true;
  strip();
  if (go) {
    const p = playing ? pos : at;
    if (
      p < lp[0] * BS() ||
      p > (lp[1] + 1) * BS() ||
      (!playing && p == (lp[1] + 1) * BS())
    )
      seek(lp[0] * BS());
    stat(
      lp[0] == lp[1]
        ? "Looping bar " + (lp[0] + 1)
        : `Looping bars ${lp[0] + 1} to ${lp[1] + 1}`,
    );
  }
}
function clearLoop() {
  lpOn = false;
  strip();
  stat("Loop off");
}
function loopBtn() {
  if (!song) return;
  if (lpOn) {
    clearLoop();
    return;
  }
  if (bars) setLoop(bars.b0, bars.b1);
  else if (lp) setLoop(...lp);
  else {
    const y = Math.floor(at / BS() / bps) * bps;
    setLoop(y, Math.min(visibleBars(), y + bps) - 1);
  }
}
$("loop").onclick = loopBtn;
$("home").onclick = () => seek(0);
const tlW = () => Math.max(1, $("tl").clientWidth);
function strip() {
  if (!song) return;
  const W = tlW(),
    N = visibleBars(),
    w = W / N,
    V = staves(),
    lh = Math.min(8, 30 / Math.max(1, V.length)),
    o = [],
    P = parts();
  if (lp && lp[1] >= N) {
    lpOn = false;
    lp = null;
  }
  V.forEach((v, i) => {
    for (let b = 0; b < N; b++) {
      let c = 0;
      for (const j of v.ix)
        if (!P[j].mute)
          for (const n of P[j].notes) if (Math.floor(n[0] / BS()) == b) c++;
      if (c)
        o.push(
          `<rect x="${(b * w + 1).toFixed(1)}" y="${(15 + i * lh).toFixed(1)}" width="${Math.max(1, w - 1.5).toFixed(1)}" height="${(lh - 1).toFixed(1)}" fill="${v.drum ? "#8d97a8" : "#6f9bd8"}" opacity="${Math.min(1, 0.35 + c * 0.06).toFixed(2)}"/>`,
        );
    }
  });
  const ev = [1, 2, 4, 8, 16].find((k) => k * w >= 26) || 16;
  for (let b = 0; b < N; b += ev)
    o.push(
      `<text x="${(b * w + 2).toFixed(1)}" y="11" font-size="10" fill="#9aa2af" class="t">${b + 1}</text>`,
    );
  if (lp) {
    const x = lp[0] * w,
      x2 = (lp[1] + 1) * w,
      c = lpOn ? "#ffc83d" : "#777";
    o.push(
      `<rect x="${x}" y="0" width="${x2 - x}" height="48" fill="${c}" opacity="${lpOn ? 0.22 : 0.1}"/>`,
      ...[x, x2 - 4].map(
        (q) =>
          `<rect x="${q}" y="0" width="4" height="48" fill="${c}" style="cursor:ew-resize"/>`,
      ),
    );
  }
  $("tl").innerHTML =
    o.join("") + '<rect id="tlp" y="0" width="2" height="48" fill="#ff4d4d"/>';
  $("loop").classList.toggle("on", lpOn);
  place(Math.min(at, END() - 1));
}
let td = null;
const tb = (e) => {
  const r = $("tl").getBoundingClientRect(),
    count = visibleBars();
  return [
    e.clientX - r.left,
    clamp(
      Math.floor(((e.clientX - r.left) / r.width) * count),
      0,
      count - 1,
    ),
  ];
};
$("tl").addEventListener("pointerdown", (e) => {
  if (!song) return;
  const [x, b] = tb(e),
    w = tlW() / visibleBars();
  $("tl").setPointerCapture(e.pointerId);
  td = { x, b, k: "new" };
  if (lp) {
    if (Math.abs(x - lp[0] * w) < 7) td = { x, b: lp[1], k: "edge" };
    else if (Math.abs(x - (lp[1] + 1) * w) < 7) td = { x, b: lp[0], k: "edge" };
  }
});
$("tl").addEventListener("pointermove", (e) => {
  if (!td) return;
  const [x, b] = tb(e);
  if (!td.mv && Math.abs(x - td.x) < 6) return;
  td.mv = true;
  if (!lp || !lpOn || lp[0] != Math.min(td.b, b) || lp[1] != Math.max(td.b, b))
    setLoop(td.b, b, false);
});
$("tl").addEventListener("pointerup", (e) => {
  if (!td) return;
  const t = td;
  td = null;
  if (t.mv) setLoop(...lp);
  else seek(tb(e)[1] * BS());
});
$("tl").addEventListener("pointercancel", () => {
  td = null;
});
async function blip(p, m) {
  if (playing || !p) return;
  await sound();
  await loadRecordedBank(ctx, p);
  refreshSoundControls();
  if (playing || playbackStart) return;
  rig.master.gain.setTargetAtTime(0.62, ctx.currentTime, 0.005);
  hit(rig, p, m ?? I(p).hear, ctx.currentTime + 0.03, isD(p) ? 0.2 : 0.45, 90);
}

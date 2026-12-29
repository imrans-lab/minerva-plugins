"use strict";
const $ = (id) => document.getElementById(id);
const J = JSON.stringify;
const cp = structuredClone;
const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
const esc = (value) =>
  String(value).replace(
    /[&<>"]/g,
    (char) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[char],
  );
let song = null;
let mode = "sel",
  dur = 2,
  sel = null,
  bars = null,
  multi = null;
let cur = { p: 0, s: 0 },
  peek = null,
  cs = null;
const parts = () => (peek === null ? song.parts : song.versions[peek].parts);
const visibleBars = () => (peek === null ? song.bars : (song.versions[peek].bars ?? song.bars));
/* ---------- instruments ---------- */
const PG = ["live", "Synthesized"],
  TE = ["techno", "Electronic"];
const DRUM = (n, ic, m, line, hd, snd) => ({
  n,
  ic,
  fam: "Drums",
  drum: 1,
  m,
  line,
  hd,
  snd,
  lo: m,
  hi: m,
  hear: m,
});
const INST = {
  alarm: {
    n: "Battle klaxon",
    ic: "horn",
    fam: "Strings and brass",
    clef: "treble",
    lo: 45,
    hi: 76,
    hear: 57,
    snd: [PG],
  },
  kick: DRUM("Kick drum", "kick", 36, 31, "o", [PG, TE]),
  snare: DRUM("Snare drum", "snare", 38, 35, "o", [PG, TE]),
  hat: DRUM("Closed hi-hat", "hat", 42, 39, "x", [PG]),
  ohat: DRUM("Open hi-hat", "hat", 46, 39, "xo", [PG]),
  tomh: DRUM("High tom", "tom", 50, 37, "o", [PG]),
  tomm: DRUM("Middle tom", "tom", 47, 36, "o", [PG]),
  toml: DRUM("Floor tom", "tom", 41, 33, "o", [PG]),
  fdrum: DRUM("Frame drum", "tom", 41, 33, "o", [PG]),
  fmute: DRUM("Frame drum, muted", "tom", 43, 35, "x", [PG]),
  maraca: DRUM("Maracas", "bell", 70, 41, "x", [PG]),
  crash: DRUM("Crash cymbal", "cym", 49, 40, "x", [PG]),
  ride: DRUM("Ride cymbal", "cym", 51, 38, "x", [PG]),
  clap: DRUM("Clap", "clap", 39, 37, "x", [PG]),
  klaxon: DRUM("Klaxon alarm", "horn", 70, 42, "x", [PG]),
  metal: DRUM("Metal hit", "bell", 56, 41, "x", [PG]),
  bassg: {
    n: "Bass guitar",
    ic: "bassg",
    fam: "Guitars and bass",
    clef: "bass",
    wr: 12,
    fr: [28, 33, 38, 43],
    lo: 28,
    hi: 64,
    hear: 33,
    amp: 1,
    snd: [PG],
  },
  eguitar: {
    n: "Electric guitar",
    ic: "eg",
    fam: "Guitars and bass",
    clef: "treble",
    wr: 12,
    fr: [40, 45, 50, 55, 59, 64],
    lo: 40,
    hi: 86,
    hear: 52,
    amp: 1,
    snd: [PG],
  },
  aguitar: {
    n: "Acoustic guitar",
    ic: "ag",
    fam: "Guitars and bass",
    clef: "treble",
    wr: 12,
    fr: [40, 45, 50, 55, 59, 64],
    lo: 40,
    hi: 84,
    hear: 52,
    snd: [PG],
  },
  dulcimer: {
    n: "Hammered dulcimer",
    ic: "piano",
    fam: "Folk",
    clef: "treble",
    lo: 50,
    hi: 91,
    hear: 70,
    snd: [PG],
  },
  chimes: {
    n: "Hand chimes",
    ic: "bell",
    fam: "Folk",
    clef: "treble",
    lo: 55,
    hi: 96,
    hear: 67,
    snd: [PG],
  },
  recorder: {
    n: "Soprano recorder",
    ic: "horn",
    fam: "Folk",
    clef: "treble",
    lo: 72,
    hi: 98,
    hear: 79,
    snd: [PG],
  },
  arecorder: {
    n: "Alto recorder",
    ic: "horn",
    fam: "Folk",
    clef: "treble",
    lo: 65,
    hi: 91,
    hear: 74,
    snd: [PG],
  },
  piano: {
    n: "Piano",
    ic: "piano",
    fam: "Keys and synths",
    clef: "treble",
    lo: 36,
    hi: 96,
    hear: 60,
    snd: [PG],
  },
  acid: {
    n: "Lead synth",
    ic: "synth",
    fam: "Keys and synths",
    clef: "treble",
    lo: 48,
    hi: 93,
    hear: 60,
    syn: 1,
    snd: [PG],
  },
  pad: {
    n: "Pad synth",
    ic: "synth",
    fam: "Keys and synths",
    clef: "treble",
    lo: 48,
    hi: 93,
    hear: 60,
    syn: 1,
    snd: [PG],
  },
  synthbass: {
    n: "Bass synth",
    ic: "synth",
    fam: "Keys and synths",
    clef: "bass",
    lo: 28,
    hi: 67,
    hear: 36,
    syn: 1,
    snd: [PG],
  },
  synhorn: {
    n: "Horn synth",
    ic: "synth",
    fam: "Keys and synths",
    clef: "bass",
    lo: 36,
    hi: 79,
    hear: 48,
    syn: 1,
    snd: [PG],
  },
  strings: {
    n: "Strings",
    ic: "violin",
    fam: "Strings and brass",
    clef: "treble",
    lo: 43,
    hi: 91,
    hear: 67,
    snd: [PG],
  },
  violins: {
    n: "Violins, short bows",
    ic: "violin",
    fam: "Strings and brass",
    clef: "treble",
    lo: 55,
    hi: 93,
    hear: 70,
    snd: [PG],
  },
  cellos: {
    n: "Cellos, short bows",
    ic: "violin",
    fam: "Strings and brass",
    clef: "bass",
    lo: 36,
    hi: 76,
    hear: 55,
    snd: [PG],
  },
  choir: {
    n: "Choir",
    ic: "horn",
    fam: "Strings and brass",
    clef: "treble",
    lo: 45,
    hi: 81,
    hear: 62,
    snd: [PG],
  },
  violin: {
    n: "Solo violin",
    ic: "violin",
    fam: "Strings and brass",
    clef: "treble",
    lo: 55,
    hi: 96,
    hear: 69,
    snd: [PG],
  },
  trumpet: {
    n: "Trumpet",
    ic: "horn",
    fam: "Strings and brass",
    clef: "treble",
    lo: 55,
    hi: 86,
    hear: 67,
    snd: [PG],
  },
  trombone: {
    n: "Trombone",
    ic: "horn",
    fam: "Strings and brass",
    clef: "bass",
    lo: 36,
    hi: 72,
    hear: 57,
    snd: [PG],
  },
  brass: {
    n: "Brass section",
    ic: "horn",
    fam: "Strings and brass",
    clef: "bass",
    lo: 36,
    hi: 77,
    hear: 55,
    snd: [PG],
  },
  fhorn: {
    n: "French horn",
    ic: "horn",
    fam: "Strings and brass",
    clef: "bass",
    lo: 36,
    hi: 77,
    hear: 53,
    snd: [PG],
  },
};
const IC = {
  kick: '<circle cx="26" cy="20" r="16"/><circle cx="26" cy="20" r="11"/><circle cx="26" cy="20" r="3"/><path d="M13 33l-4 5M39 33l4 5"/>',
  snare:
    '<ellipse cx="26" cy="13" rx="17" ry="6"/><path d="M9 13v12c0 3.500 8 6 17 6s17-2.500 17-6V13M15 19v10M37 19v10M20 21v2M26 22v2M32 21v2"/>',
  tom: '<ellipse cx="26" cy="11" rx="14" ry="5"/><path d="M12 11v18c0 3 6 5 14 5s14-2 14-5V11M18 17v9M34 17v9"/>',
  hat: '<path d="M8 13q18-7 36 0M8 17q18 7 36 0M26 4v33M19 37h14"/>',
  cym: '<path d="M6 17Q24 2 46 9 28 20 6 17zM26 12v26M18 38h16"/>',
  clap: '<path d="M19 34l-6-12 5-3 3 5-5-13 4-2 5 10-3-12 4-1 4 12 1-9 4 1-1 14q0 9-7 11zM40 8l4-4M42 14h5"/>',
  bell: '<path d="M18 12h16l5 22H13zM22 12V6h8v6"/>',
  bassg:
    '<path d="M4 6l4-3 22 18-3 4zM27 22c4-6 9-3 8 0 5-2 12 2 9 8-3 7-11 9-15 5-3-3-1-5-3-7-2-3-1-5 1-6z"/><path d="M33 29l3 3"/>',
  eg: '<path d="M8 5l4-2 18 17-3 3zM27 21c0-6 6-7 6-3 6-3 13 2 10 9-3 8-12 10-16 6-3-3 0-6-3-8-1-2 1-4 3-4zM34 26l4 4M31 29l4 4"/>',
  ag: '<path d="M7 5l4-2 15 15-3 3zM24 19c3-4 8-3 9 1 6-1 11 4 9 10-2 7-10 9-15 5-4-3-2-6-5-8-3-3-1-6 2-8z"/><circle cx="31" cy="26" r="3.500"/>',
  piano:
    '<path d="M7 9h38v24H7zM14.600 9v24M22.200 9v24M29.800 9v24M37.400 9v24"/><path d="M14.600 9v13M22.200 9v13M37.400 9v13" stroke-width="5"/>',
  synth:
    '<path d="M5 11h42v22H5zM5 21h42M13 21v12M21 21v12M29 21v12M37 21v12"/><circle cx="12" cy="16" r="1.500"/><circle cx="19" cy="16" r="1.500"/><circle cx="26" cy="16" r="1.500"/>',
  violin:
    '<path d="M26 3v18M23 5h6M26 14c-6 0-8 4-5 8-5 3-5 14 5 14s10-11 5-14c3-4 1-8-5-8zM42 6L34 36"/>',
  horn: '<path d="M5 17h26q8 0 14-8v22q-6-8-14-8H15q-5 0-5-3t5-3M18 17v-6M23 17v-6M28 17v-6"/>',
};
const icon = (i) =>
  `<svg class="ic" viewBox="0 0 52 40">${IC[(Object.hasOwn(INST, i) ? INST[i] : INST.piano).ic]}</svg>`;
const defK = (i) => {
  const I = INST[i];
  return I.drum
    ? {
        snd: I.snd[0][0],
        pitch: 0,
        bright: 50,
        drive: 10,
        length: 68,
        room: i == "snare" ? 40 : 0,
        echo: 0,
        pan: 0,
        vol: 80,
        ...(i == "snare" ? { wires: 1 } : {}),
      }
    : I.syn
      ? {
          snd: "live",
          bright: 45,
          bite: 35,
          drive: 25,
          length: 60,
          room: 0,
          echo: 15,
          duck: 25,
          pan: 0,
          vol: 65,
        }
      : {
          snd: I.snd[0][0],
          bright: 70,
          drive: 0,
          length: 75,
          room: i == "bassg" ? 0 : 15,
          echo: 0,
          duck: 0,
          pan: 0,
          vol: 75,
        };
};
const newPart = (i, existingParts = song.parts) => {
  let n = INST[i].n,
    j = 2;
  while (existingParts.some((p) => p.name.toLowerCase() === n.toLowerCase())) n = INST[i].n + " " + j++;
  return {
    id: crypto.randomUUID(),
    inst: i,
    name: n,
    mute: false,
    solo: false,
    lock: false,
    notes: [],
    k: defK(i),
  };
};
const I = (p) => (Object.hasOwn(INST, p.inst) ? INST[p.inst] : INST.piano),
  isD = (p) => !!I(p).drum,
  tabOn = (p) => !!(I(p).fr && p.view == "tab");
function staves() {
  const P = parts(),
    d = [],
    o = [];
  P.forEach((p, i) => (isD(p) ? d.push(i) : o.push({ ix: [i], name: p.name })));
  return d.length ? [{ drum: 1, ix: d, name: "Drums" }, ...o] : o;
}
/* ---------- pitch ---------- */
const SP = [
    [0, 0],
    [1, -1],
    [1, 0],
    [2, -1],
    [2, 0],
    [3, 0],
    [4, -1],
    [4, 0],
    [5, -1],
    [5, 0],
    [6, -1],
    [6, 0],
  ],
  LP = [0, 2, 4, 5, 7, 9, 11],
  FL = [6, 2, 5, 1, 4, 0, 3],
  SHARPS = [3, 0, 4, 1, 5, 2, 6];
const accidentalCount = () => Math.abs(song.fifths);
const keyAlt = (letter) => {
  const order = song.fifths > 0 ? SHARPS : FL;
  return order.indexOf(letter) < accidentalCount() ? Math.sign(song.fifths) : 0;
};
const accidentalGlyph = (value) => ({ "-1": "♭", 0: "♮", 1: "♯" })[value];
function spell(midi) {
  const pitch = midi % 12;
  let letter = LP.findIndex((natural, index) => (natural + keyAlt(index) + 12) % 12 === pitch);
  let alteration = letter === -1 ? 0 : keyAlt(letter);
  if (letter === -1) {
    [letter, alteration] = SP[pitch];
    if (song.fifths > 0 && alteration === -1) {
      letter -= 1;
      alteration = 1;
    }
  }
  const octave = (midi - LP[letter] - alteration) / 12 - 1;
  return { d: octave * 7 + letter, a: alteration, l: letter, octave };
}
const d2m = (d) => {
  const octave = Math.floor(d / 7);
  const letter = d - octave * 7;
  return (octave + 1) * 12 + LP[letter] + keyAlt(letter);
};
const wr = (p) => I(p).wr || 0,
  topD = (p) => (I(p).clef == "bass" ? 26 : 38),
  nD = (p, m) => (isD(p) ? I(p).line : spell(m + wr(p)).d),
  rngOf = (p) => [I(p).lo, I(p).hi];
function pname(part, midi) {
  if (isD(part)) return part.name;
  const name = spell(midi);
  return "CDEFGAB"[name.l] + (name.a ? accidentalGlyph(name.a) : "") + name.octave;
}
function playableString(part, midi, string) {
  const open = I(part).fr?.[string];
  return open !== undefined && midi >= open && midi - open <= 22;
}

/* which string plays each note of a chord: the one the player chose, else the lowest fret */
function strs(p, ns) {
  const F = I(p).fr,
    used = new Set(),
    r = new Map();
  for (const n of ns.slice().sort((a, b) => b[1] - a[1])) {
    let b = -1;
    if (
      playableString(p, n[1], n[5]) &&
      !used.has(n[5])
    )
      b = n[5];
    else
      for (let j = F.length - 1; j >= 0; j--)
        if (
          !used.has(j) &&
          n[1] >= F[j] &&
          (b < 0 || n[1] - F[j] < n[1] - F[b])
        )
          b = j;
    if (b < 0) b = 0;
    used.add(b);
    r.set(n, b);
  }
  return r;
}

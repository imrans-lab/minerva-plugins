// The paired Minerva buffer owns the saved song and every undo step. This
// queue retains only edits that still need to be accepted by that buffer.
let latestSnapshot = null;
let displayedDraft = null;
let displayedVersion = -1;
let knobEditing = false;
let writing = null;
const pendingEdits = [];

function emptySong() {
  return {
    v: 2,
    bpm: 120,
    spb: 16,
    bars: 4,
    fifths: 0,
    parts: [],
    versions: [],
  };
}

function parseSong(text) {
  if (!text.trim()) return emptySong();
  const data = JSON.parse(text);
  if (
    !data ||
    data.v !== 2 ||
    ![12, 16].includes(data.spb) ||
    !Number.isInteger(data.bars) ||
    data.bars < 1 ||
    !Number.isFinite(data.bpm) ||
    data.bpm < 60 ||
    data.bpm > 200 ||
    !Number.isInteger(data.fifths) ||
    data.fifths < -7 ||
    data.fifths > 0 ||
    !validParts(data.parts, data.bars * data.spb) ||
    !Array.isArray(data.versions) ||
    !data.versions.every(
      (version) =>
        version &&
        typeof version.label === "string" &&
        validParts(version.parts, data.bars * data.spb),
    )
  ) {
    throw new Error("Expected a Music Studio song in 4/4 or 3/4.");
  }
  return data;
}

function validParts(list, totalSteps) {
  if (!Array.isArray(list)) return false;
  const ids = new Set();
  return list.every((part) => {
    if (
      !part ||
      typeof part.id !== "string" ||
      !/^[\w-]+$/.test(part.id) ||
      ids.has(part.id) ||
      typeof part.name !== "string" ||
      typeof part.inst !== "string" ||
      !validSound(part.k) ||
      !Array.isArray(part.notes)
    ) {
      return false;
    }
    ids.add(part.id);
    const keys = new Set();
    return part.notes.every((note) => {
      if (
        !Array.isArray(note) ||
        !Number.isInteger(note[0]) ||
        note[0] < 0 ||
        note[0] >= totalSteps ||
        !Number.isInteger(note[1]) ||
        note[1] < 0 ||
        note[1] > 127 ||
        !Number.isInteger(note[2]) ||
        note[2] < 1 ||
        note[0] + note[2] > totalSteps ||
        !Number.isFinite(note[3]) ||
        note[3] < 0 ||
        ![0, 1, 2, undefined].includes(note[4]) ||
        (note[5] != null &&
          (!Number.isInteger(note[5]) || note[5] < 0 || note[5] > 5)) ||
        keys.has(noteKey(note))
      ) {
        return false;
      }
      keys.add(noteKey(note));
      return true;
    });
  });
}

function validSound(sound) {
  if (!sound || typeof sound !== "object" || Array.isArray(sound)) return false;
  return (
    ["bright", "drive", "length", "room", "echo", "vol"].every(
      (key) =>
        Number.isFinite(sound[key]) && sound[key] >= 0 && sound[key] <= 100,
    ) &&
    Object.entries(sound).every(([key, value]) =>
      key === "snd" ? typeof value === "string" : Number.isFinite(value),
    )
  );
}

function same(left, right) {
  return J(left) === J(right);
}

const noteKey = (note) => `${note[0]}:${note[1]}`;
const partKey = (part) => part.id;

function mergeFields(before, after, current) {
  const result = { __proto__: null, ...current };
  for (const key of Object.keys(before)) {
    if (!Object.hasOwn(after, key)) delete result[key];
  }
  for (const [key, value] of Object.entries(after)) {
    if (!same(before[key], value)) {
      result[key] = value;
    }
  }
  return result;
}

function mergeItems(before, after, current, keyOf, mergeChanged) {
  const earlier = new Map(before.map((item) => [keyOf(item), item]));
  const edited = new Map(after.map((item) => [keyOf(item), item]));
  const result = new Map(current.map((item) => [keyOf(item), item]));
  for (const [key, item] of earlier) {
    if (!edited.has(key)) result.delete(key);
    else if (result.has(key) && !same(item, edited.get(key))) {
      result.set(key, mergeChanged(item, edited.get(key), result.get(key)));
    }
  }
  for (const [key, item] of edited) {
    if (!earlier.has(key)) result.set(key, item);
  }
  return [...result.values()];
}

function mergePart(before, after, current) {
  const part = mergeFields(before, after, current);
  part.k = mergeFields(before.k, after.k, current.k);
  part.notes = mergeItems(
    before.notes,
    after.notes,
    current.notes,
    noteKey,
    (prior, edited, incoming) =>
      edited.map((value, index) =>
        value === prior[index] ? (incoming[index] ?? value) : value,
      ),
  );
  return part;
}

function reapplyEdit(before, after, current) {
  const result = mergeFields(before, after, current);
  result.parts = mergeItems(
    before.parts,
    after.parts,
    current.parts,
    partKey,
    mergePart,
  );
  return result;
}

function show() {
  $("bpm").value = song.bpm;
  $("meter").value = song.spb;
  $("meter").disabled =
    peek !== null ||
    song.parts.some((part) => part.notes.length > 0) ||
    song.versions.length > 0;
  band();
  side();
  vers();
  draw();
}

function acceptSnapshot(snapshot) {
  if (latestSnapshot === null || snapshot.version >= latestSnapshot.version) {
    latestSnapshot = snapshot;
    $("song-title").textContent =
      snapshot.path?.split(/[\\/]/).at(-1) || "Untitled song";
  }
}

function refreshWhenIdle() {
  if (
    writing ||
    pendingEdits.length ||
    drag ||
    knobEditing ||
    !latestSnapshot ||
    displayedVersion === latestSnapshot.version
  )
    return;
  const replacement = parseSong(latestSnapshot.text);
  displayedVersion = latestSnapshot.version;
  if (same(song, replacement)) return;
  if (playing) stop();
  song = replacement;
  displayedDraft = cp(song);
  peek = sel = bars = multi = null;
  if (!song.parts.some((part) => part.id === cs))
    cs = song.parts[0]?.id ?? null;
  cur = {
    p: Math.max(
      0,
      song.parts.findIndex((part) => part.id === cs),
    ),
    s: 0,
  };
  at = clamp(at, 0, END() - 1);
  show();
}

function changed() {
  draw();
  $("meter").disabled =
    song.parts.some((part) => part.notes.length > 0) ||
    song.versions.length > 0;
  const after = cp(song);
  if (same(displayedDraft, after)) return;
  pendingEdits.push({ before: displayedDraft, after });
  displayedDraft = after;
  void writePending();
}

function writePending() {
  if (!writing && pendingEdits.length) {
    writing = flushEdits().finally(() => {
      writing = null;
      renderSnapshot();
    });
  }
  return writing;
}

async function flushEdits() {
  $("retry").hidden = true;
  try {
    while (pendingEdits.length) {
      const edit = pendingEdits[0];
      try {
        await submitEdit(edit);
      } catch (error) {
        if (error.code !== "version_conflict") throw error;
        acceptSnapshot(await window.minerva.document.snapshot());
        await submitEdit(edit);
      }
      pendingEdits.shift();
    }
    stat("Changes are in the editor. Use Save to write the song file.");
  } catch (error) {
    stat(`Edit pending: ${error.message}`);
    $("retry").hidden = false;
  }
}

async function submitEdit(edit) {
  const snapshot = latestSnapshot;
  const current = parseSong(snapshot.text);
  const next = same(current, edit.before)
    ? edit.after
    : reapplyEdit(edit.before, edit.after, current);
  if (same(next, current)) return;
  const text = J(next, null, 2) + "\n";
  parseSong(text);
  const result = await window.minerva.document.replace(text, snapshot.version);
  acceptSnapshot({ ...snapshot, text, version: result.version });
}

async function requestHistory(redo) {
  if (!song) return;
  await writePending();
  if (pendingEdits.length) return;
  try {
    await window.minerva.pluginIPC("minerva.document.history", { redo });
  } catch (error) {
    stat(`History unavailable: ${error.message}`);
  }
}

function renderSnapshot() {
  try {
    refreshWhenIdle();
  } catch (error) {
    if (playing) stop();
    song = displayedDraft = null;
    $("score").replaceChildren();
    $("band").replaceChildren();
    $("side").replaceChildren();
    stat(`Song unavailable: ${error.message}`);
  }
}

$("retry").onclick = writePending;
$("meter").onchange = () => {
  if (!song || $("meter").disabled) return;
  if (playing) stop();
  song.spb = Number($("meter").value);
  at = 0;
  lp = null;
  lpOn = false;
  sel = bars = multi = null;
  cur.s = 0;
  changed();
};
$("zm").onchange = () => {
  $("zm").blur();
  if (!song) return;
  draw();
  view(playing ? pos : at, true);
};
new ResizeObserver(() => {
  if (song && !drag) draw();
}).observe($("score"));

async function boot() {
  try {
    window.minerva.document.onChanged((snapshot) => {
      acceptSnapshot(snapshot);
      renderSnapshot();
    });
    acceptSnapshot(await window.minerva.document.snapshot());
    renderSnapshot();
  } catch (error) {
    stat(`Song unavailable: ${error.message}`);
  }
}
void boot();

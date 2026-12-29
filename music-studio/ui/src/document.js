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

function serializeSong(song) {
  function record(value, includeVersions) {
    const fields = Object.entries(value).flatMap(([key, field]) => {
      let text = J(field);
      if (key === "parts") text = "[\n" + field.map((part) => J(part)).join(",\n") + "\n]";
      if (includeVersions && key === "versions") text = "[" + field.map((version) => record(version, false)).join(",\n") + "]";
      return text === undefined ? [] : [J(key) + ":" + text];
    });
    return "{" + fields.join(",") + "}";
  }
  return record(song, true) + "\n";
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
    data.fifths > 7 ||
    !validParts(data.parts, data.bars * data.spb) ||
    !Array.isArray(data.versions) ||
    !data.versions.every(
      (version) =>
        version &&
        typeof version.label === "string" &&
        (version.bars === undefined || (Number.isInteger(version.bars) && version.bars > 0)) &&
        validParts(version.parts, (version.bars ?? data.bars) * data.spb),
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
  if (before.bars !== after.bars) {
    result.versions = versionsWithLengths(current.versions, current.bars);
    if (after.bars < before.bars) result.parts = trimParts(result.parts, result.bars * result.spb);
  }
  return result;
}

function versionsWithLengths(versions, count) {
  return versions.map((version) => (version.bars === undefined ? { ...version, bars: count } : version));
}

function trimParts(parts, end) {
  return parts.map((part) => ({
    ...part,
    notes: part.notes.filter((note) => note[0] < end).map((note) => {
      if (note[0] + note[2] <= end) return note;
      const trimmed = note.slice();
      trimmed[2] = end - note[0];
      return trimmed;
    }),
  }));
}

function resizeSong(current, count) {
  return {
    ...current,
    bars: count,
    versions: versionsWithLengths(current.versions, current.bars),
    parts: count < current.bars ? trimParts(current.parts, count * current.spb) : current.parts,
  };
}

function lockedPartBeyondEnd(parts, end) {
  return parts.find((part) => part.lock && part.notes.some((note) => note[0] + note[2] > end));
}

function canChangeMeter(current) {
  return current.versions.length === 0 && current.parts.every((part) => part.notes.length === 0);
}

function changesDimensions(edit) {
  return edit.before.bars !== edit.after.bars || edit.before.spb !== edit.after.spb;
}

function updateSongControls() {
  $("meter").disabled = !song || peek !== null || !canChangeMeter(song);
  $("key-signature").disabled = !song || peek !== null;
  $("add-bar").disabled = !song || peek !== null;
  $("remove-bar").disabled = !song || peek !== null || song.bars === 1;
}

function show() {
  $("bpm").value = song.bpm;
  $("meter").value = song.spb;
  $("key-signature").value = song.fifths;
  updateSongControls();
  band();
  side();
  vers();
  draw();
}

function acceptSnapshot(snapshot) {
  const changedDocument = latestSnapshot !== null && snapshot.document_id !== latestSnapshot.document_id;
  if (changedDocument) {
    stop();
    playbackError = null;
    displayedVersion = -1;
  }
  if (changedDocument || latestSnapshot === null || snapshot.version >= latestSnapshot.version) {
    latestSnapshot = snapshot;
    $("song-title").textContent =
      snapshot.path?.split(/[\\/]/).at(-1) || "Untitled song";
  }
}

function onlyPartMixChanged(before, after) {
  const { parts: beforeParts, ...beforeSong } = before;
  const { parts: afterParts, ...afterSong } = after;
  return beforeParts.length === afterParts.length && same(beforeSong, afterSong) &&
    beforeParts.every(({ k, mute, solo, ...part }, index) => {
      const { k: nextSound, mute: nextMute, solo: nextSolo, ...nextPart } = afterParts[index];
      return same(part, nextPart);
    });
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
  const mixOnly = song !== null && onlyPartMixChanged(song, replacement);
  const versionsOnly = song !== null && same({ ...song, versions: replacement.versions }, replacement);
  const nextPreview = versionsOnly && peek !== null
    ? replacement.versions.findIndex((version) => same(version, song.versions[peek])) : -1;
  if (playing && !mixOnly) stop();
  song = replacement;
  displayedDraft = cp(song);
  if (mixOnly || (versionsOnly && (peek === null || nextPreview >= 0))) {
    if (nextPreview >= 0) peek = nextPreview;
    // show() replaces the side controls, so keys can reach the score after focus drops.
    if ($("side").contains(document.activeElement)) sel = bars = multi = null;
    if (playing) {
      tune(rig);
      prepareActiveRecordings();
    }
    show();
    return;
  }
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

function changed(removingBar = false) {
  draw();
  updateSongControls();
  const after = cp(song);
  if (same(displayedDraft, after)) return;
  pendingEdits.push({ before: displayedDraft, after, removingBar });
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
  let resizeNotice = null;
  try {
    while (pendingEdits.length) {
      const edit = pendingEdits[0];
      // Later length edits may depend on a bar the rejected edit never added.
      if (!resizeNotice || !changesDimensions(edit)) {
        let notice;
        try {
          notice = await submitEdit(edit);
        } catch (error) {
          if (error.code !== "version_conflict") throw error;
          acceptSnapshot(await window.minerva.document.snapshot());
          notice = await submitEdit(edit);
        }
        if (notice) resizeNotice = notice;
      }
      pendingEdits.shift();
    }
    stat(resizeNotice ?? "Changes are in the editor. Use Save to write the song file.");
  } catch (error) {
    stat(`Edit pending: ${error.message}`);
    $("retry").hidden = false;
  }
}

async function submitEdit(edit) {
  const snapshot = latestSnapshot;
  const current = parseSong(snapshot.text);
  const dimensionsChanged = current.bars !== edit.before.bars || current.spb !== edit.before.spb;
  if (changesDimensions(edit) && dimensionsChanged) {
    return "The song length or meter changed. Try that edit again.";
  }
  if (edit.before.spb !== edit.after.spb && !canChangeMeter(current)) {
    return "The meter can only change before the song has notes or kept versions.";
  }
  if (edit.removingBar) {
    const locked = lockedPartBeyondEnd(current.parts, edit.after.bars * current.spb);
    if (locked) return `Unlock ${locked.name} to remove the last bar.`;
  }
  let next = edit.after;
  if (!same(current, edit.before)) {
    next = edit.removingBar
      ? resizeSong(current, edit.after.bars)
      : reapplyEdit(edit.before, edit.after, current);
  }
  if (same(next, current)) return;
  const text = serializeSong(next);
  try {
    parseSong(text);
  } catch (error) {
    if (dimensionsChanged) return "A queued edit did not fit the updated song. Try it again.";
    throw error;
  }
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
    stop();
    song = displayedDraft = null;
    $("score").replaceChildren();
    $("band").replaceChildren();
    $("side").replaceChildren();
    updateSongControls();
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
const KEYS = [
  ["C♭", "A♭"], ["G♭", "E♭"], ["D♭", "B♭"], ["A♭", "F"],
  ["E♭", "C"], ["B♭", "G"], ["F", "D"], ["C", "A"],
  ["G", "E"], ["D", "B"], ["A", "F♯"], ["E", "C♯"],
  ["B", "G♯"], ["F♯", "D♯"], ["C♯", "A♯"],
];
KEYS.forEach(([major, minor], index) => {
  $("key-signature").add(new Option(`${major} major / ${minor} minor`, index - 7));
});
$("key-signature").onchange = () => {
  if (!song || peek !== null) return;
  song.fifths = Number($("key-signature").value);
  changed();
};

function changeBarCount(delta) {
  if (!song || peek !== null || song.bars + delta < 1) return;
  const count = song.bars + delta;
  const end = count * BS();
  if (delta < 0) {
    const locked = lockedPartBeyondEnd(song.parts, end);
    if (locked) {
      stat(`Unlock ${locked.name} to remove the last bar.`);
      return;
    }
  }
  if (playing) stop();
  song = resizeSong(song, count);
  if (delta < 0) {
    sel = bars = multi = null;
    at = Math.min(at, end - 1);
    cur.s = Math.min(cur.s, end - 1);
  }
  changed(delta < 0);
}

$("add-bar").onclick = () => changeBarCount(1);
$("remove-bar").onclick = () => changeBarCount(-1);
updateSongControls();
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
    void refreshRecordedCatalog();
  } catch (error) {
    stat(`Song unavailable: ${error.message}`);
  }
}
void boot();

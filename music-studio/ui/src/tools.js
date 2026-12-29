/* ---------- Music Studio panel tools ---------- */
const NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"];
const VELOCITY_TEXT = String.raw`(\d+(?:\.\d+)?(?:e[+-]?\d+)?)`;
const DRUM_TOKEN = new RegExp(`^x(?:@${VELOCITY_TEXT})?$`, "i");
const PITCHED_TOKEN = new RegExp(String.raw`^([A-G])([#b]?)(-?\d)/(\d+)(?:@${VELOCITY_TEXT})?(?:~([1-6]))?$`);
const noteName = (midi) => NOTE_NAMES[midi % 12] + (Math.floor(midi / 12) - 1);
const barOf = (step, current) => Math.floor(step / current.spb) + 1;
const toolBarLimit = 2000;
let agentBars = null;

function toolError(message, details = {}) {
  throw Object.assign(new Error(message), details);
}

function instrumentId(name) {
  const query = String(name).trim().toLowerCase();
  const id = Object.keys(INST).find((key) => key === query || INST[key].n.toLowerCase() === query);
  if (!id) toolError("Unknown instrument: " + name);
  return id;
}

function matchingParts(current, name) {
  if (typeof name !== "string") return [];
  const byId = current.parts.find((part) => part.id === name);
  return byId ? [byId] : current.parts.filter((part) => part.name.toLowerCase() === name.toLowerCase());
}

function findPart(current, name) {
  const matches = matchingParts(current, name);
  if (matches.length !== 1) {
    toolError(matches.length ? "More than one part has that name. Use the ID from context." : "Unknown part: " + (name ?? ""));
  }
  return matches[0];
}

function integer(value, label, min, max) {
  if (!Number.isInteger(value) || value < min || value > max) {
    toolError(`${label} must be an integer from ${min} to ${max}.`);
  }
  return value;
}

function barRange(current, first, last = first) {
  return [integer(first, "First bar", 1, current.bars), integer(last, "Last bar", first, current.bars)];
}

function notesIn(part, current, first, last) {
  return part.notes.filter(([step]) => step >= (first - 1) * current.spb && step < last * current.spb);
}

function rangeCheck(part, midi, bar) {
  const [low, high] = rngOf(part);
  if (midi < low || midi > high) {
    toolError(`Bar ${bar}: ${midi < 0 || midi > 127 ? "pitch" : noteName(midi)} is out of range for ${part.name}.`,
      { bar, range: [noteName(low), noteName(high)] });
  }
}

function encodeBar(part, current, bar) {
  const cells = Array.from({ length: current.spb }, () => []);
  for (const [step, midi, length, velocity, , string] of notesIn(part, current, bar, bar)) {
    cells[step % current.spb].push(isD(part) ? `x@${velocity}` :
      `${noteName(midi)}/${length}@${velocity}${playableString(part, midi, string) ? "~" + (string + 1) : ""}`);
  }
  return cells.map((cell) => cell.join(",") || "-").join(" ");
}

function decodeBar(part, current, bar, text) {
  if (typeof text !== "string") toolError(`Bar ${bar}: give one text line.`, { bar });
  const cells = text.trim().split(/\s+/);
  if (cells.length !== current.spb) {
    const range = isD(part) ? undefined : rngOf(part).map(noteName);
    toolError(`Bar ${bar}: expected ${current.spb} slots, got ${cells.length}.`, { bar, range });
  }
  const notes = [];
  for (const [index, cell] of cells.entries()) {
    if (cell === "-") continue;
    const step = (bar - 1) * current.spb + index;
    const pitches = new Set();
    for (const token of cell.split(",")) {
      if (isD(part)) {
        const hit = DRUM_TOKEN.exec(token);
        if (!hit || pitches.size || +(hit[1] ?? 88) > 127) toolError(`Bar ${bar}: invalid drum hit ${token}.`, { bar });
        notes.push([step, I(part).m, 1, +(hit[1] ?? 88), 2]);
        pitches.add(I(part).m);
        continue;
      }
      const value = PITCHED_TOKEN.exec(token);
      if (!value) toolError(`Bar ${bar}: invalid note ${token}.`, { bar });
      const midi = (+value[3] + 1) * 12 + LP["CDEFGAB".indexOf(value[1])] +
        (value[2] === "#" ? 1 : value[2] === "b" ? -1 : 0);
      const length = +value[4], velocity = +(value[5] ?? 88);
      rangeCheck(part, midi, bar);
      if (pitches.has(midi) || !length || step + length > current.bars * current.spb || velocity > 127) {
        toolError(`Bar ${bar}: duplicate pitch, invalid length or invalid velocity in ${token}.`, { bar });
      }
      pitches.add(midi);
      const note = [step, midi, length, velocity, 2];
      if (value[6]) {
        const index = +value[6] - 1;
        if (!playableString(part, midi, index)) {
          toolError(`Bar ${bar}: ${token} cannot be played on that string.`, { bar });
        }
        note.push(index);
      }
      notes.push(note);
    }
  }
  return notes;
}

function playingBars(part, current) {
  const active = [...new Set(part.notes.map(([step]) => barOf(step, current)))].sort((a, b) => a - b);
  const spans = [];
  for (const bar of active) {
    if (spans.at(-1)?.[1] === bar - 1) spans.at(-1)[1] = bar;
    else spans.push([bar, bar]);
  }
  return spans;
}

function describePart(part, current) {
  const [low, high] = rngOf(part);
  return {
    name: part.name, id: part.id, instrument: part.inst, locked: Boolean(part.lock),
    mute: Boolean(part.mute), solo: Boolean(part.solo),
    range: isD(part) ? null : [noteName(low), noteName(high)], bars: playingBars(part, current),
    sound: { ...part.k, snd: soundChoice(part), retro: part.k.retro ?? 0 },
  };
}

function selectionRange(current) {
  if (peek !== null) return null;
  if (bars) return { bars: [bars.b0 + 1, bars.b1 + 1],
    parts: staves().slice(bars.a, bars.b + 1).flatMap((staff) => staff.ix.map((i) => current.parts[i].name)) };
  const selected = multi ? picked() : sel && current.parts[sel.p] ? [[sel.p, [sel.s]]] : [];
  if (!selected.length) return null;
  const numbers = selected.map(([, note]) => barOf(note[0], current));
  return { bars: [Math.min(...numbers), Math.max(...numbers)],
    parts: [...new Set(selected.map(([index]) => current.parts[index].name))] };
}

function describeVersion(current, index) {
  const version = current.versions[index];
  return { number: index + 1, label: version.label, bars: version.bars ?? current.bars };
}

function visiblePlayhead() {
  return song ? barOf(clamp(at, 0, END() - 1), song) : null;
}

function contextFor(current, revision) {
  const selection = selectionRange(current);
  const loop = lpOn && lp ? lp.map((bar) => bar + 1) : null;
  const state = playbackState();
  return {
    document: $("song-title").textContent, title: current.title, credit: current.credit, revision,
    tempo: current.bpm, meter: current.spb === 12 ? "3/4" : "4/4", fifths: current.fifths,
    bars: current.bars, playhead: visiblePlayhead() ?? 1, playing: state === "playing", selection, loop,
    playback_state: state, loading_recordings: playbackProgress(), playback_error: playbackError,
    synthesized_fallbacks: synthesizedFallbacks(),
    versions: current.versions.map((_, index) => describeVersion(current, index)),
    viewing_version: song && peek !== null ? describeVersion(song, peek) : null,
    here: selection?.bars ?? loop, focused_part: current.parts.find((part) => part.id === cs)?.name ?? null,
    parts: current.parts.map((part) => describePart(part, current)),
  };
}

function readBars(part, current, first, last, limit = 49000, allowEmpty = false) {
  const result = [];
  const encoder = new TextEncoder();
  let bytes = 0;
  for (let bar = first; bar <= last; bar++) {
    const row = { bar, notes: encodeBar(part, current, bar) };
    bytes += encoder.encode(J(row)).length + 1;
    if (bytes > limit) {
      if (!result.length && !allowEmpty) toolError(`Bar ${bar} exceeds the reply size limit.`, { bar });
      return { rows: result, next_bar: bar };
    }
    result.push(row);
  }
  return { rows: result };
}

function replaceBars(part, current, first, last, notes) {
  const removed = new Set(notesIn(part, current, first, last));
  part.notes = part.notes.filter((note) => !removed.has(note)).concat(notes);
  part.notes.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
}

function copyBars(part, current, source, last, destination, repeat) {
  barRange(current, source, last);
  const span = last - source + 1;
  const end = destination + span * repeat - 1;
  barRange(current, destination, end);
  const original = notesIn(part, current, source, last);
  const notes = [];
  for (let index = 0; index < repeat; index++) {
    const offset = (destination - source + index * span) * current.spb;
    for (const note of original) {
      const copy = note.slice();
      copy[0] += offset;
      copy[4] = 2;
      const bar = barOf(copy[0], current);
      rangeCheck(part, copy[1], bar);
      if (copy[0] + copy[2] > current.bars * current.spb) {
        toolError(`Bar ${bar}: the copied note extends beyond the song.`, { bar });
      }
      notes.push(copy);
    }
  }
  replaceBars(part, current, destination, end, notes);
  return [destination, end];
}

function uniquePartName(current, value, renamed = null) {
  const name = typeof value === "string" ? value.trim() : "";
  if (!name || name.length > 24 || current.parts.some((part) =>
    part !== renamed && part.name.toLowerCase() === name.toLowerCase())) {
    toolError("Part name must be unique and contain 1–24 characters.");
  }
  return name;
}

function resizeFromTool(current, action, amount) {
  const adding = action === "add_bars";
  const count = integer(amount ?? 1, "Bar count", 1, Math.max(current.bars, toolBarLimit));
  const end = current.bars + (adding ? count : -count);
  if (end < 1) toolError("Keep at least one bar in the song.");
  if (adding && end > toolBarLimit) toolError(`The edit tool can extend a song to ${toolBarLimit} bars.`);
  const locked = adding ? null : lockedPartBeyondEnd(current.parts, end * current.spb);
  if (locked) toolError(`Unlock ${locked.name} before removing those bars.`);
  Object.assign(current, resizeSong(current, end));
  return { action, bar_count: end };
}

function applyToolChange(current, change, here, submittedSong) {
  const { action } = change;
  if (action === "create_song") {
    if (current.parts.length || current.versions.length) toolError("Open a New Song tab before creating a song.");
    current.bars = integer(change.bars, "Bars", 1, toolBarLimit);
    if (!["3/4", "4/4"].includes(change.meter)) toolError("Meter must be 3/4 or 4/4.");
    current.spb = change.meter === "3/4" ? 12 : 16;
    current.bpm = integer(change.tempo ?? 120, "Tempo", 60, 200);
    current.fifths = integer(change.fifths ?? 0, "Key signature fifths", -7, 7);
    for (const key of ["title", "credit"]) if (typeof change[key] === "string") current[key] = change[key].trim();
    return { action, bars: [1, current.bars] };
  }
  if (action === "add_instrument") {
    const part = newPart(instrumentId(change.instrument ?? ""), current.parts);
    if (change.name != null) part.name = uniquePartName(current, change.name);
    current.parts.push(part);
    return { action, part: part.name, id: part.id };
  }
  if (action === "set_tempo") {
    if (!Number.isFinite(change.tempo) || change.tempo < 60 || change.tempo > 200) {
      toolError("Tempo must be from 60 to 200 BPM.");
    }
    current.bpm = change.tempo;
    return { action, tempo: current.bpm };
  }
  if (action === "set_key") {
    current.fifths = integer(change.fifths, "Key signature fifths", -7, 7);
    return { action, fifths: current.fifths };
  }
  if (action === "add_bars" || action === "remove_bars") return resizeFromTool(current, action, change.bars);
  if (action === "keep_version") {
    if (current.versions.length >= keptVersionLimit && change.replace_oldest !== true) {
      toolError(`The oldest kept version is "${current.versions[0].label}". Set replace_oldest to replace it.`);
    }
    const { version, dropped } = keepSongVersion(current, "Agent");
    return { action, version: current.versions.length, label: version.label,
      ...(dropped ? { dropped_version: dropped.label } : {}) };
  }
  if (action === "restore_version") {
    if (!submittedSong.versions.length) toolError("There are no kept versions at this revision.");
    const number = integer(change.version, "Version", 1, submittedSong.versions.length);
    const version = submittedSong.versions[number - 1];
    const locked = current.parts.find((part) => part.lock &&
      !same(part, version.parts.find((saved) => saved.id === part.id)));
    if (locked) toolError(`Unlock ${locked.name} before restoring this version.`);
    restoreSongVersion(current, { ...version, bars: version.bars ?? submittedSong.bars });
    return { action, version: number, label: version.label, bar_count: current.bars };
  }
  const part = findPart(current, change.part);
  if (action === "duplicate_instrument") {
    const duplicate = copyPart(part, current.parts);
    if (change.name != null) duplicate.name = uniquePartName(current, change.name);
    current.parts.push(duplicate);
    return { action, part: duplicate.name, id: duplicate.id };
  }
  if (part.lock) toolError(part.name + " is locked. Unlock it in the editor.");
  if (action === "remove_instrument") {
    removeSongPart(current, part);
    return { action, part: part.name, id: part.id };
  }
  if (action === "rename_instrument") {
    renamePart(part, uniquePartName(current, change.name, part));
    return { action, part: part.name, id: part.id };
  }
  if (action === "swap_instrument") {
    const issue = swapInstrument(part, instrumentId(change.instrument ?? ""), current.spb, 2);
    if (issue) toolError(issue.message, issue);
    return { action, part: part.name, id: part.id, bars: [1, current.bars] };
  }
  if (action === "set_sound") {
    const { control, value } = change;
    if (control === "snd") {
      if (!availableSound(part, value)) toolError("Choose a sound available for " + part.name + ".");
    } else {
      if (!(control === "wires" && Object.hasOwn(part.k, control)) &&
          !KN.some(([key]) => key === control && (key === "retro" || Object.hasOwn(part.k, key)))) {
        toolError("Unknown sound control for " + part.name + ": " + control);
      }
      integer(value, control, ...controlLimits(control));
    }
    part.k[control] = value;
    return { action, part: part.name, id: part.id };
  }
  const first = change.from_bar ?? here?.[0], last = change.to_bar ?? (change.from_bar == null ? here?.[1] : first);
  barRange(current, first, last);
  const result = { action, part: part.name, id: part.id, bars: [first, last] };
  if (action === "write_bars") {
    if (!Array.isArray(change.rows) || change.rows.length !== last - first + 1) {
      toolError("Give one line of notes for every bar in the range.", { bar: first });
    }
    const parsed = change.rows.flatMap((text, offset) => decodeBar(part, current, first + offset, text));
    replaceBars(part, current, first, last, parsed);
  } else if (action === "clear") {
    replaceBars(part, current, first, last, []);
  } else if (action === "copy_bars" || action === "repeat_bars") {
    const repeat = action === "copy_bars" ? 1 : integer(change.times, "Repetitions", 1, current.bars);
    result.bars = copyBars(part, current, first, last, change.destination_bar, repeat);
  } else if (action === "transpose") {
    if (isD(part)) toolError("Use the Tuning control to change a drum's pitch.");
    const interval = integer(change.semitones, "Semitones", -48, 48);
    for (const note of notesIn(part, current, first, last)) {
      const midi = note[1] + interval;
      rangeCheck(part, midi, barOf(note[0], current));
      assignPitch(note, midi, 2);
    }
  } else if (action === "fade") {
    if (!["in", "out"].includes(change.direction)) toolError("Fade direction must be in or out.");
    scaleNotes(notesIn(part, current, first, last), change.direction === "in" ? "fin" : "fout", 2);
  } else toolError("Unknown edit action: " + action);
  return result;
}

function conflictReply(snapshot, changes, here) {
  const current = parseSong(snapshot.text), notes = [];
  const encoder = new TextEncoder();
  let budget = 49000;
  const reported = new Set();
  for (const [index, change] of changes.entries()) {
    const matches = matchingParts(current, change.part);
    if (matches.length !== 1 || change.action === "set_sound") continue;
    const part = matches[0];
    const first = change.from_bar ?? here?.[0];
    const last = change.to_bar ?? (change.from_bar == null ? here?.[1] : first);
    const spans = change.action === "swap_instrument" ? [[1, current.bars]] : [[first, last]];
    if (change.destination_bar != null) {
      spans.push([change.destination_bar, change.destination_bar + (last - first + 1) * (change.times ?? 1) - 1]);
    }
    for (const [start, stop] of spans) {
      if (!Number.isInteger(start) || start < 1 || start > current.bars || !Number.isInteger(stop) || stop < start) continue;
      const end = Math.min(stop, current.bars);
      const key = J([part.id, start, end]);
      if (reported.has(key)) continue;
      reported.add(key);
      const rows = readBars(part, current, start, end, Math.max(0, budget - changes.length * 300), true);
      const entry = { part: part.name, change: index + 1, from_bar: start, to_bar: end, ...rows };
      notes.push(entry);
      budget -= encoder.encode(J(entry)).length + 1;
    }
  }
  return { ok: false, error: "stale_revision", revision: snapshot.version, notes };
}

async function editSong({ revision, changes }) {
  await writePending();
  if (pendingEdits.length || drag || knobEditing || peek !== null) toolError("Finish the current edit and return to the latest song.");
  const snapshot = await window.minerva.document.snapshot();
  const current = parseSong(snapshot.text);
  acceptSnapshot(snapshot);
  renderSnapshot();
  if (drag || knobEditing || pendingEdits.length) toolError("Finish the current edit before applying changes.");
  const here = contextFor(current, snapshot.version).here;
  if (revision !== snapshot.version) return conflictReply(snapshot, changes, here);
  const next = cp(current), applied = [];
  for (const [index, change] of changes.entries()) {
    try {
      applied.push(applyToolChange(next, change, here, current));
    } catch (error) {
      return { ok: false, error: "invalid_edit", message: error.message, change: index + 1,
        ...(error.bar != null ? { bar: error.bar } : {}), ...(error.range ? { range: error.range } : {}) };
    }
  }
  if (same(current, next)) return { ok: true, revision, changes: [] };
  const text = J(next, null, 2) + "\n";
  parseSong(text);
  const stopsPlayback = playing && !onlyPartMixChanged(current, next);
  let saved;
  try {
    saved = await window.minerva.document.replace(text, snapshot.version);
  } catch (error) {
    if (error.code !== "version_conflict") throw error;
    return conflictReply(await window.minerva.document.snapshot(), changes, here);
  }
  if (changes.some((change) => change.action === "create_song")) {
    stop();
    playbackError = null;
  }
  agentBars = { revision: saved.version, applied };
  if (current.spb !== next.spb) {
    lp = null;
    lpOn = false;
  }
  acceptSnapshot({ ...snapshot, text, version: saved.version });
  renderSnapshot();
  draw();
  const replaced = applied.filter((change) => change.dropped_version !== undefined);
  if (replaced.length) stat(replaced.map((change) => `Replaced "${change.dropped_version}".`).join(" "));
  const audible = applied.filter(({ action }) => !["rename_instrument", "keep_version", "set_key"].includes(action));
  const clipping = audible.length ? compareEditLevels(current, next, audible) : { status: "done", newly_clipped_samples: 0 };
  return { ok: true, revision: saved.version, changes: applied.map(({ id, ...change }) => change), clipping,
    playback_stopped: stopsPlayback && !playing };
}

const playbackStartLimit = 4000;
const playbackReplyMargin = 50;
const clickToPlay = "Sound cannot start until the person clicks once in Music Studio.";

function playbackStatus() {
  const visibleParts = song ? parts() : [];
  const namedParts = (flag) => visibleParts.filter((part) => part[flag]).map(({ id, name }) => ({ id, name }));
  return {
    state: playbackState(),
    loading_recordings: playbackProgress(),
    playback_error: playbackError,
    synthesized_fallbacks: synthesizedFallbacks(),
    playhead: visiblePlayhead(),
    loop: lpOn && lp ? lp.map((bar) => bar + 1) : null,
    revision: writing || pendingEdits.length ? null : latestSnapshot?.version ?? null,
    muted: namedParts("mute"), soloed: namedParts("solo"),
    viewing_version: song && peek !== null ? describeVersion(song, peek) : null,
  };
}

function requireWrittenSong() {
  if (writing || pendingEdits.length) toolError("A song edit is still pending. Try again when it has finished.");
}

async function syncPlaybackDocument() {
  requireWrittenSong();
  acceptSnapshot(await window.minerva.document.snapshot());
  renderSnapshot();
  requireWrittenSong();
  if (!song) toolError("Open a song in Music Studio first.");
  return latestSnapshot;
}

async function playReply(from, deadline) {
  if (!navigator.userActivation?.hasBeenActive) toolError(clickToPlay);
  if (performance.now() >= deadline) toolError("Playback could not start in time. Call play again.");
  if (from != null) seek((integer(from, "Start bar", 1, visibleBars()) - 1) * BS());
  const initialTime = ctx?.currentTime ?? 0;
  const ownsStart = !playing && !playbackStart;
  const attempt = playing ? null : startPlayback(deadline);
  const canObserve = () => attempt ? playbackStart === attempt || playingAttempt === attempt : playing;
  const replyBy = deadline - playbackReplyMargin;
  let replied = false;
  try {
    while (performance.now() < deadline && canObserve()) {
      if (audioClockAdvanced(initialTime)) {
        requireWrittenSong();
        const reply = { ok: true, ...playbackStatus() };
        if (performance.now() >= deadline) break;
        if (reply.state === "playing") {
          replied = true;
          return reply;
        }
        const progress = reply.loading_recordings;
        if (progress && (progress.ready < progress.total || performance.now() >= replyBy)) {
          // A timely starting reply lets this attempt continue past the tool deadline.
          reply.message = progress.ready < progress.total
            ? `Starting: loading sounds, ${progress.ready} of ${progress.total} ready. It will play when they are ready.`
            : `Starting: ${progress.ready} of ${progress.total} recordings ready. Playback is still preparing.`;
          attempt.deadline = Infinity;
          replied = true;
          return reply;
        }
      }
      await nextAudioClockSample();
    }
    if (attempt?.error) toolError(`Cannot play: ${attempt.error}`);
    if (!canObserve() && performance.now() < deadline) toolError("Playback was canceled.");
    if (audioClockAdvanced(initialTime)) toolError("Playback could not start in time. Call play again.");
    toolError(clickToPlay);
  } finally {
    if (ownsStart && !replied) {
      if (playingAttempt === attempt) stop();
      else cancelPlaybackStart(attempt);
    }
  }
}

async function changePlaybackFlags(snapshot, names, flag, enabled) {
  if (drag || knobEditing || peek !== null) toolError("Finish the current edit and return to the latest song.");
  if (!Array.isArray(names) || !names.length) toolError("Give at least one part by name or ID.");
  if (typeof enabled !== "boolean") toolError("Set enabled to true or false.");
  const next = parseSong(snapshot.text);
  const selected = names.map((name) => findPart(next, name));
  if (selected.every((part) => Boolean(part[flag]) === enabled)) return;
  setPartFlags(selected, flag, enabled);
  const text = J(next, null, 2) + "\n";
  let saved;
  try {
    saved = await window.minerva.document.replace(text, snapshot.version);
  } catch (error) {
    if (error.code !== "version_conflict") throw error;
    await syncPlaybackDocument();
    toolError("The song changed before those parts could be updated. Call again.");
  }
  acceptSnapshot({ ...snapshot, text, version: saved.version });
  renderSnapshot();
}

async function playbackTool({ action, bar, from_bar, to_bar, parts: names, enabled }) {
  const deadline = performance.now() + playbackStartLimit;
  try {
    const snapshot = await syncPlaybackDocument();
    if (action === "play") return await playReply(from_bar, deadline);
    if (action === "go_to_bar") seek((integer(bar, "Bar", 1, visibleBars()) - 1) * BS());
    else if (action === "stop") stop();
    else if (action === "set_loop") {
      const [first, last] = barRange({ bars: visibleBars() }, from_bar, to_bar);
      setLoop(first - 1, last - 1);
    } else if (action === "clear_loop") clearLoop();
    else if (action === "mute" || action === "solo") await changePlaybackFlags(snapshot, names, action, enabled);
    else toolError("Unknown playback action: " + action);
    await syncPlaybackDocument();
    return { ok: true, ...playbackStatus() };
  } catch (error) {
    return { ok: false, error: "music_studio", message: error.message, ...playbackStatus() };
  }
}

function registerMusicTool(name, handler) {
  window.minerva.registerPanelTool("minerva_music_studio_" + name, async (args) => {
    try {
      return await handler(args);
    } catch (error) {
      return { ok: false, error: "music_studio", message: error.message, range: error.range, bar: error.bar };
    }
  });
}

if (typeof window.minerva?.registerPanelTool === "function") {
  registerMusicTool("context", async () => {
    await writePending();
    const snapshot = await window.minerva.document.snapshot();
    acceptSnapshot(snapshot);
    renderSnapshot();
    return contextFor(parseSong(snapshot.text), snapshot.version);
  });
  registerMusicTool("read", async ({ part, from_bar, to_bar }) => {
    await writePending();
    const snapshot = await window.minerva.document.snapshot();
    acceptSnapshot(snapshot);
    renderSnapshot();
    const current = parseSong(snapshot.text), context = contextFor(current, snapshot.version);
    if (!part) return context;
    const first = from_bar ?? context.here?.[0] ?? 1;
    const last = to_bar ?? (from_bar == null ? context.here?.[1] ?? first : first);
    barRange(current, first, last);
    const selected = findPart(current, part);
    return { revision: snapshot.version, part: selected.name, ...readBars(selected, current, first, last) };
  });
  registerMusicTool("edit", editSong);
  registerMusicTool("playback", playbackTool);
}

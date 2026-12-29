/* ---------- analysis and WAV export ---------- */
const RENDER_RATE = 48000;
const MAX_CHECK_SECONDS = 180;
const MAX_EXPORT_SECONDS = 600;
const EXPORT_CHUNK_FRAMES = 128 * 1024;
// Allow the longest recorded release and its decaying echoes to finish.
const EXPORT_TAIL_SECONDS = 18;
const mixJobs = new Map();
let mixQueue = Promise.resolve();

function startMixJob(work, wait = false, excludedParts) {
  for (const [id, job] of mixJobs) {
    if (mixJobs.size < 8) break;
    if (job.status === "done" || job.status === "failed") mixJobs.delete(id);
  }
  if (mixJobs.size >= 8) toolError("Wait for a pending mix check or export before starting another.");
  const job = { status: "queued", ...(excludedParts ? { excluded_parts: excludedParts } : {}) };
  const id = crypto.randomUUID();
  mixJobs.set(id, job);
  mixQueue = mixQueue.then(async () => {
    job.status = "running";
    try {
      job.result = await work();
      job.status = "done";
    } catch (error) {
      job.message = error.message;
      job.status = "failed";
    }
  });
  return wait ? mixQueue.then(() => job) : { job: id, ...job };
}

function mixJob(id) {
  const found = mixJobs.get(id);
  if (!found) toolError("That mix job is not available in this tab.");
  return { job: id, ...found };
}

function renderWindow(current, first, last, exporting = false) {
  barRange(current, first, last);
  const step = 15 / current.bpm, onset = (first - 1) * current.spb;
  const end = last * current.spb;
  let start = Math.max(0, onset - 2 * current.spb);
  for (const part of activeParts(current)) {
    for (const [attack, , duration] of part.notes) if (attack < start && attack + duration > onset) start = attack;
  }
  const frames = Math.round((end - onset) * step * RENDER_RATE);
  const crop = Math.round((0.12 + (onset - start) * step) * RENDER_RATE);
  if (exporting && frames > MAX_EXPORT_SECONDS * RENDER_RATE) toolError("Choose fewer bars. An export can cover up to 10 minutes.");
  if (!exporting && crop + frames > MAX_CHECK_SECONDS * RENDER_RATE) toolError("Choose fewer bars. A mix check can render up to 180 seconds.");
  return { step, onset, start, end, crop, frames };
}

function activeParts(current) {
  const solo = current.parts.some((part) => part.solo);
  return current.parts.filter((part) => !part.mute && (!solo || part.solo));
}

async function renderSection(current, window) {
  const context = new OfflineAudioContext(2, window.frames + window.crop, RENDER_RATE);
  const rig = makeRig(context, current, true);
  rig.recordings = new Map(current.parts.map((part) => [part.id, recordingBank(part)]));
  tune(rig);
  // Schedule the notes by attack so the kick's sidechain follows the player.
  const attacks = new Map();
  for (const part of activeParts(current)) {
    for (const note of part.notes) {
      if (note[0] < window.start || note[0] >= window.end) continue;
      if (!attacks.has(note[0])) attacks.set(note[0], []);
      attacks.get(note[0]).push([part, note]);
    }
  }
  const positions = [...attacks.keys()].sort((a, b) => a - b);
  let next = 0;
  function scheduleUntil(endTime) {
    while (next < positions.length) {
      const position = positions[next];
      const time = 0.12 + (position - window.start) * window.step;
      if (time >= endTime) break;
      for (const [part, [, pitch, length, velocity]] of attacks.get(position)) {
        hit(rig, part, pitch, time, length * window.step, velocity);
      }
      next++;
    }
  }
  scheduleUntil(2);
  if (next === positions.length) return context.startRendering();

  async function scheduleRemaining() {
    let second = 1;
    let paused = context.suspend(second);
    while (next < positions.length) {
      await paused;
      try {
        scheduleUntil(second + 2);
        // Register the next pause before playback of this block can progress.
        if (next < positions.length) paused = context.suspend(++second);
      } finally {
        await context.resume();
      }
    }
  }
  const remaining = scheduleRemaining();
  const [rendered] = await Promise.all([context.startRendering(), remaining]);
  return rendered;
}

function measureAudio(buffer, start, end) {
  let square = 0, peak = 0, clipped = 0;
  for (let channel = 0; channel < buffer.numberOfChannels; channel++) {
    const samples = buffer.getChannelData(channel);
    for (let frame = start; frame < end; frame++) {
      const value = Math.abs(samples[frame]);
      peak = Math.max(peak, value);
      square += value * value;
      if (value >= 1) clipped++;
    }
  }
  const rms = Math.sqrt(square / Math.max(1, (end - start) * buffer.numberOfChannels));
  return { rms_dbfs: rms === 0 ? null : Math.round(200 * Math.log10(rms)) / 10, peak, clipped_samples: clipped };
}

async function checkMix(current, first, last) {
  const window = renderWindow(current, first, last);
  await prepareBandSounds(new OfflineAudioContext(2, 1, RENDER_RATE), current.parts);
  const mixed = await renderSection(current, window);
  const measure = (buffer) => measureAudio(buffer, window.crop, window.crop + window.frames);
  const mix = measure(mixed), sections = [], instruments = [];
  for (let bar = first; bar <= last; bar += 4) {
    const end = Math.min(last, bar + 3);
    const frame = (boundary) => window.crop + Math.round(boundary * current.spb * window.step * RENDER_RATE);
    sections.push({ bars: [bar, end], ...measureAudio(mixed, frame(bar - first), frame(end - first + 1)) });
  }
  for (const part of activeParts(current)) {
    const notes = part.notes.filter(([step, , length]) => step < window.end && step + length > window.onset);
    if (!notes.length) continue;
    const stem = await renderSection({ ...current, parts: [part] }, window);
    const result = measure(stem);
    const endStep = Math.max(...notes.map(([step, , length]) => step + length));
    const end = Math.round((endStep - window.start) * window.step * RENDER_RATE + 0.12 * RENDER_RATE);
    const halfBeat = Math.round(2 * window.step * RENDER_RATE);
    const sudden = !isD(part) && end >= window.crop && end + halfBeat <= window.crop + window.frames && measureAudio(stem, Math.max(0, end - halfBeat), end).peak > 0.03 &&
      measureAudio(stem, end, end + halfBeat).peak < 0.003;
    instruments.push({ part: part.name, ...result, last_note_end_bar: barOf(endStep - 1, current),
      quiet_in_mix: mix.rms_dbfs != null && (result.rms_dbfs == null || result.rms_dbfs < mix.rms_dbfs - 18),
      sudden_stop: sudden });
  }
  return { mix, sections, instruments };
}

function compareEditLevels(before, after, changes) {
  if (![before, after].some((arrangement) => activeParts(arrangement).some((part) => part.notes.length))) {
    return { status: "done", newly_clipped_samples: 0 };
  }
  const touched = changes.some((change) => !change.bars) ? [] : changes;
  const first = touched.length ? Math.max(1, Math.min(...touched.map((change) => change.bars[0])) - 2) : 1;
  const last = touched.length ? Math.min(after.bars, Math.max(...touched.map((change) => change.bars[1])) + 2) : after.bars;
  try {
    return startMixJob(async () => {
      const load = new OfflineAudioContext(2, 1, RENDER_RATE);
      await prepareBandSounds(load, before.parts);
      await prepareBandSounds(load, after.parts);
      const samples = async (arrangement) => {
        if (first > arrangement.bars || !arrangement.parts.length) return [];
        const range = renderWindow(arrangement, first, Math.min(last, arrangement.bars));
        const audio = await renderSection(arrangement, range);
        return [0, 1].map((channel) => audio.getChannelData(channel).subarray(range.crop));
      };
      const previous = await samples(before), current = await samples(after);
      let newly = 0, old = 0, now = 0;
      for (const channel of [0, 1]) {
        const earlier = previous[channel] ?? [];
        const later = current[channel] ?? [];
        for (let i = 0; i < Math.max(earlier.length, later.length); i++) {
          const clippedBefore = Math.abs(earlier[i] ?? 0) >= 1;
          const clippedAfter = Math.abs(later[i] ?? 0) >= 1;
          old += Number(clippedBefore);
          now += Number(clippedAfter);
          newly += Number(clippedAfter && !clippedBefore);
        }
      }
      return { bars: [first, last], previous_clipped_samples: old, clipped_samples: now, newly_clipped_samples: newly };
    });
  } catch (error) {
    return { status: "unavailable", message: error.message };
  }
}

function exportHeader(frames) {
  const array = new Uint8Array(44), view = new DataView(array.buffer);
  for (const [offset, tag] of [[0, "RIFF"], [8, "WAVEfmt "], [36, "data"]]) {
    array.set(new TextEncoder().encode(tag), offset);
  }
  for (const [offset, value] of [[4, 36 + frames * 4], [16, 16], [24, RENDER_RATE], [28, RENDER_RATE * 4], [40, frames * 4]]) {
    view.setUint32(offset, value, true);
  }
  for (const [offset, value] of [[20, 1], [22, 2], [32, 4], [34, 16]]) view.setUint16(offset, value, true);
  return array;
}

function exportPCM(channels, gain, start, end) {
  const array = new Uint8Array((end - start) * 4), view = new DataView(array.buffer);
  for (const channel of [0, 1]) {
    for (let frame = start; frame < end; frame++) {
      view.setInt16((frame - start) * 4 + channel * 2, Math.round(channels[channel][frame] * gain * 32767), true);
    }
  }
  return array;
}

function exportWindow(current, first, last, loop) {
  const window = renderWindow(current, first, last, true);
  if (loop) {
    window.start = window.onset;
    window.crop = Math.round(0.12 * RENDER_RATE);
  }
  const bodyFrames = window.frames;
  let lastEnd = window.end;
  for (const part of activeParts(current)) {
    for (const [step, , duration] of part.notes) {
      if (step >= window.start && step < window.end) lastEnd = Math.max(lastEnd, step + duration);
    }
  }
  window.frames += Math.round(((lastEnd - window.end) * window.step + EXPORT_TAIL_SECONDS) * RENDER_RATE);
  if (window.crop + window.frames > (MAX_EXPORT_SECONDS + EXPORT_TAIL_SECONDS + 0.12) * RENDER_RATE) {
    toolError("This export's ringing notes exceed the render limit.");
  }
  return { window, bodyFrames };
}

function songExportFrames(channels, bodyFrames, gain) {
  const frames = channels[0].length;
  // Below half a PCM step, the exported sample rounds to silence.
  const silence = 0.5 / (gain * 32767);
  for (let frame = frames - 1; frame >= bodyFrames; frame--) {
    if (Math.max(Math.abs(channels[0][frame]), Math.abs(channels[1][frame])) >= silence) {
      return Math.min(frames, frame + 1 + RENDER_RATE / 10);
    }
  }
  return bodyFrames;
}

async function saveMix(current, first, last, loop, documentName) {
  const { window, bodyFrames } = exportWindow(current, first, last, loop);
  await prepareBandSounds(new OfflineAudioContext(2, 1, RENDER_RATE), current.parts);
  const rendered = await renderSection(current, window);
  const channels = [0, 1].map((channel) => {
    const audio = rendered.getChannelData(channel);
    if (!loop) return audio.subarray(window.crop);
    const bodyEnd = window.crop + bodyFrames;
    const folded = audio.slice(window.crop, bodyEnd);
    // Wrap early attacks into the end and ringing after the last bar into the start.
    for (let index = 0; index < window.crop; index++) folded[bodyFrames - window.crop + index] += audio[index];
    for (let index = bodyEnd; index < audio.length; index++) folded[(index - bodyEnd) % bodyFrames] += audio[index];
    return folded;
  });
  let peak = 0;
  for (const channel of channels) for (const value of channel) peak = Math.max(peak, Math.abs(value));
  if (!Number.isFinite(peak)) toolError("The export contains an invalid audio sample.");
  const gain = peak >= 32766.5 / 32767 ? 0.98 / peak : 1;
  const frames = loop ? bodyFrames : songExportFrames(channels, bodyFrames, gain);
  const { upload } = await soundIPC("export_begin", {
    size: 44 + frames * 4, name: current.title?.trim() || documentName, first_bar: first, last_bar: last,
  });
  const write = (chunk, offset) => {
    let text = "";
    for (let i = 0; i < chunk.length; i += 8192) text += String.fromCharCode(...chunk.subarray(i, i + 8192));
    return soundIPC("export_write", { upload, offset, data: btoa(text) }, true);
  };
  try {
    await write(exportHeader(frames), 0);
    for (let frame = 0; frame < frames; frame += EXPORT_CHUNK_FRAMES) {
      await write(exportPCM(channels, gain, frame, Math.min(frame + EXPORT_CHUNK_FRAMES, frames)), 44 + frame * 4);
    }
    return { ...await soundIPC("export_finish", { upload }), mode: loop ? "loop" : "song",
      bars: [first, last], frames, seconds: frames / RENDER_RATE,
      sample_rate: RENDER_RATE, gain_db: Math.round(200 * Math.log10(gain)) / 10, peak: peak * gain };
  } catch (error) {
    try { await soundIPC("export_cancel", { upload }); } catch { /* The host removes unfinished transfers on exit. */ }
    throw error;
  }
}

async function mixRequest(args, exporting = false, wait = false) {
  if (args.job) return mixJob(args.job);
  await writePending();
  if (exporting && pendingEdits.length) toolError("An edit is still pending. Retry the edit before exporting.");
  const snapshot = await window.minerva.document.snapshot();
  const current = parseSong(snapshot.text);
  const loop = exporting ? (args.mode ?? (lpOn && lp ? "loop" : "song")) === "loop" : lpOn;
  const selected = loop && lpOn ? lp : null;
  const first = args.from_bar ?? (selected ? selected[0] + 1 : 1);
  const last = args.to_bar ?? (args.from_bar == null && selected ? selected[1] + 1 : current.bars);
  renderWindow(current, first, last, exporting);
  const name = snapshot.path?.split(/[\\/]/).at(-1)?.replace(/\.minsong$/i, "") || "Untitled song";
  const active = new Set(activeParts(current));
  const excluded = current.parts.filter((part) => !active.has(part))
    .map((part) => ({ id: part.id, part: part.name, reason: part.mute ? "muted" : "solo" }));
  const request = startMixJob(() =>
    exporting ? saveMix(current, first, last, loop, name) : checkMix(current, first, last), wait, excluded);
  return { revision: snapshot.version, ...await request };
}

$("export").onclick = async () => {
  if (!song) return;
  if (peek != null) {
    stat("Return to the current version before exporting.");
    return;
  }
  const button = $("export");
  button.disabled = true;
  stat("Exporting WAV…");
  try {
    const { status, result, message } = await mixRequest({}, true, true);
    stat(status === "done" ? `Exported ${result.path}` : `Export failed: ${message}`);
  } catch (error) {
    stat(`Export failed: ${error.message}`);
  } finally {
    button.disabled = false;
  }
};

if (typeof window.minerva?.registerPanelTool === "function") {
  registerMusicTool("instruments", async ({ query = "", get, user_agreed }) => {
    if (!Object.keys(soundCatalog).length) await refreshRecordedCatalog();
    const ids = get ? [instrumentId(get)] : Object.keys(INST).filter((id) =>
      `${id} ${INST[id].n} ${INST[id].fam}`.toLowerCase().includes(query.toLowerCase()));
    if (get && soundCatalog[ids[0]]) {
      await refreshSoundStatus(ids[0]);
      if (user_agreed === true) await getSound(ids[0]);
    }
    const defaults = Object.fromEntries(Object.keys(INST).map((id) => [id, { ...defK(id), retro: 0 }]));
    const controls = [...KN, ["wires", "Snare wires"]].map(([key, label]) => {
      const [min, max] = controlLimits(key);
      return { key, label, min, max };
    });
    const shared = controls.filter(({ key }) => Object.values(defaults).every((part) => Object.hasOwn(part, key)))
      .map((control) => ({ ...control, default: defaults.piano[control.key] }));
    const extra = controls.filter(({ key }) => !shared.some((control) => control.key === key));
    return {
      shared_controls: shared,
      instruments: ids.map((id) => {
        const item = INST[id], status = soundCatalog[id] ?? null, initial = defaults[id];
        const overrides = shared.filter(({ key, default: value }) => initial[key] !== value)
          .map(({ key }) => [key, initial[key]]);
        return { id, name: item.n, family: item.fam, drum: Boolean(item.drum), range: item.drum ? null : [noteName(item.lo), noteName(item.hi)],
          controls: extra.filter(({ key }) => Object.hasOwn(initial, key)).map((control) => ({ ...control, default: initial[control.key] })),
          control_defaults: Object.fromEntries(overrides), default_sound: initial.snd, choices: soundEntries({ inst: id, k: initial }),
          recording: status, ...(get && status && !status.ready && !status.getting && user_agreed !== true
            ? { next: "After the person agrees to the download, call again with get and user_agreed: true. They can also press Get in Music Studio." } : {}) };
      }),
    };
  });
  registerMusicTool("check", (args) => mixRequest(args));
  registerMusicTool("export", (args) => mixRequest(args, true));
}

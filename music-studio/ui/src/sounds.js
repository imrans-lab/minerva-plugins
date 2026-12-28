/* ---------- recorded sounds ---------- */
const soundCatalog = Object.create(null);
const recordedBanks = new Map();
const pendingBanks = new Map();
const importChunkBytes = 1 << 20;
let fontChoices = [];
let playingStart = false;

// The approved Music Lab songs already use these sound IDs.
const recordedChoices = {
  dulcimer: "du", violins: "vs", cellos: "cs", eguitar: "g1", bassg: "b1",
  choir: "ch", kick: "k6", snare: "s6", toml: "t3", hat: "h1", crash: "c1",
};
const soundChoice = (part) => part.k.snd || I(part).snd[0][0];
const wantsRecording = (part) => soundChoice(part) === "live" || recordedChoices[part.inst] === soundChoice(part);

async function soundIPC(action, args = {}, bulk = false) {
  const response = await window.minerva.pluginIPC(
    "music_studio_sound_" + action,
    args,
    { bulk },
  );
  if (response?.success === false) {
    throw new Error(response.error?.message || response.error || "Sound unavailable");
  }
  return response?.result ?? response;
}

function sizeLabel(bytes) {
  return bytes >= 1e6 ? (bytes / 1e6).toFixed(1) + " MB" :
    Math.round(bytes / 1e3) + " KB";
}

function availableSound(part, value) {
  return typeof value === "string" && (I(part).snd.some(([key]) => key === value) ||
    recordedChoices[part.inst] === value || (value === "synth" && Boolean(soundCatalog[part.inst])) ||
    fontChoices.some(({ key }) => key === value));
}

function soundEntries(part) {
  const selected = soundChoice(part);
  const hasRecording = Boolean(soundCatalog[part.inst]);
  const entries = I(part).snd.map(([value, label]) =>
    hasRecording && value === "live"
      ? [wantsRecording(part) ? selected : value, "Recorded when available"]
      : [value, label],
  );
  if (hasRecording) entries.push(["synth", "Synthesized"]);
  if (fontChoices.length) {
    entries.push(...fontChoices.map(({ key, name }) => [key, name]));
  }
  if (!entries.some(([value]) => value === selected)) {
    const label = wantsRecording(part) ? "Recorded when available" : "SoundFont unavailable";
    entries.push([selected, label]);
  }
  return entries;
}

function soundOptions(part) {
  const selected = soundChoice(part);
  return soundEntries(part).map(([value, title]) =>
    `<option value="${esc(value)}" ${value === selected ? "selected" : ""}>${esc(title)}</option>`,
  ).join("");
}

function soundStatusText(part) {
  const status = soundCatalog[part.inst];
  const preset = chosenPreset(part);
  if (preset) {
    if (!fontChoices.some(({ key }) => key === preset)) return "SoundFont missing. Playing synthesized.";
    if (recordingErrors.has(preset)) return "Could not prepare the SoundFont. Playing synthesized.";
    return recordedBanks.has(preset) ? "SoundFont ready" : "SoundFont available";
  }
  if (!status) return "";
  if (!wantsRecording(part)) return "Playing synthesized";
  if (status.getting) return "Getting sounds… Playing synthesized until ready.";
  if (status.error) return `${status.error}. Playing synthesized.`;
  if (!status.ready) return "Playing synthesized";
  return recordingErrors.has(part.inst) ? "Could not prepare the recording. Playing synthesized." : "Recorded sound available";
}

function soundControls(part) {
  const item = soundCatalog[part.inst];
  const status = soundStatusText(part);
  const get = item && !item.ready && !item.getting
    ? `<button type="button" data-a="get-sound">Get · ${sizeLabel(item.bytes)}</button>`
    : "";
  const source = item
    ? `<span>${esc(item.source)} · <a href="${esc(item.license_url)}" target="_blank" rel="noopener noreferrer">${esc(item.license)}</a></span>`
    : "";
  return status || get ? `<div class="sound-status">${get}${source}
    <span role="status">${esc(status)}</span></div>` : "";
}

function refreshSoundControls() {
  if (!song) return;
  const part = parts().find((item) => item.id === cs);
  if (!part) return;
  const status = $("recorded-sound-status");
  if (status) status.innerHTML = soundControls(part);
  const select = $("snd");
  if (select && document.activeElement !== select) select.innerHTML = soundOptions(part);
}

async function refreshRecordedCatalog() {
  try {
    const { instruments } = await soundIPC("catalog");
    Object.assign(soundCatalog, instruments);
    ({ fonts: fontChoices } = await soundIPC("fonts", {}, true));
    refreshSoundControls();
  } catch (error) {
    stat(`Sounds unavailable: ${error.message}`);
  }
}

async function refreshSoundStatus(id) {
  soundCatalog[id] = await soundIPC("status", { instrument: id });
  refreshSoundControls();
}

async function getSound(id) {
  const status = soundCatalog[id];
  if (!status || status.ready || status.getting) return;
  status.getting = true;
  status.error = "";
  refreshSoundControls();

  const showFailure = (error) => {
    soundCatalog[id].getting = false;
    soundCatalog[id].error = error.message;
    refreshSoundControls();
  };
  try {
    soundCatalog[id] = await soundIPC("get", { instrument: id });
    refreshSoundControls();
    void (async () => {
      while (soundCatalog[id].getting) {
        await new Promise((resolve) => setTimeout(resolve, 450));
        await refreshSoundStatus(id);
      }
      await refreshRecordedCatalog();
      prepareActiveRecordings();
    })().catch(showFailure);
  } catch (error) {
    showFailure(error);
  }
}

const recordingErrors = new Set();
const chosenPreset = (p) => soundChoice(p).startsWith("sf2:") ? soundChoice(p) : "";
const recordingKey = (p) => chosenPreset(p) ||
  (wantsRecording(p) && soundCatalog[p.inst]?.ready ? p.inst : "");

function recordingBank(part, rig) {
  return rig?.recordings ? rig.recordings.get(part.id) : recordedBanks.get(recordingKey(part));
}

function decodeBase64(text) {
  return Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
}

async function audioBytes(action, args) {
  let bytes;
  for (let offset = 0; !bytes || offset < bytes.length;) {
    const { data, size } = await soundIPC(action, { ...args, offset }, true);
    bytes ??= new Uint8Array(size);
    const chunk = decodeBase64(data);
    if (!chunk.length || offset + chunk.length > bytes.length) throw new Error("Invalid sound chunk");
    bytes.set(chunk, offset);
    offset += chunk.length;
  }
  return bytes.buffer;
}

// The accepted bow samples use a 10 ms energy envelope for their trim.
function bowOnset(channels, rate, sustained) {
  const limit = Math.min(channels[0].length, Math.round(3 * rate));
  const energy = new Float64Array(limit + 1);
  const step = Math.max(1, Math.round(rate * 0.002));
  const halfWindow = Math.round(rate * 0.005);
  for (let i = 0; i < limit; i++) {
    let sum = 0;
    for (const channel of channels) sum += channel[i] ** 2;
    energy[i + 1] = energy[i] + sum;
  }
  const levels = [];
  for (let i = 0; i < limit; i += step) {
    const first = Math.max(0, i - halfWindow);
    const last = Math.min(limit, i + halfWindow + 1);
    levels.push(Math.sqrt((energy[last] - energy[first]) / (last - first)));
  }
  const head = levels.slice(0, Math.ceil(2 * rate / step)).sort((a, b) => a - b);
  const reference = sustained ? head[Math.floor(0.95 * (head.length - 1))] : Math.max(...levels);
  const start = levels.findIndex((value) => value > reference * (sustained ? 0.12 : 0.05));
  return Math.max(0, start * step - Math.round(rate * 0.005));
}

function preparedSample(c, buffer, spec, isFont) {
  const rate = buffer.sampleRate;
  const channels = Array.from({ length: buffer.numberOfChannels }, (_, i) => buffer.getChannelData(i));
  const sustained = spec.stroke === "long";
  let start = 0;
  if (spec.stroke) {
    start = bowOnset(channels, rate, sustained);
  } else if (!isFont) {
    const scan = Math.min(buffer.length, Math.round(rate * 0.4));
    let peak = 0;
    for (let i = 0; i < scan; i++) for (const data of channels) peak = Math.max(peak, Math.abs(data[i]));
    let onset = 0;
    if (peak > 0) {
      while (onset + 1 < scan && channels.every((data) => Math.abs(data[onset]) < peak * 0.07)) onset++;
    }
    start = Math.max(0, onset - Math.round(rate * 0.008));
  }
  const seconds = sustained ? 3 : spec.stroke ? 1 : 9;
  const count = isFont ? buffer.length : Math.min(buffer.length - start, Math.round(rate * seconds));
  const first = Math.min(count - 1, sustained ? Math.round(rate * 0.25) : 0);
  const last = Math.min(count, Math.round(rate * (sustained ? 1.5 : 0.35)));
  let energy = 0;
  for (let i = first; i < last; i++) for (const data of channels) energy += data[start + i] ** 2;
  const rms = Math.sqrt(energy / Math.max(1, (last - first) * channels.length));
  const gain = Math.min(8, 0.15 / Math.max(rms, 0.002));
  if (!spec.stroke && start === 0 && count === buffer.length) return { ...spec, buffer, gain };

  const trimmed = c.createBuffer(channels.length, count, rate);
  const tail = Math.max(1, Math.min(Math.floor(count / 3), Math.round(rate * (sustained ? 0.4 : spec.stroke ? 0.15 : 0.035))));
  const head = spec.stroke ? Math.min(count, Math.round(rate * 0.002)) : 1;
  for (let channel = 0; channel < channels.length; channel++) {
    const input = channels[channel];
    const dest = trimmed.getChannelData(channel);
    for (let i = 0; i < count; i++) {
      dest[i] = input[start + i] * Math.min(1, (i + 1) / head, (count - 1 - i) / tail);
    }
  }
  return { ...spec, buffer: trimmed, gain };
}

const retroSamples = new WeakMap();
function coarseRecording(clip, retro) {
  if (!retro) return clip.buffer;
  const level = Math.max(1, Math.round(retro / 10));
  let sizes = retroSamples.get(clip);
  if (!sizes || sizes.size > 3) {
    sizes = new Map();
    retroSamples.set(clip, sizes);
  }
  if (sizes.has(level)) return sizes.get(level);

  const source = clip.buffer;
  const result = new AudioBuffer({
    numberOfChannels: source.numberOfChannels,
    length: source.length,
    sampleRate: source.sampleRate,
  });
  const hold = 2 ** (level * 0.36);
  const quantize = 2 ** (7 - level * 0.4);
  for (let channel = 0; channel < source.numberOfChannels; channel++) {
    const input = source.getChannelData(channel);
    const output = result.getChannelData(channel);
    let peak = 0.01;
    for (const value of input) peak = Math.max(peak, Math.abs(value));
    for (let i = 0, start = 0; start < input.length; i++) {
      const end = Math.min(input.length, Math.max(start + 1, Math.round((i + 1) * hold)));
      let sum = 0;
      for (let frame = start; frame < end; frame++) sum += input[frame];
      const value = Math.round(sum / (end - start) / peak * quantize) / quantize * peak;
      output.fill(value, start, end);
      start = end;
    }
  }
  sizes.set(level, result);
  return result;
}

async function loadRecordedBank(c, part) {
  const key = recordingKey(part);
  if (!key || recordedBanks.has(key)) return;
  if (!pendingBanks.has(key)) {
    const operation = (async () => {
      const scope = { instrument: part.inst, preset: chosenPreset(part) };
      const { files, zones } = await soundIPC("assets", scope, true);
      const specs = files ?? zones;
      if (!specs?.length) throw new Error("No playable samples");
      const prepared = new Array(specs.length);
      let current = 0;
      async function prepareNext() {
        while (current < specs.length) {
          const index = current++;
          const spec = specs[index];
          const data = files
            ? await audioBytes("chunk", { sha256: spec.sha256 })
            : await audioBytes("font_chunk", { ...scope, zone: spec.id });
          const buffer = await c.decodeAudioData(data);
          prepared[index] = preparedSample(c, buffer, spec, !files);
        }
      }
      await Promise.all(Array.from({ length: Math.min(3, specs.length) }, prepareNext));
      recordedBanks.set(key, prepared);
      recordingErrors.delete(key);
    })().catch(() => {
      recordingErrors.add(key);
    }).finally(() => pendingBanks.delete(key));
    pendingBanks.set(key, operation);
  }
  await pendingBanks.get(key);
}

async function prepareBandSounds(c, band = parts()) {
  const solo = band.some((part) => part.solo);
  for (const part of band) {
    if (!part.mute && (!solo || part.solo) && part.notes.length) await loadRecordedBank(c, part);
  }
}

function prepareActiveRecordings() {
  if (!playing || !ctx) return;
  void prepareBandSounds(ctx).then(() => {
    if (playing) tune(rig);
    refreshSoundControls();
  });
}

function closestSample(samples, midi, round, alternateRoot = false) {
  const roots = [...new Set(samples.map((entry) => entry.root ?? midi))];
  roots.sort((a, b) => Math.abs(a - midi) - Math.abs(b - midi));
  const second = roots[1];
  const rotateRoot = alternateRoot && second !== undefined && Math.abs(second - midi) <= 3 && round % 2;
  const root = rotateRoot ? second : roots[0];
  const near = samples.filter((entry) => (entry.root ?? midi) === root);
  return near[(alternateRoot ? (round >> 1) : round) % near.length];
}

function chooseRecording(bank, part, midi, velocity, round, retro, stroke = "") {
  if (bank[0].low !== undefined) {
    const midiVelocity = Math.round(velocity * 127);
    const fitting = bank.filter((entry) => midi >= entry.low && midi <= entry.high &&
      midiVelocity >= entry.velocity_low && midiVelocity <= entry.velocity_high);
    return [closestSample(fitting.length ? fitting : bank, midi, round)];
  }
  const strokes = stroke ? bank.filter((entry) => entry.stroke === stroke) : bank;
  const layers = strokes.filter((entry) => (entry.layer ?? 0) === (velocity >= 0.88 ? 1 : 0));
  const candidates = retro >= 50 || !layers.length ? strokes : layers;
  if (candidates[0].mic) {
    const takes = [...new Set(candidates.map((entry) => entry.take))];
    const take = takes[(retro >= 50 ? 0 : round) % takes.length];
    return candidates.filter((entry) => entry.take === take && entry.layer === candidates.find((sample) => sample.take === take).layer);
  }
  const pitch = retro >= 50 ? I(part).hear : midi;
  return [closestSample(candidates, pitch, retro >= 50 ? 0 : round, Boolean(stroke && retro < 50))];
}

function recordingVoice(c, filter, clip, rate, retro) {
  const node = c.createBufferSource();
  const volume = c.createGain();
  node.buffer = coarseRecording(clip, retro);
  node.playbackRate.value = rate;
  node.connect(volume);
  volume.connect(filter);
  return { node, gain: volume.gain };
}

function bowedHit(c, filter, bank, part, midi, time, length, velocity, round, retro, amount, bpm) {
  const long = length >= 3.9 * 15 / bpm;
  const random = (i) => {
    const value = Math.sin(round * 127.1 + midi * 311.7 + i * 74.7) * 43758.5;
    return value - Math.floor(value);
  };
  const jitter = (random(3) - 0.5) * 0.012;
  const playStroke = (stroke, level, early, end, release, offset = 0) => {
    const [clip] = chooseRecording(bank, part, midi, velocity, round, retro, stroke);
    const pitch = midi - clip.root + (random(1) - 0.5) * 0.1;
    const { node, gain } = recordingVoice(c, filter, clip, 2 ** (pitch / 12), retro);
    const start = Math.max(c.currentTime, time - early + jitter);
    const fade = Math.max(start + 0.06, end);
    const peak = level * velocity * clip.gain * (0.9 + random(2) * 0.2);
    gain.setValueAtTime(0, start);
    gain.linearRampToValueAtTime(peak, start + (offset ? 0.05 : 0.004));
    gain.setValueAtTime(peak, fade);
    gain.setTargetAtTime(0, fade, release);
    node.start(start, offset);
    node.stop(fade + release * 7);
  };
  // These are the measured 60%-of-full-sound times for the accepted takes.
  const lead = part.inst === "violins" ? 0.085 : 0.059;
  playStroke("short", 1.65 * (long ? 0.75 : 1), lead * 0.6, time + 0.2 + amount * 0.7, 0.08);
  if (long) playStroke("long", 1.2, 0.03, time + length * (0.6 + amount * 0.4), 0.07, 0.06);
}

function recordedHit(r, part, midi, time, length, velocity, bus, k) {
  const bank = recordingBank(part, r);
  if (!bank) return false;
  const c = r.c;
  const drum = isD(part);
  const retro = k.retro || 0;
  const amount = k.length / 100;
  const filter = c.createBiquadFilter();
  filter.type = drum ? "highshelf" : "lowpass";
  filter.frequency.value = drum ? 2500 : Math.min(20000, 500 * 2 ** (k.bright / 100 * 5.4));
  if (drum) filter.gain.value = (k.bright / 100 - 0.5) * 30;
  filter.connect(bus.i);

  const round = (bus.recordingRound = (bus.recordingRound || 0) + 1);
  if (bank[0].stroke && retro < 50) {
    bowedHit(c, filter, bank, part, midi, time, length, velocity, round, retro, amount, r.arrangement?.bpm ?? song.bpm);
    return true;
  }
  const clips = chooseRecording(bank, part, midi, velocity, round, retro, bank[0].stroke ? "short" : "");
  for (const clip of clips) {
    const wiresOff = part.inst === "snare" && k.wires === 0;
    if (wiresOff && clip.mic === "btm") continue;
    const rate = drum ? 2 ** (k.pitch / 12) * (wiresOff ? 1.36 : 1) :
      2 ** ((midi - (clip.root ?? midi) + (clip.tune || 0) / 100) / 12);
    const { node, gain } = recordingVoice(c, filter, clip, rate, retro);
    if (!drum && clip.loop_end > clip.loop_start) {
      node.loop = true;
      node.loopStart = clip.loop_start;
      node.loopEnd = clip.loop_end;
    }
    const start = Math.max(c.currentTime, time);
    if (drum) {
      const long = clip.buffer.duration > 1.5;
      const fade = start + (long ? 0.05 + amount * 1.2 : 0.1 + amount * 0.35);
      const release = long ? 0.25 : 0.05;
      const mic = clip.mic === "oh" ? 0.35 : clips.length > 1 ? 0.72 : 1;
      gain.setValueAtTime(0.8 * velocity * clip.gain * mic, start);
      gain.setTargetAtTime(0, fade, release);
      node.start(start);
      node.stop(fade + release * 7);
    } else if (part.inst === "dulcimer" && !chosenPreset(part)) {
      const ring = 0.5 + amount * (node.loop ? 1.6 : 6);
      gain.setValueAtTime(2.1 * velocity * clip.gain, start);
      gain.setTargetAtTime(0, start + (node.loop ? 0.05 : ring), node.loop ? ring : 0.5);
      node.start(start);
      node.stop(start + (node.loop ? ring * 5 : ring + 2.5));
    } else {
      const sustained = part.inst === "choir";
      const release = retro >= 50 ? 0.004 : sustained ? 0.09 : 0.05;
      const end = Math.max(start + 0.031, time + length * (0.35 + amount * 0.62));
      const peak = 2.1 * velocity * clip.gain;
      gain.setValueAtTime(0, start);
      gain.linearRampToValueAtTime(peak, start + (sustained ? 0.03 : 0.002));
      gain.setValueAtTime(peak, end);
      gain.setTargetAtTime(0, end, release);
      node.start(start);
      node.stop(end + release * 7 + 0.05);
    }
  }
  return true;
}

$("own-sounds").addEventListener("click", () => $("soundfont-file").click());
$("soundfont-file").addEventListener("change", async (event) => {
  const file = event.target.files?.[0];
  event.target.value = "";
  if (!file) return;
  let upload;
  $("own-sounds").disabled = true;
  try {
    ({ upload } = await soundIPC("import_begin", { size: file.size }));
    stat("Opening your SoundFont…");
    for (let offset = 0; offset < file.size;) {
      const buffer = new Uint8Array(await file.slice(offset, offset + importChunkBytes).arrayBuffer());
      let data = "";
      for (let i = 0; i < buffer.length; i += 8192) {
        data += String.fromCharCode(...buffer.subarray(i, i + 8192));
      }
      ({ offset } = await soundIPC("import_write", { upload, offset, data: btoa(data) }, true));
    }
    ({ fonts: fontChoices } = await soundIPC("import_finish", { upload }, true));
    upload = null;
    refreshSoundControls();
    stat("SoundFont added to the Sound menu.");
  } catch (error) {
    if (upload) void soundIPC("import_cancel", { upload }).catch(() => {});
    stat(`Could not open SoundFont: ${error.message}`);
  } finally {
    $("own-sounds").disabled = false;
  }
});

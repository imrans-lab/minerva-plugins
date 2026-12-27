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

function soundOptions(part) {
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
  return entries.map(([value, title]) =>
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

async function getSound(id, button) {
  button.disabled = true;
  try {
    soundCatalog[id] = await soundIPC("get", { instrument: id });
    refreshSoundControls();
    while (soundCatalog[id].getting) {
      await new Promise((resolve) => setTimeout(resolve, 450));
      soundCatalog[id] = await soundIPC("status", { instrument: id });
    }
    await refreshRecordedCatalog();
  } catch (error) {
    if (soundCatalog[id]) {
      soundCatalog[id].getting = false;
      soundCatalog[id].error = error.message;
    }
    refreshSoundControls();
  }
}

const recordingErrors = new Set();
const chosenPreset = (p) => soundChoice(p).startsWith("sf2:") ? soundChoice(p) : "";
const recordingKey = (p) => chosenPreset(p) ||
  (wantsRecording(p) && soundCatalog[p.inst]?.ready ? p.inst : "");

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

function preparedSample(c, buffer, spec, isFont) {
  const rate = buffer.sampleRate;
  const channels = Array.from({ length: buffer.numberOfChannels }, (_, i) => buffer.getChannelData(i));
  const scan = Math.min(buffer.length, Math.round(rate * (spec.stroke === "long" ? 1.2 : 0.4)));
  let peak = 0;
  for (let i = 0; i < scan; i++) for (const data of channels) peak = Math.max(peak, Math.abs(data[i]));
  let onset = 0;
  if (peak > 0) {
    while (onset + 1 < scan && channels.every((data) => Math.abs(data[onset]) < peak * 0.07)) onset++;
  }
  const start = isFont ? 0 : Math.max(0, onset - Math.round(rate * 0.008));
  const seconds = spec.stroke === "long" ? 3.2 : spec.stroke === "short" ? 1.25 : 9;
  const count = isFont ? buffer.length : Math.min(buffer.length - start, Math.round(rate * seconds));
  const end = start + count;
  const energyEnd = Math.min(end, onset + Math.round(rate * (spec.stroke === "long" ? 0.8 : 0.24)));
  let energy = 0;
  for (let i = onset; i < energyEnd; i++) for (const data of channels) energy += data[i] ** 2;
  const rms = Math.sqrt(energy / Math.max(1, (energyEnd - onset) * channels.length));
  const gain = Math.min(5, 0.12 / Math.max(rms, 0.002), 0.9 / Math.max(peak, 0.002));
  if (start === 0 && end === buffer.length) {
    return { ...spec, buffer, gain, onset: onset / rate };
  }
  const trimmed = c.createBuffer(channels.length, count, rate);
  for (let channel = 0; channel < channels.length; channel++) {
    const input = channels[channel];
    const dest = trimmed.getChannelData(channel);
    const fade = Math.round(rate * 0.035);
    for (let i = 0; i < count; i++) {
      dest[i] = input[start + i] * Math.min(1, (count - 1 - i) / fade);
    }
  }
  return { ...spec, buffer: trimmed, gain, onset: (onset - start) / rate };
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

async function prepareBandSounds(c) {
  for (const part of parts()) {
    if (!part.mute && part.notes.length) await loadRecordedBank(c, part);
  }
}

function closestSample(samples, midi, round) {
  const roots = [...new Set(samples.map((entry) => entry.root ?? midi))];
  roots.sort((a, b) => Math.abs(a - midi) - Math.abs(b - midi));
  const near = samples.filter((entry) => (entry.root ?? midi) === roots[0]);
  const second = roots[1];
  if (near.length === 1 && second !== undefined && Math.abs(second - midi) <= 3 && round % 2) {
    return samples.find((entry) => (entry.root ?? midi) === second);
  }
  return near[round % near.length];
}

function chooseRecording(bank, part, midi, velocity, length, round) {
  if (bank[0].low !== undefined) {
    const fitting = bank.filter((entry) => midi >= entry.low && midi <= entry.high &&
      velocity >= entry.velocity_low && velocity <= entry.velocity_high);
    return [closestSample(fitting.length ? fitting : bank, midi, round)];
  }
  const stroke = length >= 59 / song.bpm ? "long" : "short";
  const strokes = bank[0].stroke ? bank.filter((entry) => entry.stroke === stroke) : bank;
  const layers = strokes.filter((entry) => (entry.layer ?? 0) === (velocity >= 95 ? 1 : 0));
  const candidates = layers.length ? layers : strokes;
  if (!candidates[0].mic) return [closestSample(candidates, midi, round)];
  const takes = [...new Set(candidates.map((entry) => entry.take))];
  const take = takes[round % takes.length];
  return candidates.filter((entry) => entry.take === take);
}

function recordedHit(r, part, midi, time, length, velocity, bus) {
  const bank = recordedBanks.get(recordingKey(part));
  if (!bank || (part.k.retro || 0)) return false;
  const c = r.c;
  const drum = isD(part);
  bus.recordingRound = (bus.recordingRound || 0) + 1;
  const clips = chooseRecording(bank, part, midi, Math.round(velocity * 127), length, bus.recordingRound);
  for (const clip of clips) {
    if (clip.mic === "btm" && part.inst === "snare" && !part.k.wires) continue;
    const node = c.createBufferSource();
    const envelope = c.createGain();
    const rate = drum ? 2 ** (part.k.pitch / 12) :
      2 ** ((midi - (clip.root ?? midi) + (clip.tune || 0) / 100) / 12);
    node.buffer = clip.buffer;
    node.playbackRate.value = rate;
    node.connect(envelope);
    envelope.connect(bus.i);
    const start = Math.max(c.currentTime, time - clip.onset / rate);
    const level = clip.gain * velocity * (clip.mic === "oh" ? 0.35 : clips.length > 1 ? 0.72 : 1);
    envelope.gain.setValueAtTime(0, start);
    envelope.gain.linearRampToValueAtTime(level, start + 0.004);
    if (!drum && clip.loop_end > clip.loop_start) {
      node.loop = true;
      node.loopStart = clip.loop_start;
      node.loopEnd = clip.loop_end;
    }
    node.start(start);
    if ((!drum && clip.stroke !== "short") || clip.id !== undefined) {
      const release = Math.max(start + 0.045, time + length);
      envelope.gain.setTargetAtTime(0, release, 0.045);
      node.stop(release + 0.28);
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

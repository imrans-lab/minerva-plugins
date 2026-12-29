const el = id => document.getElementById(id);
const pathIds = paths.map(path => path.id);
const svgNamespace = "http://www.w3.org/2000/svg";
const laneOrder = ["phys", "cpa", "sales", "vid", "nurse", "biz", "city", "elec"];
const milestoneHeights = [160, 260];
const dollars = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD", maximumFractionDigits: 0 });
const bridge = window.minerva;
let snapshot;
let scenario;
let scenarioCode;
let selectedPath = "elec";
let writing = false;

function say(text) {
  el("status").textContent = text;
}

function useSnapshot(current) {
  if (current.document_id === snapshot?.document_id) {
    if (current.version < snapshot.version) return;
  } else {
    scenarioCode = crypto.getRandomValues(new Uint32Array(1))[0].toString(36).padStart(7, "0").slice(-6);
  }
  snapshot = current;
  try {
    scenario = readScenario(current.text, pathIds);
    el("workspace").hidden = false;
    el("undo").disabled = false;
    say("");
    render();
    document.dispatchEvent(new Event("pathfinder-scenario-change"));
  } catch (error) {
    scenario = null;
    el("workspace").hidden = true;
    el("undo").disabled = true;
    say("This file is not a complete Pathfinder scenario.");
  }
}

async function edit(update, expectedVersion = snapshot?.version) {
  if (!scenario) return false;
  if (writing) {
    say("An edit is still saving. Try again in a moment.");
    return false;
  }
  if (snapshot.version !== expectedVersion) {
    say("The scenario changed. Try your edit again.");
    return false;
  }
  writing = true;
  try {
    const next = structuredClone(scenario);
    update(next);
    if (JSON.stringify(next) === JSON.stringify(scenario)) return true;
    await bridge.document.replace(JSON.stringify(next, null, 2) + "\n", expectedVersion);
    useSnapshot(await bridge.document.snapshot());
    return true;
  } catch (error) {
    try {
      useSnapshot(await bridge.document.snapshot());
    } catch {
      scenario = null;
    }
    say(error.code === "version_conflict" ? "The scenario changed. Try your edit again." : error.message);
    return false;
  } finally {
    writing = false;
  }
}

function svg(tag, attributes) {
  const node = document.createElementNS(svgNamespace, tag);
  for (const [key, value] of Object.entries(attributes)) node.setAttribute(key, value);
  return node;
}

function initialize() {
  el("thread-lines").replaceChildren(...paths.map((path, index) => {
    const start = 54 + 48 * index;
    const end = 54 + 48 * laneOrder.indexOf(path.id);
    const curve = `M220 20 C220 67 ${start} 55 ${start} 106 S${end} 185 ${end} ${milestoneHeights[1]}`;
    const group = svg("g", { class: "thread", "data-thread": path.id });
    group.append(svg("path", { d: curve, class: "trace-halo" }),
      svg("path", { d: curve, class: "trace", stroke: path.color }),
      svg("path", { d: curve, class: "hit" }));
    group.addEventListener("click", () => select(path.id));
    return group;
  }));
  el("thread-labels").replaceChildren(...laneOrder.map((id, index) => {
    const label = svg("text", { x: 54 + 48 * index, y: 278, transform: `rotate(55 ${54 + 48 * index} 278)` });
    label.textContent = paths.find(path => path.id === id).name;
    return label;
  }));
  el("paths").replaceChildren(...paths.map(path => {
    const button = document.createElement("button");
    button.type = "button";
    button.id = `pick-${path.id}`;
    const swatch = document.createElement("i");
    swatch.style.backgroundColor = path.color;
    const title = document.createElement("span");
    title.textContent = path.name;
    button.append(swatch, title, document.createElement("small"));
    button.addEventListener("click", () => select(path.id));
    return button;
  }));
  el("abilities").replaceChildren(...Object.entries(abilities).map(([key, label]) => {
    const control = document.createElement("div");
    control.className = "ability";
    control.innerHTML = `<label for="ability-${key}">${label}</label>
      <select id="evidence-${key}" aria-label="Evidence for ${label}"></select>
      <input type="range" min="10" max="95" id="ability-${key}">`;
    const range = control.querySelector("input");
    const evidence = control.querySelector("select");
    evidence.replaceChildren(...evidenceWords.map((word, index) => new Option(word, index)));
    range.addEventListener("change", () => edit(next => { next.ability[key] = range.valueAsNumber; next.example = false; }));
    evidence.addEventListener("change", () => edit(next => { next.evidence[key] = Number(evidence.value); next.example = false; }));
    return control;
  }));
  el("age").addEventListener("change", event => {
    if (event.target.reportValidity()) edit(next => { next.age = event.target.value ? event.target.valueAsNumber : null; });
  });
  el("area").addEventListener("change", event => edit(next => { next.area = event.target.value.trim(); }));
  el("keep-experiment").addEventListener("click", () => edit(next => {
    const path = paths.find(item => item.id === selectedPath);
    next.nextExperiments[path.id] ??= path.experiment;
  }));
  for (const button of el("interest").querySelectorAll("button")) {
    button.addEventListener("click", () => edit(next => { next.interest[selectedPath] = Number(button.dataset.interest); }));
  }
  el("undo").addEventListener("click", async () => {
    if (!scenario || writing) return;
    try {
      await bridge.pluginIPC("minerva.document.history", { redo: false });
      useSnapshot(await bridge.document.snapshot());
    } catch (error) {
      say(error.message);
    }
  });
}

function select(id) {
  if (!scenario) return;
  selectedPath = id;
  render();
  renderSuggestions();
  if (matchMedia("(max-width: 719px)").matches) el("selected-name").focus();
}

function renderWhatIfs() {
  const focused = el("what-ifs").contains(document.activeElement) ? document.activeElement.dataset.choice : null;
  const chips = Object.entries(whatIfs).map(([id, preset]) =>
    scenario.whatIfs.find(entry => entry.id === id) ?? { id, active: false, ...preset });
  chips.push(...scenario.whatIfs.filter(entry => !Object.hasOwn(whatIfs, entry.id)));
  el("what-ifs").replaceChildren(...chips.map(entry => {
    const button = document.createElement("button");
    button.type = "button";
    button.dataset.choice = entry.id;
    button.textContent = entry.label;
    button.setAttribute("aria-pressed", entry.active);
    button.addEventListener("click", () => edit(next => setWhatIf(next, { ...entry, active: !entry.active })));
    return button;
  }));
  if (focused) [...el("what-ifs").children].find(node => node.dataset.choice === focused)?.focus();
  const moved = movements(paths, scenario);
  const name = entry => entry.path.name;
  const up = moved.filter(entry => entry.change > 0).map(name);
  const down = moved.filter(entry => entry.change < 0).map(name);
  el("movement").textContent = [
    up.length ? `Closer fit: ${up.join(", ")}.` : "",
    down.length ? `Less close: ${down.join(", ")}.` : "",
  ].filter(Boolean).join(" ") || "No major change.";
}

function renderWage(path) {
  const wage = officialWage(path);
  const container = el("wages");
  if (!wage) {
    container.textContent = "No official wage figure.";
    return;
  }
  container.innerHTML = "<h3></h3><dl></dl><p class='muted source'></p>";
  container.querySelector("h3").textContent = `What US ${wage.occupation} earn per year`;
  const list = container.querySelector("dl");
  for (const band of wage.annual_wages) {
    const row = document.createElement("div");
    row.innerHTML = "<dt></dt><dd></dd>";
    row.querySelector("dt").textContent = band.meaning;
    row.querySelector("dd").textContent = dollars.format(band.dollars_per_year);
    list.append(row);
  }
  container.querySelector(".source").textContent = `${wage.publisher} · ${wage.year} · SOC ${wage.occupationCode}\n${wage.source}`;
}

function xAtHeight(line, height) {
  let start = 0;
  let end = line.getTotalLength();
  for (let step = 0; step < 12; step++) {
    const middle = (start + end) / 2;
    if (line.getPointAtLength(middle).y < height) start = middle;
    else end = middle;
  }
  return line.getPointAtLength(end).x;
}

function render() {
  const active = paths.find(path => path.id === selectedPath);
  for (const path of paths) {
    const selected = path === active;
    const result = score(path, scenario);
    const thread = el("thread-lines").querySelector(`[data-thread="${path.id}"]`);
    thread.dataset.selected = selected;
    const width = 1.5 + result.value * .12;
    const line = thread.querySelector(".trace");
    line.setAttribute("stroke-width", width);
    const uncertain = result.confidence < .5;
    thread.dataset.uncertain = uncertain;
    line.setAttribute("stroke-dasharray", uncertain ? `${width * 1.4} ${width * 1.9}` : "none");
    line.setAttribute("opacity", selected ? "1" : ".65");
    const halo = thread.querySelector(".trace-halo");
    halo.setAttribute("stroke-width", width + 4);
    if (selected) el("milestones").replaceChildren(...milestoneHeights.flatMap((y, index) => {
      const x = xAtHeight(line, y);
      const label = svg("text", { x: x > 270 ? x - 9 : x + 9, y: y - 8, "text-anchor": x > 270 ? "end" : "start" });
      label.textContent = active.stages[index + 1];
      return [svg("circle", { cx: x, cy: y, r: 5, fill: path.color, stroke: "#fbeef4" }), label];
    }));
    const button = el(`pick-${path.id}`);
    button.querySelector("small").textContent = fitWord(result);
    button.setAttribute("aria-pressed", selected);
  }
  renderWhatIfs();
  el("portability-note").hidden = !scenario.whatIfs.some(entry => entry.active && entry.changes.placeChoice);
  el("selected-name").textContent = active.name;
  el("fit").textContent = fitWord(score(active, scenario));
  el("stages").replaceChildren(...active.stages.map(stage => {
    const item = document.createElement("li");
    item.textContent = stage;
    return item;
  }));
  renderWage(active);
  const kept = scenario.nextExperiments[active.id];
  const experiment = kept ?? active.experiment;
  for (const part of ["activity", "cost", "learn"]) el(part).textContent = experiment[part];
  el("keep-experiment").disabled = Boolean(kept);
  el("keep-experiment").textContent = kept ? "My next experiment" : "Make this my next experiment";
  el("interest-feedback").hidden = !kept;
  for (const button of el("interest").querySelectorAll("button")) {
    button.setAttribute("aria-pressed", Number(button.dataset.interest) === scenario.interest[active.id]);
  }
  if (document.activeElement !== el("age")) el("age").value = scenario.age ?? "";
  if (document.activeElement !== el("area")) el("area").value = scenario.area;
  for (const key of Object.keys(abilities)) {
    el(`ability-${key}`).value = scenario.ability[key];
    el(`evidence-${key}`).value = scenario.evidence[key];
  }
}

initialize();
if (bridge) {
  bridge.document.onChanged(useSnapshot);
  bridge.document.snapshot().then(useSnapshot).catch(error => say(error.message));
} else {
  say("Open a Pathfinder scenario in Minerva.");
}

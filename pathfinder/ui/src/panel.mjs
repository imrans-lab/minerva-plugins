const el = id => document.getElementById(id);
const bridge = window.minerva;
const svgNamespace = "http://www.w3.org/2000/svg";
const colors = ["#f4a6d2", "#8bdfc7", "#fac775", "#bfb4ff", "#aaddf2"];
const words = ["Serves this priority poorly", "Serves this priority a little", "Partly serves this priority",
  "Serves this priority well", "Serves this priority very well"];
const dollars = new Intl.NumberFormat("en-US", { style: "currency", currency: "USD", maximumFractionDigits: 0 });
const wageCache = new Map();
const requestedWages = new Set();
let loadingWage = false;
let answerInputs = new Map();
let snapshot;
let scenario;
let scenarioCode;
let legacy = false;
let selectedPath;
let revisedPaths = new Set();

function say(text) { el("status").textContent = text; }

function useSnapshot(current) {
  const sameDocument = current.document_id === snapshot?.document_id;
  if (sameDocument && current.version <= snapshot.version) return;
  const previous = sameDocument ? scenario : null;
  if (!sameDocument) {
    scenarioCode = crypto.getRandomValues(new Uint32Array(1))[0].toString(36).padStart(7, "0").slice(-6);
    selectedPath = undefined;
    answerInputs.clear();
    resetDelivery();
  }
  snapshot = current;
  try {
    ({ scenario, legacy } = readScenario(current.text));
    for (const [code, record] of Object.entries(scenario.wages)) {
      const wage = readWage(code, record);
      if (wage) wageCache.set(code, wage);
    }
    const describePath = (state, id) => JSON.stringify([state.paths.find(path => path.id === id),
      state.ratings.filter(rating => rating.path === id), state.experiments.find(row => row.id === id)]);
    revisedPaths = new Set(previous?.paths.length ? scenario.paths.filter(({ id }) =>
      describePath(previous, id) !== describePath(scenario, id)).map(({ id }) => id) : []);
    say(legacy ? "Example paths from the earlier version are not carried over." : "");
    render(previous);
  } catch (error) {
    scenario = null;
    for (const id of ["analysis", "picture", "undo"]) el(id).hidden = true;
    say(error.message);
  }
}

async function saveScenario(next, revision = snapshot.version) {
  const before = snapshot;
  checkContextSize(next);
  const text = JSON.stringify(withWages(next), null, 2) + "\n";
  const receipt = await bridge.document.replace(text, revision);
  if (snapshot.document_id === before.document_id && snapshot.version < receipt.version)
    useSnapshot({ ...before, text, version: receipt.version });
  return receipt.version;
}

function withWages(next) {
  const wages = Object.fromEntries([...new Set(next.paths.map(path => path.occupationCode))]
    .filter(code => wageCache.has(code)).map(code => [code, wageCache.get(code)]));
  return { ...next, wages };
}

async function editCard(collection, id, field, value) {
  if (!scenario) return;
  const old = scenario[collection].find(row => row.id === id);
  if (!old || old[field] === value) return;
  const rows = scenario[collection].map(row => row.id === id ?
    { ...row, [field]: value, ...(field === "weight" ? { suggested: false, changeReason: undefined } : {}) } : row);
  const edits = [...new Set([...scenario.edits, `${collection}:${id}`])];
  await commitEdit({ ...scenario, [collection]: rows, edits });
}

async function commitEdit(next) {
  try {
    await saveScenario(next);
  } catch (error) {
    if (error.code === "version_conflict") useSnapshot(await bridge.document.snapshot());
    render(scenario);
    say(error.code === "version_conflict" ? "The scenario changed. Try your edit again." : error.message);
  }
}

function editRating(path, priority, value) {
  const id = `${path}:${priority}`;
  const rating = { id, path, priority, value, basis: "judgment", why: "Your rating.", yours: true, personEdit: true };
  return commitEdit({ ...scenario, ratings: [...scenario.ratings.filter(row => row.id !== id), rating] });
}

function element(tag, text = "") {
  const node = document.createElement(tag);
  node.textContent = text;
  return node;
}

function svg(tag, attributes) {
  const node = document.createElementNS(svgNamespace, tag);
  for (const [key, value] of Object.entries(attributes)) node.setAttribute(key, value);
  return node;
}

function select(id) {
  selectedPath = id;
  renderPicture();
  el("selected-name").focus();
}

function draw(paths) {
  const milestones = el("milestones");
  milestones.replaceChildren();
  let selectedLine;
  let selectedColor;
  el("thread-lines").replaceChildren(...paths.map((path, index) => {
    const end = 54 + 332 * (index + .5) / paths.length;
    const curve = `M220 20 C220 67 ${end} 55 ${end} 106 S${end} 185 ${end} 266`;
    const selected = path.id === selectedPath;
    const line = svg("path", { d: curve, class: "trace", stroke: colors[index],
      "stroke-width": path.strength === null ? 2 : 1 + path.strength * 1.8,
      "stroke-dasharray": path.strength === null ? "5 7" : "none", opacity: selected ? 1 : .65 });
    const hit = svg("path", { d: curve, class: "hit" });
    const group = svg("g", { class: "thread" });
    const label = svg("title", {});
    label.textContent = path.name;
    const number = svg("text", { x: end, y: 283, "text-anchor": "middle" });
    number.textContent = index + 1;
    group.append(label, line, hit, number);
    group.addEventListener("click", () => select(path.id));
    if (selected) { selectedLine = line; selectedColor = colors[index]; }
    return group;
  }));
  const stages = paths.find(path => path.id === selectedPath).stages.length;
  const length = selectedLine.getTotalLength();
  for (let step = 1; step <= stages; step++) {
    const { x, y } = selectedLine.getPointAtLength(length * step / stages);
    milestones.append(svg("circle", { cx: x, cy: y, r: 5, fill: selectedColor, stroke: "#fbeef4" }));
  }
  el("paths").replaceChildren(...paths.map((path, index) => {
    const button = element("button");
    button.type = "button";
    button.setAttribute("aria-pressed", path.id === selectedPath);
    const swatch = element("i");
    swatch.style.backgroundColor = colors[index];
    const title = `${index + 1}. ${path.name}${revisedPaths.has(path.id) ? " · Updated" : ""}`;
    button.append(swatch, element("span", title), element("small",
      path.strength === null ? "Not rated yet" : `${path.strength.toFixed(2)} / 5`));
    button.addEventListener("click", () => select(path.id));
    return button;
  }));
}

function sourceLink(url, text) {
  const link = element(httpsLink(url) ? "a" : "span", text);
  if (link.tagName === "A") { link.href = url; link.target = "_blank"; link.rel = "noopener noreferrer"; }
  return link;
}

function renderWage(path) {
  const container = el("wages");
  const code = path.occupationCode;
  const wage = wageCache.get(code);
  container.replaceChildren();
  if (!code) return;
  if (!wage) {
    container.textContent = !wageCache.has(code) ?
      `Looking up national wages for occupation ${code}…` : `Wages for occupation ${code} are not available today.`;
    return;
  }
  const list = element("dl");
  for (const band of wage.annual_wages) {
    const row = element("div");
    const link = sourceLink(band.source, `${band.percentile}th percentile`);
    const label = element("dt");
    label.append(link);
    row.append(label, element("dd", dollars.format(band.dollars_per_year)));
    list.append(row);
  }
  container.append(element("h3", wage.occupation),
    element("p", `${wage.place} · ${wage.year} · Bureau of Labor Statistics · SOC ${code}`), list);
}

async function requestWages() {
  if (loadingWage) return;
  loadingWage = true;
  try {
    let code;
    while ((code = scenario?.paths.map(path => path.occupationCode)
      .find(code => code && !wageCache.has(code) && !requestedWages.has(code)))) {
      requestedWages.add(code);
      try { wageCache.set(code, readWage(code, await bridge.call(toolName("wage"), { occupation_code: code }))); }
      catch { wageCache.set(code, null); }
      const selected = scenario?.paths.find(path => path.id === selectedPath && path.occupationCode === code);
      if (selected) renderWage(selected);
    }
  } finally { loadingWage = false; }
}

function renderPriorities() {
  el("priorities").replaceChildren(...scenario.priorities.map(priority => {
    const label = element("label", priority.name);
    const input = element("select");
    input.setAttribute("aria-label", `Weight for ${priority.name}`);
    for (let value = 1; value <= 5; value++) input.add(new Option(String(value), String(value)));
    input.value = priority.weight;
    input.addEventListener("change", () => editCard("priorities", priority.id, "weight", Number(input.value)));
    label.append(input, element("small", priority.suggested ? "Suggested weight" : "Your weight"));
    if (priority.changeReason) label.append(element("small", `Updated: ${priority.changeReason}`));
    return label;
  }));
}

function renderQuestions() {
  const previous = answerInputs;
  const focused = document.activeElement;
  answerInputs = new Map();
  el("questions-card").hidden = !scenario.questions.length;
  el("questions").replaceChildren(...scenario.questions.map(question => {
    const label = element("label", question.text);
    let input = previous.get(question.id);
    if (input?.dataset.question !== question.text) {
      input = element("textarea");
      input.dataset.question = question.text;
      input.value = question.answer;
      input.maxLength = limits.answer;
      input.addEventListener("change", () => editCard("questions", question.id, "answer", cleanAnswer(input.value)));
    } else if (input.value === input.dataset.savedAnswer) input.value = question.answer;
    input.dataset.savedAnswer = question.answer;
    answerInputs.set(question.id, input);
    label.append(element("small", question.why), input);
    return label;
  }));
  if ([...answerInputs.values()].includes(focused)) focused.focus({ preventScroll: true });
}

function renderPicture() {
  const paths = orderedPaths(scenario);
  el("picture").hidden = !paths.length;
  if (!paths.length) return;
  const active = paths.find(path => path.id === selectedPath) ?? paths[0];
  selectedPath = active.id;
  draw(paths);
  el("selected-name").textContent = active.name;
  el("path-reason").textContent = active.why;
  el("stages").replaceChildren(...active.stages.map(stage => element("li", stage)));
  el("ratings").replaceChildren(...scenario.priorities.map(priority => {
    const rating = scenario.ratings.find(row => row.path === active.id && row.priority === priority.id);
    const card = element("div");
    const select = element("select");
    select.setAttribute("aria-label", `${active.name}: rating for ${priority.name}`);
    select.add(new Option("Not rated yet", ""));
    select.options[0].disabled = true;
    words.forEach((word, i) => select.add(new Option(`${i + 1} · ${word}`, String(i + 1))));
    select.value = rating?.value ?? "";
    select.addEventListener("change", () => editRating(active.id, priority.id, Number(select.value)));
    card.append(element("strong", priority.name), select);
    if (rating?.yours) card.append(element("small", "Your rating"));
    if (rating?.changeReason) card.append(element("p", `Updated: ${rating.changeReason}`));
    if (rating) card.append(element("p", rating.why),
      rating.source ? sourceLink(rating.source.url, `Source · ${rating.source.date}`) : element("small", "Judgment"));
    return card;
  }));
  const experiment = scenario.experiments.find(row => row.id === active.id);
  el("experiment").replaceChildren(...(experiment ? [element("h3", "First experiment"),
    element("p", experiment.activity), element("p", experiment.cost), element("p", experiment.learn),
    element("small", experiment.why)] : []));
  const sources = new Map([
    ...paths.flatMap(path => path.sources),
    ...scenario.ratings.flatMap(row => row.source ? [row.source] : []),
  ].map(source => [source.url, source]));
  el("sources-card").hidden = !sources.size;
  el("sources").replaceChildren(...[...sources.values()].map(({ url, date }) => {
    const row = element("li");
    row.append(sourceLink(url, url), document.createTextNode(` · ${date}`));
    return row;
  }));
  void requestWages();
  renderWage(active);
}

function render(previous) {
  el("analysis").hidden = false;
  el("undo").hidden = snapshot.version === 0 || legacy;
  for (const field of ["background", "goals"])
    if (!previous || el(field).value === previous[field]) el(field).value = scenario[field];
  if (!previous || el("web-search").checked === previous.webSearch) el("web-search").checked = scenario.webSearch;
  el("analyze").textContent = scenario.paths.length ? "Update" : "Start analysis";
  el("chat-name").textContent = scenario.chatName;
  el("chat-name").hidden = !scenario.chatName;
  renderPriorities();
  renderQuestions();
  renderPicture();
}

if (bridge) {
  bridge.document.onChanged(useSnapshot);
  bridge.document.snapshot().then(useSnapshot).catch(error => say(error.message));
  el("undo").addEventListener("click", async () => {
    try {
      await bridge.pluginIPC("minerva.document.history", { redo: false });
      useSnapshot(await bridge.document.snapshot());
    } catch (error) { say(error.message); }
  });
} else say("Open a Pathfinder scenario in Minerva.");

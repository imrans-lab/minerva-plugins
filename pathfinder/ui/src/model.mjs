export const limits = { background: 10000, goals: 3000, answer: 300, context: 7800 };
const wageBudget = 520;
const wageSummaryBudget = 240;
const codePattern = /^\d{2}-\d{4}$/;
const reasonLimit = 240;
const idPattern = /^[a-z][a-z0-9_-]{0,23}$/;

export function newScenario() {
  return { version: 2, background: "", goals: "", webSearch: false, age: null,
    paths: [], priorities: [], ratings: [], questions: [], experiments: [], wages: {}, edits: [],
    chatId: "", chatName: "" };
}

export function readScenario(text) {
  const value = text.trim() ? JSON.parse(text) : null;
  if (!value || value.version === 1) return { scenario: newScenario(), legacy: value?.version === 1 };
  if (value.version !== 2 || !["paths", "priorities", "ratings", "questions", "experiments", "edits"]
    .every(key => Array.isArray(value[key]))) throw new Error("This is not a complete Pathfinder scenario.");
  return { scenario: { ...newScenario(), ...value }, legacy: false };
}

function requireValue(condition, message) {
  if (!condition) throw new Error(message);
}

function textValue(value, max, label) {
  requireValue(typeof value === "string" && value.trim() && value.length <= max,
    `${label} needs text of at most ${max} characters.`);
  return value.trim();
}

function entries(rows, min, max, label, normalize) {
  requireValue(Array.isArray(rows) && rows.length >= min && rows.length <= max,
    `${label} needs between ${min} and ${max} entries.`);
  const result = rows.map(normalize);
  requireValue(new Set(result.map(row => row.id)).size === result.length, `${label} has duplicate IDs.`);
  return result;
}

function idOf(id) {
  requireValue(typeof id === "string" && idPattern.test(id), "Use a short lowercase ID.");
  return id;
}

function scale(value) {
  requireValue(Number.isInteger(value) && value >= 1 && value <= 5, "Use a whole number from 1 to 5.");
  return value;
}

export function httpsLink(value) {
  if (typeof value !== "string" || value.length > 300) return false;
  try {
    const url = new URL(value);
    return url.protocol === "https:" && !url.username && !url.password;
  } catch { return false; }
}

function sourceFor({ url, date }) {
  requireValue(httpsLink(url) && typeof date === "string" && /^\d{4}-\d{2}-\d{2}$/.test(date),
    "A source needs an HTTPS address and a date (YYYY-MM-DD).");
  return { url, date };
}

export function applyTurn(current, change) {
  requireValue(current.paths.length || change.paths, "Send the paths first.");
  const next = { ...current };
  if (change.paths !== undefined) next.paths = entries(change.paths, 3, 5, "Paths", row => {
    const { id, name, stages, occupationCode = "", sources = [], why } = row;
    requireValue(typeof occupationCode === "string" && (!occupationCode || codePattern.test(occupationCode)),
      "Use an official occupation code in NN-NNNN format.");
    requireValue(Array.isArray(stages) && stages.length >= 1 && stages.length <= 5, "A path needs one to five stages.");
    requireValue(Array.isArray(sources) && sources.length <= 5, "Use at most five sources per path.");
    return { id: idOf(id), name: textValue(name, 40, "Path name"), occupationCode,
      stages: stages.map(stage => textValue(stage, 40, "Stage")), sources: sources.map(sourceFor),
      why: textValue(why, reasonLimit, "Path reason") };
  });
  if (change.priorities !== undefined) next.priorities = entries(change.priorities, 2, 6, "Priorities", row => {
    const { id, name, weight, why, changeReason } = row;
    const old = current.priorities.find(priority => priority.id === id);
    const personalChange = old?.suggested === false && old.weight !== weight;
    if (personalChange) requireValue(changeReason, "Explain why you are changing the person's weight.");
    return { id: idOf(id), name: textValue(name, 40, "Priority"), weight: scale(weight),
      suggested: old?.weight !== weight || old.suggested, why: textValue(why, reasonLimit, "Priority reason"),
      ...(personalChange ? { changeReason: textValue(changeReason, reasonLimit, "Weight change reason") } :
        old?.weight === weight && old.changeReason ? { changeReason: old.changeReason } : {}) };
  });
  if (change.questions !== undefined) next.questions = entries(change.questions, 0, 3, "Questions", row => {
    const { id, text, why } = row;
    const question = textValue(text, 160, "Question");
    const old = current.questions.find(item => item.id === id && item.text === question);
    return { id: idOf(id), text: question, answer: old?.answer ?? "", why: textValue(why, reasonLimit, "Question reason") };
  });
  const paths = new Set(next.paths.map(path => path.id));
  const priorities = new Set(next.priorities.map(priority => priority.id));
  const ratings = new Map(current.ratings.filter(row => paths.has(row.path) && priorities.has(row.priority))
    .map(row => [row.id, row]));
  const experiments = new Map(current.experiments.filter(row => paths.has(row.id)).map(row => [row.id, row]));
  if (change.ratings !== undefined) for (const row of entries(change.ratings, 0, 30, "Ratings", row => {
    const { path, priority, value, basis, why, source, changeReason } = row;
    requireValue(paths.has(path) && priorities.has(priority), "A rating must name a current path and priority.");
    requireValue((basis === "source" && source) || (basis === "judgment" && !source),
      "Use judgment or cite the dated source for the rating.");
    const id = `${path}:${priority}`;
    const previous = ratings.get(id);
    if (previous?.yours) {
      if (previous.value === value) return previous;
      requireValue(changeReason, "Explain why you are changing the person's rating.");
    }
    return { id, path, priority, value: scale(value), basis,
      ...(previous?.yours ? { changeReason: textValue(changeReason, reasonLimit, "Rating change reason") } : {}),
      why: textValue(why, reasonLimit, "Rating reason"), ...(source ? { source: sourceFor(source) } : {}) };
  })) ratings.set(row.id, row);
  if (change.experiments !== undefined) for (const row of entries(change.experiments, 0, 5, "Experiments", row => {
    requireValue(paths.has(row.path), "An experiment must name a current path.");
    return { id: row.path, activity: textValue(row.activity, reasonLimit, "Activity"),
      cost: textValue(row.cost, reasonLimit, "Cost"), learn: textValue(row.learn, reasonLimit, "What you can learn"),
      why: textValue(row.why, reasonLimit, "Experiment reason") };
  })) experiments.set(row.id, row);
  next.ratings = [...ratings.values()];
  next.experiments = [...experiments.values()];
  if (change.age !== undefined) {
    requireValue(change.age === null || (Number.isInteger(change.age) && change.age >= 0 && change.age <= 125),
      "Use a known age in whole years, or leave it unknown.");
    next.age = change.age;
  }
  requireValue(JSON.stringify(next) !== JSON.stringify(current), "The write contains no changes.");
  next.edits = next.edits.filter(key => next.priorities.some(row => key === `priorities:${row.id}`) ||
    next.questions.some(row => key === `questions:${row.id}`));
  return next;
}

export function orderedPaths(scenario) {
  const totalWeight = scenario.priorities.reduce((sum, priority) => sum + priority.weight, 0);
  return scenario.paths.map(path => {
    const ratings = new Map(scenario.ratings.filter(row => row.path === path.id).map(row => [row.priority, row.value]));
    const complete = totalWeight && scenario.priorities.every(priority => ratings.has(priority.id));
    const weighted = complete ? scenario.priorities.reduce((sum, { id, weight }) => sum + weight * ratings.get(id), 0) : null;
    return { ...path, strength: weighted === null ? null : weighted / totalWeight };
  }).sort((a, b) => (b.strength ?? -1) - (a.strength ?? -1));
}

export function wageForPath(scenario, path) {
  const wage = scenario.wages?.[path.occupationCode];
  return wage?.occupation_code === path.occupationCode ? wage : null;
}

function compactWage(wage, detailed) {
  if (!wage) return null;
  return { job: wage.occupation, place: wage.place, year: wage.year,
    annual: wage.annual_wages.map(({ percentile, dollars_per_year, source }) =>
      detailed ? [percentile, dollars_per_year, source] : [percentile, dollars_per_year]) };
}

export function cleanAnswer(answer) {
  return answer.slice(0, limits.answer).toWellFormed().replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, " ");
}

export function readWage(code, record) {
  if (record?.occupation_code !== code || !codePattern.test(code) ||
    typeof record.occupation !== "string" || !record.occupation.trim() ||
    typeof record.place !== "string" || !record.place.trim() || !Number.isInteger(record.year) || record.year < 1 ||
    !Array.isArray(record.annual_wages) || record.annual_wages.length !== 3 ||
    ![25, 50, 75].every((percentile, i) => {
      const row = record.annual_wages[i];
      return row?.percentile === percentile && Number.isSafeInteger(row.dollars_per_year) &&
        row.dollars_per_year > 0 && httpsLink(row.source);
    })) return null;
  const { occupation, occupation_code, place, year, annual_wages } = record;
  const wage = { occupation, occupation_code, place, year, annual_wages: annual_wages.map(
    ({ percentile, dollars_per_year, source }) => ({ percentile, dollars_per_year, source })) };
  return JSON.stringify(compactWage(wage, true)).length <= wageBudget &&
    JSON.stringify(compactWage(wage, false)).length <= wageSummaryBudget ? wage : null;
}

export function contextFor(scenario, pathId, reserve = false) {
  const wage = path => reserve && path.occupationCode ? "x".repeat(pathId ? wageBudget : wageSummaryBudget) :
    compactWage(wageForPath(scenario, path), Boolean(pathId));
  const paths = orderedPaths(scenario);
  if (pathId) {
    const path = paths.find(row => row.id === pathId);
    requireValue(path, "That path no longer exists. Read the current picture.");
    const experiment = scenario.experiments.find(row => row.id === pathId);
    return { path: { ...path, wage: wage(path),
      rating_columns: ["priority", "rating", "basis", "reason", "source", "your_rating", "change_reason"],
      ratings: scenario.ratings.filter(row => row.path === pathId)
        .map(({ priority, value, basis, why, source, yours, changeReason }) =>
          [priority, value, basis, why, source, Boolean(yours), changeReason]),
      experiment: experiment ? { activity: experiment.activity, cost: experiment.cost,
        learn: experiment.learn, why: experiment.why } : null } };
  }
  return { age: scenario.age ?? "unknown",
    paths: paths.map(({ why, sources, ...path }) => ({ ...path, wage: wage(path) })),
    priorities: scenario.priorities.map(({ why, changeReason, ...priority }) => priority),
    rating_columns: ["rating", "basis", "your_rating", "changed_by_you"],
    ratings_by_path_then_priority: paths.map(path => scenario.priorities.map(priority => {
      const rating = scenario.ratings.find(row => row.path === path.id && row.priority === priority.id);
      return rating ? [rating.value, rating.basis, Boolean(rating.yours), Boolean(rating.personEdit)] : null;
    })),
    questions: scenario.questions.map(({ id, text, answer }) =>
      ({ id, text, answer: reserve ? "x".repeat(limits.answer) : cleanAnswer(answer)
        .replace(/["\\\t\r\n]/g, char => char === '"' ? "’" : char === "\\" ? "∖" : " ") })),
    changed_by_you: reserve ? ["priorities", "questions"].flatMap(collection =>
      scenario[collection].map(row => `${collection}:${row.id}`)) : scenario.edits };
}

export function checkContextSize(scenario) {
  for (const id of [undefined, ...scenario.paths.map(path => path.id)]) {
    const response = { scenario_code: "000000", revision: Number.MAX_SAFE_INTEGER, ...contextFor(scenario, id, true) };
    requireValue(JSON.stringify(response).length <= limits.context, contextSizeError(id));
  }
}

export function contextSizeError(pathId) {
  return pathId ? `Path ${pathId} is too long in the full path reply. Shorten its reasons or sources.` :
    "The picture summary is too long. Shorten path names, stages, priorities or questions.";
}

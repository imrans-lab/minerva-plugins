export const abilities = {
  think: "Learning and problem solving",
  finish: "Following through",
  people: "Winning people over",
  start: "Starting things alone",
  calm: "Staying steady under stress",
};

export const evidenceWords = ["A guess", "Some evidence", "Seen in real work"];
const evidenceWeights = [.3, .55, .75];

export const whatIfs = {
  pay: { label: "My family pays for college", changes: { familyPays: true } },
  nodebt: { label: "I refuse debt", changes: { debt: 46 } },
  desk: { label: "I hate desk work", changes: { desk: 32 } },
  move: { label: "I move to Chicago", changes: { place: "Chicago" } },
  safe: { label: "I want it steady", changes: { risk: 34 } },
  big: { label: "I want a shot at something huge", changes: { upside: 30 } },
  help: { label: "A friend covers my weak spots", changes: { partnerCovers: true } },
};

const defaults = { debt: 15, risk: 10, upside: 7, desk: 0, familyPays: false, partnerCovers: false, place: "" };
const weightLimits = { debt: 46, risk: 34, upside: 30, desk: 32 };

export function validateChanges(changes) {
  if (!changes || typeof changes !== "object" || Array.isArray(changes) || !Object.keys(changes).length) {
    return { error: "A what-if needs at least one change." };
  }
  for (const [name, value] of Object.entries(changes)) {
    if (Object.hasOwn(weightLimits, name)) {
      if (Number.isInteger(value) && value >= 0 && value <= weightLimits[name]) continue;
      return { error: `${name} must be a whole number from 0 to ${weightLimits[name]}.` };
    }
    if (name === "familyPays" || name === "partnerCovers") {
      if (typeof value === "boolean") continue;
      return { error: `${name} must be on or off.` };
    }
    if (name === "place" && typeof value === "string" && value.length <= 80) continue;
    return { error: `${name} is outside the allowed what-if changes.` };
  }
  return { changes: { ...changes } };
}

export function newScenario() {
  return {
    version: 1,
    age: 17,
    area: "",
    ability: { think: 66, finish: 58, people: 52, start: 50, calm: 60 },
    evidence: { think: 2, finish: 1, people: 0, start: 0, calm: 0 },
    whatIfs: [],
    rejected: [],
    selected: "elec",
    interest: {},
    nextExperiments: {},
    chatId: "",
    chatName: "",
  };
}

export function readScenario(text, pathIds) {
  if (!text.trim() || text.trim() === "{}") return newScenario();
  const record = JSON.parse(text);
  if (!record || record.version !== 1) throw new Error("This scenario has an unsupported format.");
  const safeMap = (candidate, keys, valid) => Object.fromEntries(
    Object.entries(candidate ?? {}).filter(([key, value]) => keys.includes(key) && valid(value)),
  );
  const scenario = newScenario();
  const abilityKeys = Object.keys(abilities);
  Object.assign(scenario.ability, safeMap(record.ability, abilityKeys,
    value => Number.isInteger(value) && value >= 10 && value <= 95));
  Object.assign(scenario.evidence, safeMap(record.evidence, abilityKeys,
    value => Number.isInteger(value) && value >= 0 && value <= 2));
  if (Number.isInteger(record.age) && record.age >= 13 && record.age <= 99) scenario.age = record.age;
  if (typeof record.area === "string") scenario.area = record.area.slice(0, 80);
  if (pathIds.includes(record.selected)) scenario.selected = record.selected;
  if (typeof record.chatId === "string" && /^[a-zA-Z0-9-]{1,96}$/.test(record.chatId)) scenario.chatId = record.chatId;
  if (typeof record.chatName === "string" && record.chatName.startsWith("Pathfinder · ")) scenario.chatName = record.chatName;
  if (Array.isArray(record.whatIfs)) scenario.whatIfs = record.whatIfs.filter(validWhatIf);
  if (Array.isArray(record.rejected)) scenario.rejected = record.rejected.filter(validWhatIf);
  scenario.interest = safeMap(record.interest, pathIds, value => [-1, 0, 1].includes(value));
  scenario.nextExperiments = safeMap(record.nextExperiments, pathIds, validExperiment);
  return scenario;
}

function validWhatIf(entry) {
  return entry && typeof entry.id === "string" && typeof entry.label === "string" &&
    typeof entry.active === "boolean" && !validateChanges(entry.changes).error;
}

export function validExperiment(experiment) {
  return experiment && ["activity", "cost", "learn"].every(key =>
    typeof experiment[key] === "string" && experiment[key].trim() && experiment[key].length <= 240);
}

export function score(path, scenario, includeWhatIfs = true) {
  const weights = { ...defaults };
  if (includeWhatIfs) {
    for (const entry of scenario.whatIfs) if (entry.active) Object.assign(weights, entry.changes);
  }
  let value = 78;
  let evidence = 0;
  const needs = Object.entries(path.needs);
  for (const [ability, target] of needs) {
    let gap = target - scenario.ability[ability];
    if (weights.partnerCovers && path.partner && gap > 0) gap *= 1 - .8 * path.partner;
    value += gap > 0 ? -.95 * gap : .35 * Math.min(-gap, 20);
    evidence += evidenceWeights[scenario.evidence[ability]];
  }
  value -= path.debt * (weights.familyPays ? 2 : weights.debt);
  value += path.upside * weights.upside - path.risk * weights.risk - path.desk * weights.desk;
  if (weights.place) value += path.place * 11 - 5;
  const tried = Object.hasOwn(scenario.interest, path.id);
  if (tried) value += scenario.interest[path.id] * 13;
  const confidence = Math.min(1, path.known * .5 + evidence / needs.length * .5 + (tried ? .22 : 0));
  return { value: Math.min(97, Math.max(6, Math.round(value))), confidence, tried };
}

export function fitWord({ value, tried }) {
  if (!tried) return "Not tested";
  if (value >= 66) return "Looks promising";
  if (value >= 48) return "Possible";
  return "Poor fit so far";
}

export function movements(paths, scenario) {
  return paths.map(path => ({
    path,
    change: score(path, scenario).value - score(path, scenario, false).value,
  })).filter(entry => Math.abs(entry.change) >= 4)
    .sort((left, right) => Math.abs(right.change) - Math.abs(left.change));
}

export function officialWage({ wage }) {
  if (!wage || typeof wage.occupation !== "string" || wage.place !== "US national" ||
      !Number.isInteger(wage.year) || !/^https:\/\/api\.bls\.gov\//.test(wage.source)) return null;
  const { low, middle, high } = wage;
  if (![low, middle, high].every(value => Number.isInteger(value) && value > 0) ||
      low > middle || middle > high) return null;
  return wage;
}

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
  pay: { label: "School is paid for", changes: { familyPays: true } },
  nodebt: { label: "I refuse debt", changes: { debt: 46 } },
  desk: { label: "I hate desk work", changes: { desk: 32 } },
  move: { label: "I want to choose where I live", changes: { placeChoice: true } },
  safe: { label: "I want it steady", changes: { risk: 34 } },
  big: { label: "I want a shot at something huge", changes: { upside: 30 } },
  help: { label: "A friend covers my weak spots", changes: { partnerCovers: true } },
};

const defaults = { debt: 15, risk: 10, upside: 7, desk: 0, familyPays: false, partnerCovers: false, placeChoice: false };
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
    if (["familyPays", "partnerCovers", "placeChoice"].includes(name)) {
      if (typeof value === "boolean") continue;
      return { error: `${name} must be on or off.` };
    }
    return { error: `${name} is outside the allowed what-if changes.` };
  }
  return { changes: { ...changes } };
}

export function newScenario() {
  return {
    version: 1,
    example: true,
    age: null,
    area: "",
    ability: { think: 66, finish: 58, people: 52, start: 50, calm: 60 },
    evidence: { think: 2, finish: 1, people: 0, start: 0, calm: 0 },
    whatIfs: [],
    interest: {},
    nextExperiments: {},
    chatId: "",
    chatName: "",
  };
}

export function readScenario(text, pathIds) {
  if (!text.length) return newScenario();
  const record = JSON.parse(text);
  const expected = newScenario();
  const object = value => value && typeof value === "object" && !Array.isArray(value);
  const integer = (value, low, high) => Number.isInteger(value) && value >= low && value <= high;
  const validEntries = (value, keys, valid) => object(value) &&
    Object.entries(value).every(([key, item]) => keys.includes(key) && valid(item));
  const complete = (value, valid) => validEntries(value, Object.keys(abilities), valid) &&
    Object.keys(value).length === Object.keys(abilities).length;
  if (!object(record) || record.version !== 1 || Object.keys(record).length !== Object.keys(expected).length ||
      !Object.keys(expected).every(key => Object.hasOwn(record, key)) ||
      typeof record.example !== "boolean" || (record.age !== null && !integer(record.age, 13, 99)) ||
      typeof record.area !== "string" || record.area.length > 80 ||
      !complete(record.ability, value => integer(value, 10, 95)) ||
      !complete(record.evidence, value => integer(value, 0, 2)) ||
      !validEntries(record.interest, pathIds, value => integer(value, -1, 1)) ||
      !validEntries(record.nextExperiments, pathIds, validExperiment) ||
      typeof record.chatId !== "string" || !/^[a-zA-Z0-9-]{0,96}$/.test(record.chatId) ||
      typeof record.chatName !== "string" || record.chatName.length > 120 ||
      !Array.isArray(record.whatIfs) || !record.whatIfs.every(validWhatIf) ||
      new Set(record.whatIfs.map(entry => entry.id)).size !== record.whatIfs.length) {
    throw new Error("This file is not a complete Pathfinder scenario.");
  }
  return record;
}

export function validWhatIfLabel(label) {
  return typeof label === "string" && label.trim() !== "" && [...label].length <= 240;
}

function validWhatIf(entry) {
  return entry && typeof entry.id === "string" && entry.id.length <= 96 && validWhatIfLabel(entry.label) &&
    typeof entry.active === "boolean" && !validateChanges(entry.changes).error;
}

export function setWhatIf(scenario, entry) {
  const wish = field => field === "familyPays" ? "debt" : field;
  const touched = new Set(Object.keys(entry.changes).map(wish));
  scenario.whatIfs = scenario.whatIfs.filter(item => item.id !== entry.id);
  if (entry.active) {
    for (const item of scenario.whatIfs) {
      if (item.active && Object.keys(item.changes).some(field => touched.has(wish(field)))) item.active = false;
    }
  }
  scenario.whatIfs.push(entry);
}

export function validExperiment(experiment) {
  return experiment && ["activity", "cost", "learn"].every(key =>
    typeof experiment[key] === "string" && experiment[key].trim() && experiment[key].length <= 240);
}

export function scenarioWeights(scenario, includeWhatIfs = true) {
  const weights = { ...defaults };
  if (includeWhatIfs) {
    for (const entry of scenario.whatIfs) if (entry.active) Object.assign(weights, entry.changes);
  }
  if (weights.familyPays) weights.debt = 2;
  return weights;
}

export function score(path, scenario, includeWhatIfs = true) {
  const weights = scenarioWeights(scenario, includeWhatIfs);
  let value = 78;
  let evidence = 0;
  const needs = Object.entries(path.needs);
  for (const [ability, target] of needs) {
    let gap = target - scenario.ability[ability];
    if (weights.partnerCovers && path.partner && gap > 0) gap *= 1 - .8 * path.partner;
    value += gap > 0 ? -.95 * gap : .35 * Math.min(-gap, 20);
    evidence += evidenceWeights[scenario.evidence[ability]];
  }
  value -= path.debt * weights.debt;
  value += path.upside * weights.upside - path.risk * weights.risk - path.desk * weights.desk;
  if (weights.placeChoice) value += 12 * (path.portability - .5);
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
      !Number.isInteger(wage.year) || !/^\d{2}-\d{4}$/.test(wage.occupationCode)) return null;
  const { low, middle, high, verificationSource, ...identity } = wage;
  if (![low, middle, high].every(value => Number.isInteger(value) && value > 0) ||
      low > middle || middle > high) return null;
  const occupation = wage.occupationCode.replace("-", "");
  const group = occupation.slice(0, 2) + "0000";
  const blsProfile = `https://data.bls.gov/oesprofile/?areas=INDUSTRY,STATE,MSA&major_group=${group}&measure=01&occupation=${occupation}&year=${wage.year}`;
  return {
    ...identity,
    source: verificationSource ?? blsProfile,
    publisher: verificationSource ? "Bureau of Labor Statistics via My Next Move" : "Bureau of Labor Statistics",
    annual_wages: [
      { percentile: 25, meaning: "A quarter earn less than", dollars_per_year: low },
      { percentile: 50, meaning: "Half earn less than", dollars_per_year: middle },
      { percentile: 75, meaning: "Three quarters earn less than", dollars_per_year: high },
    ],
  };
}

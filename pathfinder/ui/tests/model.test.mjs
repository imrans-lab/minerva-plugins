import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";
import { runInNewContext } from "node:vm";
import * as model from "../src/model.mjs";
import { paths } from "../src/paths.mjs";

// Supply the document and tool boundaries for the same chat source the panel embeds.
function chatPanel(scenario) {
  function element() {
    return {
      children: [],
      get childElementCount() { return this.children.length; },
      append(...children) { this.children.push(...children); },
      replaceChildren() { this.children = []; },
      addEventListener(type, listener) { this[type] = listener; },
    };
  }
  const elements = new Map(["ask", "chat-status", "proposal"].map(id => [id, element()]));
  const tools = new Map();
  const snapshot = { version: 1 };
  const pathIds = paths.map(path => path.id);
  let savedText = JSON.stringify(scenario);
  const source = readFileSync(new URL("../src/chat.mjs", import.meta.url), "utf8");
  const globals = {
    ...model,
    paths,
    scenario,
    scenarioCode: "sample",
    snapshot,
    crypto: webcrypto,
    structuredClone,
    el: id => elements.get(id),
    document: { createElement: element, addEventListener() {} },
    bridge: { registerPanelTool: (name, handler) => tools.set(name, handler) },
    async edit(update, expectedVersion) {
      assert.equal(expectedVersion, snapshot.version);
      const draft = structuredClone(globals.scenario);
      update(draft);
      savedText = JSON.stringify(draft);
      globals.scenario = model.readScenario(savedText, pathIds);
      snapshot.version++;
      return true;
    },
  };
  runInNewContext(source, globals);
  const proposal = elements.get("proposal");
  const descendants = node => node.children.flatMap(child => [child, ...descendants(child)]);
  return {
    context: () => tools.get("minerva_pathfinder_context")({ scenario_code: "sample", revision: snapshot.version }),
    propose: changes => tools.get("minerva_pathfinder_propose_changes")({
      scenario_code: "sample", revision: snapshot.version, understanding: "Debt is a deal-breaker", changes,
    }),
    get scenario() { return globals.scenario; },
    get savedText() { return savedText; },
    get cardVisible() { return !proposal.hidden && proposal.childElementCount > 0; },
    confirm: () => descendants(proposal).find(node => node.textContent === "Yes, show me").click(),
  };
}

test("a typed debt what-if only changes the picture once confirmed, and can be switched off after reopening", async () => {
  const scenario = model.newScenario();
  const panel = chatPanel(scenario);
  const picture = current => paths.map(path => model.score(path, current));
  const initialPicture = picture(scenario);
  const initialContents = JSON.stringify(scenario);

  assert.ok(panel.propose({ debt: 46, unknown: true }).error);
  assert.ok(panel.propose({ debt: 46, risk: 35 }).error);
  assert.equal(panel.cardVisible, false);
  assert.equal(JSON.stringify(panel.scenario), initialContents);
  assert.equal(panel.savedText, initialContents);

  assert.ok(panel.propose({ debt: 46 }).status);
  assert.equal(panel.cardVisible, true);
  assert.equal(JSON.stringify(panel.scenario), initialContents);
  assert.equal(panel.savedText, initialContents);
  assert.deepEqual(picture(panel.scenario), initialPicture);
  await panel.confirm();
  assert.equal(panel.cardVisible, false);

  const preset = model.newScenario();
  model.setWhatIf(preset, { id: "nodebt", active: true, ...model.whatIfs.nodebt });
  assert.notDeepEqual(picture(preset), initialPicture);
  assert.deepEqual(picture(panel.scenario), picture(preset));
  const moved = model.movements(paths, panel.scenario).map(({ path }) => path.id);
  assert.ok(moved.length > 0);
  assert.ok(!moved.includes("elec"));

  const reopened = model.readScenario(panel.savedText, paths.map(path => path.id));
  assert.deepEqual(reopened.whatIfs, panel.scenario.whatIfs);
  assert.deepEqual(picture(reopened), picture(preset));
  const [entry] = reopened.whatIfs;
  model.setWhatIf(reopened, { ...entry, active: false });
  assert.deepEqual(model.movements(paths, reopened), []);
  assert.deepEqual(picture(reopened), initialPicture);
});

test("unexplored paths stay untested and only dated official wages enter the picture", () => {
  const scenario = model.newScenario();
  const unexplored = paths.find(path => path.id === "biz");
  for (const ability of Object.keys(unexplored.needs)) scenario.ability[ability] = 10;
  const panel = chatPanel(scenario);
  const pathFromContext = id => panel.context().paths.find(path => path.id === id);

  assert.ok(model.score(unexplored, scenario).value < 48);
  assert.equal(pathFromContext("biz").fit, "Not tested");
  scenario.interest.biz = 0;
  assert.equal(pathFromContext("biz").fit, "Poor fit so far");

  const electrician = pathFromContext("elec").official_wage;
  assert.equal(electrician.occupation, "electricians");
  assert.equal(electrician.place, "US national");
  assert.equal(electrician.year, 2025);
  assert.equal(electrician.publisher, "Bureau of Labor Statistics");
  assert.equal(electrician.source,
    "https://data.bls.gov/oesprofile/?areas=INDUSTRY,STATE,MSA&major_group=470000&measure=01&occupation=472111&year=2025");
  assert.deepEqual(electrician.annual_wages.map(({ percentile, dollars_per_year }) => [percentile, dollars_per_year]),
    [[25, 49430], [50, 63190], [75, 83940]]);

  const officialWages = () => Object.fromEntries(panel.context().paths.map(({ id, official_wage }) => [id, official_wage]));
  const before = structuredClone(officialWages());
  assert.ok(panel.propose({ wage: 95000 }).error);
  assert.deepEqual(officialWages(), before);
  assert.equal(pathFromContext("biz").official_wage, null);
});

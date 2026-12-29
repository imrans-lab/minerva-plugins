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
  const source = readFileSync(new URL("../src/chat.mjs", import.meta.url), "utf8");
  runInNewContext(source, {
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
      update(scenario);
      snapshot.version++;
      return true;
    },
  });
  const proposal = elements.get("proposal");
  return {
    context: () => tools.get("minerva_pathfinder_context")({ scenario_code: "sample", revision: snapshot.version }),
    propose: changes => tools.get("minerva_pathfinder_propose_changes")({
      scenario_code: "sample", revision: snapshot.version, understanding: "Debt is a deal-breaker", changes,
    }),
    get cardVisible() { return !proposal.hidden && proposal.childElementCount > 0; },
    confirm: () => proposal.children.at(-1).children.find(button => button.textContent === "Yes, show me").click(),
  };
}

test("a typed debt what-if only changes the picture once confirmed, and can be switched off after reopening", async () => {
  const scenario = model.newScenario();
  const panel = chatPanel(scenario);
  const picture = current => paths.map(path => model.score(path, current));
  const initialPicture = picture(scenario);
  const initialContents = JSON.stringify(scenario);

  assert.match(panel.propose({ debt: 46, unknown: true }).error, /outside the allowed/);
  assert.match(panel.propose({ debt: 46, risk: 35 }).error, /whole number/);
  assert.equal(panel.cardVisible, false);
  assert.equal(JSON.stringify(scenario), initialContents);

  assert.match(panel.propose({ debt: 46 }).status, /waiting for their decision/);
  assert.equal(panel.cardVisible, true);
  assert.equal(JSON.stringify(scenario), initialContents);
  assert.deepEqual(picture(scenario), initialPicture);
  await panel.confirm();
  assert.equal(panel.cardVisible, false);

  const preset = model.newScenario();
  model.setWhatIf(preset, { id: "nodebt", active: true, ...model.whatIfs.nodebt });
  assert.notDeepEqual(picture(preset), initialPicture);
  assert.deepEqual(picture(scenario), picture(preset));
  const moved = model.movements(paths, scenario).map(({ path }) => path.id);
  assert.ok(moved.includes("phys"));
  assert.ok(!moved.includes("elec"));

  const saved = JSON.stringify(scenario);
  const reopened = model.readScenario(saved, paths.map(path => path.id));
  assert.equal(JSON.stringify(reopened), saved);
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

  assert.match(panel.propose({ wage: 95000 }).error, /outside the allowed/);
  assert.equal(pathFromContext("biz").official_wage, null);
});

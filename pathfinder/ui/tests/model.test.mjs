import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { runInNewContext } from "node:vm";
import { applyTurn, newScenario, orderedPaths, readScenario, readWage } from "../src/model.mjs";

test("the wage card shows only the lookup result for the selected occupation", () => {
  function node(tag, text = "") {
    return { tagName: tag.toUpperCase(), textContent: text, children: [],
      append(...children) { this.children.push(...children); },
      replaceChildren(...children) { this.textContent = ""; this.children = children; } };
  }
  const wages = node("div");
  const sandbox = { window: {}, document: { getElementById: () => wages, createElement: node } };
  const source = readFileSync(new URL("../src/panel.mjs", import.meta.url), "utf8");
  const lookup = {
    occupation_code: "15-1211", occupation: "Example analyst", place: "US national", year: 2025,
    annual_wages: [
      { percentile: 25, dollars_per_year: 40000, source: "https://example.edu/wages/low" },
      { percentile: 50, dollars_per_year: 60000, source: "https://example.edu/wages/mid" },
      { percentile: 75, dollars_per_year: 80000, source: "https://example.edu/wages/high" },
    ],
  };
  const wage = readWage(lookup.occupation_code, lookup);
  const path = { occupationCode: lookup.occupation_code };
  const ui = runInNewContext(source + "\n({ renderWage, wageCache })", {
    ...sandbox,
    httpsLink: url => new URL(url).protocol === "https:",
  });
  ui.wageCache.set("15-1212", wage);
  ui.renderWage(path);
  assert.deepEqual(wages.children, []);
  assert.match(wages.textContent, /not available today/);
  ui.wageCache.set(lookup.occupation_code, wage);
  ui.renderWage(path);
  const [job, attribution, table] = wages.children;
  assert.equal(job.textContent, lookup.occupation);
  assert.equal(attribution.textContent, "US national · 2025 · Bureau of Labor Statistics · SOC 15-1211");
  assert.deepEqual(table.children.map(({ children: [label, amount] }) =>
    [label.children[0].textContent, amount.textContent, label.children[0].href]), [
    ["25th percentile", "$40,000", lookup.annual_wages[0].source],
    ["50th percentile", "$60,000", lookup.annual_wages[1].source],
    ["75th percentile", "$80,000", lookup.annual_wages[2].source],
  ]);
});

test("two writes change the exact weighted order and Undo restores the state after the first", () => {
  const why = "Example reasoning";
  const paths = ["a", "b", "c"].map(id => ({ id, name: `Path ${id}`, stages: ["Try a course"], why }));
  const priorities = [{ id: "time", name: "Time", weight: 3, why }, { id: "cost", name: "Cost", weight: 1, why }];
  const rating = (path, priority, value) => ({ path, priority, value, basis: "judgment", why });
  const first = applyTurn(newScenario(), { paths, priorities, ratings: [
    rating("a", "time", 5), rating("a", "cost", 1),
    rating("b", "time", 4), rating("b", "cost", 3), rating("c", "time", 1),
  ] });
  const savedFirst = JSON.stringify(first);
  const second = applyTurn(first, { ratings: [rating("b", "time", 5), rating("c", "cost", 5)] });
  const strengths = state => orderedPaths(state).map(({ id, strength }) => [id, strength]);
  assert.deepEqual(strengths(first), [["a", 4], ["b", 3.75], ["c", null]]);
  assert.deepEqual(strengths(second), [["b", 4.5], ["a", 4], ["c", 2]]);
  const restored = readScenario(savedFirst).scenario;
  assert.deepEqual(restored, first);
  assert.equal(JSON.stringify(restored), savedFirst);
});

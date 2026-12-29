const el = id => document.getElementById(id);
const bridge = window.minerva;
let snapshot;
let scenario;
let scenarioCode;
let legacy = false;

function say(text) { el("status").textContent = text; }

function useSnapshot(current) {
  if (current.document_id === snapshot?.document_id && current.version < snapshot.version) return;
  if (current.document_id !== snapshot?.document_id)
    scenarioCode = crypto.getRandomValues(new Uint32Array(1))[0].toString(36).padStart(7, "0").slice(-6);
  snapshot = current;
  try {
    ({ scenario, legacy } = readScenario(current.text));
    el("undo").disabled = false;
    say(legacy ? "Example paths from the earlier version are not carried over." : "");
    render();
  } catch (error) {
    scenario = null;
    el("undo").disabled = true;
    say(error.message);
  }
}

async function saveScenario(next, revision = snapshot.version) {
  const before = snapshot;
  const text = JSON.stringify(next, null, 2) + "\n";
  const receipt = await bridge.document.replace(text, revision);
  if (snapshot.document_id === before.document_id && snapshot.version < receipt.version)
    useSnapshot({ ...before, text, version: receipt.version });
  return receipt.version;
}

function render() {
  el("picture").textContent = orderedPaths(scenario).map(path => path.name).join(", ");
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

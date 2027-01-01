# Council v0.1 — release validation

Two different kinds of evidence live in this document, and they are kept apart
on purpose.

**Deterministic evidence** is what a suite decided: Go tests against the shipped
backend, the page's checks against recorded envelopes, the GDScript suite
against the real host mount. Every model in all of it is a double. A suite
passing says the code does what the code was written to do; it says nothing
about a real provider, a real CEF surface or a real person.

**Live evidence** is what happened when a real model was asked a real question
inside a running Minerva. It costs money, it is not repeatable, and it is the
only thing that can retire the phrase "not yet proven against a real model".

A live smoke is never reported as passing from a fake provider. Section 4 below
records that the live run **did not happen**, and why.

---

## C5 landing review addendum — 2026-09-10

The implementation evidence below is historical. Codex reviewed `332f0d2` in
`minerva-worktrees/council-c5-review` and added these corrections before landing:

- `01a08bb1acf7`: known directives now recognize missing arguments and Unicode
  whitespace through one reader. The regression test failed before the fix:
  tabs/newlines after `/ask` or `/bench`, and bare council-selection directives,
  opened consultations. It now verifies those inputs leave the record unchanged.
- `01a08bb1b2f6`: Help reflects C4's cancellation fix and distinguishes a panel
  closing from backend exit. The skill places `wait_seconds` at envelope level;
  the tool schema now exposes that existing field. Generated pages were rebuilt.
- `01a08bb2ec06` is **resolved by `c1ac9cd`**: the engine announces every commit
  as `council.record_changed` with the document's `project_id` and new revision,
  and the panel that owns that document converges through its own exchange
  before it saves, so a chat turn or an MCP call with no panel in it reaches the
  file the tab writes. Ownership is by document, never by which tab is focused.
  The evidence is the real-host regression
  `_section_10_a_change_with_no_panel_in_it` in `tests/gd/test_council_panel.gd`
  — a round started straight down the tool door with no panel mutation —
  observed at 91/91 at `c1ac9cd` and 106/106 at `1577da0`. README, Help and the
  skill no longer carry the export-and-verify workaround.

Observed after the corrections: `go test -race -count=1 ./...` passed,
`go vet ./...` passed, built-binary stdio smoke passed (initialize, nine tools,
malformed-line recovery, shutdown, JSON-only stdout), page self-test **68/68**,
and `node council/ui/build.mjs --check` passed. Logs are
`/tmp/council-c5-go-final.log` and `/tmp/council-c5-page.html`.

No GDScript changed and its suite was not rerun in this review; **78/78 at C4**
remains its last observed result. No real provider was called. The real-model
scenario and the wrapper text-derivation test remain open. Local integration
landing does not satisfy these release gates.

---

## C6 landing review addendum — 2026-09-10

Codex reviewed `84b879c` in `minerva-worktrees/council-c6-review` and ran the
submitted tree: Go race suite passed and real-host GDScript passed **107/107**.
Review added two corrections before local integration:

- `01a08d0e9dcc`: the engine checks `expected_project_id` under its command lock,
  before reads, mutations or replay. Panel requests pin that identity. Background
  convergence reads without seeding and cannot reload an older panel snapshot
  over another holder. Snapshot reads return their atomic result directly;
  adoption checks identity even at equal revision. A panel remains behind until
  it reaches the announced revision, and queued/in-flight save also warns.
- `01a08d0ea3c6`: `COUNCIL_STABLE_RELEASE` defaults to false. CI still produces
  artifacts and staging prereleases, including on main. Stable publication waits
  for recorded T13 and real-model/desktop acceptance. The workflow's actual tag
  computation is exercised by the release tests.

Final observed checks: Go race suite and vet pass; real-host/backend GDScript
**110/110** (three added race/save assertions), page **68/68**, registry/release
suite **10/10**, generated-page check, and archive verification with the packed
nine-tool binary. Archives from different umasks were byte-identical. No warning
suppressions were added. Tests used an isolated profile and a separate host cache.
Logs: `/tmp/council-c6-go-fixed.log`, `/tmp/council-c6-gd-final.log`,
`/tmp/council-c6-page.html`.

No CI workflow, real model, or staged Minerva install ran during this review.
T13 and `01a08a3957b6` remain open. Save is still a synchronous host hook: results
not yet delivered to a panel cannot be included in its current snapshot, and a
later adoption marks it dirty again. These live timing/close interactions belong
in acceptance; automated synchronization tests are not a substitute for it.

---

## 1. What this build is

| | |
|---|---|
| Plugin | `council/v0.1` @ `b12fc60` (T10b), worktree `minerva-worktrees/council` |
| Plugin version | `manifest.json` `version`, asserted equal to `serverVersion` by the manifest test |
| Minerva checkout | `development` @ `c7ba56a9` |
| Godot | 4.6.2.stable.official.71f334935 |
| Go | go1.26.7 linux/amd64 |
| Node | v24.4.1 |
| Chrome (headless, page checks) | 136.0.7103.59 |
| Date | 2026-09-10 |

---

## 2. Deterministic coverage — commands and counts

Everything in this section was executed. Nothing here is a claim about a run
that was authored and not performed; those are named as such in section 3.

**Every command in this section runs from the plugin worktree root**
— `/home/imran/github/minerva-worktrees/council/`, the directory that holds
`council/`. `$PWD` below is that directory.

### 2.1 Static gates

    (cd council && gofmt -l .)                    # no output
    (cd council && go vet ./...)                  # clean
    (cd council && go build ./...)                # clean
    (cd council && node --check ui/build.mjs)     # clean
    (cd council && node ui/build.mjs --check)     # "ui/panel.html is up to date (12 sources, 146805 bytes)"
    (cd council && node --check <each ui/src/js/**/*.js and ui/tests/*.mjs>)   # clean

`godot --headless --check-only` was **not** run: the owner's Godot editor was
holding the Minerva project throughout, and a command-line launch against that
project kills it. No GDScript was changed in this task, so nothing new needs it.

### 2.2 Go suites — the backend, the engine and the host seam

    (cd council && go test -count=1 ./...)         # 3 packages ok
    (cd council && go test -count=1 -race ./...)   # 3 packages ok
    (cd council && go test -count=1 ./...)  x3     # green three consecutive times

    (cd council && go test -count=1 ./... \
       -coverpkg=./... -coverprofile=/tmp/council-t11.cov \
       && go tool cover -func=/tmp/council-t11.cov | tail -1)

**38 top-level tests; 74 tests and subtests in total.** Both are counted from
`go test -v`, because neither is visible in the ordinary output:

    (cd council && go test -count=1 ./... -v) | grep -cE '^--- PASS'        # 38
    (cd council && go test -count=1 ./... -v) | grep -cE '^[[:space:]]*--- PASS'   # 74

The first grep is anchored at column 0, which is where a top-level result is
printed; a subtest's result is indented, so only the second sees both.

Statement coverage, from the invocation above: **83.9 % before this task,
85.1 % after** (the profile total across all three packages). The per-package line `go test` prints for the
main package alone moved 81.2 % → 82.4 % over the same change; the two figures
count different denominators, so they are quoted together rather than mixed.

The profile total read 85.2 % at the end of T11's own work and 85.1 % here. The
difference is not a regression: the C5 batch folds for T10 and T10b added
production statements to `internal/session/chat.go` and `chat_directives.go`
after T11's tests were written, which moves the denominator. It is recorded
rather than smoothed over, because a coverage figure with no date and no tree
attached is not evidence of anything.

What decides each area, and where:

| Area | Where | The oracle |
|---|---|---|
| Record schema and invariants | `internal/contract/contract_test.go` | the shipped JSON schemas plus `invariants.go`, run over every fixture in `fixtures/` and every counter-example in `fixtures/invalid/` |
| Session identity | `internal/contract/identity_test.go` | duplicate ids across a snapshot |
| Protocol, end to end over stdio | `protocol_smoke_test.go` | a real pipe into the shipped `serve`; replay, stale revision, oversized and malformed lines, shutdown |
| Manifest ↔ backend ↔ install | `manifest_panel_test.go` | `manifest.json` against `newRegistry`, the panel entry against the scene, and the `go_build` output against the `backend.entrypoint` |
| Grounding, capture, export, import | `grounding_protocol_test.go` | sha256 computed in the test, anchor spans compared against the captured text, and a byte sweep of the export for project A's private material |
| A bounded round | `round_protocol_test.go` | the prompts each member was actually sent, the call count, the peak concurrency, and the engine's own labelling of a partial round |
| Council as a chat provider | `chat_provider_test.go` | the host behaviours it names by file and line — registration shape, catalogue shape, provider envelope kinds, and the model actually asked for |
| `/ask` and `/bench` | `chat_directives_test.go` | the system prompt on the wire, which is the only thing that names a member |
| Persistence, migration, recovery | `persistence_protocol_test.go` | a new store with a new loop; every claim made by loading a document and reading back what the engine holds |
| Snapshot budget | `internal/session/snapshot_budget_test.go` | `MaxEnvelopeBytes`, on both sides — a document already over it on arrival, and one that interruption expands over it |
| Chat scope races | `internal/session/chat_scope_test.go`, `review_regression_test.go` | `Export()` equality before and after, so a race that changed the record is visible as a changed document |
| Shipped help, skill and presets | `help_parity_test.go` | every tool, command and directive the help names, resolved against the manifest and the command table |

### 2.3 The page

    google-chrome --headless=new --allow-file-access-from-files \
      --virtual-time-budget=120000 --window-size=1400,900 --dump-dom \
      "file://$PWD/council/ui/tests/selftest.html" | grep -o '<title>[^<]*'

**68/68 checks passed.**

This number moves, so it is quoted with what moved it. T11 opened at **65/66**
— a red, defect D1 in section 5 — and closed at 66/66 once that check was given
an oracle. The C5 batch folds for T10 then added two named checks to the same
suite, and the count stands at **68/68** as measured here. The suite is not
pinned anywhere the way the GD suite is, so a changed total is only meaningful
against the change that caused it.

The page is driven against `ui/tests/recorded.js`, whose envelopes are what the
real backend returned after loading the shipped fixtures. Nothing in it is
hand-written.

`council/docs/t03-live-check.md` says this suite is "45 checks". It is 68. The
number in that document is stale (defect D4).

### 2.4 What was NOT run

- **`council/tests/gd/test_council_panel.gd`** (78 assertions, real host mount,
  real broker, real backend over stdio). The runner launches Godot against the
  Minerva project, which kills a running instance, and the owner's editor was up
  for the whole task. Nothing in this task touched GDScript, so the suite is
  expected to stand at 78/78 — but **expected is not observed**, and the
  orchestrator must run it when Minerva is down:

      council/scripts/run-gd-tests.sh <path-to-minerva-checkout>

  with `council-plugin` built first (`cd council && go build -o council-plugin ./`).

- **The full Minerva suites.** Still overdue, and outside this task.

---

## 3. Coverage changed in this task

### Added

| Test | Gap it closed | Falsified by |
|---|---|---|
| shutdown half of `TestCouncilRegistersBeforeReadingTheModelCatalogueAndWithdrawsOnShutdown` (`chat_provider_test.go`) | `chatProvider.withdraw` had no caller in any test: the orderly stop, which is the "stop the plugin and Council leaves the chooser" promise. What is actually at stake is ordering — a withdraw issued after `serve` returns reaches nobody | deleting the `provider.withdraw()` call from `main.go`'s shutdown arm → "the host saw 0 calls" |
| `source.upsert` section of `TestGroundedMemberLifecycleOverTheProtocol` | `cmdSourceUpsert` had zero coverage. It is the door that stores a caller-built record verbatim, and it is on the page's own command whitelist | the anchor assertion: a quote that appears twice, pinned to the first telling, which any re-derivation moves |
| the two `source.fetch` reads beside it | nothing asserted the documented difference between a fetch with a `source_revision` and one without | the revision-2 capture now sitting on the other occurrence of the same sentence |
| section 9 of `TestBoundedRoundDrivenByAFakeHost`, "a round that outruns its wait" | every other `run.start` in the suite finished inside its wait, so `run.start` could be read as blocking. It is not: it answers within `wait_seconds` and the round continues, which is the whole C3 transport ruling | the call count (3) across the section, which separates "answered early" from "started a second round" |
| `TestABrokerRefusalBecomesAVisibleMemberFailureThatCanBeRetried` (`chat_provider_test.go`) | `codeForBrokerError` had zero coverage. It is the failure a user meets first — no key, no budget, provider not configured — and it must arrive as a named member failure with the host's own words, not as a bad answer | forcing `codeForBrokerError` to return `model_error` → the assertion names `model_unavailable` |
| arrival-side half of `TestLoadReservesInterruptedSnapshotGrowth` | the `len(raw) > MaxEnvelopeBytes` branch of `Store.load`, and with it `countRecords`. The deliverable is the message: two byte counts and what the document holds | asserting on the message rather than on the fact of an error |

The harness gained one knob for this: `providerHost.refuseWith`, which makes
`host.providers.chat` answer with the broker's `{"success": false, error_code,
error_message}` envelope instead of a completion.

### Removed

- **`TestManifestMatchesTheToolRegistry`** (was `protocol_smoke_test.go`) —
  duplicate. It and `TestManifestAdvertisesExactlyTheToolsTheBackendAnswers`
  asserted the same three things (the name set, description parity,
  `input_schema` deep equality) over the same two inputs. Its unique
  assertions — manifest `version` against `serverVersion`, `id` against
  `serverName`, the single `go_build` step's output against
  `backend.entrypoint`, and `executor` — were folded into the surviving test,
  which reports every drift at once (`t.Errorf`) instead of stopping at the
  first (`t.Fatalf`).

### Rewritten

- **"v0.1 offers no invite control anywhere"** (`ui/tests/selftest.html`) had no
  oracle: it scanned `document.body.textContent` for the substring `invite`, and
  the page ships its JavaScript as inline `<script>` elements inside `<body>`,
  so the scan read the *source* and not the interface. It now walks the rendered
  controls under `#panel` and their accessible names. See defect D1.

### Considered and deliberately not added

The panel's **chat handoff** (`wrapper.chat_handoff` in `ui/council_panel.gd`)
and its shared `CouncilRecord.context_text` derivation lacked automated coverage
at the time of this review (D5). The Council GD suite now covers report text,
handoff to the bound chat, and refusal when the session has no chat binding.

---

## 4. The real-model desktop walkthrough

**The live run did not happen. No Council session has been consulted by a real
model. Nothing in this document should be read as evidence that it has.**

### Why

The scenario is driven through Minerva's MCP tools against the owner's running
instance. That instance was not running.

    $ pgrep -x godot
    2414468
    $ ps -p 2414468 -o cmd --no-headers
    /usr/local/bin/godot --path /home/imran/github/Minerva/src --editor

The only Godot process is the **editor** with the Minerva project open. Minerva
the application — the thing that starts plugins, owns chats and serves MCP — was
not launched from it.

    $ ss -ltn | grep 9315
    (no output)
    $ curl -s -m 5 http://localhost:9315/mcp
    (connection refused)

Minerva's MCP HTTP server is part of the running application
(`MinervaMCPHttpServer.gd`, `DEFAULT_PORT = 9315`; `singleton_object.gd:420`).
With no application there is no server, and every `mcp__minerva__*` call fails
with "Unable to connect". The read-only probes the brief asks for first —
`minerva_plugin_list`, `minerva_list_models`, `minerva_plugin_state`,
`minerva_list_chats` — could not be made either, so this task cannot even report
whether Council is installed, which providers are enabled, or which model would
have been used.

The two ways out were both closed by the brief and by the standing rule:
launching Minerva from the command line (`godot --path .../src`) kills the
owner's editor, and running a second Minerva was ruled out. So this thread stops
here and reports, rather than improvising.

### Candidate setup

Use an isolated Minerva build that includes the project save changes and the
option to show a newly created chat. Use a fresh profile and its own Docket.
Install the candidate Council archive through Minerva's installer. Create two
scratch projects with a `council-t11-` prefix.

Run the Linux walkthrough in the live-test container with its test account.
Use GLM-5.3-Flash through TurnRock. For the failed member, configure a second
model entry that points to a closed loopback port. Record the app's exit status,
the system crash list for the run, and why any step could not be performed.

For Windows and macOS, install the matching candidate archive, open a Council
tab, complete one Ask, save, and reopen the project.

### The script, in order

Each line is a claim to confirm or refute. A refuted line is a finding to file.
Record, for every step: the exact tool call, the reply, and — where the step is
visual — a screenshot path. Record the **model identity as the record carries
it**: `contribution.model_id` in the session record, not the name in the
chooser, and not the name that was asked for.

**A. Two councils, two questions**

- [ ] Create project A (`council-t11-a`) and open a Council document in it.
- [ ] Import a shipped preset through `definition.import` with a fresh
      `definition_id`, and build a second council for a different question.
- [ ] Both councils are listed; each names its own purpose.

**B. A member grounded in a note**

- [ ] Create a Minerva note with material of your own.
- [ ] `source.capture` it into one council and give a simulant its grounding.
- [ ] The member pane shows what it represents and its limitations near its
      name, and the source pane shows the excerpt.

**C. Consultation with a real model**

- [ ] Enter council A's question in the Council tab and press **Ask**. Minerva
      opens and selects a new chat for the named council.
- [ ] The chair's synthesis arrives as the assistant message. If a call needs
      another wait, the chat continues waiting on the same round until it
      receives the answer or reaches the chat's wait limit.
- [ ] **Record `model_id` and `usage` from each contribution in the record.**
      A contribution with no `model_id`, or usage of zero, means no real call
      was made and this whole section is void.
- [ ] The project holds one session, bound to that chat.
- [ ] Enable an ordinary text note and submit a second question through **Ask**.
      Record the panel's delivery message and the answer or refusal shown in
      the new chat.

**D. Sources and disagreement**

- [ ] Open the session in the editor. Each member's argument is listed
      separately.
- [ ] A claim labelled `source` follows to the excerpt it cites; claims labelled
      `inference` and `unknown` offer no source link.
- [ ] At a pane about 1,100 px wide or wider, *Compare* two answers side by side.

**E. Follow-ups**

- [ ] From the editor, follow up on one claim. It reaches the member that made
      it and nobody else (check the run's contributions).
- [ ] In the chat, `/ask <member> <question>`. Same rule, from the other side.
- [ ] In the chat, `/bench`. The text equals what the record holds.

**F. Keep a conclusion**

- [ ] Click **Keep as note** on a chair's synthesis and check the new note in
      the project. Reopen the session and verify that **Kept** lists the note
      linked to its source conclusion.

**G. Save, restart, reopen**

- [ ] Ctrl+S. `python3 -m json.tool` on the `.mcouncil` file: `record_kind` is
      `council_project_snapshot`.
- [ ] Save the project, quit Minerva, restart, reopen. The session, its runs and
      its synthesis come back, and nothing gained a "failed" or "interrupted"
      badge.

**H. The definition reused in project B**

- [ ] `definition.export` council A and import it into project B
      (`council-t11-b`).
- [ ] The export carries no session, no chat id and no question from A. Sweep
      the bytes.
- [ ] Submit a question with **Ask** in B. The consultation appears in B's copy,
      and A's saved record is unchanged.

**I. The failure paths**

- [ ] **Missing model** — give a member a `model_hint` the host does not have.
      Refused before a round starts, naming the models that exist.
- [ ] **Source material omitted** — import a definition without full source
      material and consult a member grounded in it. The consultation can
      proceed using the retained excerpts. The member is told that only those
      excerpts were kept.
- [ ] **One failed member** — assign the closed-loopback model entry to one
      member. The round is partial, names the failed seat and offers a retry.
      Answers from the other members are still readable.
- [ ] **Plugin restart** — stop Council mid-round. The chat turn ends with a
      visible error rather than hanging. Start it, reopen: the interrupted run
      reads failed with an explicit retry and spent nothing.
- [ ] **Close and reopen** — close the Council tab mid-round and reopen from the
      same project. Contributions that landed after the tab closed are there.

**J. The panel itself**

- [ ] Narrow (~400 px): one column, opening a member covers the reading column
      and offers Back.
- [ ] Wide (>900 px): the detail column sits beside the reading column.
- [ ] Light and dark: the panel follows the host within half a second without
      reloading the page.
- [ ] Keyboard: Tab reaches every control with a visible ring; Enter on a
      citation opens the source; Escape returns to the same scroll position with
      the citation still focused.
- [ ] Ctrl `+` / `-` / `0` with the panel focused change Council's own text
      size, and the size survives a reopen.

**K. Ordinary chat is untouched**

- [ ] Switch the same chat back to a native provider: it answers normally.
- [ ] A chat that never had Council selected behaves exactly as before.

### Fake-provider coverage of the same ground — a separate thing

Everything in section A–I above has a deterministic counterpart. **Every one
that was executed in this task passed; the GD rows were last observed at the
78-assertion pin and were NOT re-run here** (§2.4), so they are marked as such
rather than counted as evidence from this task. They are listed so nobody has to
guess what is and is not already known:

| Scenario step | Deterministic counterpart |
|---|---|
| C, consultation | `TestCouncilAnswersAsAChatProvider`, `TestBoundedRoundDrivenByAFakeHost` |
| D, sources and disagreement | `TestGroundedMemberLifecycleOverTheProtocol`, page checks |
| E, follow-ups and `/ask` `/bench` | `TestCouncilChatAimsAtOneMemberAndReadsTheBench` |
| F, outcome retained then lost | `TestARetainedNoteThatCannotBeResolvedStaysLinked` |
| G, save / restart / reopen | `persistence_protocol_test.go` (run here); GD sections 2, 7–9 — **GD (not re-run)** |
| H, definition reused in project B | `TestDefinitionExportCarriesNoSessionData` and the export sweep |
| I, missing model | `TestCouncilAnswersAsAChatProvider` §3 |
| I, one failed member | `TestABrokerRefusalBecomesAVisibleMemberFailureThatCanBeRetried` |
| I, plugin restart mid-round | `TestInterruptedRunsAreNotResumed`, `TestSavedMidRunDocumentContinuesWithoutDuplicateCalls` |
| I, close and reopen mid-round | `TestAPanelClosedMidRunRecoversItsContributions` (run here); GD section 9 — **GD (not re-run)** |
| J, narrow / wide / dark / keyboard | `ui/tests/selftest.html` (68 checks) — synthetic events in a headless browser, **not** CefTexture's focus or native activation |

**Every model in that column is a double.** The column is why the code is
believed correct; it is not why it is believed to work.

---

## 5. Defects found in this task

| | What | Where | Filed |
|---|---|---|---|
| D1 | The page self-test's "no invite control" check had no oracle and went red on T10's help copy. It scanned `body.textContent`, which on this page includes every inline `<script>`, so it read the bundle rather than the interface. First run of this task: 65/66. Rewritten against the rendered controls, with a non-empty guard so an unmatched selector cannot pass vacuously; green ever since, and it falsifies on a real invite button (mutation-checked with both a `button` and a `select`) | `ui/tests/selftest.html` | bug `01a08a391d7a` |
| D2 | `schemas/envelope.schema.json` still describes `run.start` as returning "only once the run has reached a resting state", and `run.await` as being "for the second viewer of a run somebody else started". Both were true before the C3 transport ruling and are false now — `manifest.json` and `tools.go` describe the bounded wait correctly. Section 9 of the round test covers the bounded wait. The schema now describes it. | `schemas/envelope.schema.json:34` | bug `01a08a387422` |
| D3 | `Store.AwaitRun` has no caller anywhere. It is an exported wrapper on an `internal/` package, so no consumer outside the module can exist; the two live call sites both use the unexported `awaitRun` | `internal/session/round.go:520` | chore `01a08a38e08a` |
| D4 | `docs/t03-live-check.md` says the page self-test is "45 checks". It is 68 | `docs/t03-live-check.md:370` | chore `01a08a38e08a` |
| D5 | `wrapper.chat_handoff` and `CouncilRecord.context_text` had no automated coverage at this review. The Council GD suite now covers the derivation and handoff | `ui/council_panel.gd:551`, `ui/council_record.gd:266` | work item `01a08a38b553` |
| D6 | The live scenario could not be run at all: no Minerva application, so no MCP. Recorded in section 4 | — | work item `01a08a3957b6` |

None of D2–D5 was fixed here: they are out of T11's scope under file-don't-fix.
D1 was fixed because it is a test with no oracle, which is what this task is for,
and because it was red.

---

## 6. What this build is still not known to do

1. **Answer from a real model.** Section 4. Until it does, no claim about
   latency, cost, answer quality, provider compatibility or the chooser entry
   actually appearing has been tested.
2. **Render and behave in a real CEF surface driven by a person.** The GD suite
   proves the mount and the broker; `council/docs/t03-live-check.md` is the
   human half and is still open, including the populated-fixture persistence,
   note and restart checks (work item `01a083ddd85e`).
3. **Survive its own GD suite at this revision.** Authored, pinned at 78, not
   executed in this task.

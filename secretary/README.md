# Secretary

Secretary shows work from one private Docket desk in a Minerva centre tab.

## Local install

1. Install Secretary and Docket in Minerva's Plugins panel, then start both. For a source install, use this directory's `manifest.json`. The local setup builds the backend with Go.
2. Check **Secretary → Desk file**, which defaults to `~/.local/share/secretary/desk.dct`. Choose a file outside every repository. The preference scope is `plugin:secretary` and the key is `desk_file`.
3. Open the Secretary board. Use **Open desk** for an existing current-format durable project, or **Create desk** to ask Docket to make a new durable project there. Create desk refuses a file that already exists when pressed. Open older desk formats directly in Docket.

Keep the desk open in Docket while using the board. After a restart, Docket may need to be started or reattached in Minerva. An unavailable desk shows an error. The board shows relative ages and puts the exact local times in tooltips.

Ms Water in Secretary 0.4.0 requires a Minerva build with left-view speech and silent display of Assistant replies recovered after reopening a project. Speech uses the `Ms Water` voice in the connected Core voice service’s VoxCPM2 backend. Choose **View → Chats → Assistant** to ask about your desk. Click Ms Water or press Stop to stop playback and read the full answer in her speech bubble. The model selected for her chat receives a limited summary of open work with titles, states, people, next steps and waits. Recognisable paths and IDs are removed. The summary stays out of the saved chat prompt.

## Work records

Create a durable Docket `work_item` on the desk. Set its title, add the tag `secretary:work`, and put one JSON object in its description. The title is the work's name. Use an explicit empty `who` array for work with nobody on it. Put only confirmed assignments in `who`.

```json
{
  "why": "The owner needs a quick way to find unassigned drawing work.",
  "who": ["Design reviewer"],
  "next_step": "Choose between the two drawing layouts.",
  "waiting_for": "A layout choice",
  "needs_owner": true,
  "waiting_since": "2027-01-01T16:00:00Z",
  "looks_finished": false,
  "as_of": "2027-01-01T17:00:00Z",
  "written_by": "Design coordinator",
  "tracker_item": "examples:0123456789ab",
  "on_main": true,
  "installed": false,
  "released": false
}
```

Keep the timestamp and author current when the evidence changes. Use a time with an explicit offset. Leave any unverified release fact out or set it to `null`. The board shows it as **Unknown**. The tracker link points to the original record. The desk does not need a copy of it.

The board sorts each group oldest first. For waiting rows it uses `waiting_since` when present and `as_of` otherwise. Rows needing the owner come first. A row marked as looking finished appears in that group until someone closes it. Work with missing or malformed details is visible under **Incomplete**. Use **Done** to close a row and **Show done → Not done after all** to reopen it. The board keeps the work and assignments in place when the status changes.

Avoid replacing the open desk with a same-name copy during a Done or reopen action. Docket checks item content but cannot check the desk opening atomically.

Keep other programs from moving or replacing the desk file during **Open desk** or **Create desk**. Docket checks file existence separately from opening or creating it.

The desk is shared work context. Entries and replies there carry no approval authority.

## Requests and replies

Create a durable Docket `work_item` tagged `secretary:request` on the same private desk. Its description is one JSON object. Use the full ID of the work item, the session's full ID, and an explicit time zone.

```json
{
  "work_id": "0123456789abcdef0123456789abcdef",
  "question": "Which drawing layout should I keep?",
  "asked_by": "Design reviewer",
  "asked_at": "2027-01-01T16:00:00Z",
  "session": {"source": "Codex", "id": "12345678-1234-4234-8234-123456789abc"}
}
```

An unanswered request appears below its work in **Waiting for you**. Missing work and incomplete requests remain visible. **Save and wake** adds the exact reply as a Docket comment, confirms it on the configured desk, then tries one wake with the request and comment IDs. **Retry wake** reuses the saved comment. If Docket would interpret a literal backslash-n or backslash-t in the draft, Secretary leaves the draft in place and asks you to edit it before saving.

Codex wakes use the configured local app-server and require the exact thread to be loaded. Claude Code wakes work on Linux and macOS and require `"claude_socket"` in the request, taken from the requesting session's `CLAUDE_CODE_MESSAGING_SOCKET` with inbound messages enabled. Secretary checks the connected socket's process ID against the current listing before writing the pointer. Update the socket if the session moves. Minerva terminal requests, and Claude Code requests on Windows, can be answered but not woken: the button reads **Save reply**.

Claude Code holds a wake for your review when its declared permission mode does not match the session's. Turn on **Secretary → My Claude Code sessions bypass permission prompts** if you start Claude Code that way; leave it off for sessions that prompt. The setting covers every session, so with a mix, wakes to the other kind are held.

**Wake sent** means the pointer reached a Claude Code socket or a Codex queue, not that the agent has read it. Claude Code sends no receipt, so **Retry wake** stays and the request remains in **Waiting for you** until the reply is picked up. A Claude Code request without `"claude_socket"` cannot be woken. To mark it **Picked up**, the requesting agent replies to the owner comment in Docket as the exact `asked_by` name, with `Secretary: picked up <source> <full session id>`. Docket comment authors are declared by their callers.

The asking agent closes the request in Docket when it has used the answer or no longer needs it. Closed requests remain in Docket and disappear from the board.

## Running sessions

The board checks Claude Code's active listing, open Minerva terminals and chats, and loaded threads from the configured local Codex app-server. Set **Secretary → Codex server** to the owning server's loopback WebSocket address (`ws://127.0.0.1:42881`), or on Linux and macOS its Unix socket (`unix:///absolute/socket/path`). If the server is unavailable or the thread is unobserved, its state is **Unknown**. Status and activity timestamps appear when the source reports them. Hover over a session to see its full ID and reported folder. The terminal timestamp is its last input.

Codex 0.180.0 reapplies its startup managed residency setting on every handshake. Leave **Codex server** blank to keep the board disconnected.

Select a piece of work, then use **Session links…** to link a session from **Agents with no known work** or to remove a link you chose. **Link as** also confirms the named person on that record. Your selections are private local preferences for that desk and record.

An agent can record its own confirmed link in the optional `sessions` array in the work record:

```json
"sessions": [
  {"source": "Claude Code", "id": "FULL-SESSION-ID", "who": "Design reviewer", "name": "Review drawings", "folder": "/path/to/work"}
]
```

Use the exact ID and a source name of `Claude Code`, `Codex`, `Minerva terminals`, or `Minerva chats`. Supply `who` only for the person identified in the record. Optional `name` and `folder` are the values when linked, so the board can flag a later change when the source reports it.

For a Minerva terminal link, add `instance` as the decimal string of `created_at_ms` from the terminal listing. This identifies the terminal across name changes without reusing its link after a restart. Open terminals and chats do not confirm that a named person is running.

## Board check

Build the candidate before the check. Run `scripts/run-gd-tests.sh --plugin secretary /path/to/isolated/Minerva` in an isolated Linux container with Minerva's native terminal extension and schema helper. Set `SECRETARY_T1_CANDIDATE` to the staged plugin directory with the built `secretary-plugin`, `SECRETARY_T1_DOCKET_DIR` to the installed Docket plugin package, and `SECRETARY_T1_DOCKET_BIN` to the standalone Docket executable in that package. Set `SECRETARY_T1_PROFILE` to the exact, fresh Minerva user-data directory for the run. T1 starts its own Docket on container loopback and creates only synthetic work records there.

Set `SECRETARY_T2_CODEX` to the prebuilt Codex 0.180.0 executable in the same disposable container. T2 starts a local app-server, closes and reopens its own synthetic thread, and checks the queued pointer without contacting an external model.

Run each case with its own fresh Minerva and Docket profile.

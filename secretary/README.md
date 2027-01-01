# Secretary

Secretary shows work from one private Docket desk in a Minerva centre tab.

## Local install

1. Install Secretary and Docket in Minerva's Plugins panel, then start both. For a source install, use this directory's `manifest.json`. The local setup builds the backend with Go.
2. Check **Secretary → Desk file**, which defaults to `~/.local/share/secretary/desk.dct`. Choose a file outside every repository. The preference scope is `plugin:secretary` and the key is `desk_file`.
3. Open the Secretary board. Use **Open desk** for an existing current-format durable project, or **Create desk** to ask Docket to make a new durable project there. Create desk refuses a file that already exists when pressed. Open older desk formats directly in Docket.

Keep the desk open in Docket while using the board. After a restart, Docket may need to be started or reattached in Minerva. An unavailable desk shows an error. The board shows relative ages and puts the exact local times in tooltips.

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

## Running sessions

The board checks Claude Code's active listing, open Minerva terminals and chats, and loaded threads from the configured local Codex app-server. Set **Secretary → Codex server** to the owning server's Unix socket (`unix:///absolute/socket/path`) or loopback WebSocket address. If the server is unavailable or the thread is unobserved, its state is **Unknown**. Status and activity timestamps appear when the source reports them. Hover over a session to see its full ID and reported folder. The terminal timestamp is its last input.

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

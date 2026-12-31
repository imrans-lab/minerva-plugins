# Secretary

Secretary shows work from one private Docket desk in a Minerva centre tab.

## Local install

1. Open the private desk file in standalone Docket. Choose a file outside every repository.
2. Install this directory's `manifest.json` in Minerva's Plugins panel. The local setup uses the repository's Go workspace toolchain to build the backend. Start Secretary once the build completes.
3. Check **Secretary → Desk file**, which defaults to `~/.local/share/secretary/desk.dct`. Change it if you use a different desk, then open the Secretary board panel. For scripting, the preference scope is `plugin:secretary` and the key is `desk_file`.

Keep the desk open in Docket while using the board. After a restart, Docket may need to be started or reattached in Minerva. An unavailable desk shows an error. Secretary never opens a different project in its place.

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

The desk is shared work context. Entries and replies there carry no approval authority.

## Board check

Build the candidate before the check. Run `scripts/run-gd-tests.sh --plugin secretary /path/to/isolated/Minerva` in an isolated Linux container with Minerva's native terminal extension and schema helper. Set `SECRETARY_T1_CANDIDATE` to the staged plugin directory with the built `secretary-plugin`, `SECRETARY_T1_DOCKET_DIR` to the installed Docket plugin package, and `SECRETARY_T1_DOCKET_BIN` to the standalone Docket executable in that package. Set `SECRETARY_T1_PROFILE` to the exact, fresh Minerva user-data directory for the run. T1 starts its own Docket on container loopback and creates only synthetic work records there.

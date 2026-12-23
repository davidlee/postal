# IMP-009: Apply the six agreed rewrites of install.md 'To rallies'

<!-- Backlog item body — context, detail, links. The structured, queried fields
     live in the sister `backlog-NNN.toml`; this prose is free-form and is never
     structurally parsed (the storage rule). -->

Output of SL-008's PHASE-18 trial rally 850a1337: Claude and Codex agreed six rewrites of `docs/install.md` §6 "To rallies"
(and one in "To wakes"). The table is in the PHASE-18 phase sheet's Findings (`.doctrine/state/slice/008/phases/phase-18.md`)
and copied here:

1. "The points above hold, in their order, and this comes with them." → "Do steps 1–6 above, in order. The notes below say
   what those steps involve for this upgrade."
2. "For an installed postal whose last migration is 0005" → "…whose database is at migration 0005" (same for 0002 in "To wakes").
3. "An older broker refuses a database at migration 6 (newer-database)." → "An older broker refuses the migrated database
   (newer-database). To return to it, restore a backup from before migration 6 (section 7, 'Past migration 6'). Mail from
   after that backup is lost."
4. "A running session reads them at its next event; the guard, in a session that started before, works from then on." → "A
   session that is already running reads the new hooks at its next event, and its stop guard works from then on."
5. "…carry the three rally tools, and pi's extension the stop guard … Until then a session has no tool to open, close or show
   a rally." → "The adapters of Claude, Codex and pi carry the three rally tools. pi's extension also carries pi's stop guard
   (Claude and Codex get theirs from the hooks). Until each harness is started again, its session has no tool to open, close
   or show a rally; pi's guard also comes only with the restart."
6. "A referee, if you want one: 'Referees', in step 5." → "A referee is optional. To register one, see 'Referees' in step 5."

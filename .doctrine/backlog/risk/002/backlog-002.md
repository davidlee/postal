# RSK-002: Project ID is a directory basename: unrelated same-named repos share an authority scope

Raised as RV-001 F-6. The user accepted it for now on 2026-12-15: it can be managed around.

**Risk.** zmux derives the project ID from the sanitised basename of the repository's main
directory (zmux DEC-014). Two unrelated repositories with the same basename get the same ID. In
hcom this only meant a shared mailbox directory. In postal the project ID carries authority:
scope checks, discovery and mutual links. A collision would merge two authority domains.

**Managing around it.** Avoid checkouts that share a basename, or rename one.

**Fix when needed.** Make the authority key stable (for example the realpath of the git common
dir, or an ID the launcher issues). Keep the zmux `project` label for display only.

**Related:** RV-001 (F-6), RFC-001, zmux DEC-014.

**2026-12-25.** IMP-012 makes the launcher take the project's name from the shared project
registry where that declares one. This does not close the risk: an undeclared directory still
gets its base name, which can equal a declared name. The fix above is still the fix.

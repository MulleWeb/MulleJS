> **⚠️ MANDATORY: Before executing this task, reread `AGENTS.md` (aka `AI-EXECUTION.md`) in this bundle directory. It contains the authoritative execution protocol.**

## Step 1/3 — Inspect upstream and record the target

Map entry: `MulleWeb/MulleJS` (`mrc` strategy).
Work dir: `/home/src/srcO/MulleWeb/mulle-quickjs`
Upstream: `bellard` = `https://github.com/bellard/mquickjs.git` (ref `bellard/main`)

This step is **read-only** for tracked files. It:

1. adds the `bellard` remote if it is missing,
2. fetches tags/commits from it,
3. prints the commits between the merge-base and the target ref,
4. records the target commit in `/home/src/srcO/MulleWeb/mulle-quickjs/.git/mulle-upgrade-target`.

Nothing is merged yet. If the commit list is empty the dependency is already up to
date, and steps 2 and 3 will be no-ops.

`MulleWeb/mulle-quickjs` is our fork; branch `objective-c` carries the mulle ABI
patches on top of `bellard/main`.


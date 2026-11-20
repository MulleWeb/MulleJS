> **⚠️ MANDATORY: Before executing this task, reread `AGENTS.md` (aka `AI-EXECUTION.md`) in this bundle directory. It contains the authoritative execution protocol.**

## Step 2/3 — Apply the upstream upgrade

Applies the target recorded by step 1 (`/home/src/srcO/MulleWeb/mulle-quickjs/.git/mulle-upgrade-target`) to the working branch
using `APPLY_MODE=rebase`.

- Tracked working-tree changes abort the step (commit/stash first). `ALLOW_DIRTY=1`
  is only for a deliberate override.
- A merge/rebase conflict stops the step with continue/abort instructions. Nothing
  is discarded.

Rebase `objective-c` onto `bellard/main`, replaying the mulle patch commits. The
fork may have uncommitted edits (mquickjs.c/.h/_opcode.h): commit or stash them
before running step 2.


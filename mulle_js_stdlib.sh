#!/bin/sh
#
# Regenerates src/mulle_js_stdlib-private.h from mulle_js_stdlib.c.
#
#   ./mulle_js_stdlib.sh                 # uses $FORK, else a sibling checkout
#   FORK=/path/to/mulle-quickjs ./mulle_js_stdlib.sh
#
# MulleJS's standard library has to be generated rather than hand-written,
# because mquickjs has no runtime API for declaring a class and the two wrapper
# classes the bridge needs are not in the stock library. See mulle_js_stdlib.c.
#
# The result is committed: it changes only when the set of wrapper classes
# changes, and keeping it in the tree means the build needs no code generation
# step. Regenerating is idempotent, so it is safe to run as a freshness check --
# a dirty working tree afterwards means the committed header was stale.
#
set -eu

here=$(cd "$(dirname "$0")" && pwd)
FORK=${FORK:-$(cd "$here/../mulle-quickjs" 2>/dev/null && pwd || true)}

if [ -z "${FORK:-}" ] || [ ! -f "$FORK/mquickjs_build.c" ]; then
    echo "mulle_js_stdlib.sh: set FORK to a mulle-quickjs checkout (no" >&2
    echo "mquickjs_build.c found under FORK=${FORK:-<unset>})" >&2
    exit 1
fi

out="$here/src/mulle_js_stdlib-private.h"
tmp="$out.$$"

# Everything is written through $tmp, so a failure must not leave it behind.
trap 'rm -f "$tmp" "$tmp.bin" "$tmp.withids"' EXIT INT TERM

# The generator is a host program: it emits the library and links no engine.
# -I"$here/src" resolves mulle_js_stdlib_ids-private.h, -I"$FORK" resolves
# mquickjs_build.h and the mqjs_stdlib.c that mulle_js_stdlib.c includes.
cc -O0 -Wall -I"$here/src" -I"$FORK" \
   -o "$tmp.bin" "$here/mulle_js_stdlib.c" "$FORK/mquickjs_build.c"
"$tmp.bin" > "$tmp"

# The generator only knows the *names* of the two wrapper classes, so its output
# refers to MULLE_JS_ID_USERDATA_CLASS and friends without defining them, and it
# leaves JS_CLASS_COUNT to the includer. Prepending the ids header is what makes
# the artifact usable on its own -- otherwise every consumer has to know to
# include it first, in the right order, and gets an inscrutable error about an
# undeclared identifier deep inside the table if it does not.
{
   echo "/* mullejs: class ids and JS_CLASS_COUNT first; the table below refers"
   echo "   to them. Prepended by mulle_js_stdlib.sh -- do not edit. */"
   echo "#include \"mulle_js_stdlib_ids-private.h\""
   echo
   cat "$tmp"
} > "$tmp.withids"
mv "$tmp.withids" "$tmp"
rm -f "$tmp.bin"

# Write only on change, so the timestamp means "the content moved".
if [ -f "$out" ] && cmp -s "$tmp" "$out"; then
    rm -f "$tmp"
    echo "$out is up to date" >&2
else
    mv "$tmp" "$out"
    echo "wrote $out" >&2
fi

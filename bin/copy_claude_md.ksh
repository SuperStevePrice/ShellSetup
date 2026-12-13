#!/usr/bin/env ksh
#-------------------------------------------------------------------------------
# PURPOSE:
#       Copy ~/.claude/CLAUDE.md to a visible folder so Claude Duet's Mac file
#       search (which skips hidden folders) can read it.
#
# USAGE:
#       copy_claude_md.ksh [destination_dir]
#       Default destination: ~/Documents/Claude
#
# NOTES:
#       Copies only when the source is newer or the copy is missing.
#       Logs to ~/logs/copy_claude_md.<timestamp>.log
#-------------------------------------------------------------------------------

SCRIPT=copy_claude_md
TS=$(date +%Y%m%d_%H%M%S)
LOGDIR="$HOME/logs"
mkdir -p "$LOGDIR"
LOGFILE="$LOGDIR/$SCRIPT.$TS.log"

SRC="$HOME/.claude/CLAUDE.md"
DESTDIR="${1:-$HOME/Documents/Claude}"
DEST="$DESTDIR/CLAUDE.md"

run() {
    print "$SCRIPT: started $(date)"
    print "Source:      $SRC"
    print "Destination: $DEST"

    if [[ ! -f "$SRC" ]]; then
        print "ERROR: $SRC not found. Nothing copied."
        return 1
    fi

    mkdir -p "$DESTDIR" || { print "ERROR: cannot create $DESTDIR"; return 1; }

    if [[ -f "$DEST" && ! "$SRC" -nt "$DEST" ]] && cmp -s "$SRC" "$DEST"; then
        print "Copy is already current. Nothing to do."
        return 0
    fi

    if cp -p "$SRC" "$DEST"; then
        print "Copied. $(wc -l < "$DEST" | tr -d ' ') lines, $(wc -c < "$DEST" | tr -d ' ') bytes."
        ls -l "$DEST"
    else
        print "ERROR: copy failed."
        return 1
    fi

    print "$SCRIPT: finished $(date)"
}

run 2>&1 | tee -a "$LOGFILE"
print "See: ~/logs/$SCRIPT.$TS.log"

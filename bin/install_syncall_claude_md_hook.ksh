#!/usr/bin/env ksh
#
# install_syncall_claude_md_hook.ksh
#
# Places two artifacts from ~/Downloads into the SS project source:
#   copy_claude_md.ksh  -> ~/Projects/SS/bin/copy_claude_md.ksh  (new)
#   syncAllProjects.py  -> ~/Projects/SS/bin/syncAllProjects.py  (updated:
#                          calls copy_claude_md after syncing)
#
# The new syncAllProjects.py was built from the Dec 3-4 Tailscale version.
# Before replacing your current file, this script shows you the diff and
# asks y/n, so any edits you made since then aren't lost by surprise.
# Existing files are backed up first.
#
# This script ONLY places artifacts. It does not run setup.ksh and does not
# touch git. After it finishes:
#   1. Test:      ksh ~/Projects/SS/bin/copy_claude_md.ksh
#   2. Deploy:    setup.ksh   (puts copy_claude_md and syncAll into ~/bin)
#   3. Try it:    syncAll     (look for the "CLAUDE.md copy" section at the end)
#   4. Then run your git companion script to commit/push.
#
# Usage: cd ~/Downloads && ksh install_syncall_claude_md_hook.ksh

SCRIPTNAME=${0##*/}
SCRIPTNAME=${SCRIPTNAME%.ksh}
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOGDIR=$HOME/logs
LOGFILE=$LOGDIR/${SCRIPTNAME}.${TIMESTAMP}.log
mkdir -p "$LOGDIR"

DL=$HOME/Downloads
BIN=$HOME/Projects/SS/bin
PY_SRC=$DL/syncAllProjects.py
PY_DEST=$BIN/syncAllProjects.py
KSH_SRC=$DL/copy_claude_md.ksh
KSH_DEST=$BIN/copy_claude_md.ksh

place() {
	src=$1 dest=$2
	if [ -f "$dest" ]; then
		backup="${dest}.bak.${TIMESTAMP}"
		print "Backing up $dest -> $backup"
		cp -p "$dest" "$backup"
	fi
	print "Copying $src -> $dest"
	cp -p "$src" "$dest"
}

run() {
	print "Installing CLAUDE.md copy hook for syncAll"
	print ""

	for f in "$PY_SRC" "$KSH_SRC"; do
		if [ ! -f "$f" ]; then
			print -u2 "Source not found: $f"
			print -u2 "Put syncAllProjects.py and copy_claude_md.ksh in ~/Downloads first."
			return 1
		fi
	done

	if [ ! -d "$BIN" ]; then
		print -u2 "Destination directory missing: $BIN"
		return 1
	fi

	place "$KSH_SRC" "$KSH_DEST"
	print ""

	if [ -f "$PY_DEST" ] && cmp -s "$PY_SRC" "$PY_DEST"; then
		print "syncAllProjects.py is already this version. Nothing to change."
	else
		if [ -f "$PY_DEST" ]; then
			print "Differences between your current syncAllProjects.py and the new one:"
			print "-------------------------------------------------------------------"
			diff "$PY_DEST" "$PY_SRC"
			print "-------------------------------------------------------------------"
			print "The new version should differ only by the refresh_claude_md_copy()"
			print "function, its one call in main(), and the header note."
			print -n "Replace your current syncAllProjects.py? [y/N] "
			read answer </dev/tty
			case "$answer" in
				y|Y|yes|YES) place "$PY_SRC" "$PY_DEST" ;;
				*) print "Left syncAllProjects.py unchanged. copy_claude_md.ksh was still placed." ;;
			esac
		else
			place "$PY_SRC" "$PY_DEST"
		fi
	fi

	print ""
	print "Placed. Next steps (not done by this script):"
	print "  1. Test:   ksh $KSH_DEST"
	print "  2. Deploy: setup.ksh"
	print "  3. Try it: syncAll"
	print "  4. Run your git companion script to commit/push once tested --"
	print "     this install script does not touch git."
	print ""
}

run 2>&1 | tee -a "$LOGFILE"
print "See: ~/logs/${SCRIPTNAME}.${TIMESTAMP}.log"

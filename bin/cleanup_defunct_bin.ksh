#!/usr/bin/env ksh
#
# cleanup_defunct_bin.ksh
#
# Removes known-defunct SS bin scripts/symlinks:
#   - nocturia_log / clean_nocturia_pilot_error family (superseded by UrineLog* naming)
#   - NumText.am, NumText.sh, getraenke, getraenke.sh (retired along with Amber)
#   - xt.py.save (stray backup file)
# from ~/bin and ~/Projects/SS/bin, then sweeps ~/bin for any other dangling
# symlinks (the same failure mode as the old stale syncProj link).
#
# Run ON: MacBookProM1 only (already clean). It reaches out over ssh
# (Tailscale names) and cleans the other three hosts:
#   imacintel, imaclinux, macbookprolinux
# Refuses to run on any other host.
#
# Usage: ksh cleanup_defunct_bin.ksh        # clean the three hosts
#        ksh cleanup_defunct_bin.ksh -n     # dry run: show what would go
#
# Log: ~/logs/cleanup_defunct_bin.<timestamp>.log on MacBookProM1

SCRIPTNAME=${0##*/}
SCRIPTNAME=${SCRIPTNAME%.ksh}
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOGDIR=$HOME/logs
LOGFILE=$LOGDIR/${SCRIPTNAME}.${TIMESTAMP}.log
mkdir -p "$LOGDIR"

HOSTS="imacintel imaclinux macbookprolinux"

DRYRUN=0
[ "$1" = "-n" ] && DRYRUN=1

# Runs on each remote host via "sh -s" (plain POSIX sh, so it works on
# the Linux boxes even if ksh is missing there). DRYRUN is passed in.
remote_body() {
	cat <<'EOF'
BINDIR=$HOME/bin
SSBINDIR=$HOME/Projects/SS/bin
DEFUNCT="
clean_nocturia_pilot_error
clean_nocturia_pilot_error.ksh
nocturia_log
nocturia_log.ksh
nocturia_log.py
nocturnal_log.py
NumText.am
NumText.sh
getraenke
getraenke.sh
xt.py.save
"
if [ "$DRYRUN" -eq 1 ]; then verb="Would remove"; else verb="Removing"; fi

echo "--- Pass 1: known-defunct files ---"
removed_count=0
for name in $DEFUNCT; do
	for dir in "$BINDIR" "$SSBINDIR"; do
		target="$dir/$name"
		if [ -e "$target" ] || [ -L "$target" ]; then
			echo "$verb $target"
			[ "$DRYRUN" -eq 1 ] || rm -f "$target"
			removed_count=$((removed_count + 1))
		fi
	done
done
[ "$removed_count" -eq 0 ] && echo "(nothing to remove - already clean)"

echo ""
echo "--- Pass 2: sweeping $BINDIR for dangling symlinks ---"
dangling_count=0
for f in "$BINDIR"/*; do
	[ -L "$f" ] || continue
	if [ ! -e "$f" ]; then
		echo "$verb dangling symlink: $f -> $(readlink "$f")"
		[ "$DRYRUN" -eq 1 ] || rm -f "$f"
		dangling_count=$((dangling_count + 1))
	fi
done
[ "$dangling_count" -eq 0 ] && echo "(no dangling symlinks found)"

echo ""
echo "Done on $(hostname): $removed_count defunct file(s), $dangling_count dangling symlink(s)."
EOF
}

run() {
	HOST=$(hostname -s 2>/dev/null || hostname)

	case "$HOST" in
		MacBookProM1*|macbookprom1*) ;;
		*)
			print -u2 "Refusing to run on host '$HOST' — run this on MacBookProM1;"
			print -u2 "it cleans imacintel, imaclinux and macbookprolinux over ssh."
			print -u2 "Nothing was changed."
			return 1
			;;
	esac

	print "Controller: $HOST"
	print "Cleanup run: $TIMESTAMP"
	[ $DRYRUN -eq 1 ] && print "DRY RUN — nothing will be deleted"

	ok=0
	failed=""
	for h in $HOSTS; do
		print ""
		print "#==================== $h ===================="
		{ print "DRYRUN=$DRYRUN"; remote_body; } |
			ssh -o BatchMode=yes -o ConnectTimeout=10 "$h" 'sh -s'
		rc=$?
		if [ $rc -eq 0 ]; then
			ok=$((ok + 1))
		else
			print -u2 "*** $h: failed (exit $rc) — unreachable or ssh refused?"
			failed="$failed $h"
		fi
	done

	print ""
	print "Summary: $ok of 3 host(s) done.${failed:+ Failed:$failed}"
	print "See: $LOGFILE"
	[ -z "$failed" ]
}

run 2>&1 | tee -a "$LOGFILE"

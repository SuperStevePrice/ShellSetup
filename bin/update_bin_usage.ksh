#!/usr/bin/env ksh
#-------------------------------------------------------------------------------
# PROGRAM:
#   update_bin_usage.ksh
#
# PURPOSE:
#   Keeps the bin usage report in step with ~/bin and in GitHub. Runs
#   setup.ksh so ~/bin matches the repo's bin/, regenerates the repo's
#   docs/bin_usage.txt with bin_usage_report.py --draft (new scripts get a
#   description drafted from their header comment; ones with no header are
#   flagged), runs setup.ksh again to install the report to
#   ~/Documents/bin_usage.txt, stages it, shows the changes, and after a y/n
#   commits and pushes.
#
#   git_bin.ksh, install-bin-files.ksh, remove-bin-files.ksh and git_push.ksh
#   (SS repo only) call it with -s, so the report goes in the same commit as
#   the bin change.
#
# USAGE:
#   update_bin_usage.ksh        regenerate, show changes, confirm, commit, push
#   update_bin_usage.ksh -s     stage only (the calling script commits)
#   update_bin_usage.ksh -h     this help
#
# LOG:
#   ~/logs/update_bin_usage.<timestamp>.log
#-------------------------------------------------------------------------------

REPO=~/Projects/SS
REPORT=docs/bin_usage.txt
PY=bin/bin_usage_report.py
STAGE_ONLY=false

usage() {
    sed -n '/^# USAGE:/,/^# LOG:/p' "$0" | sed -e '$d' -e 's/^#//'
}

while getopts "sh" opt; do
    case $opt in
        s) STAGE_ONLY=true ;;
        h) usage; exit 0 ;;
        *) usage; exit 1 ;;
    esac
done

mkdir -p ~/logs
LOGFILE=~/logs/update_bin_usage.$(date +%Y%m%d_%H%M%S).log

run_setup() {
    # setup.ksh is long-winded: its full output goes to the log only.
    print "Running setup.ksh (full output in the log) ..."
    ksh setup.ksh >> "$LOGFILE" 2>&1 || { print "Error: setup.ksh failed."; return 1; }
    if [[ -s logs/installation_list.log ]]; then
        print "Installed:"
        sed 's/^/  /' logs/installation_list.log
    else
        print "setup.ksh: nothing required installation."
    fi
}

run() {
    cd $REPO || { print "Error: $REPO not found."; return 1; }
    [[ -d .git ]] || { print "Error: $REPO is not a git repository."; return 1; }

    print "### Step 1: setup.ksh -- bring ~/bin in line with the repo's bin/"
    run_setup || return 1
    print

    print "### Step 2: regenerate the bin usage report"
    python3 $PY --draft || { print "Error: bin_usage_report.py failed."; return 1; }
    print

    print "### Step 3: setup.ksh -- install the report to ~/Documents"
    run_setup || return 1
    print

    print "### Step 4: stage the report"
    git add -f $REPORT $PY || { print "Error: git add failed."; return 1; }
    if git diff --cached --quiet -- $REPORT $PY; then
        print "The bin usage report in the repo is already up to date."
        return 0
    fi
    git diff --cached --stat -- $REPORT $PY
    print "(Entries added/removed are listed under Step 2.)"
    print

    # Entries that --draft wrote in this change: their notes line starts
    # "DRAFT yyyy-mm-dd:" or "FLAG yyyy-mm-dd:". List the file name of each.
    drafted=$(git diff --cached -U0 -- $PY | awk '
        /^\+e\("/ { split($0, a, "\""); name = a[2] }
        /^\+  "(DRAFT|FLAG) [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]:/ {
            split($0, b, "\""); split(b[2], c, " "); print "  " c[1] "  " name }')
    if [[ -n "$drafted" ]]; then
        print "Descriptions drafted in $PY -- review and edit as needed:"
        print -- "$drafted"
        print
        if [[ "$drafted" == *FLAG* ]]; then
            print "FLAGGED: these scripts have no header comment. Add one, then"
            print "replace the placeholder in their e(...) entry."
            print
        fi
    fi

    if $STAGE_ONLY; then
        print "Staged $REPORT and $PY; the calling script commits and pushes."
        return 0
    fi

    print -n "Commit and push the updated bin usage report? [y/N]: "
    read -r ans
    if [[ "$ans" != [yY]* ]]; then
        print "Not committed; the changes are left staged."
        return 0
    fi
    # Commit only these two paths, never anything else that may be staged.
    git commit -m "Update bin usage report" -- $REPORT $PY ||
        { print "Error: git commit failed."; return 1; }
    git push || {
        print "Error: git push failed -- the commit is saved locally only."
        print "Push it later: cd $REPO && git push"
        return 1
    }
    print
    git log -1 --oneline
    print "Done. Run syncAll to bring the other machines up to date."
}

set -o pipefail
run 2>&1 | tee -a "$LOGFILE"
rc=$?

print "\nSee: ~/logs/${LOGFILE##*/}"
exit $rc
#-------------------------------------------------------------------------------

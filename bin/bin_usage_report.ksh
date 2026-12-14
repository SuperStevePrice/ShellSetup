#!/bin/ksh

#-------------------------------------------------------------------------------
# PROGRAM:
#   bin_usage_report.ksh
# 
# PURPOSE:
#   Wrapper for bin_usage_report.py
#
#   bin_usage_report.ksh - wrapper for bin_usage_report.py. Regenerates
#   bin_usage.txt, the quick reference of every executable in ~/bin
#   (Description / Usage / Notes per file), in both ~/Projects/SS/docs (the
#   copy in GitHub) and ~/Documents. Does not commit: run update_bin_usage
#   to stage, commit and push it.
# 
# USAGE:
#   bin_usage_report or 
#
#   bin_usage_report.ksh
#-------------------------------------------------------------------------------


here=${0%/*}
[[ "$here" == "$0" ]] && here=.

python3 "$here/bin_usage_report.py" "$@"
rc=$?

print "\nSee: ~/Documents/bin_usage.txt"
print "To commit and push it: update_bin_usage"
exit $rc

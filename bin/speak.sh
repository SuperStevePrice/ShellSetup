#!/usr/bin/env bash
#
# speak.sh — thin wrapper. All real logic lives in _speak_impl.sh, shared
# with speak.ksh, so a fix only ever needs to happen once. Sourcing (not
# exec) keeps $0 set to THIS wrapper, so Usage/help text correctly shows
# "speak.sh" (or "speak", run via the symlink) rather than the impl file's
# own name.
#
# The Mac's own bash (3.2) can't poll the keyboard several times a second,
# so space/q would never work there -- hand over to ksh instead.
if [[ ${BASH_VERSINFO[0]} -lt 4 && -x /bin/ksh ]]; then
    exec /bin/ksh "$(dirname "$0")/speak.ksh" "$@"
fi
. "$(dirname "$0")/_speak_impl.sh"

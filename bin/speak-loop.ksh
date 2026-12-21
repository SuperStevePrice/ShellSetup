#!/usr/bin/env ksh
#
# speak-loop.ksh - run `speak` in a loop with whatever arguments you'd
# normally give it, replaying the same text file until you quit.
#
# All arguments are passed straight through to speak, except the last
# one, which is taken to be the text file -- and except speak-loop's
# own options below, which must come first, before any speak options.
#
# Usage:
#   speak-loop.ksh [-L] [-o output-file] [-s] [speak-options...] textfile.txt
#
# speak-loop's own options:
#   -L            Loop forever on the current (or picked, if multiple
#                 matches) file. While looping: SPACE pauses/resumes
#                 the current speak playback, 'q' quits. (Without -L,
#                 the old behavior applies: prompted after each
#                 playback to repeat, switch files, or quit.)
#   -o outfile    Save the translated text to outfile. Only valid when
#                 -x (translation) is also among the speak options --
#                 without translation the saved text would just
#                 duplicate the input file, so speak-loop refuses and
#                 exits rather than passing it through. Forwarded to
#                 speak as `-o outfile`.
#   -s            Spanish prompts/messages from speak-loop itself
#                 (match lists, picker prompts, pause/quit messages,
#                 error text). Does not affect speak's own output
#                 language -- pass speak's own language flags
#                 separately, as always.
#
# Example:
#   speak-loop.ksh -p -g laura li_fold.txt
#   (runs: speak -p -g laura li_fold.txt, then offers to repeat)
#
#   speak-loop.ksh -L -p -g freude_7_schoepfer.txt
#   (loops forever, printing each line as it's spoken, German voice;
#   space pauses/resumes, 'q' quits)
#
#   speak-loop.ksh -L -o freude_de.txt -x de freude.txt
#   (loops forever; each pass translates to German via speak -x de
#   and (re)saves the translation to freude_de.txt)
#
# If textfile.txt is not a fully qualified path (i.e. doesn't start
# with /), the CURRENT DIRECTORY is checked first -- same precedence
# 'speak' itself uses -- and only if nothing matches there is the base
# name looked for in, in order: ~/Documents/speak_txt,
# ~/Documents/FavoritePoems/Texts/German, .../Texts/English (SPEAK_PATH,
# colon-separated, overrides that list). If it's in none of them, the
# error lists every place searched.
#
# Wildcards are allowed in the base name (e.g. freude*.txt), whether
# the shell expands them for you (because you ran from a directory
# where they matched something -- that directory is honored, not
# silently swapped for ~/Documents/speak_txt) or they reach the script unexpanded
# (quoted, or no match in the current directory, in which case
# ~/Documents/speak_txt is tried next). Either way, if more than one file
# matches, you're shown a numbered list to pick from -- and (unless
# -L is given) that same list comes back up after every playback, so
# you can jump straight from one match to another (e.g. the 1st
# Schiller verse to the 5th) without re-running the whole command.
# With -L, the picker (if needed) runs once up front, then it loops
# forever on whichever one you chose.

typeset -a args
typeset -a speak_args
typeset textfile
integer n

# Where a bare filename / pattern is looked for, in order, after the
# current directory. Same default list as speak (_speak_impl.sh) --
# change both. backup/ and other old folders are deliberately NOT
# searched, so a stale copy is never picked up. Override with
# SPEAK_PATH (colon-separated).
typeset -a SPEAK_DIRS
if [[ -n $SPEAK_PATH ]]; then
    typeset _oifs=$IFS; IFS=:
    SPEAK_DIRS=($SPEAK_PATH)
    IFS=$_oifs
else
    SPEAK_DIRS=(
        "$HOME/Documents/speak_txt"
        "$HOME/Documents/FavoritePoems/Texts/German"
        "$HOME/Documents/FavoritePoems/Texts/English"
    )
fi

# First folder in SPEAK_DIRS holding a file with this base name, else "".
function find_in_speak_dirs {
    typeset d
    for d in "${SPEAK_DIRS[@]}"; do
        if [[ -f $d/$1 ]]; then
            print -r -- "$d/$1"
            return 0
        fi
    done
    return 1
}

integer forever=0
integer spanish=0
typeset outfile=""

args=("$@")

# Pull speak-loop's own options off the FRONT of the argument list.
# These must come before any speak options / the text file, since
# everything below treats "all args but the trailing file(s)" as
# belonging to speak.
while (( ${#args[@]} > 0 )); do
    case ${args[0]} in
        -L)
            forever=1
            args=("${args[@]:1}")
            ;;
        -s)
            spanish=1
            args=("${args[@]:1}")
            ;;
        -o)
            if (( ${#args[@]} < 2 )); then
                if (( spanish )); then
                    print -u2 "Error: -o requiere un nombre de archivo"
                else
                    print -u2 "Error: -o requires a filename argument"
                fi
                exit 1
            fi
            outfile=${args[1]}
            args=("${args[@]:2}")
            ;;
        *)
            break
            ;;
    esac
done

n=${#args[@]}

if (( n < 1 )); then
    if (( spanish )); then
        print -u2 "Uso: speak-loop.ksh [-L] [-o archivo-salida] [-s] [opciones-de-speak...] archivo.txt"
    else
        print -u2 "Usage: speak-loop.ksh [-L] [-o output-file] [-s] [speak-options...] textfile.txt"
    fi
    exit 1
fi

# If you run a wildcard (e.g. freude*.txt) from a directory where it
# happens to match something -- most commonly ~/Documents/speak_txt itself --
# the shell expands it before this script ever sees it, handing us
# several separate filename arguments instead of one argument
# containing a "*". Scan backward from the end of the argument list
# and pull in every trailing argument that resolves to a real file;
# if two or more do, that's the match list, full stop -- this must
# run before any wildcard pattern-matching below, or those extra
# filenames get mistaken for speak options.
typeset -a matches
typeset -a trailing_resolved
integer trailing_count=0
integer idx=n-1
typeset cand cand_resolved
integer saw_dir=0

# speak-loop (and speak) read text files, never directories. Keep only
# regular files in $matches; note (via saw_dir) whether a directory
# turned up along the way, purely so a later all-directories-no-files
# failure can say so plainly instead of a bare "not found".
function filter_to_files {
    typeset -a kept
    typeset m
    for m in "${matches[@]}"; do
        if [[ -f $m ]]; then
            kept+=("$m")
        elif [[ -d $m ]]; then
            saw_dir=1
        fi
    done
    matches=("${kept[@]}")
}

while (( idx >= 0 )); do
    cand=${args[idx]}
    if [[ $cand == /* ]]; then
        cand_resolved=$cand
    elif [[ -f $cand ]]; then
        # Found right here in the current directory -- this is exactly
        # the case where the shell already expanded a wildcard for us
        # because it matched something in THIS directory, so that's
        # where the match actually lives; don't reach into ~/Documents/speak_txt
        # instead.
        cand_resolved=$cand
    else
        cand_resolved=$(find_in_speak_dirs "${cand##*/}")
    fi
    if [[ -f $cand_resolved ]]; then
        trailing_resolved=("$cand_resolved" "${trailing_resolved[@]}")
        (( trailing_count += 1 ))
        (( idx -= 1 ))
    else
        break
    fi
done

if (( trailing_count >= 2 )); then
    matches=("${trailing_resolved[@]}")
    speak_args=("${args[@]:0:n-trailing_count}")
    textfile=${matches[0]}
else
    textfile=${args[n-1]}

    if (( n > 1 )); then
        speak_args=("${args[@]:0:n-1}")
    fi

    # Allow wildcards in the base name (e.g. freude_3_f*.txt). This
    # covers the case where the pattern reached us unexpanded --
    # typically because you quoted it, or ran it from a directory
    # where it didn't match anything so the shell left it alone.
    # IFS is blanked first so that any literal spaces in the filename
    # (e.g. "laura li_fold.txt") aren't mistaken for word breaks
    # during the expansion.
    typeset old_ifs=$IFS
    typeset orig_pattern=$textfile

    if [[ $textfile == /* ]]; then
        IFS=
        matches=( $textfile )
        IFS=$old_ifs
        filter_to_files
    else
        # Try the pattern as given, relative to the CURRENT DIRECTORY
        # first -- same precedence 'speak' itself uses -- so running
        # speak-loop from inside a project directory finds a file
        # sitting right there instead of silently reaching into
        # ~/Documents/speak_txt.
        IFS=
        matches=( $textfile )
        IFS=$old_ifs
        filter_to_files

        # Nothing usable here (no match, or the only match was a
        # directory -- e.g. *pro* catching a "project_docs" folder) --
        # fall back to ~/Documents/speak_txt using just the base name (any
        # directory part given on the command line is dropped for this
        # fallback).
        # Nothing usable here -- search every SPEAK_DIRS folder with
        # just the base name, collecting matches from ALL of them (so
        # Ode*.txt finds the stanza files in speak_txt AND the full
        # Ode in FavoritePoems). If the same file name turns up in two
        # folders, the earlier folder wins and the later one is skipped.
        if (( ${#matches[@]} == 0 )); then
            typeset sd m mb seen=" "
            typeset -a all_matches
            for sd in "${SPEAK_DIRS[@]}"; do
                [[ -d $sd ]] || continue
                IFS=
                matches=( $sd/${orig_pattern##*/} )
                IFS=$old_ifs
                filter_to_files
                for m in "${matches[@]}"; do
                    mb=${m##*/}
                    [[ $seen == *" $mb "* ]] && continue
                    seen+="$mb "
                    all_matches+=("$m")
                done
            done
            matches=("${all_matches[@]}")
            (( ${#matches[@]} > 0 )) && textfile=${orig_pattern##*/}
        fi
    fi

    if (( ${#matches[@]} == 0 )); then
        if (( saw_dir )); then
            if (( spanish )); then
                print -u2 "Error: '$orig_pattern' coincide con un directorio, no un archivo -- la entrada debe ser un archivo de texto."
            else
                print -u2 "Error: '$orig_pattern' matches a directory, not a file -- input must be a text file."
            fi
        else
            if (( spanish )); then
                print -u2 "Error: '$orig_pattern' no encontrado. Se busco en:"
            else
                print -u2 "Error: '$orig_pattern' not found. Looked in:"
            fi
            if [[ $orig_pattern == /* ]]; then
                print -u2 "  ${orig_pattern%/*}"
            else
                print -u2 "  $PWD  (current directory)"
                typeset sd
                for sd in "${SPEAK_DIRS[@]}"; do
                    if [[ -d $sd ]]; then
                        print -u2 "  $sd"
                    else
                        print -u2 "  $sd  (folder missing)"
                    fi
                done
            fi
        fi
        exit 1
    fi
fi

# -o is only meaningful alongside translation; otherwise the saved
# text would just duplicate the input file. Require -x somewhere in
# the options being forwarded to speak, then forward -o itself.
if [[ -n $outfile ]]; then
    typeset has_x=0
    typeset sa
    for sa in "${speak_args[@]}"; do
        if [[ $sa == -x* ]]; then
            has_x=1
            break
        fi
    done
    if (( ! has_x )); then
        if (( spanish )); then
            print -u2 "Error: -o requiere que -x (traduccion) tambien este activado"
        else
            print -u2 "Error: -o requires -x (translation) to also be given"
        fi
        exit 1
    fi
    speak_args+=(-o "$outfile")
fi

integer range_start=0
integer range_end=0
integer current=0

# Print the numbered match list, marking every file in the active range.
function print_matches {
    integer i=1
    typeset m
    for m in "${matches[@]}"; do
        if (( i - 1 >= range_start && i - 1 <= range_end )); then
            print "  $i) $m  (current)"
        else
            print "  $i) $m"
        fi
        (( i += 1 ))
    done
}

# Parse a selection against ${#matches[@]} entries:
#   N      a single file
#   N-M    files N through M, inclusive (spaces around the dash are
#          fine -- "2 -5", "2- 5", "2 - 5" all mean the same as "2-5")
#   N-     N through the last match, however many there are
# On success, sets range_start/range_end (0-indexed, inclusive) and
# returns 0. On bad syntax, end < start, or anything out of 1-N,
# leaves range_start/range_end untouched and returns 1.
function parse_range {
    typeset raw=${1// /}
    integer n=${#matches[@]}
    integer s e

    if [[ $raw == +([0-9]) ]]; then
        s=$raw
        e=$raw
    elif [[ $raw == +([0-9])-+([0-9]) ]]; then
        s=${raw%%-*}
        e=${raw#*-}
    elif [[ $raw == +([0-9])- ]]; then
        s=${raw%-}
        e=$n
    else
        return 1
    fi

    if (( s < 1 || s > n || e < s || e > n )); then
        return 1
    fi

    range_start=$((s - 1))
    range_end=$((e - 1))
    return 0
}

if (( ${#matches[@]} > 1 )); then
    if (( spanish )); then
        print "'$textfile' coincide con mas de un archivo:"
    else
        print "'$textfile' matches more than one file:"
    fi
    print_matches

    while true; do
        if (( spanish )); then
            print -n "Elija un numero, rango (2-5), o 2- para el resto (1-${#matches[@]}), o 'q' para salir: "
        else
            print -n "Pick a number, a range (2-5), or 2- for the rest (1-${#matches[@]}), or 'q' to quit: "
        fi
        read choice

        case $choice in
            q|Q) exit 0 ;;
            *)
                parse_range "$choice" && break
                ;;
        esac

        if (( spanish )); then
            print "Seleccion invalida."
        else
            print "Invalid selection."
        fi
    done
else
    range_end=$(( ${#matches[@]} - 1 ))
fi

current=range_start

# Bluetooth keep-alive spanning the WHOLE loop, not just one speak run.
# Bluetooth output (AirPods etc.) drops its audio link whenever nothing
# is playing and needs a few hundred ms to bring it back, so every new
# 'say' started into an idle link loses its first words -- or all of a
# short line. Playing endless silence in the background keeps the link
# up. speak does the same for a single run; SPEAK_KEEPALIVE_ACTIVE tells
# it this loop already has one going, so it doesn't start a second.
# Set SPEAK_NO_KEEPALIVE=1 to turn this off.
typeset keepalive_pid=""
typeset keepalive_file=""

function stop_keepalive {
    if [[ -n $keepalive_pid ]]; then
        kill $keepalive_pid 2>/dev/null
        wait $keepalive_pid 2>/dev/null
        keepalive_pid=""
    fi
    [[ -n $keepalive_file ]] && rm -f "$keepalive_file"
    keepalive_file=""
}

if [[ $(uname -s) == Darwin && -z $SPEAK_NO_KEEPALIVE ]]; then
    keepalive_file="$(mktemp -u "${TMPDIR:-/tmp}/speak_silence.XXXXXX").aiff"
    if say -o "$keepalive_file" "[[slnc 10000]]" 2>/dev/null; then
        (
            ap=""
            trap '[[ -n "$ap" ]] && kill "$ap" 2>/dev/null; exit 0' TERM INT
            while :; do
                afplay "$keepalive_file" &
                ap=$!
                wait "$ap" || break
            done
        ) </dev/null >/dev/null 2>&1 &
        keepalive_pid=$!
        export SPEAK_KEEPALIVE_ACTIVE=1
        sleep 0.7   # let the Bluetooth link wake before the first word
    else
        rm -f "$keepalive_file"
        keepalive_file=""
    fi
fi
trap 'stop_keepalive' EXIT
trap 'stop_keepalive; exit 130' INT TERM

if (( forever )); then
    if (( spanish )); then
        print "Repitiendo sin parar -- barra espaciadora para pausar, 'q' para salir."
    else
        print "Looping forever -- space to pause, 'q' to quit."
    fi

    typeset key
    integer paused=0
    integer pid

    # Enable job control so the backgrounded speak process gets its
    # own process group -- SIGSTOP/SIGCONT/SIGTERM sent to -$pid (the
    # group, note the leading dash) then reaches any subprocess speak
    # itself spawns (e.g. say/espeak-ng), not just speak's own
    # top-level process.
    set -m

    # Tell _speak_impl.sh (sourced fresh into every backgrounded `speak`
    # job below) not to install its OWN pause/resume/quit key-listener
    # on /dev/tty. A background process group that tries to read its
    # controlling terminal gets SIGTTIN'd by the kernel and silently
    # stopped -- so without this, speak's inner listener and this
    # loop's listener fight over the same keypresses and the kernel
    # keeps stopping the backgrounded process out from under us. With
    # this set, _speak_impl.sh falls back to its existing no-tty path
    # (plain hang-timeout watching, no key reads), and this loop stays
    # the one and only pause/resume/quit controller while -L is active.
    export SPEAK_LOOP_CONTROLLED=1

    # Safety net: if something other than 'q' kills this script (an
    # accidental Ctrl-C, a closed terminal), still take the
    # backgrounded speak process down with it instead of leaving it
    # running headless. $pid is expanded when the trap FIRES, not now,
    # so it always refers to whichever playback is current.
    trap 'kill -CONT -$pid 2>/dev/null; kill -TERM -$pid 2>/dev/null; stop_keepalive; exit 130' INT TERM

    while true; do
        # Blank line before each playback -- including the first, right
        # after the "Looping forever" message above -- so the spoken
        # block always has a line of space ahead of it, with nothing
        # extra tacked on at the end when you quit.
        print

        # Same brief gap _speak_impl.sh now adds between lines within one
        # file, applied here at the boundary between files too -- without
        # it, the next file's 'say' call can fire before the previous
        # file's audio session has fully released and clip its first word.
        sleep 0.2

        speak "${speak_args[@]}" "${matches[current]}" &
        pid=$!
        paused=0

        while kill -0 $pid 2>/dev/null; do
            if read -n1 -t 0.2 key 2>/dev/null; then
                case $key in
                    ' ')
                        if (( paused )); then
                            kill -CONT -$pid 2>/dev/null
                            paused=0
                            if (( spanish )); then
                                print "(reanudado)"
                            else
                                print "(resumed)"
                            fi
                        else
                            kill -STOP -$pid 2>/dev/null
                            paused=1
                            if (( spanish )); then
                                print "(pausado -- barra espaciadora para reanudar, 'q' para salir)"
                            else
                                print "(paused -- space to resume, q to quit)"
                            fi
                        fi
                        ;;
                    q|Q)
                        kill -CONT -$pid 2>/dev/null
                        kill -TERM -$pid 2>/dev/null
                        wait $pid 2>/dev/null
                        exit 0
                        ;;
                esac
            fi
        done

        (( current += 1 ))
        if (( current > range_end )); then
            current=range_start
        fi
    done
else
    while true; do
        current=range_start
        while (( current <= range_end )); do
            speak "${speak_args[@]}" "${matches[current]}"
            (( current += 1 ))
            (( current <= range_end )) && sleep 0.2
        done

        if (( ${#matches[@]} > 1 )); then
            print_matches
            if (( spanish )); then
                print -n "Presione Enter para repetir, escriba un numero o rango para cambiar, o 'q' para salir: "
            else
                print -n "Press Enter to repeat, type a number or range to switch, or 'q' to quit: "
            fi
        else
            if (( spanish )); then
                print -n "Presione Enter para repetir, o 'q' para salir: "
            else
                print -n "Press Enter to repeat, or 'q' to quit: "
            fi
        fi

        read answer

        case $answer in
            q|Q) break ;;
            "") ;;
            *)
                if (( ${#matches[@]} > 1 )); then
                    if ! parse_range "$answer"; then
                        if (( spanish )); then
                            print "Seleccion invalida -- repitiendo el archivo (o rango) actual."
                        else
                            print "Invalid selection -- repeating current file(s)."
                        fi
                    fi
                fi
                ;;
        esac
    done
fi

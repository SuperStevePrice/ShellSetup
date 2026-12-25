# _speak_impl.sh — shared implementation, sourced by both speak.ksh and
# speak.sh. Not meant to be run directly (no shebang, no execute bit, and
# setup.ksh's set_symbolic_links() skips it on its leading underscore).
#
# Everything below is plain POSIX-ish shell ([[ ]], typeset, arrays,
# printf) that runs identically under ksh93 and bash, so one body serves
# both wrappers instead of two copies that could silently drift apart.
# $0 is whatever the CALLER (the wrapper) was invoked as — sourcing
# doesn't change it — so Usage/help text below correctly shows "speak",
# "speak.ksh", or "speak.sh" depending on which one the user actually ran.
#
# read text aloud using the system's built-in text-to-speech: macOS
# (say) or Linux (espeak-ng). Can also save audio to a file.
#
# macOS: works out of the box (uses the built-in 'say' command).
# Linux: requires espeak-ng — install with: sudo apt install espeak-ng
#        (Debian/Ubuntu) or your distro's equivalent.
# Windows: use speak.ps1 instead (native PowerShell version).

# ---------------------------------------------------------------------------
# Platform detection. Everything below that actually speaks goes through
# PLATFORM so macOS ('say') and Linux ('espeak-ng') share one set of flags
# (-v, -g, -e, -r, -o, -p, -n, -c, -t, -l, -h) even though the underlying
# commands and voice-naming schemes are quite different.
# ---------------------------------------------------------------------------
typeset PLATFORM=""
case "$(uname)" in
    Darwin) PLATFORM="darwin" ;;
    Linux)  PLATFORM="linux" ;;
    CYGWIN*|MINGW*|MSYS*)
        printf '%s\n' "You're on Windows — use speak.ps1 instead (run it in PowerShell)."
        exit 0
        ;;
    *)
        printf '%s\n' "Unsupported platform: $(uname). This tool supports macOS and Linux; Windows users should use speak.ps1."
        exit 0
        ;;
esac

# Defaults — change these to taste.
# Run 'speak -l' to see every installed voice (and, on macOS, its locale).
# Voice NAMES differ by platform: macOS uses human names (Anna, Daniel,
# Samantha...); Linux/espeak-ng uses language codes (de, en-us, en-gb...).
typeset GERMAN_DEFAULT_VOICE=""
typeset ENGLISH_DEFAULT_VOICE=""
typeset SPANISH_DEFAULT_VOICE=""
typeset FRENCH_DEFAULT_VOICE=""
case "$PLATFORM" in
    darwin) GERMAN_DEFAULT_VOICE="Anna (Premium)";  ENGLISH_DEFAULT_VOICE="Samantha"; SPANISH_DEFAULT_VOICE="Mónica"; FRENCH_DEFAULT_VOICE="Thomas" ;;
    linux)  GERMAN_DEFAULT_VOICE="de";    ENGLISH_DEFAULT_VOICE="en-us";    SPANISH_DEFAULT_VOICE="es";     FRENCH_DEFAULT_VOICE="fr"     ;;
esac
typeset DEFAULT_RATE=""   # leave blank to use the voice's own default rate

# Test sentences used by -t (and by running with no arguments).
typeset TEST_EN="This is the speak command, reading text aloud with your Mac's built-in voices at whatever rate and voice you choose."
typeset TEST_DE="Dies ist das Sprachprogramm, das Texte mit den eingebauten Stimmen Ihres Mac in beliebiger Geschwindigkeit und Stimme vorliest."
typeset TEST_ES="Este es el comando speak, que lee texto en voz alta con las voces integradas de su Mac a la velocidad y con la voz que usted elija."
typeset TEST_FR="Ceci est la commande speak, qui lit le texte à voix haute avec les voix intégrées de votre Mac, à la vitesse et avec la voix de votre choix."

typeset VOICE=""
typeset RATE=""
typeset OUTFILE=""
typeset INPUT=""
typeset LANG_FLAG=""   # "g", "e", "s", or "f", so we know which default/validation applies
typeset PFLAG=""       # set if -p (print text while speaking) was given
typeset NFLAG=""       # set if -n (natural/continuous reading, no per-line pause) was given
typeset CFLAG=""       # set if -c (continuous, click-free, line-synced streaming) was given
typeset XLANG=""       # set to the language name/code given after -x, if any
typeset BFLAG=""       # set if -b (block/paragraph/stanza translation mode) was given, together with -x
typeset LFLAG=""       # set if -L (loop until q) was given
typeset QUICK=""       # set if -q (ask nothing, use the defaults) was given
typeset ASKED=""       # set once any question has been asked
typeset STANZA_SPEC="" # stanza numbers given after -S, if any
typeset -a FILES       # every file / pattern named on the command line

typeset USAGE_FILE="$HOME/Documents/speak.usage"

# Where a bare filename (no "/") is looked for, in order, after the
# current directory. Poems live in exactly two homes:
#   speak_txt                 -- excerpts, stanzas, non-collection poems
#   FavoritePoems/Texts/...   -- the Apple Music collection poems
# backup/ and other old folders are deliberately NOT searched, so a stale
# copy can never be read by mistake. Override with SPEAK_PATH (colon-
# separated).
typeset -a SPEAK_DIRS
if [[ -n "$SPEAK_PATH" ]]; then
    typeset _oifs="$IFS"; IFS=:
    SPEAK_DIRS=($SPEAK_PATH)
    IFS="$_oifs"
else
    SPEAK_DIRS=(
        "$HOME/Documents/speak_txt"
        "$HOME/Documents/FavoritePoems/Texts/German"
        "$HOME/Documents/FavoritePoems/Texts/English"
    )
fi

usage() {
    printf '%s\n' "Usage: $0 <textfile|-> [-q] [-S stanzas] [-L] [-v voice] [-g [voice]] [-e [voice]] [-s [voice]] [-f [voice]] [-r rate] [-o outfile] [-p] [-n] [-c] [-x lang] [-b]"
    printf '%s\n' "       $0 -stop         (stop any speak that is running)"
    printf '%s\n' "       $0 -l            (list available voices)"
    printf '%s\n' "       $0 -xl           (list available -x translation languages)"
    printf '%s\n' "       $0 -t            (speak English, German, then Spanish test sentences)"
    printf '%s\n' "       $0 -h | --help   (full help)"
    printf '%s\n' "See $USAGE_FILE"
    exit 1
}

# In a function of its own, not inside $( ): the Mac's bash 3.2 can't parse
# a here-document with apostrophes and parentheses there.
help_text() {
    cat << 'HELPEOF'
speak — read text aloud (macOS 'say' or Linux 'espeak-ng'), or save it
as an audio file.

USAGE
    speak <textfile|-> [options]
    speak -stop
    speak -l
    speak -xl
    speak -t
    speak -h | --help

ARGUMENTS
    <textfile>        Path to a text file to read aloud. A bare filename
                       (no "/") is looked for in the current directory,
                       then ~/Documents/speak_txt, then
                       ~/Documents/FavoritePoems/Texts/German, then
                       .../Texts/English. First match wins. If none has
                       it, every place searched is listed.
                       Wildcards work too, quoted or not (speak Ode*.txt).
                       If several files match, you pick from a list.
    -                  Read from stdin instead of a file (e.g. for piping).
                       Example: echo "hello" | speak -

    Lines starting with "#" are never spoken, in any mode -- they're
    still shown on screen wherever the text is printed, just skipped by
    the voice. This matters for files setup.ksh has stamped with a
    "Last installed:" / "End of File" footer, so that footer doesn't
    get read aloud.

QUESTIONS
    Just type: speak <textfile>. At a terminal, speak asks for whatever
    the command line left out:
        Which stanza(s)?           poems only; Enter = whole text
        Language [e,g,s,f]         must be answered
        Show text while speaking   Enter = yes (same as -p)
        Loop                       Enter = no  (same as -L)
        Words per minute           Enter = the voice's normal speed (-r)
    q quits at any question. An option on the command line answers its
    question in advance. -q asks nothing and uses the defaults, with the
    Mac's own system voice if no language is given; use it in scripts.
    When saving with -o, the text and loop questions are skipped.
    Piped text is read without any questions.

STANZAS (poems only)
    Any text file can be read aloud. Ordinary prose is simply read from
    start to end; only poems offer their stanzas.
    Keep one file per poem, with a blank line between stanzas. When a
    poem has more than one stanza, speak lists the first line of each, in
    order (the second line, if an earlier stanza began the same way),
    and asks which to recite:
        3          stanza 3
        2-4        stanzas 2 through 4
        5-         stanza 5 to the end
        1,3,6      just those, in that order
        Enter      the whole file, title and author included
        q          quit
    The title and author at the top are not counted as a stanza. A line
    standing alone ("Canto IV") belongs to the stanza after it.
    A file counts as a poem if it is in FavoritePoems/Texts, has a poet
    line with dates at the top, or has short lines that nearly all begin
    with a capital. If speak guesses wrong: -S all reads straight
    through, and -S 2 picks a stanza (or paragraph) of any file.
    There is no list when the text is piped in or speak is not run at a
    terminal; the whole text is read (or use -S).

OPTIONS (any order, mixed freely)
    -S <stanzas>       Choose stanzas without being asked: -S 3, -S 2-4,
                       -S 5-, -S 1,3,6, or -S all for the whole file.
                       Example: speak OdeAnDieFreude.txt -g -p -S 2-4

    -q                 Quick: ask no questions (see QUESTIONS above).
                       Example: speak OdeAnDieFreude.txt -g -S 6-7 -q

    -L                 Loop: repeat the chosen stanzas until you press q.
                       Without -L they are recited once. Ignored, with a
                       note, together with -o.
                       Example: speak OdeAnDieFreude.txt -g -p -S 3 -L

    -v <voice>         Use this exact voice by name (e.g. -v Daniel on
                       macOS, or -v de on Linux). Voice names differ by
                       platform — run 'speak -l' to see what's actually
                       installed on THIS machine.

    -g [voice]         German shortcut.
                         speak file.txt -g          uses the German
                                                     default voice for
                                                     this platform
                         speak file.txt -g Helga    uses the named voice
                                                     (macOS) or a language
                                                     code like -g de-AT
                                                     (Linux)
                       If the named voice isn't actually German, speak
                       prints a warning but still uses it — nothing stops
                       you from reading German text in an English voice
                       or vice versa on purpose.

    -e [voice]         English shortcut. Same pattern as -g, defaulting
                       to an English voice for this platform.
                       Same mismatch warning applies if the named voice
                       isn't English.

    -s [voice]         Spanish shortcut. Same pattern as -g/-e.
                         speak file.txt -s          uses the Spanish
                                                     default voice for
                                                     this platform
                         speak file.txt -s Paulina  uses the named voice
                                                     (macOS) or a language
                                                     code like -s es-MX
                                                     (Linux)
                       Same mismatch warning applies if the named voice
                       isn't Spanish. Also puts speak's own prompts
                       (stanza list, pause, stop) in Spanish.

    -f [voice]         French shortcut. Same pattern as -g/-e/-s.
                         speak file.txt -f          uses the French
                                                     default voice for
                                                     this platform
                         speak file.txt -f Thomas   uses the named voice
                                                     (macOS) or a language
                                                     code like -f fr-CA
                                                     (Linux)
                       Same mismatch warning applies if the named voice
                       isn't French.

    -r <rate>          Speech rate in words per minute. Typical usable
                       range is roughly 90-720; the voice's own default
                       is usually around 175-200. Example: -r 220
                       (Same numeric meaning on both platforms. Also
                       used, with -c, as the pacing estimate for when
                       each line is printed — see -c below.)

    -o <outfile>       Save audio to a file instead of speaking it aloud.
                       macOS:   .aiff (uncompressed) or .m4a (AAC)
                       Linux:   .wav only (espeak-ng writes WAV); if you
                                give another extension on Linux, speak
                                will note that and save as .wav instead.
                       Example: -o out.m4a   (macOS)
                                -o out.wav   (Linux)

    -p                 Print the text to the screen in sync with the
                       voice: each line is printed, then spoken, then
                       the next line, and so on — so what's on screen
                       stays in step with what you're hearing.
                       Example: speak notes.txt -p
                       Note: combined with -o (saving to an audio file),
                       line-by-line sync doesn't apply — the whole text
                       is printed up front instead, since the output
                       is one continuous audio file, not line-by-line.
                       Note: by default, -p alone spawns a fresh
                       say/espeak-ng process per line, which causes an
                       audible click between lines (each process opens
                       and closes its own audio session). Add -c to
                       eliminate that — see below.

    -n                 Natural reading: only meaningful together with -p.
                       Prints the whole text up front, then speaks it in
                       one continuous, uninterrupted pass instead of
                       pausing between lines. Use -p alone for
                       memorization (paced, line-by-line); add -n when
                       you just want to listen naturally while reading
                       along. Example: speak notes.txt -p -n

    -c                 Continuous, click-free, line-synced: only
                       meaningful together with -p (and not combined
                       with -n or -o). Streams every line through ONE
                       persistent say/espeak-ng process instead of a
                       new process per line, so there's no audio-device
                       open/close between lines — no click — while
                       still printing each line right as it's sent to
                       be spoken. Unlike plain -p, the sync here is an
                       ESTIMATE: each line's on-screen timing is paced
                       by its word count against -r (or 175 wpm if -r
                       isn't given), not an exact "started speaking"
                       signal — say/espeak-ng don't expose one. Good
                       for listening/memorization without the clicks;
                       if you need exact per-line pause/resume timing,
                       use plain -p instead. Ignored, with a note, if
                       combined with -x (translation needs the
                       line-by-line loop -c replaces).
                       Example: speak notes.txt -p -c
                       Example: speak notes.txt -g -p -c -r 150

    -x <language>      Translate the text and speak the translation.
                       <language> accepts either a common name (English,
                       German, Spanish, French...) or a code (en, de,
                       es, fr...), case-insensitive (English, english,
                       and EN all work the same), and can appear
                       anywhere on the command line like any other
                       option.
                       By default (no -b), the WHOLE original text is
                       printed and spoken first, then the WHOLE
                       translation is printed and spoken after it --
                       two clean blocks, original then translation.
                       Add -b to instead translate paragraph by
                       paragraph (or stanza by stanza, for poetry):
                       each block of the original, delimited by a blank
                       line, is printed/spoken, immediately followed by
                       that block's translation, then on to the next
                       block. This keeps each chunk of translation in
                       its surrounding context (so an inverted or
                       enjambed line translates sensibly) without
                       waiting for the entire file to finish. See -b
                       below.
                       Example: speak gedicht.txt -p -g -x English
                       Example: speak gedicht.txt -p -g -x English -b
                       Requires translate-shell (the 'trans' command):
                         macOS:  brew install translate-shell
                         Linux:  sudo apt install translate-shell
                       Source language comes from -g/-e/-s if one of
                       those is given, else it's auto-detected.
                       If <language> isn't a language trans can
                       translate to, you'll get a warning plus the full
                       list of available languages, and the file is
                       still spoken normally -- just without translation.
                       Only takes effect in plain -p mode (no -n, no
                       -o) -- translation needs that loop. Combined
                       with -n or -o, or without -p at all, -x is
                       ignored with a note rather than failing
                       outright. Also takes priority over -c -- if
                       both are given, -c is ignored with a note and
                       the block loop is used instead so translation
                       can run correctly.
                       Note: each source line is sent to translate-shell
                       separately and printed back in the same order, so
                       translation is slower than a single request would
                       be, but the on-screen order always matches the
                       original -- it won't come back scrambled or with
                       lines out of sequence.

    -b                 Block/paragraph/stanza translation mode -- only
                       meaningful together with -x (ignored, with a
                       note, if given without -x). See -x above for
                       what this changes. Blocks are delimited by a
                       blank line in the source file, so make sure your
                       text file actually has blank lines between
                       stanzas/paragraphs if you want -b to split there.
                       Example: speak gedicht.txt -p -g -x English -b

    -xl                List every language -x can translate to, as
                       three columns: code, English name, and native
                       name (e.g. "de  German  Deutsch") -- plus the
                       common shortcuts (en/de/es/fr, or e/g/s/f, or
                       the full name) up top. Requires translate-shell,
                       same as -x. Example: speak -xl

    -stop              Stop every speak that is running, whichever tab or
                       window it was started in. Use it when you can't
                       get to the right tab to press q. Give it alone.

    -l                 List every voice installed on this machine.
                       macOS:  name + locale (e.g. "Anna  de_DE").
                       Linux:  espeak-ng's own voice table (language
                               code, name, etc.) — the language code
                               (e.g. "de", "en-us") is what you pass to
                               -v, -g, or -e on this platform.

    -t                 Speak a short English test sentence, then German,
                       Spanish, and French, using each language's default
                       voice for this platform. Good for checking that
                       all four are installed and sound right.

    -h, --help         Show this full help text.

    (no arguments)     Same as -t — runs the English/German test. This
                       means a bare 'speak' with nothing else is a quick
                       sanity check, not an error.

EXAMPLES
    speak OdeAnDieFreude.txt                    (asks everything)
    speak OdeAnDieFreude.txt -g                 (asks all but language)
    speak OdeAnDieFreude.txt -g -S 2-4 -L -q    (loops 2 to 4, no questions)
    speak notes.txt
    speak notes.txt -r 180
    speak notes.txt -o out.m4a         (macOS)
    speak notes.txt -o out.wav         (Linux)
    speak notes.txt -g
    speak gedicht.txt -g -r 150
    speak notes.txt -s
    speak poema.txt -s -r 150
    speak notes.txt -f
    speak texte.txt -f -r 150
    speak gedicht.txt -p -g -x English          (all German, then all English)
    speak gedicht.txt -p -g -x English -b       (stanza by stanza)
    speak gedicht.txt -g -p -c         (click-free, synced reading)
    echo "hello" | speak -
    speak -l
    speak -t

    macOS only:
        speak notes.txt -v Samantha
        speak -r 220 -v Daniel wispr-flow-response.txt
        speak notes.txt -g Helga
        speak notes.txt -s Paulina
        speak notes.txt -f Thomas

    Linux only:
        speak notes.txt -v en-gb
        speak notes.txt -g de-AT
        speak notes.txt -s es-MX
        speak notes.txt -f fr-CA

WHILE SPEAKING
    space              Pause / resume the voice (works mid-sentence, in
                       any mode: plain, -p, -p -n, -p -c, -t — whatever
                       you're running).
    q or Control-C     Stop speaking entirely and return to the prompt.
                       In -p line-by-line mode (with or without -c),
                       this also cancels the remaining lines rather
                       than just the current one.

NOTES
    - Options can appear before or after the filename, in any order.
    - -v, -g, -e, -s, and -f all just set which voice is used; the last
      one given on the command line wins if you combine them.
    - After -g/-e/-s/-f, the next token is treated as a filename (not a
      voice name) if it contains "/" or "." — even if that file doesn't
      exist at the current path. That way a mistyped path or wrong
      working directory gives a clear "file not found", instead of the
      filename silently being swallowed as a bogus voice name.
    - A bare filename (no "/") is checked in the current directory
      first, then ~/Documents/speak_txt, then
      ~/Documents/FavoritePoems/Texts/German and .../English (set
      SPEAK_PATH, colon-separated, to change that list). Give a relative
      (e.g. ./notes.txt) or absolute path to use that path as-is.
    - Voice NAMES are platform-specific (see -g/-e/-s/-f/-v above); everything
      else (-r, -p, -n, -c, -o's behavior, -t) works the same way on both.
    - -c only works in plain -p mode (no -n, no -o); elsewhere it's
      ignored with a note, since -n and -o already speak the whole file
      as a single continuous pass and are already click-free.
    - -x only works in plain -p mode (no -n, no -o); elsewhere it's
      ignored with a note, since it needs the block loop. -x also
      takes priority over -c when both are given.
    - -b only does anything together with -x; without -x it's ignored
      with a note. -b switches -x from "all original, then all
      translation" (the default) to stanza/paragraph-by-paragraph,
      splitting on blank lines in the source file.
    - Lines starting with "#" are never spoken, in any mode -- useful
      for files setup.ksh has stamped with its install footer. They're
      still printed on screen wherever the text is shown, just not
      spoken.
    - Decorative divider lines (made up entirely of characters like
      "====", "----", "****", "____", "~~~~", or a mix of these, with
      no actual letters or digits) are skipped the same way -- shown
      on screen, never read aloud.
    - space/q controls need a real terminal; if speak is run from
      somewhere with no controlling terminal (cron, certain pipelines),
      these are silently skipped and it just speaks straight through.
HELPEOF
}

help() {
    typeset HELPTEXT
    HELPTEXT=$(help_text)

    # Write the file first, then display THAT file — so what you see on
    # screen and what's saved on disk are guaranteed to be the same text,
    # not two separate copies that could drift apart.
    mkdir -p "$HOME/Documents" 2>/dev/null
    printf '%s\n' "$HELPTEXT" > "$USAGE_FILE" 2>/dev/null

    if [[ -r "$USAGE_FILE" ]]; then
        cat "$USAGE_FILE"
    else
        printf '%s\n' "$HELPTEXT"   # fallback if the file couldn't be written
    fi

    printf '\n'

    if [[ "$PLATFORM" == "darwin" ]]; then
        printf '%s' "Open $USAGE_FILE in a text window? y or n: "
        typeset ANSWER=""
        read ANSWER
        case "$ANSWER" in
            # 'open' launches the file in whatever app handles plain text by
            # default (normally TextEdit) — an ordinary window, closed with
            # the usual red button. No terminal pager or editor skills needed.
            [Yy]|[Yy][Ee][Ss]) open -t "$USAGE_FILE" ;;
            *) ;;   # anything else: just exit, nothing opens
        esac
    else
        printf '%s\n' "Saved to $USAGE_FILE — open it in any text editor."
    fi

    exit 0
}

# --- Voice/locale lookup and mismatch warning, per platform ---------------

# macOS: look up a voice's locale (e.g. "de_DE") from 'say -v ?'. Some
# voices list as e.g. "Anna (Premium)   de_DE   # ..." — extra text between
# the name and the locale — so we don't assume a fixed column; instead we
# find whichever field actually looks like a locale code.
#
# Matching is done with substr(), not a dynamic regex built from the voice
# name: many real voice names contain parentheses (Anna (Premium), Reed
# (German (Germany))), which are regex metacharacters and silently broke
# an earlier version of this lookup built as "^"v"[ \t]" -- that pattern
# just never matched any parenthetical name, so the mismatch warning
# below was quietly doing nothing for most persona/tiered voices.
voice_lang_darwin() {
    say -v '?' | awk -v v="$1" '
        {
            n = length(v)
            if (substr($0, 1, n) == v) {
                rest = substr($0, n + 1, 1)
                if (rest == "" || rest == " " || rest == "\t") {
                    for (i = 1; i <= NF; i++) {
                        if ($i ~ /^[a-z][a-z]_[A-Z][A-Z]$/) { print $i; exit }
                    }
                }
            }
        }
    '
}

# Warn (not block) if a voice named under -g/-e doesn't match that language.
# On Linux, the "voice" the user supplies IS the language code (e.g. "de",
# "en-gb"), so no lookup is needed — just check its own prefix directly.
check_lang_match() {
    typeset flag="$1" voice="$2" lang

    if [[ "$PLATFORM" == "linux" ]]; then
        case "$flag" in
            g) [[ "$voice" != de* ]] && printf '%s\n' "Note: '$voice' doesn't look like a German voice code — using it anyway." >&2 ;;
            e) [[ "$voice" != en* ]] && printf '%s\n' "Note: '$voice' doesn't look like an English voice code — using it anyway." >&2 ;;
            s) [[ "$voice" != es* ]] && printf '%s\n' "Note: '$voice' doesn't look like a Spanish voice code — using it anyway." >&2 ;;
            f) [[ "$voice" != fr* ]] && printf '%s\n' "Note: '$voice' doesn't look like a French voice code — using it anyway." >&2 ;;
        esac
        return
    fi

    lang=$(voice_lang_darwin "$voice")
    [[ -z "$lang" ]] && return   # unknown voice name; let 'say' report the error itself
    case "$flag" in
        g) [[ "$lang" != de_* ]] && printf '%s\n' "Note: '$voice' is a $lang voice, not German — using it anyway." >&2 ;;
        e) [[ "$lang" != en_* ]] && printf '%s\n' "Note: '$voice' is a $lang voice, not English — using it anyway." >&2 ;;
        s) [[ "$lang" != es_* ]] && printf '%s\n' "Note: '$voice' is a $lang voice, not Spanish — using it anyway." >&2 ;;
        f) [[ "$lang" != fr_* ]] && printf '%s\n' "Note: '$voice' is a $lang voice, not French — using it anyway." >&2 ;;
    esac
}

# Peek-ahead helper for -g/-e/-s: is the next token more likely a filename
# than a voice name? Real voice names on both platforms (Anna, Daniel,
# Helga, de-AT, es-MX, Mónica...) are bare words/codes — no "/" and no
# ".". A path or a file with an extension has one or the other, even if
# that file doesn't currently exist (wrong directory, typo). Without this,
# a missing/mistyped filename after -g/-e/-s got silently treated as a
# voice name instead, leaving no input file and a confusing generic usage
# error — this makes it fall through to the input slot instead, so the
# real "Error: file not found: ..." message fires.
looks_like_file() {
    case "$1" in
        */*|*.*|*'*'*|*'?'*) return 0 ;;
        *)       return 1 ;;
    esac
}

list_voices() {
    case "$PLATFORM" in
        darwin) say -v '?' ;;
        linux)  espeak-ng --voices ;;
    esac
    exit 0
}

# Forward declaration note: list_languages (below) calls
# list_available_languages, which isn't defined until further down in
# this file -- that's fine, since nothing calls list_languages until
# the early "-xl" dispatch much later, by which point the whole file
# has been sourced and the function exists.
list_languages() {
    if ! command -v trans >/dev/null 2>&1; then
        printf '%s\n' "Error: -xl needs translate-shell (the 'trans' command), which isn't installed." >&2
        printf '%s\n' "  macOS: brew install translate-shell" >&2
        printf '%s\n' "  Linux: sudo apt install translate-shell" >&2
        exit 1
    fi
    {
        printf '%s\n' "Common shortcuts for -x: en, de, es, fr (or the -e/-g/-s/-f shortcut"
        printf '%s\n' "letters, or the full name -- English, German, Spanish, French)."
        printf '\n'
        printf '%-11s%-31s%s\n' "code" "language" "name"
        trans -list-all
    } | more
    exit 0
}

# --- Comment-line filtering -----------------------------------------------
# setup.ksh stamps onto installed text files) are never spoken -- in any
# mode, not just -p. They're still shown on screen wherever the script
# already prints text, just never passed to say/espeak-ng.
#
# Used for whole-file speaking (plain mode, or -p combined with -n/-o,
# where the file goes to say/espeak-ng's own -f flag rather than through
# our line-by-line loop): makes a comment-stripped temp copy first, since
# say/espeak-ng read the file directly and have no way to skip lines
# themselves. The line-by-line loop below filters inline instead and
# never needs this.
# A "divider" line is one made up entirely of punctuation commonly used
# for ASCII section rules/underlines -- "====", "----", "****", "____",
# "~~~~", mixes of these, etc. -- with no actual letters or digits in it.
# Such lines are meant to be *looked at*, not read aloud; speaking "equals
# equals equals..." fifty times is just noise. They're still printed on
# screen wherever the script already shows text -- only the speaking is
# skipped, same as comment lines.
#
# Implementation: strip every character in the divider-character set out
# of the line; if nothing's left, it was made up entirely of those
# characters. A blank/whitespace-only line also strips down to nothing,
# but that's handled separately (callers already skip empty lines), so
# it never reaches this check in practice.
is_divider_line() {
    typeset stripped
    stripped=$(printf '%s' "$1" | tr -d ' \t=_*+.^#~>/\\-')
    [[ -z "$stripped" ]]
}

# Clean text on its way to the VOICE only (never what's printed on
# screen). An en/em dash standing right after punctuation -- e.g.
# Erlkönig's "Mein Sohn, es ist ein Nebelstreif. —" -- is read aloud by
# German voices like Anna as the word "Gedankenstrich" (about a second
# of extra speech). A dash glued to a word ("Heer—"), mid-line
# ("aus — ich") or between years ("1943–2001") is handled fine, so only
# the after-punctuation case is touched: the dash is simply dropped,
# since the punctuation before it already gives the pause.
# Reads stdin, writes stdout, so it works per line or on a whole file.
voice_clean() {
    perl -CSD -pe 's/([.,;:!?"\x{201C}\x{201D}\x{201E}\x{00AB}\x{00BB}\x{2019})\]])\s*[\x{2013}\x{2014}]+/$1/g'
}

strip_comments_to_tmp() {
    typeset src="$1"
    typeset tmp line
    tmp=$(mktemp "${TMPDIR:-/tmp}/speak_filtered.XXXXXX")
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == '#'* ]] && continue
        is_divider_line "$line" && continue
        printf '%s\n' "$line"
    done < "$src" | voice_clean > "$tmp"
    printf '%s' "$tmp"
}

# --- Stanzas ----------------------------------------------------------------
# One file per poem; blank lines separate the stanzas. speak_stanzas does
# all the parsing, so the list you see and the text you hear always agree:
#   speak_stanzas kind  FILE          "poem" or "text" (see is_poem)
#   speak_stanzas count FILE          how many stanzas
#   speak_stanzas title FILE          first line of the title, if any
#   speak_stanzas list  FILE          numbered list of first lines
#   speak_stanzas pick  FILE 2 3 4    the text of those stanzas
#
# Title/author: up to four short blocks at the top, ending with the one
# that has the dates, "(1759-1805)", or Volkslied/Anonym/Traditional.
# A lone line ("Canto IV", "* * *") goes with the stanza after it.
# The list shows first lines. If an earlier stanza already showed the same
# line (Stille Nacht), the next line is used instead; capitals and
# punctuation do not count as a difference.
#
# The Perl below sits in single quotes: no apostrophes in it, please.
speak_stanzas() {
    perl -CSD -e '
        use strict; use warnings;
        my ($mode, $file, @want) = @ARGV;
        open(my $fh, "<:encoding(UTF-8)", $file) or exit 1;
        my (@blocks, @cur);
        while (my $l = <$fh>) {
            $l =~ s/[\r\n]+$//;
            $l =~ s/^\x{FEFF}//;
            next if $l =~ /^#/;
            if ($l =~ /^\s*$/) { push @blocks, [@cur] if @cur; @cur = (); next; }
            push @cur, $l;
        }
        push @blocks, [@cur] if @cur;

        my $head = 0;
        for my $i (0 .. 3) {
            last if $i > $#blocks || @{$blocks[$i]} > 2;
            if (join(" ", @{$blocks[$i]}) =~
                /\(\s*\d{4}\s*[-\x{2013}\x{2014}]|\bVolkslied\b|\bAnonym|\bTraditional\b|\bTraditionell\b/) {
                $head = $i + 1;
                last;
            }
        }

        my (@st, @pre);
        for my $i ($head .. $#blocks) {
            my @b = @{$blocks[$i]};
            my $subtitle = !@st && @b == 2 && $i < $#blocks && @{$blocks[$i + 1]} > 2;
            if (@b == 1 || $subtitle) { push @pre, [@b]; next; }
            push @st, { pre => [@pre], body => [@b] };
            @pre = ();
        }
        if (@pre) {     # a lone last line is a stanza of its own
            my $last = pop @pre;
            push @st, { pre => [@pre], body => $last };
        }

        if ($mode eq "kind") {
            my @l = map { @$_ } @blocks;
            my @len = sort { $a <=> $b } map { length } @l;
            my $mid = @len ? $len[@len / 2] : 0;
            my $caps = grep { /^\W*\p{Lu}/ } @l;
            my $poem = ($head && $mid <= 65) || ($mid <= 55 && $caps >= 0.85 * @l);
            print $poem ? "poem\n" : "text\n";
            exit 0;
        }
        if ($mode eq "count") { print scalar(@st), "\n"; exit 0; }
        if ($mode eq "title") { print $blocks[0][0], "\n" if $head; exit 0; }
        if ($mode eq "pick") {
            my $first = 1;
            for my $n (@want) {
                for my $b (@{$st[$n - 1]{pre}}, $st[$n - 1]{body}) {
                    print "\n" unless $first;
                    $first = 0;
                    print "$_\n" for @$b;
                }
            }
            exit 0;
        }

        my $w = length(scalar @st);
        my $n = 0;
        my %shown;
        for my $s (@st) {
            my $line = $s->{body}[0];
            for my $l (@{$s->{body}}) {
                (my $k = lc $l) =~ s/[^\p{L}\p{N}]+/ /g;
                $k =~ s/^ | $//g;
                next if $shown{$k}++;
                $line = $l;
                last;
            }
            $line =~ s/^\s+//;
            $line = substr($line, 0, 67) . "..." if length($line) > 70;
            printf "  %*d) %s\n", $w, ++$n, $line;
        }
    ' "$@"
}

# Is this file verse? Only poems get the stanza list; any other text is
# simply read from start to end. Everything in FavoritePoems/Texts is a
# poem. Elsewhere it goes by looks: a poet line with dates at the top, or
# short lines that nearly all begin with a capital. -S overrides this.
is_poem() {
    case "$1" in
        /*) typeset ppath="$1" ;;
        *)  typeset ppath="$PWD/$1" ;;
    esac
    [[ "$ppath" == */FavoritePoems/Texts/* ]] && return 0
    [[ "$(speak_stanzas kind "$1")" == "poem" ]]
}

# Turn "3", "2-4", "5-", "1,3,6" into a plain list of numbers, checked
# against a maximum. Prints nothing and fails if it makes no sense.
speak_expand_picks() {
    perl -e '
        my ($spec, $max) = @ARGV;
        $spec =~ s/\s*-\s*/-/g;
        $spec =~ s/^[\s,]+//;
        my @out;
        for (split /[\s,]+/, $spec) {
            /^(\d+)(?:(-)(\d*))?$/ or exit 1;
            my ($s, $e) = ($1, $2 ? (length $3 ? $3 : $max) : $1);
            exit 1 if $s < 1 || $e < $s || $e > $max;
            push @out, $s .. $e;
        }
        exit 1 unless @out;
        print "@out\n";
    ' "$1" "$2"
}

# English or Spanish wording for speak's own messages (-s = Spanish).
ui() {
    if [[ "$LANG_FLAG" == "s" ]]; then printf '%s' "$2"; else printf '%s' "$1"; fi
}

# Ask a question at the keyboard; the reply is left in REPLY_TEXT. Typing
# is made visible for the question, then hidden again for space/q control.
speak_ask() {
    REPLY_TEXT=""
    stty echo icanon < /dev/tty 2>/dev/null
    printf '%s' "$1" > /dev/tty
    read -r REPLY_TEXT < /dev/tty || REPLY_TEXT="q"
    stty -echo -icanon min 1 time 0 < /dev/tty 2>/dev/null
}

# --- Translation (-x) helpers ------------------------------------------

# Turn a common language name or an existing code into a code trans,
# say, and espeak-ng can all work with. Anything not in this short list
# is passed through lowercased as-is -- trans itself recognizes many
# full language names too, so this isn't the only safety net, just a
# shortcut for the handful of languages this script also has a known
# default voice for.
resolve_lang_code() {
    typeset input
    input=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    case "$input" in
        # e/g/s/f match the single-letter shortcuts -e/-g/-s/-f already
        # use elsewhere in this script for English/German/Spanish/French,
        # so -x accepts the same shorthand instead of silently rejecting
        # it and falling back to speaking the file untranslated.
        e|english|en)        printf '%s' "en" ;;
        g|german|deutsch|de) printf '%s' "de" ;;
        s|spanish|espanol|es) printf '%s' "es" ;;
        f|french|francais|fr) printf '%s' "fr" ;;
        italian|it)          printf '%s' "it" ;;
        portuguese|pt)       printf '%s' "pt" ;;
        dutch|nl)            printf '%s' "nl" ;;
        russian|ru)          printf '%s' "ru" ;;
        japanese|ja)         printf '%s' "ja" ;;
        chinese|zh)          printf '%s' "zh" ;;
        *)                   printf '%s' "$input" ;;
    esac
}

# Some versions/situations of translate-shell print a failure like
# "[ERROR] Null response." to STDOUT rather than stderr, so a bare
# emptiness check on $result isn't enough on its own -- this catches
# both: a truly empty result, and one that's actually an error message
# that leaked through so it never gets spoken aloud as if it were a
# real translation.
is_trans_error() {
    [[ -z "$1" ]] && return 0
    case "$1" in
        '[ERROR]'*) return 0 ;;
    esac
    return 1
}

# Run "$@", writing its stdout to $outfile, but kill it if it hasn't
# finished within $secs seconds. Needed because translate-shell's
# network calls have no built-in timeout -- on a bad connection they
# can hang indefinitely rather than failing fast with an error, which
# otherwise wedges the whole script (and every line after it) waiting
# on a call that will never return. A killed/timed-out call just looks
# like an empty result to the caller, so the normal retry/fallback
# logic in translate_line below handles it the same as any other
# failure -- no special-casing needed there.
run_with_timeout() {
    typeset -i secs=$1; shift
    typeset outfile=$1; shift
    "$@" > "$outfile" 2>/dev/null &
    typeset cpid=$!
    ( sleep "$secs"; kill -9 "$cpid" 2>/dev/null ) &
    typeset wpid=$!
    wait "$cpid" 2>/dev/null
    typeset rc=$?
    kill "$wpid" 2>/dev/null
    wait "$wpid" 2>/dev/null
    return $rc
}

# Translate one line (or block) of text via translate-shell. -brief
# keeps trans from printing dictionary/extra info -- just the
# translation itself.
#
# translate-shell's default engine (Google) occasionally comes back
# empty -- or with an "[ERROR] ..." line -- on a transient hiccup
# (most commonly HTTP 429, Google rate-limiting the free endpoint
# translate-shell uses) rather than a real, lasting failure. This
# tries, in order: the default engine once, the default engine again
# after a short pause, then Bing (-e bing) as a fallback engine, before
# finally giving up. Each step only runs if the one before it didn't
# produce a usable result, so the normal case -- first call succeeds --
# is exactly as fast as before.
#
# Each attempt is capped at TRANS_TIMEOUT seconds (default 10) via
# run_with_timeout above, so a hung network call gets killed and
# treated as empty rather than freezing the script.
typeset TRANS_TIMEOUT="${TRANS_TIMEOUT:-10}"

translate_line() {
    typeset line="$1"
    typeset result tmp
    tmp=$(mktemp "${TMPDIR:-/tmp}/speak_trans.XXXXXX")

    run_with_timeout "$TRANS_TIMEOUT" "$tmp" trans -brief "${SOURCE_CODE}:${TARGET_CODE}" "$line"
    result=$(cat "$tmp" 2>/dev/null)

    if is_trans_error "$result"; then
        sleep 1
        run_with_timeout "$TRANS_TIMEOUT" "$tmp" trans -brief "${SOURCE_CODE}:${TARGET_CODE}" "$line"
        result=$(cat "$tmp" 2>/dev/null)
    fi

    if is_trans_error "$result"; then
        run_with_timeout "$TRANS_TIMEOUT" "$tmp" trans -e bing -brief "${SOURCE_CODE}:${TARGET_CODE}" "$line"
        result=$(cat "$tmp" 2>/dev/null)
    fi

    rm -f "$tmp"
    is_trans_error "$result" && result=""

    printf '%s' "$result"
}

# Full list of language CODES translate-shell recognizes, one per line
# (en, de, es, fr, ...) -- this is what gets checked against the
# resolved code below, so it has to be the codes list, not a list of
# language NAMES (an earlier version of this called -list-languages-all,
# which both doesn't exist as a real trans flag, and -- even swapped for
# the real -list-languages-english -- would still be the wrong kind of
# list to check a short code like "en" against).
list_available_languages() {
    trans -list-codes 2>/dev/null
}

# Check the resolved target code against that list before trusting it.
# Prints a warning plus the full list and returns failure if it's not
# recognized, rather than silently calling trans with a bogus code and
# getting back an empty/garbled result with no clear explanation.
#
# If the list itself can't be retrieved (older translate-shell version,
# flag name changed, network hiccup for whatever trans needs to build
# it), this doesn't block -- there's nothing solid to check against, so
# it lets trans itself be the final word once it actually runs.
validate_target_lang() {
    typeset code="$1" raw="$2"
    typeset lang_list
    lang_list=$(list_available_languages)

    [[ -z "$lang_list" ]] && return 0

    if printf '%s\n' "$lang_list" | tr '[:upper:]' '[:lower:]' | grep -qiE "(^|[^a-z])${code}([^a-z]|\$)"; then
        return 0
    fi

    printf '%s\n' "Warning: '$raw' is not a recognized language for translation. Available languages:" >&2
    printf '%s\n' "$lang_list" >&2
    return 1
}

[[ "$1" == "-h" || "$1" == "--help" ]] && help

if [[ "$PLATFORM" == "linux" ]]; then
    if ! command -v espeak-ng >/dev/null 2>&1; then
        printf '%s\n' "espeak-ng is not installed."
        printf '%s\n' "Install it with:  sudo apt install espeak-ng"
        printf '%s\n' "(or your distro's equivalent), then try again."
        exit 1
    fi
fi

# speak -stop: end every running speak of this user, from any window.
# Only a shell running a script named speak, speak.ksh or speak.sh counts
# (not an editor with the file open), plus the voices those started.
speak_pids() {   # lines of "main PID" / "part PID"
    ps -xo pid=,ppid=,args= | awk -v me="$$" '
        { pid[NR] = $1; par[$1] = $2; a = $3; b = $4
          sub(/.*\//, "", a); sub(/^-/, "", a); sub(/.*\//, "", b)
          name[$1] = a
          if (a ~ /^(ksh|ksh93|bash|sh)$/ && b ~ /^speak(\.ksh|\.sh)?$/ && $1 != me && $2 != me) hit[$1] = 1 }
        END { for (i = 1; i <= NR; i++) { p = pid[i]
                if (p in hit) print ((par[p] in hit) ? "part" : "main"), p
                else if ((par[p] in hit) && name[p] ~ /^(say|espeak-ng|afplay)$/) print "part", p } }'
}

stop_all() {
    typeset found mains try=0
    found=$(speak_pids)
    if [[ -z "$found" ]]; then
        printf '%s\n' "No speak is running."
        exit 0
    fi
    mains=$(printf '%s\n' "$found" | grep -c '^main')
    # Scripts first, so none starts another line; CONT wakes a paused
    # voice, which could not act on TERM otherwise.
    printf '%s\n' "$found" | sort | while read -r _ p; do
        kill -TERM "$p" 2>/dev/null
        kill -CONT "$p" 2>/dev/null
    done
    while [[ $try -lt 15 && -n "$(speak_pids)" ]]; do
        sleep 0.2
        try=$((try + 1))
    done
    if [[ -n "$(speak_pids)" ]]; then
        printf '%s\n' "Some of it is still running:" $(speak_pids | awk '{ print $2 }') >&2
        exit 1
    fi
    printf '%s\n' "Stopped $mains running speak(s)."
    exit 0
}

[[ "$1" == "-stop" || "$1" == "--stop" ]] && stop_all
[[ "$1" == "-l" ]] && list_voices
[[ "$1" == "-xl" ]] && list_languages

# --- Universal stop/restart control -----------------------------------------
# space = pause/resume, q = stop entirely — works the same way no matter
# which mode is speaking (plain, -p, -p -n, -p -c, -t, -g/-e, any voice or
# rate), because every speak_* wrapper below, and speak_lines_streamed,
# routes through monitor_pid_controls for this.
#
# Mechanics: poll the real keyboard (/dev/tty, not stdin — stdin may be
# busy carrying piped text, or in -c's case, feeding the FIFO) for a
# keypress every 0.2s, against whatever pid is currently speaking. Space
# sends SIGSTOP/SIGCONT to pause/resume the voice process itself; q kills
# it and sets QUIT=1 so a caller further up (the -p line-by-line loop, or
# speak_lines_streamed) knows to stop entirely rather than moving on.
#
# If there's no real controlling terminal (e.g. run from cron or over a
# plain pipe with no tty at all), controls are silently skipped and the
# command just runs normally — there's no keyboard to read from anyway.
typeset QUIT=0
typeset HAVE_TTY=0
# Actually opening /dev/tty is the test: its permissions look fine even
# when there is no terminal behind it.
( : < /dev/tty ) 2>/dev/null && HAVE_TTY=1

if [[ "$HAVE_TTY" -eq 1 ]]; then
    stty -echo -icanon min 1 time 0 < /dev/tty 2>/dev/null
fi

# --- Bluetooth audio keep-alive (macOS) -------------------------------------
# The real cause of dropped words and whole dropped lines: Bluetooth
# output (AirPods etc.) powers its audio link down whenever nothing is
# playing, and takes a few hundred ms to bring it back up when a new
# stream starts. Every line in -p mode is a brand-new 'say' process, so
# every line starts a new stream -- and the first word or two (or all of
# a short line) is spoken into a link that isn't up yet. No error, since
# nothing failed; the audio just never reached your ears.
#
# Fix: for the whole run, play an endless stream of silence in the
# background. The link stays up, so each new 'say' mixes into an
# already-open stream and nothing is clipped. Harmless on wired/built-in
# speakers. Runs once for the whole session, -L loops included. Skipped
# when saving to a file (nothing is played) or if you set
# SPEAK_NO_KEEPALIVE=1.
typeset KEEPALIVE_PID=""
typeset KEEPALIVE_FILE=""

start_audio_keepalive() {
    [[ "$PLATFORM" == "darwin" ]] || return 0
    [[ -n "$SPEAK_NO_KEEPALIVE" ]] && return 0
    KEEPALIVE_FILE="$(mktemp -u "${TMPDIR:-/tmp}/speak_silence.XXXXXX").aiff"
    if ! say -o "$KEEPALIVE_FILE" "[[slnc 10000]]" 2>/dev/null; then
        rm -f "$KEEPALIVE_FILE"
        KEEPALIVE_FILE=""
        return 0
    fi
    (
        ap=""
        trap '[[ -n "$ap" ]] && kill "$ap" 2>/dev/null; exit 0' TERM INT
        while :; do
            afplay "$KEEPALIVE_FILE" &
            ap=$!
            wait "$ap" || break
        done
    ) </dev/null >/dev/null 2>&1 &
    KEEPALIVE_PID=$!
    # Give the Bluetooth link time to wake before the first real word.
    sleep 0.7
}

stop_audio_keepalive() {
    if [[ -n "$KEEPALIVE_PID" ]]; then
        kill "$KEEPALIVE_PID" 2>/dev/null
        wait "$KEEPALIVE_PID" 2>/dev/null
        KEEPALIVE_PID=""
    fi
    if [[ -n "$KEEPALIVE_FILE" ]]; then
        rm -f "$KEEPALIVE_FILE"
        KEEPALIVE_FILE=""
    fi
}

typeset VOICE_FILE=""  # temp copy being read by the voice right now
typeset WORK_FILE=""   # temp copy of just the chosen text, if one was made

speak_cleanup() {
    stop_audio_keepalive
    [[ -n "$WORK_FILE" ]] && rm -f "$WORK_FILE"
    [[ -n "$VOICE_FILE" ]] && rm -f "$VOICE_FILE"
    [[ "$HAVE_TTY" -eq 1 ]] && stty echo icanon < /dev/tty 2>/dev/null
}
trap 'speak_cleanup' EXIT
trap 'speak_cleanup; exit 130' INT TERM

# Discard any characters already sitting in the /dev/tty input queue,
# without blocking. Used right after we detect a keypress we're about to
# act on, so leftover duplicate bytes from that same press (key-repeat,
# terminal buffering) don't get read and acted on again next tick.
drain_tty() {
    [[ "$HAVE_TTY" -ne 1 ]] && return
    typeset junk=""
    while read -t 0 -n 1 junk < /dev/tty 2>/dev/null; do
        :
    done
}

# Paused between two lines, with no voice running: wait for space (go on)
# or q (stop).
hold_paused() {
    typeset hkey=""
    printf '\n%s\n' "$(ui "Paused. (space = resume, q = stop)" "En pausa. (espacio = reanudar, q = parar)")" >&2
    while :; do
        IFS= read -n 1 hkey < /dev/tty 2>/dev/null || break
        case "$hkey" in
            " ")
                printf '%s\n' "$(ui "Resumed." "Reanudado.")" >&2
                break
                ;;
            q|Q|$'\003')
                QUIT=1
                printf '%s\n' "$(ui "Stopped." "Detenido.")" >&2
                break
                ;;
        esac
    done
}

# Polls space/q against an ALREADY-RUNNING background pid. Pulled out of
# run_with_controls so speak_lines_streamed (which backgrounds its own
# single persistent say/espeak-ng process rather than going through
# run_with_controls's own "$@" &) can reuse the identical pause/quit
# behavior instead of duplicating it.
# Time allowed for one voice call, from the length of the text in file $1
# ("-" = stdin): twice the expected reading time, plus 30 seconds. A line
# may be a whole paragraph, so this is used for single lines too.
whole_text_timeout() {
    typeset words wpm="$RATE"
    if [[ "$1" == "-" ]]; then words=$(wc -w); else words=$(wc -w < "$1"); fi
    [[ -z "$wpm" || "$wpm" == *[!0-9]* || "$wpm" -eq 0 ]] && wpm=175
    printf '%s' "$(( words * 120 / wpm + ${SPEAK_TIMEOUT:-30} ))"
}

monitor_pid_controls() {
    typeset cpid="$1"

    # Hard ceiling on how long any single say/espeak-ng call is allowed to
    # run (not counting time spent paused). 'say'/'espeak-ng' occasionally
    # hang outright on macOS/Linux -- no error, no output, just stuck --
    # and wait has no built-in timeout, so without this a single hung
    # utterance freezes the rest of the poem (and everything after it)
    # forever. A killed/timed-out line is treated like the rest of the
    # script treats "nothing to speak": printed text stays on screen,
    # QUIT is NOT set, so the caller's loop just moves on to the next
    # line instead of aborting the whole run.
    #
    # Callers set CALL_TIMEOUT from the word count (whole_text_timeout),
    # or anything longer than half a minute would be cut off.
    typeset -i LIMIT="${CALL_TIMEOUT:-${SPEAK_TIMEOUT:-30}}"

    if [[ "$HAVE_TTY" -ne 1 ]]; then
        # No keyboard to poll here, so just watch the clock: check every
        # 0.5s whether the process is still alive, and kill it if it's
        # still going past SPEAK_TIMEOUT. wait only works on a direct
        # child of THIS shell, which cpid is, so this is safe.
        typeset -i elapsed=0
        while kill -0 "$cpid" 2>/dev/null; do
            sleep 0.5
            elapsed=$(( elapsed + 1 ))
            if (( elapsed * 5 >= LIMIT * 10 )); then
                kill -9 "$cpid" 2>/dev/null
                printf '%s\n' "Warning: speech timed out after ${LIMIT}s -- skipping and moving on." >&2
                break
            fi
        done
        wait "$cpid" 2>/dev/null
        return
    fi

    typeset paused=0
    typeset key=""
    # After any space/q is acted on, the spacebar goes silent for a short
    # beat (a few poll ticks, ~0.4s at the 0.2s poll interval below) before
    # it'll respond again. Belt-and-suspenders alongside drain_tty: the
    # drain clears out whatever's already queued from this same press: the
    # ignore window below also shrugs off anything that lands a tick or two
    # later (a laggy key-repeat, a terminal that trickles bytes in). First
    # press always wins; nothing close behind it gets a second vote.
    typeset IGNORE_TICKS=0

    # Elapsed-time bookkeeping for the hang timeout: SECONDS is ksh's
    # built-in seconds-since-shell-start counter. paused_total accumulates
    # time spent paused, so a deliberate long pause (reading, thinking)
    # never gets mistaken for a hang -- only time the process was actually
    # supposed to be running counts toward SPEAK_TIMEOUT.
    typeset -i start_time=$SECONDS
    typeset -i paused_total=0
    typeset -i pause_started=0

    while kill -0 "$cpid" 2>/dev/null; do
        read -t 0.2 -n 1 key < /dev/tty 2>/dev/null

        if [[ "$IGNORE_TICKS" -gt 0 ]]; then
            IGNORE_TICKS=$((IGNORE_TICKS - 1))
            key=""
            continue
        fi

        case "$key" in
            " ")
                # Eat any duplicate space bytes left over from this same
                # press BEFORE acting, so one tap toggles state exactly
                # once instead of stuttering pause/resume/pause.
                drain_tty

                if [[ "$paused" -eq 0 ]]; then
                    if kill -STOP "$cpid" 2>/dev/null; then
                        paused=1
                        pause_started=$SECONDS
                        printf '\n' >&2
                        printf '%s\n' "$(ui "Paused. (space = resume, q = stop)" "En pausa. (espacio = reanudar, q = parar)")" >&2
                    else
                        # The line ended just as space was pressed: there
                        # is nothing left to stop, so hold before the next.
                        hold_paused
                        break
                    fi
                else
                    if kill -CONT "$cpid" 2>/dev/null; then
                        paused=0
                        paused_total=$(( paused_total + (SECONDS - pause_started) ))
                        printf '%s\n' "$(ui "Resumed." "Reanudado.")" >&2
                    fi
                fi
                IGNORE_TICKS=2
                ;;
            q|Q|$'\003')   # \003 = Control-C, which arrives here as a key
                drain_tty
                kill "$cpid" 2>/dev/null
                QUIT=1
                printf '%s\n' "$(ui "Stopped." "Detenido.")" >&2
                break
                ;;
        esac
        key=""

        if [[ "$paused" -eq 0 ]]; then
            typeset -i elapsed=$(( SECONDS - start_time - paused_total ))
            if (( elapsed >= LIMIT )); then
                kill -9 "$cpid" 2>/dev/null
                printf '\n' >&2
                printf '%s\n' "Warning: speech timed out after ${LIMIT}s -- skipping and moving on." >&2
                break
            fi
        fi
    done

    wait "$cpid" 2>/dev/null
}

# The short silence between lines (why it is needed: see the -p loop in
# recite). It listens for space/q as well, so a key pressed between two
# lines counts instead of being lost.
line_gap() {
    if [[ "$HAVE_TTY" -ne 1 ]]; then
        sleep 0.2
        return
    fi
    typeset gkey=""
    IFS= read -t 0.2 -n 1 gkey < /dev/tty 2>/dev/null
    case "$gkey" in
        " ") hold_paused ;;
        q|Q|$'\003')
            QUIT=1
            printf '%s\n' "$(ui "Stopped." "Detenido.")" >&2
            ;;
    esac
}

run_with_controls() {
    if [[ "$HAVE_TTY" -ne 1 ]]; then
        "$@"
        return
    fi

    "$@" &
    monitor_pid_controls "$!"
}

# --- Cross-platform speak wrappers ------------------------------------------
# These are the only places that actually invoke 'say' or 'espeak-ng', so
# everything above and below them (argument parsing, -p/-n/-c sync logic)
# is identical regardless of platform.

speak_text() {   # speak a single line/string of text
    typeset text="$(printf "%s\n" "$1" | voice_clean)"
    CALL_TIMEOUT=$(printf '%s\n' "$text" | whole_text_timeout -)
    case "$PLATFORM" in
        darwin) run_with_controls say "${SAY_ARGS[@]}" "$text" ;;
        linux)  run_with_controls espeak-ng "${SAY_ARGS[@]}" "$text" ;;
    esac
    CALL_TIMEOUT=""
}

speak_file() {   # speak the contents of a file, skipping comment lines
    typeset f="$1"
    typeset filtered
    filtered=$(strip_comments_to_tmp "$f")
    VOICE_FILE="$filtered"
    CALL_TIMEOUT=$(whole_text_timeout "$filtered")
    case "$PLATFORM" in
        darwin) run_with_controls say "${SAY_ARGS[@]}" -f "$filtered" ;;
        linux)  run_with_controls espeak-ng "${SAY_ARGS[@]}" -f "$filtered" ;;
    esac
    CALL_TIMEOUT=""
    rm -f "$filtered"
}

speak_stdin() {  # speak whatever's piped in on stdin, skipping comment/divider lines
    typeset tmp line
    tmp=$(mktemp "${TMPDIR:-/tmp}/speak_stdin_filtered.XXXXXX")
    VOICE_FILE="$tmp"
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == '#'* ]] && continue
        is_divider_line "$line" && continue
        printf '%s\n' "$line"
    done | voice_clean > "$tmp"
    CALL_TIMEOUT=$(whole_text_timeout "$tmp")
    case "$PLATFORM" in
        darwin) run_with_controls say "${SAY_ARGS[@]}" -f "$tmp" ;;
        linux)  run_with_controls espeak-ng "${SAY_ARGS[@]}" -f "$tmp" ;;
    esac
    CALL_TIMEOUT=""
    rm -f "$tmp"
}

speak_translation_text() {   # speak one translated line, using the TARGET voice/rate (TRANS_SAY_ARGS), not the source's
    typeset text="$(printf "%s\n" "$1" | voice_clean)"
    CALL_TIMEOUT=$(printf '%s\n' "$text" | whole_text_timeout -)
    case "$PLATFORM" in
        darwin) run_with_controls say "${TRANS_SAY_ARGS[@]}" "$text" ;;
        linux)  run_with_controls espeak-ng "${TRANS_SAY_ARGS[@]}" "$text" ;;
    esac
    CALL_TIMEOUT=""
}

# --- Whole-text / block translation (-x, with or without -b) --------------
#
# Both modes below work off one global array, RAW_LINES: every line of
# the source, in order, comments and blank lines included -- blank
# lines are what -b splits blocks on, and comment/divider lines are
# still shown on screen (read_all_lines keeps them) but never handed to
# a voice (translate_lines_in_order drops them when building what
# actually gets translated).

typeset -a RAW_LINES

read_all_lines() {   # fills the global RAW_LINES from a file or stdin ("-")
    typeset src="$1"
    typeset line
    RAW_LINES=()
    if [[ "$src" == "-" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            RAW_LINES+=("$line")
        done
    else
        while IFS= read -r line || [[ -n "$line" ]]; do
            RAW_LINES+=("$line")
        done < "$src"
    fi
}

speak_lines_synced() {   # print+speak each line passed as an argument, in order, source voice (SAY_ARGS) -- what actually keeps -p's on-screen text in step with the voice, same as the plain -p loop elsewhere in this script.
    # Takes the actual line VALUES as "$@" rather than a numeric index
    # range into RAW_LINES. Earlier versions passed start/end indices
    # and read RAW_LINES[i] directly -- that assumed 0-based array
    # indexing, but the ksh93 build Apple ships on macOS (long frozen,
    # years out of date) indexes arrays built via += starting at 1, not
    # 0. RAW_LINES[0] was silently empty and RAW_LINES[last] (computed
    # as count-1, a 0-based assumption) never pointed at the real final
    # element, so the last line of every file was dropped -- on both
    # the German/source side and, independently, on the translated
    # side, since translate_lines_in_order had the identical index
    # arithmetic. No loop-style rewrite can fix an indexing-base
    # mismatch; iterating over "${RAW_LINES[@]}" (or whatever subset is
    # passed in here) sidesteps the base entirely, since that always
    # yields every value in order regardless of what the underlying
    # subscripts happen to be.
    typeset l
    for l in "$@"; do
        printf '%s\n' "$l"
        if [[ -n "$l" && "$l" != '#'* ]] && ! is_divider_line "$l"; then
            speak_text "$l"
        fi
        [[ "$QUIT" -eq 1 ]] && return
    done
}

speak_translation_lines_synced() {   # print+speak a (possibly multi-line) translation one line at a time, target voice (TRANS_SAY_ARGS) -- same sync behavior as speak_lines_synced, just on the translated side
    typeset text="$1"
    typeset line
    while IFS= read -r line || [[ -n "$line" ]]; do
        printf '%s\n' "$line"
        [[ -n "$line" ]] && speak_translation_text "$line"
        [[ "$QUIT" -eq 1 ]] && return
    done <<< "$text"
}

# Translate RAW_LINES[$1..$2] ONE SOURCE LINE AT A TIME, dropping
# comment and divider lines, and join the results back into one
# multi-line string in the SAME order we fed them in.
#
# This replaced an earlier version that joined the whole range into
# one multi-line string and sent it to translate-shell as a single
# call. That seemed like the better design (one request keeps
# enjambed/inverted lines in context for a more natural translation),
# but in practice translate-shell can return a multi-line translation
# with its lines out of order or interleaved -- observed firsthand
# with a short poem, where the translation came back with stanzas
# scrambled and the title relocated to the end. Translating one line
# per call is slower (more requests) and loses that cross-line
# context, but the order of what WE get back is entirely under our
# own control -- each call returns one line's translation before the
# next line is ever sent -- so this can't happen.
translate_lines_in_order() {
    # Takes line VALUES as "$@", same reasoning as speak_lines_synced
    # above -- see that function's comment for why this isn't index-based.
    typeset out="" l translated
    for l in "$@"; do
        [[ "$l" == '#'* ]] && continue
        is_divider_line "$l" && continue
        [[ -z "$l" ]] && continue

        translated=$(translate_line "$l")
        [[ -z "$translated" ]] && translated="(translation unavailable for this line)"

        if [[ -z "$out" ]]; then
            out="$translated"
        else
            out="$out
$translated"
        fi
    done
    printf '%s' "$out"
}

# Default -x behavior: the ENTIRE original text, printed and spoken as
# one block, followed by the ENTIRE translation, printed and spoken as
# one block.
speak_translate_whole() {
    typeset translated

    speak_lines_synced "${RAW_LINES[@]}"
    [[ "$QUIT" -eq 1 ]] && return

    translated=$(translate_lines_in_order "${RAW_LINES[@]}")
    if [[ -n "$translated" ]]; then
        printf '\n'
        speak_translation_lines_synced "$translated"
    else
        printf '%s\n' "(translation unavailable)" >&2
    fi
}

# -b behavior: walk the file one blank-line-delimited block (paragraph
# or stanza) at a time -- original block, then that block's
# translation, then on to the next block.
speak_translate_blocks() {
    # Walks RAW_LINES by VALUE (not index -- see speak_lines_synced's
    # comment for why), accumulating each blank-line-delimited block
    # into the "block" array as it goes, then flushing it once a blank
    # line (or end of file) closes the block out. A trailing sentinel
    # empty string is appended to the scan so the final block gets
    # flushed even when the file doesn't end with its own blank line.
    typeset -a block
    typeset l translated
    block=()

    for l in "${RAW_LINES[@]}" ""; do
        if [[ -z "$l" ]]; then
            if (( ${#block[@]} > 0 )); then
                speak_lines_synced "${block[@]}"
                [[ "$QUIT" -eq 1 ]] && return

                translated=$(translate_lines_in_order "${block[@]}")
                if [[ -n "$translated" ]]; then
                    printf '\n'
                    speak_translation_lines_synced "$translated"
                    printf '\n'
                else
                    printf '%s\n' "(translation unavailable)" >&2
                fi
                [[ "$QUIT" -eq 1 ]] && return
                block=()
            else
                printf '\n'
            fi
        else
            block+=("$l")
        fi
    done
}

# -c: stream every (non-comment, non-divider) line of $1 through ONE
# persistent say/espeak-ng process via a FIFO, instead of spawning a new
# process per line like the plain -p loop does. One persistent process
# means one continuous audio session — no device open/close between
# lines, so no click. Each line is still printed right as it's written
# into the FIFO, paced by an estimate (word count against -r, or 175 wpm
# if -r wasn't given) so the screen roughly tracks the voice — this is
# NOT an exact "started speaking this line" signal, since say/espeak-ng
# don't expose one; plain -p (without -c) remains the exactly-synced,
# clickier option if that precision matters more than the clicks.
speak_lines_streamed() {
    typeset src="$1"
    typeset fifo quitflag
    fifo=$(mktemp -u "${TMPDIR:-/tmp}/speak_fifo.XXXXXX")
    quitflag=$(mktemp -u "${TMPDIR:-/tmp}/speak_quit.XXXXXX")

    if ! mkfifo "$fifo" 2>/dev/null; then
        printf '%s\n' "Error: couldn't create a FIFO for -c streaming; falling back to plain -p." >&2
        return 1
    fi

    case "$PLATFORM" in
        darwin) say "${SAY_ARGS[@]}" < "$fifo" & ;;
        linux)  espeak-ng "${SAY_ARGS[@]}" < "$fifo" & ;;
    esac
    typeset spid=$!

    # Open the FIFO for writing on fd 9, separate from stdout, so each
    # line write below doesn't block waiting for a reader -- say/espeak-ng
    # above is already attached to the other end as the reader.
    exec 9> "$fifo"

    # monitor_pid_controls has to run concurrently with the line-feeding
    # loop below, not before or after it -- so it's backgrounded here. QUIT
    # set inside that subshell can't cross back into this shell, so a
    # quitflag FILE stands in for it: the feeding loop checks for the file
    # each line instead of reading QUIT directly.
    if [[ "$src" == "-" ]]; then
        CALL_TIMEOUT=3600   # length unknown until it has all arrived
    else
        CALL_TIMEOUT=$(whole_text_timeout "$src")
    fi
    ( monitor_pid_controls "$spid"; [[ "$QUIT" -eq 1 ]] && : > "$quitflag" 2>/dev/null ) &
    typeset monitor_job=$!
    CALL_TIMEOUT=""

    typeset wpm="${RATE:-175}"

    feed_lines() {
        while IFS= read -r line; do
            [[ -f "$quitflag" ]] && break
            [[ "$line" == '#'* ]] && continue
            is_divider_line "$line" && continue
            [[ -z "$line" ]] && continue

            printf '%s\n' "$line"
            printf "%s\n" "$line" | voice_clean >&9 2>/dev/null

            typeset nwords pause
            nwords=$(printf '%s\n' "$line" | wc -w)
            pause=$(awk -v n="$nwords" -v wpm="$wpm" 'BEGIN { t = (n / wpm) * 60; if (t < 0.3) t = 0.3; printf "%.2f", t }')
            sleep "$pause"
        done
    }

    if [[ "$src" == "-" ]]; then
        feed_lines
    else
        feed_lines < "$src"
    fi

    exec 9>&-   # close the writer -- say/espeak-ng exits on FIFO EOF
    wait "$spid" 2>/dev/null
    wait "$monitor_job" 2>/dev/null
    [[ -f "$quitflag" ]] && QUIT=1
    rm -f "$fifo" "$quitflag"
}

run_test() {
    typeset -a SAY_ARGS

    SAY_ARGS=()
    case "$PLATFORM" in
        darwin) SAY_ARGS+=("-v" "$ENGLISH_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-r" "$DEFAULT_RATE") ;;
        linux)  SAY_ARGS+=("-v" "$ENGLISH_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-s" "$DEFAULT_RATE") ;;
    esac
    printf '\n'
    printf '%s\n' "English (${ENGLISH_DEFAULT_VOICE}): "
    printf '\n'
    printf '%s\n' "$TEST_EN"
    printf '\n'
    speak_text "$TEST_EN"

    SAY_ARGS=()
    case "$PLATFORM" in
        darwin) SAY_ARGS+=("-v" "$GERMAN_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-r" "$DEFAULT_RATE") ;;
        linux)  SAY_ARGS+=("-v" "$GERMAN_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-s" "$DEFAULT_RATE") ;;
    esac
    printf '\n'
    printf '%s\n' "German (${GERMAN_DEFAULT_VOICE}): "
    printf '\n'
    printf '%s\n' "$TEST_DE"
    printf '\n'
    speak_text "$TEST_DE"

    SAY_ARGS=()
    case "$PLATFORM" in
        darwin) SAY_ARGS+=("-v" "$SPANISH_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-r" "$DEFAULT_RATE") ;;
        linux)  SAY_ARGS+=("-v" "$SPANISH_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-s" "$DEFAULT_RATE") ;;
    esac
    printf '\n'
    printf '%s\n' "Spanish (${SPANISH_DEFAULT_VOICE}): "
    printf '\n'
    printf '%s\n' "$TEST_ES"
    printf '\n'
    speak_text "$TEST_ES"

    SAY_ARGS=()
    case "$PLATFORM" in
        darwin) SAY_ARGS+=("-v" "$FRENCH_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-r" "$DEFAULT_RATE") ;;
        linux)  SAY_ARGS+=("-v" "$FRENCH_DEFAULT_VOICE"); [[ -n "$DEFAULT_RATE" ]] && SAY_ARGS+=("-s" "$DEFAULT_RATE") ;;
    esac
    printf '\n'
    printf '%s\n' "French (${FRENCH_DEFAULT_VOICE}): "
    printf '\n'
    printf '%s\n' "$TEST_FR"
    printf '\n'
    speak_text "$TEST_FR"

    printf '\n'
    printf '%s\n' "speak -h will show the usage message."
    printf '\n'
    exit 0
}

# No arguments at all, or explicit -t: run the test.
[[ $# -eq 0 ]] && run_test
[[ "$1" == "-t" && $# -eq 1 ]] && run_test

# Parse all args in any order: whichever token isn't a recognized
# option (or its value) is taken as the input file/stdin marker.
while [[ $# -gt 0 ]]; do
    case "$1" in
        -v) VOICE="$2"; shift 2 ;;
        -r) RATE="$2"; shift 2 ;;
        -o) OUTFILE="$2"; shift 2 ;;
        -g)
            # -g optionally takes a voice name. Peek at the next token: if
            # it's not another option, not an existing file, AND doesn't
            # even look like a filename (looks_like_file), treat it as the
            # German voice name; otherwise use the default and leave that
            # token alone — it's the input file, found or not.
            if [[ -n "$2" && "$2" != -* && ! -f "$2" ]] && ! looks_like_file "$2"; then
                VOICE="$2"; LANG_FLAG="g"; shift 2
            else
                VOICE="$GERMAN_DEFAULT_VOICE"; LANG_FLAG="g"; shift 1
            fi
            ;;
        -e)
            # Same pattern as -g, but for English.
            if [[ -n "$2" && "$2" != -* && ! -f "$2" ]] && ! looks_like_file "$2"; then
                VOICE="$2"; LANG_FLAG="e"; shift 2
            else
                VOICE="$ENGLISH_DEFAULT_VOICE"; LANG_FLAG="e"; shift 1
            fi
            ;;
        -s)
            # Same pattern as -g/-e, but for Spanish.
            if [[ -n "$2" && "$2" != -* && ! -f "$2" ]] && ! looks_like_file "$2"; then
                VOICE="$2"; LANG_FLAG="s"; shift 2
            else
                VOICE="$SPANISH_DEFAULT_VOICE"; LANG_FLAG="s"; shift 1
            fi
            ;;
        -f)
            # Same pattern as -g/-e/-s, but for French.
            if [[ -n "$2" && "$2" != -* && ! -f "$2" ]] && ! looks_like_file "$2"; then
                VOICE="$2"; LANG_FLAG="f"; shift 2
            else
                VOICE="$FRENCH_DEFAULT_VOICE"; LANG_FLAG="f"; shift 1
            fi
            ;;
        -l) list_voices ;;
        -xl) list_languages ;;
        -h|--help) help ;;
        -p) PFLAG=1; shift ;;
        -n) NFLAG=1; shift ;;
        -c) CFLAG=1; shift ;;
        -x) XLANG="$2"; shift 2 ;;
        -b) BFLAG=1; shift ;;
        -L) LFLAG=1; shift ;;
        -q) QUICK=1; shift ;;
        -S)
            [[ $# -lt 2 ]] && usage
            STANZA_SPEC="$2"; shift 2 ;;
        -t) usage ;;   # -t only makes sense alone (handled above)
        -) INPUT="-"; shift ;;
        -*) usage ;;
        *) FILES+=("$1"); INPUT="$1"; shift ;;
    esac
done

[[ -z "$INPUT" ]] && usage

# --- Find the file(s) ---------------------------------------------------
# A bare filename (no "/") is checked in the CURRENT DIRECTORY first, then
# in each of $SPEAK_DIRS in order; the first match wins. A path with a
# "/" (./notes.txt, /full/path) is used exactly as given. A wildcard the
# shell left alone (quoted, or no match here) is tried in the current
# directory, then in ALL of $SPEAK_DIRS; a name found in two of those
# folders counts once, from the earlier folder.
#
# Arrays are only ever walked by value, never by index -- see
# speak_lines_synced for why.
typeset -a MATCHES
typeset -i MATCH_COUNT=0
typeset _f _d _m _before _seen _ifs

add_match() {
    [[ -f "$1" ]] || return
    MATCHES+=("$1")
    MATCH_COUNT=$(( MATCH_COUNT + 1 ))
}

not_found() {
    if [[ -d "$1" ]]; then
        printf '%s\n' "Error: '$1' is a directory, not a text file." >&2
        exit 1
    fi
    printf '%s\n' "Error: '$1' not found. Looked in:" >&2
    case "$1" in
        */*) printf '%s\n' "  ${1%/*}/" >&2 ;;
        *)
            printf '%s\n' "  $PWD  (current directory)" >&2
            for _d in "${SPEAK_DIRS[@]}"; do
                if [[ -d "$_d" ]]; then
                    printf '%s\n' "  $_d" >&2
                else
                    printf '%s\n' "  $_d  (folder missing)" >&2
                fi
            done
            ;;
    esac
    exit 1
}

if [[ "$INPUT" != "-" ]]; then
    for _f in "${FILES[@]}"; do
        _before=$MATCH_COUNT
        if [[ -f "$_f" ]]; then
            add_match "$_f"
        else
            # IFS is emptied so a space in a name does not split it.
            _ifs="$IFS"; IFS=
            for _m in $_f; do add_match "$_m"; done
            if [[ "$_f" != */* && $MATCH_COUNT -eq $_before ]]; then
                _seen="/"
                for _d in "${SPEAK_DIRS[@]}"; do
                    for _m in "$_d"/$_f; do
                        [[ "$_seen" == *"/${_m##*/}/"* ]] && continue
                        [[ -f "$_m" ]] && _seen="$_seen${_m##*/}/"
                        add_match "$_m"
                    done
                done
            fi
            IFS="$_ifs"
        fi
        [[ $MATCH_COUNT -eq $_before ]] && not_found "$_f"
    done
fi

# --- Choose file(s), then stanza(s) --------------------------------------
# Whatever is chosen ends up as one plain file in INPUT, so every mode
# below (-p, -n, -c, -x, -b, -o, -L) works on it without knowing about
# stanzas at all.
typeset PICKS="" CAN_ASK=0
typeset -i STANZA_COUNT=0 _n
[[ "$HAVE_TTY" -eq 1 && -t 1 && -z "$QUICK" ]] && CAN_ASK=1

make_work_file() {
    WORK_FILE=$(mktemp "${TMPDIR:-/tmp}/speak_text.XXXXXX") || exit 1
}

if [[ "$INPUT" == "-" ]]; then
    # stdin can only be read once; looping or picking needs a copy.
    if [[ -n "$LFLAG" || -n "$STANZA_SPEC" ]]; then
        make_work_file
        cat > "$WORK_FILE"
        INPUT="$WORK_FILE"
    fi
elif [[ $MATCH_COUNT -eq 1 ]]; then
    for _m in "${MATCHES[@]}"; do INPUT="$_m"; done
else
    if [[ "$CAN_ASK" -ne 1 ]]; then
        printf '%s\n' "Error: $MATCH_COUNT files match -- name just one:" >&2
        for _m in "${MATCHES[@]}"; do printf '%s\n' "  $_m" >&2; done
        exit 1
    fi
    printf '\n%s\n' "$(ui "$MATCH_COUNT files match:" "Coinciden $MATCH_COUNT archivos:")"
    _n=0
    for _m in "${MATCHES[@]}"; do
        _n=$(( _n + 1 ))
        printf '  %d) %s\n' "$_n" "$_m"
    done
    while :; do
        speak_ask "$(ui "Which file(s)? 3, 2-4, 5- or 1,3 (q = quit): " "Que archivo(s)? 3, 2-4, 5- o 1,3 (q = salir): ")"
        case "$REPLY_TEXT" in q|Q) exit 0 ;; esac
        PICKS=$(speak_expand_picks "$REPLY_TEXT" "$MATCH_COUNT") && break
        printf '%s\n' "$(ui "Invalid selection." "Seleccion invalida.")"
    done
    case "$PICKS" in
        *" "*)
            # Several files: read them in full, one after another.
            make_work_file
            for _d in $(printf '%s\n' "$PICKS" | tr ' ' '\n'); do
                _n=0
                for _m in "${MATCHES[@]}"; do
                    _n=$(( _n + 1 ))
                    [[ $_n -eq $_d ]] && { cat "$_m"; printf '\n'; } >> "$WORK_FILE"
                done
            done
            INPUT="$WORK_FILE"
            [[ -z "$STANZA_SPEC" ]] && STANZA_SPEC="all"
            ;;
        *)
            _n=0
            for _m in "${MATCHES[@]}"; do
                _n=$(( _n + 1 ))
                [[ $_n -eq $PICKS ]] && INPUT="$_m"
            done
            ;;
    esac
    PICKS=""
fi

if [[ "$INPUT" != "-" && "$STANZA_SPEC" != "all" ]]; then
    STANZA_COUNT=$(speak_stanzas count "$INPUT")
    if [[ -n "$STANZA_SPEC" ]]; then
        PICKS=$(speak_expand_picks "$STANZA_SPEC" "$STANZA_COUNT") || {
            printf '%s\n' "Error: -S $STANZA_SPEC doesn't fit -- this text has $STANZA_COUNT stanza(s). Use 3, 2-4, 5-, 1,3 or all." >&2
            exit 1
        }
    elif [[ $STANZA_COUNT -gt 1 && "$CAN_ASK" -eq 1 ]] && is_poem "$INPUT"; then
        printf '\n%s\n' "$(speak_stanzas title "$INPUT")"
        speak_stanzas list "$INPUT"
        while :; do
            speak_ask "$(ui "Which stanza(s)? 3, 2-4, 5- or 1,3 (Enter = whole text, q = quit): " "Que estrofa(s)? 3, 2-4, 5- o 1,3 (Enter = todo, q = salir): ")"
            case "$REPLY_TEXT" in
                "") break ;;
                q|Q) exit 0 ;;
            esac
            PICKS=$(speak_expand_picks "$REPLY_TEXT" "$STANZA_COUNT") && break
            printf '%s\n' "$(ui "Invalid selection." "Seleccion invalida.")"
        done
        ASKED=1
    fi
    if [[ -n "$PICKS" ]]; then
        _m="$WORK_FILE"
        make_work_file
        speak_stanzas pick "$INPUT" $(printf '%s\n' "$PICKS" | tr ' ' '\n') > "$WORK_FILE"
        [[ -n "$_m" ]] && rm -f "$_m"
        INPUT="$WORK_FILE"
    fi
fi

# --- Ask for whatever the command line left out ---------------------------
# Enter takes the default, q quits. An option given on the command line
# answers its question in advance. Piped text is never asked about: the
# keyboard is not where the text comes from.
ask_yes_no() {   # ask_yes_no "question" y|n -- true for yes
    while :; do
        speak_ask "$1"
        case "${REPLY_TEXT:-$2}" in
            [Yy]*|[Ss]|[Ss][Ii]) return 0 ;;
            [Nn]*) return 1 ;;
            q|Q) exit 0 ;;
        esac
    done
}

if [[ "$CAN_ASK" -eq 1 && "$INPUT" != "-" && ${#FILES[@]} -gt 0 ]]; then
    if [[ -z "$VOICE" ]]; then
        ASKED=1
        while [[ -z "$VOICE" ]]; do   # no default: ask until answered
            speak_ask "Language [e,g,s,f]: "
            case "$REPLY_TEXT" in
                [Ee]*) LANG_FLAG="e"; VOICE="$ENGLISH_DEFAULT_VOICE" ;;
                [Gg]*) LANG_FLAG="g"; VOICE="$GERMAN_DEFAULT_VOICE" ;;
                [Ss]*) LANG_FLAG="s"; VOICE="$SPANISH_DEFAULT_VOICE" ;;
                [Ff]*) LANG_FLAG="f"; VOICE="$FRENCH_DEFAULT_VOICE" ;;
                q|Q) exit 0 ;;
                *) printf '%s\n' "e = English, g = German, s = Spanish, f = French, q = quit" ;;
            esac
        done
    fi
    if [[ -z "$OUTFILE" ]]; then   # neither applies when saving to a file
        if [[ -z "$PFLAG" ]]; then
            ASKED=1
            ask_yes_no "$(ui "Show text while speaking [Yn]: " "Mostrar el texto al hablar [Sn]: ")" y && PFLAG=1
        fi
        if [[ -z "$LFLAG" ]]; then
            ASKED=1
            ask_yes_no "$(ui "Loop [yN]: " "Repetir sin parar [sN]: ")" n && LFLAG=1
        fi
    fi
    if [[ -z "$RATE" ]]; then
        ASKED=1
        while :; do
            speak_ask "$(ui "Words per minute [Enter = the voice's normal speed]: " "Palabras por minuto [Enter = velocidad normal de la voz]: ")"
            case "$REPLY_TEXT" in
                "") break ;;
                q|Q) exit 0 ;;
                *[!0-9]*|?????*) ;;
                *) [[ "$REPLY_TEXT" -ge 50 && "$REPLY_TEXT" -le 720 ]] && { RATE="$REPLY_TEXT"; break; } ;;
            esac
            printf '%s\n' "$(ui "A number from 50 to 720, please." "Un numero de 50 a 720, por favor.")"
        done
    fi
elif [[ -n "$QUICK" && -z "$OUTFILE" ]]; then
    PFLAG=1   # the default answer to "Show text while speaking"
fi
[[ -n "$ASKED" ]] && printf '\n'

[[ -n "$VOICE" && -n "$LANG_FLAG" ]] && check_lang_match "$LANG_FLAG" "$VOICE"

# --- Translation (-x) setup ----------------------------------------------
typeset XENABLED=0
typeset SOURCE_CODE="auto"
typeset TARGET_CODE=""
typeset TARGET_VOICE=""
typeset -a TRANS_SAY_ARGS

if [[ -n "$XLANG" ]]; then
    if ! command -v trans >/dev/null 2>&1; then
        printf '%s\n' "Error: -x needs translate-shell (the 'trans' command), which isn't installed."
        printf '%s\n' "  macOS: brew install translate-shell"
        printf '%s\n' "  Linux: sudo apt install translate-shell"
        exit 1
    fi

    case "$LANG_FLAG" in
        g) SOURCE_CODE="de" ;;
        e) SOURCE_CODE="en" ;;
        s) SOURCE_CODE="es" ;;
        f) SOURCE_CODE="fr" ;;
        *) SOURCE_CODE="auto" ;;
    esac

    TARGET_CODE=$(resolve_lang_code "$XLANG")

    if validate_target_lang "$TARGET_CODE" "$XLANG"; then
        case "$TARGET_CODE" in
            en) TARGET_VOICE="$ENGLISH_DEFAULT_VOICE" ;;
            de) TARGET_VOICE="$GERMAN_DEFAULT_VOICE" ;;
            es) TARGET_VOICE="$SPANISH_DEFAULT_VOICE" ;;
            fr) TARGET_VOICE="$FRENCH_DEFAULT_VOICE" ;;
            *)
                # No known default voice for this target on this platform.
                # On Linux, espeak-ng's voice names ARE language codes, so
                # the target code itself usually works directly as a voice.
                # On macOS there's no equivalent shortcut, so TARGET_VOICE
                # stays blank and 'say' falls back to its system default.
                [[ "$PLATFORM" == "linux" ]] && TARGET_VOICE="$TARGET_CODE"
                ;;
        esac

        if [[ -n "$PFLAG" && -z "$OUTFILE" && -z "$NFLAG" ]]; then
            XENABLED=1
        else
            printf '%s\n' "Note: -x only works in plain -p mode (no -n, no -o) -- ignoring -x for this run." >&2
        fi
    fi
    # else: validate_target_lang already printed the warning and the
    # list of available languages; XENABLED stays 0, so the file is
    # still spoken normally, just without translation.
fi

# -x takes priority over -c: translation needs the line-by-line loop
# that -c replaces, so if both were given, drop -c with a note rather
# than silently ignoring the translation.
if [[ "$XENABLED" -eq 1 && -n "$CFLAG" ]]; then
    printf '%s\n' "Note: -x and -c don't combine -- using the block loop for translation (clicks included); ignoring -c for this run." >&2
    CFLAG=""
fi

# -b only means anything alongside a translation that's actually going
# to happen.
if [[ -n "$BFLAG" && "$XENABLED" -ne 1 ]]; then
    printf '%s\n' "Note: -b only applies together with -x (translation) -- ignoring -b for this run." >&2
    BFLAG=""
fi

if [[ -n "$CFLAG" ]]; then
    if [[ -z "$PFLAG" || -n "$OUTFILE" || -n "$NFLAG" ]]; then
        printf '%s\n' "Note: -c only applies in plain -p mode (no -n, no -o) -- ignoring -c for this run." >&2
        CFLAG=""
    fi
fi

if [[ -n "$LFLAG" && -n "$OUTFILE" ]]; then
    printf '%s\n' "Note: -L (loop) makes no sense when saving to a file with -o -- ignoring -L." >&2
    LFLAG=""
fi

typeset -a SAY_ARGS
[[ -n "$VOICE" ]] && SAY_ARGS+=("-v" "$VOICE")
if [[ -n "$RATE" ]]; then
    case "$PLATFORM" in
        darwin) SAY_ARGS+=("-r" "$RATE") ;;
        linux)  SAY_ARGS+=("-s" "$RATE") ;;
    esac
fi

if [[ -n "$OUTFILE" ]]; then
    case "$PLATFORM" in
        darwin)
            case "$OUTFILE" in
                *.m4a) SAY_ARGS+=("-o" "$OUTFILE" "--file-format=m4af" "--data-format=aac") ;;
                *)     SAY_ARGS+=("-o" "$OUTFILE") ;;
            esac
            ;;
        linux)
            # espeak-ng only writes WAV. If the name doesn't end in .wav,
            # say so plainly and switch the extension rather than silently
            # producing a mislabeled file.
            case "$OUTFILE" in
                *.wav) ;;
                *)
                    printf '%s\n' "Note: Linux (espeak-ng) only saves .wav files — saving as ${OUTFILE}.wav instead."
                    OUTFILE="${OUTFILE}.wav"
                    ;;
            esac
            SAY_ARGS+=("-w" "$OUTFILE")
            ;;
    esac
fi

# Keep a Bluetooth output awake for the whole reading (see
# start_audio_keepalive). Not needed when only writing an audio file.
[[ -z "$OUTFILE" ]] && start_audio_keepalive

recite() {   # one full pass over INPUT, in whichever mode was asked for
if [[ "$XENABLED" -eq 1 ]]; then
    # Translation is already gated to plain -p mode (no -n, no -o) back
    # where XENABLED was set, and -c was already dropped above if both
    # were given -- so this always reaches here instead of the ordinary
    # -p loop below.
    read_all_lines "$INPUT"
    if [[ -n "$BFLAG" ]]; then
        speak_translate_blocks
    else
        speak_translate_whole
    fi
elif [[ -n "$PFLAG" && -z "$OUTFILE" && -z "$NFLAG" && -n "$CFLAG" ]]; then
    # Click-free, line-synced streaming: one persistent say/espeak-ng
    # process for the whole file instead of one per line. See
    # speak_lines_streamed above for the sync-estimate tradeoff.
    speak_lines_streamed "$INPUT"
elif [[ -n "$PFLAG" && -z "$OUTFILE" && -z "$NFLAG" ]]; then
    # Line-by-line sync: print each line right before speaking it.
    # Both 'say' and 'espeak-ng' block until they finish a line, so
    # printing-then-speaking in the same loop iteration keeps the two
    # in step naturally.
    # Good for memorization/follow-along reading — not for natural listening,
    # since there's a beat between lines (and, without -c, a click too).
    #
    # The brief sleep after each line matters beyond pacing: macOS's speech
    # synthesis audio session can clip the start of the next utterance if a
    # new 'say' call fires the instant the previous one's process exits --
    # the OS hasn't finished releasing the audio session yet. Without this
    # gap, back-to-back lines (as in a -L loop) can
    # intermittently drop a word or an entire line, with no error printed
    # since nothing actually failed -- the audio was just clipped. Confirmed
    # this isn't tied to any one voice (happens with plain Anna, not just
    # Anna (Premium)), so the fix belongs here rather than in voice choice.
    if [[ "$INPUT" == "-" ]]; then
        while IFS= read -r line; do
            printf '%s\n' "$line"
            if [[ -n "$line" && "$line" != '#'* ]] && ! is_divider_line "$line"; then
                speak_text "$line"
                line_gap
            fi
            [[ "$QUIT" -eq 1 ]] && break
        done
    else
        while IFS= read -r line; do
            printf '%s\n' "$line"
            if [[ -n "$line" && "$line" != '#'* ]] && ! is_divider_line "$line"; then
                speak_text "$line"
                line_gap
            fi
            [[ "$QUIT" -eq 1 ]] && break
        done < "$INPUT"
    fi
elif [[ -n "$PFLAG" ]]; then
    # -p combined with -o or -n: skip the line-by-line pausing. Either
    # saving to one continuous audio file, or you explicitly asked for
    # a natural, uninterrupted reading (-n) — so print the whole text up
    # front, then speak it as a single continuous pass.
    printf '\n'
    if [[ "$INPUT" == "-" ]]; then
        tee /dev/stdout | speak_stdin
    else
        cat "$INPUT"
        printf '\n'
        speak_file "$INPUT"
    fi
else
    if [[ "$INPUT" == "-" ]]; then
        speak_stdin
    else
        speak_file "$INPUT"
    fi
fi
}

[[ -n "$LFLAG" ]] && printf '%s\n\n' "$(ui "Looping -- space to pause, q to quit." "Repitiendo sin parar -- espacio para pausar, q para salir.")"

while :; do
    recite
    [[ -z "$LFLAG" || "$QUIT" -eq 1 ]] && break
    printf '\n'
    line_gap
    [[ "$QUIT" -eq 1 ]] && break
done

if [[ -n "$OUTFILE" ]]; then
    printf '%s\n' "Saved audio to: $OUTFILE"
fi

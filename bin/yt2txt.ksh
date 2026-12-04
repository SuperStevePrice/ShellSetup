#!/bin/ksh
# yt2txt.ksh — fetch a video's captions and save them as plain text,
#              named after the video's title.
#
# Usage:  yt2txt [-l lang] [-o name] [-d dir] [-u] URL|VIDEO_ID
#   YouTube: accepts watch?v=, youtu.be/, /shorts/, /live/, /embed/ URLs
#   (playlist and timestamp tails are ignored) or a bare 11-character id.
#   Other sites (MSN, Vimeo, news sites, …): any URL yt-dlp supports is
#   passed through as given.
#   QUOTE THE URL if it contains & or ? — otherwise the shell cuts it at
#   the & and runs the command in the background.
#   -l lang   caption language (default: en; also matches regional variants
#             such as en-US, en-GB; e.g. de for German)
#   -o name   output base name (default: the video title, filename-safe,
#             trimmed to ~80 chars, e.g. Your_Mind_Isn_t_What_You_Think_...)
#   -d dir    output directory (default: $YT2TXT_DIR, else ~/Documents)
#   -u        upgrade yt-dlp first (brew on macOS, pipx/pip on Linux)
#
# Output: <dir>/<name>.txt. An existing file is never overwritten; a
#         numeric suffix (_2, _3, …) is added instead.
# Needs:  yt-dlp; ffmpeg for sites whose captions are not VTT (e.g. MSN's TTML).

lang=en
name=""
outdir=${YT2TXT_DIR:-$HOME/Documents}
upgrade=0

usage() {
    print -u2 "Usage: ${0##*/} [-l lang] [-o name] [-d dir] [-u] URL|VIDEO_ID"
    print -u2 "       (put the URL in quotes if it contains & or ?)"
    exit 1
}

while getopts ":l:o:d:u" opt; do
    case $opt in
        l) lang=$OPTARG ;;
        o) name=$OPTARG ;;
        d) outdir=$OPTARG ;;
        u) upgrade=1 ;;
        *) usage ;;
    esac
done
shift $((OPTIND - 1))
(( $# == 1 )) || usage
url=$1

# --- YouTube: pull the 11-char video id; other sites: use the URL as is ----
id=""
case $url in
    *youtu.be/*)                          id=${url##*youtu.be/} ;;
    *youtube.com/*[?\&]v=*)               id=${url##*[?\&]v=} ;;
    *youtube.com/shorts/*)                id=${url##*/shorts/} ;;
    *youtube.com/live/*)                  id=${url##*/live/} ;;
    *youtube.com/embed/*|*youtube-nocookie.com/embed/*)
                                          id=${url##*/embed/} ;;
    *youtube.com/*)
        print -u2 "Cannot find a video id in: $url"; exit 1 ;;
    http://*|https://*)                   ;;   # non-YouTube: pass through
    [A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-][A-Za-z0-9_-])
                                          id=$url ;;   # bare 11-char id
    *)  print -u2 "Not a URL or YouTube video id: $url"; exit 1 ;;
esac

if [[ -n $id ]]; then
    id=${id%%['&?#/']*}
    [[ $id == @(???????????) ]] || { print -u2 "Bad video id '$id' from: $url"; exit 1; }
    clean="https://www.youtube.com/watch?v=$id"   # drops &list=… so no playlist
    fallback="yt_$id"
    langs=$lang                 # YouTube: exact code only (see below)
else
    clean=$url
    fallback="video_$(date +%Y%m%d_%H%M%S)"
    langs="$lang,$lang-[A-Za-z][A-Za-z]"   # other sites: also en-US, en-GB, …
fi

mkdir -p "$outdir" || { print -u2 "Cannot create $outdir"; exit 1; }

# --- Optional upgrade (answers brew's y/n prompt automatically) ------------
if (( upgrade )); then
    if whence brew >/dev/null; then
        print "Upgrading yt-dlp via brew…"
        print y | brew upgrade yt-dlp
    elif whence pipx >/dev/null; then
        pipx upgrade yt-dlp
    else
        python3 -m pip install -U yt-dlp --user
    fi
fi

whence yt-dlp >/dev/null || { print -u2 "yt-dlp not found. Install it first."; exit 1; }

# --- Fetch captions into a scratch dir, named by title ---------------------
# --restrict-filenames gives ASCII, no spaces (umlauts → ae/oe/ue etc.);
# %(title).80B caps the name at 80 bytes.
# Languages: YouTube gets the exact code only — any wider pattern (even
# "en-[A-Z][A-Z]", since yt-dlp matches case-insensitively) also pulls in
# YouTube's auto-translations (en-ja, en-de-DE, …) and triggers HTTP 429.
# Other sites (e.g. MSN, which labels captions "en-US") get regional variants.
# Formats: VTT when offered, else whatever exists, converted to VTT (ffmpeg).
tmp=$(mktemp -d "${TMPDIR:-/tmp}/yt2txt.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT

print "Fetching $lang captions from $clean …"
convert=""
whence ffmpeg >/dev/null && convert="--convert-subs vtt"
yt-dlp --no-playlist --skip-download \
       --write-subs --write-auto-subs \
       --sub-langs "$langs" --sub-format "vtt/best" $convert \
       --restrict-filenames \
       -o "$tmp/%(title).80B" "$clean" || {
    print -u2 "yt-dlp failed. Try again with -u to upgrade yt-dlp."
    exit 1
}

# Prefer the exact language, then a regional variant.
vtt=$(ls "$tmp"/*.$lang.vtt 2>/dev/null | head -1)
[[ -n $vtt ]] || vtt=$(ls "$tmp"/*.vtt 2>/dev/null | head -1)
if [[ -z $vtt ]]; then
    if ls "$tmp"/* >/dev/null 2>&1 && [[ -z $convert ]]; then
        print -u2 "Captions found, but not in VTT. Install ffmpeg (brew install ffmpeg) to convert them."
    else
        print -u2 "No '$lang' captions available for this video."
    fi
    exit 1
fi

if [[ -z $name ]]; then
    name=${vtt##*/}             # Title_Words.en-US.vtt
    name=${name%.vtt}           # Title_Words.en-US
    name=${name%.*}             # Title_Words
    name=${name%%+([_-])}       # trim trailing _ or - left by truncation
    [[ -z $name ]] && name=$fallback
fi

# --- Never overwrite: add _2, _3, … if needed ------------------------------
out="$outdir/$name.txt"
n=2
while [[ -e $out ]]; do
    out="$outdir/${name}_$n.txt"
    (( n++ ))
done

# --- VTT → plain text: drop headers/timestamps/cue numbers/tags, dedupe ----
grep -v -e '^WEBVTT' -e '-->' -e '^Kind:' -e '^Language:' -e '^[[:space:]]*$' \
        -e '^[0-9][0-9]*$' "$vtt" |
    sed -e 's/<[^>]*>//g' -e 's/&amp;/\&/g' -e 's/&gt;/>/g' -e 's/&lt;/</g' |
    awk '!seen[$0]++' > "$out"

print "Done: $out ($(wc -w < "$out" | tr -d ' ') words)"

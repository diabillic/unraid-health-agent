#!/bin/bash
# Exercises deploy/unraid/userscripts-report.php on a Linux host with php (run on Unraid):
#   ssh root@unraid 'bash -s' < tests/unraid/check-delete.sh   (with the script piped in as /tmp/r.php first)
# Builds a scratch download tree under /tmp, points a copy of the reporter at it, checks every refusal.
set -u
T=/tmp/dltest; rm -rf $T; mkdir -p "$T/dl/tv" "$T/dl/torrents" "$T/dl/music/Album" "$T/dl/torrents/Recent"
sed "s#/boot/config/unraid-agent/downloads.conf#$T/conf#" /tmp/r.php > $T/r.php
printf '# test\n%s/dl min_age:music=1\n%s/other 1 min_age=3\n' "$T" "$T" > $T/conf
mkdir -p "$T/dl/tv/Old/sub" "$T/dl/tv/New" "$T/dl/tv/.hidden" "$T/other"
echo data > "$T/dl/tv/Old/sub/a.mkv"; echo x > "$T/dl/tv/Old/b.nfo"; ln -s /etc "$T/dl/tv/Old/etclink"
echo t > "$T/dl/torrents/Game (v2) x.nup"; echo n > "$T/dl/tv/New/c.mkv"; ln -s /etc "$T/dl/tv/Link"
touch -h -d '10 days ago' "$T/dl/tv/Old" "$T/dl/tv/Old/sub" "$T/dl/tv/Old/sub/a.mkv" "$T/dl/tv/Old/b.nfo" "$T/dl/tv/Old/etclink" "$T/dl/torrents/Game (v2) x.nup" "$T/dl/tv/Link"
enc() { printf '{"root":"%s","path":"%s"}' "$1" "$2" | base64 -w0 | tr '+/' '-_'; }
run() { SSH_ORIGINAL_COMMAND="$1" php $T/r.php; }
fail=0
expect() {  # name, command, regex
  out=$(run "$2"); if [[ "$out" =~ $3 ]]; then echo "ok   $1"; else echo "FAIL $1: ${out:0:160}"; fail=1; fi
}
expect "report default"       "report" '"scripts":.*"downloads":'
expect "unknown verb"         "rm -rf /" '"error":"unknown command"'
expect "too recent"           "delete $(enc $T/dl tv/New)" '"deleted":false,"reason":"[^"]*changed'
expect "dotdot"               "delete $(enc $T/dl ../x)" '"deleted":false'
expect "category itself"      "delete $(enc $T/dl tv)" '"deleted":false'
expect "hidden"               "delete $(enc $T/dl tv/.hidden)" '"deleted":false'
expect "symlink top"          "delete $(enc $T/dl tv/Link)" '"deleted":false'
expect "root not configured"  "delete $(enc /tmp tv/Old)" '"deleted":false'
expect "bad token"            "delete !!" '"error":"unknown command"'
expect "old item"             "delete $(enc $T/dl tv/Old)" '"deleted":true,"bytes":[0-9]+,"files":3'
[ -e "$T/dl/tv/Old" ] && { echo "FAIL old item still there"; fail=1; }
[ -d /etc ] || { echo "FAIL followed a symlink"; fail=1; }
expect "spaces and parens"    "delete $(enc $T/dl 'torrents/Game (v2) x.nup')" '"deleted":true'
echo m > "$T/dl/music/Album/a.flac"; echo r > "$T/dl/torrents/Recent/r.bin"
touch -d '2 days ago' "$T/dl/music/Album/a.flac" "$T/dl/music/Album" "$T/dl/torrents/Recent/r.bin" "$T/dl/torrents/Recent"
expect "category min_age:music=1" "delete $(enc $T/dl music/Album)" '"deleted":true'
expect "other category keeps 7"   "delete $(enc $T/dl torrents/Recent)" '"deleted":false,"reason":"[^"]*minimum 7'
touch -d '4 days ago' "$T/other/f"
expect "depth 1 + min_age=3"  "delete $(enc $T/other f)" '"deleted":true'
rm -rf $T /tmp/r.php
exit $fail

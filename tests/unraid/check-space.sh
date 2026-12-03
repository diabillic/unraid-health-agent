#!/bin/bash
# Exercises the "space" command of deploy/unraid/userscripts-report.php on a Linux host with php:
#   ssh root@unraid 'cat > /tmp/r.php' < deploy/unraid/userscripts-report.php
#   ssh root@unraid 'bash -s' < tests/unraid/check-space.sh
# Works in a scratch tree under /tmp and removes it.
set -u
T=/tmp/sptest; rm -rf $T; mkdir -p "$T/data/movies/A (2020)/sub" "$T/data/personal/secret" "$T/data/tv/.hidden"
sed "s#/boot/config/unraid-agent/space.conf#$T/conf#" /tmp/r.php > $T/r.php
head -c 100000 /dev/urandom > "$T/data/movies/A (2020)/a.mkv"; head -c 100000 /dev/urandom > "$T/data/movies/A (2020)/sub/b.mkv"
head -c 100000 /dev/urandom > "$T/data/tv/loose.mkv"; echo x > "$T/data/personal/secret/p"; ln -s /etc "$T/data/movies/link"
echo x > "$T/data/300"; echo x > "$T/data/movies/$(printf 'bad\xff')"
sync
run() { SSH_ORIGINAL_COMMAND="${1:-space}" php $T/r.php; }
fail=0
expect() { if [[ "$(run "${3:-space}")" =~ $2 ]]; then echo "ok   $1"; else echo "FAIL $1: $(run "${3:-space}" | head -c 300)"; fail=1; fi; }
refuse() { if [[ "$(run)" =~ $2 ]]; then echo "FAIL $1"; fail=1; else echo "ok   $1"; fi; }
expect "no conf"            '^\{"configured":false\}$'
printf '# test\n%s/data/\nexclude=personal\n' "$T" > $T/conf
expect "name and no error"  '"configured":true,"name":"data".*"error":null'
expect "whole title summed" '"movies/A \(2020\)":\[2[0-9]{5},2\]'
expect "file in a folder"   '"tv/loose.mkv":\[1[0-9]{5},1\]'
expect "hidden counted"     '"tv/.hidden":\[0,0\]'
expect "top-level file"     '"300":\[[0-9]+,1\]'
expect "link not followed"  '"movies/link":\[[0-9]+,1\]'
refuse "excluded folder"    'personal|secret'
expect "path not chosen by caller" '"error":"unknown command"' 'space /etc'
run | php -r 'exit(json_decode(stream_get_contents(STDIN)) ? 0 : 1);' && echo "ok   valid JSON" || { echo "FAIL JSON"; fail=1; }
printf '%s/gone\n' "$T" > $T/conf
expect "missing share"      '"items":\{\},"error":"the share is not there"'
rm -rf $T /tmp/r.php
exit $fail

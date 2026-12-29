# SPDX-FileCopyrightText: The helm-charts Authors
# SPDX-License-Identifier: 0BSD
# shellcheck shell=bash

# Tests of hack/vendor-fetch.sh: the real curl against a local perl server that
# gives one scripted answer per request and repeats the last one.
helper="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/hack/vendor-fetch.sh"
failures=0
work="$(mktemp -d)"
server=""
stop_server() {
  [ -z "$server" ] || { kill "$server" && wait "$server"; } 2>/dev/null || true
  server=""
}
trap 'stop_server; rm -rf "$work"' EXIT

# Answers: a status code (200 carries the body "ok"), "cut" (a body shorter than
# its Content-Length), "drop" (closed without an answer) and "stall". Each
# request's Authorization header is appended to the log, "-" when absent.
cat >"$work/server.pl" <<'PERL'
use strict; use warnings; use IO::Socket::INET;
my ($port_file, $log, @answers) = @ARGV;
my $listener = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Listen => 5) or die "listen: $@";
open my $p, '>', "$port_file.tmp" or die; print $p $listener->sockport; close $p;
rename "$port_file.tmp", $port_file or die;
my @held;
while (my $c = $listener->accept) {
  my $auth = '-';
  while (my $line = <$c>) { $auth = $1 if $line =~ /^Authorization: (.*?)\r?$/i; last if $line =~ /^\r?$/; }
  open my $l, '>>', $log or die; print $l "$auth\n"; close $l;
  my $answer = @answers > 1 ? shift @answers : $answers[0];
  if ($answer eq 'stall') { push @held, $c; next }
  if ($answer eq 'cut') { print $c "HTTP/1.1 200 OK\r\nContent-Length: 1000\r\nConnection: close\r\n\r\npartial" }
  elsif ($answer ne 'drop') {
    my $body = $answer eq '200' ? 'ok' : 'error page';
    print $c "HTTP/1.1 $answer Scripted\r\nContent-Length: ", length $body, "\r\nConnection: close\r\n\r\n$body";
  }
  close $c;
}
PERL

# expect NAME WANT SETTINGS ANSWERS [CURL_ARGUMENT...] compares "exit code,
# requests, body" of one fetch; the body counts only when the fetch succeeded.
expect() {
  local name="$1" want="$2" settings="$3" answers="$4" dir got rc=0 body=""
  shift 4
  dir="$(mktemp -d "$work/case.XXXXXX")"
  # shellcheck disable=SC2086
  perl "$work/server.pl" "$dir/port" "$dir/log" $answers &
  server=$!
  for _ in $(seq 100); do [ -s "$dir/port" ] && break; sleep 0.05; done
  # An empty HOME and no_proxy keep the developer's curl configuration out.
  # shellcheck disable=SC2016
  HOME="$dir" CURL_HOME="$dir" no_proxy='*' bash -euo pipefail -c '
    . "$1"; fetch_pause=0; eval "$2"; url="$3" file="$4"; shift 4; fetch "$url" "$file" "$@"' \
    bash "$helper" "$settings" "http://127.0.0.1:$(cat "$dir/port")/file" "$dir/out" "$@" 2>"$dir/err" || rc=$?
  stop_server
  [ "$rc" -ne 0 ] || body="$(cat "$dir/out")"
  got="$rc $(wc -l <"$dir/log" | tr -d ' ') $body"
  last_error="$(tail -n 1 "$dir/err")"
  last_auth="$(tail -n 1 "$dir/log")"
  check "$name" "$want" "$got"
}

check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: want [$2], got [$3]"
    failures=$((failures + 1))
  fi
}

expect "a 503 is retried" "0 2 ok" "" "503 200"
expect "a 429 is retried" "0 2 ok" "" "429 200"
expect "a dropped connection is retried" "0 2 ok" "" "drop 200"
expect "a cut body is replaced, never prepended" "0 2 ok" "" "cut 200"
expect "a stalled answer is retried" "0 2 ok" "fetch_request_limit=1" "stall 200"
expect "a lasting 503 fails after five requests" "22 5 " "" "503"
case "$last_error" in
  "curl: (22)"*503*) check "a lasting 503 ends with the message of curl" "" "" ;;
  *) check "a lasting 503 ends with the message of curl" "curl: (22) ... 503" "$last_error" ;;
esac
expect "a 404 is asked for once" "22 1 " "" "404 200"
expect "a 403 is asked for once" "22 1 " "" "403 200"
expect "no pause passes the total limit" "22 1 " "fetch_pause=30 fetch_total_limit=10" "503"
expect "a stall ends at the total limit" "28 1 " "fetch_total_limit=1" "stall"
expect "curl arguments reach every request" "0 2 ok" "" "503 200" -H "Authorization: Bearer test"
check "the retried request carries the header" "Bearer test" "$last_auth"

[ "$failures" -eq 0 ] || exit 1

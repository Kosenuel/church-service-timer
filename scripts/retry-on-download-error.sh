#!/usr/bin/env bash
# Runs a build command, and runs it again after a wait when it failed because
# a download was refused or cut off (for example Maven Central answering
# "429 Too Many Requests"). A failure for any other reason, such as a compile
# error, is not retried: it fails at once, as before.
#
#   scripts/retry-on-download-error.sh flutter build apk --release
#
# Up to three tries, waiting 60 seconds and then 180 seconds between them.
set -uo pipefail

waits=(60 180)
tries=$(( ${#waits[@]} + 1 ))
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

# What a refused or interrupted download looks like in Gradle's and
# Flutter's output.
pattern='Too Many Requests|status code (429|5[0-9][0-9])|Could not (GET|HEAD) |Gradle threw an error while downloading artifacts|Connection (reset|refused|timed out)|Read timed out|Remote host terminated the handshake'

for (( n = 1; n <= tries; n++ )); do
  "$@" 2>&1 | tee "$log"
  status=${PIPESTATUS[0]}
  if (( status == 0 )); then exit 0; fi
  if (( n == tries )); then exit "$status"; fi
  if ! grep -Eq "$pattern" "$log"; then
    echo "Not a download error: not trying again."
    exit "$status"
  fi
  wait=${waits[$(( n - 1 ))]}
  echo "::warning::A download was refused or cut off (try $n of $tries). Trying again in $wait seconds."
  sleep "$wait"
done

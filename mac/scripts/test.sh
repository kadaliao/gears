#!/bin/bash
# Run the package's tests and print only what matters.
set -uo pipefail
cd "$(dirname "$0")/../Packages/GearsKit"
log=$(mktemp)
swift test >"$log" 2>&1
status=$?
grep -E "error:|warning:|recorded an issue|failed after|Test run with|unexpected signal" "$log" | cut -c1-300 | sort -u
rm -f "$log"
exit $status

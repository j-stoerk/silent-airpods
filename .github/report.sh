#!/bin/bash
# Shows the errors of a failed step on the run's page: report.sh <title> <log file>
found=$(grep -E "error:|failed -|Fatal error|failed \(" "$2" | sed "s|$PWD/||g" | sort -u | head -n 25 | cut -c1-300)
[ -n "$found" ] || found=$(tail -n 25 "$2" | cut -c1-300)
echo "$found"
message=${found//'%'/'%25'}
message=${message//$'\n'/'%0A'}
echo "::error title=$1::$message"

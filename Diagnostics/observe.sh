#!/bin/sh
# Compare with the 20-second no-frame window used for the 2vuy trial.
set -eu
uvc=$1
"$uvc" --stream
for second in $(seq 1 20); do
    echo "sample $second"
    report=$("$uvc")
    printf '%s\n' "$report" | grep ' 81:'
    sleep 1
done

#!/bin/bash
# The real-world recovery path: a test is rejected at submit, its qsub options
# are fixed, and the run is repeated with -resume.  Only the repaired test may
# be submitted; the other two come from the cache.  The first run has a rejected
# test, so this needs a Nextflow without the hang (26.11.0-edge); on 25.04.7 and
# 26.04.6 it hangs in run1.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row fixme "$BADPE" >> "$CSV"; csv_row good2 "$GOOD" >> "$CSV"
    nf_run run1 || return 1
    check_report 3 1 2 || return 1
    new_csv                                   # the repaired input
    csv_row good1 "$GOOD" >> "$CSV"; csv_row fixme "$GOOD" >> "$CSV"; csv_row good2 "$GOOD" >> "$CSV"
    nf_run run2 -resume || return 1
    echo "run1 submitted $(submitted run1) job(s); run2 submitted $(submitted run2), cached $(cached run2) (expected 2 / 1 / 2)"
    [ "$(submitted run1)" -eq 2 ] && [ "$(submitted run2)" -eq 1 ] && [ "$(cached run2)" -eq 2 ] \
        || { echo "WRONG: -resume should rerun only the repaired test"; return 1; }
    check_report 3 0 3
}
run_test body

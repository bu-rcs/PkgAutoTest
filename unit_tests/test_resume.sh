#!/bin/bash
# -resume with nothing changed: no job is resubmitted, every task is taken from
# the cache, and the report is identical.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row good2 "$GOOD" >> "$CSV"
    nf_run run1 || return 1
    check_report 2 0 2 || return 1
    cp "$(report_file)" first_report.csv
    nf_run run2 -resume || return 1
    echo "run1 submitted $(submitted run1) job(s); run2 submitted $(submitted run2), cached $(cached run2) (expected 2 / 0 / 2)"
    [ "$(submitted run1)" -eq 2 ] && [ "$(submitted run2)" -eq 0 ] && [ "$(cached run2)" -eq 2 ] \
        || { echo "WRONG: -resume did not reuse the cached tasks"; return 1; }
    diff -q first_report.csv "$(report_file)" > /dev/null \
        || { echo "WRONG: report changed after -resume"; return 1; }
    check_report 2 0 2
}
run_test body

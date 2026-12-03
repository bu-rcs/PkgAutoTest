#!/bin/bash
# Control: two valid tests.  Nextflow must finish and the report must have both
# rows PASSED.  If this fails, the harness (not the pipeline) is broken.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row good2 "$GOOD" >> "$CSV"
    nf_run run1 || return 1
    check_report 2 0 2
}
run_test body

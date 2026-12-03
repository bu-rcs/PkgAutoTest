#!/bin/bash
# The hang of the 2026-12-01 cron run (nextflow-io/nextflow#7893): one of four
# tests is rejected at submit and ignored (errorStrategy ignore).  A fixed
# Nextflow ends on its own and the report has 4 rows, the rejected test as
# NO_RESULT.  Nextflow 25.04.7 and 26.04.6 hang here; 26.11.0-edge does not.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row badpe "$BADPE" >> "$CSV"
    csv_row good2 "$GOOD" >> "$CSV"; csv_row good3 "$GOOD" >> "$CSV"
    nf_run run1 || return 1
    check_report 4 1 3
}
run_test body

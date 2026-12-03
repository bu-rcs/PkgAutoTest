#!/bin/bash
# PkgAutoTest issue #48: the only test is rejected at submit (an invalid #$ -pe
# directive).  A fixed Nextflow ends on its own with a 1-row report whose row is
# NO_RESULT.  Nextflow 25.04.7 and 26.04.6 hang here; 26.11.0-edge does not.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row badpe "$BADPE" >> "$CSV"
    nf_run run1 || return 1
    check_report 1 1 0
}
run_test body

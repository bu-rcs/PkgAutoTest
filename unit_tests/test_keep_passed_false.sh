#!/bin/bash
# --keep_passed false: the test directory of a PASSED test is deleted, a FAILED
# test's directory is kept.  Two passing tests and one failing test.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row good2 "$GOOD" >> "$CSV"
    csv_row failer "$GOOD" fail >> "$CSV"
    nf_run run1 --keep_passed false || return 1
    check_report 3 0 2 || return 1
    check_test_dirs false
}
run_test body

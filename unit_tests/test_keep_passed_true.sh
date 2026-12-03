#!/bin/bash
# --keep_passed true: the copied test directory of every test is kept in its
# work dir, passed or failed.  Two passing tests and one failing test.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row good2 "$GOOD" >> "$CSV"
    csv_row failer "$GOOD" fail >> "$CSV"
    nf_run run1 --keep_passed true || return 1
    check_report 3 0 2 || return 1
    check_test_dirs true
}
run_test body

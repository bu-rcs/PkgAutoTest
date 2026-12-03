#!/bin/bash
# Issue #55: a test dir holding a file the test user cannot read makes the first
# step (cp -r of the test dir) fail.  The module must still appear in the report,
# as a FAILED row (test never ran), and the other tests must be unaffected.
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row unreadable "$GOOD" unreadable >> "$CSV"
    nf_run run1 || return 1
    check_no_failed_tasks run1 || return 1
    check_report 2 0 1 || return 1
    grep -q ', FAILED, unreadable/1.0,' "$(report_file)" \
        || { echo "WRONG: unreadable/1.0 is not a FAILED row in the report"; return 1; }
    echo "unreadable/1.0 is reported as FAILED, as intended"
}
run_test body

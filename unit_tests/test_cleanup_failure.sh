#!/bin/bash
# Issue #54: with --keep_passed false a passing test's directory is deleted as the
# last step.  If that rm fails, the passed result must still reach the report
# (it used to be dropped because the failed rm became the task's exit status).
source "$(dirname "$0")/lib/common.sh" "$@"

body() {
    new_csv
    csv_row good1 "$GOOD" >> "$CSV"; csv_row locked "$GOOD" locked >> "$CSV"
    nf_run run1 --keep_passed false || return 1
    check_no_failed_tasks run1 || return 1
    check_report 2 0 2 || return 1
    grep -q ', PASSED, locked/1.0,' "$(report_file)" \
        || { echo "WRONG: locked/1.0 is not a PASSED row in the report"; return 1; }
    echo "locked/1.0 is reported as PASSED although its cleanup rm failed"
}
run_test body

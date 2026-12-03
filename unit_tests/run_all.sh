#!/bin/bash
#
# Run the unit tests (unit_tests/test_*.sh), one script per test, and print a
# summary.  Exit status 0 = every test passed, 1 = at least one failed.
#
# Usage: unit_tests/run_all.sh [-s] [-p pkgtest.nf] [-t SECONDS] [-k] [-l] [test ...]
#   test   names without test_ and .sh (e.g. resume); default: all of them
#   -l     list the tests and what they check
#   -s -p -t -k  as for every test script, see lib/common.sh
# Run one test alone with: unit_tests/test_resume.sh [options]
#
# Pick the Nextflow version with NEXTFLOW=/path/to/nextflow.  Tests that rely on
# the ignored-submit-error hang being fixed (rejected_*, resume_after_fix) FAIL
# on Nextflow releases that still have it; see README.md.

source "$(dirname "$0")/lib/common.sh" "$@"
shift $((OPTIND-1))

if [ $LIST -eq 1 ]; then
    for t in "$UT_DIR"/test_*.sh; do
        n=$(basename "$t" .sh); printf '%-26s %s\n' "${n#test_}" "$(sed -n '2s/^# *//p' "$t")"
    done
    exit 0
fi

if [ $# -gt 0 ]; then
    TESTS=(); for n in "$@"; do TESTS+=("$UT_DIR/test_$n.sh"); done
else
    TESTS=("$UT_DIR"/test_*.sh)
fi
for t in "${TESTS[@]}"; do [ -x "$t" ] || { echo "no such test: $t" >&2; exit 2; }; done

# Options are passed on explicitly so every test sees the same settings.
FLAGS=(-p "$PIPELINE" -t "$TIMEOUT"); [ $REAL -eq 1 ] && FLAGS+=(-s); [ $KEEP -eq 1 ] && FLAGS+=(-k)
export UT_NF_VERSION; UT_NF_VERSION=$(nf_version)
echo "pipeline: $PIPELINE"
echo "nextflow: $NF ($UT_NF_VERSION)"
echo "executor: $EXECUTOR_DESC"

pass=0; fail=0; summary=""
for t in "${TESTS[@]}"; do
    n=$(basename "$t" .sh); n=${n#test_}
    echo
    "$t" "${FLAGS[@]}"; rc=$?
    if [ $rc -eq 0 ]; then pass=$((pass+1)); summary+="  PASS  $n"$'\n'
    else fail=$((fail+1)); summary+="  FAIL  $n"$'\n'; fi
done
echo; echo "Summary: $pass passed, $fail failed"; printf '%s' "$summary"
[ $fail -eq 0 ]

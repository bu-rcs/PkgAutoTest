#!/bin/bash
#
# Reproduce the "Nextflow never finishes after an ignored submit error" hang
# (today's cron run, nextflow-io/nextflow#7893; PkgAutoTest issue #48) without
# SGE, and report whether a given pkgtest.nf survives it.
#
# How: a fake qsub/qstat (hang_repro/fakebin) go first on PATH, so the real
# `sge` executor runs.  The fake qsub rejects any script asking for the parallel
# environment "nonexistent_pe" - the same trigger issue #48 used on a real
# cluster - and runs everything else as a background job.  A test is "rejected
# at submit" by putting `-pe nonexistent_pe 4` in its qsub_options.
#
# Each case runs the pipeline under `timeout`.  Expected behaviour of a FIXED
# pipeline: it ends on its own, and the report has one row per input row with
# the rejected test as NO_RESULT.  Exit status 0 = every case behaved that
# way, 1 = at least one case HUNG or produced a wrong report.
#
# With -s the fake qsub/qstat are NOT used: the same cases submit real jobs to
# the real SGE (each valid test is a tiny `echo Passed` job with h_rt=10min,
# charged to -P $PROJECT, default rcstest).  SGE itself rejects the
# "nonexistent_pe" tests at submit.  The scratch dir must be visible from the
# compute nodes, so it is made under <repo>/temp (git-ignored) instead of $TMPDIR.
#
# Usage: hang_repro/run_hang_test.sh [-s] [-p pkgtest.nf] [-t SECONDS] [-k] [case ...]
#   cases: control  rejected_among_passing  rejected_only      (default: all)
#     control                 all tests valid - must finish (checks the harness)
#     rejected_among_passing  1 of 4 rejected at submit - today's cron hang
#     rejected_only           the single test is rejected - issue #48's repro
#   -p  pipeline to test (default: ../nextflow/pkgtest.nf next to this script)
#   -s  submit to the real SGE instead of the fake one (see above)
#   -t  seconds to wait before calling it a hang (default 150; 600 with -s,
#       since real jobs queue)
#   -k  keep the scratch directory
# Environment: NEXTFLOW (nextflow binary; default: nextflow on PATH, else the
#   25.04.7 module's), WORKROOT (where scratch dirs are made; default $TMPDIR).

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PIPELINE="$HERE/../nextflow/pkgtest.nf"
TIMEOUT=""
KEEP=0
REAL=0
while getopts "p:t:ks" o; do
    case $o in
        s) REAL=1 ;;
        p) PIPELINE=$(readlink -f "$OPTARG") ;;
        t) TIMEOUT=$OPTARG ;;
        k) KEEP=1 ;;
        *) sed -n '2,/^$/p' "$0"; exit 2 ;;
    esac
done
shift $((OPTIND-1))
[ -n "$TIMEOUT" ] || { [ $REAL -eq 1 ] && TIMEOUT=600 || TIMEOUT=150; }
CASES=${*:-control rejected_among_passing rejected_only}

NF=${NEXTFLOW:-$(command -v nextflow || echo /share/pkg.8/nextflow/25.04.7/install/bin/nextflow)}
[ -x "$NF" ] || { echo "nextflow not found; set NEXTFLOW=/path/to/nextflow" >&2; exit 2; }
[ -f "$PIPELINE" ] || { echo "pipeline not found: $PIPELINE" >&2; exit 2; }
# Nextflow needs Java 17+.  The SCC nextflow module sets NXF_JAVA_HOME; do the
# same if it is not already set so the script works without the module loaded.
if [ -z "$NXF_JAVA_HOME" ] && [ -d /share/pkg.8/java/21.0.4/install/jdk-21.0.4 ]; then
    export NXF_JAVA_HOME=/share/pkg.8/java/21.0.4/install/jdk-21.0.4
fi

if [ $REAL -eq 1 ]; then
    command -v qsub > /dev/null || { echo "-s needs a real qsub on PATH" >&2; exit 2; }
    mkdir -p "$HERE/../temp"
    DEFAULT_ROOT="$HERE/../temp"
    FAKEPATH=""
else
    DEFAULT_ROOT="${TMPDIR:-/tmp}"
    FAKEPATH="$HERE/fakebin:"
fi
SCRATCH=$(mktemp -d "${WORKROOT:-$DEFAULT_ROOT}/hang_repro.XXXXXX") || exit 2
[ $KEEP -eq 1 ] || trap 'rm -rf "$SCRATCH"' EXIT
echo "pipeline: $PIPELINE"
echo "nextflow: $NF ($($NF -version 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -m1 'version'))"
echo "scratch:  $SCRATCH"
[ $REAL -eq 1 ] && echo "executor: REAL SGE, project ${PROJECT:-rcstest}" || echo "executor: fake qsub/qstat"

# One fake module tree: <name>/1.0/test/test.qsub that prints Passed.
make_module() {   # name -> echoes the test_path
    local d="$SCRATCH/pkg/$1/1.0/test"
    mkdir -p "$d"
    printf '#!/bin/bash\n#$ -P rcstest\necho Passed\n' > "$d/test.qsub"
    echo "$d/test.qsub"
}
csv_row() {       # name qsub_options
    printf '%s,1.0,%s/1.0,%s/pkg,tester,01/01/26,misc,none,%s,%s\n' \
        "$1" "$1" "$SCRATCH" "$(make_module "$1")" "$2"
}
HEADER='module_name,version,module_name_version,module_pkg_dir,module_installer,module_install_date,module_category,module_prereqs,test_path,qsub_options'

GOOD="-l h_rt=0:10:00"   # qsub_options of a valid test

build_csv() {     # case -> csv path, expected row count on stdout of caller via global
    local f="$SCRATCH/$1.csv"
    echo "$HEADER" > "$f"
    case $1 in
        control)
            csv_row good1 "$GOOD" >> "$f"; csv_row good2 "$GOOD" >> "$f"; EXPECT_ROWS=2; EXPECT_NO_RESULT=0 ;;
        rejected_among_passing)
            csv_row good1 "$GOOD" >> "$f"; csv_row badpe "-pe nonexistent_pe 4" >> "$f"
            csv_row good2 "$GOOD" >> "$f"; csv_row good3 "$GOOD" >> "$f"; EXPECT_ROWS=4; EXPECT_NO_RESULT=1 ;;
        rejected_only)
            csv_row badpe "-pe nonexistent_pe 4" >> "$f"; EXPECT_ROWS=1; EXPECT_NO_RESULT=1 ;;
        *) echo "unknown case $1" >&2; return 1 ;;
    esac
    CSV=$f
}

run_case() {
    local c=$1 dir="$SCRATCH/run_$1"
    build_csv "$c" || return 2
    mkdir -p "$dir" && cd "$dir" || return 2
    export FAKE_SGE_STATE="$dir/fake_sge_state"
    echo; echo "=== $c: $EXPECT_ROWS test(s), $EXPECT_NO_RESULT rejected at submit; timeout ${TIMEOUT}s"
    local t0=$SECONDS
    PATH="$FAKEPATH$PATH" timeout -k 15 "$TIMEOUT" \
        "$NF" -log "$dir/nextflow.log" run "$PIPELINE" --csv_input "$CSV" --executor sge \
        --project "${PROJECT:-rcstest}" \
        > "$dir/stdout.txt" 2>&1 < /dev/null
    local rc=$? secs=$((SECONDS - t0))
    # tidy up anything the hung run left behind
    pkill -f "$dir/work" 2>/dev/null

    if [ $rc -eq 124 ] || [ $rc -eq 137 ]; then
        echo "HUNG: still running after ${TIMEOUT}s (killed by this script)."
        echo "    tasks completed before the hang: $(grep -c 'Task completed >' "$dir/nextflow.log") of $EXPECT_ROWS"
        grep -h 'Error is ignored' "$dir/nextflow.log" | head -n 1 | cut -c1-200 | sed 's/^/    /'
        grep -ho 'pendingCount=[0-9]*' "$dir/nextflow.log" | tail -n 1 | sed 's/^/    at kill: /'
        return 1
    fi
    echo "Nextflow ended by itself after ${secs}s (exit $rc)."
    local report; report=$(ls "$dir"/report_*.csv 2>/dev/null | head -n 1)
    if [ -z "$report" ]; then
        echo "WRONG: no report_*.csv was written"; return 1
    fi
    local rows nores
    rows=$(($(wc -l < "$report") - 1)); nores=$(grep -c NO_RESULT "$report")
    echo "report: $rows row(s), $nores NO_RESULT (expected $EXPECT_ROWS / $EXPECT_NO_RESULT)"
    if [ "$rows" -ne "$EXPECT_ROWS" ] || [ "$nores" -ne "$EXPECT_NO_RESULT" ]; then
        echo "WRONG: report does not match the input"; return 1
    fi
    echo "OK"; return 0
}

fail=0
for c in $CASES; do
    ( run_case "$c" ); rc=$?
    [ $rc -eq 0 ] && summary+="  PASS  $c"$'\n' || { summary+="  FAIL  $c"$'\n'; fail=1; }
done
echo; echo "Summary:"; printf '%s' "$summary"
[ $KEEP -eq 1 ] && echo "kept: $SCRATCH"
exit $fail

#!/bin/bash
# Shared helpers for the unit tests.  Every test script starts with
#
#     source "$(dirname "$0")/lib/common.sh" "$@"
#
# which parses the options below, finds Nextflow and Java, and defines the
# helpers; the test then defines a function and hands it to run_test.
#
# Options (same for every test script and for run_all.sh):
#   -s         submit to the REAL SGE instead of the fake qsub/qstat
#   -p FILE    pipeline to test (default: ../nextflow/pkgtest.nf)
#   -t SECONDS how long one Nextflow run may take before it is called a hang
#              (default 150; 600 with -s, since real jobs queue)
#   -k         keep the scratch directory
#   -l         (run_all.sh only) list the tests
# Environment: NEXTFLOW (nextflow binary; default: nextflow on PATH, else the
#   25.04.7 module's), PROJECT (-P for real jobs, default rcstest), WORKROOT
#   (where scratch dirs go; default $TMPDIR, or <repo>/temp with -s).

UT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
REPO_DIR=$(cd "$UT_DIR/.." && pwd)
PIPELINE="$REPO_DIR/nextflow/pkgtest.nf"
TIMEOUT=""; KEEP=0; REAL=0; LIST=0
OPTIND=1
while getopts "p:t:ksl" _o; do
    case $_o in
        s) REAL=1 ;;
        p) PIPELINE=$(readlink -f "$OPTARG") ;;
        t) TIMEOUT=$OPTARG ;;
        k) KEEP=1 ;;
        l) LIST=1 ;;
        *) sed -n '2,/^$/p' "${BASH_SOURCE[0]}" >&2; exit 2 ;;
    esac
done
[ -n "$TIMEOUT" ] || { [ $REAL -eq 1 ] && TIMEOUT=600 || TIMEOUT=150; }

NF=${NEXTFLOW:-$(command -v nextflow || echo /share/pkg.8/nextflow/25.04.7/install/bin/nextflow)}
[ -x "$NF" ] || { echo "nextflow not found; set NEXTFLOW=/path/to/nextflow" >&2; exit 2; }
[ -f "$PIPELINE" ] || { echo "pipeline not found: $PIPELINE" >&2; exit 2; }
# Nextflow needs Java 17+.  The SCC nextflow module sets NXF_JAVA_HOME; do the
# same if it is not already set so the tests work without the module loaded.
if [ -z "$NXF_JAVA_HOME" ] && [ -d /share/pkg.8/java/21.0.4/install/jdk-21.0.4 ]; then
    export NXF_JAVA_HOME=/share/pkg.8/java/21.0.4/install/jdk-21.0.4
fi
nf_version() {
    "$NF" -version 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -m1 'version' | xargs
}

if [ $REAL -eq 1 ]; then
    command -v qsub > /dev/null || { echo "-s needs a real qsub on PATH" >&2; exit 2; }
    mkdir -p "$REPO_DIR/temp"      # compute nodes must see the scratch dir
    DEFAULT_ROOT="$REPO_DIR/temp"
    FAKEPATH=""
    EXECUTOR_DESC="REAL SGE, project ${PROJECT:-rcstest}"
else
    DEFAULT_ROOT="${TMPDIR:-/tmp}"
    FAKEPATH="$UT_DIR/fakebin:"
    EXECUTOR_DESC="fake qsub/qstat"
fi

# ---- fixtures ---------------------------------------------------------------

HEADER='module_name,version,module_name_version,module_pkg_dir,module_installer,module_install_date,module_category,module_prereqs,test_path,qsub_options'
GOOD="-l h_rt=0:10:00"        # qsub_options of a valid test
BADPE="-pe nonexistent_pe 4"  # rejected at submit, as in issue #48

# One fake module tree per name: <name>/1.0/test/test.qsub.  Kinds:
#   pass (default)  prints Passed
#   fail            prints Error, which the pipeline reports as FAILED while the
#                   Nextflow task itself succeeds
#   unreadable      passes, but the test dir holds a file nobody can read, so the
#                   pipeline's first step (cp -r of the test dir) fails (issue #55)
#   locked          passes, but leaves a non-writable directory behind, so the
#                   cleanup rm -rf of --keep_passed false fails (issue #54)
make_module() {   # name [kind] -> echoes the test_path
    local d="$SCRATCH/pkg/$1/1.0/test" word=Passed
    [ "$2" = fail ] && word=Error
    mkdir -p "$d"
    printf '#!/bin/bash\n#$ -P rcstest\n' > "$d/test.qsub"
    [ "$2" = locked ] && printf 'mkdir locked && echo x > locked/file && chmod 555 locked\n' >> "$d/test.qsub"
    printf 'echo %s\n' "$word" >> "$d/test.qsub"
    [ "$2" = unreadable ] && { echo secret > "$d/secret"; chmod 000 "$d/secret"; }
    echo "$d/test.qsub"
}
csv_row() {       # name qsub_options [kind]
    printf '%s,1.0,%s/1.0,%s/pkg,tester,01/01/26,misc,none,%s,%s\n' \
        "$1" "$1" "$SCRATCH" "$(make_module "$1" "$3")" "$2"
}
new_csv() { CSV="$SCRATCH/input.csv"; echo "$HEADER" > "$CSV"; }

# ---- running Nextflow -------------------------------------------------------

# nf_run LABEL [extra nextflow-run args...]: run the pipeline on $CSV in the
# current directory under `timeout`.  Returns 0 if Nextflow ended by itself,
# 1 if it had to be killed (a hang).  Output goes to LABEL.out / LABEL.log.
nf_run() {
    local label=$1; shift
    local t0=$SECONDS
    PATH="$FAKEPATH$PATH" timeout -k 15 "$TIMEOUT" \
        "$NF" -log "$PWD/$label.log" run "$PIPELINE" --csv_input "$CSV" --executor sge \
        --project "${PROJECT:-rcstest}" "$@" \
        > "$PWD/$label.out" 2>&1 < /dev/null
    local rc=$?
    SECS=$((SECONDS - t0))
    pkill -f "$PWD/work" 2>/dev/null     # anything a hung run left behind
    if [ $rc -eq 124 ] || [ $rc -eq 137 ]; then
        echo "HUNG ($label): still running after ${TIMEOUT}s (killed by this script)."
        echo "    tasks completed before the hang: $(grep -c 'Task completed >' "$label.log")"
        grep -h 'Error is ignored' "$label.log" | head -n 1 | cut -c1-200 | sed 's/^/    /'
        grep -ho 'pendingCount=[0-9]*' "$label.log" | tail -n 1 | sed 's/^/    at kill: /'
        return 1
    fi
    echo "Nextflow ended by itself ($label) after ${SECS}s (exit $rc)."
    return 0
}

# ---- assertions -------------------------------------------------------------

report_file() { ls "$PWD"/report_*.csv 2>/dev/null | head -n 1; }

# check_report ROWS NO_RESULT [PASSED]: the report has one row per input row,
# the expected number of NO_RESULT rows and, if given, of PASSED rows.
check_report() {
    local report rows nores passed
    report=$(report_file)
    [ -n "$report" ] || { echo "WRONG: no report_*.csv was written"; return 1; }
    rows=$(($(wc -l < "$report") - 1)); nores=$(grep -c NO_RESULT "$report")
    passed=$(grep -c ', PASSED,' "$report")
    echo "report: $rows row(s), $nores NO_RESULT, $passed PASSED (expected $1 / $2 / ${3:-any})"
    [ "$rows" -eq "$1" ] && [ "$nores" -eq "$2" ] && { [ -z "$3" ] || [ "$passed" -eq "$3" ]; } && return 0
    echo "WRONG: report does not match the input"; return 1
}

# check_no_failed_tasks LABEL: no Nextflow task failed (and was ignored).  A
# failed task means Nextflow could not create the environment to run the test;
# a problem in a module's own files or test must be a FAILED/PASSED row instead.
check_no_failed_tasks() {
    local n; n=$(grep -c 'Error is ignored' "$1.log")
    echo "tasks that failed and were ignored: $n (expected 0)"
    [ "$n" -eq 0 ] && return 0
    grep -h 'Error is ignored' "$1.log" | cut -c1-200 | sed 's/^/    /'
    echo "WRONG: a task failed, so its row was never published"; return 1
}

submitted() { grep -c 'submitted process' "$1.log"; }    # jobs submitted in run LABEL
cached()    { grep -c 'Cached process' "$1.log"; }       # tasks reused by -resume

# check_test_dirs true|false: the copied test dir (<workdir>/test) of a PASSED
# test exists iff --keep_passed was true; a FAILED test's dir always exists.
check_test_dirs() {
    python3 -I - "$(report_file)" "$1" <<'PY'
import csv, os, sys
report, keep = sys.argv[1], sys.argv[2] == 'true'
bad = 0
for r in csv.DictReader(open(report), skipinitialspace=True):
    present = os.path.isdir(os.path.join(r['workdir'], 'test'))
    want = keep or r['test_result'] != 'PASSED'
    ok = present == want
    bad += not ok
    print(f"  {r['module']:10} {r['test_result']:7} test dir {'kept' if present else 'deleted':8}"
          f" expected {'kept' if want else 'deleted':8} {'ok' if ok else 'WRONG'}")
sys.exit(1 if bad else 0)
PY
}

# ---- test driver ------------------------------------------------------------

# run_test BODY_FUNCTION: make a scratch dir, run the function in it, print
# PASS/FAIL and exit 0/1.  The test name is the script name without test_/.sh.
run_test() {
    local body=$1 name
    name=$(basename "$0" .sh); name=${name#test_}
    SCRATCH=$(mktemp -d "${WORKROOT:-$DEFAULT_ROOT}/unit_test.XXXXXX") || exit 2
    # fixtures may be deliberately unreadable/undeletable: restore permissions first
    [ $KEEP -eq 1 ] || trap 'chmod -R u+rwx "$SCRATCH" 2>/dev/null; rm -rf "$SCRATCH"' EXIT
    mkdir -p "$SCRATCH/run" && cd "$SCRATCH/run" || exit 2
    export FAKE_SGE_STATE="$SCRATCH/run/fake_sge_state"
    echo "=== $name  [$EXECUTOR_DESC; timeout ${TIMEOUT}s per Nextflow run]"
    [ -n "$UT_NF_VERSION" ] || echo "nextflow: $(nf_version)"
    if "$body"; then
        echo "PASS  $name"; [ $KEEP -eq 1 ] && echo "kept: $SCRATCH"; exit 0
    fi
    echo "FAIL  $name"; [ $KEEP -eq 1 ] && echo "kept: $SCRATCH"; exit 1
}

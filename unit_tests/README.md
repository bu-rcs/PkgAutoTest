# Unit tests

Shell tests for `nextflow/pkgtest.nf`, one script per test, run by a master
script.  They need no SGE: a fake `qsub`/`qstat` (`fakebin/`) stand in for it
while the real `sge` executor runs.  `-s` runs the same tests against the real
SGE instead.

    unit_tests/run_all.sh                 # all tests, fake SGE
    unit_tests/run_all.sh -l              # list the tests
    unit_tests/run_all.sh resume keep_passed_false     # a selection
    unit_tests/test_resume.sh             # one test on its own
    unit_tests/run_all.sh -s              # real SGE jobs (project rcstest)
    unit_tests/run_all.sh -p /path/to/modified/pkgtest.nf -t 300 -k

Options (same for the master and every test): `-s` real SGE, `-p` pipeline file,
`-t` seconds before a Nextflow run counts as hung (150; 600 with `-s`), `-k` keep
the scratch dir.  Pick the Nextflow with `NEXTFLOW=/path/to/nextflow`.  Exit
status is 0 only if every test passed.

## Layout

| file | role |
|---|---|
| `run_all.sh` | master: runs `test_*.sh` (or the ones named), prints a summary |
| `test_<name>.sh` | one test each; a comment at the top says what it checks |
| `lib/common.sh` | option parsing, fixtures (`csv_row`, `make_module`), `nf_run`, assertions (`check_report`, `check_test_dirs`), `run_test` |
| `fakebin/qsub`, `qstat`, `qdel` | fake SGE; `qsub` rejects any script asking for the parallel environment `nonexistent_pe`, as real SGE does, and runs everything else as a background job |

To add a test: copy a `test_*.sh`, change the body, `chmod +x`.  The first
comment line is what `run_all.sh -l` shows.

## Tests

| test | what it checks |
|---|---|
| `control` | 2 valid tests finish, 2 PASSED rows (checks the harness itself) |
| `rejected_among_passing` | 1 of 4 tests rejected at submit: Nextflow ends, 4 rows, 1 `NO_RESULT` |
| `rejected_only` | the only test is rejected (issue #48's repro): Nextflow ends, 1 `NO_RESULT` row |
| `keep_passed_true` | `--keep_passed true`: every test dir is kept |
| `keep_passed_false` | `--keep_passed false`: passed tests' dirs deleted, the FAILED test's dir kept |
| `resume` | `-resume` with nothing changed: 0 jobs submitted, 2 tasks cached, same report |
| `resume_after_fix` | a rejected test is repaired and `-resume` reruns only it |

`rejected_*` and `resume_after_fix` cover the hang where Nextflow never ends
after SGE rejects a submission and `errorStrategy ignore` ignores it (cron run
2026-12-01, job 9044466; nextflow-io/nextflow#7893; PkgAutoTest issue #48).  A
test FAILS as "HUNG" if Nextflow is still running after `-t` seconds, and as
"WRONG" if it ends without a report that has one row per input row.  The CSVs
are generated at run time because `.gitignore` excludes `*.csv` and `test*/`.

## Results by Nextflow version (fake SGE)

| Nextflow | control | rejected_* | keep_passed_* | resume | resume_after_fix |
|---|---|---|---|---|---|
| 25.04.7 | pass | **hang** | pass | pass | **hang** |
| 26.04.6 | pass | **hang** | pass | pass | **hang** |
| 26.11.0-edge (pre-release) | pass | pass | pass | pass | pass |

On real SGE, SGE itself rejects the `nonexistent_pe` tests ("job rejected: the
requested parallel environment ... does not exist"); each valid test is a tiny
`echo Passed` job (`h_rt=10min`) and the scratch dir is made under `<repo>/temp/`
(git-ignored) so compute nodes can read it.  A hung test costs its full timeout.

The fix is nextflow-io/nextflow#7893 / PR #7894, first seen in 26.11.0-edge.  To
use it without installing anything under /share, point `NXF_HOME` at a scratch
dir and set `NXF_VER` for any existing launcher:

    NXF_HOME=temp/nxf_edge NXF_VER=26.11.0-edge \
      NEXTFLOW=/share/pkg.8/nextflow/26.04.6/install/bin/nextflow unit_tests/run_all.sh

The suite checks itself: breaking the pipeline on purpose (never deleting a test
dir, or `cache false`) makes `keep_passed_false` and the resume tests FAIL.

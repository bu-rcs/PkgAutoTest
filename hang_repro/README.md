# Hang reproducers

Reproduces the hang where Nextflow never finishes after a task's **submission**
is rejected and ignored (`errorStrategy ignore`): today's cron run
(`/projectnb/rcstest/cronjobs/2026_12_01_00_00`, job 9044466; upstream
nextflow-io/nextflow#7893) and PkgAutoTest issue #48 (invalid `#$ -pe`
directive).  No SGE needed: `fakebin/qsub` and `fakebin/qstat` stand in for it
while the real `sge` executor runs, and `fakebin/qsub` rejects any script that
asks for the parallel environment `nonexistent_pe`.

    hang_repro/run_hang_test.sh                      # all cases
    hang_repro/run_hang_test.sh -p /path/to/modified/pkgtest.nf rejected_only
    hang_repro/run_hang_test.sh -t 300 -k            # longer wait, keep scratch

| case | what | expected from a fixed pipeline |
|---|---|---|
| `control` | 2 valid tests | finishes, 2 rows (checks the harness) |
| `rejected_among_passing` | 1 of 4 rejected at submit | finishes, 4 rows, 1 `NO_RESULT` |
| `rejected_only` | the only test is rejected (#48's repro) | finishes, 1 row `NO_RESULT` |

A case FAILS if Nextflow is still running after `-t` seconds (default 150), or if
it ends without a report that has one row per input row.  `control` takes ~20 s.
The input CSVs are generated at run time, because `.gitignore` excludes `*.csv`
and `test*/`.

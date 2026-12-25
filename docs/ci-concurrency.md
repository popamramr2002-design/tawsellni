# CI concurrency: why main's group carries the commit

`ci.yml` runs on every push. Its concurrency group is:

```
group: ci-${{ github.ref }}${{ github.ref == 'refs/heads/main' && format('-{0}', github.sha) || '' }}
cancel-in-progress: ${{ github.ref != 'refs/heads/main' }}
```

Two facts make that shape necessary, and only the second one is obvious.

**A branch should cancel its own superseded runs.** A push to a branch that
already has a run in flight makes the older run worthless, and cancelling it
frees a runner.

**Main must never lose a run, and `cancel-in-progress: false` is not enough to
guarantee that.** It protects a run that is already executing. It does not
protect one that is still queued: GitHub keeps only the newest pending run in a
group, so a push that arrives while a main run waits for a runner cancels the
older one anyway, and the run is recorded as `completed cancelled` with
`jobs: []` - no job ever started.

That is not a cosmetic red mark. `Deploy Web` publishes the exact commit CI
passed, so a cancelled run means a commit reaches the deploy gate with no
verdict and the site stays where it was. On 25 Dec five main commits were
dropped that way (`9aa9441`, `c43a323`, `0bb3d4d`, `df6745a`, `2f14ba7`), each
within two minutes of the next push, and the live site fell behind the tip.

Carrying the commit in main's group removes the possibility: two pushes cannot
share a group, so no queued run can be superseded by a later commit. Every main
commit gets its own verdict. Branches keep the per-ref group.

If you change this line, the check is: push twice to main within a minute, and
confirm both CI runs reach `completed success` with a job that actually ran.

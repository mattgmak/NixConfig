# Pull request base rule

Read `<base>` from the project profile. `scripts/project-detect.sh --profile` prints the file.

The base is a user ruling. It holds even when a PR was opened against another branch earlier.
A wrong base hides work in the diff and changes the merge order, so fix the base at open time.

| Project | `<base>` |
|---|---|
| tcm | `mattmak/staging` |
| mono | `staging` |

Never target `main`.

## Check before you report a gate

```bash
gh pr view <n> --json baseRefName --jq .baseRefName
```

A base other than `<base>` is a fault. Retarget it with
`gh pr edit <n> --base <base>`, then read the base back.

## Stacking

A stacked PR keeps the same base. The parent PR sits in the body, not in the base.
The diff shrinks on its own when the parent merges.

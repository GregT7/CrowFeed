---
name: release-squash-push
description: >-
  Adds CrowFeed changes, commits them, squashes into the latest commit on the
  current release_crfd_* branch, and force-pushes that release branch. Use when
  the user asks to commit, squash, or force-push to the release branch.
disable-model-invocation: true
---

# Release squash and force-push

Ship the current work onto the current `release_crfd_*` branch as one rewritten tip commit, then force-push that branch.

## Hard rules

- Run this only when the user explicitly asks to add, commit, squash, or force-push to the release branch.
- Force-push only the current `release_crfd_*` branch. Never force-push `main` or `master`.
- Never update git config. Never skip hooks. Never use `--force`; use `--force-with-lease`.
- Never commit secrets (`.env`, keys, credentials).
- Commit messages stay `CRFD-X: relevant message`. Keep the CRFD number of the commit being squashed into, unless the user names a new ticket.

## Find the release branch

```bash
git fetch origin
git branch -r
```

Use the highest `origin/release_crfd_*` name. Today that is `release_crfd_1.2.0`. If the user named a different `release_crfd_*` branch, use that one.

## Workflow

1. Inspect `git status`, `git diff`, `git diff --staged`, and `git log -5 --oneline`.
2. If there is nothing to commit and the release tip is already what should ship, stop.
3. Check out the release branch, keeping local edits:

```bash
git checkout release_crfd_X.Y.Z
```

If checkout is blocked, stop and report the conflict. Do not discard work.

4. Fast-forward only when the local release branch is strictly behind origin:

```bash
git merge --ff-only origin/release_crfd_X.Y.Z
```

If local and origin have diverged, stop and report it. Do not reset away remote commits.

5. Stage the intended files. Do not stage unrelated files or secrets.

```bash
git add <paths>
```

6. Create a temporary commit on top of the release tip:

```bash
git commit -m "$(cat <<'EOF'
CRFD-X: relevant message

EOF
)"
```

7. Squash that new commit into the previous release-branch commit:

```bash
git reset --soft HEAD~1
git commit --amend -m "$(cat <<'EOF'
CRFD-X: relevant message

EOF
)"
```

The amended message describes the full squashed change.

8. Force-push only the release branch:

```bash
git push --force-with-lease origin release_crfd_X.Y.Z
```

If `--force-with-lease` is rejected, stop. Do not retry with `--force`.

9. Run `git status` and report the release branch, commit hash, and push result.

## Stop instead of continuing

- The user did not explicitly ask for this workflow
- The target is `main` or `master`
- The release branch cannot be identified
- Checkout, fast-forward, commit, or amend fails
- `--force-with-lease` is rejected

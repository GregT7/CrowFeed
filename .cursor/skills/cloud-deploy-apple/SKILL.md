---
name: cloud-deploy-apple
description: >-
  Builds, signs, and uploads the CrowFeed iPhone app to TestFlight from a macOS
  cloud agent so it can be installed on the phone. Use when the user asks to
  deploy to Apple, upload TestFlight, ship an iPhone build, or put CrowFeed on
  the iPhone.
---

# Deploy CrowFeed to Apple

Windows cannot build or sign the iPhone app. A macOS cloud agent clones GitHub, runs `deploy/upload_testflight.sh`, and uploads to TestFlight. The phone installs CrowFeed from the TestFlight app.

Bundle ID: `com.gregt7.crowfeed`. App Store Connect app ID from earlier uploads: `6853485015`.

## Hard rules

- Never print, paste, or log `ASC_KEY_ID`, `ASC_ISSUER_ID`, `APPLE_TEAM_ID`, `ASC_KEY_P8_BASE64`, or the `.p8` contents. Report only `set` or `missing`.
- Never take control of the user's PC. Do not use computer-use or desktop-control tools.
- Do not commit unless the user asked.
- Push only when the user asked to deploy. The cloud Mac cannot see unpushed commits.
- Do not change repo files on the cloud Mac unless the upload cannot succeed otherwise.

## Before upload

1. Confirm the user asked to deploy. If they only asked how, explain; do not upload.
2. Check `git status`, current branch, and whether that branch exists on `origin` at the commit to ship.
3. If the working tree has uncommitted app changes the user wants on the phone, stop and say those files are not in the build until committed.
4. If the branch is missing on GitHub or `origin` is behind, push with `-u` only because deploy was requested.
5. Prefer the branch the user named. If they say the combined phone build, use `release_crfd_1.1.0` when that is the current release branch.

## Launch the cloud Mac

The user asking to deploy to Apple is the explicit request for a cloud agent.

Use the Task tool:

- `subagent_type`: `generalPurpose`
- `environment`: `cloud`
- `cloud_base_branch`: the GitHub branch to ship
- `run_in_background`: true

The cloud prompt must tell the agent to:

1. Confirm macOS and the CrowFeed cloud environment.
2. `git fetch` and check out the named branch at the pushed commit.
3. Run `bash deploy/upload_testflight.sh --check`.
4. Run `bash deploy/upload_testflight.sh`.
5. Never print secret values.
6. Report version, build number, delivery UUID if shown, and App Store Connect processing state.

`--check` must print macOS, Flutter, all four secrets `set`, the App Store Connect app id, version, and next build number.

## Known upload failures

`APPLE_TEAM_ID` with leading or trailing whitespace makes Xcode use the wrong team. `--check` only tests that the secret is set. `deploy/asc_next_build.py` strips spaces; `deploy/upload_testflight.sh` uses the raw value. If archive fails on team lookup, trim the secret in the environment and retry. Do not print the value.

If automatic signing fails because this team has no registered iOS development devices, use the path that already worked: unsigned archive, App Store export with the API key, then `altool` upload. Do not invent a new signing setup.

If `ASC_KEY_P8_BASE64` does not decode to a private key, stop and say the secret is wrong. Do not ask the user to paste the key into chat.

## After upload

Apple still has to process the build. Wait until App Store Connect reports processing `VALID` (and internal TestFlight `READY_FOR_BETA_TESTING` when that field is available). Then tell the user to open TestFlight on the iPhone and install that version and build number.

If processing is `INVALID` or the upload failed, report the error text with secrets removed.

## Phone check

After install, CrowFeed should open on Live view. Dummy live view works without the machine. Real screens need the machine address on the same Wi-Fi.

## Cloud prompt template

```
Upload the CrowFeed iPhone app to TestFlight from branch BRANCH at commit SHA.

Do:
1. Confirm you are on macOS in the CrowFeed cloud environment.
2. git fetch and check out BRANCH at SHA.
3. Run bash deploy/upload_testflight.sh --check. Do not print secrets.
4. Run bash deploy/upload_testflight.sh.
5. If APPLE_TEAM_ID has surrounding whitespace, trim it in the environment and retry. Do not print the value.
6. If automatic signing fails because there is no registered development device, use an unsigned archive, App Store export with the API key, then altool upload. Do not change repo files unless the upload cannot succeed otherwise.
7. Confirm App Store Connect processing. Report version, build number, delivery UUID if shown, and processing state. Never print secret values.
```

# Validate the VS Code display sandbox

Run these on a machine whose user is signed in to `sbx` as a licensed member of a
Docker organization with AI Governance enforced. The same steps are the test plan
for each OS. Record results in the table at the end.

## 1. One-time setup on the machine

```sh
sbx version                                   # v0.56.0 or later
sbx settings set platform.allowExperimentalFeatures true
sbx settings set feature.sandbox-display true # --display is experimental
sbx policy ls | head -1                       # expect: Governance: Managed by <org>
```

Source kits (a local folder or a Git URL) are built on the host. On macOS with
Docker Desktop this needs a docker-container Buildx builder. Without Docker, sbx 0.56 builds them in a helper sandbox, `sbx-kit-builder`, which runs under your organization's network policy. Under our deny-by-default policy it was blocked from Docker Hub at startup (`sbx policy log sbx-kit-builder`), and the kit build failed. We tested this on macOS with Docker hidden. A kit published as an image is pulled rather than built.

The builder for Docker Desktop:

```sh
docker buildx create --name sbx-kits --driver docker-container
export BUILDX_BUILDER=sbx-kits
```

To use the kit straight from this repository, allow the source. The value replaces the whole list, so keep what you already allow:

```sh
sbx settings get kit.allowedSources
sbx settings set kit.allowedSources '["docker.io/","github.com/nickorefice/"]'
```

## 2. Create the sandbox

```sh
cp environments/user-defaults.sbxenv.yaml ~/.sbxenv.yaml
# To use a local copy of the kit instead of the Git URL, edit the kits entry,
#   e.g. /Users/<you>/sbx-vscode-display/kits/vscode-display-ext
cd ~/src/<a-repo-your-filesystem-policy-allows>
sbx env plan --name vsd-check
sbx env run --detach --name vsd-check
```

`sbx env run` shows the plan and asks you to approve it the first time.

## 3. Checks

| # | Check | How | Expected |
|---|---|---|---|
| 1 | Window | Look at the desktop | A VS Code window opens on the repository |
| 2 | Stays up | Wait two minutes | The window stays. `sbx ls` shows `running (detached)` |
| 3 | Claude Code extension | Open the Claude Code panel in that window, ask it something | It answers. No Workspace Trust prompt |
| 4 | Terminal is in the VM | VS Code terminal: `uname -n; id -u` | The sandbox name, then 1000 (the image has no `hostname` command) |
| 5 | Network policy | VS Code terminal: `curl -sI https://example.com` | HTTP 403. `sbx policy log vsd-check` lists it |
| 6 | No extension installs | Extensions view, search the Marketplace | Search fails. Marketplace is blocked by policy |
| 7 | Filesystem policy | `sbx env run --detach --name vsd-deny` from a folder outside your allowed paths | `mount policy denied: ... fs:mount:read denied` |
| 8 | Audit record | `scripts/validate.sh vsd-check` (macOS) or `scripts\validate.ps1 -Name vsd-check` (Windows) | 10 PASS lines, including the local audit DENY record |
| 9 | Review the work | Have Claude commit a change in the sandbox, then on the host: `git fetch sandbox-vsd-check` | The commit arrives under `refs/sandboxes/vsd-check/` for review |

Local audit files:
- macOS: `~/Library/Logs/com.docker.sandboxes/sandboxes/auditkit/`
- Windows: `%LOCALAPPDATA%\DockerSandboxes\sandboxes\logs\auditkit\`

Files move from `.tmp` to `.jsonl` after 5 minutes, 1000 events or 50 MiB.

## 4. Clean up

```sh
sbx stop vsd-check
sbx env rm --name vsd-check     # from the same repository folder
rm ~/.sbxenv.yaml               # if you don't want the defaults to stay
```

## Results

| Check | macOS, sbx v0.55.1 | macOS, sbx v0.56.0 | Windows 11 |
|---|---|---|---|
| 1, 2, 5, 6, 7, 8 | Passed 2026-12-08 with the environment file in this repository | Passed 2026-12-09 with the environment file | Not yet tested |
| 3 | Passed 2026-12-08 with the same kit created by `sbx create` | No Workspace Trust prompt and the extension activated. Its reply wasn't rechecked: the test sandbox's Claude sign-in had expired | Not yet tested |
| 4 | Passed 2026-12-08 with `sbx create` | Passed 2026-12-09 with the environment file, using `uname -n` (the image has no `hostname`) | Not yet tested |
| 9 | Passed 2026-12-08 with `sbx create` | The review path passed with a commit made in the sandbox by hand, not by the agent | Not yet tested |
| 8 from the Git URL at `v0.1.0` | Passed 2026-12-08 | Passed 2026-12-09 with `sbx create` (from the cached build) | Not yet tested |
| Uncached kit build with Buildx | First build took a few minutes | Built in 1m14s; validation 10 of 10 | Not applicable |
| Kit build without Docker | Not tested | Failed: `sbx-kit-builder` blocked from Docker Hub by the deny-by-default policy | Not yet tested |

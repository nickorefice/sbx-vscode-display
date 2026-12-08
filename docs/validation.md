# Validate the VS Code display sandbox

Run these on a machine whose user is signed in to `sbx` as a licensed member of a
Docker organization with AI Governance enforced. The same steps are the test plan
for each OS. Record results in the table at the end.

## 1. One-time setup on the machine

```sh
sbx version                                   # v0.55.1 or later
sbx settings set feature.sandbox-display true # --display is experimental
sbx policy ls | head -1                       # expect: Governance: Managed by <org>
```

Source kits (a local folder or a Git URL) are built on the host. On macOS with
Docker Desktop this needs a docker-container Buildx builder:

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
| 4 | Terminal is in the VM | VS Code terminal: `hostname; id -u` | The sandbox hostname, uid 1000 |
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

| Check | macOS (sbx v0.55.1) | Windows 11 |
|---|---|---|
| 1, 2, 5, 6, 7, 8 | Passed 2026-12-08 with the environment file in this repository | Not yet tested |
| 3, 4, 9 | Passed 2026-12-08 with the same kit created by `sbx create`; not yet rerun through `sbx env` | Not yet tested |

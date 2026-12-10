# VS Code in a Docker Sandbox, shown on your desktop

Kits and environment files for [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`). They run VS Code **inside** the sandbox's microVM, next to the coding agent, and show its window on the host desktop with the experimental `--display` option. Developers keep a familiar editor, while the files, terminals, extensions and the agent all stay behind the sandbox's isolation and your organization's AI Governance policies.

> This is a community example, not an official Docker product. `sbx env`, `--display` and v3 kits are experimental and may change. Tested so far on macOS with sbx v0.55.1 and v0.56.0. Windows 11 is being tested.

## What's here

| Path | What it is |
|---|---|
| `kits/vscode-display/` | VS Code only. Installed at build time from Microsoft's apt repository, with telemetry, updates and experiments turned off. |
| `kits/vscode-display-ext/` | The same, plus Claude Code and EditorConfig installed in a root-owned folder, and a VS Code machine policy (`AllowedExtensions`) that refuses any other extension. Workspace Trust is off, because the sandbox is the trust boundary. |
| `kits/gitleaks/` | Optional Gitleaks scanner and agent guidance for scanning changes before contributing to GitHub. |
| `environments/user-defaults.sbxenv.yaml` | Per-developer defaults (`~/.sbxenv.yaml`): the agent, the kit, clone mode and the display, for any project. |
| `environments/team/sbxenv.yaml` | A per-project environment file, kept in version control beside the project. |
| `scripts/validate.sh`, `scripts/validate.ps1` | Check a running sandbox: display, VS Code, extension policy, network block, policy log and local audit record. The PowerShell version is not tested yet. |
| `docs/validation.md` | The test plan, with results so far. |

## How it works

- The kit is a v3 **mixin** built on the same image as the agent (`docker.io/sbx/shell`). When the sandbox starts, a startup command opens the sandbox workspace in VS Code as the agent user (uid 1000).
- With `display: true`, sbx provides a display socket inside the VM (`/run/display/wayland-0`), and VS Code's window is drawn on the host desktop. VS Code itself, its terminals and its extensions run in the VM.
- VS Code is installed when the kit is built, so at runtime the kit asks for no network access. Anything VS Code tries to reach goes through the sandbox's network policy like any other process. With a deny-by-default policy, update checks and Marketplace calls are blocked and logged.
- Clone mode gives the sandbox its own Git clone of the project. The agent never writes to your checkout; you review its commits with `git fetch sandbox-<name>`.
- The launcher (`code-display`) waits for `/run/display/wayland-0` and sets `WAYLAND_DISPLAY` to that absolute path. In sbx v0.55.1 and v0.56.0 the sandbox's default `WAYLAND_DISPLAY` is `wayland-0`, which resolves to `$XDG_RUNTIME_DIR/wayland-0`. That socket belongs to sbx's clipboard bridge and can't show a window. Later sbx versions may set the display variables themselves; the launcher keeps working if they do.

## Docker's community VS Code kit

Docker's community kit repository has an experimental `vscode` kit, [docker/sbx-kits-contrib `vscode`](https://github.com/docker/sbx-kits-contrib/tree/v3/vscode), that uses `--display` too. The two differ in when VS Code is installed:

| | `docker/sbx-kits-contrib` `vscode` | This repository |
|---|---|---|
| VS Code installed | Inside the sandbox, on first start, with `apt-get` | When the kit image is built, on the build machine |
| Network the sandbox needs for it | Package and Marketplace hosts, declared as kit allow rules | None |
| Extensions | Marketplace, if your policy allows it | Claude Code and EditorConfig baked in, other extensions refused by policy (`-ext` kit) |

Under an organization policy, kit allow rules are inactive, so the community kit's install step needs those hosts allowed in your organization policy. We tested it on 2026-12-09 (sbx v0.55.1, commit `b57240b`, deny-by-default organization policy): `apt-get` got `403 Forbidden` from `deb.debian.org` and `dhi.io`, and sbx stopped with `failed to apply kit to sandbox`. Use the community kit where your policy allows package and Marketplace hosts; use this repository's kits under a deny-by-default policy.

## Quick start (macOS)

Use sbx v0.56.0 or later, signed in. Docker's Sandboxes team lists 0.56 or later for `--display`; the checks also passed on v0.55.1.

```sh
# 1. One-time settings on the machine
sbx settings set platform.allowExperimentalFeatures true
sbx settings set feature.sandbox-display true     # --display is experimental
sbx settings get kit.allowedSources               # note what's already allowed
sbx settings set kit.allowedSources '["docker.io/","github.com/nickorefice/"]'   # keep your existing entries too

# 2. Source kits are built on the host. With Docker Desktop on macOS, use a
#    docker-container Buildx builder:
docker buildx create --name sbx-kits --driver docker-container
export BUILDX_BUILDER=sbx-kits

# 3. Per-developer defaults
curl -fsSL https://raw.githubusercontent.com/nickorefice/sbx-vscode-display/v0.1.1/environments/user-defaults.sbxenv.yaml -o ~/.sbxenv.yaml

# 4. From any project folder your filesystem policy allows
cd ~/src/my-project
sbx env plan --name my-project        # review what it will set up
sbx env run --detach --name my-project
```

Source kits are built on the host. With Docker Desktop, sbx uses the Buildx builder from step 2. Without Docker, sbx 0.56 builds them in a helper sandbox, `sbx-kit-builder`, which runs under your organization's network policy. Under our deny-by-default policy it was blocked from Docker Hub at startup (`sbx policy log sbx-kit-builder`), and the kit build failed. We tested this on macOS with Docker hidden. A kit published as an image is pulled rather than built.

VS Code opens on the project. Use `sbx env run --detach` rather than `sbx env create`, so the sandbox keeps running after the command returns. To attach to the agent in a terminal, run `sbx run --name my-project`.

The sandbox name ends up in audit records (`sandbox_id`). Without `--name`, sbx names the sandbox `<agent>-<folder name>`. Keep names neutral.

### Windows 11

Use sbx v0.56.0 or later and enable both display settings from the quick start. VS Code runs in the Linux sandbox and opens on the Windows desktop. Use `scripts\validate.ps1` for sandbox checks.

A Git kit reference builds inside `sbx-kit-builder` on machines without Docker. If that builder cannot reach the Visual Studio Marketplace, clone the release tag and follow [Build with local Marketplace packages](#build-with-local-marketplace-packages). Point the environment's VS Code kit entry to the cloned kit directory.

## Team environments

For a team project, keep `environments/team/sbxenv.yaml` in its own folder, beside the repository it opens:

```
my-project-env/
├── sbxenv.yaml      # the environment file
└── my-project/      # the Git repository the sandbox clones
```

Keep the environment file outside the folder the sandbox mounts, so the agent can't change what a later run executes on the host. Pin the kit to a tag or commit (`#ref=v0.1.1`) so every developer gets the same build.

## Add Gitleaks guidance

Add the Gitleaks mixin as a second entry under `kits:` in a local environment file. Use paths to the kit directories in your checkout.

```yaml
kits:
  - /path/to/sbx-vscode-display/kits/vscode-display-ext
  - /path/to/sbx-vscode-display/kits/gitleaks
```

The mixin ships a pinned Linux Gitleaks binary. The agent gets [instructions](kits/gitleaks/gitleaks-context.md) to install it if missing and scan staged changes and outgoing commits. Repository CI or branch protection can enforce the same check.

### Build with local Marketplace packages

When the builder cannot reach the Marketplace, download Claude Code for the sandbox's Linux architecture and the EditorConfig VSIX from their official listings. Put them next to `vscode-display-ext.dockerfile` as `anthropic.claude-code.vsix` and `editorconfig.editorconfig.vsix`. The kit uses those files during the build and verifies both extension IDs before completing.

[Claude Code Marketplace listing](https://marketplace.visualstudio.com/items?itemName=anthropic.claude-code) · [EditorConfig Marketplace listing](https://marketplace.visualstudio.com/items?itemName=EditorConfig.EditorConfig)

## What governs the sandbox

| Control | Where it lives | What the kit or env file can do |
|---|---|---|
| Network access, filesystem mounts, MCP servers | Your organization's AI Governance policies in Docker, enforced outside the VM | Nothing. They can't widen these policies. Under organization enforcement, local allow rules are inactive. |
| Which kit sources a machine accepts | `kit.allowedSources`, `kit.allowLocalKits`, `kit.requireSignature`, `kit.trustedSigners` | These are settings on each machine. The sbx docs don't describe a way for an organization to lock them, so manage them with your usual endpoint tooling. |
| Which VS Code extensions load | `/etc/vscode/policy.json` in the `-ext` kit, root-owned | Refuses any extension not listed that's installed in an extensions folder. It doesn't stop an extension loaded with `--extensionDevelopmentPath`, and built-in extensions still load. |

Kit signing: local and Git-sourced v3 kits can't be signed. To require signatures (`kit.requireSignature`), build the kit as an OCI image, sign it, and publish it to a registry your machines can reach over HTTPS. See [Distribute kits](https://docs.docker.com/ai/sandboxes/customize/author/distribute/). That route is not tested in this repository yet.

## Validate

With the sandbox running:

```sh
scripts/validate.sh my-project                                       # macOS
powershell -ExecutionPolicy Bypass -File scripts\validate.ps1 -Name my-project  # Windows
```

Each check prints PASS or FAIL. The full plan, including the visual checks, the filesystem-policy check and reviewing the agent's commits, is in [docs/validation.md](docs/validation.md).

## Clean up

```sh
sbx stop my-project
sbx env rm --name my-project     # from the same folder
```

## References

- [Environment files](https://docs.docker.com/ai/sandboxes/configuration/environment-files/)
- [Use kits](https://docs.docker.com/ai/sandboxes/customize/use-kits/)
- [Settings](https://docs.docker.com/ai/sandboxes/configuration/settings/)
- [Install sbx](https://docs.docker.com/ai/sandboxes/install/)

## License

[Apache-2.0](LICENSE)

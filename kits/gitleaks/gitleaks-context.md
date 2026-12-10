# Scan for secrets before contributing to GitHub

Before committing staged changes, pushing a branch, or opening or updating a GitHub pull request, scan the code that will be shared with Gitleaks. Run it inside the Linux sandbox.

Use the Gitleaks binary included in the kit. If `gitleaks` is missing, install the pinned official release for the sandbox architecture into your user bin directory. Run this in a shell, then use the same shell for the scans.

```sh
export PATH="$HOME/.local/bin:$PATH"
if ! command -v gitleaks >/dev/null 2>&1; then
    (
        set -eu
        version=8.30.1
        case "$(uname -m)" in
            x86_64)
                arch=x64
                digest=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
                ;;
            aarch64|arm64)
                arch=arm64
                digest=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080
                ;;
            *) printf 'Unsupported Linux architecture\n' >&2; exit 1 ;;
        esac
        archive="gitleaks_${version}_linux_${arch}.tar.gz"
        temp_dir=$(mktemp -d)
        trap 'rm -rf "$temp_dir"' EXIT
        cd "$temp_dir"
        curl --fail --silent --show-error --location --output "$archive" \
            "https://github.com/gitleaks/gitleaks/releases/download/v${version}/$archive"
        printf '%s  %s\n' "$digest" "$archive" | sha256sum --check
        tar -xzf "$archive" gitleaks
        install -D -m 0755 gitleaks "$HOME/.local/bin/gitleaks"
    )
fi
gitleaks version
```

Run the staged scan from the repository before committing.

```sh
gitleaks git --staged --redact=100 .
```

Before `git push`, `gh pr create`, or updating a pull request, scan the commits that will be sent. Resolve the intended target branch or upstream first. In this example, replace `origin/main` with that ref.

```sh
base=$(git merge-base origin/main HEAD) &&
    gitleaks git --redact=100 --log-opts="$base..HEAD" .
```

An unavailable scanner, failed scan, or finding blocks the contribution. Report the affected file, line and rule without sharing the matched value. If a secret was already committed, removing it from the working tree leaves the earlier commit in scope. Rescan after fixing the affected changes and before publishing.

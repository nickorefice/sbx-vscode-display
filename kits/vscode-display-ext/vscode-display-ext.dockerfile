# Build FROM the same image as the agent workload (the built-in shell kit, on
# Docker Hardened Images Debian 13). A mixin ships only the files this build
# adds or changes, so the packages must match the workload's OS and libc.
FROM docker.io/sbx/shell:latest

USER root
# Install VS Code from Microsoft's apt repository at build time, so the
# sandbox never needs to reach Microsoft at runtime.
RUN set -eux; \
    for source in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do \
        [ -f "$source" ] || continue; \
        sed -i -e 's|http://deb\.debian\.org/|https://deb.debian.org/|g' -e 's|http://dhi\.io/|https://dhi.io/|g' "$source"; \
    done; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl gnupg; \
    install -d -m 0755 /usr/share/keyrings; \
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
      | gpg --dearmor > /usr/share/keyrings/packages.microsoft.gpg; \
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main" \
      > /etc/apt/sources.list.d/vscode.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends code dbus-x11; \
    rm -f /etc/apt/sources.list.d/vscode.list; \
    rm -rf /var/lib/apt/lists/*

# Stage official VSIX files in the build context when the builder cannot reach the Marketplace.
RUN --mount=type=bind,source=.,target=/kit-source \
    set -eu; \
    for extension in anthropic.claude-code editorconfig.editorconfig; do \
        source="$extension"; \
        if [ -f "/kit-source/$extension.vsix" ]; then \
            source="/kit-source/$extension.vsix"; \
        fi; \
        code --no-sandbox --user-data-dir /tmp/vsc-build \
            --extensions-dir /opt/vscode-extensions --install-extension "$source"; \
    done; \
    installed="$(code --no-sandbox --user-data-dir /tmp/vsc-build \
        --extensions-dir /opt/vscode-extensions --list-extensions)"; \
    for extension in anthropic.claude-code editorconfig.editorconfig; do \
        printf '%s\n' "$installed" | grep -Fxi "$extension"; \
    done; \
    rm -rf /tmp/vsc-build; \
    chmod -R a+rX /opt/vscode-extensions
COPY code-display /usr/local/bin/code-display
COPY settings.json /etc/vscode-display/settings.json
# VS Code reads machine policy from /etc/vscode/policy.json on Linux.
# AllowedExtensions refuses any extension not listed that is installed in an
# extensions folder, including another --extensions-dir. It does not stop an
# extension loaded only with --extensionDevelopmentPath, and VS Code's
# built-in extensions still load. The sandbox's network policy still applies.
COPY policy.json /etc/vscode/policy.json
RUN chmod 0755 /usr/local/bin/code-display; \
    chown -R root:root /etc/vscode; \
    chmod 0755 /etc/vscode; chmod 0644 /etc/vscode/policy.json

USER agent

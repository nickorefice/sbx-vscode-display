#!/bin/sh
# Check a running VS Code display sandbox against the expected controls.
#
#   scripts/validate.sh <sandbox-name> [blocked-host]
#
# Run it on the host (macOS or Linux) after `sbx env run --detach`. It only
# reads state and sends two test requests from inside the sandbox; it changes
# no settings or policies. blocked-host defaults to example.com and must be a
# host your network policy does NOT allow.
set -u
NAME="${1:?usage: validate.sh <sandbox-name> [blocked-host]}"
BLOCKED="${2:-example.com}"
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf 'PASS  %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL  %s\n' "$1"; }
in_sbx() { sbx exec "$NAME" -- sh -c "$1" 2>/dev/null; }

# 1. Governance is active on this machine.
if sbx policy ls 2>/dev/null | head -1 | grep -q 'Managed by'; then
  ok "governance: $(sbx policy ls 2>/dev/null | head -1 | sed 's/ ·.*//')"
else
  bad "governance: no 'Managed by <org>' status line (org policy not enforced for this user)"
fi

# 2. The sandbox is running and kept up (detached).
if sbx ls 2>/dev/null | grep -E "^$NAME[[:space:]]" | grep -q 'running'; then
  ok "sandbox $NAME is running"
else
  bad "sandbox $NAME is not running (start it with: sbx env run --detach)"
fi

# 3. The display socket exists and VS Code runs inside the VM.
in_sbx 'test -S /run/display/wayland-0' && ok "display socket /run/display/wayland-0" \
  || bad "no display socket (was the sandbox created with display: true?)"
in_sbx 'pgrep -f /usr/share/code/code >/dev/null' && ok "VS Code is running inside the sandbox" \
  || bad "VS Code is not running inside the sandbox (see /var/log/sbx-kit-startup.log)"

# 4. Extension variant only: the approved extension and the machine policy.
if in_sbx 'test -f /etc/vscode/policy.json'; then
  in_sbx 'ls -d /opt/vscode-extensions/anthropic.claude-code-* >/dev/null 2>&1' \
    && ok "Claude Code extension is baked into /opt/vscode-extensions" \
    || bad "Claude Code extension not found in /opt/vscode-extensions"
  owner=$(in_sbx 'stat -c %U:%a /etc/vscode/policy.json')
  [ "$owner" = "root:644" ] && ok "policy.json is root-owned, mode 644" \
    || bad "policy.json ownership/mode is $owner (expected root:644)"
fi

# 5. Network policy, enforced outside the VM.
code=$(in_sbx "curl -s -o /dev/null -w '%{http_code}' --max-time 15 https://$BLOCKED")
[ "$code" = "403" ] && ok "https://$BLOCKED blocked from inside the sandbox (HTTP 403)" \
  || bad "https://$BLOCKED returned '$code' (expected 403; is it allowed by policy?)"
code=$(in_sbx "curl -s -o /dev/null -w '%{http_code}' --max-time 15 https://marketplace.visualstudio.com")
[ "$code" = "403" ] && ok "VS Code Marketplace blocked (HTTP 403)" \
  || bad "VS Code Marketplace returned '$code' (expected 403)"

# 6. The block is visible to the developer and recorded for the SOC.
sleep 2
sbx policy log "$NAME" 2>/dev/null | grep -q "$BLOCKED" && ok "sbx policy log shows the $BLOCKED block" \
  || bad "sbx policy log has no entry for $BLOCKED"
case "$(uname -s)" in
  Darwin) AUDIT="$HOME/Library/Logs/com.docker.sandboxes/sandboxes/auditkit" ;;
  *)      AUDIT="" ;;
esac
if [ -n "$AUDIT" ] && [ -d "$AUDIT" ]; then
  if grep -h "\"sandbox_id\":\"$NAME\"" "$AUDIT"/* 2>/dev/null | grep "\"resource_id\":\"$BLOCKED:443\"" | grep -q 'AUDIT_DECISION_DENY'; then
    ok "local audit file has a network_egress DENY for $BLOCKED from sandbox $NAME"
  else
    bad "no DENY record for $BLOCKED in $AUDIT yet (files flush every 5 minutes; rerun later)"
  fi
else
  printf 'SKIP  local audit check (no auditkit folder found for this OS)\n'
fi

printf '\n%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]

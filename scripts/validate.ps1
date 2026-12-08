# Check a running VS Code display sandbox on Windows. The PowerShell version of
# scripts/validate.sh. Run it as the user who is signed in to sbx, after
# `sbx env run --detach`:
#
#   powershell -ExecutionPolicy Bypass -File scripts\validate.ps1 -Name <sandbox-name>
#
# It only reads state and sends two test requests from inside the sandbox; it
# changes no settings or policies. -Blocked defaults to example.com and must be
# a host your network policy does NOT allow. -Out also writes the results to a
# file.
param(
  [Parameter(Mandatory = $true)][string]$Name,
  [string]$Blocked = 'example.com',
  [string]$Out = ''
)
$script:pass = 0; $script:fail = 0
function Say($m)  { $m; if ($Out) { $m | Add-Content -Path $Out } }
function Ok($m)   { $script:pass++; Say "PASS  $m" }
function Bad($m)  { $script:fail++; Say "FAIL  $m" }
function InSbx($c) { (sbx exec --no-progress $Name -- sh -c $c 2>&1) -join "`n" }

if ($Out) { "validate.ps1 $Name $(Get-Date -Format o)" | Set-Content -Path $Out }
Say ("sbx: " + (sbx version 2>&1 | Select-Object -First 1))

# 1. Governance
$gov = (sbx policy ls 2>$null | Select-Object -First 1)
if ($gov -match 'Managed by') { Ok "governance: $($gov -replace '\s\u00B7.*','')" } else { Bad "governance: no 'Managed by <org>' line ($gov)" }

# 2. Running
$row = sbx ls 2>$null | Where-Object { $_ -match "^$([regex]::Escape($Name))\s" }
if ($row -match 'running') { Ok "sandbox $Name is running" } else { Bad "sandbox $Name is not running: $row" }

# 3. Display socket and VS Code
$socket = InSbx 'test -S /run/display/wayland-0 && echo yes'
if ($socket -eq 'yes') { Ok 'display socket /run/display/wayland-0' } else { Bad "no display socket. Output: $socket" }
$codeProcess = InSbx "pgrep -f '[/]usr/share/code/code' >/dev/null && echo yes"
if ($codeProcess -eq 'yes') { Ok 'VS Code is running inside the sandbox' } else { Bad "VS Code process absent. Output: $codeProcess" }

# 4. Extension variant
if ((InSbx 'test -f /etc/vscode/policy.json && echo yes') -eq 'yes') {
  if ((InSbx 'ls -d /opt/vscode-extensions/anthropic.claude-code-* >/dev/null 2>&1 && echo yes') -eq 'yes') { Ok 'Claude Code extension baked into /opt/vscode-extensions' } else { Bad 'Claude Code extension missing' }
  $own = InSbx 'stat -c %U:%a /etc/vscode/policy.json'
  if ($own -eq 'root:644') { Ok 'policy.json root-owned, mode 644' } else { Bad "policy.json is $own" }
} else {
  Bad 'expected /etc/vscode/policy.json from the extension kit'
  Bad 'could not verify the extension kit policy file ownership and mode'
}

# 5. Network policy
$code = InSbx "curl -s -o /dev/null -w '%{http_code}' --max-time 15 https://$Blocked"
if ($code -eq '403') { Ok "https://$Blocked blocked from inside the sandbox (403)" } else { Bad "https://$Blocked returned '$code'" }
$code = InSbx "curl -s -o /dev/null -w '%{http_code}' --max-time 15 https://marketplace.visualstudio.com"
if ($code -eq '403') { Ok 'VS Code Marketplace blocked (403)' } else { Bad "Marketplace returned '$code'" }

# 6. Policy log and local audit
Start-Sleep -Seconds 2
if ((sbx policy log $Name 2>$null) -match [regex]::Escape($Blocked)) { Ok "sbx policy log shows the $Blocked block" } else { Bad "no policy log entry for $Blocked" }
$audit = Join-Path $env:LOCALAPPDATA 'DockerSandboxes\sandboxes\logs\auditkit'
if (Test-Path $audit) {
  $hit = Get-ChildItem $audit -File | Select-String -SimpleMatch 'AUDIT_DECISION_DENY' |
         ForEach-Object {
           try { $_.Line | ConvertFrom-Json -ErrorAction Stop } catch { }
         } | Where-Object {
           $_.sandbox_id -eq $Name -and $_.resource_id -eq "${Blocked}:443" -and
             $_.action_type -eq 'network_egress' -and $_.decision -eq 'AUDIT_DECISION_DENY'
         }
  if ($hit) { Ok "local audit file has a DENY for $Blocked from $Name" } else { Bad "no DENY record for $Blocked in $audit yet (files flush every 5 minutes)" }
} else { Bad "audit folder not found: $audit" }

Say "`n$script:pass passed, $script:fail failed"
if ($script:fail -gt 0) { exit 1 }

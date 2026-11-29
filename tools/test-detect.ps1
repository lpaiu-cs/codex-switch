#Requires -Version 5.1
<#
  tools/test-detect.ps1  -  self-check for which processes Get-CodexProcesses (codex-switch.ps1) hands
  to Stop-Codex

  The script can never stop its own process or the shells it was started from. When one of those
  IS Codex - codex-switch run from a codex CLI session, from a terminal of the desktop app, by a
  runtime Codex runs commands in - skipping it would let the switch report success and move
  auth.json out from under a live Codex that rewrites the file on its next token refresh. So that
  case must be an error raised before anything is stopped, and the ordinary case - started from
  Explorer while Codex runs elsewhere - must still find every Codex process and nothing else.

  Get-CodexProcesses and Stop-Codex are lifted out of the script (by AST, so the real source is what
  runs) and fed fake process tables. Every stop action is a stand-in that only logs: no process is
  touched, Codex or otherwise.

  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tools\test-detect.ps1
#>
param([string]$Script = (Join-Path (Split-Path $PSScriptRoot -Parent) 'codex-switch.ps1'))

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
$src = ($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                       $n.Name -in 'Get-CodexProcesses', 'Stop-Codex' }, $true) |
        ForEach-Object { $_.Extent.Text }) -join "`n"
if ($src -notmatch 'function Get-CodexProcesses' -or $src -notmatch 'function Stop-Codex') { throw "could not lift the functions out of $Script" }
Invoke-Expression $src

function Fail([string]$m) { Write-Host "FAIL: $m" -ForegroundColor Red; exit 1 }

$up = [Environment]::GetFolderPath('UserProfile')
$CX = [pscustomobject]@{ Home = Join-Path $up '.codex' }

# Stand-ins. The process table is whatever the case sets; every stop action is only logged.
function Get-CimInstance { $script:procs }
function Stop-CodexPackageProcesses { $script:log.Add('package'); return $false }
function Invoke-CodexPackageShutdown { $script:log.Add('register'); return $true }
function Stop-Process { param([int]$Id, [switch]$Force, $ErrorAction) $script:log.Add("kill $Id") }
function Test-InCodexPackage($proc) { $false }

function P([int]$id, [int]$parent, [string]$path, [string]$cmd = '') {
  [pscustomobject]@{ ProcessId = $id; ParentProcessId = $parent; Name = Split-Path $path -Leaf
                     ExecutablePath = $path; CommandLine = $cmd }
}

$codexApp  = 'C:\Program Files\WindowsApps\OpenAI.Codex_26.1120.0.0_x64__2p2nqsd0c76g0\app\ChatGPT.exe'
$appServer = 'C:\Program Files\WindowsApps\OpenAI.Codex_26.1120.0.0_x64__2p2nqsd0c76g0\app\resources\codex.exe'
$chatgpt   = 'C:\Program Files\WindowsApps\OpenAI.ChatGPT-Desktop_1.2026.1.0_x64__2p2nqsd0c76g0\app\ChatGPT.exe'
$cli       = Join-Path $env:LOCALAPPDATA 'Programs\OpenAI\Codex\bin\codex.exe'
$runtime   = Join-Path $up '.cache\codex-runtimes\pwsh\pwsh.exe'
$node      = 'C:\Program Files\nodejs\node.exe'
$npmCodex  = Join-Path $up 'AppData\Roaming\npm\node_modules\@openai\codex\vendor\x86_64-pc-windows-msvc\codex\codex.exe'
$npmCmd    = "`"$node`" $(Join-Path $up 'AppData\Roaming\npm\node_modules\@openai\codex\bin\codex.js')"
$explorer  = 'C:\WINDOWS\explorer.exe'
$terminal  = 'C:\Program Files\WindowsApps\Microsoft.WindowsTerminal_1.23.0.0_x64__8wekyb3d8bbwe\WindowsTerminal.exe'
$pwsh      = 'C:\Program Files\PowerShell\7\pwsh.exe'
$posh      = 'C:\WINDOWS\System32\WindowsPowerShell\v1.0\powershell.exe'
$cmdExe    = 'C:\WINDOWS\system32\cmd.exe'
$python    = 'C:\Python313\python.exe'

# --- started from inside Codex: an error, raised before anything is stopped ---------------------
function Invoke-BlockedCase([string]$name, [object[]]$procs, [string[]]$mustName) {
  $script:procs = $procs
  foreach ($fn in 'Get-CodexProcesses', 'Stop-Codex') {
    $script:log = New-Object 'System.Collections.Generic.List[string]'
    $msg = $null
    try { $r = @(& $fn 6>$null); Fail "${name}: $fn returned $($r.Count) item(s) instead of refusing" }
    catch { $msg = $_.Exception.Message }
    if ($msg -notlike '*started from inside Codex*' -or $msg -notlike '*from Explorer or a separate terminal*') {
      Fail "${name}: $fn failed with the wrong error: $msg"
    }
    foreach ($m in $mustName) { if ($msg -notlike "*$m*") { Fail "${name}: the error does not name $m : $msg" } }
    if ($script:log.Count) { Fail "${name}: $fn acted before refusing: $($script:log -join ' > ')" }
  }
  Write-Host "ok  $name"
}

Invoke-BlockedCase 'started from a terminal of the Codex desktop app' @(
  (P 10 4 $explorer), (P 100 10 $codexApp), (P 101 100 $appServer), (P 102 101 $posh),
  (P $PID 102 $posh), (P 200 10 $chatgpt)
) @('ChatGPT.exe (PID 100)', 'codex.exe (PID 101)')

Invoke-BlockedCase 'started from a codex CLI session in a terminal' @(
  (P 10 4 $explorer), (P 20 10 $terminal), (P 21 20 $pwsh), (P 30 21 $cli), (P 31 30 $cmdExe),
  (P $PID 31 $posh)
) @('codex.exe (PID 30)')

Invoke-BlockedCase 'started from an npm-installed codex' @(
  (P 10 4 $explorer), (P 21 10 $pwsh), (P 40 21 $node $npmCmd), (P 41 40 $npmCodex), (P 42 41 $posh),
  (P $PID 42 $posh)
) @('node.exe (PID 40)', 'codex.exe (PID 41)')

Invoke-BlockedCase 'run by a runtime Codex executes commands in' @(
  (P 10 4 $explorer), (P $PID 10 $runtime)
) @("pwsh.exe (PID $PID)")

# --- started from Explorer while Codex runs elsewhere: every Codex process, and nothing else -----
$script:procs = @(
  (P 10 4 $explorer), (P 11 10 $cmdExe), (P $PID 11 $posh),
  (P 100 10 $codexApp), (P 101 100 $appServer), (P 102 101 $posh), (P 103 102 $python),
  (P 20 10 $terminal), (P 21 20 $pwsh), (P 30 21 $cli),
  (P 200 10 $chatgpt)
)
$ids = @(@(Get-CodexProcesses) | ForEach-Object { [int]$_.ProcessId } | Sort-Object)
if (($ids -join ',') -ne '30,100,101,102,103') { Fail "started from Explorer: expected 30,100,101,102,103, got $($ids -join ',')" }
Write-Host 'ok  started from Explorer while Codex runs elsewhere'

# --- a failed process query is never "nothing is running" ----------------------------------------
$script:procs = @()
try { $r = @(Get-CodexProcesses); Fail "an empty process list came back as $($r.Count) process(es) instead of an error" }
catch { if ($_.Exception.Message -notlike '*Could not enumerate running processes*') { Fail "an empty process list failed with the wrong error: $($_.Exception.Message)" } }
Write-Host 'ok  a failed process query is an error'

Write-Host 'all checks passed' -ForegroundColor Green

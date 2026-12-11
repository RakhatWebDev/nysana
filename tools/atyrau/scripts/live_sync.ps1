# Tournament day: carry the ALTYN ORDA results over to Nysana, again and again
# (system map T03; design docs/superpowers/specs/2026-12-11-january-tournament-announce-and-live-transfer-design.md).
#
# Runs on the operator's laptop at the venue. Each round: a full read-only
# export of the ALTYN ORDA Firestore into a temporary folder, then
# `atyrau import --live` into the Nysana database, then the export is deleted
# (it holds names). Repeat sends are duplicates, so a round costs only what
# changed.
#
# Once per PowerShell window, before the first run (nothing goes to disk):
#   function Read-Secret($p) { $s = Read-Host $p -AsSecureString
#     [Runtime.InteropServices.Marshal]::PtrToStringBSTR(
#       [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }
#   $env:BACKUP_EMAIL = '<ALTYN ORDA admin e-mail>'
#   $env:BACKUP_PASSWORD = Read-Secret 'ALTYN ORDA password'
#   $env:NYSANA_DB_URL = Read-Secret 'Nysana database URL (session pooler, ?sslmode=require)'
#
# Then, from <repo>\tools\atyrau:
#   .\scripts\live_sync.ps1 -Work C:\Users\rzhus\january-work `
#       -OldRepo C:\Users\rzhus\asia_championsip -Slug altyn-orda-2027-01 `
#       -Operator <app_user id>                 # every 15 minutes until Ctrl-C
#   ... -Once                                   # one round now (after a stage)
#   ... -Final                                  # the day is over: close it
# Run one at a time: stop the loop (Ctrl-C while it waits) before -Once or
# -Final.
#
# -Work holds registration.csv, precheck_decisions.yaml (may be absent),
# registry_decisions.yaml (written by the import) and reports\. Keep it outside
# every repository; at the end of the day archive it encrypted like Atyrau.
param(
  [Parameter(Mandatory = $true)] [string] $Work,
  [Parameter(Mandatory = $true)] [string] $OldRepo,
  [Parameter(Mandatory = $true)] [string] $Slug,
  [Parameter(Mandatory = $true)] [string] $Operator,
  [int] $EveryMinutes = 15,
  [switch] $Once,
  [switch] $Final
)
$ErrorActionPreference = 'Stop'

foreach ($v in 'BACKUP_EMAIL', 'BACKUP_PASSWORD', 'NYSANA_DB_URL') {
  if (-not (Get-Item "env:$v" -ErrorAction SilentlyContinue)) {
    throw "Set `$env:$v first (see the top of this script)."
  }
}
if (-not (Test-Path "$Work\registration.csv")) {
  throw "$Work\registration.csv is missing (the file announce was run with)."
}
New-Item -ItemType Directory -Force "$Work\reports" | Out-Null
$tool = Split-Path -Parent $PSScriptRoot

function Invoke-Round {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $export = Join-Path $Work "export-$stamp"
  try {
    Push-Location $OldRepo
    try {
      node tools/backup_firestore.mjs --full --out $export
      if ($LASTEXITCODE -ne 0) { throw "export failed (exit $LASTEXITCODE)" }
    } finally { Pop-Location }

    Push-Location $tool
    try {
      $importArgs = @(
        'run', 'bin/atyrau.dart', 'import', $export, '--live',
        '--registration', "$Work\registration.csv",
        '--slug', $Slug, '--db', $env:NYSANA_DB_URL, '--operator', $Operator,
        '--decisions', "$Work\precheck_decisions.yaml",
        '--registry', "$Work\registry_decisions.yaml",
        '--report', "$Work\reports\import-$stamp.md"
      )
      if ($Final) { $importArgs += '--final' }
      dart @importArgs
      $code = $LASTEXITCODE
    } finally { Pop-Location }
    switch ($code) {
      0 { Write-Host "$stamp ok" -ForegroundColor Green }
      2 { Write-Host "$stamp needs a look: $Work\reports\import-$stamp.md" -ForegroundColor Yellow }
      default { Write-Host "$stamp FAILED (exit $code): $Work\reports" -ForegroundColor Red }
    }
  } catch {
    Write-Host "$stamp FAILED: $($_.Exception.Message)" -ForegroundColor Red
  } finally {
    # The export holds names: never keep it.
    if (Test-Path $export) { Remove-Item -Recurse -Force $export }
  }
}

if ($Once -or $Final) {
  Invoke-Round
} else {
  while ($true) {
    Invoke-Round
    Write-Host "next round in $EveryMinutes min (Ctrl-C now to stop)"
    Start-Sleep -Seconds ($EveryMinutes * 60)
  }
}

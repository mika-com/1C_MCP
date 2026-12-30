[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$AllUsers
)

$nodeArgs = @((Join-Path $PSScriptRoot 'kill-bsl-ls.mjs'))
if ($DryRun) { $nodeArgs += '--dry-run' }
if ($AllUsers) { $nodeArgs += '--all-users' }
& node @nodeArgs
exit $LASTEXITCODE

#requires -Version 7.2
[CmdletBinding()]
param([string]$FleetPath="$PSScriptRoot/Data/Fleet.json",[string]$Output="$PSScriptRoot/out")
$ErrorActionPreference='Stop'
$config=Get-Content -LiteralPath $FleetPath -Raw | ConvertFrom-Json
if(!$config.Seeds.Count -or @($config.Seeds | Sort-Object -Unique).Count -ne $config.Seeds.Count){throw 'Specify distinct run seeds'}
$runs=foreach($seed in $config.Seeds){
    $dir=Join-Path $Output "run-$([int]$seed)"
    & "$PSScriptRoot/Run.ps1" -FleetPath $FleetPath -Seed $seed -Through $config.Through -Output $dir | Out-Null
    $run=Get-Content -LiteralPath "$dir/Checkpoint.json" -Raw | ConvertFrom-Json
    Write-Host "Seed $seed, $($run.Devices.Count) devices, $($run.Events.Count) observations"
    $run
}
. "$PSScriptRoot/Render.ps1"
$bundle=@{Runs=@($runs)}
if(!$PSBoundParameters.ContainsKey('FleetPath')){
    $holdDir=Join-Path $Output 'hold'
    & "$PSScriptRoot/Run.ps1" -FleetPath "$PSScriptRoot/Data/Hold.json" -Through 150 -Output $holdDir | Out-Null
    $bundle.Hold=Get-Content -LiteralPath "$holdDir/Checkpoint.json" -Raw|ConvertFrom-Json
    if($null -ne $bundle.Hold.Gate.ReleasedAt){throw 'Hold fixture unexpectedly released'}
}
Write-Report $bundle $Output 'Wireless-Rollout' 

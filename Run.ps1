#requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateRange(1,1000)][int]$Devices=120,
    [ValidateRange(0,1440)][int]$Through=120,
    [switch]$Resume,[string[]]$Reset=@(),
    [string]$Output=(Join-Path $PSScriptRoot 'out')
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot/Controller.ps1"
$policy=Get-Content "$PSScriptRoot/Policy.json" -Raw|ConvertFrom-Json
if($policy.ScanMinutes -lt 1 -or $policy.Cooldown -lt 0 -or $policy.Limit -lt 1 -or $policy.ReportMinutes -lt 1 -or $policy.ReportMinutes%$policy.ScanMinutes){throw 'Invalid timing or attempt policy'}
$dir=(New-Item -ItemType Directory -Force $Output).FullName
$path=Join-Path $dir 'Checkpoint.json'
if($Reset.Count -and !$Resume){throw 'Reset requires -Resume'}
if($Resume){
    $journal=Get-Content -LiteralPath $path -Raw|ConvertFrom-Json
    if(($journal.Policy|ConvertTo-Json -Compress) -ne ($policy|ConvertTo-Json -Compress)){throw 'Policy differs from saved run'}
    if($Through -lt $journal.Minute){throw 'Cannot rewind a checkpoint'}
    foreach($id in $Reset){
        if($id -notin $journal.Devices.Device){throw 'Unknown reset target'}
        if($Through -lt $journal.Minute+$policy.ScanMinutes){throw 'Advance the simulation to reset'}
    }
}else{
    $journal=[pscustomobject]@{Policy=$policy;Minute=-$policy.ScanMinutes;Devices=@(foreach($i in 1..$Devices){New-Device $i $policy.Seed});Events=@();Frames=@()}
}
$events=[Collections.Generic.List[object]]::new()
$events.AddRange([object[]]$journal.Events)
$frames=[Collections.Generic.List[object]]::new()
$frames.AddRange([object[]]$journal.Frames)
for($t=$journal.Minute+$policy.ScanMinutes;$t -le $Through;$t+=$policy.ScanMinutes){
    foreach($d in $journal.Devices){
        $prior=$d.Status
        if($d.Device -in $Reset){$d.Attempts=0;$d.LastAttempt=-1;$d.Status='Pending';$d.Changed=$t}
        $event=Step-Device $d $t $policy
        if($event){
            if($d.Device -in $Reset){$event.Before=$prior;$event.Trace='Operator reset → '+$event.Trace}
            $events.Add($event)
        }
    }
    $Reset=@()
    $frames.Add((Get-Frame $journal.Devices $t))
    $journal.Minute=$t
    $journal.Frames=$frames
    $journal.Events=$events
    Save-Journal $journal $path
    if(!@($journal.Devices|Where-Object Status -in Pending,NeedsRetry).Count){break}
}
$journal.Devices |Export-Csv -NoTypeInformation "$dir/State.csv"
$events|Export-Csv -NoTypeInformation "$dir/Events.csv"
$events|Where-Object {$_.Before -ne $_.Status -or $_.Trace -like 'Operator reset*'}|Export-Csv -NoTypeInformation "$dir/Transitions.csv"
$frames|Where-Object {($_.Minute%$policy.ReportMinutes) -eq 0}|Export-Csv -NoTypeInformation "$dir/Hourly.csv"
foreach($status in 'Pending','NeedsRetry','Complete','Failed'){
    @($journal.Devices|Where-Object Status -eq $status|ForEach-Object Device) -join [Environment]::NewLine|Set-Content "$dir/$status.txt"
}
. "$PSScriptRoot/Render.ps1"
Write-Report $journal $dir 'Wireless-Rollout'
$frames[-1]|Format-List

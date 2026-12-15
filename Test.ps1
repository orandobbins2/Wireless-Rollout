#requires -Version 7.2
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. "$PSScriptRoot/Controller.ps1"
$p=Get-Content "$PSScriptRoot/Policy.json" -Raw|ConvertFrom-Json
$script:n=0
function Check([bool]$condition,$reason){
    if(!$condition){throw "Failed $reason"}
    $script:n++
}
function Simulate($id,$minutes){
    $d=New-Device $id $p.Seed
    foreach($m in $minutes){$null=Step-Device $d $m $p}
    $d
}
$d=Simulate 1 0
Check ($d.Status -eq 'Complete' -and !$d.Attempts) 'No unnecessary attempt'
$d=Simulate 2 0
Check ($d.Connected -and $d.Priority -eq 1 -and $d.Auto) 'Fresh deployment'
$d=Simulate 3 (0,5,10)
Check ($d.Reachability -eq 'Offline' -and !$d.Attempts) 'Offline budget'
$d=Simulate 5 0
Check (!$d.Attempts -and $d.Status -eq 'Pending') 'Drop before action'
$d=Simulate 6 0
Check ($d.Rollbacks -eq 1 -and !$d.Attempts) 'Refund'
$null=Step-Device $d 5 $p
Check ($d.LastResult -eq 'Cooldown') 'Refund retains pacing'
$null=Step-Device $d 15 $p
Check ($d.Status -eq 'Complete' -and $d.Attempts -eq 1) 'Recover at boundary'
$d=Simulate 8 (0,5,10,15,20,25,30,35)
Check ($d.Attempts -eq 3 -and $d.Status -eq 'Failed') 'Honest failures exhaust budget'
Check ($d.LastChecked -eq 30) 'Failed is terminal'
$d=Simulate 10 0
Check (!$d.Wireless -and !$d.Connected) 'Missing adapter'
$d=Simulate 12 0
Check ($d.Connected -and $d.Wired) 'Second association and wired restoration'
$d=Simulate 13 0
Check ($d.Profile -eq 'Absent' -and $d.ProfileRollback -eq 1) 'Fresh import cleanup'
$d=Simulate 14 0
Check ($d.Profile -eq 'All users' -and !$d.ProfileRollback) 'Keep existing profile'
Check ($d.Status -eq 'Complete' -and !$d.Connected) 'Separate connection and compliance'
$d=Simulate 15 (0,15,30)
Check ($d.Status -eq 'Failed' -and $d.Profile -eq 'User') 'Wrong scope'
$d=Simulate 17 0
Check (!$d.Attempts -and $d.LastResult -eq 'Inspection unavailable') 'Missing evidence'
$d=Simulate 19 (0,5)
Check ($d.Status -eq 'Complete' -and $d.Attempts -eq 1) 'Preflight during cooldown'
$d=Simulate 21 0
Check (!$d.Attempts -and $d.Rollbacks -eq 1) 'No postcheck'
$d=Simulate 22 0
Check ($d.Wired -and !$d.Connected) 'Wired fallback'
$d=Simulate 23 (0,15)
Check ($d.Connected -and $d.Attempts -eq 2) 'Transient import'
$temp=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$run=Join-Path $PSScriptRoot 'Run.ps1'
try{
    & $run -Devices 24 -Through 60 -Output "$temp/full" |Out-Null
    & $run -Devices 24 -Through 10 -Output "$temp/replay" |Out-Null
    & $run -Resume -Through 60 -Output "$temp/replay" |Out-Null
    foreach($file in 'Events.csv','State.csv','Transitions.csv','Hourly.csv'){
        Check ((Get-FileHash "$temp/full/$file").Hash -eq (Get-FileHash "$temp/replay/$file").Hash) "Restart $file"
    }
    & $run -Resume -Reset 'unit-0008' -Through 65 -Output "$temp/replay"|Out-Null
    $state=Import-Csv "$temp/replay/State.csv"
    Check ($state[7].Attempts -eq 1 -and $state[8].Attempts -eq 3) 'Selective reset'
    Check ((Import-Csv "$temp/replay/Events.csv"|Where-Object Trace -like 'Operator reset*').Device -eq 'unit-0008') 'Operator audit'
}finally{
    foreach($dir in 'full','replay'){
        $slot=Join-Path $temp $dir
        if(Test-Path $slot){
            Get-ChildItem -LiteralPath $slot -File|Remove-Item
            Remove-Item -LiteralPath $slot
        }
    }
    if(Test-Path $temp){Remove-Item -LiteralPath $temp}
}
. "$PSScriptRoot/Fleet.ps1"
$config=Get-Content "$PSScriptRoot/Data/Fleet.json" -Raw|ConvertFrom-Json
$a=@(New-Fleet $config 71)
$b=@(New-Fleet $config 71)
$c=@(New-Fleet $config 137)
Check ($a.Count -eq $config.Devices) 'Fleet size'
Check (($a.Scenario -join ',') -eq ($b.Scenario -join ',')) 'Repeatable cases'
Check (($a.StartMinute -join ',') -eq ($b.StartMinute -join ',')) 'Repeatable schedule'
Check (($a.Scenario -join ',') -ne ($c.Scenario -join ',')) 'Different seed'
Check (@($a.Device|Sort-Object -Unique).Count -eq $a.Count) 'Unique targets'
foreach($wave in 1..3){
    Check (@($a|Where-Object Wave -eq $wave).Count -eq $config.WaveSizes[$wave-1]) "Wave $wave size"
}
$gateTest=[pscustomobject]@{Gate=[pscustomobject]@{Required=80;MinimumMinutes=60;Delay=60;ReleasedAt=$null};Devices=$a;Minute=55}
foreach($i in 0..79){$a[$i].Status='Complete'}
Update-Release $gateTest 60
Check ($null -eq $gateTest.Gate.ReleasedAt) 'Minimum pilot time'
$gateTest.Minute=60
$a[79].Status='Pending'
Update-Release $gateTest 65
Check ($null -eq $gateTest.Gate.ReleasedAt) 'Below threshold'
$a[79].Status='Complete'
$before=$a[-1].StartMinute
Update-Release $gateTest 65
Update-Release $gateTest 70
Check ($gateTest.Gate.ReleasedAt -eq 65 -and $a[-1].StartMinute -eq $before+125) 'One release and delayed third wave'
$blocked=New-Fleet $config 71
foreach($target in $blocked[0..20]){$target.Status='Failed';$target.Attempts=$p.Limit}
foreach($target in $blocked[21..99]){$target.Status='Complete'}
$held=[pscustomobject]@{Gate=[pscustomobject]@{Required=80;MinimumMinutes=60;Delay=60;ReleasedAt=$null};Devices=$blocked;Minute=300}
Update-Release $held 305
Check ($null -eq $held.Gate.ReleasedAt) '21 terminal failures prevent release'
$null=Step-Device $blocked[0] 305 $p
Check ($blocked[0].Status -eq 'Failed' -and $blocked[0].Attempts -eq $p.Limit) 'No automatic retry after hard failure'
"Passed $script:n checks."

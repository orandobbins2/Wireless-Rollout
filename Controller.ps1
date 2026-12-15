#requires -Version 7.2
# A deterministic offline simulation. Every operation changes an in-memory record only.
function New-Device($Number,$Seed,$CaseNumber=$Number) {
    $cases='Ready','Fresh install','Offline','Delayed arrival','Drop before','Drop during','Late verification',
        'Client busy','Missing package','No adapter','Import rejected','Second connection','Fresh rollback',
        'Existing profile','Scope mismatch','No confirmation','Check unavailable','Drop after staging',
        'Recovered externally','Deferred reboot','Postcheck loss','Wired fallback','Transient import','Connection gap'
    $case=$cases[($CaseNumber-1)%$cases.Length]
    $pre=$case -in 'Ready','Client busy','Existing profile','Connection gap','Scope mismatch'
    [pscustomobject][ordered]@{
        Device='unit-{0:D4}' -f $Number;Wave=1+(($Number-1)%3);Scenario=$case
        StartMinute=0;OutageStart=-1;OnlineAgain=-1;Status='Pending';Reachability='Unknown';Attempts=0;Rollbacks=0
        LastSeen=-1;LastChecked=-1;LastAttempt=-1;Changed=0;LastResult='Waiting';LastCode=$null
        Legacy=$case -notin 'Ready','Connection gap','Fresh install','Fresh rollback'
        Profile=if($case -eq 'Scope mismatch'){'User'}elseif($pre){'All users'}else{'Absent'}
        Wireless=$case -ne 'No adapter';Wired=($Number%3 -ne 0 -or $case -in 'Wired fallback','Second connection')
        Auto=$pre;Priority=if($pre){1}else{0};Connected=$case -eq 'Ready'
        LinkCheck=if($case -eq 'Ready'){'Verified'}else{'Unverified'}
        Arrival=5*(1+(($Number*13+$Seed)%18));ProfileRollback=0
    }
}

function Test-Migration($Device) {
    !$Device.Legacy -and $Device.Profile -eq 'All users'
}

function Invoke-ProfileModel($Device,$Trace) {
    $case=$Device.Scenario
    if(!$Device.Wireless){$Trace.Add('No radio available');return 'No adapter'}
    $fresh=$Device.Profile -eq 'Absent'
    if($Device.Profile -eq 'User'){$Trace.Add('Per-user profile retained for review');return 'Wrong scope'}
    if($fresh){
        if($case -eq 'Import rejected' -or ($case -eq 'Transient import' -and $Device.Attempts -lt 2)){
            $Trace.Add('Profile import rejected');return 'Import failed'
        }
        $Device.Profile='All users'
        $Trace.Add('Staged synthetic all-user profile')
    }else{$Trace.Add('Reused existing profile')}
    $Device.Auto=$true
    $Device.Priority=1
    $Trace.Add('Selected automatic connection and first priority')
    $hadWire=$Device.Wired
    try {
        if($hadWire){$Device.Wired=$false;$Trace.Add('Simulated wired handoff')}
        foreach($attempt in 1,2){
            $Trace.Add("Association check $attempt")
            if($case -eq 'Second connection' -and $attempt -eq 1){continue}
            if($case -in 'Fresh rollback','Existing profile','No confirmation','Wired fallback'){continue}
            $Device.Connected=$true
            $Device.LinkCheck='Verified'
            return 'Verified'
        }
        $Device.LinkCheck='Not connected'
        if($fresh){
            $Device.Profile='Absent'
            $Device.Priority=0
            $Device.Auto=$false
            $Device.ProfileRollback++
            $Trace.Add('Rolled back only the newly created profile')
        }else{$Trace.Add('Preserved pre-existing profile')}
        return 'No verified association'
    }finally{
        if($hadWire){$Device.Wired=$true;$Trace.Add('Restored wired state')}
    }
}

function Step-Device($Device,$Minute,$Policy) {
    $d=$Device
    if($d.Status -in 'Failed','Complete' -or $Minute -le $d.LastChecked){return}
    $old=$d.Status
    $case=$d.Scenario
    $log=[Collections.Generic.List[string]]::new()
    $d.LastChecked=$Minute
    $d.LastCode=$null
    $interrupted=$Minute -ge $d.OutageStart -and $Minute -lt $d.OnlineAgain
    $online=!($interrupted -or $case -eq 'Offline' -or ($case -eq 'Delayed arrival' -and $Minute -lt $d.Arrival))
    $d.Reachability=if($online){'Online'}else{'Offline'}
    if($online){$d.LastSeen=$Minute}
    $result='Waiting'
    if(!$online){$result='Offline';$log.Add('Deferred before inspection')}
    else{
        $log.Add('Reachable')
        if(($case -eq 'Recovered externally' -and $d.Attempts -gt 0) -or
            ($case -eq 'Late verification' -and $d.Rollbacks -gt 0)){
            $d.Legacy=$false;$d.Profile='All users';$log.Add('External change observed')
        }
        if(Test-Migration $d){
            if($d.Connected){$d.LinkCheck="Verified"}
            $d.Status='Complete';$result='Already compliant';$d.LastCode=0
        }elseif($case -eq 'Check unavailable' -and ($Minute-$d.StartMinute) -lt 10){
            $result='Inspection unavailable';$log.Add('Evidence missing. No action inferred')
        }elseif($case -eq 'Drop before' -and ($Minute-$d.StartMinute) -lt 10){
            $d.Reachability='Offline';$result='Dropped before action'
        }elseif($d.Attempts -ge $Policy.Limit){
            $d.Status='Failed';$result='Attempt budget exhausted'
        }elseif($d.LastAttempt -ge 0 -and $Minute-$d.LastAttempt -lt $Policy.Cooldown){
            $result='Cooldown'
        }elseif($case -eq 'Drop after staging' -and ($Minute-$d.StartMinute) -lt 10){
            $d.Reachability='Offline';$result='Dropped after staging'
        }else{
            $d.Attempts++
            $d.LastAttempt=$Minute
            $log.Add("Charged attempt $($d.Attempts)")
            $drop=$case -in 'Drop during','Late verification','Postcheck loss' -and !$d.Rollbacks
            if($drop -and $case -ne 'Postcheck loss'){
                $result='Connection lost during action'
            }elseif($case -in 'Client busy','Missing package','Recovered externally' -or
                ($case -eq 'Deferred reboot' -and $d.Attempts -eq 1)){
                $result=if($case -eq 'Recovered externally'){'Client busy'}else{$case}
                $d.LastCode=if($case -eq 'Deferred reboot'){3010}else{1}
            }else{
                if($d.Legacy){$log.Add('Legacy client retired in simulation');$d.Legacy=$false}
                $result=Invoke-ProfileModel $d $log
                $d.LastCode=if($d.Connected){0}else{2}
            }
            if($drop){
                $d.Attempts--;$d.Rollbacks++;$d.Status='NeedsRetry';$d.Reachability='Offline'
                $d.LastCode=$null;$result='Attempt refunded'
                $log.Add('No final evidence after disconnect. Restored attempt budget')
            }elseif(Test-Migration $d){
            if($d.Connected){$d.LinkCheck="Verified"}
                $d.Status='Complete'
                $log.Add('Postcheck confirms profile scope and client state')
            }elseif($d.Attempts -ge $Policy.Limit){$d.Status='Failed'}
            else{$d.Status='NeedsRetry'}
        }
    }
    $d.LastResult=$result
    if($old -ne $d.Status){$d.Changed=$Minute}
    $log.Add($result)
    [pscustomobject][ordered]@{
        Minute=$Minute;Device=$d.Device;Before=$old;Status=$d.Status;Reachability=$d.Reachability
        Attempts=$d.Attempts;Refunds=$d.Rollbacks;Profile=$d.Profile;Legacy=$d.Legacy;Link=$d.LinkCheck
        Result=$result;Code=$d.LastCode;Trace=$log -join ' → '
    }
}

function Get-Frame($Devices,$Minute){
    $states=$Devices.Status
    [pscustomobject][ordered]@{
        Minute=$Minute;Pending=@($states -eq 'Pending').Count;NeedsRetry=@($states -eq 'NeedsRetry').Count
        Complete=@($states -eq 'Complete').Count;Failed=@($states -eq 'Failed').Count
        Offline=@($Devices.Reachability -eq 'Offline').Count
        Verified=@($Devices.LinkCheck -eq 'Verified').Count
        Refunds=($Devices.Rollbacks|Measure-Object -Sum).Sum
        Cleanup=($Devices.ProfileRollback|Measure-Object -Sum).Sum
        Attempts=($Devices.Attempts|Measure-Object -Sum).Sum
    }
}

function Save-Journal($Journal,$Path){
    $temp="$Path.next"
    for($n=1;$n -le 3;$n++){
        try{
            ConvertTo-Json -InputObject $Journal -Depth 8 -Compress | Set-Content -LiteralPath $temp -Encoding utf8 -ErrorAction Stop
            [IO.File]::Move($temp,$Path,$true)
            return
        }catch{if($n -eq 3){throw};Start-Sleep -Milliseconds 100}
    }
}

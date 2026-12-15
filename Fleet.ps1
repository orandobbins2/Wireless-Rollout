# Sample every pilot target independently from the weighted scenarios.
function New-Fleet($Config,[int]$Seed){
    $random=[Random]::new($Seed)

    $weights=$Config.ScenarioWeights
    if($Config.Devices -lt 1 -or $Config.Devices -gt 1000 -or
       $Config.WaveSizes.Count -ne 3 -or ($Config.WaveSizes|Measure-Object -Sum).Sum -ne $Config.Devices -or
       @($Config.WaveSizes|Where-Object {$_ -lt 1 -or $_ -ne [int]$_}).Count -or $Config.PilotPercent -le 0 -or $Config.PilotPercent -gt 100 -or
       $Config.ThirdWaveDelay -lt 0 -or $Config.PilotMinutes -lt 0 -or $Config.ArrivalSpreadMinutes -lt 0 -or
       $weights.Count -ne 24 -or @($weights|Where-Object {$_ -lt 0 -or $_ -ne [int]$_}).Count){
        throw 'Invalid synthetic fleet settings'
    }
    $total=($weights|Measure-Object -Sum).Sum
    if($total -lt 1){throw 'At least one scenario needs positive weight'}
    # Shared check-in bursts plus a long tail of individually delayed devices.
    for($n=1;$n -le $Config.Devices;$n++){
        $wave=if($n -le $Config.WaveSizes[0]){0}elseif($n -le $Config.WaveSizes[0]+$Config.WaveSizes[1]){1}else{2}
        if($n -eq $Config.WaveSizes[0]+1){$random=[Random]::new($Seed -bxor 43691)}
        if($n -eq 1 -or $n -eq $Config.WaveSizes[0]+1 -or $n -eq $Config.WaveSizes[0]+$Config.WaveSizes[1]+1){
            $bursts=foreach($offset in 0,15,35,65){$offset+$random.Next(-12,18)}
        }

        $draw=$random.Next($total)
        $case=1
        while($draw -ge $weights[$case-1]){
            $draw-=$weights[$case-1]
            $case++
        }
        $burst=$bursts[$random.Next(4)]
        $start=if($random.Next(100) -lt 24){
            $random.Next(0,120)
        }else{[math]::Max(0,[int]($burst+$random.Next(-6,7)))}
        if($random.Next(100) -lt 20){$start=$random.Next($Config.ArrivalSpreadMinutes+1)}
        if(!$wave){$start=[int]($start*0.75)}
        $d=New-Device $n $Seed $case
        $d.Wave=$wave+1
        if($random.Next(100) -lt 34){
            $d.OutageStart=$start+$random.Next(0,13)
            $d.OnlineAgain=$d.OutageStart+$random.Next(6,51)
        }
        $d.StartMinute=$start
        $d.Arrival+=$start
        $d.LinkCheck='Unverified'
        $d
    }
}

# Only completed scans may authorize expansion. A release is latched on resume.
function Update-Release($Journal,$Minute){
    $gate=$Journal.Gate
    if(!$gate -or $null -ne $gate.ReleasedAt -or $Journal.Minute -lt $gate.MinimumMinutes){return}
    $complete=0
    foreach($d in $Journal.Devices){if($d.Wave -eq 1 -and $d.Status -eq 'Complete'){$complete++}}
    if($complete -lt $gate.Required){return}
    $gate.ReleasedAt=$Minute
    foreach($d in $Journal.Devices){
        if($d.Wave -eq 1){continue}
        $offset=$Minute
        if($d.Wave -eq 3){$offset+=$gate.Delay}
        $d.StartMinute+=$offset
        $d.Arrival+=$offset
        if($d.OutageStart -ge 0){$d.OutageStart+=$offset;$d.OnlineAgain+=$offset}
    }
}

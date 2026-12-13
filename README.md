# Wireless Rollout

**PowerShell 7.2+ · Stateful fleet orchestration · Offline profile deployment simulation**

A rollout can satisfy a configuration check while a device still cannot connect. This project follows both outcomes across a fictional fleet, with inspectable retries, rollback and checkpoint recovery.

![Synthetic rollout timeline and queues](demo/Preview.png)

[Download the project](https://github.com/orandobbins2/Wireless-Rollout/archive/refs/heads/main.zip), extract it and open **demo/Wireless-Rollout.html**. No installation is needed to view the replay. Every device, network label, profile and outcome is synthetic. The demo includes no network credentials, profile XML, remote execution or actual device changes.

### Walk the evidence

- Open **Link review**. In the sample, 75 devices meet the migration check and 55 have a verified connection. The 20 remaining devices merit follow-up. Those are test outcomes, not production metrics.
- In **Profile deployment**, compare unit-0013 and unit-0014. Both fail association. One loses a fresh import, the other retains its pre-existing profile. Unit-0012 succeeds on the second connection check.
- Open **Recovery** and inspect unit-0006. A dropped session refunds the attempt but preserves cooldown. Compare unit-0008, which exhausts the budget with three charged failures.
- Scrub **Timeline** between 0 and 30 simulated minutes. Each list contains only devices inspected in that cycle. Completed and failed devices retain their last observation.

### Run and resume

~~~powershell
./Test.ps1
./Run.ps1 -Devices 120 -Through 10
./Run.ps1 -Resume -Through 120
./Run.ps1 -Resume -Reset unit-0008 -Through 135
~~~

These commands write to **out/** by default. Use a distinct **-Output** directory for each independent run, and specify that same directory when resuming. Without **-Resume**, generated state in the selected folder is replaced. The time argument is an absolute simulated minute, not an instruction to wait. Runs stop at the last full scan or when every device is terminal.

### What the controller models

1. Process one target at a time. Track reachability separately from workflow status. Check for compliance before spending the retry budget. Unknown preflight evidence defers action.
2. Simulate staging, legacy-client retirement, adapter discovery, all-user scope, profile reuse or import, auto-connect, first priority and a temporary wired handoff. Allow one association retry. Restore prior wired state even when the attempt fails.
3. Check the two migration conditions independently of association. A disconnect without a final result refunds the budget. An observed failure consumes it. A reset clears the selected budget and reopens inspection while retaining previous events.
4. Replace a JSON checkpoint after each full scan, with three file-write attempts. Resume rejects policy drift. The design assumes one writer and trusted synthetic checkpoints. A crash within a cycle replays that cycle. It does not implement distributed locking or exactly-once external actions.

[Policy.json](Policy.json) controls scan interval, cooldown, attempt limit, report interval, fictional profile label and synthetic arrival seed. The 24 deliberately scripted cases repeat across the fleet. Waves are reporting cohorts. Changing the seed affects delayed arrivals. The simulation is not a statistical forecast.

[Controller.ps1](Controller.ps1) contains the state transitions. [Run.ps1](Run.ps1) persists the journal, final CSV, transition log, periodic totals and per-state device lists. [Test.ps1](Test.ps1) compares a resumed run against an uninterrupted one. This is an AI-assisted portfolio implementation with no live installer or employer-specific code.

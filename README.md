# Wireless Rollout

[Open the live demo](https://raw.githack.com/orandobbins2/Wireless-Rollout/7586e4011145a4de62d4db42f6f7277f1a99fe56/demo/Wireless-Rollout.html)

**PowerShell 7.2+ · Stateful fleet orchestration · Offline profile deployment simulation**

A rollout can satisfy a configuration check while a device still cannot connect. This project follows both outcomes across a fictional fleet, with inspectable retries, rollback and checkpoint recovery.

![Synthetic rollout timeline and queues](demo/Preview.png)

Extract the project and open **demo/Wireless-Rollout.html**. No installation is needed to view the replay. Every device, network label, profile and outcome is synthetic. The demo includes no network credentials, profile XML, remote execution or actual device changes.

### Replay the controller

The report starts playing automatically after the first scan. At 1× the console reveals one observation every 320 milliseconds. Busy scans take longer. Cards, review queues, device records and the graph update after each observation. The horizontal axis stays fixed for the full run. Checkpoint exports contain completed scans only. Hourly summaries hold for two seconds. Use **Pause** to read the log and **Play** to resume. **Reset** restarts playback immediately. **Final** jumps to the last scan. **New run** draws a different mix and starts playback. Refreshing normally draws a new mix and autoplays. **Reset** preserves the current mix unless the pilot has stalled. In that case both restart buttons select a fresh PowerShell run verified to reach the threshold and process both later waves.

Append `?scenario=hold` to the bundled demo to open a deliberately blocked stress test at its final scan. Choose **Reset pilot** to observe recovery. This starts an independent simulation. It leaves the failed checkpoint intact and never forces an approval. A standalone custom report with no qualifying alternative requires a new build.

The PowerShell generator models check-in bursts, late arrivals and temporary outages. Each browser opening draws nine groups of complete device histories from three seeded PowerShell runs. Group membership follows the device index modulo nine. Each device keeps its original sequence of decisions and cooldowns. The browser adds up the selected records at each scan. No endpoint access occurs.

Append `?mix=012012012` to replay a specific nine-digit mix using this build, or `?seed=71` for the reference run matching the supplied exports. Each digit selects a zero-based source in the configured seed list. The bundled configuration offers 19,683 combinations, some with similar totals. No control writes to disk.

The scrolling activity window keeps the latest 80 lines. Timeline shows all inspections in the selected scan. Recovery retains hourly totals and the current frame. Device details and CSV downloads use only observations up to the playhead. Playback continues between tabs. Opening device details or exporting pauses playback.

### Pilot and expansion

The fictional rollout assigns 100 devices to the pilot, 310 to wave two and 430 to wave three. All waves use weighted cases drawn from the run seed. The browser recomputes the qualifying scan from the mixed pilot and offsets downstream histories relative to that release. Only recorded observations within the replay window appear. After at least 60 minutes, the controller checks whether 80% of the entire pilot has completed migration. Link verification is a separate measure. A qualifying completed scan opens wave two on the next scan. Wave three opens 60 minutes after wave two. If the pilot misses its threshold both later waves stay on hold. Released waves stay open across restarts.

Fleet.json controls these assumptions. Wave sizes must sum to Devices. StartMinute is relative to release until the gate opens. Historical traces remain available by selecting a device in the console.

### Generate the portfolio demo

Run `./Build.ps1` in PowerShell 7.2+ to create `out/Wireless-Rollout.html` and one subfolder per seed. Edit Data/Fleet.json locally to try new seeds or wave schedules. Every device uses the configured scenario weights and seeded arrival offsets. A device waits for its next scheduled scan. The default simulation covers five hours. Assumptions are illustrative.

PowerShell produces every state transition and saves a checkpoint after each scan. Player.js reconstructs each point from the initial fleet and one device snapshot per event. The main HTML embeds all three runs. The accompanying demo CSV files and checkpoint cover seed 71. Use synthetic inputs only. Start a new run when upgrading from checkpoints without replay data.

### Walk the evidence

- Select **Final** on seed 71. Of 786 completed migrations, 660 have verified links and 126 need review.
- In **Profile deployment**, compare fresh imports and existing profiles. Select any device to see its own history.
- In **Recovery**, inspect a refunded attempt and compare it to a hard failure.
- Scrub **Timeline** between 0 and 30 simulated minutes. Each list contains only devices inspected in that cycle. Completed and failed devices retain their last observation.

### Run and resume

~~~powershell
./Test.ps1
./Run.ps1 -Devices 100 -Through 10
./Run.ps1 -Resume -Through 120
./Run.ps1 -Resume -Reset unit-0008 -Through 135
~~~

These commands write to **out/** by default. Use a distinct **-Output** directory for each independent run, and specify that same directory when resuming. Without **-Resume**, generated state in the selected folder is replaced. The time argument is an absolute simulated minute, not an instruction to wait. Runs stop at the last full scan or when every device is terminal.

### What the controller models

1. Process one target at a time. Track reachability separately from workflow status. Check for compliance before spending the retry budget. Unknown preflight evidence defers action.
2. Simulate staging, legacy-client retirement, adapter discovery, all-user scope, profile reuse or import, auto-connect, first priority and a temporary wired handoff. Allow one association retry. Restore prior wired state even when the attempt fails.
3. Check the two migration conditions independently of association. A disconnect without a final result refunds the budget. An observed failure consumes it. A reset clears the selected budget and reopens inspection while retaining previous events.
4. Replace a JSON checkpoint after each full scan, with three file-write attempts. Resume rejects policy drift. The design assumes one writer and trusted synthetic checkpoints. A crash within a cycle replays that cycle. It does not implement distributed locking or exactly-once external actions.

[Policy.json](Policy.json) controls scan interval, cooldown, attempt limit, report interval, fictional profile label and synthetic arrival seed. The basic Run.ps1 examples cycle through 24 cases. Build.ps1 uses Fleet.ps1 for the weighted simulation. To resume a generated run, omit -FleetPath and pass the original -Seed and run folder. The simulation is not a statistical forecast.

[Controller.ps1](Controller.ps1) contains the state transitions. [Run.ps1](Run.ps1) persists the journal, final CSV, transition log, periodic totals and per-state device lists. [Test.ps1](Test.ps1) compares a resumed run against an uninterrupted one. This is a portfolio implementation with no live installer or employer-specific code.

### Hard failures

Only devices in Failed have exhausted their charged attempt budget and stopped automatic processing. The percentage uses the full fleet as its denominator. Pending, retrying, offline and unverified are separate indicators. The fictional scenario weights affect how often hard cases occur. No target percentage overrides device decisions.

With a 100-device pilot requiring 80 completions, 21 terminal failures make release impossible without intervention. Review the device traces and resolve the underlying issue before a selective operator reset. Reset replays the simulation and switches to a qualifying run after a stall. A new run is an independent demonstration.

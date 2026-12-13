# Patient recovery, policy version 1

The TV samples the media clock about once each second. It correlates stopped progress with waiting state, buffer state or an engine error. A zero playback rate or still picture alone is insufficient. Intentional pause, seek, suspension, local pressure and offline periods are excluded.

* Count an interruption after two seconds, including the initial two seconds. Merge flapping gaps shorter than two seconds of continuous media progress. Count only actual interruption intervals inside the rolling window.
* A single recovered 1, 3, 4 or 7 second stall stays on the source. Trigger ordinary recovery on a corroborated 12-second continuous stall. When ordinary HLS target timing is available, use twice the segment target, bounded to 12–30 seconds. Low-latency playlists use the base threshold. Three incidents totaling at least 12 seconds in a rolling 120 seconds also qualify.
* Startup has a separate 20-second grace, capped at 45 with timing information. Hard errors may trigger prompt recovery. A missing segment permits one current-session retry. Dispatcharr receives a six-second opportunity to handle internal recovery before changing providers.
* The episode has 60 seconds and up to three distinct candidates including the original. Reloads preserve the deadline and incident history. Preparation cannot commit after cancellation or sustained recovery. The coordinator retains the chosen source after success. New feeds have 20 seconds of stabilization for ordinary stalls.
* Failure cooldown starts at 60 seconds and grows to 15 minutes. After exhaustion the coordinator backs off from about 30 seconds. Retry and manual selection remain visible. Lock constrains recovery to the selected source. Prefer only influences ranking.
* Alternate timing is not guaranteed. The player indicates a live resync and only restores a saved replay position for the exact source. No permanent warm standby runs. Per-account limits and a two-probe global ceiling conserve streams. A one-connection account may require an interruption before replacement.

Adjust sustained and repeated thresholds in Settings before starting a session. These are engineering defaults. Live matches, regional blocks, third-party authentication, shared CDNs and hardware capacity can change observed behavior.

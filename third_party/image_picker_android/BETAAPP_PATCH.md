# BetaApp Android picker fork

Runtime sources from flutter/packages tag image_picker_android-v0.8.13+25. The published archive SHA-256 and original Git blob hashes are recorded in BETAAPP_UPSTREAM.json. CI verifies these against the published Pub archive. Local vendoring came from the GitHub tag rather than the archive. The upstream license and notices are retained; upstream example and test sources are not vendored.

FileUtils.java bounds the initial single-image copy and removes URI logging. ImagePickerDelegate.java routes single-image selection through that copy and preserves the upstream error/recovery mechanism. This fork is for BetaApp's unscaled single-gallery-image use case. Re-evaluate on upgrades. The gallery result worker waits at most 15 seconds for a copy on a bounded provider pool. Timeout abandons and unlinks the partial file, interrupts the task, and attempts stream closure separately. Noncooperative providers may still occupy the bounded worker threads until the process restarts; this is not process isolation.

Single-image lost-data retrieval now waits for an already dispatched gallery result on the Pigeon background queue and returns pathless typed errors exactly once. The regression fixture reconstructs the delegate without a callback; it is not proof of an actual operating-system process kill.

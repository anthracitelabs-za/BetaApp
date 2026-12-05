# BetaApp Android picker fork

Runtime sources from flutter/packages tag image_picker_android-v0.8.13+25. The published archive SHA-256 and original Git blob hashes are recorded in BETAAPP_UPSTREAM.json. CI verifies these against the published Pub archive. Local vendoring came from the GitHub tag rather than the archive. The upstream license and notices are retained; upstream example and test sources are not vendored.

FileUtils.java bounds the initial single-image copy and removes URI logging. ImagePickerDelegate.java routes single-image selection through that copy and preserves the upstream error/recovery mechanism. This fork is for BetaApp's unscaled single-gallery-image use case. Re-evaluate on upgrades. Gallery provider deadlines are still outstanding.

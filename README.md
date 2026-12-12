# Metal Probe host interface

HostCallbacks connects a host context to the iOS test shell. Activity, tick, and frame calls run on the UI thread. The AVAudioSourceNode callback consumes PCM on the audio thread. The shell copies borrowed vertex arrays to retained Metal buffers before returning from the current frame.

- Frame data uses separate clip-space triangle lists with per-vertex color. Metal submits the scene across the drawable and the HUD in a centered 16:9 viewport. This interface does not implement a game's materials, depth pipeline, texture uploads, or renderer translation.
- Left stick X is signed steering. The right trigger is acceleration and the left trigger is braking. The mock moves the scene triangle and changes the HUD speed bar.
- The ring holds 4096 mono float samples at 48 kHz. The host writes PCM at each 60 Hz tick. Full queues accept only the available capacity. Partial reads and lock contention zero-fill the unavailable output. The app displays callback underruns.
- The drawable callback advances the mock with a fixed simulation step and bounds catch-up to 100 ms. Foreground transitions reset the timing and input and clear queued PCM. They preserve the mock's simulation state. The source node is stopped independently on audio interruptions.
- Run the new portable integration test with cc -std=c11 -Wall -Wextra -Werror -fsanitize=undefined,address host.c host_test.c -pthread -lm -o host-test and ./host-test. It covers frame layer separation, 120 Hz submission spacing with 60 Hz ticks, steering and pedal response, partial PCM reads, ring wrap, background freeze, and an empty queue on foreground return.

This is an independent mock host. The previous Apple SDK build predates these changes. Apple SDK and device verification of this revision have not been performed.

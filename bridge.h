#ifndef PROBE_BRIDGE_H
#define PROBE_BRIDGE_H
#include <stdbool.h>

typedef struct { double x, y, width, height; } ProbeRect;
typedef struct {
    bool active, interrupted, controller, touch, button;
} ProbeState;

ProbeRect probe_fit(double width, double height, double aspect);
bool probe_audio_allowed(ProbeState state);
bool probe_touch_visible(ProbeState state);
void probe_activity(ProbeState *state, bool active);
void probe_controller(ProbeState *state, bool connected, bool held);
bool probe_button(ProbeState *state, bool held);
#endif

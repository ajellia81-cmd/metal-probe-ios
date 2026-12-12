#include "bridge.h"
#include <math.h>

ProbeRect probe_fit(double width, double height, double aspect) {
    if (!(isfinite(width) && isfinite(height) && isfinite(aspect)) ||
        width <= 0 || height <= 0 || aspect <= 0) return (ProbeRect){0};
    double fittedWidth = fmin(width, height * aspect);
    double fittedHeight = fmin(height, width / aspect);
    return (ProbeRect){(width-fittedWidth)/2, (height-fittedHeight)/2,
                       fittedWidth, fittedHeight};
}

bool probe_audio_allowed(ProbeState state) {
    return state.active && !state.interrupted;
}

bool probe_touch_visible(ProbeState state) {
    return state.active && !state.controller;
}

void probe_activity(ProbeState *state, bool active) {
    state->active = active;
    state->touch = false;
}

void probe_controller(ProbeState *state, bool connected, bool held) {
    state->controller = connected;
    state->touch = false;
    state->button = connected && held;
}

bool probe_button(ProbeState *state, bool held) {
    bool rising = state->active && state->controller && held && !state->button;
    state->button = held;
    return rising;
}

#include "host.h"
#include <math.h>
#include <string.h>

int host_init(HostIO *io, HostCallbacks callbacks, void *context) {
    memset(io, 0, sizeof(*io));
    io->callbacks = callbacks;
    io->context = context;
    io->previous = NAN;
    return pthread_mutex_init(&io->pcmLock, NULL);
}

void host_destroy(HostIO *io) {
    pthread_mutex_destroy(&io->pcmLock);
}

void host_set_active(HostIO *io, bool active) {
    if (io->active == active) return;
    pthread_mutex_lock(&io->pcmLock);
    io->active = active;
    io->read = io->count = 0;
    pthread_mutex_unlock(&io->pcmLock);
    io->input = (HostInput){0};
    io->previous = NAN;
    io->elapsed = 0;
    if (io->callbacks.activity) io->callbacks.activity(io->context, active);
}

static float clamp(float value, float lo, float hi) {
    return isfinite(value) ? fminf(hi, fmaxf(lo, value)) : 0;
}

void host_set_input(HostIO *io, HostInput input) {
    if (!io->active) return;
    io->input = (HostInput){
        clamp(input.steer,-1,1), clamp(input.throttle,0,1), clamp(input.brake,0,1)
    };
}

bool host_advance(HostIO *io, double seconds, HostFrame *frame) {
    if (!io->active || !isfinite(seconds)) return false;
    if (isfinite(io->previous))
        io->elapsed += fmin(.1, fmax(0, seconds - io->previous));
    io->previous = seconds;
    const double step = 1.0 / HOST_TICK_RATE;
    while (io->elapsed + 1e-9 >= step) {
        io->elapsed -= step;
        io->callbacks.tick(io->context, io, io->input);
    }
    *frame = io->callbacks.frame(io->context);
    return true;
}

size_t host_pcm_write(HostIO *io, const float *samples, size_t count) {
    pthread_mutex_lock(&io->pcmLock);
    size_t written = 0;
    if (io->active) {
        while (written < count && io->count < HOST_PCM_CAPACITY) {
            size_t write = (io->read + io->count) % HOST_PCM_CAPACITY;
            io->pcm[write] = samples[written++];
            io->count++;
        }
    }
    pthread_mutex_unlock(&io->pcmLock);
    return written;
}

size_t host_pcm_read(HostIO *io, float *samples, size_t count) {
    memset(samples, 0, count*sizeof(*samples));
    if (pthread_mutex_trylock(&io->pcmLock)) return 0;
    size_t copied = 0;
    while (copied < count && io->count) {
        samples[copied++] = io->pcm[io->read];
        io->read = (io->read + 1) % HOST_PCM_CAPACITY;
        io->count--;
    }
    pthread_mutex_unlock(&io->pcmLock);
    return copied;
}

static void mock_tick(void *context, HostIO *io, HostInput input) {
    MockHost *mock = context;
    mock->ticks++;
    mock->steer = input.steer;
    mock->speed = clamp(mock->speed + .025f*input.throttle - .05f*input.brake,0,1);
    float pcm[HOST_SAMPLE_RATE/HOST_TICK_RATE];
    for (size_t n=0; n<sizeof(pcm)/sizeof(*pcm); n++) {
        pcm[n] = .08f * mock->speed * (float)sin(mock->phase);
        mock->phase = fmod(mock->phase + 6.283185307179586*(110+220*mock->speed)/HOST_SAMPLE_RATE,
                           6.283185307179586);
    }
    host_pcm_write(io, pcm, sizeof(pcm)/sizeof(*pcm));
}

static HostVertex vertex(float x, float y, float z, float r, float g, float b) {
    return (HostVertex){{x,y,z,1},{r,g,b,1}};
}

static HostFrame mock_frame(void *context) {
    MockHost *mock = context;
    float x = mock->steer*.45f;
    mock->scene[0] = vertex(x-.24f,-.45f,.8f,.1f,.3f,.9f);
    mock->scene[1] = vertex(x+.24f,-.45f,.8f,.1f,.7f,.9f);
    mock->scene[2] = vertex(x,.5f,.2f,.8f,.95f,1);
    float right = -.84f + fmaxf(.01f,mock->speed)*.55f;
    HostVertex a=vertex(-.84f,-.78f,0,.2f,1,.5f);
    HostVertex b=vertex(right,-.78f,0,.2f,1,.5f);
    HostVertex c=vertex(right,-.86f,0,.2f,1,.5f);
    HostVertex d=vertex(-.84f,-.86f,0,.2f,1,.5f);
    HostVertex hud[6]={a,b,c,a,c,d};
    memcpy(mock->hud,hud,sizeof(hud));
    return (HostFrame){{mock->scene,3},{mock->hud,6},mock->ticks};
}

const HostCallbacks mock_callbacks = {.tick=mock_tick,.frame=mock_frame};

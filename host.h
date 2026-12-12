#ifndef METAL_PROBE_HOST_H
#define METAL_PROBE_HOST_H
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define HOST_PCM_CAPACITY 4096
#define HOST_TICK_RATE 60
#define HOST_SAMPLE_RATE 48000

typedef struct { float steer, throttle, brake; } HostInput;
typedef struct { float position[4], color[4]; } HostVertex;
typedef struct { const HostVertex *vertices; size_t count; } HostLayer;
typedef struct { HostLayer scene, hud; uint64_t tick; } HostFrame;
typedef struct HostIO HostIO;

typedef struct {
    void (*activity)(void *context, bool active);
    void (*tick)(void *context, HostIO *io, HostInput input);
    HostFrame (*frame)(void *context);
} HostCallbacks;

struct HostIO {
    HostCallbacks callbacks;
    void *context;
    HostInput input;
    bool active;
    double previous, elapsed;
    pthread_mutex_t pcmLock;
    float pcm[HOST_PCM_CAPACITY];
    size_t read, count;
};

int host_init(HostIO *io, HostCallbacks callbacks, void *context);
void host_destroy(HostIO *io);
void host_set_active(HostIO *io, bool active);
void host_set_input(HostIO *io, HostInput input);
bool host_advance(HostIO *io, double seconds, HostFrame *frame);
size_t host_pcm_write(HostIO *io, const float *samples, size_t count);
size_t host_pcm_read(HostIO *io, float *samples, size_t count);

typedef struct {
    uint64_t ticks;
    float steer, speed;
    double phase;
    HostVertex scene[3], hud[6];
} MockHost;
extern const HostCallbacks mock_callbacks;
#endif

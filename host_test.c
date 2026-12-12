#include "host.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

int main(void) {
    HostIO io;
    MockHost mock = {0};
    HostFrame frame;
    float pcm[HOST_PCM_CAPACITY+5];
    assert(host_init(&io,mock_callbacks,&mock)==0);
    assert(!host_advance(&io,1,&frame));
    host_set_active(&io,true);
    host_set_input(&io,(HostInput){.75f,1,0});
    assert(host_advance(&io,1,&frame) && frame.tick==0);
    assert(host_advance(&io,1+1.0/120,&frame) && frame.tick==0);
    assert(host_advance(&io,1+1.0/60,&frame) && frame.tick==1);
    assert(frame.scene.count==3 && frame.hud.count==6 && frame.scene.vertices!=frame.hud.vertices);
    assert(frame.scene.vertices[2].position[0]>.3f && mock.speed>0);
    assert(host_pcm_read(&io,pcm,805)==800 && fabsf(pcm[1])>0);
    for (int i=800;i<805;i++) assert(pcm[i]==0);
    host_set_input(&io,(HostInput){-.5f,0,1});
    assert(host_advance(&io,1+2.0/60,&frame) && mock.steer==-.5f && mock.speed==0);
    for (int i=0;i<HOST_PCM_CAPACITY+5;i++) pcm[i]=(float)i+1;
    assert(host_pcm_write(&io,pcm,HOST_PCM_CAPACITY)==HOST_PCM_CAPACITY-800);
    assert(host_pcm_read(&io,pcm,HOST_PCM_CAPACITY-4)==HOST_PCM_CAPACITY-4);
    for (int i=0;i<10;i++) pcm[i]=(float)(10000+i);
    assert(host_pcm_write(&io,pcm,10)==10);
    assert(host_pcm_read(&io,pcm,14)==14 && pcm[4]==10000 && pcm[13]==10009);
    assert(host_pcm_write(&io,pcm,10)==10);
    host_set_active(&io,false);
    assert(!host_advance(&io,900,&frame) && mock.ticks==2);
    assert(host_pcm_read(&io,pcm,10)==0 && pcm[0]==0 && pcm[9]==0);
    assert(host_pcm_write(&io,pcm,10)==0);
    host_set_active(&io,true);
    assert(host_advance(&io,901,&frame) && frame.tick==2);
    assert(host_pcm_read(&io,pcm,10)==0);
    assert(host_advance(&io,901+1.0/60,&frame) && frame.tick==3 && mock.steer==0);
    assert(host_pcm_read(&io,pcm,805)==800 && pcm[0]==0 && pcm[804]==0);
    host_destroy(&io);
    puts("Host integration scenarios passed");
}

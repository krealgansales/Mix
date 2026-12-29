#include "../Sources/Render.h"
#include <assert.h>
#include <stdio.h>
#include <math.h>

int main(void) {
    GainState *s = GainCreate(.5f);
    GainState *other = GainCreate(1.f);
    float source[] = {1,-1,.4,-.8,1,1,1,1};
    float out[8] = {0};
    AudioBufferList a = {1, {{2,sizeof(source),source}}};
    AudioBufferList b = {1, {{2,sizeof(out),out}}};
    #define render(p) GainRender(0,NULL,&a,NULL,&b,NULL,p)
    assert(GainProgress(s)==0);
    render(s);
    assert(GainProgress(s)==1);
    for (int i=0;i<8;i++) assert(out[i] == .5f*source[i]);
    GainSet(s,0);
    render(s);
    assert(out[0]==.375f && out[4]==.125f && out[7]==0);
    render(s);
    for (int i=0;i<8;i++) assert(out[i]==0);
    render(other);
    for (int i=0;i<8;i++) assert(out[i]==source[i]);
    GainSet(s,2);
    render(s);
    assert(out[7]==1);
    GainSet(s,NAN); render(s); assert(out[7]==0);
    b.mBuffers[0].mDataByteSize=8;
    render(other); assert(out[1]==-1 && out[2]!=source[2]);
    b.mBuffers[0].mNumberChannels=1;
    render(other); assert(out[0]==0 && out[1]==-.2f);
    UInt32 prev = GainProgress(other);
    a.mBuffers[0].mDataByteSize=0;
    render(other); assert(GainProgress(other)==prev);
    a.mBuffers[0].mDataByteSize=sizeof(source);
    a.mNumberBuffers=0;
    render(other); assert(out[0]==0 && out[1]==0 && GainStatus(other)<0);
    assert(GainProgress(other)==prev);
    a.mNumberBuffers=1;
    render(other); assert(GainProgress(other)==prev+1);
    GainFree(s); GainFree(other);
    puts("PASS: stereo, independent gain, mute, ramp, clipping bounds, NaN, short buffer, mono, invalid input");
}

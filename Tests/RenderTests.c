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
    GainState *split = GainCreate(1);
    float seq[] = {1,-1,2,-2,3,-3,4,-4,5,-5,6,-6};
    a.mBuffers[0] = (AudioBuffer){2,8*sizeof(float),seq};
    b.mBuffers[0] = (AudioBuffer){2,6*sizeof(float),out};
    out[6] = 123;
    render(split);
    for (int i=0;i<6;i++) assert(out[i]==seq[i]);
    assert(out[6]==123);
    a.mBuffers[0] = (AudioBuffer){2,4*sizeof(float),seq+8};
    render(split);
    for (int i=0;i<6;i++) assert(out[i]==seq[i+6]);
    assert(GainIrregular(split)==2 && out[6]==123);
    a.mBuffers[0] = (AudioBuffer){2,8*sizeof(float),seq};
    render(split);
    GainSet(split,0); render(split);
    GainSet(split,1); render(split);
    assert(out[0] < 0.4f && out[4]==3);
    AudioTimeStamp ts = {.mSampleTime=12, .mFlags=kAudioTimeStampSampleTimeValid};
    GainRender(0,NULL,&a,NULL,&b,&ts,split);
    ts.mSampleTime=15;
    GainRender(0,NULL,&a,NULL,&b,&ts,split);
    assert(GainDiscontinuities(split)==0);
    ts.mSampleTime=25;
    GainRender(0,NULL,&a,NULL,&b,&ts,split);
    assert(GainDiscontinuities(split)==1 && out[0]==1);
    a.mBuffers[0].mDataByteSize=7;
    render(split); assert(GainStatus(split)<0 && out[0]==0);
    a.mBuffers[0].mDataByteSize=8;
    render(split); assert(out[0]==1 && out[2]==0 && out[6]==123);
    GainFree(split);
    GainState *stress = GainCreate(.5f);
    float samples[2048], dest[2050];
    for (int i=0;i<2048;i++) samples[i]=(float)(i%29)/29;
    for (unsigned i=1;i<=20000;i++) {
        unsigned n = (i*37)%1024 + 1;
        unsigned cap = (i*181)%1024 + 1;
        a.mBuffers[0]=(AudioBuffer){2,(UInt32)(n*2*sizeof(float)),samples};
        b.mBuffers[0]=(AudioBuffer){2,(UInt32)(cap*2*sizeof(float)),dest};
        dest[cap*2]=123; dest[cap*2+1]=321;
        if (i%37==0) GainSet(stress,(i%101)/100.f);
        render(stress);
        assert(dest[cap*2]==123 && dest[cap*2+1]==321);
        for (unsigned j=0;j<cap*2;j++) assert(dest[j]>=0 && dest[j]<=1);
    }
    assert(GainProgress(stress)==20000);
    GainFree(stress);
    puts("PASS: 20000 irregular input/output pairs with gain changes and boundary guards");
    puts("PASS: uneven buffers, ordered carry, mute, discontinuities, invalid sizes, output bounds");
    puts("PASS: stereo, independent gain, mute, ramp, clipping bounds, NaN, short buffer, mono, invalid input");
}

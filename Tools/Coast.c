// Original animated postcard, rendered to RGB frames for the in-app example.
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
typedef float rgb __attribute__((ext_vector_type(3)));
static rgb color(int v) {return (rgb){v>>16,v>>8&255,v&255};}
static float clamp(float t){return fminf(1,fmaxf(0,t));}
static rgb blend(rgb a,rgb b,float t){return a+(b-a)*clamp(t);}
static float hash(uint32_t x){
    x ^= x >> 16; x *= 0x7feb352d; x ^= x >> 15; x *= 0x846ca68b; x ^= x >> 16;
    return (x&65535)/65535.f;
}
static float noise(float x) {
    int i=floorf(x); float w=x-i;
    return hash(i)*(1-w)+hash(i+1)*w;
}
static float ridge(float x){
    return noise(6*x)*.115f+noise(x*18)*.046f+noise(x*64)*.017f+noise(x*170)*.008f+noise(x*500)*.004f;
}
int main(int argc,char **argv) {
    int cold = argc>1, w=cold?2400:1280,h=cold?1600:720;
    unsigned char *frame=malloc(w*h*3);
    int warm[] = {0xff905c,0xf56648,0xc94140,0x8a2e42,0x45213c,0x201936};
    int blue[] = {0xc9e6ee,0x8fcad4,0x4e9bad,0x227087,0x0e425f,0x091d32};
    for(int f=0;f<(cold?1:864);f++) {
        float t=f/864.f, sunx=cold?.34f:.635f-.14f*t, suny=cold?.27f:.32f+.315f*t;
        float ridges[w][6];
        for(int i=0;i<w;i++) {
            float x=i/(float)w;
            for(int k=0;k<6;k++){
                float edge=k%2?x:1-x;
                float slope=(cold?.75f:.68f)+.04f*k-edge*(cold?.59f:.46f);
                float height=ridge(10*k+x+t*.012f*(k+1));
                ridges[i][k]=slope-height*(cold?1.8f:1.f)+.025f;
            }
        }
        for(int j=0;j<h;j++) {
            float y=j/(float)h;
            float line=noise(y*170+2*t), twinkle=noise(y*375+t*14);
            float cloud=noise(y*85+t)*noise(y*21)*.14f;
            for(int i=0;i<w;i++){
                float x=i/(float)w;
                float dx=(x-sunx)*w/h,dy=y-suny,d2=dx*dx+dy*dy;
                rgb c=blend(color(cold?0x519dd0:0xe44562),color(cold?0xfff9de:0xffb467),y*2.4f+.18f*x);
                c=blend(c,color(0xfff9c7),.03f/(d2+.049f)+cloud*(.5f+.5f*cosf(x*7+y*14+t*3)));
                if(d2<.011f) c=color(0xfffadd);
                for(int k=0;k<6;k++){
                    float level=ridges[i][k];
                    if(y<level) continue;
                    rgb rock=color(cold?blue[k]:warm[k]);
                    c=blend(rock,color(cold?0xc2efec:0xffaf83),(.64f-y)*.08f+(y-level)*.54f);
                }
                if(!cold && y>.635f){
                    float z=(y-.635f)/.365f;
                    float ripple=noise(28*x+line*90+1.5f*t+y*65);
                    c=blend(color(0xff9965),color(0x441b41),z+.17f*(line+ripple-1));
                    float dist=fabsf(dx+(line-.5f)*.15f*z);
                    c=blend(c,color(0xffea9e),(.11f+.02f*twinkle-dist)*8*(1-z*.75f));
                    if(dist<(.025f+.2f*z)*(twinkle*.5f+ripple*.65f) && ripple+twinkle>1.08f) c=color(0xfff9ce);
                    if(ridges[i][5] < .635f && y<.65f+.03f*line-.06f*x) c=color(0x291733);
                    // A small boat sails across the bay.
                    float u=(x-.18f-t*.60f)*w/h,v=.787f-y+.0015f*sinf(56*t);
                    if ((v>0 && v<.014f && fabsf(u)<.038f+v*.62f) || (v>0 && v<.145f && fabsf(u)<.0016f)) c=color(0x231425);
                    if(v>.02f && v<.14f && u<-.003f && u>(v-.14f)*.36f) c=color(0xfff6d1);
                    if(v>.02f && v<.112f && u>.003f && u<(.112f-v)*.36f) c=color(0xffd79e);
                    if(v<0 && v>-.11f && fabsf(u+line*.018f-.009f)<.035f+v*.24f) c=blend(c,color(0xffddac),ripple*.5f);
                }
                c+=(hash(j*w+i)-.5f)*(cold?17:8);
                for(int k=0;k<3;k++) frame[(j*w+i)*3+k]=fminf(255,fmaxf(0,c[k]));
            }
        }
        fwrite(frame,1,w*h*3,stdout);
    }
}

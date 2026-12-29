#include "Star.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
static inline float clamp(float x,float a,float b){return fmaxf(a,fminf(x,b));}
static inline float sample(const float *m,float x,float y){
 if(x<0||y<0||x>=199||y>=199)return 0;
 int i=(int)y*200+(int)x; x-=floorf(x);y-=floorf(y);
 return (m[i]*(1-x)+m[i+1]*x)*(1-y)+(m[i+200]*(1-x)+m[i+201]*x)*y;
}
static inline float intensity(const uint8_t *m,int w,float x,float y){
 x=clamp(x-0.5f,0,w-1.001f);y=clamp(y-0.5f,0,w-1.001f);
 int i=(int)y*w+(int)x; x-=floorf(x);y-=floorf(y);
 return (m[i]*(1-x)+m[i+1]*x)*(1-y)+(m[i+w]*(1-x)+m[i+w+1]*x)*y;
}
// Compare the contrast across all four arcs, ignoring gradients common to both sides.
typedef struct {float x,y,dx,dy;} Edge;
static float score(const uint8_t *m,int w,const Edge *e,int n,float x,float y,float size){
 float total=0, s=size/72.0f;
 for(int j=0;j<n;j++){
  float a=x+s*e[j].x,b=y+s*e[j].y,dx=e[j].dx,dy=e[j].dy;
  float inside=intensity(m,w,a-dx,b-dy),outside=intensity(m,w,a+dx,b+dy);
  total+=clamp((inside-outside)/fmaxf(55,235-outside),-.4,.42);
 }
 return total/n;
}
int locate(const uint8_t *m,int w,const float *pattern,float *fit){
 Edge ed[96];int n=0;
 for(int k=0;k<96;k++){
  float a=2*M_PI*(k+.5f)/96,dx=cosf(a),dy=sinf(a),r=0;
  while(r<38&&sample(pattern,99.5f+r*dx,99.5f+r*dy)>.15)r+=.075f;
  float x=r*dx,y=r*dy,xx=99.5f+x,yy=99.5f+y;
  float nx=sample(pattern,xx-1,yy)-sample(pattern,xx+1,yy),ny=sample(pattern,xx,yy-1)-sample(pattern,xx,yy+1);
  float h=hypotf(nx,ny)+1e-6f;
  ed[n++]=(Edge){x,y,1.6f*nx/h,1.6f*ny/h};
 }
 float best=-1,x0=w/2,y0=w/2,d0=w*.6;
 int step=w>180?3:2;
 for(int pass=0;pass<3;pass++){
  float st=pass==0?step:(pass==1?1:.25f);
  float rad=pass==1?step*2:1;
  float xm=x0,ym=y0,dm=d0;
  float lo=pass==0?fmaxf(12,w*.22f):dm-rad*2;
  float hi=pass==0?w-2:dm+rad*2;
  float top=-1;
  for(float d=lo;d<=hi;d+=2*st){
   float pad=d/2;
   if(pad<5||pad>w/2)continue;
   float xmin=pass?xm-rad:pad,xmax=pass?xm+rad:w-pad;
   float ymin=pass?ym-rad:pad,ymax=pass?ym+rad:w-pad;
   for(float y=ymin;y<=ymax;y+=st)for(float x=xmin;x<=xmax;x+=st){
    if(x<pad||y<pad||x>w-pad||y>w-pad)continue;
    float q=score(m,w,ed,96,x,y,d);
    if(q>top){top=q;x0=x;y0=y;d0=d;}
   }
  }
  best=top;
 }
 // Final least-squares alignment: minimise the contrast remaining on the cleaned contour.
 float cost=1e20f,bx=x0,by=y0,bd=d0;
 for(float y=y0-1.5;y<=y0+1.5;y+=.25)for(float x=x0-1.5;x<=x0+1.5;x+=.25)for(float d=d0-5;d<=d0+5;d+=.5){
  if(d<10||x<d*.5||y<d*.5||x>w-d*.5||y>w-d*.5)continue;
  float loss=0;
  for(int j=0;j<96;j++){
   float xx=x+ed[j].x*d/72,yy=y+ed[j].y*d/72;
   int u=(int)xx,v=(int)yy;
   if(u<2||v<2||u>=w-2||v>=w-2)continue;
   float prev=0;
   for(int l=-2;l<=2;l++){
    int a=u+roundf(l*ed[j].dx/1.6f),b=v+roundf(l*ed[j].dy/1.6f);
    float alpha=sample(pattern,99.5f+(a+.5f-x)*72/d,99.5f+(b+.5f-y)*72/d);
    float c=(m[b*w+a]-235*alpha)/(1-alpha);
    if(l!=-2)loss+=fminf(fabsf(c-prev),22);
    prev=c;
   }
  }
  if(loss<cost){cost=loss;bx=x;by=y;bd=d;}
 }
 fit[0]=roundf(bx);fit[1]=roundf(by);fit[2]=roundf(bd);fit[3]=best;fit[4]=1;
 return best>.078;
}
static uint8_t byte(float x){return (uint8_t)clamp(roundf(x),0,255);}
void clean(uint8_t *buf,int w,const float *pattern,const float *fit){
 int N=w*w;float s=72/fit[2];float *alpha=malloc(2*N*sizeof(float)); if(!alpha) abort(); float *p=alpha+N;
 for(int y=0;y<w;y++)for(int x=0;x<w;x++){
  int i=y*w+x;
  float a=sample(pattern,99.5f+(x+.5f-fit[0])*s,99.5f+(y+.5f-fit[1])*s)*fit[4];
  alpha[i]=a;p[i]=(buf[i]-235*a)/(1-a);buf[i]=byte(p[i]);
 }
 for(int y=0;y<w;y+=2)for(int x=0;x<w;x+=2){
  int i=x+y*w;
  float a=(alpha[i]+alpha[i+1]+alpha[i+w]+alpha[i+w+1])*.25f;
  if(a==0)continue;
  for(int k=N+y*w/4+x/2;k<N+N/2;k+=N/4){
   buf[k]=byte((buf[k]-128*a*.90f)/(1-a*.90f));
  }
 }
 // Light edge-preserving smoothing only along the compressed outline.
 for(int y=3;y<w-3;y++)for(int x=3;x<w-3;x++){
  int i=y*w+x;float a=alpha[i];
  if(fabsf(a-alpha[i+3])+fabsf(a-alpha[i-3])+fabsf(a-alpha[i+3*w])+fabsf(a-alpha[i-3*w])<.045f)continue;
  float q=0,b=0;
  for(int v=-3;v<=3;v++)for(int u=-3;u<=3;u++){
   float c=p[i+v*w+u],d=c-p[i],wt=1.f/(1.f+(u*u+v*v)*.14f+d*d*.005f);
   wt*=wt;q+=wt*c;b+=wt;
  }
  buf[i]=byte(q/b);
 }
 free(alpha);
}

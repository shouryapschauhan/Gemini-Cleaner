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
static float score(const uint8_t *m,int w,const Edge *e,int n,float x,float y,float size,int photo){
 float total=0, s=size/72.0f;
 for(int j=0;j<n;j++){
  float a=x+s*e[j].x,b=y+s*e[j].y,dx=e[j].dx,dy=e[j].dy;
  float inside=intensity(m,w,a-dx,b-dy),outside=intensity(m,w,a+dx,b+dy);
  total+=clamp((inside-outside)/fmaxf(photo ? 24:55,235-outside),-.4,photo ? .92f:.42f);
 }
 return total/n;
}
static int locateImpl(const uint8_t *m,int w,const float *pattern,float *fit,int photo){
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
    float q=score(m,w,ed,96,x,y,d,photo);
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
    if(photo) alpha=clamp(alpha*clamp(best,.15f,.8f)/.30f,0,.87f);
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
int locate(const uint8_t *m,int w,const float *pattern,float *fit){return locateImpl(m,w,pattern,fit,0);}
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

// Still images have different opacity and scale from video. Estimate the
// effective opacity from paired samples on both sides of the star boundary.
static int compareFloat(const void *a,const void *b){
 float x=*(const float*)a,y=*(const float*)b;return (x>y)-(x<y);
}
int restorePhoto(uint8_t *rgba,int w,const float *pat,float *fit,float strength){
 int N=w*w;
 uint8_t *lum=malloc(N);
 if(!lum)return 0;
 for(int j=0;j<N;j++){
  uint8_t *c=rgba+4*j;
  lum[j]=16+((66*c[0]+129*c[1]+25*c[2]+128)>>8);
 }
 if(!locateImpl(lum,w,pat,fit,1)){free(lum);return 0;}
 float vals[192];int count=0;
 float x=fit[0],y=fit[1],side=fit[2];
 for(int k=0;k<192;k++){
  float a=2*M_PI*(k+0.5f)/192,dx=cosf(a),dy=sinf(a),r=0;
  while(r<39&&sample(pat,99.5f+r*dx,99.5f+r*dy)>.15f)r+=.1f;
  float u=99.5f+r*dx,v=99.5f+r*dy;
  float nx=sample(pat,u-1,v)-sample(pat,u+1,v),ny=sample(pat,u,v-1)-sample(pat,u,v+1);
  float d=clamp(side/20,1.85f,6.5f)/(hypotf(nx,ny)+1e-6f);
  float xx=x+r*dx*side/72,yy=y+r*dy*side/72;
  float inside=intensity(lum,w,xx-d*nx,yy-d*ny);
  float outside=intensity(lum,w,xx+d*nx,yy+d*ny);
  if(outside<221)vals[count++]=(inside-outside)/(235-outside);
 }
 free(lum);
 if(count<20)return 0;
 qsort(vals,count,sizeof(float),compareFloat);
 float opacity=vals[count/2];
 if(opacity<.08f)return 0;
 if(fabsf(opacity-.30f)<.014f)opacity=.30f;
 opacity=clamp(opacity*strength,.025f,.88f);
 fit[4]=opacity;
 for(int j=0;j<N;j++){
  float px=(j%w+.5f-x)*72/side,py=(j/w+.5f-y)*72/side;
  float a=opacity*clamp(sample(pat,99.5f+px,99.5f+py)/.30f,0,1);
  if(a<.001f)continue;
  uint8_t *c=rgba+4*j;
  for(int k=0;k<3;k++)c[k]=byte(clamp((c[k]-c[3]*a)/(1-a),0,c[3]));
 }
 // Repair subpixel rounding along the contour. Prefer the direction
 // with the smoothest continuation on both sides of the affected ring.
 uint8_t *tmp=malloc(N*4);
 float *shape=malloc(N*sizeof(float));
 if(!tmp||!shape){free(tmp);free(shape);return 1;}
 memcpy(tmp,rgba,N*4);
 int margin=(int)clamp(roundf(side/36.f),2,5);
 for(int j=0;j<N;j++)
  shape[j]=sample(pat,99.5f+(j%w+.5f-x)*72/side,99.5f+(j/w+.5f-y)*72/side)/.30f;
 for(int j=0;j<N;j++){
  int u=j%w,v=j/w;
  if(u<margin||u>=w-margin||v<margin||v>=w-margin||tmp[4*j+3]!=255)continue;
  float lo=shape[j],hi=shape[j];
  for(int s=-margin;s<=margin;s++) {
   lo=fminf(lo,fminf(shape[j+s],shape[j+s*w]));hi=fmaxf(hi,fmaxf(shape[j+s],shape[j+s*w]));
  }
  if(hi-lo<.23f)continue;
  float weight=0,sum[3]={0};
  for(int k=0;k<20;k++){
   float cs=cosf(k*M_PI/20),sn=sinf(k*M_PI/20);
   int a=-1,b=-1,da=0,db=0;
   for(int r=margin+1;r<=margin*3+2;r++){
    int dx=roundf(cs*r),dy=roundf(sn*r);
    if(u-dx<0||u+dx<0||u-dx>=w||u+dx>=w||v-dy<0||v+dy>=w)break;
    int delta=dy*w+dx;
    if(a<0&&(shape[j-delta]<.025f||shape[j-delta]>.975f)){a=j-delta;da=r;}
    if(b<0&&(shape[j+delta]<.025f||shape[j+delta]>.975f)){b=j+delta;db=r;}
    if(a>=0&&b>=0)break;
   }
   if(a<0||b<0||tmp[a*4+3]!=255||tmp[b*4+3]!=255)continue;
   float penalty=40.f+da*da+db*db,colors[3];
   for(int ch=0;ch<3;ch++){
    float left=tmp[4*a+ch],right=tmp[4*b+ch];
    colors[ch]=(left*db+right*da)/(da+db);
    float d=left-right,d0=colors[ch]-tmp[4*j+ch];
    penalty+=d*d+.12f*d0*d0;
   }
   float wt=1/(penalty*penalty);
   for(int ch=0;ch<3;ch++)sum[ch]+=wt*colors[ch];
   weight+=wt;
  }
  if(weight>0)for(int ch=0;ch<3;ch++)
    rgba[4*j+ch]=byte(.04f*tmp[4*j+ch]+.96f*sum[ch]/weight);
 }
 free(tmp);free(shape);
 return 1;
}

#include <stdint.h>
int locate(const uint8_t *y,int w,const float *pattern,float *fit);
void clean(uint8_t *buf,int w,const float *pattern,const float *fit);
int restorePhoto(uint8_t *rgba,int w,const float *pattern,float *fit,float strength);

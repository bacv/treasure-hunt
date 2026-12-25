#define _GNU_SOURCE
#include <stdlib.h>
#include <sys/syscall.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
static long shift(void) {
  static long value = 0;
  static int known = 0;
  if (!known) {
    const char* text = getenv("CLOCK_SHIFT");
    if (text) {
      int minus = *text == 45;
      for (text += minus; *text >= 48 && *text <= 57; text++) value = value * 10 + *text - 48;
      if (minus) value = -value;
    }
    known = 1;
  }
  return value;
}
int clock_gettime(clockid_t id, struct timespec* at) {
  int result = syscall(SYS_clock_gettime, id, at);
  if (result == 0 && (id == CLOCK_REALTIME || id == CLOCK_REALTIME_COARSE)) at->tv_sec += shift();
  return result;
}
int gettimeofday(struct timeval* restrict at, void* restrict zone) {
  struct timespec now;
  clock_gettime(CLOCK_REALTIME, &now);
  if (at) {
    at->tv_sec = now.tv_sec;
    at->tv_usec = now.tv_nsec / 1000;
  }
  return 0;
}
time_t time(time_t* at) {
  struct timespec now;
  clock_gettime(CLOCK_REALTIME, &now);
  if (at) *at = now.tv_sec;
  return now.tv_sec;
}
int timespec_get(struct timespec* at, int base) {
  if (base != TIME_UTC) return 0;
  clock_gettime(CLOCK_REALTIME, at);
  return base;
}

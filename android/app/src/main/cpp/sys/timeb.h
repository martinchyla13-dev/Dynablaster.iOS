#pragma once

#include <sys/time.h>

// The DOS BIOS uses only the local wall clock and its milliseconds.
struct timeb {
    time_t time;
    unsigned short millitm;
};

static inline int ftime(struct timeb *result) {
    struct timeval now{};
    int status = gettimeofday(&now, nullptr);
    result->time = now.tv_sec;
    result->millitm = now.tv_usec / 1000;
    return status;
}

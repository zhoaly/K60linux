// SPDX-License-Identifier: GPL-2.0-only
/* Bounded Mondrian ABL auto-refresh cadence test. */
#define main abl_display_probe_main
#include "abl-display-probe.c"
#undef main

#include <signal.h>
#include <stdlib.h>

#define INTF1 0x36000
#define INTF_STATUS 0x26c
#define INTF_MUX 0x25c
#define INTF_TEAR_CHECK 0x284
#define INTF_AUTOREFRESH 0x2b4
#define ABL_DEFAULT_REFRESH (BIT(31) | 60)

static volatile sig_atomic_t interrupted;

static void stop_probe(int signal)
{
    interrupted = signal;
}

static double seconds_now(void)
{
    struct timespec time;

    clock_gettime(CLOCK_MONOTONIC, &time);
    return (double)time.tv_sec + (double)time.tv_nsec / 1000000000;
}

static bool intf_idle(const volatile uint32_t *dpu)
{
    return !read_reg(dpu, ctl[0] + CTL_START) &&
           !read_reg(dpu, INTF1 + INTF_STATUS);
}

int main(int argc, char **argv)
{
    struct sigaction stop = {.sa_handler = stop_probe};
    volatile uint32_t *dpu;
    char *end;
    double start, now;
    uint32_t underruns, before, count;
    long duration, interval;
    int fd, result = 1;

    if (argc != 3)
        return 2;
    interval = strtol(argv[1], &end, 10);
    if (*end || interval < 1 || interval > 60)
        return 2;
    duration = strtol(argv[2], &end, 10);
    if (*end || duration < 1 || duration > 75)
        return 2;
    if (!contains("/sys/class/graphics/fb0/name", "simpledrmdrmfb"))
        return 2;

    fd = open("/dev/mem", O_CLOEXEC | O_RDWR | O_SYNC);
    if (fd < 0)
        return 2;
    dpu = mmap(NULL, DPU_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fd, DPU_BASE);
    close(fd);
    if (dpu == MAP_FAILED)
        return 2;
    setvbuf(stdout, NULL, _IOLBF, 0);
    sigemptyset(&stop.sa_mask);
    sigaction(SIGINT, &stop, NULL);
    sigaction(SIGTERM, &stop, NULL);
    sigaction(SIGHUP, &stop, NULL);

    if (!splash_source(dpu) || read_reg(dpu, ctl[0] + CTL_INTF_ACTIVE) != BIT(1) ||
        !(read_reg(dpu, ctl[0] + CTL_TOP) & CTL_CMD_MODE) ||
        (read_reg(dpu, INTF1 + INTF_MUX) & 0xf) ||
        read_reg(dpu, INTF1 + INTF_TEAR_CHECK) != 1 ||
        read_reg(dpu, INTF1 + INTF_AUTOREFRESH) != ABL_DEFAULT_REFRESH) {
        fprintf(stderr, "Unexpected ABL command-mode state\n");
        goto unmap;
    }

    write_reg(dpu, INTF1 + INTF_AUTOREFRESH, ABL_DEFAULT_REFRESH & ~BIT(31));
    pause_us(34000);
    if (interrupted || !intf_idle(dpu))
        goto restore;
    underruns = read_reg(dpu, INTF1 + INTF_UNDERRUN_COUNT);
    before = read_reg(dpu, INTF1 + INTF_FRAME_COUNT);
    count = before;
    start = seconds_now();
    write_reg(dpu, INTF1 + INTF_AUTOREFRESH, BIT(31) | (uint32_t)interval);
    if (read_reg(dpu, INTF1 + INTF_AUTOREFRESH) != (BIT(31) | (uint32_t)interval))
        goto restore;
    printf("READY interval=%ld at=%.6f before=%u underruns=%u\n",
           interval, start, before, underruns);

    do {
        uint32_t next = read_reg(dpu, INTF1 + INTF_FRAME_COUNT);

        now = seconds_now();
        if (read_reg(dpu, INTF1 + INTF_UNDERRUN_COUNT) != underruns ||
            (read_reg(dpu, ABL_IRQ_STATUS) & ABL_INTF1_UNDERRUN)) {
            fprintf(stderr, "DPU underrun\n");
            goto restore;
        }
        if (next != count) {
            printf("FRAME %.6f %u\n", now, next);
            count = next;
        } else if ((now - start > 2 && count == before)) {
            fprintf(stderr, "No scanout after changing cadence\n");
            goto restore;
        }
        pause_us(650);
    } while (!interrupted && now - start < duration);
    printf("SUMMARY seconds=%.6f frames=%u fps=%.3f\n",
           now - start, count - before, (count - before) / (now - start));
    result = 0;

restore:
    write_reg(dpu, INTF1 + INTF_AUTOREFRESH, ABL_DEFAULT_REFRESH);
    printf("RESTORED autorefresh=0x%08x\n", read_reg(dpu, INTF1 + INTF_AUTOREFRESH));
    if (read_reg(dpu, INTF1 + INTF_AUTOREFRESH) != ABL_DEFAULT_REFRESH)
        result = 1;
unmap:
    munmap((void *)dpu, DPU_SIZE);
    return result;
}

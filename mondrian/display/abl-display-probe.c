// SPDX-License-Identifier: GPL-2.0-only
/* RAM-only diagnostic for the firmware-initialized Mondrian display. */
#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define BIT(n) (UINT32_C(1) << (n))
#define ARRAY_SIZE(a) (sizeof(a) / sizeof((a)[0]))
#define DPU_BASE 0xae00000
#define DPU_SIZE 0x40000
#define DSI_BASE 0xae94000
#define DSI_SIZE 0x1000
#define SPLASH_BASE 0xb8000000

#define CTL_TOP 0x014
#define CTL_START 0x01c
#define CTL_INTF_ACTIVE 0x0f4
#define CTL_CMD_MODE BIT(17)
#define INTF_FRAME_COUNT 0x0ac
#define INTF_UNDERRUN_COUNT 0x268
#define SSPP_SRC0 0x014
#define ABL_INTF1 0x36000
#define ABL_INTF_MUX 0x25c
#define ABL_INTF_STATUS 0x26c
#define ABL_TEAR_CHECK 0x284
#define ABL_AUTOREFRESH 0x2b4
#define ABL_REFRESH_NORMAL (BIT(31) | 60)
#define ABL_REFRESH_FAST (BIT(31) | 1)
#define ABL_IRQ_STATUS 0x1014
#define ABL_INTF1_UNDERRUN BIT(26)

/* SM8450 6G physical offsets include the four-byte hardware revision slot. */
#define DSI_HW_VERSION 0x000
#define DSI_CTRL 0x004
#define DSI_STATUS 0x008
#define DSI_DMA_CTRL 0x03c
#define DSI_DMA_LENGTH 0x04c
#define DSI_ACK_ERROR 0x068
#define DSI_READBACK_0 0x06c
#define DSI_TRIGGER_CTRL 0x084
#define DSI_DMA_TRIGGER 0x090
#define DSI_LANE_STATUS 0x0a8
#define DSI_LANE_CTRL 0x0ac
#define DSI_TIMEOUT_STATUS 0x0c0
#define DSI_CLKOUT_TIMING 0x0c4
#define DSI_INTR_CTRL 0x110
#define DSI_TPG_CTRL 0x15c
#define DSI_TPG_FIFO_DATA 0x17c
#define DSI_READBACK_CTRL 0x1d4
#define DSI_TPG_FIFO_RESET 0x1ec
#define DSI_ENABLED_CMD_4LANE 0x0f5
#define DSI_CTRL_MODE_MASK 0x0f7
#define DSI_BUSY_MASK 0x01f
#define DSI_DMA_DONE BIT(0)
#define DSI_BTA_DONE BIT(20)
#define DSI_INTERRUPT_STATUS_MASK (BIT(0) | BIT(8) | BIT(10) | BIT(12) | BIT(14) | \
                                   BIT(16) | BIT(20) | BIT(24) | BIT(28) | BIT(30))
#define DSI_SW_TRIGGER 4
#define DSI_DMA_TRIGGER_MASK 7

static const unsigned int ctl[] = {0x16000, 0x17000, 0x18000, 0x19000, 0x1a000, 0x1b000};
static const unsigned int intf[] = {0x35000, 0x36000, 0x37000, 0x38000};
static const unsigned int sspp[] = {0x5000, 0x7000, 0x9000, 0xb000,
                                   0x25000, 0x27000, 0x29000, 0x2b000};

static uint32_t read_reg(const volatile uint32_t *base, unsigned int offset)
{
    return base[offset / sizeof(uint32_t)];
}

static void write_reg(volatile uint32_t *base, unsigned int offset, uint32_t value)
{
    base[offset / sizeof(uint32_t)] = value;
    __asm__ volatile("dsb sy" ::: "memory");
}

static void pause_us(long us)
{
    struct timespec wait = { .tv_sec = us / 1000000, .tv_nsec = (us % 1000000) * 1000 };

    while (nanosleep(&wait, &wait) && errno == EINTR)
        ;
}

static bool contains(const char *path, const char *needle)
{
    char buf[32768];
    FILE *file = fopen(path, "r");

    if (!file)
        return false;
    size_t size = fread(buf, 1, sizeof(buf), file);
    fclose(file);

    size_t length = strlen(needle);
    for (size_t i = 0; i + length <= size; i++)
        if (!memcmp(buf + i, needle, length))
            return true;
    return false;
}

static bool splash_source(const volatile uint32_t *dpu)
{
    for (size_t i = 0; i < ARRAY_SIZE(sspp); i++)
        if (read_reg(dpu, sspp[i] + SSPP_SRC0) == SPLASH_BASE)
            return true;
    return false;
}

static int set_autorefresh(volatile uint32_t *dpu, bool fast)
{
    uint32_t before = read_reg(dpu, ABL_INTF1 + ABL_AUTOREFRESH);
    uint32_t target = fast ? ABL_REFRESH_FAST : ABL_REFRESH_NORMAL;

    if (access("/sys/bus/platform/devices/b8000000.framebuffer/k60_abl_status", F_OK) == 0 ||
        read_reg(dpu, ctl[0] + CTL_INTF_ACTIVE) != BIT(1) ||
        !(read_reg(dpu, ctl[0] + CTL_TOP) & CTL_CMD_MODE) ||
        (read_reg(dpu, ABL_INTF1 + ABL_INTF_MUX) & 0xf) ||
        read_reg(dpu, ABL_INTF1 + ABL_TEAR_CHECK) != 1 ||
        (before != ABL_REFRESH_NORMAL && before != ABL_REFRESH_FAST)) {
        fprintf(stderr, "Expected ABL-owned INTF1 with firmware tear sync\n");
        return 1;
    }
    if (before == target)
        return 0;

    write_reg(dpu, ABL_INTF1 + ABL_AUTOREFRESH, before & ~BIT(31));
    pause_us(34000);
    if (read_reg(dpu, ctl[0] + CTL_START) ||
        read_reg(dpu, ABL_INTF1 + ABL_INTF_STATUS))
        goto restore;

    uint32_t frames = read_reg(dpu, ABL_INTF1 + INTF_FRAME_COUNT);
    write_reg(dpu, ABL_INTF1 + ABL_AUTOREFRESH, target);
    if (read_reg(dpu, ABL_INTF1 + ABL_AUTOREFRESH) != target)
        goto restore;
    if (fast) {
        pause_us(110000);
        uint32_t sent = read_reg(dpu, ABL_INTF1 + INTF_FRAME_COUNT) - frames;

        if (sent < 4 || sent > 10 || (read_reg(dpu, ABL_IRQ_STATUS) & ABL_INTF1_UNDERRUN))
            goto restore;
    }
    printf("ABL_AUTOREFRESH_CONFIG=%08x\n", target);
    return 0;

restore:
    write_reg(dpu, ABL_INTF1 + ABL_AUTOREFRESH, ABL_REFRESH_NORMAL);
    fprintf(stderr, "ABL refresh transition failed, restored %#x\n",
            read_reg(dpu, ABL_INTF1 + ABL_AUTOREFRESH));
    return 1;
}

static void counters(const volatile uint32_t *dpu, const char *phase)
{
    for (size_t i = 0; i < ARRAY_SIZE(intf); i++)
        printf("ABL_FRAME %s intf=%05x frames=%u underrun=%u\n", phase, intf[i],
               read_reg(dpu, intf[i] + INTF_FRAME_COUNT),
               read_reg(dpu, intf[i] + INTF_UNDERRUN_COUNT));
}

static void snapshot(const volatile uint32_t *dpu, const volatile uint32_t *dsi)
{
    printf("ABL_DSI version=%08x ctrl=%08x status=%08x lane_status=%08x lane_ctrl=%08x clkout=%08x trig=%08x dma=%08x intr=%08x\n",
           read_reg(dsi, DSI_HW_VERSION), read_reg(dsi, DSI_CTRL), read_reg(dsi, DSI_STATUS),
           read_reg(dsi, DSI_LANE_STATUS), read_reg(dsi, DSI_LANE_CTRL),
           read_reg(dsi, DSI_CLKOUT_TIMING), read_reg(dsi, DSI_TRIGGER_CTRL),
           read_reg(dsi, DSI_DMA_CTRL), read_reg(dsi, DSI_INTR_CTRL));
    for (size_t i = 0; i < ARRAY_SIZE(ctl); i++)
        printf("ABL_CTL ctl=%05x top=%08x active=%08x start=%08x\n", ctl[i],
               read_reg(dpu, ctl[i] + CTL_TOP), read_reg(dpu, ctl[i] + CTL_INTF_ACTIVE),
               read_reg(dpu, ctl[i] + CTL_START));
    printf("ABL_SPLASH_SOURCE=%d\n", splash_source(dpu));
    counters(dpu, "idle-before");
    pause_us(80000);
    counters(dpu, "idle-after");
}

static int kick(volatile uint32_t *dpu)
{
    unsigned int active = 0;

    for (size_t i = 0; i < ARRAY_SIZE(ctl); i++) {
        if (!read_reg(dpu, ctl[i] + CTL_INTF_ACTIVE))
            continue;
        if (active || !(read_reg(dpu, ctl[i] + CTL_TOP) & CTL_CMD_MODE)) {
            fprintf(stderr, "Unexpected active CTL configuration\n");
            return 1;
        }
        active = ctl[i];
    }
    if (!active || !splash_source(dpu) || read_reg(dpu, active + CTL_START) & BIT(0)) {
        fprintf(stderr, "No unambiguous idle command-mode CTL for the splash buffer\n");
        return 1;
    }

    counters(dpu, "kick-before");
    write_reg(dpu, active + CTL_START, 1);
    pause_us(80000);
    printf("ABL_CTL_KICK=1 ctl=%05x start=%08x\n", active, read_reg(dpu, active + CTL_START));
    counters(dpu, "kick-after");
    return 0;
}

struct dsi_transfer_result {
    uint32_t intr_at_dma;
    uint32_t intr;
    uint32_t status;
    uint32_t readback_ctrl;
    uint32_t words[4];
    uint32_t ack;
    uint32_t timeout;
};

static unsigned int rx_count(uint32_t control)
{
    return (control >> 16) & 0xff;
}

static int fifo_transfer(volatile uint32_t *dsi, const uint32_t packet[2],
                         unsigned int length, bool read,
                         struct dsi_transfer_result *result)
{
    uint32_t saved_dma = read_reg(dsi, DSI_DMA_CTRL);
    uint32_t saved_trig = read_reg(dsi, DSI_TRIGGER_CTRL);
    uint32_t saved_len = read_reg(dsi, DSI_DMA_LENGTH);
    uint32_t enables = read_reg(dsi, DSI_INTR_CTRL) & ~DSI_INTERRUPT_STATUS_MASK;
    uint32_t clear = DSI_DMA_DONE | (read ? DSI_BTA_DONE : 0);

    if ((read_reg(dsi, DSI_STATUS) & DSI_BUSY_MASK) || read_reg(dsi, DSI_TPG_CTRL)) {
        fprintf(stderr, "Retained command engine is busy or the TPG is in use\n");
        return 1;
    }
    if (read) {
        write_reg(dsi, DSI_READBACK_CTRL, 1);
        write_reg(dsi, DSI_READBACK_CTRL, 0);
        if (rx_count(read_reg(dsi, DSI_READBACK_CTRL))) {
            fprintf(stderr, "Readback byte count did not clear\n");
            return 1;
        }
    }

    /*
     * The downstream FIFO path consumes two embedded DMA words. Keep the
     * existing single-link role and restore controller settings afterward.
     */
    write_reg(dsi, DSI_INTR_CTRL, enables | clear);
    write_reg(dsi, DSI_TPG_CTRL, BIT(1) | BIT(2) | (3 << 16));
    write_reg(dsi, DSI_TPG_FIFO_DATA, packet[0]);
    write_reg(dsi, DSI_TPG_FIFO_DATA, packet[1]);
    write_reg(dsi, DSI_DMA_CTRL, (saved_dma & ~(BIT(31) | BIT(29) | BIT(24))) |
                               BIT(28) | BIT(26));
    write_reg(dsi, DSI_DMA_LENGTH, length);
    write_reg(dsi, DSI_TRIGGER_CTRL, (saved_trig & ~DSI_DMA_TRIGGER_MASK) | DSI_SW_TRIGGER);
    write_reg(dsi, DSI_DMA_TRIGGER, 1);

    for (int i = 0; i < 80; i++) {
        result->intr_at_dma = read_reg(dsi, DSI_INTR_CTRL);
        if (result->intr_at_dma & DSI_DMA_DONE)
            break;
        pause_us(500);
    }
    result->intr = result->intr_at_dma;
    if (read) {
        /* Observe the same nominal 20 ms receive window as the cold probe. */
        for (int i = 0; i < 40; i++) {
            result->intr |= read_reg(dsi, DSI_INTR_CTRL);
            result->readback_ctrl = read_reg(dsi, DSI_READBACK_CTRL);
            if (rx_count(result->readback_ctrl) >= 4 &&
                (result->intr & DSI_BTA_DONE))
                break;
            pause_us(500);
        }
        result->intr |= read_reg(dsi, DSI_INTR_CTRL);
        result->readback_ctrl = read_reg(dsi, DSI_READBACK_CTRL);
        for (size_t i = 0; i < ARRAY_SIZE(result->words); i++)
            result->words[i] = read_reg(dsi, DSI_READBACK_0 + i * sizeof(uint32_t));
        result->ack = read_reg(dsi, DSI_ACK_ERROR);
        result->timeout = read_reg(dsi, DSI_TIMEOUT_STATUS);
    }
    result->status = read_reg(dsi, DSI_STATUS);
    if (result->status & (read ? DSI_BUSY_MASK : BIT(1))) {
        fprintf(stderr, "Transfer engine stayed busy; let the RAM probe reboot to recover\n");
        return 2;
    }
    write_reg(dsi, DSI_TPG_CTRL, 0);
    write_reg(dsi, DSI_TPG_FIFO_RESET, 1);
    pause_us(5);
    write_reg(dsi, DSI_TPG_FIFO_RESET, 0);
    write_reg(dsi, DSI_DMA_LENGTH, saved_len);
    write_reg(dsi, DSI_DMA_CTRL, saved_dma);
    write_reg(dsi, DSI_TRIGGER_CTRL, saved_trig);
    write_reg(dsi, DSI_INTR_CTRL, enables | (result->intr & clear));
    return !(result->intr & DSI_DMA_DONE);
}

static int brightness(volatile uint32_t *dsi, unsigned int level)
{
    const uint32_t packet[] = {
        0xc0390003, 0xff000051 | ((level >> 8) << 8) | ((level & 255) << 16),
    };
    struct dsi_transfer_result result = {0};
    int rc = fifo_transfer(dsi, packet, 8, false, &result);

    printf("ABL_DCS dbv=%u dma_done=%u intr=%08x status=%08x rc=%d\n", level,
           !!(result.intr & DSI_DMA_DONE), result.intr, result.status, rc);
    return rc;
}

static int set_display(volatile uint32_t *dsi, bool on)
{
    unsigned int command = on ? 0x29 : 0x28;
    const uint32_t packet[] = {0x80050000 | command, 0};
    struct dsi_transfer_result result = {0};
    int rc = fifo_transfer(dsi, packet, 4, false, &result);

    printf("ABL_DCS display=%s command=%02x dma_done=%u intr=%08x status=%08x rc=%d\n",
           on ? "on" : "off", command, !!(result.intr & DSI_DMA_DONE),
           result.intr, result.status, rc);
    return rc;
}

static int dcs_read(volatile uint32_t *dsi, unsigned int command, bool split)
{
    unsigned int expected = command == 0x0a ? 1 : 2;
    /* Qualcomm DMA words contain parameters, MIPI type, then flags MSB. */
    uint32_t size_packet = 0x00370000 | expected;
    uint32_t read_packet = 0xa0060000 | command;
    uint32_t packet[] = {size_packet, read_packet};
    struct dsi_transfer_result result = {0};
    int rc;

    if (split) {
        const uint32_t prefix[] = {size_packet | BIT(31), 0};

        rc = fifo_transfer(dsi, prefix, 4, false, &result);
        printf("ABL_DCS_RETURN_SIZE req=%02x dma_done=%u rc=%d\n",
               command, !!(result.intr & DSI_DMA_DONE), rc);
        if (rc)
            return rc;
        packet[0] = read_packet;
        packet[1] = 0; /* Pad the FIFO, transmit a single DWORD. */
    }
    memset(&result, 0, sizeof(result));
    rc = fifo_transfer(dsi, packet, split ? 4 : 8, true, &result);
    unsigned int count = rx_count(result.readback_ctrl);
    unsigned int type = (result.words[0] >> 24) & 0x3f;

    printf("ABL_DCS_RX req=%02x split=%d expected=%u dma_done=%u bta=%u->%u count=%u ctrl=%08x intr=%08x status=%08x ack=%08x timeout=%08x rc=%d\n",
           command, split, expected, !!(result.intr & DSI_DMA_DONE),
           !!(result.intr_at_dma & DSI_BTA_DONE), !!(result.intr & DSI_BTA_DONE),
           count, result.readback_ctrl, result.intr, result.status, result.ack,
           result.timeout, rc);
    printf("ABL_DCS_RX_WORDS req=%02x data=%08x/%08x/%08x/%08x\n",
           command, result.words[0], result.words[1], result.words[2], result.words[3]);
    if (!rc && (count == 4 || count == 8) && (type == 0x21 || type == 0x22)) {
        unsigned int length = type == 0x21 ? 1 : 2;

        printf("ABL_DCS_REPLY req=%02x type=%02x length=%u data=%02x",
               command, type, length, (result.words[0] >> 16) & 0xff);
        if (length == 2)
            printf(" %02x", (result.words[0] >> 8) & 0xff);
        printf("\n");
        return 0;
    }
    /* Keep a missing reply distinct from an engine/setup failure. */
    return rc ? 2 : 3;
}

int main(int argc, char **argv)
{
    enum { SNAPSHOT, KICK, DIM, BRIGHT, DISPLAY_OFF, DISPLAY_ON, READ_POWER,
           READ_BRIGHTNESS, REFRESH_NORMAL, REFRESH_FAST } action;
    bool split = false;
    const char *panel = "qcom,mdss_dsi_m11a_42_02_0a_dsc_cmd";

    setbuf(stdout, NULL);
    if (argc < 2 || argc > 3) {
        fprintf(stderr, "Expected snapshot, kick, dim, bright, display-off, display-on, "
                        "read-power[-split], read-brightness[-split], "
                        "refresh-normal or refresh-fast [--m11a-confirmed]\n");
        return 2;
    }
    if (!strcmp(argv[1], "snapshot"))
        action = SNAPSHOT;
    else if (!strcmp(argv[1], "kick"))
        action = KICK;
    else if (!strcmp(argv[1], "dim"))
        action = DIM;
    else if (!strcmp(argv[1], "bright"))
        action = BRIGHT;
    else if (!strcmp(argv[1], "display-off"))
        action = DISPLAY_OFF;
    else if (!strcmp(argv[1], "display-on"))
        action = DISPLAY_ON;
    else if (!strcmp(argv[1], "read-power") || !strcmp(argv[1], "read-power-split"))
        action = READ_POWER;
    else if (!strcmp(argv[1], "read-brightness") || !strcmp(argv[1], "read-brightness-split"))
        action = READ_BRIGHTNESS;
    else if (!strcmp(argv[1], "refresh-normal"))
        action = REFRESH_NORMAL;
    else if (!strcmp(argv[1], "refresh-fast"))
        action = REFRESH_FAST;
    else
        return 2;
    if (action >= READ_POWER)
        split = strstr(argv[1], "-split") != NULL;

    if (!contains("/proc/device-tree/compatible", "xiaomi,mondrian") ||
        !contains("/sys/class/graphics/fb0/name", "simpledrmdrmfb")) {
        fprintf(stderr, "Expected Mondrian firmware framebuffer\n");
        return 1;
    }

    bool panel_id = contains("/proc/cmdline", panel) || contains("/proc/bootconfig", panel);
    bool host_confirmed = argc == 3 && action >= DIM && !strcmp(argv[2], "--m11a-confirmed");

    if (argc == 3 && !host_confirmed)
        return 2;
    printf("ABL_PANEL_M11A=%d HOST_CONFIRMED=%d\n", panel_id, host_confirmed);
    if (action >= DIM && !panel_id && !host_confirmed) {
        fprintf(stderr, "Firmware did not identify the expected panel\n");
        return 1;
    }
    bool write = action != SNAPSHOT;
    int fd = open("/dev/mem", (write ? O_RDWR : O_RDONLY) | O_SYNC);
    if (fd < 0) {
        perror("/dev/mem");
        return 1;
    }
    int prot = write ? PROT_READ | PROT_WRITE : PROT_READ;
    volatile uint32_t *dpu = mmap(NULL, DPU_SIZE, prot, MAP_SHARED, fd, DPU_BASE);
    volatile uint32_t *dsi = mmap(NULL, DSI_SIZE, prot, MAP_SHARED, fd, DSI_BASE);
    close(fd);
    if (dpu == MAP_FAILED || dsi == MAP_FAILED) {
        perror("ABL display MMIO");
        return 1;
    }

    if (action == SNAPSHOT) {
        snapshot(dpu, dsi);
        return 0;
    }
    if (read_reg(dsi, DSI_HW_VERSION) != 0x20060000 ||
        (read_reg(dsi, DSI_CTRL) & DSI_CTRL_MODE_MASK) != DSI_ENABLED_CMD_4LANE ||
        !splash_source(dpu)) {
        fprintf(stderr, "Expected active four-lane command link and splash scanout\n");
        return 1;
    }
    if (action == KICK)
        return kick(dpu);
    if (action == DISPLAY_OFF || action == DISPLAY_ON)
        return set_display(dsi, action == DISPLAY_ON);
    if (action == REFRESH_NORMAL || action == REFRESH_FAST)
        return set_autorefresh(dpu, action == REFRESH_FAST);
    if (action >= READ_POWER)
        return dcs_read(dsi, action == READ_POWER ? 0x0a : 0x52, split);
    return brightness(dsi, action == DIM ? 256 : 768);
}

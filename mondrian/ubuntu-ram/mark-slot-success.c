// SPDX-License-Identifier: MIT
// K60-specific GPT update, constrained to the verified boot_b success field.
#define _FILE_OFFSET_BITS 64
#include <errno.h>
#include <fcntl.h>
#include <linux/fs.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

#if __BYTE_ORDER__ != __ORDER_LITTLE_ENDIAN__
#error "This program requires a little-endian target."
#endif

enum { SECTOR = 4096, REGION = 32768, ROW_BYTES = 12288, B_ATTR = 42 * 128 + 48 };
static const uint64_t capacity = 2923429888ULL;
static const uint64_t success = 1ULL << 54;
static const uint64_t retry_mask = 7ULL << 51;

struct table {
    unsigned char raw[REGION];
    size_t header;
    size_t rows;
    uint64_t origin;
};

static uint32_t get32(const void *p) { uint32_t v; memcpy(&v, p, sizeof v); return v; }
static uint64_t get64(const void *p) { uint64_t v; memcpy(&v, p, sizeof v); return v; }
static void put32(void *p, uint32_t v) { memcpy(p, &v, sizeof v); }
static void put64(void *p, uint64_t v) { memcpy(p, &v, sizeof v); }

static uint32_t crc32(const unsigned char *p, size_t size) {
    uint32_t crc = ~0U;
    for (size_t i = 0; i < size; i++) {
        crc ^= p[i];
        for (unsigned bit = 0; bit < 8; bit++)
            crc = (crc >> 1) ^ (0xedb88320U & (0U - (crc & 1U)));
    }
    return ~crc;
}

static void require(bool ok, const char *message) {
    if (!ok) {
        fprintf(stderr, "Refused GPT update: %s\n", message);
        exit(1);
    }
}

static bool transfer(int fd, void *buffer, size_t size, off_t offset, bool writing) {
    unsigned char *p = buffer;
    while (size) {
        ssize_t result = writing ? pwrite(fd, p, size, offset) : pread(fd, p, size, offset);
        if (result < 0 && errno == EINTR) continue;
        if (result <= 0) return false;
        size -= (size_t)result;
        p += result;
        offset += result;
    }
    return true;
}

static bool read_table(int fd, struct table *table) {
    return transfer(fd, table->raw, REGION, (off_t)(table->origin * SECTOR), false);
}

static void validate_header(const struct table *table, bool main) {
    const unsigned char *h = table->raw + table->header;
    require(!memcmp(h, "EFI PART", 8), "GPT signature");
    uint32_t size = get32(h + 12);
    require(get32(h + 8) == 0x10000 && size == 92, "GPT revision/header size");
    unsigned char copy[92];
    memcpy(copy, h, sizeof copy);
    put32(copy + 16, 0);
    require(crc32(copy, sizeof copy) == get32(h + 16), "GPT header CRC");
    require(get64(h + 24) == (main ? 1 : 713727) &&
            get64(h + 32) == (main ? 713727 : 1), "GPT header LBA pointers");
    require(get64(h + 72) == (main ? 2 : 713723) &&
            get32(h + 80) == 96 && get32(h + 84) == 128, "GPT entry geometry");
}

static void check_boot_entry(const unsigned char *rows, size_t number,
                             const char *name, uint64_t first, uint64_t last) {
    const unsigned char *entry = rows + (number - 1) * 128;
    require(get64(entry + 32) == first && get64(entry + 40) == last,
            "boot partition boundary");
    unsigned char encoded[72] = {0};
    require(strlen(name) < sizeof encoded / 2, "partition name length");
    for (size_t i = 0; name[i]; i++) encoded[i * 2] = (unsigned char)name[i];
    require(!memcmp(entry + 56, encoded, sizeof encoded), "boot partition name");
}

static void update_table(struct table *table, const unsigned char *rows) {
    memcpy(table->raw + table->rows, rows, ROW_BYTES);
    unsigned char *h = table->raw + table->header;
    put32(h + 88, crc32(rows, ROW_BYTES));
    put32(h + 16, 0);
    put32(h + 16, crc32(h, 92));
}

static bool write_table(int fd, struct table *table) {
    size_t entry_sector = (table->rows + B_ATTR) / SECTOR * SECTOR;
    off_t origin = (off_t)(table->origin * SECTOR);
    return transfer(fd, table->raw + entry_sector, SECTOR, origin + entry_sector, true) &&
           fsync(fd) == 0 &&
           transfer(fd, table->raw + table->header, SECTOR, origin + table->header, true) &&
           fsync(fd) == 0;
}

static bool readback(int fd, const struct table *expected) {
    unsigned char observed[REGION];
    return transfer(fd, observed, REGION, (off_t)(expected->origin * SECTOR), false) &&
           !memcmp(expected->raw, observed, REGION);
}

int main(int argc, char **argv) {
    bool image = argc == 3 && !strcmp(argv[1], "--image");
    require(argc == 1 || image, "usage: mark-slot-success [--image TEST_IMAGE]");
    const char *path = image ? argv[2] : "/dev/sde";
    int fd = open(path, (image ? O_RDWR : O_RDONLY) | O_CLOEXEC);
    require(fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0, "open/lock boot LUN");
    struct stat stat;
    require(fstat(fd, &stat) == 0, "stat boot LUN");
    int prior_ro = 0, sector_size = SECTOR;
    uint64_t bytes = (uint64_t)stat.st_size;
    if (image) {
        require(S_ISREG(stat.st_mode), "test image must be a regular file");
    } else {
        require(S_ISBLK(stat.st_mode) &&
                ioctl(fd, BLKGETSIZE64, &bytes) == 0 &&
                ioctl(fd, BLKSSZGET, &sector_size) == 0 &&
                ioctl(fd, BLKROGET, &prior_ro) == 0 && prior_ro == 1,
                "live block device must begin read-only");
    }
    require(bytes == capacity && sector_size == SECTOR, "boot LUN size/sector");
    struct table main = {.header = SECTOR, .rows = 2 * SECTOR, .origin = 0};
    struct table backup = {.header = 7 * SECTOR, .rows = 3 * SECTOR, .origin = 713720};
    require(read_table(fd, &main) && read_table(fd, &backup), "read both GPT regions");
    validate_header(&main, true);
    validate_header(&backup, false);
    const unsigned char *rows = main.raw + main.rows;
    const unsigned char *other = backup.raw + backup.rows;
    require(crc32(rows, ROW_BYTES) == get32(main.raw + main.header + 88),
            "primary entries CRC");
    require(!memcmp(main.raw + main.header + 40, backup.raw + backup.header + 40, 32),
            "GPT usable bounds or disk GUID disagree");
    check_boot_entry(rows, 14, "boot_a", 131334, 180485);
    check_boot_entry(rows, 43, "boot_b", 456747, 505898);
    uint64_t a = get64(rows + 13 * 128 + 48);
    uint64_t b = get64(rows + B_ATTR);
    uint64_t old_backup = get64(other + B_ATTR);
    require(!(a & (1ULL << 50)) && (a & success) && !(a & (1ULL << 55)),
            "A slot is not an inactive healthy fallback");
    require((b & ~(retry_mask | success)) == 0x0007000000000000ULL &&
            (b & retry_mask) != 0, "B is not active/bootable with remaining retries");
    uint64_t tries = (b & retry_mask) >> 51;
    uint64_t backup_tries = (old_backup & retry_mask) >> 51;
    require((old_backup & ~(retry_mask | success)) == (b & ~(retry_mask | success)) &&
            (backup_tries == tries || backup_tries == tries + 1) &&
            (!(old_backup & success) || (b & success)), "unexpected backup slot state");
    unsigned char normalized[ROW_BYTES];
    memcpy(normalized, other, sizeof normalized);
    put64(normalized + B_ATTR, b);
    require(!memcmp(normalized, rows, ROW_BYTES), "unexpected backup partition changes");
    if (!memcmp(rows, other, ROW_BYTES) &&
        crc32(other, ROW_BYTES) == get32(backup.raw + backup.header + 88) &&
        (b & success)) {
        puts("SLOT_SUCCESS_ALREADY_VALID=1");
        close(fd);
        return 0;
    }
    struct table original_main = main, original_backup = backup;
    memcpy(normalized, rows, ROW_BYTES);
    put64(normalized + B_ATTR, b | success);
    update_table(&main, normalized);
    update_table(&backup, normalized);
    int lock_fd = fd;
    if (!image) {
        int writable = 0;
        require(ioctl(fd, BLKROSET, &writable) == 0, "enable GPT metadata write");
        fd = open(path, O_RDWR | O_CLOEXEC);
        if (fd < 0) {
            int readonly = 1;
            if (ioctl(lock_fd, BLKROSET, &readonly) != 0)
                perror("restore block read-only after open failure");
            require(false, "open writable boot LUN");
        }
    }
    bool unchanged = readback(fd, &original_main) && readback(fd, &original_backup);
    bool ok = unchanged;
    if (ok) ok = write_table(fd, &backup) && write_table(fd, &main) &&
                 readback(fd, &main) && readback(fd, &backup);
    if (unchanged && !ok) {
        bool restored = write_table(fd, &original_backup) && write_table(fd, &original_main) &&
                        readback(fd, &original_main) && readback(fd, &original_backup);
        fprintf(stderr, "SLOT_SUCCESS_UPDATE_FAILED rollback=%d\n", restored);
    }
    if (!unchanged) fprintf(stderr, "GPT changed during validation\n");
    if (!image) {
        int readonly = 1;
        if (ioctl(fd, BLKROSET, &readonly) != 0) {
            perror("restore block read-only");
            ok = false;
        }
    }
    if (close(fd) != 0) ok = false;
    if (lock_fd != fd && close(lock_fd) != 0) ok = false;
    if (!ok) return 1;
    printf("SLOT_SUCCESS_WRITTEN=1 retries=%llu\n", (unsigned long long)tries);
    return 0;
}

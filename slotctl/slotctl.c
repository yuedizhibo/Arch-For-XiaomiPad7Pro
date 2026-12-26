// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * slotctl - A/B slot tool for Xiaomi Pad 7 Pro (muyu, SM8635).
 * GPT/UFS layout knowledge derived from switch-slot.c in
 * github.com/yym108/xiaomi-pad-7-pro-mainline-linux (GPL-2.0-or-later).
 *
 * Differences from the original:
 *  - "show" is strictly read-only, unknown arguments are errors
 *  - nothing is written without --commit; never reboots by itself
 *  - both LUNs and the UFS boot-LUN attribute are validated BEFORE any write
 *  - every write is read back; any failure restores the original tables
 *
 *   slotctl show
 *   slotctl set a|b [--commit]
 * Test overrides: SLOTCTL_LUN4, SLOTCTL_LUN0 (image files), SLOTCTL_FAKE_BSG (file)
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define SEC 4096
#define SG_IO_ 0x2285
#define MAXENT (128 * 256)

static const uint8_t INACTIVE[16] = {0xd4,0x6c,0x03,0x77,0xd5,0x03,0xbb,0x42,
				     0x8e,0xd1,0x37,0xe5,0xa8,0x8b,0xaa,0x34};

struct gpt {
	char dev[128];
	int fd;
	uint8_t hdr[SEC], bak[SEC];
	uint8_t *ent, *bent;		/* current contents, primary and backup */
	uint64_t cur, alt, part, bpart;
	uint32_t n;
	size_t len;
};

static uint32_t crc(const uint8_t *b, size_t n)
{
	uint32_t c = ~0U;
	while (n--) {
		c ^= *b++;
		for (int j = 0; j < 8; j++)
			c = (c >> 1) ^ (0xEDB88320U & -(c & 1));
	}
	return ~c;
}
static uint32_t g32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t g64(const uint8_t *p) { return g32(p) | (uint64_t)g32(p + 4) << 32; }
static void p32(uint8_t *p, uint32_t v) { for (int i = 0; i < 4; i++) p[i] = v >> (8 * i); }
static void p64(uint8_t *p, uint64_t v) { p32(p, v); p32(p + 4, v >> 32); }

static void pname(const uint8_t *e, char *o)
{
	int i;
	for (i = 0; i < 36 && (e[56 + 2 * i] | e[57 + 2 * i]); i++)
		o[i] = e[57 + 2 * i] ? '?' : e[56 + 2 * i];
	o[i] = 0;
}

static uint8_t *find(uint8_t *ent, uint32_t n, const char *want)
{
	char nm[40];
	for (uint32_t i = 0; i < n; i++) {
		pname(ent + i * 128, nm);
		if (!strcmp(nm, want))
			return ent + i * 128;
	}
	return NULL;
}

static int hdr_ok(const uint8_t *h, const uint8_t *ent, size_t len)
{
	uint8_t t[92];
	memcpy(t, h, 92);
	p32(t + 16, 0);
	return !memcmp(h, "EFI PART", 8) && g32(h + 12) == 92 && g32(h + 84) == 128 &&
	       crc(t, 92) == g32(h + 16) && crc(ent, len) == g32(h + 88);
}

static int rd(int fd, void *b, size_t n, uint64_t lba) { return pread(fd, b, n, lba * SEC) == (ssize_t)n ? 0 : -1; }
static int wr(int fd, const void *b, size_t n, uint64_t lba) { return pwrite(fd, b, n, lba * SEC) == (ssize_t)n ? 0 : -1; }

/* Find the disk carrying a partition name; refuse if the name is not unique. */
static int locate(const char *part, char *out, size_t n)
{
	DIR *d = opendir("/sys/class/block");
	struct dirent *de;
	char want[64], p[320], buf[1024];
	int hits = 0;

	if (!d)
		return -1;
	snprintf(want, sizeof(want), "PARTNAME=%s\n", part);
	while ((de = readdir(d))) {
		if (strncmp(de->d_name, "sd", 2))
			continue;
		snprintf(p, sizeof(p), "/sys/class/block/%s/uevent", de->d_name);
		FILE *f = fopen(p, "r");
		if (!f)
			continue;
		size_t r = fread(buf, 1, sizeof(buf) - 1, f);
		fclose(f);
		buf[r] = 0;
		if (!strstr(buf, want))
			continue;
		hits++;
		size_t l = strlen(de->d_name);
		while (l && de->d_name[l - 1] >= '0' && de->d_name[l - 1] <= '9')
			l--;
		snprintf(out, n, "/dev/block/%.*s", (int)l, de->d_name);
		if (access(out, F_OK))
			snprintf(out, n, "/dev/%.*s", (int)l, de->d_name);
	}
	closedir(d);
	return hits == 1 ? 0 : -1;
}

static int load(struct gpt *g, const char *env, const char *part, int rw)
{
	const char *o = getenv(env);
	if (o)
		snprintf(g->dev, sizeof(g->dev), "%s", o);
	else if (locate(part, g->dev, sizeof(g->dev)))
		return fprintf(stderr, "cannot uniquely locate disk with '%s'\n", part), -1;
	g->fd = open(g->dev, (rw ? O_RDWR : O_RDONLY) | O_CLOEXEC);
	if (g->fd < 0)
		return fprintf(stderr, "open %s: %s\n", g->dev, strerror(errno)), -1;
	if (rd(g->fd, g->hdr, SEC, 1) || memcmp(g->hdr, "EFI PART", 8))
		return fprintf(stderr, "%s: no primary GPT\n", g->dev), -1;
	g->cur = g64(g->hdr + 24);
	g->alt = g64(g->hdr + 32);
	g->part = g64(g->hdr + 72);
	g->n = g32(g->hdr + 80);
	g->len = (size_t)g->n * 128;
	if (g->cur != 1 || !g->n || g->len > MAXENT || g->len % SEC)
		return fprintf(stderr, "%s: unexpected GPT geometry\n", g->dev), -1;
	g->ent = malloc(g->len);
	g->bent = malloc(g->len);
	if (!g->ent || !g->bent || rd(g->fd, g->ent, g->len, g->part) || !hdr_ok(g->hdr, g->ent, g->len))
		return fprintf(stderr, "%s: primary GPT checksum mismatch\n", g->dev), -1;
	if (rd(g->fd, g->bak, SEC, g->alt) || memcmp(g->bak, "EFI PART", 8))
		return fprintf(stderr, "%s: no backup GPT\n", g->dev), -1;
	g->bpart = g64(g->bak + 72);
	if (g32(g->bak + 80) != g->n || g64(g->bak + 24) != g->alt ||
	    g->bpart <= g64(g->hdr + 48) || g->bpart + g->len / SEC > g->alt ||
	    rd(g->fd, g->bent, g->len, g->bpart) || !hdr_ok(g->bak, g->bent, g->len))
		return fprintf(stderr, "%s: backup GPT invalid, refusing\n", g->dev), -1;
	return 0;
}

static void seal(uint8_t *h, const uint8_t *ent, size_t len)
{
	p32(h + 88, crc(ent, len));
	p32(h + 16, 0);
	p32(h + 16, crc(h, 92));
}

/* Backup first: a power cut then always leaves one consistent copy. */
static int put(struct gpt *g, const uint8_t *h, const uint8_t *e, const uint8_t *bh, const uint8_t *be)
{
	uint8_t *t = malloc(g->len), s[SEC];
	int r = -1;
	if (!t)
		return -1;
	if (wr(g->fd, be, g->len, g->bpart) || wr(g->fd, bh, SEC, g->alt) || fsync(g->fd) ||
	    wr(g->fd, e, g->len, g->part) || wr(g->fd, h, SEC, 1) || fsync(g->fd))
		goto out;
	if (rd(g->fd, t, g->len, g->part) || memcmp(t, e, g->len) || rd(g->fd, s, SEC, 1) || memcmp(s, h, SEC) ||
	    rd(g->fd, t, g->len, g->bpart) || memcmp(t, be, g->len) || rd(g->fd, s, SEC, g->alt) || memcmp(s, bh, SEC))
		goto out;
	r = 0;
out:
	free(t);
	return r;
}
static int restore(struct gpt *g) { return put(g, g->hdr, g->ent, g->bak, g->bent); }

static int commit(struct gpt *g, const uint8_t *e)
{
	uint8_t h[SEC], b[SEC];
	memcpy(h, g->hdr, SEC);
	memcpy(b, g->bak, SEC);
	seal(h, e, g->len);
	seal(b, e, g->len);
	return put(g, h, e, b, e);
}

struct sgv4 {
	int32_t guard; uint32_t protocol, subprotocol, request_len; uint64_t request, request_tag;
	uint32_t request_attr, request_priority, request_extra, max_response_len; uint64_t response;
	uint32_t dout_iovec_count, dout_xfer_len, din_iovec_count, din_xfer_len; uint64_t dout_xferp, din_xferp;
	uint32_t timeout, flags; uint64_t usr_ptr; uint32_t spare_in, driver_status, transport_status, device_status;
	uint32_t retry_delay, info, duration, response_len; int32_t din_resid, dout_resid; uint64_t generated_tag;
	uint32_t spare_out, padding;
};

/* UFS attribute bBootLunEn (IDN 0): 1 = boot LUN A, 2 = boot LUN B. */
static int bootlun(int write, uint32_t *v)
{
	const char *fake = getenv("SLOTCTL_FAKE_BSG");
	if (fake) {
		FILE *f = fopen(fake, write ? "w" : "r");
		if (!f)
			return -1;
		int ok = write ? fprintf(f, "%u\n", *v) > 0 : fscanf(f, "%u", v) == 1;
		return fclose(f) || !ok ? -1 : 0;
	}
	int fd = open("/dev/bsg/ufs-bsg0", O_RDWR | O_CLOEXEC);
	if (fd < 0)
		fd = open("/dev/ufs-bsg0", O_RDWR | O_CLOEXEC);
	if (fd < 0)
		return -1;
	uint8_t q[36] = {0}, r[64] = {0};
	p32(q, 0x16);
	q[4] = 0x16;
	q[9] = write ? 0x81 : 0x01;
	q[16] = write ? 0x04 : 0x03;
	if (write)
		for (int i = 0; i < 4; i++)
			q[24 + i] = *v >> (24 - 8 * i);
	struct sgv4 io = { .guard = 'Q', .subprotocol = 2, .request_len = sizeof(q), .request = (uintptr_t)q,
			   .max_response_len = sizeof(r), .response = (uintptr_t)r, .timeout = 5000 };
	int e = ioctl(fd, SG_IO_, &io);
	close(fd);
	if (e < 0 || g32(r))
		return -1;
	if (!write)
		*v = (uint32_t)r[28] << 24 | r[29] << 16 | r[30] << 8 | r[31];
	return 0;
}

static void info(const char *nm, const uint8_t *e)
{
	uint64_t f = g64(e + 48);
	printf("%s: priority=%d active=%d retry=%d successful=%d unbootable=%d type=%s\n", nm,
	       (int)(f >> 48 & 3), (int)(f >> 50 & 1), (int)(f >> 51 & 7), (int)(f >> 54 & 1),
	       (int)(f >> 55 & 1), memcmp(e, INACTIVE, 16) ? "active" : "inactive");
}

int main(int c, char **v)
{
	int set = c >= 3 && !strcmp(v[1], "set"), go = 0, t = -1;
	if (set && !v[2][1] && (v[2][0] == 'a' || v[2][0] == 'b'))
		t = v[2][0] - 'a';
	if (set && c == 4 && !strcmp(v[3], "--commit"))
		go = 1;
	if (!(c == 2 && !strcmp(v[1], "show")) && !(t >= 0 && (c == 3 || go)))
		return fprintf(stderr, "usage: %s show | set a|b [--commit]\n", v[0]), 2;

	struct gpt l4 = {0}, l0 = {0};
	uint32_t lun = 0;
	if (load(&l4, "SLOTCTL_LUN4", "boot_a", go) || load(&l0, "SLOTCTL_LUN0", "userdata", go))
		return 1;
	uint8_t *a = find(l4.ent, l4.n, "boot_a"), *b = find(l4.ent, l4.n, "boot_b");
	if (!a || !b)
		return fprintf(stderr, "boot_a/boot_b missing\n"), 1;
	int have = !bootlun(0, &lun);
	info("boot_a", a);
	info("boot_b", b);
	if (have)
		printf("bBootLunEn=%u\n", lun);
	else
		printf("bBootLunEn=unreadable\n");
	if (t < 0)
		return 0;
	if (!have || lun < 1 || lun > 2)
		return fprintf(stderr, "UFS boot LUN not accessible, nothing written\n"), 1;

	/* new LUN4 table */
	uint8_t *e4 = malloc(l4.len), *e0 = malloc(l0.len);
	if (!e4 || !e0)
		return 1;
	memcpy(e4, l4.ent, l4.len);
	memcpy(e0, l0.ent, l0.len);
	int swapped = 0, pairs = 0;
	for (uint32_t i = 0; i < l4.n; i++) {
		char nm[40];
		uint8_t *x = e4 + i * 128, *y, tmp[16];
		pname(x, nm);
		size_t l = strlen(nm);
		if (l < 3 || strcmp(nm + l - 2, "_a"))
			continue;
		nm[l - 1] = 'b';
		if (!(y = find(e4, l4.n, nm)))
			continue;
		pairs++;
		/*
		 * Same rule as Qualcomm's boot HAL: every pair swaps its type GUIDs. Most pairs mark the idle side with the
		 * INACTIVE GUID. uefi, cpucp_dtb, pvmfw, init_boot and xbl_ramdump have two GUIDs of their own, and xbl finds
		 * uefi by GUID, so they must move too. For those the pair's own "active" bit tells which side is active.
		 */
		int xi = !memcmp(x, INACTIVE, 16), yi = !memcmp(y, INACTIVE, 16);
		uint64_t fx = g64(x + 48), fy = g64(y + 48);
		int xa = fx >> 50 & 1, ya = fy >> 50 & 1, cur;
		if (xi != yi)
			cur = xi;
		else if (!xi && xa != ya)
			cur = ya;
		else
			return fprintf(stderr, "%s: cannot tell which side is active, nothing written\n", nm), 1;
		if (cur != t) {
			memcpy(tmp, x, 16); memcpy(x, y, 16); memcpy(y, tmp, 16);
			swapped++;
		}
		/* boot_a/boot_b get their full state below */
		uint64_t clr = ~(1ULL << 50), ub = ~(1ULL << 55);
		p64(x + 48, t == 0 ? (fx & ub) | 1ULL << 50 : fx & clr);
		p64(y + 48, t == 1 ? (fy & ub) | 1ULL << 50 : fy & clr);
	}
	const uint64_t lo = (1ULL << 48) - 1, on = 3ULL << 48 | 1ULL << 50 | 7ULL << 51 | 1ULL << 54,
		       off = 2ULL << 48 | 7ULL << 51 | 1ULL << 54;
	uint8_t *s[2] = { find(e4, l4.n, "boot_a"), find(e4, l4.n, "boot_b") };
	for (int i = 0; i < 2; i++)
		p64(s[i] + 48, (g64(s[i] + 48) & lo) | (i == t ? on : off));
	const char *l0n[] = { "countrycode_a", "countrycode_b", "vbmeta_system_a", "vbmeta_system_b" };
	for (int i = 0; i < 4; i++) {
		uint8_t *x = find(e0, l0.n, l0n[i]);
		if (!x)
			return fprintf(stderr, "%s missing, nothing written\n", l0n[i]), 1;
		uint64_t f = g64(x + 48) & ~(1ULL << 50);
		p64(x + 48, f | ((i & 1) == t ? 1ULL << 50 : 0));
	}
	printf("target=%c pairs=%d to_swap=%d %s\n", 'a' + t, pairs, swapped, go ? "" : "(dry run)");
	if (!go)
		return 0;

	uint32_t want = t + 1;
	uint32_t back = 0;
	if (commit(&l4, e4) || commit(&l0, e0) || bootlun(1, &want) || bootlun(0, &back) || back != want) {
		int r = restore(&l4) | restore(&l0) | bootlun(1, &lun);
		fprintf(stderr, "switch failed, original state %s\n", r ? "NOT FULLY RESTORED" : "restored");
		return r ? 3 : 1;
	}
	printf("active slot is now %c\n", 'a' + t);
	return 0;
}

// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * splitdata - carve a "linux" partition out of the end of userdata. THIS DESTROYS ANDROID USER DATA.
 *   splitdata plan  GiB              show the new layout, read-only
 *   splitdata apply GiB BACKUPFILE   save the old tables to BACKUPFILE, write both tables, read back,
 *                                    then blank the first 4 MiB of userdata so HyperOS reformats it
 *   splitdata undo  BACKUPFILE       put the saved tables back (user data stays lost)
 * Test override: SLOTCTL_LUN0 (image file). Exit: 0 ok, 1 nothing changed/restored, 2 usage, 3 not restored
 */
#define main slotctl_main
#include "../slotctl/slotctl.c"
#undef main
#include <linux/fs.h>

static const uint8_t LINUXFS[16] = {0xaf,0x3d,0xc6,0x0f,0x83,0x84,0x72,0x47,0x8e,0x79,0x3d,0x69,0xd8,0x47,0x7d,0xe4};
#define GIB ((uint64_t)1 << 30)
#define MAGIC "MUYUGPT2"
#define MH 40	/* magic, head, tail, position of tail, crc of everything after it */

static int all0(const uint8_t *p, int n) { while (n--) if (*p++) return 0; return 1; }

/* Everything that put() may touch: LBA 1, the entry area, and the tail from the backup entries on. */
static int save(struct gpt *g, const char *file, size_t head, size_t tail)
{
	uint8_t *b = malloc(head + tail), *c = malloc(head + tail), m[MH] = MAGIC;
	int f = open(file, O_CREAT | O_EXCL | O_RDWR, 0600), r = -1;
	p64(m + 8, head); p64(m + 16, tail); p64(m + 24, g->bpart);
	if (b && c && f >= 0 && !rd(g->fd, b, head, 1) && !rd(g->fd, b + head, tail, g->bpart) &&
	    (p32(m + 32, crc(b, head + tail)), p32(m + 36, crc(m, 36)), write(f, m, MH) == MH) && write(f, b, head + tail) == (ssize_t)(head + tail) && !fsync(f) &&
	    pread(f, c, head + tail, MH) == (ssize_t)(head + tail) && !memcmp(b, c, head + tail))
		r = 0;
	if (f >= 0) close(f);
	free(b); free(c);
	return r;
}

static int undo(struct gpt *g, const char *file)
{
	uint8_t m[MH]; int f = open(file, O_RDONLY), r = -1; uint8_t *b = NULL, *c = NULL;
	off_t sz = lseek(g->fd, 0, SEEK_END);
	if (f < 0 || pread(f, m, MH, 0) != MH || memcmp(m, MAGIC, 8) || g32(m + 36) != crc(m, 36)) return fprintf(stderr, "bad backup file\n"), -1;
	size_t head = g64(m + 8), tail = g64(m + 16); uint64_t bp = g64(m + 24);
	if (!head || !tail || head % SEC || tail % SEC || head > MAXENT + 64 * SEC || tail > MAXENT + 64 * SEC || bp * SEC + tail != (uint64_t)sz)
		return fprintf(stderr, "backup does not fit this disk\n"), -1;
	b = malloc(head + tail); c = malloc(head + tail);
	if (b && c && pread(f, b, head + tail, MH) == (ssize_t)(head + tail) && crc(b, head + tail) == g32(m + 32) && !memcmp(b, "EFI PART", 8) &&
	    g64(b + 32) * SEC + SEC == (uint64_t)sz && g64(b + 72) * SEC + (uint64_t)g32(b + 80) * 128 <= SEC + head &&
	    hdr_ok(b, b + (g64(b + 72) - 1) * SEC, (size_t)g32(b + 80) * 128) &&
	    !wr(g->fd, b + head, tail, bp) && !fsync(g->fd) && !wr(g->fd, b, head, 1) && !fsync(g->fd) &&
	    !rd(g->fd, c, head, 1) && !rd(g->fd, c + head, tail, bp) && !memcmp(b, c, head + tail)) r = 0;
	free(b); free(c); close(f);
	return r;
}

int main(int c, char **v)
{
	struct gpt g = {0}, n;
	int go = c == 4 && !strcmp(v[1], "apply");
	if (c == 3 && !strcmp(v[1], "undo")) {
		/* the current table may be damaged, so only open the disk here */
		const char *o = getenv("SLOTCTL_LUN0");
		if (o) snprintf(g.dev, sizeof(g.dev), "%s", o); else if (locate("userdata", g.dev, sizeof(g.dev))) return 1;
		g.fd = open(g.dev, O_RDWR);
		if (g.fd < 0 || undo(&g, v[2])) return fprintf(stderr, "undo failed\n"), 3;
		ioctl(g.fd, BLKRRPART);
		return puts("old partition table restored"), 0;
	}
	char *e = NULL;
	unsigned long gib = c >= 3 ? strtoul(v[2], &e, 10) : 0;
	if (!(go || (c == 3 && !strcmp(v[1], "plan"))) || !e || *e || !gib)
		return fprintf(stderr, "usage: %s plan GiB | apply GiB BACKUPFILE | undo BACKUPFILE\n", v[0]), 2;
	if (load(&g, "SLOTCTL_LUN0", "userdata", go)) return 1;
	if (find(g.ent, g.n, "linux")) return fprintf(stderr, "a 'linux' partition already exists, nothing done\n"), 1;
	uint8_t *u = find(g.ent, g.n, "userdata");
	if (!u) return fprintf(stderr, "no userdata\n"), 1;
	uint64_t first = g64(u + 32), last = g64(u + 40), lastuse = g64(g.hdr + 48), firstuse = g64(g.hdr + 40), want = gib * GIB / SEC;
	uint32_t slot = g.n, nn = g.n;
	for (uint32_t i = 0; i < g.n; i++) {
		const uint8_t *p = g.ent + i * 128;
		if (all0(p, 16)) { if (slot == g.n) slot = i; continue; }
		if (p != u && g64(p + 40) >= first) return fprintf(stderr, "userdata is not the last partition, refusing\n"), 1;
	}
	if (slot == g.n) nn += 32;	/* one more 4 KiB sector of entries */
	size_t nl = (size_t)nn * 128;
	if (last > lastuse || firstuse <= g.part || g.part + nl / SEC > firstuse || g.bpart + nl / SEC > g.alt || nl > MAXENT)
		return fprintf(stderr, "no room for another partition entry, refusing\n"), 1;
	if (want + 64 * GIB / SEC > last - first + 1 || gib < 20)
		return fprintf(stderr, "size must be at least 20 GiB and leave 64 GiB for HyperOS\n"), 1;
	uint64_t ls = (last + 1 - want) / 256 * 256;
	printf("disk %s\nuserdata: %llu..%llu -> ..%llu (%.1f GiB)\nlinux: entry %u, %llu..%llu (%.1f GiB)\nentries: %u -> %u\n", g.dev,
	       (unsigned long long)first, (unsigned long long)last, (unsigned long long)ls - 1, (double)(ls - first) * SEC / GIB,
	       slot + 1, (unsigned long long)ls, (unsigned long long)last, (double)(last + 1 - ls) * SEC / GIB, g.n, nn);
	if (!go) return 0;

	uint8_t *ne = calloc(1, nl), *z = calloc(1, 4 << 20), h[SEC], b[SEC];
	off_t sz = lseek(g.fd, 0, SEEK_END);
	int rf = open("/dev/urandom", O_RDONLY);
	if (!ne || !z || sz < 0) return 1;
	memcpy(ne, g.ent, g.len);
	p64(ne + (u - g.ent) + 40, ls - 1);
	uint8_t *l = ne + slot * 128;
	memcpy(l, LINUXFS, 16);
	if (rf < 0 || read(rf, l + 16, 16) != 16) return 1;
	l[16 + 7] = (l[16 + 7] & 0x0f) | 0x40; l[16 + 8] = (l[16 + 8] & 0x3f) | 0x80;
	p64(l + 32, ls); p64(l + 40, last);
	for (int i = 0; i < 5; i++) l[56 + 2 * i] = "linux"[i];
	memcpy(h, g.hdr, SEC); memcpy(b, g.bak, SEC);
	p32(h + 80, nn); p32(b + 80, nn);
	seal(h, ne, nl); seal(b, ne, nl);
	if (save(&g, v[3], (g.part - 1) * SEC + nl, sz - g.bpart * SEC))
		return fprintf(stderr, "could not save the old tables, nothing written\n"), 1;
	n = g; n.n = nn; n.len = nl;
	if (put(&n, h, ne, b, ne)) {
		int r = undo(&g, v[3]);
		return fprintf(stderr, "write failed, old tables %s\n", r ? "NOT RESTORED" : "restored"), r ? 3 : 1;
	}
	/* From here HyperOS must reformat anyway: its filesystem is larger than the partition. */
	if (wr(g.fd, z, 4 << 20, first) || wr(g.fd, z, 4 << 20, ls) || fsync(g.fd)) return fprintf(stderr, "blanking failed\n"), 3;
	if (!getenv("SLOTCTL_LUN0") && ioctl(g.fd, BLKRRPART)) puts("table written; restart before using it");
	return puts("done"), 0;
}

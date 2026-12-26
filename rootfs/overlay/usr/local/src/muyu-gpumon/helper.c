// SPDX-License-Identifier: GPL-2.0-or-later
/* Prints "usage-in-permille memory-in-bytes" once a second: GPU time and memory of all programs, from the msm driver's fdinfo.
 * Needs cap_sys_ptrace to see the compositor. Takes no input and prints totals only. Ends with its parent. */
#include <ctype.h>
#include <dirent.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <time.h>
#include <unistd.h>
#define MAX 1024
struct ref { int pid, fd; } refs[MAX]; int nref;
struct cl { unsigned long long id, ns; int seen; } cls[MAX]; int ncl;
struct info { unsigned long long id, ns, total, shared; };

static int parse(int pid, int fd, struct info *o)
{
	char p[64], b[2048], *s; int f; ssize_t n;
	snprintf(p, sizeof(p), "/proc/%d/fdinfo/%d", pid, fd);
	if ((f = open(p, O_RDONLY | O_CLOEXEC)) < 0) return 0;
	n = read(f, b, sizeof(b) - 1); close(f);
	if (n <= 0) return 0;
	b[n] = 0; memset(o, 0, sizeof(*o));
	if (!strstr(b, "drm-driver:\tmsm")) return 0;
	if ((s = strstr(b, "drm-client-id:"))) o->id = strtoull(s + 14, NULL, 10);
	if ((s = strstr(b, "drm-engine-gpu:"))) o->ns = strtoull(s + 15, NULL, 10);
	for (int i = 0; i < 2; i++) {
		char *e; const char *k = i ? "drm-shared-memory:" : "drm-total-memory:"; unsigned long long v;
		if (!(s = strstr(b, k))) continue;
		v = strtoull(s + strlen(k), &e, 10); while (*e == ' ') e++;
		v *= *e == 'K' ? 1024ULL : *e == 'M' ? 1048576ULL : 1ULL; if (i) o->shared = v; else o->total = v;
	}
	return 1;
}
static void scan(void)
{
	DIR *d = opendir("/proc"), *q; struct dirent *e, *g; char p[64]; struct info x; nref = 0;
	while (d && (e = readdir(d))) {
		if (!isdigit((unsigned char)e->d_name[0])) continue;
		int pid = atoi(e->d_name); snprintf(p, sizeof(p), "/proc/%d/fdinfo", pid);
		if (!(q = opendir(p))) continue;
		while ((g = readdir(q))) if (isdigit((unsigned char)g->d_name[0]) && nref < MAX && parse(pid, atoi(g->d_name), &x)) refs[nref++] = (struct ref){ pid, atoi(g->d_name) };
		closedir(q);
	}
	if (d) closedir(d);
}
int main(void)
{
	struct timespec t, last = {0}; int first = 1; setvbuf(stdout, NULL, _IOLBF, 0);
	prctl(PR_SET_PDEATHSIG, SIGTERM); if (getppid() == 1) return 0;
	for (int k = 0;; k++) {
		if (k % 4 == 0) scan();
		unsigned long long busy = 0, mem = 0, sh = 0; struct info x;
		for (int i = 0; i < ncl; i++) cls[i].seen = 0;
		clock_gettime(CLOCK_MONOTONIC, &t);
		for (int i = 0; i < nref; i++) {
			int j;
			if (!parse(refs[i].pid, refs[i].fd, &x)) continue;
			for (j = 0; j < ncl && cls[j].id != x.id; j++);
			if (j < ncl && cls[j].seen) continue;	/* the same client through another descriptor */
			if (j == ncl) { if (ncl == MAX) continue; cls[ncl++] = (struct cl){ x.id, first ? x.ns : 0, 0 }; }
			if (x.ns > cls[j].ns) busy += x.ns - cls[j].ns;
			cls[j].ns = x.ns; cls[j].seen = 1;
			mem += x.total > x.shared ? x.total - x.shared : 0; if (x.shared > sh) sh = x.shared;	/* shared buffers: count about once */
		}
		for (int i = 0; i < ncl;) if (cls[i].seen) i++; else cls[i] = cls[--ncl];
		double dt = (t.tv_sec - last.tv_sec) * 1e9 + (t.tv_nsec - last.tv_nsec), u = first || dt <= 0 ? 0 : busy * 1000.0 / dt;
		if (!first || k) if (printf("%.0f %llu\n", u > 1000 ? 1000 : u, mem + sh) < 0) return 0;
		last = t; first = 0; usleep(k ? 1000000 : 300000);
	}
}

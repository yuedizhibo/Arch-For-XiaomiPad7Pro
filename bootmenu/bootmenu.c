// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * bootmenu - early boot chooser for muyu, runs from the initramfs on /dev/fb0.
 * Prints the choice and exits: 10 linux, 11 android, 12 fastboot, 13 power off,
 * 20 no usable display (caller boots the default). Writes nothing to storage.
 *   bootmenu [--default linux|android] [--timeout SEC] [--no-linux] [--error]
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <linux/input.h>
#include <linux/kd.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include "text.h"

#define N 4
#define MAXIN 32
#define BIT(a, n) ((a)[(n) / 8] >> ((n) % 8) & 1)
struct rect { int x, y, w, h; };
static struct fb_var_screeninfo vi;
static struct fb_fix_screeninfo fi;
static uint8_t *fb, *back;
static size_t fblen;
static int fd = -1, W, H, nolinux, err;
static struct rect box[N];

static uint32_t pack(int r, int g, int b)
{
	return (uint32_t)(r >> (8 - vi.red.length)) << vi.red.offset | (uint32_t)(g >> (8 - vi.green.length)) << vi.green.offset |
	       (uint32_t)(b >> (8 - vi.blue.length)) << vi.blue.offset | (vi.transp.length ? 0xffu << vi.transp.offset : 0);
}
static void px(int x, int y, int r, int g, int b)
{
	if (x >= 0 && y >= 0 && x < W && y < H)
		*(uint32_t *)(back + (size_t)y * fi.line_length + x * 4) = pack(r, g, b);
}
static void fill(struct rect q, uint32_t c, int rad)
{
	for (int y = 0; y < q.h; y++)
		for (int x = 0; x < q.w; x++) {
			int dx = x < rad ? rad - x : x >= q.w - rad ? x - (q.w - rad - 1) : 0;
			int dy = y < rad ? rad - y : y >= q.h - rad ? y - (q.h - rad - 1) : 0;
			if (!dx || !dy || dx * dx + dy * dy <= rad * rad)
				px(q.x + x, q.y + y, c >> 16 & 255, c >> 8 & 255, c & 255);
		}
}
static void text(const struct txt *t, int x, int y, uint32_t fg, uint32_t bg)
{
	for (int j = 0; j < t->h; j++)
		for (int i = 0; i < t->w; i++) {
			int a = t->a[j * t->w + i], c[3];
			if (!a)
				continue;
			for (int k = 0; k < 3; k++) {
				int s = 16 - 8 * k, f = fg >> s & 255, b = bg >> s & 255;
				c[k] = b + (f - b) * a / 255;
			}
			px(x + i, y + j, c[0], c[1], c[2]);
		}
}
static void ctext(const struct txt *t, int cx, int y, uint32_t fg, uint32_t bg) { text(t, cx - t->w / 2, y, fg, bg); }
static void flush(void)
{
	memcpy(fb, back, fblen);
	vi.yoffset = 0;
	if (!getenv("BOOTMENU_FB"))
		ioctl(fd, FBIOPAN_DISPLAY, &vi);
}

static void layout(void)
{
	int bw = W * 36 / 100, bh = H * 30 / 100, gap = W * 4 / 100, y = H * 32 / 100;
	int sw = W * 17 / 100, sh = H * 8 / 100, sy = H * 70 / 100;
	box[0] = (struct rect){ W / 2 - gap / 2 - bw, y, bw, bh };
	box[1] = (struct rect){ W / 2 + gap / 2, y, bw, bh };
	box[2] = (struct rect){ W / 2 - gap / 2 - sw, sy, sw, sh };
	box[3] = (struct rect){ W / 2 + gap / 2, sy, sw, sh };
}
static void draw(int sel, int left)
{
	static const struct txt *big[] = { &t_android, &t_linux, &t_fastboot, &t_off };
	const uint32_t bg = 0x101418;
	fill((struct rect){ 0, 0, W, H }, bg, 0);
	ctext(&t_title, W / 2, H * 15 / 100, 0xf2f4f6, bg);
	if (err)
		ctext(&t_err, W / 2, H * 25 / 100, 0xffa070, bg);
	for (int i = 0; i < N; i++) {
		struct rect o = box[i];
		int off = i == 1 && nolinux, s = i == sel;
		uint32_t c = s ? 0x1f5fbf : 0x222930, fg = off ? 0x6a737c : 0xffffff;
		if (s)
			fill((struct rect){ o.x - 8, o.y - 8, o.w + 16, o.h + 16 }, 0x8fc0ff, 40);
		fill(o, c, 34);
		if (i < 2) {
			const struct txt *sub = i ? (off ? &t_linux_no : &t_linux_s) : &t_android_s;
			int th = big[i]->h + 24 + sub->h, ty = o.y + (o.h - th) / 2;
			ctext(big[i], o.x + o.w / 2, ty, fg, c);
			ctext(sub, o.x + o.w / 2, ty + big[i]->h + 24, off ? 0x6a737c : 0xc4ccd4, c);
		} else
			ctext(big[i], o.x + o.w / 2, o.y + (o.h - big[i]->h) / 2, fg, c);
	}
	ctext(&t_hint, W / 2, H * 84 / 100, 0x9aa4ae, bg);
	if (left >= 0) {
		static const struct txt *d[] = { &t_d0, &t_d1, &t_d2, &t_d3, &t_d4, &t_d5, &t_d6, &t_d7, &t_d8, &t_d9 };
		const struct txt *a = d[left / 10 % 10], *b = d[left % 10];
		int two = left > 9, w = (two ? a->w : 0) + b->w + 12 + t_auto.w, x = W / 2 - w / 2, y = H * 90 / 100;
		if (two)
			text(a, x, y, 0xf2f4f6, bg), x += a->w;
		text(b, x, y, 0xf2f4f6, bg);
		text(&t_auto, x + b->w + 12, y, 0xf2f4f6, bg);
	}
	flush();
}
static void busy(int c)
{
	fill((struct rect){ 0, 0, W, H }, 0x101418, 0);
	if (c < 2)
		ctext(c ? &t_busy_l : &t_busy_a, W / 2, H * 46 / 100, 0xf2f4f6, 0x101418);
	flush();
}

static struct { int fd, touch, x, y, mx, my, down; } in[MAXIN];
static int nin;
static void scan(void)
{
	const char *dir = getenv("BOOTMENU_INPUT") ?: "/dev/input";
	static char seen[256];
	DIR *d = opendir(dir);
	struct dirent *e;
	while (d && (e = readdir(d)) && nin < MAXIN) {
		int n;
		char p[300];
		uint8_t ab[ABS_CNT / 8 + 1] = {0}, pr[INPUT_PROP_CNT / 8 + 1] = {0};
		struct input_absinfo ax = {0}, ay = {0};
		if (sscanf(e->d_name, "event%d", &n) != 1 || n < 0 || n > 255 || seen[n])
			continue;
		snprintf(p, sizeof(p), "%s/%s", dir, e->d_name);
		int f = open(p, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
		if (f < 0)
			continue;
		seen[n] = 1;
		memset(&in[nin], 0, sizeof(in[0]));
		in[nin].fd = f;
		ioctl(f, EVIOCGBIT(EV_ABS, sizeof(ab)), ab);
		ioctl(f, EVIOCGPROP(sizeof(pr)), pr);
		if (BIT(ab, ABS_MT_POSITION_X) && BIT(pr, INPUT_PROP_DIRECT) && !ioctl(f, EVIOCGABS(ABS_MT_POSITION_X), &ax) &&
		    !ioctl(f, EVIOCGABS(ABS_MT_POSITION_Y), &ay) && ax.maximum > 0 && ay.maximum > 0)
			in[nin].touch = 1, in[nin].mx = ax.maximum + 1, in[nin].my = ay.maximum + 1;
		nin++;
	}
	if (d)
		closedir(d);
}
static double now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec + t.tv_nsec / 1e9;
}
static int step(int s, int d)
{
	do
		s = (s + d + N) % N;
	while (s == 1 && nolinux);
	return s;
}

int main(int c, char **v)
{
	int sel = 1, tmo = 10, done = -1;
	for (int i = 1; i < c; i++) {
		if (!strcmp(v[i], "--default") && i + 1 < c)
			sel = strcmp(v[++i], "android") ? 1 : 0;
		else if (!strcmp(v[i], "--timeout") && i + 1 < c)
			tmo = atoi(v[++i]);
		else if (!strcmp(v[i], "--no-linux"))
			nolinux = 1;
		else if (!strcmp(v[i], "--error"))
			err = 1;
		else
			return 2;
	}
	if (tmo < 0 || tmo > 99)
		tmo = 10;
	if (nolinux)
		sel = 0;
	const char *f = getenv("BOOTMENU_FB");	/* test hook: raw 32bpp file */
	fd = open(f ?: "/dev/fb0", O_RDWR | O_CLOEXEC);
	if (fd < 0)
		return 20;
	if (f) {
		vi.xres = 3200, vi.yres = 2136, vi.bits_per_pixel = 32;
		vi.red = (struct fb_bitfield){ 16, 8, 0 }, vi.green = (struct fb_bitfield){ 8, 8, 0 }, vi.blue = (struct fb_bitfield){ 0, 8, 0 };
		fi.line_length = 3200 * 4;
	} else if (ioctl(fd, FBIOGET_VSCREENINFO, &vi) || ioctl(fd, FBIOGET_FSCREENINFO, &fi))
		return 20;
	W = vi.xres, H = vi.yres;
	if (vi.bits_per_pixel != 32 || vi.red.length != 8 || vi.green.length != 8 || vi.blue.length != 8 || W < 800 || H < 600)
		return 20;
	fblen = (size_t)fi.line_length * H;
	fb = mmap(NULL, fblen, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	back = malloc(fblen);
	if (fb == MAP_FAILED || !back)
		return 20;
	memset(back, 0, fblen);
	int tty = f ? -1 : open("/dev/tty0", O_RDWR | O_CLOEXEC);
	if (tty >= 0)
		ioctl(tty, KDSETMODE, KD_GRAPHICS);
	if (!f)
		ioctl(fd, FBIOBLANK, FB_BLANK_UNBLANK);

	layout();
	double end = now() + tmo, rescan = 0;
	int stop = tmo == 0, shown = -2, dirty = 1;
	while (done < 0) {
		double t = now();
		int left = stop ? -1 : (int)(end - t + 0.999);
		if (!stop && t >= end) {
			done = sel;
			break;
		}
		if (t > rescan)
			scan(), rescan = t + 1;	/* touch and keyboard appear late */
		if (dirty || left != shown)
			draw(sel, left), shown = left, dirty = 0;
		struct pollfd pf[MAXIN];
		for (int i = 0; i < nin; i++)
			pf[i] = (struct pollfd){ in[i].fd, POLLIN, 0 };
		if (poll(pf, nin, 200) <= 0)
			continue;
		for (int i = 0; i < nin && done < 0; i++) {
			struct input_event e;
			if (pf[i].revents & (POLLERR | POLLHUP | POLLNVAL)) {
				close(in[i].fd);
				in[i].fd = -1;
				continue;
			}
			while (done < 0 && in[i].fd >= 0 && read(in[i].fd, &e, sizeof(e)) == sizeof(e)) {
				if (e.type == EV_KEY && e.value == 1 && e.code != BTN_TOUCH && e.code < BTN_MISC) {
					stop = dirty = 1;
					switch (e.code) {
					case KEY_VOLUMEUP: case KEY_UP: case KEY_LEFT: sel = step(sel, -1); break;
					case KEY_VOLUMEDOWN: case KEY_DOWN: case KEY_RIGHT: case KEY_TAB: sel = step(sel, 1); break;
					case KEY_POWER: case KEY_ENTER: case KEY_KPENTER: done = sel; break;
					}
				}
				if (!in[i].touch)
					continue;
				if (e.type == EV_ABS && e.code == ABS_MT_POSITION_X)
					in[i].x = e.value;
				if (e.type == EV_ABS && e.code == ABS_MT_POSITION_Y)
					in[i].y = e.value;
				if (e.type == EV_KEY && e.code == BTN_TOUCH)
					in[i].down = e.value ? 1 : 2;	/* 2: released, act on SYN */
				if (e.type == EV_SYN && in[i].down) {
					int x = (long)in[i].x * W / in[i].mx, y = (long)in[i].y * H / in[i].my, hit = -1;
					for (int k = 0; k < N; k++)
						if (x >= box[k].x && x < box[k].x + box[k].w && y >= box[k].y && y < box[k].y + box[k].h && !(k == 1 && nolinux))
							hit = k;
					stop = 1;
					if (hit >= 0 && sel != hit)
						sel = hit, dirty = 1;
					if (in[i].down == 2) {
						if (hit >= 0)
							done = hit;
						in[i].down = 0;
					}
				}
			}
		}
	}
	busy(done);
	static const char *nm[] = { "android", "linux", "fastboot", "poweroff" };
	static const int rc[] = { 11, 10, 12, 13 };
	puts(nm[done]);
	if (tty >= 0)
		ioctl(tty, KDSETMODE, KD_TEXT);
	return rc[done];
}

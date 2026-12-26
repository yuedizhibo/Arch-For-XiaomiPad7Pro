// SPDX-License-Identifier: GPL-2.0-or-later
/* reboot(2) with an argument, e.g. "bootloader"; busybox reboot cannot pass one. */
#include <linux/reboot.h>
#include <sys/syscall.h>
#include <unistd.h>
int main(int c, char **v)
{
	if (c != 2)
		return 2;
	sync();
	return syscall(SYS_reboot, LINUX_REBOOT_MAGIC1, LINUX_REBOOT_MAGIC2, LINUX_REBOOT_CMD_RESTART2, v[1]) ? 1 : 0;
}

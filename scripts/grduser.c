/* LD_PRELOAD shim: grdctl and gnome-remote-desktop-daemon look up the
 * system user "gnome-remote-desktop" with getpwnam() and dereference the
 * result without a NULL check (a crash at address 0x10 = pw_uid). That user
 * only exists when GNOME Remote Desktop is installed system-wide (root).
 * This returns a placeholder entry for that one name (a uid that is not
 * ours, so the programs see they run as an ordinary user, not as it) and
 * passes every other lookup through. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pwd.h>
#include <string.h>

static struct passwd grd = { "gnome-remote-desktop", "x", 64990, 64990, "", "/var/empty", "/bin/false" };

struct passwd *getpwnam(const char *name) {
  static struct passwd *(*real)(const char *);
  if (name && strcmp(name, "gnome-remote-desktop") == 0) return &grd;
  if (!real) real = (struct passwd *(*)(const char *))dlsym(RTLD_NEXT, "getpwnam");
  return real(name);
}

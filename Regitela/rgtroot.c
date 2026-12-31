//
//  rgtroot.c
//  Regitela
//
//  Tiny root helper for the update block. It is started by the app through
//  rgt_spawn_root() (persona spawn attributes -> uid 0 / gid 0, the same
//  mechanism TrollStore's spawnRoot uses) and does everything with syscalls:
//  no dependency on /bin/sh or any other system utility, which iOS 27 no
//  longer ships.
//
//  usage: rgtroot block | unblock | status
//  exit 0 on success, non-zero on the first fatal failure.
//

#include <stdio.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <limits.h>
#include <dirent.h>
#include <signal.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/sysctl.h>

#define MOBILE_ASSET "/var/MobileSoftwareUpdate/MobileAsset"
#define ASSETS_V2 "/var/MobileSoftwareUpdate/MobileAsset/AssetsV2"

// st_flags bits: UF_IMMUTABLE, UF_APPEND, SF_IMMUTABLE, SF_APPEND
#define LOCK_FLAGS (0x00000002u | 0x00000004u | 0x00020000u | 0x00040000u)

static const char *daemonNames[] = {
    "softwareupdateservicesd",
    "softwareupdated",
    "com.apple.MobileSoftwareUpdate.CleanupPreparePathService",
    "Preferences",
};
static const int daemonCount = sizeof(daemonNames) / sizeof(daemonNames[0]);

static void say(const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    vprintf(fmt, args);
    va_end(args);
    printf("\n");
    fflush(stdout);
}

static void fail(const char *what, const char *path) {
    int code = errno;
    fprintf(stderr, "%s%s%s: %s (errno %d)\n", what, path ? " " : "", path ? path : "", strerror(code), code);
    fflush(stderr);
}

#pragma mark - flags

static int clear_flags_tree(const char *path) {
    struct stat st;
    if (lstat(path, &st) != 0) {
        if (errno == ENOENT) return 0;
        fail("lstat", path);
        return -1;
    }
    int rc = 0;
    if (S_ISDIR(st.st_mode)) {
        // Clear the directory's own flags first: an immutable directory
        // rejects entry changes below it.
        if (st.st_flags & LOCK_FLAGS) {
            if (lchflags(path, st.st_flags & ~LOCK_FLAGS) != 0) {
                fail("lchflags", path);
                rc = -1;
            } else {
                say("unlock flags %s: 0x%x -> 0x%x", path, (unsigned)st.st_flags,
                    (unsigned)(st.st_flags & ~LOCK_FLAGS));
            }
        }
        DIR *dir = opendir(path);
        if (!dir) {
            fail("opendir", path);
            return -1;
        }
        struct dirent *entry;
        while ((entry = readdir(dir)) != NULL) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
            char child[PATH_MAX];
            snprintf(child, sizeof(child), "%s/%s", path, entry->d_name);
            if (clear_flags_tree(child) != 0) rc = -1;
        }
        closedir(dir);
    } else if (st.st_flags & LOCK_FLAGS) {
        if (lchflags(path, st.st_flags & ~LOCK_FLAGS) != 0) {
            fail("lchflags", path);
            rc = -1;
        } else {
            say("unlock flags %s: 0x%x -> 0x%x", path, (unsigned)st.st_flags,
                (unsigned)(st.st_flags & ~LOCK_FLAGS));
        }
    }
    return rc;
}

#pragma mark - tree ops

static int remove_tree(const char *path) {
    struct stat st;
    if (lstat(path, &st) != 0) {
        if (errno == ENOENT) return 0;
        fail("lstat", path);
        return -1;
    }
    int rc = 0;
    if (S_ISDIR(st.st_mode)) {
        DIR *dir = opendir(path);
        if (!dir) {
            fail("opendir", path);
            return -1;
        }
        struct dirent *entry;
        while ((entry = readdir(dir)) != NULL) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
            char child[PATH_MAX];
            snprintf(child, sizeof(child), "%s/%s", path, entry->d_name);
            if (remove_tree(child) != 0) rc = -1;
        }
        closedir(dir);
        if (rmdir(path) != 0) {
            fail("rmdir", path);
            rc = -1;
        }
    } else if (unlink(path) != 0) {
        fail("unlink", path);
        rc = -1;
    }
    return rc;
}

static int chmod_tree(const char *path, mode_t mode) {
    struct stat st;
    if (lstat(path, &st) != 0) {
        fail("lstat", path);
        return -1;
    }
    int rc = 0;
    if (chmod(path, mode) != 0) {
        fail("chmod", path);
        rc = -1;
    }
    if (S_ISDIR(st.st_mode)) {
        DIR *dir = opendir(path);
        if (!dir) {
            fail("opendir", path);
            return -1;
        }
        struct dirent *entry;
        while ((entry = readdir(dir)) != NULL) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
            char child[PATH_MAX];
            snprintf(child, sizeof(child), "%s/%s", path, entry->d_name);
            if (chmod_tree(child, mode) != 0) rc = -1;
        }
        closedir(dir);
    }
    return rc;
}

static int chown_tree(const char *path, uid_t uid, gid_t gid) {
    struct stat st;
    if (lstat(path, &st) != 0) {
        fail("lstat", path);
        return -1;
    }
    int rc = 0;
    if (lchown(path, uid, gid) != 0) {
        fail("lchown", path);
        rc = -1;
    }
    if (S_ISDIR(st.st_mode)) {
        DIR *dir = opendir(path);
        if (!dir) {
            fail("opendir", path);
            return -1;
        }
        struct dirent *entry;
        while ((entry = readdir(dir)) != NULL) {
            if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
            char child[PATH_MAX];
            snprintf(child, sizeof(child), "%s/%s", path, entry->d_name);
            if (chown_tree(child, uid, gid) != 0) rc = -1;
        }
        closedir(dir);
    }
    return rc;
}

#pragma mark - daemons

static int kill_daemons(void) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0) {
        fail("sysctl(KERN_PROC_ALL size)", NULL);
        return -1;
    }
    struct kinfo_proc *procs = malloc(size);
    if (!procs) {
        fail("malloc", NULL);
        return -1;
    }
    if (sysctl(mib, 4, procs, &size, NULL, 0) != 0) {
        fail("sysctl(KERN_PROC_ALL)", NULL);
        free(procs);
        return -1;
    }
    int count = (int)(size / sizeof(struct kinfo_proc));
    for (int i = 0; i < daemonCount; i++) {
        const char *name = daemonNames[i];
        int killed = 0;
        for (int j = 0; j < count; j++) {
            pid_t pid = procs[j].kp_proc.p_pid;
            if (pid <= 1) continue;
            if (strncmp(procs[j].kp_proc.p_comm, name, sizeof(procs[j].kp_proc.p_comm)) != 0) continue;
            if (pid == getpid() || pid == getppid()) continue;
            if (kill(pid, SIGKILL) == 0) {
                say("killall %s: killed pid %d", name, pid);
                killed++;
            } else {
                say("killall %s: pid %d kill failed: %s", name, pid, strerror(errno));
            }
        }
        if (!killed) say("killall %s: not running", name);
    }
    free(procs);
    return 0;
}

#pragma mark - main

// mkdir -p: create every missing component under /var/...
static int mkdir_p(const char *path, mode_t mode) {
    char buf[PATH_MAX];
    snprintf(buf, sizeof(buf), "%s", path);
    size_t len = strlen(buf);
    while (len > 1 && buf[len - 1] == '/') buf[--len] = '\0';
    for (char *p = buf + 1; *p; p++) {
        if (*p != '/') continue;
        *p = '\0';
        if (mkdir(buf, mode) != 0 && errno != EEXIST) {
            fail("mkdir", buf);
            return -1;
        }
        *p = '/';
    }
    if (mkdir(buf, mode) != 0 && errno != EEXIST) {
        fail("mkdir", buf);
        return -1;
    }
    return 0;
}

static int do_block(void) {
    int rc = 0;
    kill_daemons();

    // Make sure the tree exists (iOS releases differ in which sub folders exist).
    if (mkdir_p(MOBILE_ASSET, 0777) != 0) return 3;

    if (clear_flags_tree(MOBILE_ASSET) != 0) {
        fprintf(stderr, "chflags -R noschg,noschange,nosimmutable %s/: failed\n", MOBILE_ASSET);
        rc = 1;
    } else {
        say("cleared lock flags under %s", MOBILE_ASSET);
    }

    if (remove_tree(ASSETS_V2) != 0) {
        fprintf(stderr, "rm -rf %s: failed\n", ASSETS_V2);
        return 2;
    }
    say("removed %s", ASSETS_V2);

    if (mkdir_p(ASSETS_V2, 0777) != 0) {
        return 3;
    }
    say("created %s", ASSETS_V2);

    if (chmod_tree(ASSETS_V2, 0777) != 0) {
        fprintf(stderr, "chmod -R 0777 %s: failed\n", ASSETS_V2);
        rc = 1;
    } else {
        say("chmod -R 0777 ok");
    }

    if (chown_tree(ASSETS_V2, 501, 501) != 0) {
        fprintf(stderr, "chown -R 501:501 %s: failed\n", ASSETS_V2);
        rc = 1;
    } else {
        say("chown -R 501:501 ok");
    }

    struct stat st;
    if (lstat(ASSETS_V2, &st) != 0) {
        fail("lstat", ASSETS_V2);
        return 4;
    }
    unsigned wanted = (unsigned)st.st_flags | 0x00020000u | 0x00040000u; // schg,schange,simmutable
    if (chflags(ASSETS_V2, wanted) != 0) {
        fail("chflags schg,schange,simmutable", ASSETS_V2);
        return 5;
    }
    say("chflags schg,schange,simmutable %s: 0x%x -> 0x%x", ASSETS_V2, (unsigned)st.st_flags, wanted);

    kill_daemons();
    return rc;
}

static int do_unblock(void) {
    kill_daemons();
    if (clear_flags_tree(MOBILE_ASSET) != 0) {
        fprintf(stderr, "chflags -R noschg,noschange,nosimmutable %s/: failed\n", MOBILE_ASSET);
        return 1;
    }
    say("cleared lock flags under %s", MOBILE_ASSET);
    kill_daemons();
    return 0;
}

static int do_status(void) {
    say("uid %d euid %d", getuid(), geteuid());
    const char *paths[] = { MOBILE_ASSET, ASSETS_V2 };
    for (int i = 0; i < 2; i++) {
        struct stat st;
        if (lstat(paths[i], &st) != 0) {
            say("%s: stat failed: %s (errno %d)", paths[i], strerror(errno), errno);
        } else {
            say("%s: uid %d gid %d mode %o flags 0x%x", paths[i], st.st_uid, st.st_gid,
                st.st_mode & 07777, (unsigned)st.st_flags);
        }
    }
    return 0;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);
    if (argc < 2) {
        fprintf(stderr, "usage: rgtroot block|unblock|status\n");
        return 64;
    }
    say("rgtroot: uid %d euid %d gid %d", getuid(), geteuid(), getgid());
    if (!strcmp(argv[1], "block")) return do_block();
    if (!strcmp(argv[1], "unblock")) return do_unblock();
    if (!strcmp(argv[1], "status")) return do_status();
    fprintf(stderr, "unknown command: %s\n", argv[1]);
    return 64;
}

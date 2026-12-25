/* MontereyMigration launcher stub -- Detroit Automation Academy.
 * Native Mach-O bundle executable (identity gate, 2026-12-20):
 * resolves its own bundle path, opens Terminal with the bundled
 * phase menu (Contents/Resources/MontereyMigration.command), waits
 * for `open` to hand off, and exits with its status. Before the
 * handoff it restores the executable bit on every bundled
 * .command script and lib shell scripts (0.2.6): the zip carries mode
 * 0100755 for them (gate-asserted on the assembled bytes), but
 * an extractor that drops Unix modes left MontereyMigration
 * .command non-executable on the rig at least three times, and
 * Terminal refuses a non-executable .command. The launcher is
 * the one bundle member whose exec bit must survive for the
 * app to open at all, so it repairs the rest. Menu and
 * phase behaviour are unchanged from the 0.2.2 shell wrapper.
 * x86_64, minimum macOS 10.15 (Catalina rig floor). */
extern char **environ;
int posix_spawn(int *pid, const char *path, void *file_actions,
                void *attrp, char *const argv[], char *const envp[]);
int waitpid(int pid, int *status, int options);
int chmod(const char *path, unsigned short mode);
void exit(int status);
int _NSGetExecutablePath(char *buf, unsigned int *bufsize);

static const char ident[] __attribute__((used)) =
    "MontereyMigration 0.2.6 -- macOS Monterey Migration, "
    "Detroit Automation Academy";

static unsigned long slen(const char *s) {
    unsigned long n = 0;
    while (s[n]) n++;
    return n;
}
/* index of last occurrence of needle in hay, or -1 */
static long rfind(const char *hay, const char *needle) {
    long hl = (long)slen(hay), nl = (long)slen(needle), i, j;
    for (i = hl - nl; i >= 0; i--) {
        for (j = 0; j < nl && hay[i + j] == needle[j]; j++) {}
        if (j == nl) return i;
    }
    return -1;
}

int main(int argc, char **argv) {
    char exe[4096];
    char cmd[4096];
    unsigned int n = sizeof exe;
    long cut;
    unsigned long i, k;
    const char *suffix = "/Contents/Resources/MontereyMigration.command";
    int pid, status;
    char *open_argv[5];

    (void)argc;
    if (_NSGetExecutablePath(exe, &n) != 0) {
        if (!argv[0]) exit(1);
        for (i = 0; argv[0][i] && i < sizeof exe - 1; i++) exe[i] = argv[0][i];
        exe[i] = 0;
    }
    cut = rfind(exe, "/Contents/MacOS/");
    if (cut < 0) exit(1);
    for (i = 0; i < (unsigned long)cut; i++) cmd[i] = exe[i];
    for (k = 0; suffix[k] && i < sizeof cmd - 1; k++, i++) cmd[i] = suffix[k];
    cmd[i] = 0;

    /* Restore exec bits the extractor may have dropped. The
     * Resources directory is cmd up to the last '/'. chmod
     * failures are ignored here: `open` below surfaces any real
     * failure, and a read-only bundle location must not stop
     * the launch attempt. */
    {
        static const char *const scripts[] = {
            "/MontereyMigration.command",
            "/Phase-S-Space.command",
            "/Phase-A-Fetch-Verify.command",
            "/Phase-B-Installer-Media.command",
            "/Phase-E-RootPatch.command",
            "/Phase-D-Verify.command",
            "/lib/common.sh",
            "/lib/space.sh",
        };
        char path[4096];
        unsigned long base = i;
        unsigned int n;
        while (base > 0 && cmd[base - 1] != '/') base--;
        if (base > 0) base--; /* drop the '/' before the file name */
        for (n = 0; n < sizeof scripts / sizeof scripts[0]; n++) {
            unsigned long j;
            for (j = 0; j < base && j < sizeof path - 1; j++)
                path[j] = cmd[j];
            for (k = 0; scripts[n][k] && j < sizeof path - 1; k++, j++)
                path[j] = scripts[n][k];
            path[j] = 0;
            chmod(path, 0755);
        }
    }

    open_argv[0] = "/usr/bin/open";
    open_argv[1] = "-a";
    open_argv[2] = "Terminal";
    open_argv[3] = cmd;
    open_argv[4] = 0;
    if (posix_spawn(&pid, "/usr/bin/open", 0, 0, open_argv, environ) != 0)
        exit(1);
    while (waitpid(pid, &status, 0) < 0) {}
    if ((status & 0x7f) == 0) exit((status >> 8) & 0xff);
    exit(1);
}

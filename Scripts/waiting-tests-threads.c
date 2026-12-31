// Loaded into the tests' program on Linux (LD_PRELOAD, Scripts/test.sh, which says why): it tells that program the
// machine has at least 64 CPUs, twice the tests that run at once, so Swift's runtime, which runs one job per CPU, keeps
// running others while tests wait. Only the tests' program: the compiler and what the tests start see the real count.
// It leaves the file WAITING_TESTS_MARK names, so Scripts/test.sh notices when that program has a new name.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int is_tests_program(void) {
    const char *endings[] = {"-test-runner", ".xctest"};
    size_t length = strlen(program_invocation_short_name);
    for (int i = 0; i < 2; i++) {
        size_t ending = strlen(endings[i]);
        if (length > ending && strcmp(program_invocation_short_name + length - ending, endings[i]) == 0) return 1;
    }
    return 0;
}

static long (*real)(int);
static pthread_once_t found = PTHREAD_ONCE_INIT;
static int is_tests;

static void find(void) {
    real = (long (*)(int))dlsym(RTLD_NEXT, "sysconf");
    is_tests = is_tests_program();
    const char *seen = getenv("WAITING_TESTS_MARK");
    if (!is_tests || !seen) return;
    int file = open(seen, O_CREAT | O_WRONLY, 0600);
    if (file >= 0) close(file);
}

long sysconf(int name) {
    pthread_once(&found, find);
    long value = real(name);
    if (name != _SC_NPROCESSORS_ONLN && name != _SC_NPROCESSORS_CONF) return value;
    return is_tests && value < 64 ? 64 : value;
}

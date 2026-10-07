#include <sys/types.h>
int md_spawn(const char *path, char *const argv[], char *const env[], const char *cwd, int out, int err, int readout, int readerr, pid_t *pid);

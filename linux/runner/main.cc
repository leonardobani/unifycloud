#include <cstring>

#include "my_application.h"

namespace {
bool IsSupervisedLaunch(int argc, char** argv) {
  for (int i = 1; i < argc; ++i) {
    if (!argv[i]) continue;
    if (std::strcmp(argv[i], "--ipc-socket") == 0 ||
        std::strncmp(argv[i], "--ipc-socket=", 13) == 0 ||
        std::strcmp(argv[i], "--sync-once") == 0) {
      return true;
    }
  }
  return false;
}
}  // namespace

int main(int argc, char** argv) {
  g_autoptr(MyApplication) app =
      my_application_new(IsSupervisedLaunch(argc, argv) ? TRUE : FALSE);
  return g_application_run(G_APPLICATION(app), argc, argv);
}

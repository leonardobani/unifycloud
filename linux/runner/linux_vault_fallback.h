#ifndef RUNNER_LINUX_VAULT_FALLBACK_H_
#define RUNNER_LINUX_VAULT_FALLBACK_H_

#include <flutter_linux/flutter_linux.h>

typedef struct _LinuxVaultFallbackBridge LinuxVaultFallbackBridge;

// Registers the AES-256-GCM fallback vault channel (dlopen libcrypto) on the
// given Flutter engine for Linux environments without an active Secret Service.
LinuxVaultFallbackBridge* linux_vault_fallback_register(FlEngine* engine);

// Releases the method channel and associated resources.
void linux_vault_fallback_dispose(LinuxVaultFallbackBridge* bridge);

#endif  // RUNNER_LINUX_VAULT_FALLBACK_H_

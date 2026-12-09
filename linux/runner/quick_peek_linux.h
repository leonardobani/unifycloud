#ifndef RUNNER_QUICK_PEEK_LINUX_H_
#define RUNNER_QUICK_PEEK_LINUX_H_

#include <flutter_linux/flutter_linux.h>

typedef struct _QuickPeekLinuxBridge QuickPeekLinuxBridge;

// Registers QuickPeek native Video (dlopen GStreamer + FlPixelBufferTexture)
// and PDF (dlopen Poppler + Cairo PNG) channels on the given Flutter engine.
QuickPeekLinuxBridge* quick_peek_linux_register(FlEngine* engine);

// Releases all active video players, textures, PDF documents, and channels.
void quick_peek_linux_dispose(QuickPeekLinuxBridge* bridge);

#endif  // RUNNER_QUICK_PEEK_LINUX_H_

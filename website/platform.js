(() => {
  const LATEST_BASE =
    "https://gitlab.com/leonardobani/unifycloud/-/releases/permalink/latest/downloads";
  const SOURCE_GUIDE_URL =
    "https://gitlab.com/leonardobani/unifycloud/-/wikis/Installation-Guide#6-building-from-source-developer-guide";
  const RELEASES_URL =
    "https://gitlab.com/leonardobani/unifycloud/-/releases";

  const BUILDS = {
    "linux-flatpak": {
      label: "Download Flatpak (.flatpak)",
      url: `${LATEST_BASE}/unifycloud-x86_64.flatpak`,
    },
    "linux-tarball": {
      label: "Portable Tarball (.tar.gz)",
      url: `${LATEST_BASE}/unifycloud-linux-x64.tar.gz`,
    },
    "android-arm64": {
      label: "Download arm64-v8a APK",
      url: `${LATEST_BASE}/unifycloud-android-arm64-v8a.apk`,
    },
    "android-armeabi": {
      label: "Download Legacy 32-bit APK (armeabi-v7a)",
      url: `${LATEST_BASE}/unifycloud-android-armeabi-v7a.apk`,
    },
    "android-x86_64": {
      label: "Download x86_64 APK",
      url: `${LATEST_BASE}/unifycloud-android-x86_64.apk`,
    },
    "android-universal": {
      label: "Download Universal APK",
      url: `${LATEST_BASE}/unifycloud-android-universal.apk`,
    },
  };

  /**
   * Pure classifier that maps browser platform hints to compatible UnifyCloud v2.0 builds.
   * Runs strictly client-side; never stores or transmits any device data.
   */
  function classifyPlatform(hints = {}) {
    const rawPlatform = String(hints.platform || "").trim();
    const rawArch = String(hints.architecture || "").trim().toLowerCase();
    const rawBitness = String(hints.bitness || "").trim();
    const ua = String(hints.userAgent || "");
    const touchPoints = Number(hints.maxTouchPoints || 0);

    const platform = rawPlatform.toLowerCase();
    const combined = `${rawPlatform} ${ua}`;

    // 1. Android (must precede Linux because Android UA strings include "Linux")
    if (platform === "android" || /\bandroid\b/i.test(ua)) {
      const isX86 =
        rawArch === "x86" || /\b(x86_64|amd64|x64|i[3-6]86|x86)\b/i.test(combined);
      const isArm64 =
        (rawArch === "arm" && rawBitness === "64") ||
        /\b(arm64|aarch64|armv8[a-z0-9]*)\b/i.test(combined);
      const isArm32 =
        (rawArch === "arm" && rawBitness === "32") ||
        (/\b(armeabi-v7a|armv7[a-z0-9]*|arm32)\b/i.test(combined) && !isArm64);

      if (isX86) {
        return {
          os: "android",
          arch: "x86_64",
          compatible: true,
          detectedLabel: "Android (x86_64)",
          heroLabel: "Download for Android",
          title: "Compatible build detected for Android (x86_64)",
          summary:
            "Your device reports an x86_64 CPU. Grab the dedicated x86_64 APK, or use the Universal APK if you want one package for multiple devices.",
          platformCard: "android",
          primaryBuild: "android-x86_64",
          secondaryBuild: "android-universal",
          matchedChoices: ["android-x86_64"],
        };
      }

      if (isArm32) {
        return {
          os: "android",
          arch: "armeabi-v7a",
          compatible: true,
          detectedLabel: "Android (32-bit ARM)",
          heroLabel: "Download for Android",
          title: "Compatible build detected for 32-bit Android",
          summary:
            "Your device reports a 32-bit ARM CPU. Use the Legacy 32-bit (armeabi-v7a) APK (~45 MB), or choose the Universal APK if unsure.",
          platformCard: "android",
          primaryBuild: "android-armeabi",
          secondaryBuild: "android-universal",
          matchedChoices: ["android-armeabi"],
        };
      }

      if (isArm64) {
        return {
          os: "android",
          arch: "arm64-v8a",
          compatible: true,
          detectedLabel: "Android (64-bit ARM)",
          heroLabel: "Download for Android",
          title: "Compatible build detected for 64-bit Android",
          summary:
            "The arm64-v8a APK (~45 MB) matches your 64-bit ARM device for the smallest download and fastest install.",
          platformCard: "android",
          primaryBuild: "android-arm64",
          secondaryBuild: "android-universal",
          matchedChoices: ["android-arm64"],
        };
      }

      return {
        os: "android",
        arch: "unknown",
        compatible: true,
        detectedLabel: "Android",
        heroLabel: "Download for Android",
        title: "Android detected — choose arm64-v8a or Universal APK",
        summary:
          "Your browser hides exact CPU architecture for privacy. Modern 64-bit phones should pick arm64-v8a (~45 MB); choose the Universal APK (~95 MB) if unsure.",
        platformCard: "android",
        primaryBuild: "android-arm64",
        secondaryBuild: "android-universal",
        matchedChoices: ["android-arm64", "android-universal"],
      };
    }

    // 2. ChromeOS (must precede Linux because ChromeOS UA contains "X11; CrOS")
    if (/chrome\s?os/i.test(platform) || /\bcros\b/i.test(ua)) {
      const isArm =
        rawArch === "arm" || /\b(aarch64|arm64|armv\d)\b/i.test(combined);
      if (isArm) {
        return {
          os: "chromeos",
          arch: "arm64",
          compatible: true,
          detectedLabel: "ChromeOS (ARM)",
          heroLabel: "Download for ChromeOS",
          title: "Compatible Android APK detected for ARM ChromeOS",
          summary:
            "Install the arm64-v8a Android APK (or Universal APK) on your ARM Chromebook.",
          platformCard: "android",
          primaryBuild: "android-arm64",
          secondaryBuild: "android-universal",
          matchedChoices: ["android-arm64"],
        };
      }
      return {
        os: "chromeos",
        arch: "x86_64",
        compatible: true,
        detectedLabel: "ChromeOS (x86_64)",
        heroLabel: "Download for ChromeOS",
        title: "Compatible builds detected for x86_64 ChromeOS",
        summary:
          "Use the x86_64 Android APK on ChromeOS, or install the Linux x86_64 Flatpak inside the ChromeOS Linux container.",
        platformCard: "android",
        primaryBuild: "android-x86_64",
        secondaryBuild: "linux-flatpak",
        matchedChoices: ["android-x86_64", "linux-flatpak"],
      };
    }

    // 3. iOS / iPadOS (check before macOS: iPadOS desktop-mode Safari reports Macintosh + touch)
    const isIpad =
      platform === "ipad" ||
      /\bipad\b/i.test(ua) ||
      ((/^mac/i.test(platform) || /\bmacintosh\b/i.test(ua)) && touchPoints > 1);
    const isIphoneOrIpod =
      /^(ios|iphone|ipod)$/i.test(platform) || /\b(iphone|ipod)\b/i.test(ua);

    if (isIpad || isIphoneOrIpod) {
      const label = isIpad ? "iPadOS" : "iOS";
      return {
        os: "ios",
        arch: "arm64",
        compatible: false,
        detectedLabel: label,
        heroLabel: null,
        title: `Prebuilt ${label} binaries aren't published yet`,
        summary:
          `UnifyCloud v2.0 currently ships prebuilt binaries for Linux (x86_64) and Android. You can build for ${label} from source, or download Linux and Android builds below for your other devices.`,
        platformCard: null,
        primaryBuild: null,
        secondaryBuild: null,
        matchedChoices: [],
      };
    }

    // 4. Windows
    if (/^win/i.test(platform) || /\bwindows\b/i.test(ua)) {
      return {
        os: "windows",
        arch: rawArch || "unknown",
        compatible: false,
        detectedLabel: "Windows",
        heroLabel: null,
        title: "Prebuilt Windows binaries aren't published yet",
        summary:
          "UnifyCloud v2.0 currently ships prebuilt binaries for Linux (x86_64) and Android. You can build UnifyCloud from source on Windows using the Wiki guide, or grab Linux and Android builds below for your other devices.",
        platformCard: null,
        primaryBuild: null,
        secondaryBuild: null,
        matchedChoices: [],
      };
    }

    // 5. macOS
    if (/^mac/i.test(platform) || /\b(macintosh|mac os x)\b/i.test(ua)) {
      return {
        os: "macos",
        arch: rawArch || "unknown",
        compatible: false,
        detectedLabel: "macOS",
        heroLabel: null,
        title: "Prebuilt macOS binaries aren't published yet",
        summary:
          "UnifyCloud v2.0 currently ships prebuilt binaries for Linux (x86_64) and Android. You can build UnifyCloud from source on macOS using the Wiki guide, or download Linux and Android builds below for your other devices.",
        platformCard: null,
        primaryBuild: null,
        secondaryBuild: null,
        matchedChoices: [],
      };
    }

    // 6. Linux Desktop
    if (/linux|x11/i.test(platform) || /\blinux\b/i.test(ua)) {
      const isArmLinux =
        rawArch === "arm" ||
        /\b(aarch64|arm64|armv7l?|armv6l?|armhf)\b/i.test(combined);

      if (isArmLinux) {
        return {
          os: "linux-arm",
          arch: "arm",
          compatible: false,
          detectedLabel: "Linux (ARM)",
          heroLabel: null,
          title: "Prebuilt Linux packages currently target x86_64",
          summary:
            "Your device appears to run ARM Linux, while the prebuilt Flatpak and Tarball target x86_64. Follow the Wiki build-from-source guide to compile natively on ARM Linux, or grab Android/x86_64 builds below.",
          platformCard: null,
          primaryBuild: null,
          secondaryBuild: null,
          matchedChoices: [],
        };
      }

      const isX86_32Linux =
        (rawArch === "x86" && rawBitness === "32") ||
        (/\b(i686|i586|i486|i386)\b/i.test(combined) &&
          !/\b(x86_64|amd64|x64)\b/i.test(combined));
      if (isX86_32Linux) {
        return {
          os: "linux-x86",
          arch: "x86",
          compatible: false,
          detectedLabel: "Linux (32-bit x86)",
          heroLabel: null,
          title: "Prebuilt Linux packages currently target 64-bit x86_64",
          summary:
            "Your device appears to run 32-bit x86 Linux, while the prebuilt Flatpak and Tarball target 64-bit x86_64. Follow the Wiki build-from-source guide to compile natively, or grab Android/x86_64 builds below.",
          platformCard: null,
          primaryBuild: null,
          secondaryBuild: null,
          matchedChoices: [],
        };
      }

      const confirmedX64 =
        (rawArch === "x86" && rawBitness !== "32") ||
        /\b(x86_64|amd64|x64)\b/i.test(combined);
      const label = confirmedX64 ? "Linux (x86_64)" : "Linux Desktop";

      return {
        os: "linux",
        arch: confirmedX64 ? "x86_64" : "unknown",
        compatible: true,
        detectedLabel: label,
        heroLabel: "Download for Linux",
        title: `Compatible builds detected for ${label}`,
        summary:
          "Download the sandboxed Flatpak (recommended for most distros) or the extract-and-run Portable Tarball.",
        platformCard: "linux",
        primaryBuild: "linux-flatpak",
        secondaryBuild: "linux-tarball",
        matchedChoices: ["linux-flatpak"],
      };
    }

    return {
      os: "unknown",
      arch: "unknown",
      compatible: null,
      detectedLabel: null,
      heroLabel: null,
      title: null,
      summary: null,
      platformCard: null,
      primaryBuild: null,
      secondaryBuild: null,
      matchedChoices: [],
    };
  }

  async function gatherBrowserHints() {
    const hints = {
      platform: navigator.platform || "",
      architecture: "",
      bitness: "",
      userAgent: navigator.userAgent || "",
      maxTouchPoints: navigator.maxTouchPoints || 0,
    };

    if (navigator.userAgentData) {
      if (navigator.userAgentData.platform) {
        hints.platform = navigator.userAgentData.platform;
      }
      if (typeof navigator.userAgentData.getHighEntropyValues === "function") {
        try {
          const high = await navigator.userAgentData.getHighEntropyValues([
            "architecture",
            "bitness",
            "platform",
          ]);
          if (high.platform) hints.platform = high.platform;
          if (high.architecture) hints.architecture = high.architecture;
          if (high.bitness) hints.bitness = high.bitness;
        } catch {
          // Ignore rejected/restricted high-entropy hint calls; fall back cleanly.
        }
      }
    }

    return hints;
  }

  function createActionLink(label, href, isPrimary) {
    const link = document.createElement("a");
    link.className = isPrimary ? "btn btn-primary" : "btn";
    link.href = href;
    link.textContent = label;
    return link;
  }

  function applyRecommendation(result) {
    if (!result || result.os === "unknown") {
      return;
    }

    // 1. Personalize Hero CTA label when a compatible prebuilt platform is detected
    const heroLabel = document.getElementById("hero-download-label");
    if (heroLabel && result.heroLabel) {
      heroLabel.textContent = result.heroLabel;
    }

    // 2. Render Detected Platform Banner at top of #download
    const banner = document.getElementById("platform-banner");
    if (banner) {
      banner.textContent = "";
      banner.classList.toggle("platform-banner--info", !result.compatible);

      const copy = document.createElement("div");
      copy.className = "platform-banner-copy";

      const badge = document.createElement("span");
      badge.className = result.compatible
        ? "platform-detected-pill"
        : "platform-detected-pill platform-detected-pill--info";
      badge.textContent = `Detected: ${result.detectedLabel}`;

      const heading = document.createElement("h3");
      heading.id = "platform-banner-title";
      heading.textContent = result.title;

      const desc = document.createElement("p");
      desc.textContent = result.summary;

      copy.append(badge, heading, desc);

      const actions = document.createElement("div");
      actions.className = "platform-banner-actions";

      if (result.compatible) {
        const primary = BUILDS[result.primaryBuild];
        const secondary = BUILDS[result.secondaryBuild];
        if (primary) {
          actions.append(createActionLink(primary.label, primary.url, true));
        }
        if (secondary) {
          actions.append(
            createActionLink(secondary.label, secondary.url, false)
          );
        }
      } else {
        actions.append(
          createActionLink("Build from Source Guide", SOURCE_GUIDE_URL, true),
          createActionLink("View All Releases", RELEASES_URL, false)
        );
      }

      banner.append(copy, actions);
      banner.hidden = false;
    }

    // 3. Highlight and prioritize the matching platform card (keeping ALL cards & explanations visible)
    const grid = document.querySelector("#download .download-grid");
    if (!grid || !result.platformCard) {
      return;
    }

    const cards = Array.from(grid.querySelectorAll("[data-platform]"));
    const matchedCard = cards.find(
      (card) => card.dataset.platform === result.platformCard
    );

    if (matchedCard) {
      // Align DOM order with visual order so keyboard Tab navigation stays logical.
      if (grid.firstElementChild !== matchedCard) {
        grid.prepend(matchedCard);
      }

      cards.forEach((card) => {
        const isMatch = card === matchedCard;
        card.classList.toggle("is-recommended", isMatch);
        card.classList.toggle("is-secondary", !isMatch);
      });

      const head = matchedCard.querySelector(".download-card-head");
      if (head && !head.querySelector(".detected-card-tag")) {
        const tag = document.createElement("span");
        tag.className = "feature-tag detected-card-tag";
        tag.textContent = "Recommended for your device";
        head.append(tag);
      }

      // Promote exact compatible build button to primary inside the matched card
      if (result.primaryBuild) {
        const buildButtons = matchedCard.querySelectorAll("[data-build]");
        buildButtons.forEach((btn) => {
          const isPrimary = btn.dataset.build === result.primaryBuild;
          btn.classList.toggle("btn-primary", isPrimary);
        });
      }
    }

    // 4. Highlight matching choice rows without hiding any other choice comments
    if (Array.isArray(result.matchedChoices) && result.matchedChoices.length > 0) {
      const matchedSet = new Set(result.matchedChoices);
      document
        .querySelectorAll("#download [data-choice]")
        .forEach((choiceEl) => {
          const isMatched = matchedSet.has(choiceEl.dataset.choice);
          choiceEl.classList.toggle("is-matched", isMatched);
          const dt = choiceEl.querySelector("dt");
          if (isMatched && dt && !dt.querySelector(".matched-choice-tag")) {
            const matchTag = document.createElement("span");
            matchTag.className = "matched-choice-tag";
            matchTag.textContent = "Your device";
            dt.append(matchTag);
          }
        });
    }
  }

  if (typeof module !== "undefined" && module.exports) {
    module.exports = { classifyPlatform, BUILDS };
    return;
  }

  if (typeof document !== "undefined") {
    gatherBrowserHints()
      .then((hints) => {
        const result = classifyPlatform(hints);
        applyRecommendation(result);
      })
      .catch(() => {});
  }
})();

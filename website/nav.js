(() => {
  const header = document.querySelector(".site-header");
  const inner = header?.querySelector(".header-inner");
  const menu = header?.querySelector("#site-menu");
  const button = header?.querySelector(".menu-button");

  if (!header || !inner || !menu || !button) {
    return;
  }

  const supportsPopover = Object.hasOwn(HTMLElement.prototype, "popover");
  let lastCollapsedWidth = 0;
  let rafId = 0;

  // Lightweight local fallback for browsers without native Popover API
  // (avoids loading any external CDN script on a zero-tracking site).
  if (!supportsPopover) {
    const closeFallback = () => {
      menu.classList.remove(":popover-open");
      button.setAttribute("aria-expanded", "false");
    };

    button.setAttribute("aria-expanded", "false");
    button.addEventListener("click", (event) => {
      event.stopPropagation();
      const isOpen = menu.classList.toggle(":popover-open");
      button.setAttribute("aria-expanded", String(isOpen));
    });

    document.addEventListener("click", (event) => {
      if (!menu.contains(event.target) && event.target !== button) {
        closeFallback();
      }
    });

    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape") {
        closeFallback();
      }
    });
  }

  const isMenuOpen = () => {
    if (supportsPopover) {
      return menu.matches(":popover-open");
    }
    return menu.classList.contains(":popover-open");
  };

  const updateLayout = (forceMeasure = false) => {
    const currentWidth = header.clientWidth;
    const currentlyWide = header.classList.contains("is-wide");

    if (!currentlyWide && !forceMeasure && currentWidth <= lastCollapsedWidth) {
      return;
    }

    const wasOpen = !currentlyWide && isMenuOpen();

    header.classList.add("is-measuring");
    header.classList.add("is-wide");
    menu.removeAttribute("popover");
    menu.classList.remove(":popover-open");

    const fitsInline = inner.scrollWidth <= inner.clientWidth;

    if (fitsInline) {
      lastCollapsedWidth = 0;
    } else {
      header.classList.remove("is-wide");
      menu.setAttribute("popover", "auto");
      lastCollapsedWidth = currentWidth;
      if (wasOpen) {
        if (supportsPopover) {
          menu.showPopover();
        } else {
          menu.classList.add(":popover-open");
          button.setAttribute("aria-expanded", "true");
        }
      }
    }

    cancelAnimationFrame(rafId);
    rafId = requestAnimationFrame(() => {
      header.classList.remove("is-measuring");
    });
  };

  const observer = new ResizeObserver(() => updateLayout(false));
  observer.observe(header);
  observer.observe(menu);
  updateLayout(true);
})();

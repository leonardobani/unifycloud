# UnifyCloud Documentation 📚

Welcome to the **UnifyCloud** documentation directory.

## 📖 GitLab Wiki Documentation (`docs/wiki/`)
The complete, production-ready English wiki documentation is structured and formatted for **GitLab Wiki** inside [`docs/wiki/`](./wiki/):

- **[`home.md`](./wiki/home.md)**: Main wiki landing page, system architecture, supported clouds & device disks, and full capability overview.
- **[`Installation-Guide.md`](./wiki/Installation-Guide.md)**: Installation across Android (F-Droid & APKs), Linux (Flatpak / Flathub & native `.tar.gz`), Windows (per-user `.exe` installer & portable `.zip`), macOS, and iOS, plus desktop tray/autostart integration, building from source, and release automation (`scripts/release.sh`).
- **[`Configuring-Drives.md`](./wiki/Configuring-Drives.md)**: Full-screen Add Cloud setup for Google Drive, OneDrive, Dropbox, Nextcloud/WebDAV, SFTP, Amazon S3, Local Disk, auto-discovered **Device Disks** (Internal, USB, SD Card, SSD, HDD + read-only filtering), and Crypt E2EE vaults (including the **Create Vault Here** shortcut).
- **[`OAuth-Setup-Guide.md`](./wiki/OAuth-Setup-Guide.md)**: 3-tier OAuth2 authentication model (PKCE S256), creating custom OAuth2 Client IDs & Secrets on Google Cloud Console, Microsoft Azure (Entra ID), and Dropbox Developer Console, plus build-time `--dart-define` overrides.
- **[`Setting-up-Sync.md`](./wiki/Setting-up-Sync.md)**: Complete guide to **Local → Remote**, **Remote → Local** (reverse sync), and **Two-Way Mirror (`bisync`)** rules across clouds, Crypt vaults, and external Device Disks, **Daily at a set time** scheduling, live progress, Desktop Tray sync status, and startup self-healing.
- **[`File-Management-and-Transfers.md`](./wiki/File-Management-and-Transfers.md)**: **Global Cross-Cloud & Cross-Drive Search**, instant navigation with warm cache & speculative subfolder prefetching, Pinned Favorites, unified uploads, multi-selection, customizable long-press gestures, Dual-Pane Commander Mode, direct cloud-to-cloud streaming, Transfer Manager, persistent cross-platform notifications, **Preview Cache Policy**, **4 Material 3 themes**, and customizable desktop sidebar shortcuts.
- **[`Security-and-App-Lock.md`](./wiki/Security-and-App-Lock.md)**: Zero-plaintext in-RAM security architecture, OS keystores, hardened App Lock (salted PBKDF2-HMAC-SHA256 6-digit PIN, Biometrics, persisted brute-force lockout backoff, foreground/background auto-lock, Android `FLAG_SECURE`), AES-256 Crypt vaults with isolated `0700` auto-wiped previews, and privacy-redacted GitLab bug reporting.
- **[`Troubleshooting-and-FAQ.md`](./wiki/Troubleshooting-and-FAQ.md)**: Common error resolutions, OAuth port conflicts, platform edge cases, Device Disks, Two-Way Mirror conflicts, preview cache, PIN lockout, bug reporting, and FAQ.
- **[`_sidebar.md`](./wiki/_sidebar.md)**: Navigation sidebar for the GitLab Wiki interface.
- **[`push_to_gitlab_wiki.sh`](./wiki/push_to_gitlab_wiki.sh)**: Automated shell script to clone and push this wiki directly to GitLab.

### Publishing to GitLab Wiki
To publish all docs to your GitLab Wiki in one command:
```bash
bash docs/wiki/push_to_gitlab_wiki.sh
```

---

## 📂 Additional Internal Guides
- **[`oauth_setup_guide.md`](./oauth_setup_guide.md)**: Original Italian guide for OAuth credentials setup.
- **[`wireframes.md`](./wireframes.md)**: Initial UI wireframe specifications and component diagrams.

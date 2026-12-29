# UnifyCloud Documentation 📚

Welcome to the **UnifyCloud** documentation directory.

## 📖 GitLab Wiki Documentation (`docs/wiki/`)
The complete, production-ready English wiki documentation is structured and formatted for **GitLab Wiki** inside [`docs/wiki/`](./wiki/):

- **[`home.md`](./wiki/home.md)**: Main wiki landing page, system architecture, supported clouds & device disks, and full v2.1 capability overview.
- **[`Installation-Guide.md`](./wiki/Installation-Guide.md)**: Installation across Android (Google Play, F-Droid & APKs), Linux (Flatpak / Flathub & native `.tar.gz`), Windows (per-user `.exe` installer & portable `.zip`), macOS, and iOS, plus cross-platform Desktop Autostart, monochrome template-tinted System Tray, building from source, and release automation (`scripts/release.sh`).
- **[`Configuring-Drives.md`](./wiki/Configuring-Drives.md)**: Full-screen Connect New Cloud setup for Google Drive, OneDrive, Dropbox, Nextcloud/WebDAV, SFTP, Amazon S3, Local Disk, auto-discovered **Device Disks** (host-aware icons, Refresh button, read-only filtering), Home AppBar **Open cloud link**, aligned Private/Shared/Trash card actions, and Crypt E2EE vaults.
- **[`OAuth-Setup-Guide.md`](./wiki/OAuth-Setup-Guide.md)**: 3-tier OAuth2 authentication model (PKCE S256, official Google Drive built-in vs OneDrive/Dropbox Rclone fallback), creating custom OAuth2 Client IDs & Secrets on Google Cloud Console, Microsoft Azure (Entra ID), and Dropbox Developer Console, plus build-time `--dart-define` overrides.
- **[`Setting-up-Sync.md`](./wiki/Setting-up-Sync.md)**: Complete guide to **Local → Remote**, **Remote → Local** (reverse sync), and **Two-Way Mirror (`bisync`)** rules across clouds, Crypt vaults, and external Device Disks, **Daily at a set time** scheduling, live progress, automatic Explorer/quota refresh on completion, Desktop Tray sync status, and startup self-healing.
- **[`File-Management-and-Transfers.md`](./wiki/File-Management-and-Transfers.md)**: **Parallel Global Search** (with configurable Default Search Scope), **Zero-Full-Download File Thumbnails**, **In-App Photo & Video QuickPeek**, **Shared with me**, **Cloud Trash**, **In-App Cloud Links & OS Deep Links**, **3-way Native Web Apps** (including Google Workspace `.link.html`), warm cache & speculative subfolder prefetching, Pinned Favorites, **Landscape-Aware Dual-Pane Commander Mode** (600 px safe floor), direct cloud-to-cloud streaming, Transfer Manager, **Preview Cache Policy**, **7-section searchable Settings**, **4-page Quick Guide**, **4 Material 3 themes**, and customizable desktop sidebar shortcuts.
- **[`Security-and-App-Lock.md`](./wiki/Security-and-App-Lock.md)**: Zero-plaintext in-RAM security architecture, OS keystores, hardened App Lock (salted PBKDF2-HMAC-SHA256 6-digit PIN, Biometrics, persisted brute-force lockout backoff, foreground/background auto-lock, Android `FLAG_SECURE`), AES-256 Crypt vaults with isolated `0700` auto-wiped previews & thumbnail isolation, v2.1 network/streaming/memory hardening, complete **Clear All Credentials** wipe, and privacy-redacted GitLab bug reporting & Service Desk feedback.
- **[`Troubleshooting-and-FAQ.md`](./wiki/Troubleshooting-and-FAQ.md)**: Common error resolutions, OAuth setup & port conflicts, platform edge cases, Thumbnails, QuickPeek, Cloud Trash, Shared with me, Cloud Links, Cloud Web Apps, Device Disks, Two-Way Mirror conflicts, Preview Cache, PIN lockout, bug reporting & Service Desk email feedback, and FAQ.
- **[`_sidebar.md`](./wiki/_sidebar.md)**: Navigation sidebar for the GitLab Wiki interface.
- **[`push_to_gitlab_wiki.sh`](./wiki/push_to_gitlab_wiki.sh)**: Automated shell script to clone and push this wiki directly to GitLab.

### Publishing to GitLab Wiki
To publish all docs to your GitLab Wiki in one command:
```bash
bash docs/wiki/push_to_gitlab_wiki.sh
```

---

## 📂 Release Notes & Additional Internal Guides
- **[`releases/v2.1.1.md`](./releases/v2.1.1.md)**: Full release notes for UnifyCloud v2.1.1.
- **[`releases/v2.1.0.md`](./releases/v2.1.0.md)**: Full release notes for UnifyCloud v2.1.0.
- **[`oauth_setup_guide.md`](./oauth_setup_guide.md)**: Original Italian guide for OAuth credentials setup.
- **[`wireframes.md`](./wireframes.md)**: Initial UI wireframe specifications and component diagrams.

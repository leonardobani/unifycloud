# Configuring Drives & Storage Providers ☁️

UnifyCloud connects to cloud storage providers, self-hosted servers, encrypted vaults, and your device's physical storage volumes simultaneously. This guide explains how to connect and manage every supported provider as well as **auto-discovered Device Disks**.

---

## 🧭 The Full-Screen "Connect New Cloud" Setup

To connect a new storage account:
1. Open UnifyCloud and go to the **Home** screen (or click the **Add Cloud** shortcut in the Desktop Sidebar).
2. Tap **Connect New Cloud** (or **Add first cloud** when starting fresh).
3. The full-screen **Connect New Cloud** setup screen opens.
4. Select your provider type from the list.
5. Enter an account alias (e.g., `WorkDrive`, `PersonalDropbox`, `HomeNAS`).
6. Complete the provider-specific authentication or credentials below.
7. Tap **Connect Account**. UnifyCloud verifies the setup, queries storage quota, encrypts credentials in your OS Keystore/Keychain, injects them strictly into Go RAM, and adds a compact drive card to your dashboard.

---

## 1. 📁 Google Drive

Google Drive integration supports full file browsing, **Shared with me**, **Cloud Trash** (browse, restore, permanently delete, empty trash), **In-App Cloud Links**, Google Workspace web apps & `.link.html` items, zero-full-download thumbnails, Photo & Video QuickPeek, Parallel Global Search, automated sync (including Two-Way Mirror), public share links, and direct cloud-to-cloud streaming transfers.

### Connection Steps:
1. Select **Google Drive**.
2. Choose your **Authentication Mode**:
   - **UnifyCloud (Official / Recommended)**: Instant one-click login using UnifyCloud's built-in Google Drive Desktop OAuth2 credentials secured with **PKCE S256** and local loopback binding.
   - **Rclone (Fallback)**: Historical public Rclone keys.
   - **Personal Client ID (Advanced)**: Use your own Google Cloud Console credentials for 100% dedicated API quota (see [OAuth 2.0 Setup Guide](OAuth-Setup-Guide#1-google-drive-setup-google-cloud-console)).
3. Tap **Start Browser Login (OAuth2)**.
4. UnifyCloud spins up an ephemeral local loopback server on port `53682` and opens your default browser (if automatic browser launch is unavailable, a fallback box displays the link with **Copy Link** and **Reopen Auth** buttons).
5. Sign in with your Google account and grant Drive access.
6. The browser redirects back to `http://127.0.0.1:53682/` showing *"Authentication successful!"*.
7. Return to UnifyCloud and tap **Connect Account**.

> [!TIP]
> If you are using a **Personal Client ID**, Google may show *"Google hasn't verified this app"* while your project is in Testing mode. Click **Advanced** (bottom left) ➔ **Go to UnifyCloud (unsafe)** to finish authorization.

---

## 2. 🏢 Microsoft OneDrive

Supports personal Microsoft accounts (`@outlook.com`, `@hotmail.com`) as well as work, university, and school tenants (**Microsoft 365 / SharePoint**), including **Shared with me**, **In-App Cloud Links**, Microsoft 365 web apps, zero-full-download thumbnails, and QuickPeek.

### Connection Steps:
1. Select **Microsoft OneDrive**.
2. Choose your **Authentication Mode**:
   - **Rclone (Fallback)** *(selected automatically while built-in UnifyCloud OneDrive credentials are marked "Coming soon")*, or
   - **Personal Client ID (Recommended for heavy use or school/corporate tenants)** — see [OAuth 2.0 Setup Guide](OAuth-Setup-Guide#2-microsoft-onedrive-setup-azure-portal-entra-id).
3. Tap **Start Browser Login (OAuth2)** and authorize on Microsoft's sign-in page.
4. **Automatic Drive Discovery**: After sign-in, UnifyCloud queries the Microsoft Graph API (`/v1.0/me/drive`) to automatically detect your `drive_id` and whether the drive is `personal` or `business`.
5. Tap **Connect Account**.

---

## 3. 📦 Dropbox

Supports individual Dropbox accounts and Dropbox Business folders, including **Shared with me**, **Cloud Trash** (individual file restoration), **In-App Cloud Links**, public share links, thumbnails, and QuickPeek.

### Connection Steps:
1. Select **Dropbox**.
2. Choose **Rclone (Fallback)** *(selected automatically while built-in UnifyCloud Dropbox credentials are marked "Coming soon")* or **Personal App Key** (see [OAuth 2.0 Setup Guide](OAuth-Setup-Guide#3-dropbox-setup-dropbox-developer-console)).
3. Tap **Start Browser Login (OAuth2)** and grant file read/write permissions.
4. Once the local loopback server captures your tokens, tap **Connect Account**.

---

## 4. 🌐 Nextcloud / WebDAV

Nextcloud, ownCloud, and any generic WebDAV-compliant server (such as Koofr, Box WebDAV, or cPanel WebDAV) connect seamlessly. Nextcloud and ownCloud instances also support **Shared with me** (OCS), **Cloud Trash**, **In-App Cloud Links**, public share links, and native thumbnail previews!

### Required Fields:
| Field | Example / Description |
|---|---|
| **Account Name / Alias** | `MyNextcloud` |
| **WebDAV / Nextcloud URL** | `https://cloud.mycompany.com/remote.php/dav/files/myuser/` |
| **Username** | Your Nextcloud username |
| **Password** | Your account password or **App Password** *(Recommended)* |

> [!IMPORTANT]
> **Nextcloud App Password Recommendation**:
> If your Nextcloud instance uses Two-Factor Authentication (2FA), create a dedicated App Password instead of using your main password:
> 1. In Nextcloud Web, go to **Personal Settings** ➔ **Security**.
> 2. Under **Devices & sessions**, enter `UnifyCloud` and click **Create new app password**.
> 3. Paste the generated token into the **Password** field in UnifyCloud.

---

## 5. 🖥️ SSH / SFTP

Connect directly to remote Linux servers, homelab machines, VPS instances, or NAS appliances over encrypted SSH/SFTP, complete with 64 KB EXIF header thumbnails and QuickPeek support.

### Required Fields:
| Field | Example / Description |
|---|---|
| **Account Name / Alias** | `HomeNAS` or `ProdServer` |
| **SFTP Host / Server** | `192.168.1.100`, `nas.local`, or `vps.example.com` (append `:port` if non-22) |
| **Username** | `root`, `ubuntu`, or `admin` |
| **Password** | Password for the remote SSH user |

---

## 6. 🪣 Amazon S3 & S3-Compatible (MinIO, Wasabi, Backblaze)

Supports AWS S3 as well as S3-compatible object storage platforms (**MinIO**, **Wasabi**, **Backblaze B2 S3 API**, **Cloudflare R2**, **Scaleway**, **DigitalOcean Spaces**), including 64 KB EXIF header thumbnails and QuickPeek.

### Required Fields:
| Field | Example / Description |
|---|---|
| **Account Name / Alias** | `BucketS3`, `BackblazeB2`, or `HomeMinIO` |
| **S3 Endpoint** | `https://s3.us-west-002.backblazeb2.com` or `http://192.168.1.50:9000` |
| **Access Key ID** | Access Key provided by AWS or your S3 provider |
| **Secret Access Key** | Secret Key provided by AWS or your S3 provider |

---

## 7. 💾 Local Disk & Auto-Discovered Device Disks

UnifyCloud treats both **automatically discovered physical disks** and **custom local folder mounts** as first-class storage alongside your cloud accounts, with host-aware icons (matching your phone, tablet, or desktop form factor).

### Auto-Discovered Device Disks (Zero Setup):
Without adding anything manually, UnifyCloud automatically detects mounted storage volumes on your device and displays them in the **Device Disks** section on **Home** (with a dedicated **Refresh Device Disks** button), in the **Explorer Disk Chooser**, in **Global Search**, and as **Sync & Backup** sources/destinations:

- **Linux**: Reads `/proc/mounts`, `/proc/self/mountinfo`, and sysfs attributes to identify internal drives, **SSD**, **HDD**, **USB** drives, and **SD Cards**, reporting real-time free and total disk capacity.
- **Windows**: Detects mounted drive letters (`C:\`, `D:\`, `E:\`, external USB drives, SD cards).
- **macOS**: Detects internal storage and mounted `/Volumes` drives.
- **Android**: Uses native `StorageManager` + `StatFs` to detect **Internal Storage**, **microSD cards**, and **USB OTG** drives.

#### Read-Only & System Partition Filtering:
- By default, UnifyCloud hides non-editable, read-only, and OS system partitions (e.g., `/boot`, snap mounts, read-only recovery volumes) so your dashboard stays clean.
- To browse or pull backups from read-only / system disks, enable **Show read-only & system disks** in **Settings ➔ Files & Exploration**. Read-only volumes display a **`Read-only`** badge and remain protected from write operations.

### Adding a Custom Local Disk Remote:
If you want a permanent named bookmark pointing to a specific local folder (or want to host a local Crypt Vault on a folder or USB drive):
1. Tap **Connect New Cloud** and choose **Local Disk**.
2. Tap one of the **Choose detected mount or custom folder** quick-select chips, or browse/enter any custom **Mount / Folder Path** (e.g., `/mnt/usb`, `D:\Backups`, or `/storage/emulated/0/Documents`).
3. Tap **Connect Account**.

> [!NOTE]
> On **Android 11+**, make sure **All files access** is granted so Android allows UnifyCloud to display files inside local and external storage volumes (not just empty directory names).

---

## 8. 🔒 End-to-End Encryption Vaults (Rclone Crypt)

**Crypt** creates a 100% zero-knowledge, client-side encrypted vault on top of **any** cloud account or local disk.

```mermaid
flowchart LR
    A["UnifyCloud Vault<br>Plaintext view inside app"] <==>|"Client-Side AES-256-CTR + Poly1305"| B["Go Crypt Engine<br>Encrypts content, file & folder names"]
    B <==> C["Underlying Remote<br>e.g. GoogleDrive:SecureVault or LocalDisk:Vault"]
```

### Why Use Crypt?
- **Zero-Knowledge Privacy**: Google, Microsoft, Dropbox, or your hosting provider only ever sees encrypted binary blobs—never your documents, photos, or filenames.
- **Encrypted File & Directory Names**: Real names (e.g., `tax_return_2026.pdf`) become randomized ciphertext on the server while appearing normally inside UnifyCloud (and remaining searchable locally via Global Search and viewable via QuickPeek with isolated zero-leak previews!).
- **100% Standard Rclone Crypt Compatibility**: Any vault created in UnifyCloud can be mounted or decrypted on any computer with the official Rclone CLI using the exact same master password and salt.

### How to Create an Encrypted Vault:
1. Open the **3-dots menu** on any existing cloud card on **Home** and tap **Create Encrypted Vault here...** *(pre-selects that remote automatically)*, OR tap **Connect New Cloud** ➔ **E2E Encryption (Crypt)**.
2. **Destination Cloud**: Choose the underlying remote hosting the encrypted blobs (e.g., `GoogleDrive`, `Nextcloud`, or `LocalDisk`).
3. **Destination Path or Folder**: Optional subfolder on the destination remote (e.g., `vault` or `secret_data`).
4. **Encryption Password (Master Password)**: Enter and confirm a strong master passphrase.
5. **Salt / Secondary Password (Optional, Recommended)**: Add a second secret passphrase to harden Scrypt key derivation.
6. **Encrypt file names & directory names**: Keep **Encrypt file names** (`standard`) and **Encrypt directory names** enabled for full metadata privacy (or choose `obfuscate` / `off` for filenames).
7. Tap **Connect Account**.

> [!CAUTION]
> **There is NO password recovery for Crypt vaults.** If you lose your master password and salt, nobody—including UnifyCloud or your cloud provider—can decrypt your files. Back them up safely in an offline password manager.

---

## ⚙️ Managing Existing Remotes & Dashboard Controls

On the **Home** dashboard:

- **Top AppBar Quick Actions**:
  - **Open cloud link**: Paste any Google Drive, OneDrive/SharePoint, Dropbox, or Nextcloud URL to resolve and open it directly inside UnifyCloud.
  - **Global Search**: Search across clouds, Shared with me, and Device Disks in parallel.
  - **Refresh**: Re-query all cloud quotas and Device Disks (quotas also auto-refresh after transfers and sync jobs complete).
  - **Settings**: Open the 7-section searchable Settings hub.
- **Storage Overview (Aggregated)**: Displays combined used/total capacity and available space across all connected cloud accounts in real time.
- **Pinned Favorites Card**: Instant one-tap access to pinned files and folders from any remote.
- **Compact Connected Clouds Grid**:
  - Each card displays used/total storage, free space, utilization bar, and an **`E2E`** badge for Crypt vaults (showing the underlying target remote).
  - Aligned quick-launch buttons open **Explore Files** (**Private**), **Shared with me** *(on Google Drive, OneDrive, Dropbox, Nextcloud)*, and **Trash** *(on Google Drive, Dropbox, Nextcloud)* directly.
  - Open the **3-dots menu** to **Create Encrypted Vault here...** *(on non-crypt remotes)* or **Disconnect** *(removes encrypted tokens from the OS Keychain and cleans up its pinned favorites without ever deleting files on the cloud server)*.
- **Device Disks Grid**: Displays all mounted physical/removable volumes with host-aware icons, hardware-type badges (`Internal`, `USB`, `SD Card`, `SSD`, `HDD`, `External`), free/total storage meters, a dedicated **Refresh Device Disks** button, and one-tap **Explore Files**.

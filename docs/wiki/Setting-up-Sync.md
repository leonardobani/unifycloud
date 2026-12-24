# Setting Up & Managing Synchronization 🔄

UnifyCloud includes a full-featured automated backup and synchronization engine powered by native Rclone primitives (`copy`, `sync`, and `bisync`). Unlike stock single-cloud apps that lock you into one rigid backup style, UnifyCloud lets you configure **one-way backups**, **1:1 mirrors**, **reverse cloud-to-device pulls**, and **true two-way bidirectional mirrors** between local folders and **any connected cloud account, AES-256 Crypt vault, or auto-discovered external Device Disk**.

---

## 💡 Overview: How UnifyCloud Sync Works

```mermaid
flowchart LR
    subgraph LocalDevice["Local Device"]
        A["Local Folder<br>Photos, Docs, Projects, Obsidian Vault"]
    end

    subgraph SyncEngine["UnifyCloud Sync Engine"]
        B["Periodic Scheduler<br>Checks due rules every 30s + Daily Set-Time"]
        C["SyncNotifier & Go Engine<br>copy / sync / bisync with Auto-Retries"]
        D["Background & Tray<br>Android Foreground Service / Desktop Tray Status / Notifications"]
    end

    subgraph Targets["Target Cloud, Vault, or Disk"]
        E["Cloud Remote (Drive, OneDrive, Dropbox, Nextcloud, S3, SFTP)<br>AES-256 Crypt Vault<br>USB / SSD / SD Card Device Disk"]
    end

    A <--> B
    B --> C
    D --> C
    C <-->|"Local → Remote · Remote → Local · Two-Way Mirror"| E
```

- **Encrypted Rule Persistence**: Sync rules are stored securely in OS-encrypted storage (`flutter_secure_storage`).
- **Eager Startup & Autonomous Scheduler**: `SyncNotifier` starts automatically at app launch (even before you open the Sync tab) and checks every 30 seconds for rules that are due based on their interval or **Daily at a set time** clock schedule.
- **Startup Crash Self-Healing**: If the app closed unexpectedly while a sync was running, UnifyCloud detects the interrupted job at launch—either seamlessly re-attaching if the native worker is still running, or cleanly marking the rule as interrupted so you can resume with one tap.
- **Background Protection & Live Notifications**: Android Foreground Service keeps syncs alive when the screen turns off, while cross-platform local notifications and the **Desktop System Tray** report real-time progress, speed, and completion or error summaries.

---

## ⚖️ Sync Directions & Modes: Backup, Mirror, Reverse & Two-Way

UnifyCloud separates **Direction** from **Mode** so you can match the exact safety model your workflow requires:

| Direction | Mode | Engine Command | Behavior | Best For |
|---|---|---|---|---|
| **Local → Remote** | **Incremental Backup** | `copy` | Uploads new and modified files from your device to the cloud or external disk. **Files deleted locally are NEVER deleted at the destination.** | Camera roll photos, phone documents, receipts, long-term archives, and ransomware-safe backups (free up local space safely!). |
| **Local → Remote** | **Mirror Synchronization** | `sync` | Makes the remote destination an **exact 1:1 duplicate** of your local folder. **Files deleted locally WILL BE DELETED remotely.** | Active working folders, shared workspaces, and backups where local cleanups should mirror remotely. |
| **Remote → Local** | **Incremental Pull** | `copy` | Downloads new and modified files from the cloud or external disk into your local folder **without deleting existing local files**. | Pulling shared team assets, cloud media, or importing from a read-only SD card / USB drive onto your computer or phone. |
| **Remote → Local** | **Reverse Mirror** | `sync` | Makes your local folder an **exact 1:1 duplicate** of the remote folder. **Files removed remotely WILL BE DELETED locally.** | Keeping an offline local replica of a remote folder or read-only backup disk strictly up to date. |
| **Two-Way Mirror** | **Two-Way Mirror** | `bisync` | **True bidirectional synchronization.** Edits, new files, and deletions propagate in **both directions** between your device and the cloud or disk. | Syncing notes (e.g., Obsidian / Markdown vaults), cross-device work folders, and multi-device personal folders across phone, Linux, Windows, and macOS. |

> [!WARNING]
> **Mirror Synchronization (`sync`) deletes files on the destination** that do not exist on the source (remotely for `Local → Remote`, locally for `Remote → Local`). If you want historical copies preserved even after deleting them on the source side, **always select Incremental Backup (`copy`)**.

---

## 🔁 How Two-Way Mirror (`bisync`) Works

UnifyCloud embeds Rclone's native `bisync` engine with safety-first defaults:

1. **Safe First-Run Merge**: On the very first execution (before prior state listings exist), UnifyCloud automatically performs an initial resync with `PreferNewer` conflict handling—merging both folders safely **without deleting existing files on either side**.
2. **Ongoing Bidirectional Mirroring**: On subsequent runs, UnifyCloud tracks changes on both paths (`size,modtime` comparison with `Resilient` & `Recover` enabled and automatic retries) so additions, edits, and deletions mirror cleanly in both directions.
3. **Automatic Conflict Preservation**: If the exact same file is edited on both your local device and the cloud/disk between syncs, UnifyCloud keeps the **newer version** in place and saves the older copy as a **numbered conflict file** so zero work is ever silently overwritten.
4. **Private Bisync Metadata**: Tracking listings are isolated in a private `0700` work directory inside the app's support/cache directory.

---

## 💾 Syncing with Clouds, Crypt Vaults & Device Disks

Every sync rule can target not only your configured cloud accounts, but also **auto-discovered Device Disks** (USB flash drives, SD cards, external SSDs/HDDs):

- **Cloud Accounts**: Google Drive, Microsoft OneDrive, Dropbox, Nextcloud/WebDAV, SSH/SFTP, Amazon S3 / MinIO / Wasabi / R2 / B2, or custom Local Disk remotes.
- **Zero-Knowledge Encrypted Backups**: Point any sync rule to an **AES-256 Crypt Vault** (e.g., `EncryptedVault:MyDocs`) to automatically encrypt files, filenames, and folder names client-side before upload.
- **External Device Disks (USB / SD / SSD / HDD)**:
  - Writable Device Disks appear directly in the **Cloud / Device Disk** selector for all 3 directions.
  - **Read-only Device Disks** are automatically permitted when **Remote → Local** is selected (ideal for pulling photos from a write-protected SD card or read-only archive drive), while protected from write attempts in `Local → Remote` or `Two-Way Mirror`.
  - **Offline / Unplugged Safety**: If a removable USB or SD drive is unplugged when a rule runs, UnifyCloud safely aborts and reports *"Destination disk is not connected or mounted"* until the disk is reconnected.

---

## ⏱️ Schedule Frequencies & Daily Set-Time

UnifyCloud offers **8 scheduling options** for every rule:

| Frequency | Trigger Behavior | Typical Use Case |
|---|---|---|
| **Manual (On Demand)** | Runs only when you tap **Sync Now** or **Sync All** | Battery-conservative archival, large video projects, metered connections. |
| **Every 15 minutes** | Runs every `15 minutes` | High-frequency active note/code folders (great with Two-Way Mirror). |
| **Every 30 minutes** | Runs every `30 minutes` | Standard day-to-day document workflows. |
| **Every hour** | Runs every `1 hour` | Balanced periodic sync for work documents and projects. |
| **Every 6 hours** | Runs every `6 hours` | Periodic daytime snapshots. |
| **Every 12 hours** | Runs every `12 hours` | Morning and evening backups. |
| **Every day (24 hours)** | Runs 24 hours after the previous sync | Daily photo roll and general archival. |
| **Daily at a set time** | Runs once per day at your chosen **24-hour clock time** (e.g., `22:00` or `03:30`) | Predictable overnight backups when devices are plugged in and idle on Wi-Fi. |

---

## 🚀 How to Create a Sync Rule (Step-by-Step)

### Step 1: Open the Sync & Backup Screen
- On **Desktop / Tablet**: Click **Sync** in the left navigation sidebar.
- On **Mobile**: Tap the **Sync** tab in the bottom navigation bar.

### Step 2: Launch the Full-Screen Rule Form
- Tap **New Rule** (Floating Action Button or `+` button in the AppBar) to open the full-screen rule editor.
- *(Android 11+)*: If **All files access** has not yet been granted, an inline banner lets you grant it directly from the form.

### Step 3: Configure Your Rule
1. **Sync Direction**: Choose one of the three direction cards:
   - **Local → Remote**
   - **Remote → Local**
   - **Two-Way Mirror**
2. **Sync Mode**:
   - For one-way rules (`Local → Remote` or `Remote → Local`), choose between **Incremental Backup (`copy`)** and **Mirror Synchronization (`sync`)**.
   - For **Two-Way Mirror**, the engine automatically configures `bisync` and displays the safe first-run merge & conflict summary.
3. **Rule Name (Optional)**:
   - Give your rule a clear label (e.g., `Camera Roll to Nextcloud`, `Obsidian Two-Way Mirror`, `Laptop Docs to USB SSD`). If left blank when choosing a folder, UnifyCloud auto-generates a name and default remote path (`Backup/<folder>`).
4. **Local Folder**:
   - Tap the folder icon to browse with your native OS directory picker (or type the path directly).
   - For `Remote → Local` and `Two-Way Mirror`, if the local folder doesn't exist yet, UnifyCloud creates it automatically on first run.
5. **Cloud / Device Disk**:
   - Pick any connected cloud account, Crypt vault, or mounted Device Disk from the dropdown.
6. **Remote Folder Path**:
   - Enter the folder path on the cloud or disk (e.g., `Backups/Photos` or `Notes/Obsidian`). For `Remote → Local`, leave empty to pull from the remote root. Missing remote folders are created automatically.
7. **Sync Frequency**:
   - Select one of the 8 schedules. When **Daily at a set time** is selected, tap the **Scheduled time of day** tile to choose your exact `HH:mm` clock time.
8. **Activate Rule Immediately**:
   - Toggle ON to enable scheduled execution right away, or leave OFF to keep the rule manual-only.

### Step 4: Save & Run
- Tap **Save Rule** (or **Update Rule** when editing). Your rule card immediately appears on the **Sync & Backup** dashboard.

---

## 📊 Monitoring Status, Tray Integration & Self-Healing

Each sync rule appears as an interactive status card, with a **Sync All** action in the top AppBar to trigger all configured rules sequentially:

### Rule Status Indicators & Live Telemetry:
- **⚪ Pending (Idle)**: Waiting for its next scheduled run or manual trigger.
- **🔵 In Progress**: Displays a live progress bar, percentage, transfer speed, and file counter (`done/total files` or `Scanning files...`), plus a **Cancel** button to abort cleanly at any time.
- **🟢 Completed**: Shows the exact timestamp of the last clean synchronization, and **automatically refreshes open File Explorer panes and Home storage quotas** so newly synced files and updated capacities appear immediately.
- **🔴 Failed**: Displays the diagnostic error directly on the card (such as disconnected USB drive, expired OAuth session, or missing local folder).

### Desktop Tray & Cross-Platform Notifications:
- **Desktop System Tray**: While sync rules run in the background on Linux, Windows, or macOS, the System Tray tooltip and context menu display live sync progress (active rule name, percentage, and speed)—even alongside active manual file transfers!
- **Persistent Notifications**: Under **Settings ➔ Notifications**, toggle **Sync & backup notifications** for ongoing progress & completion summaries, and **Error & bug report alerts** for immediate failure or expired OAuth sign-in alerts.

### Quick Actions:
- **Sync All**: Runs all rules on demand from the AppBar.
- **Sync Now / Cancel**: Start an immediate run or gracefully cancel an active sync.
- **Enable / Disable Switch**: Pause scheduled execution without losing the rule's configuration.
- **Edit / Delete (3-Dots Menu)**: Re-open any rule in the full-screen editor or delete it (cancelling any active job first).

---

## 🛡️ Best Practices & Safety Tips

1. **Test Mirror Rules Carefully**: Before enabling scheduled `sync` (mirror) on an important folder, double-check both direction (`Local → Remote` vs `Remote → Local`) and folder paths so you never mirror an empty folder over populated files.
2. **Avoid Circular or Overlapping Rules**: Do not point two separate rules at overlapping/nested local and remote directories in conflicting directions.
3. **Wrap Sensitive Cloud Backups in Crypt**: For tax documents, ID scans, or private keys backed up to public clouds (Google Drive, OneDrive, Dropbox), target a **Crypt Vault** so data is encrypted with AES-256 before leaving your device.
4. **Keep External Disks Mounted**: Removable USB/SD drives must be plugged in and mounted when a rule runs; UnifyCloud safely skips and alerts if a disk is offline.
5. **Android Battery Optimization**: Set UnifyCloud's battery usage to **Unrestricted** in Android settings so Doze mode does not interrupt scheduled or long-running background syncs.

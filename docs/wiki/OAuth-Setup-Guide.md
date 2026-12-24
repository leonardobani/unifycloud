# OAuth 2.0 Client ID & Secret Setup Guide 🔑

*(For End Users and Developers of UnifyCloud)*

This guide provides step-by-step instructions on creating, registering, and configuring your own custom **OAuth2 Client ID** and **Client Secret** directly in the developer consoles of **Google Cloud**, **Microsoft Azure (Entra ID)**, and **Dropbox**.

---

## 🎯 Why Use a Personal Client ID & Secret?

When connecting to public cloud services:

1. **Dedicated Bandwidth & Dedicated API Quotas (No Throttling)**:
   Cloud providers enforce strict per-application API rate limits. If thousands of users share a single generic public Client ID, you may encounter `429 Too Many Requests` errors or transfer slowdowns. Using your own Client ID gives your account **100% of the allocated API quota**.
2. **Immunity from Third-Party Revocation**:
   You do not rely on the status, shared quotas, or maintenance cycles of external public keys.
3. **Bypass Corporate & University Restrictions**:
   Many organizations and universities block generic third-party OAuth IDs (like Rclone's historical keys) in their Microsoft Entra or Google Workspace policies. Registering your own application ID lets you approve and connect your account cleanly.
4. **Total Privacy**:
   The OAuth consent agreement is established directly and exclusively between your personal account and your private developer console project.

---

## 🏛️ The 3-Tier Authentication Model in UnifyCloud

When adding an OAuth-based cloud remote in UnifyCloud's **Connect New Cloud** screen, you can choose between 3 modes (all secured using **PKCE S256**, random `state` tokens, and an ephemeral `127.0.0.1` local loopback callback):

```mermaid
flowchart TD
    A["Open Connect New Cloud Screen"] --> B{"Select Auth Mode"}
    B -->|"1. UnifyCloud Official"| C["Built-In UnifyCloud Credentials<br>Active for Google Drive (OneDrive & Dropbox coming soon)"]
    B -->|"2. Rclone Built-in"| D["Rclone Fallback Keys<br>Auto-selected when Official keys are unavailable"]
    B -->|"3. Personal Client ID"| E["Your Custom Client ID & Secret<br>100% dedicated API quota, no throttling"]
```

1. **UnifyCloud (Official / Recommended)**: Uses UnifyCloud's built-in OAuth2 credentials—available out of the box for **Google Drive** (including reproducible F-Droid and Flathub builds). For **Microsoft OneDrive** and **Dropbox**, this tier is marked **Coming soon** unless supplied at build time via `--dart-define`, and UnifyCloud automatically falls back to **Rclone**.
2. **Rclone (Fallback)**: Historical public Rclone keys provided as an immediate zero-config fallback (shared across all Rclone users and therefore more prone to rate limiting).
3. **Personal Client ID (Advanced)**: Lets you paste your own Client ID and Client Secret created via this guide for 100% dedicated API quotas across Google Drive, OneDrive, or Dropbox.

---

## 1. 📁 Google Drive Setup (Google Cloud Console)

### Prerequisites
- A Google account (Personal `@gmail.com` or Google Workspace).

---

### Step-by-Step Instructions

#### Step 1: Open Google Cloud Console
1. Navigate to [https://console.cloud.google.com/](https://console.cloud.google.com/) and sign in with your Google account.

#### Step 2: Create a New Project
1. Click the **Project Selector** dropdown in the top navigation bar.
2. Click **New Project** in the upper-right corner of the modal.
3. Enter a project name (e.g., `UnifyCloud Personal`) and click **Create**.
4. Make sure your newly created project is selected in the top bar.

#### Step 3: Enable the Google Drive API
1. In the left navigation menu, go to **APIs & Services** ➔ **Library**.
2. Search for `Google Drive API`.
3. Click on **Google Drive API** and click **Enable**.

#### Step 4: Configure the OAuth Consent Screen
1. In the left menu, select **APIs & Services** ➔ **OAuth consent screen**.
2. Select **External** as the *User Type* and click **Create**.
3. Fill in the required fields:
   - **App name**: `UnifyCloud Personal`
   - **User support email**: Select your email address.
   - **Developer contact information**: Enter your email address.
4. Click **Save and Continue**.
5. **Scopes Configuration**:
   - Click **Add or Remove Scopes**.
   - Filter for `drive` and select `https://www.googleapis.com/auth/drive` *(See, edit, create, and delete all of your Google Drive files)*.
   - Click **Update**, then **Save and Continue**.
6. **Test Users Configuration**:
   - While in "Testing" mode, Google requires you to whitelist accounts allowed to sign in.
   - Click **+ Add Users**, enter your Gmail address (and any family/team accounts using this project), and click **Save and Continue**.
7. Click **Back to Dashboard**.

#### Step 5: Create the Desktop OAuth Client ID
1. In the left menu, click **APIs & Services** ➔ **Credentials**.
2. Click **+ Create Credentials** ➔ **OAuth client ID**.
3. Under *Application type*, select **Desktop app**.
4. Name it `UnifyCloud Desktop Client` and click **Create**.

#### Step 6: Retrieve Your Keys
Copy both values from the confirmation modal:
- **Client ID** (ends with `.apps.googleusercontent.com`)
- **Client Secret**

#### Step 7: Connect in UnifyCloud
1. In UnifyCloud, tap **Connect New Cloud** ➔ **Google Drive**.
2. Select **Personal Client ID** as the authentication mode.
3. Paste your **Personal Google Client ID** and **Client Secret**.
4. Tap **Start Browser Login (OAuth2)**.
5. In the browser window:
   - Google will show *"Google hasn't verified this app"*.
   - Click **Advanced** (bottom left) ➔ **Go to UnifyCloud Personal (unsafe)** ➔ **Continue**.
6. The browser redirects to `http://127.0.0.1:53682/` with a confirmation screen. Return to UnifyCloud and tap **Connect Account**.

---

## 2. 🏢 Microsoft OneDrive Setup (Azure Portal / Entra ID)

### Prerequisites
- A Microsoft account (Personal `@outlook.com`, `@hotmail.com`, or an organization / university Microsoft 365 account).

---

### Step-by-Step Instructions

#### Step 1: Open Azure Portal App Registrations
1. Navigate to [https://portal.azure.com/](https://portal.azure.com/) and sign in.
2. Search for `App registrations` in the top search bar and open it.
3. Click **+ New registration**.

#### Step 2: Register the Application
1. **Name**: Enter `UnifyCloud Personal`.
2. **Supported account types**: Select the **third option**:
   > **Accounts in any organizational directory (Any Microsoft Entra ID tenant - Multitenant) and personal Microsoft accounts (e.g. Skype, Xbox)**
   *(Supports both work/school Microsoft 365 accounts and personal Outlook accounts.)*
3. **Redirect URI**:
   - Select platform: **Web** (or **Mobile and desktop applications**).
   - Enter the URI:
     ```
     http://localhost:53682/
     ```
4. Click **Register**.

#### Step 3: Copy the Application (Client) ID
On the app's **Overview** page, copy the **Application (client) ID** (GUID format `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`).

#### Step 4: Create a Client Secret
1. Go to **Certificates & secrets** ➔ **Client secrets** ➔ **+ New client secret**.
2. Add a description (e.g., `UnifyCloud App Secret`), pick an expiration period (e.g., 24 months), and click **Add**.
3. **CRITICAL**: Immediately copy the **Value** column (NOT the Secret ID)—Microsoft masks it permanently once you leave the page.

#### Step 5: Configure Microsoft Graph API Permissions
1. Go to **API permissions** ➔ **+ Add a permission** ➔ **Microsoft Graph** ➔ **Delegated permissions**.
2. Search and check:
   - `Files.Read`
   - `Files.ReadWrite`
   - `Files.Read.All`
   - `Files.ReadWrite.All`
   - `Sites.Read.All`
   - `offline_access` *(Required for automatic token refresh without re-login)*
3. Click **Add permissions**.

#### Step 6: Connect in UnifyCloud
1. In UnifyCloud, tap **Connect New Cloud** ➔ **Microsoft OneDrive** ➔ **Personal Client ID**.
2. Paste your **Application (Client) ID** and **Client Secret Value**.
3. Tap **Start Browser Login (OAuth2)**, authorize your account, and tap **Connect Account**. UnifyCloud automatically discovers your OneDrive `drive_id` and drive type (`personal` or `business`).

---

## 3. 📦 Dropbox Setup (Dropbox Developer Console)

### Prerequisites
- A personal or business Dropbox account.

---

### Step-by-Step Instructions

#### Step 1: Open the Dropbox App Console
1. Navigate to [https://www.dropbox.com/developers/apps](https://www.dropbox.com/developers/apps) and sign in.
2. Click **Create app**.

#### Step 2: Configure the App
1. **Choose an API**: Select **Scoped access**.
2. **Choose the type of access**: Select **Full Dropbox** (access all folders) or **App folder** (sandboxed to `Apps/UnifyCloud`).
3. **Name your app**: Enter a globally unique name (e.g., `unifycloud-yourname-sync`) and click **Create app**.

#### Step 3: Configure Scoped Permissions
1. Open the **Permissions** tab and check:
   - `files.metadata.write`
   - `files.metadata.read`
   - `files.content.write`
   - `files.content.read`
   - `sharing.read` *(Recommended so Shared with me & shared link resolution work cleanly)*
2. Click **Submit** at the bottom of the page.

#### Step 4: Add the Redirect URI
1. Open the **Settings** tab and scroll to **OAuth 2 ➔ Redirect URIs**.
2. Add:
   ```
   http://localhost:53682/
   ```
3. Click **Add**.

#### Step 5: Copy App Key and App Secret
In the **Settings** tab, copy:
- **App key** *(your Client ID)*
- **App secret** *(click Show and copy)*

#### Step 6: Connect in UnifyCloud
1. In UnifyCloud, tap **Connect New Cloud** ➔ **Dropbox** ➔ **Personal Client ID**.
2. Paste your **App Key** and **App Secret**.
3. Tap **Start Browser Login (OAuth2)**, complete sign-in, and tap **Connect Account**.

---

## 🚀 Developer Guide: Overriding Official Keys at Build Time

UnifyCloud ships with its built-in official Google Drive Desktop OAuth2 credentials out of the box (including reproducible **F-Droid** and **Flathub** builds). If you are building custom binaries or maintaining a fork, you can inject or override official OAuth credentials for Google Drive, OneDrive, and Dropbox at compile time using Flutter's `--dart-define` flags without editing source files:

```bash
flutter build apk --release \
  --dart-define=UC_DRIVE_CLIENT_ID="your-google-client-id.apps.googleusercontent.com" \
  --dart-define=UC_DRIVE_CLIENT_SECRET="your-google-client-secret" \
  --dart-define=UC_ONEDRIVE_CLIENT_ID="your-onedrive-client-id" \
  --dart-define=UC_ONEDRIVE_CLIENT_SECRET="your-onedrive-client-secret" \
  --dart-define=UC_DROPBOX_CLIENT_ID="your-dropbox-app-key" \
  --dart-define=UC_DROPBOX_CLIENT_SECRET="your-dropbox-app-secret"
```

Once provided at build time, those credentials automatically unlock and power the **UnifyCloud (Official)** tier for each configured provider.

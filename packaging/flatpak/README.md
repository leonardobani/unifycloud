# UnifyCloud Flatpak Packaging

Questa cartella contiene tutti i file necessari per pacchettizzare, distribuire e installare **UnifyCloud** in formato **Flatpak** per qualsiasi distribuzione Linux (Fedora, Ubuntu, Arch, openSUSE, Debian, SteamOS, Bazzite, ecc.).

---

## 1. File Inclusi

- [`dev.leonardobani.unifycloud.yml`](./dev.leonardobani.unifycloud.yml): Manifest per `flatpak-builder` con configurazione runtime `org.freedesktop.Platform 26.08`.
- [`dev.leonardobani.unifycloud.desktop`](./dev.leonardobani.unifycloud.desktop): File desktop entry conforme agli standard freedesktop (con categorie, mime types e scorciatoia nel launcher di sistema).
- [`dev.leonardobani.unifycloud.metainfo.xml`](./dev.leonardobani.unifycloud.metainfo.xml): Metadati AppStream per la visualizzazione su GNOME Software, KDE Discover e Flathub.
- [`dev.leonardobani.unifycloud.png`](./dev.leonardobani.unifycloud.png): Icona dell'applicazione a 512x512 px.
- [`build_flatpak.sh`](./build_flatpak.sh): Script di automazione per compilare il core Go, compilare la release Flutter Linux ed eseguire il packaging.

---

## 2. Permessi della Sandbox Flatpak (`finish-args`)

UnifyCloud è configurato con i permessi minimi indispensabili per operare come gestore file e client di backup cloud:

| Permesso | Scopo |
|---|---|
| `--share=network` | Necessario per la connessione alle API dei cloud provider (Google Drive, OneDrive, Dropbox, SFTP, WebDAV, S3) |
| `--share=ipc`, `--socket=wayland`, `--socket=fallback-x11` | Rendering grafico nativo su display server Wayland e X11 |
| `--socket=pulseaudio` | Riproduzione audio per il player integrato **Video QuickPeek** |
| `--device=dri` | Accelerazione grafica hardware GPU (OpenGL / Vulkan) |
| `--filesystem=home`, `--filesystem=/run/media` | Accesso alla cartella home e ai dischi rimovibili per esplorare, scaricare e sincronizzare cartelle (es. Foto, Documenti, USB/SD) |
| `--talk-name=org.freedesktop.secrets` | Cifratura e persistenza sicura dei token cloud tramite Secret Service / Keyring |
| `--talk-name=org.freedesktop.Notifications` | Notifiche desktop native per trasferimenti, sync ed errori |
| `--talk-name=org.kde.StatusNotifierWatcher` & `--own-name=org.kde.StatusNotifierItem-2-1/2` | Integrazione icona System Tray (SNI) nella sandbox Flatpak |
| Portali XDG automatici (`FileChooser`, `OpenURI`, `Background`) | Selezione file/cartelle, apertura con app dell'host e **Avvio automatico (Autostart)** tramite XDG Background Portal |

---

## 3. Come Compilare e Installare il Flatpak

### Prerequisiti sull'Host
Installa `flatpak` e `flatpak-builder`:
```bash
# Fedora / RHEL / Bazzite / Atomic Desktop:
sudo dnf install -y flatpak flatpak-builder

# Ubuntu / Debian / Pop!_OS:
sudo apt install -y flatpak flatpak-builder

# Arch Linux:
sudo pacman -S flatpak flatpak-builder
```

Installa il runtime e SDK di Freedesktop (versione 26.08):
```bash
flatpak install flathub org.freedesktop.Platform//26.08 org.freedesktop.Sdk//26.08
```

---

### Procedura Rapida di Compilazione (1 Comando)

Dalla root del progetto:
```bash
# 1. Compila la release Linux e la libreria CGO
flutter build linux --release

# 2. Compila e installa l'app come Flatpak per il tuo utente locale:
cd packaging/flatpak
flatpak-builder --user --install --force-clean build-dir dev.leonardobani.unifycloud.yml
```

---

### Esecuzione dell'App Flatpak

Una volta installata, UnifyCloud compare automaticamente nel menu delle applicazioni del desktop (GNOME, KDE, Cinnamon, ecc.), oppure può essere avviata da terminale:
```bash
flatpak run dev.leonardobani.unifycloud
```

---

### Creazione di un Pacchetto Standalone `.flatpak`

Per distribuire un singolo file `.flatpak` installabile su qualsiasi PC senza ricompilare:
```bash
cd packaging/flatpak

# Costruisci il repository locale
flatpak-builder --force-clean build-dir dev.leonardobani.unifycloud.yml --repo=repo

# Esporta il bundle .flatpak
flatpak build-bundle repo unifycloud.flatpak dev.leonardobani.unifycloud
```

Il file risultante `unifycloud.flatpak` può essere installato su qualsiasi sistema con un semplice doppio clic o da terminale:
```bash
flatpak install unifycloud.flatpak
```


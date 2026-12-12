# Le-Gladys Bootable ISO Builder

Build a **bootable UEFI + BIOS appliance installer** that automatically installs Linux, Docker, and [Le-Gladys](https://github.com/BeatSkip/Le-Gladys) (Mistral edition) with zero manual clicks.

## Choose your flavor (speed vs. offline)

| Flavor | Download size | Best for | Build script |
| --- | --- | --- | --- |
| **Mini Netboot ISO (Debian 12)** *(default in CI)* | **~63 MB** (~3 sec download!) | Fast download from GitHub, boots on any USB stick or VM (UEFI + BIOS), fetches packages from your nearest Debian mirror | `./scripts/build-mini-iso.sh` |
| **Ventoy Ubuntu 24.04 Auto-Install Kit** | **~10 KB** | Ubuntu 24.04 on a USB stick with **zero 3.9 GB GitHub download** — pair with the official Ubuntu 24.04 ISO downloaded from your fastest local mirror or torrent | `./scripts/build-ventoy-kit.sh` |
| **Full Offline Ubuntu 24.04 Live Server ISO** | **~3.9 GB** | Single self-contained Ubuntu 24.04 `.iso` (use GitHub Releases, not Actions Artifacts, for fast CDN downloads + resume) | `./scripts/build-iso.sh` |

All three flavors run the exact same Le-Gladys first-boot installer (`templates/bootstrap/firstboot.sh`), set up `sudo gladys-update`, enable Avahi mDNS (`http://le-gladys.local`), and display the live LAN URL on console `tty1`.

> **Warning:** The default boot option erases the machine's primary/largest disk automatically after the 5-second boot countdown. Pick the **Interactive** entry in the boot menu if you want to partition manually.

---

## Quick start

### Option 1 — Download from GitHub Releases (fastest, zero local tools)

1. Go to **Actions → Build Bootable Le-Gladys ISO → Run workflow**.
2. Pick a flavor:
   - **`mini-debian`** (**~63 MB**, default — downloads in seconds!)
   - **`ventoy-ubuntu-kit`** (**~10 KB** — drop onto a Ventoy USB next to the official Ubuntu 24.04 ISO)
   - **`ubuntu-24.04`** (**~3.9 GB** — full Ubuntu ISO)
3. Keep **`publish_release`** checked (default): GitHub Releases serves the raw `.iso` from Fastly CDN with full speed and resume support (much faster than GitHub Actions Artifact `.zip` downloads).

### Option 2 — Ventoy Ubuntu 24.04 USB (zero 3.9 GB GitHub download, works right on Windows)

1. Format a USB stick with [Ventoy](https://www.ventoy.net/).
2. Download the official Ubuntu 24.04 Live Server ISO from your fastest mirror (or official `.torrent`) at [releases.ubuntu.com/24.04](https://releases.ubuntu.com/24.04/) and copy it to the root of the Ventoy USB.
3. Generate the ~10 KB `ventoy/` folder locally (works in Git Bash on Windows, Linux, or macOS — no Docker/WSL needed):
   ```bash
   cp config.env.example config.env   # optional: set password / SSH key / timezone
   bash ./scripts/build-ventoy-kit.sh
   ```
4. Copy `dist/ventoy-kit/ventoy/` to the root of the Ventoy USB stick (next to the Ubuntu ISO) and boot!

### Option 3 — Build an ISO locally

```bash
cp config.env.example config.env   # customize password / SSH key / timezone
```

- **Linux / WSL2:**
  ```bash
  sudo apt-get install -y xorriso openssl cpio gzip curl
  ./scripts/build-mini-iso.sh      # ~63 MB Debian 12 netboot ISO
  # or:
  ./scripts/build-iso.sh           # ~3.9 GB Ubuntu 24.04 offline ISO
  ```
- **Windows (PowerShell + Docker Desktop):**
  ```powershell
  .\build-iso.ps1
  ```

---

## Flashing & booting

- **USB stick (Windows):** [Rufus](https://rufus.ie/) (DD Image mode recommended), [BalenaEtcher](https://etcher.balena.io/), or [Ventoy](https://www.ventoy.net/).
- **USB stick (Linux/macOS):**
  ```bash
  sudo dd if=dist/le-gladys-mini-debian12-amd64.iso of=/dev/sdX bs=4M status=progress conv=fsync
  ```
- **VM (Proxmox / VirtualBox / VMware / KVM / Hyper-V):**
  - Give the VM **2+ vCPU**, **4 GB RAM** (for the first-boot Docker build; 1–2 GB after), **32 GB disk**, and **bridged networking** (so Gladys can discover LAN smart-home devices).
  - Attach the `.iso` as CD/DVD and boot.

## After first boot

1. Open `http://<ip>` or `http://le-gladys.local` in your browser and create your admin account.
2. Go to **Integrations → Mistral AI** and add your Mistral API key (enables chat, Voxtral STT/TTS, realtime voice agents, web search, house document library, and electricity bill OCR).
3. Change the default `gladys` user password (`passwd`) if you left the example password in `config.env`.
4. To update Le-Gladys later:
   ```bash
   sudo gladys-update
   ```

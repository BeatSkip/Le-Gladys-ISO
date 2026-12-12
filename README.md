# Le-Gladys Bootable Ubuntu 24.04 LTS ISO Builder

Build a **single bootable Ubuntu 24.04 LTS Server ISO** (UEFI + BIOS hybrid) that automatically installs Ubuntu, Docker, and [Le-Gladys](https://github.com/BeatSkip/Le-Gladys) (Mistral edition) with zero manual clicks.

Flash the resulting `.iso` to a USB drive (Rufus, BalenaEtcher, Ventoy, or `dd`) or attach it to any VM (Proxmox, KVM/libvirt, VirtualBox, VMware, Hyper-V), boot, and wait for the console banner to show your LAN URL (`http://<ip>` or `http://le-gladys.local`).

## How it works

1. **Upstream Ubuntu 24.04 LTS Live Server ISO** is downloaded from `releases.ubuntu.com` and verified against Canonical's official `SHA256SUMS` (cached in `cache/` so subsequent rebuilds take ~15 seconds).
2. **`xorriso -boot_image any replay`** remasters the ISO in-place, preserving Ubuntu's exact UEFI + BIOS + GPT/hybrid-MBR boot sectors while injecting:
   - `/boot/grub/grub.cfg` — 5-second boot menu defaulting to unattended install (`Install Le-Gladys (Unattended — erases primary disk)`), plus an interactive fallback entry.
   - `/nocloud/user-data` & `/nocloud/meta-data` — Ubuntu Subiquity `autoinstall` configuration (DHCP on Ethernet, LVM on largest disk, OpenSSH, Avahi mDNS, BlueZ/D-Bus, QEMU guest agent).
   - `/le-gladys-bootstrap/` — first-boot systemd units copied into `/opt/le-gladys-bootstrap/` during `late-commands`.
3. **On first boot after installation**, `le-gladys-firstboot.service`:
   - Waits for network connectivity and streams progress to `/dev/tty1` and `/var/log/le-gladys-install.log`.
   - Installs Docker CE + Compose and runs Le-Gladys (either built from `GLADYS_REPO_URL` / `GLADYS_REPO_REF` via `deploy/vm/install.sh`, or pulled in ~30 seconds if `GLADYS_IMAGE` is set).
   - Installs `sudo gladys-update` for one-command updates.
   - Updates `/etc/issue` on tty1 so the screen displays `http://<ip>` and `http://le-gladys.local`.

> **Warning:** The default boot option erases the machine's largest disk automatically after the 5-second GRUB countdown. To choose a disk manually, select **Install Ubuntu Server (Interactive)** in the GRUB menu.

---

## Quick start

### 1. Customize your build (optional)

```bash
cp config.env.example config.env
```

Edit `config.env` to set your own `PASSWORD`, `SSH_AUTHORIZED_KEY`, `TIMEZONE`, `KEYBOARD_LAYOUT`, `GLADYS_REPO_REF`, or `INSTALL_TAILSCALE=true`. (`config.env` is gitignored so credentials never get committed.)

### 2. Build the ISO

**On Windows (PowerShell + Docker Desktop):**

```powershell
.\build-iso.ps1
```

**On Linux / WSL2:**

```bash
sudo apt-get install -y xorriso openssl python3 python3-yaml curl
./scripts/build-iso.sh
```

**In GitHub Actions (zero local setup):**

Push this folder as its own GitHub repository and either:
- Run **Actions → Build Bootable Le-Gladys Ubuntu ISO → Run workflow** to download the ISO artifact, or
- Push a tag (`git tag v1.0.0 && git push --tags`) to automatically publish a GitHub Release with the `.iso` and `.sha256` attached.

Output lands in `dist/le-gladys-ubuntu-24.04-amd64.iso` (+ `.sha256`).

---

## Flashing & booting

- **USB stick (Windows):** [Rufus](https://rufus.ie/) (DD Image mode recommended) or [BalenaEtcher](https://etcher.balena.io/) or [Ventoy](https://www.ventoy.net/).
- **USB stick (Linux/macOS):**
  ```bash
  sudo dd if=dist/le-gladys-ubuntu-24.04-amd64.iso of=/dev/sdX bs=4M status=progress conv=fsync
  ```
- **VM (Proxmox / VirtualBox / VMware / KVM / Hyper-V):**
  - Give the VM **2+ vCPU**, **4 GB RAM** (for the first-boot Docker build; 1–2 GB after), **32 GB disk**, and **bridged networking** (so Gladys can discover LAN smart-home devices).
  - Attach `dist/le-gladys-ubuntu-24.04-amd64.iso` as CD/DVD and boot.

## After first boot

1. Open `http://<ip>` or `http://le-gladys.local` in your browser and create your admin account.
2. Go to **Integrations → Mistral AI** and add your Mistral API key (enables chat, Voxtral STT/TTS, realtime voice agents, web search, house document library, and electricity bill OCR).
3. Change the default `gladys` user password (`passwd`) if you left the example password in `config.env`.
4. To update Le-Gladys later:
   ```bash
   sudo gladys-update
   ```

## Hardware requirements

- **Architecture:** x86_64 (`amd64`) — mini-PC (Intel N100/NUC), old laptop, or VM
- **RAM:** 4 GB recommended for building from source on first boot (2 GB if using a pre-built `GLADYS_IMAGE`)
- **Disk:** 32 GB minimum
- **Network:** Ethernet with DHCP and internet access during first boot

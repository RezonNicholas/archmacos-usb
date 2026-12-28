# ArchMacOS — Arch Linux Portable Rasa macOS untuk Flashdisk

**ArchMacOS** adalah image sistem operasi **Arch Linux** *full persistent* yang siap di-*flash* ke flashdisk USB dan dirancang menyerupai **macOS** menggunakan **KDE Plasma 6** + suite tema **WhiteSur**.

Semua file, aplikasi tambahan dari `pacman`, dan kustomisasi Anda **tersimpan permanen** di flashdisk — dan partisi sistem akan **otomatis melebar** (*auto-expand*) mengikuti kapasitas flashdisk Anda (16 GB, 32 GB, 64 GB, 128 GB, dst.) saat booting pertama!

Image dibangun sepenuhnya secara otomatis di cloud lewat **GitHub Actions**, jadi Anda **tidak perlu install Linux atau Docker** di Windows.

---

## Fitur Utama

- **Tampilan Persis macOS (KDE Plasma 6):**
  - Top Menu Bar dengan logo Apple, **Global Menu** asli (menu aplikasi tampil di bar atas), System Tray, dan jam ala macOS.
  - Floating **Bottom Dock** di tengah dengan mode *dodge windows* (sembunyi otomatis saat tertutup jendela) dan ikon Trash.
  - Tombol jendela **merah–kuning–hijau** di sebelah kiri (`XIA`).
  - Efek kaca transparan (**Blur**), animasi minimize **Magic Lamp (Genie)**, **Spotlight Search** (KRunner floating tengah), ikon/kursor/GTK3/GTK4/SDDM/wallpaper **WhiteSur**, serta font **Inter** & **JetBrainsMono Nerd Font**.
  - Utilitas cepat **`archmacos-theme-switch`** untuk pindah mode Dark/Light atau reset tata letak Dock.
- **Full Persistent & Portable USB:**
  - Bootloader **GRUB Hybrid** (mendukung **UEFI** *removable* maupun **Legacy BIOS** di PC/laptop mana saja).
  - `initramfs` universal tanpa `autodetect` (memuat seluruh driver USB/NVMe/SATA/HID/KMS).
  - **Perlindungan keausan flashdisk:** `/tmp` di RAM (`tmpfs`), log `journald` di RAM (*volatile*), swap terkompresi di RAM (`zram-generator`), mount `noatime,commit=60` (jurnal ext4 tetap aktif agar aman dari cabut mendadak).
- **Driver Universal + NVIDIA + Safe Mode:**
  - Intel & AMD (Mesa, Vulkan, VA-API), Wi-Fi, Bluetooth, Audio (**PipeWire** + **SOF firmware**).
  - Driver NVIDIA modern (`nvidia-open`, `nvidia-utils`, `libva-nvidia-driver`, `egl-wayland`) — opsional saat build.
  - **2 menu GRUB fallback** otomatis (*Safe Mode - No NVIDIA / Legacy GPU* dan *Emergency Graphics - nomodeset*) untuk laptop/PC dengan GPU NVIDIA lama (GTX 10xx ke bawah) atau bermasalah grafis.
- **Aplikasi Harian Siap Pakai:**
  - **Firefox**, **Dolphin** (Finder-style), **Konsole**, **Kate**, **VLC** (+ codec ffmpeg), **Okular** (PDF), **Gwenview** (gambar), **KCalc**, **Ark** (`7zip`, `unrar`, `zip`, `unzip`), **Spectacle** (screenshot), **Discover** + **Flatpak**.

---

## Cara Build & Pasang ke Flashdisk (dari Windows)

### 1. Upload Folder Ini ke GitHub
1. Buat repository baru di GitHub — **disarankan pilih *Public*** supaya kuota GitHub Actions & penyimpanan *artifact* gratis dan lega.
2. Upload atau `git push` seluruh isi folder ini ke repository tersebut (pastikan folder `.github/workflows/` ikut ter-upload).

### 2. Jalankan Cloud Build di GitHub Actions
1. Buka repository Anda di browser.
2. Masuk ke tab **Actions** → pilih workflow **Build ArchMacOS USB Image** → klik **Run workflow**.
3. Sesuaikan opsi jika perlu:
   - `username` / `password` / `hostname` / `timezone`
   - `theme_mode`: `dark` atau `light`
   - `image_size_gb`: default `12` (aman untuk flashdisk **16 GB+**, otomatis melebar di boot pertama)
   - `include_nvidia`: `true` (untuk GPU NVIDIA RTX 20xx/GTX 16xx ke atas) atau `false`
   - `publish_release`: centang `true` jika ingin hasil build langsung terbit di halaman **Releases**
4. Klik **Run workflow** dan tunggu hingga proses selesai (biasanya ~15–30 menit).

### 3. Download Hasil Build
- Dari **Actions → (workflow yang selesai) → Artifacts → `archmacos-x86_64-img`**, atau dari tab **Releases** (jika `publish_release` diaktifkan).
- Anda akan mendapatkan file **`archmacos-x86_64.img.xz`** dan **`archmacos-x86_64.img.xz.sha256`**.
  - *(Jika file di Releases terpecah menjadi `.part-00`, `.part-01` karena batas 2 GB GitHub Release, gabungkan dulu di Windows Command Prompt: `copy /b archmacos-x86_64.img.xz.part-* archmacos-x86_64.img.xz`)*

### 4. Flash ke Flashdisk (Minimal 16 GB, Disarankan USB 3.0+)
1. Download & buka **[Rufus](https://rufus.ie/)** atau **[balenaEtcher](https://etcher.balena.io/)**.
2. Pilih file **`archmacos-x86_64.img.xz`** secara langsung (**tidak perlu diekstrak manual!**).
3. Pilih **flashdisk** tujuan Anda (pastikan tidak salah pilih drive karena seluruh isi flashdisk akan dihapus).
4. Klik **Start / Flash** dan tunggu sampai selesai.

### 5. Booting dari Flashdisk
1. Restart PC/laptop dan masuk ke **BIOS/UEFI** (`F2`, `F10`, `F12`, atau `Del` tergantung merek).
2. **Matikan *Secure Boot*** (Arch Linux default tidak menggunakan kunci Microsoft Secure Boot).
3. Buka **Boot Menu** dan pilih flashdisk Anda.
4. Pada menu **GRUB**:
   - Pilih **Arch Linux** (opsi paling atas) untuk booting normal (Intel, AMD, atau NVIDIA RTX 20xx/GTX 16xx+).
   - Jika layar hitam pada GPU NVIDIA lama (GTX 10xx/9xx ke bawah), pilih **`ArchMacOS (Safe Mode - No NVIDIA / Legacy GPU)`**.
   - Jika masih bermasalah grafis, pilih **`ArchMacOS (Emergency Graphics - nomodeset)`**.

---

## Login Pertama & Penggunaan Sehari-hari

- **Login Default:** `macos` / `archmacos` *(atau sesuai yang Anda isi di GitHub Actions)*.
- Saat pertama kali masuk desktop, **tunggu ~5 detik** — skrip `archmacos-first-login.sh` otomatis menata Top Menu Bar, Floating Bottom Dock, wallpaper macOS, dan efek KWin.
- **Segera ganti password** Anda lewat terminal Konsole:
  ```bash
  passwd
  sudo passwd
  ```
- **Shortcut ala macOS:**
  - `Meta + Space` atau `Alt + Space` → **Spotlight Search** (KRunner)
  - `Meta + W` → **Mission Control / Overview**
  - `Alt + F1` → Menu Apple (Application Launcher)
- **Ganti Tema & Reset Tata Letak:**
  ```bash
  archmacos-theme-switch light         # pindah ke Light Mode
  archmacos-theme-switch dark          # pindah ke Dark Mode
  archmacos-theme-switch reset-layout  # tata ulang top bar & dock macOS
  ```
- **Update Sistem (Arch Linux):**
  ```bash
  sudo pacman -Syu
  ```
- **Ganti ke Mode X11 (jika perlu):**
  Pada layar login SDDM, pilih sesi **Plasma (X11)** di sudut layar sebelum login.

---

## Struktur Repository

- `.github/workflows/build-archmacos.yml` — Pipeline GitHub Actions cloud build
- `config/` — `pacman.conf` & daftar paket (`base`, `gpu`, `nvidia`, `desktop`, `apps`)
- `scripts/` — `build-image.sh`, `chroot-setup.sh`, `validate-repo.sh`
- `rootfs/` — Konfigurasi sistem (`mkinitcpio`, GRUB Safe Mode, `journald`, `zram`, SDDM, auto-expand service), skrip runtime (`archmacos-*`), dan dotfile default `/etc/skel/`

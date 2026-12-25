# Panduan Lengkap Setup & Deploy `illama-server` (Qwen3.5-2B) via Docker

Panduan ini dirancang agar pengguna awam maupun admin server rumah dapat menjalankan **Qwen3.5-2B** menggunakan `llama-server` (`llama.cpp`) di dalam Docker secara rapi, hemat RAM (~2,4 GB pada konteks **32K token**), dan aman berdampingan dengan proyek lain (seperti `filebackup` di port `8080`).

---

## Ringkasan Spesifikasi Default

| Komponen | Nilai Default | Keterangan |
| :--- | :--- | :--- |
| **Model GGUF** | `Qwen3.5-2B-UD-Q4_K_XL.gguf` | Unsloth Dynamic 4-bit (~1,34 GB), tajam untuk Bahasa Indonesia & instruksi harian |
| **Konteks (`LLAMA_CTX_SIZE`)** | `32768` (32K token) | Cukup untuk ±22.000 kata / puluhan giliran obrolan panjang |
| **KV Cache & Attention** | `q8_0` + `flash-attn on` | Hemat ~50% RAM KV cache tanpa mengorbankan memori percakapan |
| **Slot Paralel** | `2` (`LLAMA_PARALLEL=2`) | Bisa dipakai Web UI + 1 aplikasi lain bersamaan |
| **Mode Berpikir** | `enable_thinking=false` (Opsi A) | Respon langsung cepat & natural; bisa diaktifkan per-request API / `.env` dengan batas `512` token |
| **Port Default** | **`8083`** | Bebas bentrok dari FileBackup (`8080`) |
| **Batas RAM Container** | **`4g`** | Aman di server laptop Ryzen 5 4500U (8 GB / 16 GB RAM) |
| **Antarmuka** | Built-in Web UI + OpenAI API | `http://<IP-SERVER>:8083` dan `http://<IP-SERVER>:8083/v1` |

---

## Prasyarat di Server Ubuntu (Sekali Saja)

Pastikan Docker & Docker Compose plugin sudah terpasang dan user `deploy` masuk ke grup `docker`:

```bash
docker --version
docker compose version
```

Jika user Anda belum tergabung ke grup `docker`:
```bash
sudo usermod -aG docker "$USER"
newgrp docker
```

*(Opsional)* Jika ingin mengakses Built-in Chat UI langsung lewat Wi-Fi lokal (LAN) tanpa kuota internet, izinkan port `8083` di UFW:
```bash
sudo ufw allow from 192.168.0.0/24 to any port 8083 proto tcp
```

---

## Jalur 1 — Auto-Deploy via GitHub Actions (Recommended, Persis FileBackup)

Setiap kali Anda melakukan `git push` ke branch `dev` (environment `development`) atau `main` (environment `production`), GitHub Actions otomatis:
1. Memvalidasi skrip shell, YAML Compose, dan build `Dockerfile` (CPU & Vulkan).
2. Membangun & mengunggah image ke **GitHub Container Registry (GHCR)**:
   - CPU: `ghcr.io/<username>/illama-server:latest` (atau `:dev`)
   - Vulkan GPU: `ghcr.io/<username>/illama-server:latest-vulkan` (atau `:dev-vulkan`)
3. Login ke VPS/server rumah lewat Tailscale + SSH, membuat `~/illama-server/.env` otomatis (sekali saja), menyalin compose files, menarik image terbaru, dan memverifikasi `/health`.

### 1.1. Secret & Variable di GitHub Environment (`development` / `production`)

Buka repo GitHub → **Settings → Environments → `production`** (dan `development` bila pakai branch `dev`):

**Secrets (Wajib):**
| Nama Secret | Isi |
| :--- | :--- |
| `SSH_HOST` | IP Tailscale / IP publik server Ubuntu (sama seperti di `filebackup`) |
| `SSH_USER` | Username SSH server (mis. `deploy`) |
| `SSH_PRIVATE_KEY` | Private key SSH yang sudah terdaftar di `~/.ssh/authorized_keys` server |
| `SSH_PORT` | *(Opsional)* Port SSH, default `22` |
| `TS_OAUTH_CLIENT_ID` | *(Opsional, jika pakai Tailscale)* OAuth Client ID Tailscale |
| `TS_OAUTH_SECRET` | *(Opsional, jika pakai Tailscale)* OAuth Secret Tailscale |

**Variables (Opsional):**
| Nama Variable | Nilai Default | Keterangan |
| :--- | :--- | :--- |
| `DOCKER_DEPLOY_DIR` | `illama-server` | Folder deploy di home user (`~/illama-server`, tanpa perlu `sudo`) |
| `ENABLE_VULKAN` | `false` | Ubah ke `true` jika ingin memakai iGPU AMD Ryzen Vega 6 (`/dev/dri/renderD128`) |

> [!NOTE]
> Tidak perlu membuat `GHCR_READ_TOKEN` terpisah — workflow otomatis memakai `GITHUB_TOKEN` bawaan GitHub Actions untuk login GHCR sementara lalu `docker logout`.

### 1.2. Cek Status di Server Setelah Deploy Selesai

```bash
cd ~/illama-server
docker ps
docker logs -f --tail 50 illama-server
```

Pada **boot pertama**, container akan mengunduh `Qwen3.5-2B-UD-Q4_K_XL.gguf` (~1,34 GB) ke `~/illama-server/models/`. Unduhan ini hanya terjadi **1 kali**; saat update container berikutnya, model langsung dimuat dalam ~3–5 detik.

---

## Jalur 2 — Deploy Manual via `git clone` di VPS / Server Lokal

```bash
git clone https://github.com/yandev2/illama-server.git ~/illama-server
cd ~/illama-server

# (Opsional) Salin .env jika ingin menyesuaikan port, konteks, atau API key
cp .env.example .env

# Build & jalankan mode CPU (paling stabil di semua server)
docker build --build-arg LLAMA_CPP_VARIANT=server -t ghcr.io/yandev2/illama-server:latest .
docker compose up -d

# Atau build & jalankan dengan akselerasi GPU AMD Ryzen Vega / Intel Vulkan:
# docker build --build-arg LLAMA_CPP_VARIANT=server-vulkan -t ghcr.io/yandev2/illama-server:latest-vulkan .
# docker compose -f docker-compose.yml -f docker-compose.vulkan.yml up -d
```

---

## Cara Menggunakan untuk Percakapan Sehari-hari

### 1. Lewat Built-in Chat Web UI (Browser HP / Laptop)
1. Buka `http://<IP-SERVER>:8083` di browser.
2. Klik ikon **Settings (Pengaturan)** di Web UI → kolom **System Message / System Prompt**.
3. Tempel isi dari [`config/system-prompt-daily.txt`](../config/system-prompt-daily.txt):
   > Kamu adalah asisten AI pribadi yang ramah, cerdas, jujur, dan enak diajak berdiskusi sehari-hari...
4. Simpan — kini Qwen3.5-2B akan mengingat konteks panjang (hingga 32K token), menjawab jelas, dan aktif memberi pertanyaan lanjutan yang relevan.

### 2. Lewat OpenAI-Compatible API (mis. Integrasi `smart-home-tanstack`, Python, atau Node.js)

Endpoint API 100% kompatibel dengan spesifikasi OpenAI:
- **Base URL:** `http://127.0.0.1:8083/v1` (atau `https://ai.domain-anda.cloud/v1` jika lewat Cloudflare Tunnel)
- **Model ID:** `qwen3.5-2b`

Contoh `curl` percakapan normal (cepat, tanpa `<think>`):
```bash
curl -s http://127.0.0.1:8083/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen3.5-2b",
    "messages": [
      {"role": "system", "content": "Kamu asisten harian ramah dalam Bahasa Indonesia. Jawab jelas lalu ajukan 1 pertanyaan lanjutan singkat."},
      {"role": "user", "content": "Halo, aku lagi bingung mau masak makan malam simpel hari ini."}
    ]
  }'
```

Contoh mengaktifkan **Mode Berpikir (*Thinking Mode*) khusus 1 request berat** (dibatasi aman oleh `--reasoning-budget 512`):
```bash
curl -s http://127.0.0.1:8083/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen3.5-2b",
    "chat_template_kwargs": {"enable_thinking": true},
    "messages": [
      {"role": "user", "content": "Bandingkan kelebihan dan kekurangan baterai LFP vs NMC untuk motor listrik harian."}
    ]
  }'
```

---

## Mengamankan Akses Publik (Cloudflare Tunnel & API Key)

Jika ingin membuka `illama-server` lewat domain (mis. `https://ai.ryandev.cloud`) melalui **Cloudflare Zero Trust Tunnel**:
1. Di Cloudflare Dashboard → **Zero Trust → Tunnels → Published application routes → Add route**:
   - Subdomain: `ai.ryandev.cloud`
   - Service: `HTTP` → `127.0.0.1:8083`
2. **Sangat disarankan** mengaktifkan `LLAMA_API_KEY` di `~/illama-server/.env` (atau memasang **Cloudflare Access** email OTP di depan domain) agar orang asing tidak bisa memakai CPU/RAM server Anda:
   ```bash
   # Generate token acak 32 byte
   openssl rand -hex 32
   # Masukkan ke .env sebagai LLAMA_API_KEY=<hasil>
   docker compose up -d
   ```

---

## Tuning Cepat (`.env`)

- **RAM sangat mepet (server 4–6 GB RAM):**
  ```env
  LLAMA_CTX_SIZE=16384
  LLAMA_PARALLEL=1
  ILLAMA_MEM_LIMIT=3g
  ```
- **Ingin konteks lebih panjang (64K token, jika RAM server ≥ 12 GB):**
  ```env
  LLAMA_CTX_SIZE=65536
  LLAMA_PARALLEL=1
  ILLAMA_MEM_LIMIT=6g
  ```
- **Mengaktifkan GPU AMD Ryzen Vega 6 (Vulkan) pada server Ubuntu:**
  1. Pastikan `/dev/dri/renderD128` ada di host (`ls -l /dev/dri`).
  2. Jalankan dengan `docker compose -f docker-compose.yml -f docker-compose.vulkan.yml up -d` (atau set GitHub Variable `ENABLE_VULKAN=true`).
  3. Jika ingin membandingkan kecepatan CPU vs Vulkan, pantau token/detik di log `docker logs -f illama-server`.
  4. **Catatan khusus laptop server:** Jika layar laptop server dimatikan lewat kernel parameter `video=eDP-1:d` seperti panduan FileBackup, node `/dev/dri/renderD128` tetap aktif sehingga Vulkan tetap bisa dipakai tanpa menyalakan layar.

---

## Verifikasi Otomatis (Smoke Test)

```bash
# Dari server Ubuntu
bash scripts/smoke-test.sh http://127.0.0.1:8083

# Dari Windows PowerShell (mis. via IP LAN/Tailscale server)
.\scripts\smoke-test.ps1 -BaseUrl http://<IP-SERVER>:8083
```


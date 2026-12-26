# Fine-Tuning Gemma 3 4B — Persona **Aulia** (Perempuan 20 Tahun, Gaya Gaul `gue–lo`)

Folder ini berisi seluruh paket siap pakai untuk melakukan fine-tuning **Gemma 3 4B Instruct** di **Google Colab GPU G4 (NVIDIA RTX PRO 6000 Blackwell 96 GB)** — sekaligus *auto-fallback* mulus ke L4 (24 GB) atau T4 (15 GB) — menggunakan **Unsloth BF16 rsLoRA** (presisi 16-bit penuh di G4, tanpa penurunan kualitas 4-bit!), lalu mengekspor hasilnya ke file **`.gguf` (`Q4_K_M`, ~2,5 GB)** yang langsung berjalan di container Docker **`illama-server`** pada server rumah Anda.

## Isi Folder
- [`gemma3_4b_gaul_colab.ipynb`](gemma3_4b_gaul_colab.ipynb) — Notebook Google Colab **All-in-One** khusus GPU G4 96 GB (12 sel kode: cek GPU Blackwell, install Unsloth, **Generator Dataset Otomatis memakai Model Guru `Gemma 3 27B-IT` BF16 + 6-Gate Quality Filter**, Audit Forensik Dataset, training `Gemma 3 4B` BF16 rsLoRA `r=32` + NEFTune + `train_on_responses_only`, uji chat, dan ekspor GGUF `Q4_K_M` ke Google Drive).
- [`dataset_aulia_starter.jsonl`](dataset_aulia_starter.jsonl) — 60 percakapan multi-turn buatan manual berkualitas tinggi sebagai *seed* awal persona **Aulia** (45% obrolan harian, 30% tanya-jawab pintar bergaya santai, 15% identitas Aulia 20 tahun, 10% kejujuran & batasan).
- [`generate_dataset.py`](generate_dataset.py) — Alternatif generator dataset lokal via Gemini/OpenAI API bila ingin generate dari luar Colab.
- [`validate_dataset.py`](validate_dataset.py) — Script validasi JSONL lokal (cek urutan role, panjang token, duplikat, & kebocoran kata "Gemma/Google").

---

## Alur Kerja Lengkap (Paling Mudah — 100% Gratis di GPU G4 Tanpa API Key!)

### Langkah 1 — Buka Notebook & Generate + Train Langsung di Google Colab GPU G4
1. Buka [Google Colab](https://colab.research.google.com/) → **File → Upload notebook** → pilih `gemma3_4b_gaul_colab.ipynb`.
2. Klik **Runtime → Change runtime type → G4 GPU → Save** (NVIDIA RTX PRO 6000 Blackwell 96 GB VRAM).
3. *(Opsional)* Upload `dataset_aulia_starter.jsonl` ke folder Google Drive `MyDrive/illama-finetune/aulia-gemma3-4b/` agar 60 contoh manual emas ikut menjadi fondasi awal.
4. Jalankan **Sel 1 sampai Sel 9** secara berurutan:
   - **Sel 3B (Model Guru `Gemma 3 27B-IT` BF16):** Otomatis menulis **2.000 percakapan Aulia** (ubah `TARGET_CONVERSATIONS = 3000` di Sel 3 jika ingin 3.000) melintasi 120+ topik nyata secara paralel, menyaring ketat duplikat/kalimat kaku, menyimpan *resume-safe* ke Google Drive (`dataset_aulia_g4_hq.jsonl`), lalu otomatis mengosongkan VRAM 27B hingga 0 GB.
   - **Sel 3C (Audit Forensik Otomatis):** Memastikan keunikan jawaban **> 90%–99% unik** dan bebas bocor `saya/Anda`/`aku/kamu` sebelum training dimulai.
   - **Sel 4–7 (Fine-Tuning `Gemma 3 4B` BF16 rsLoRA `r=32`):** Melatih Aulia pada presisi 16-bit penuh + memilih checkpoint `eval_loss` terbaik.
   - **Sel 8–9:** Uji coba chat langsung dengan Aulia lalu simpan **`gemma3-4b-aulia-Q4_K_M.gguf`** (~2,5 GB) otomatis ke Google Drive Anda!

### Langkah 2 — Pasang File `.gguf` ke `illama-server` di Server Ubuntu
Salin file `gemma3-4b-aulia-Q4_K_M.gguf` dari Google Drive ke folder `~/illama-server/models/` di server Ubuntu Anda (via `scp`, `rclone`, FileBackup upload, atau auto-download dari Hugging Face Private Repo lewat Sel 10).

Lalu perbarui `~/illama-server/.env`:
```env
LLAMA_MODEL_FILE=gemma3-4b-aulia-Q4_K_M.gguf
LLAMA_MODEL_ALIAS=aulia-gemma3-4b
LLAMA_AUTO_DOWNLOAD=false
# Jika pakai Hugging Face Private Repo dari Sel 10, aktifkan 3 baris di bawah:
# LLAMA_AUTO_DOWNLOAD=true
# LLAMA_MODEL_URL=https://huggingface.co/<username>/gemma3-4b-aulia-gguf/resolve/main/gemma3-4b-aulia-Q4_K_M.gguf
# HF_TOKEN=hf_...

# Optimal untuk server Ryzen 5 4500U (7,13 GB RAM)
LLAMA_CTX_SIZE=16384
LLAMA_PARALLEL=1
LLAMA_THREADS=auto
LLAMA_CACHE_TYPE_K=q8_0
LLAMA_CACHE_TYPE_V=q8_0
LLAMA_TEMP=0.8
LLAMA_TOP_P=0.9
LLAMA_REPEAT_PENALTY=1.08
ILLAMA_MEM_LIMIT=4500m
```

### Langkah 3 — Restart Container & Tes Chat
```bash
cd ~/illama-server
docker compose up -d
docker logs -f --tail 40 illama-server
```
Buka `http://<IP-SERVER>:8083`, klik **New Chat**, lalu sapa: `"woi Aul, lagi ngapain nih?"`!


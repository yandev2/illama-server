#!/usr/bin/env bash
# illama-server Docker Entrypoint (Zero-Friction Boot):
# 1. Menyelaraskan UID/GID user non-root `llama` dengan PUID/PGID & grup GPU Vulkan (/dev/dri/renderD128)
# 2. Mengunduh otomatis file model GGUF Qwen3.5-2B (resume-safe via .part + atomic mv) jika belum tersedia
# 3. Menyusun argumen llama-server dengan proteksi flag agar kompatibel lintas versi llama.cpp
# 4. Menurunkan privilege permanen via `gosu` dan menjalankan `exec llama-server` (graceful SIGTERM)

set -euo pipefail

log() {
  printf '[illama-server] %s\n' "$*"
}

die() {
  printf '[illama-server] ERROR: %s\n' "$*" >&2
  exit 1
}

is_truthy() {
  case "${1,,}" in
    1|true|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

PUID="${PUID:-1000}"
PGID="${PGID:-1000}"
LLAMA_HOST="${LLAMA_HOST:-0.0.0.0}"
LLAMA_PORT="${LLAMA_PORT:-8083}"
LLAMA_ROUTER_MODE="${LLAMA_ROUTER_MODE:-true}"
LLAMA_MODELS_MAX="${LLAMA_MODELS_MAX:-1}"
LLAMA_MODEL_DIR="${LLAMA_MODEL_DIR:-/models}"
LLAMA_MODEL_FILE="${LLAMA_MODEL_FILE:-Qwen3.5-2B-UD-Q4_K_XL.gguf}"
LLAMA_MODEL_URL="${LLAMA_MODEL_URL:-https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/main/Qwen3.5-2B-UD-Q4_K_XL.gguf}"
LLAMA_MODEL_ALIAS="${LLAMA_MODEL_ALIAS:-qwen3.5-2b}"
LLAMA_AUTO_DOWNLOAD="${LLAMA_AUTO_DOWNLOAD:-true}"

LLAMA_CTX_SIZE="${LLAMA_CTX_SIZE:-32768}"
LLAMA_PARALLEL="${LLAMA_PARALLEL:-2}"
LLAMA_THREADS="${LLAMA_THREADS:-auto}"
LLAMA_THREADS_BATCH="${LLAMA_THREADS_BATCH:-auto}"
LLAMA_BATCH_SIZE="${LLAMA_BATCH_SIZE:-512}"
LLAMA_UBATCH_SIZE="${LLAMA_UBATCH_SIZE:-256}"
LLAMA_GPU_LAYERS="${LLAMA_GPU_LAYERS:-0}"
LLAMA_FLASH_ATTN="${LLAMA_FLASH_ATTN:-on}"
LLAMA_CACHE_TYPE_K="${LLAMA_CACHE_TYPE_K:-q8_0}"
LLAMA_CACHE_TYPE_V="${LLAMA_CACHE_TYPE_V:-q8_0}"
LLAMA_CACHE_REUSE="${LLAMA_CACHE_REUSE:-256}"
LLAMA_SLOT_PROMPT_SIMILARITY="${LLAMA_SLOT_PROMPT_SIMILARITY:-0.5}"

LLAMA_ENABLE_THINKING="${LLAMA_ENABLE_THINKING:-false}"
LLAMA_REASONING_BUDGET="${LLAMA_REASONING_BUDGET:-512}"
LLAMA_TEMP="${LLAMA_TEMP:-0.7}"
LLAMA_TOP_P="${LLAMA_TOP_P:-0.85}"
LLAMA_TOP_K="${LLAMA_TOP_K:-20}"
LLAMA_MIN_P="${LLAMA_MIN_P:-0.05}"
LLAMA_REPEAT_PENALTY="${LLAMA_REPEAT_PENALTY:-1.05}"
LLAMA_PRESENCE_PENALTY="${LLAMA_PRESENCE_PENALTY:-0.2}"

LLAMA_ENABLE_WEBUI="${LLAMA_ENABLE_WEBUI:-true}"
LLAMA_API_KEY="${LLAMA_API_KEY:-}"
LLAMA_EXTRA_ARGS="${LLAMA_EXTRA_ARGS:-}"
HF_TOKEN="${HF_TOKEN:-}"

# 0. Validasi input dasar
[[ "$PUID" =~ ^[0-9]+$ && "$PGID" =~ ^[0-9]+$ ]] || die "PUID ($PUID) dan PGID ($PGID) harus berupa angka."
[[ "$LLAMA_PORT" =~ ^[0-9]+$ ]] || die "LLAMA_PORT ($LLAMA_PORT) harus berupa angka port valid."
[[ "$LLAMA_CTX_SIZE" =~ ^[0-9]+$ ]] || die "LLAMA_CTX_SIZE ($LLAMA_CTX_SIZE) harus berupa bilangan bulat positif."
[[ "$LLAMA_PARALLEL" =~ ^[0-9]+$ && "$LLAMA_PARALLEL" -ge 1 ]] || die "LLAMA_PARALLEL ($LLAMA_PARALLEL) minimal 1."
[[ "$LLAMA_MODELS_MAX" =~ ^[0-9]+$ && "$LLAMA_MODELS_MAX" -ge 1 ]] || die "LLAMA_MODELS_MAX ($LLAMA_MODELS_MAX) minimal 1."
[[ "$LLAMA_MODEL_FILE" != *"/"* && "$LLAMA_MODEL_FILE" != *".."* ]] || die "LLAMA_MODEL_FILE ($LLAMA_MODEL_FILE) tidak boleh mengandung path traversal."

# Deteksi lokasi binary llama-server secara dinamis
LLAMA_BIN=""
if [[ -x /app/llama-server ]]; then
  LLAMA_BIN="/app/llama-server"
elif command -v llama-server >/dev/null 2>&1; then
  LLAMA_BIN="$(command -v llama-server)"
else
  die "Binary llama-server tidak ditemukan di dalam image."
fi

# 1. Selaraskan UID/GID user non-root `llama`
CURRENT_UID="$(id -u llama)"
CURRENT_GID="$(id -g llama)"
if [[ "$CURRENT_GID" != "$PGID" ]]; then
  groupmod -o -g "$PGID" llama
fi
if [[ "$CURRENT_UID" != "$PUID" ]]; then
  usermod -o -u "$PUID" llama
fi

# 2. Auto-align grup GPU (/dev/dri/renderD128 & card0) agar Vulkan AMD/Intel berjalan sebagai non-root
for dri_dev in /dev/dri/renderD128 /dev/dri/card0; do
  if [[ -c "$dri_dev" ]]; then
    DRI_GID="$(stat -c '%g' "$dri_dev" 2>/dev/null || true)"
    if [[ -n "$DRI_GID" && "$DRI_GID" =~ ^[0-9]+$ && "$DRI_GID" != "0" ]]; then
      EXISTING_GRP="$(getent group "$DRI_GID" | cut -d: -f1 || true)"
      if [[ -n "$EXISTING_GRP" ]]; then
        usermod -aG "$EXISTING_GRP" llama || true
      else
        GRP_NAME="hostdri_${DRI_GID}"
        groupadd -g "$DRI_GID" -f "$GRP_NAME" || true
        usermod -aG "$GRP_NAME" llama || true
      fi
    fi
  fi
done

# 3. Pastikan direktori model siap & dapat ditulis oleh user `llama`
mkdir -p "$LLAMA_MODEL_DIR"
chown "${PUID}:${PGID}" "$LLAMA_MODEL_DIR" 2>/dev/null || true

MODEL_PATH="${LLAMA_MODEL_DIR%/}/${LLAMA_MODEL_FILE}"
PART_PATH="${MODEL_PATH}.part"

# 4. Auto-download model GGUF default sekali saja (atomic + resume-safe):
#    - Pada Router Mode: hanya unduh jika folder /models masih 100% kosong (0 file .gguf).
#    - Pada Single-Model Mode: unduh jika $MODEL_PATH belum ada.
NEED_DOWNLOAD="false"
if is_truthy "$LLAMA_ROUTER_MODE"; then
  EXISTING_GGUF_COUNT="$(find "$LLAMA_MODEL_DIR" -maxdepth 2 -type f -name '*.gguf' 2>/dev/null | wc -l | tr -d '[:space:]')"
  if [[ "${EXISTING_GGUF_COUNT:-0}" -eq 0 ]]; then
    NEED_DOWNLOAD="true"
  else
    log "Router Mode mendeteksi ${EXISTING_GGUF_COUNT} file model .gguf di ${LLAMA_MODEL_DIR}."
  fi
elif [[ ! -s "$MODEL_PATH" ]]; then
  NEED_DOWNLOAD="true"
fi

if [[ "$NEED_DOWNLOAD" == "true" ]]; then
  if ! is_truthy "$LLAMA_AUTO_DOWNLOAD"; then
    die "Tidak ada file model GGUF di '$LLAMA_MODEL_DIR' dan LLAMA_AUTO_DOWNLOAD=false."
  fi
  [[ -n "$LLAMA_MODEL_URL" ]] || die "LLAMA_MODEL_URL kosong sehingga model tidak dapat diunduh."

  log "Model belum ditemukan di $MODEL_PATH."
  log "Mengunduh dari: $LLAMA_MODEL_URL (resume otomatis jika sempat terputus)..."

  CURL_ARGS=(
    --fail
    --silent
    --show-error
    --location
    --continue-at -
    --retry 5
    --retry-delay 5
    --connect-timeout 30
    --output "$PART_PATH"
  )
  if [[ -n "$HF_TOKEN" ]]; then
    CURL_ARGS+=(--header "Authorization: Bearer ${HF_TOKEN}")
  fi

  if ! curl "${CURL_ARGS[@]}" "$LLAMA_MODEL_URL"; then
    die "Gagal mengunduh model GGUF. Periksa koneksi internet server lalu restart container untuk melanjutkan unduhan."
  fi

  # Validasi minimal 4 byte header magic GGUF ("GGUF") sebelum commit atomik
  MAGIC_HEAD="$(head -c 4 "$PART_PATH" 2>/dev/null || true)"
  if [[ "$MAGIC_HEAD" != "GGUF" ]]; then
    rm -f "$PART_PATH"
    die "File yang diunduh bukan format GGUF valid (kemungkinan URL salah atau butuh HF_TOKEN)."
  fi

  mv -f "$PART_PATH" "$MODEL_PATH"
  chown "${PUID}:${PGID}" "$MODEL_PATH" 2>/dev/null || true
  chmod 0644 "$MODEL_PATH" 2>/dev/null || true
  log "Unduhan model selesai & terverifikasi GGUF: $MODEL_PATH"
else
  # Bersihkan sisa .part usang jika file utama sudah lengkap
  rm -f "$PART_PATH" 2>/dev/null || true
fi

# 5. Auto-detect CPU threads ramah termal untuk server laptop:
#    Sisakan 2 core lega jika CPU >= 6 core (mis. Ryzen 5 4500U 6 core -> 4 threads: ~67% CPU,
#    suhu jauh lebih adem, FileBackup tetap responsif, kecepatan token hampir identik karena bottleneck RAM bandwidth).
CPU_CORES="$(nproc 2>/dev/null || echo 4)"
if [[ "${LLAMA_THREADS,,}" == "auto" || -z "$LLAMA_THREADS" ]]; then
  if [[ "$CPU_CORES" -ge 6 ]]; then
    LLAMA_THREADS="$((CPU_CORES - 2))"
  elif [[ "$CPU_CORES" -ge 3 ]]; then
    LLAMA_THREADS="$((CPU_CORES - 1))"
  else
    LLAMA_THREADS="$CPU_CORES"
  fi
fi
if [[ "${LLAMA_THREADS_BATCH,,}" == "auto" || -z "$LLAMA_THREADS_BATCH" ]]; then
  LLAMA_THREADS_BATCH="$LLAMA_THREADS"
fi

# Deteksi dukungan flag llama-server secara aman agar tahan pembaruan versi llama.cpp
# (Pakai pure Bash substring agar bebas SIGPIPE di bawah `set -o pipefail` & tanpa fork grep)
HELP_TEXT="$("$LLAMA_BIN" --help 2>&1 || true)"
has_flag() {
  [[ "$HELP_TEXT" == *"$1"* ]]
}

ARGS=()
ACTIVE_MODE="single"

if is_truthy "$LLAMA_ROUTER_MODE" && has_flag "--models-dir"; then
  ACTIVE_MODE="router"
  ARGS+=(--models-dir "$LLAMA_MODEL_DIR")
  if has_flag "--models-max"; then
    ARGS+=(--models-max "$LLAMA_MODELS_MAX")
  fi
else
  if is_truthy "$LLAMA_ROUTER_MODE"; then
    log "PERINGATAN: Binary llama-server ini belum mendukung --models-dir; fallback ke mode single-model."
  fi
  ARGS+=(
    --model "$MODEL_PATH"
    --alias "$LLAMA_MODEL_ALIAS"
  )
fi

ARGS+=(
  --host "$LLAMA_HOST"
  --port "$LLAMA_PORT"
  --ctx-size "$LLAMA_CTX_SIZE"
  --parallel "$LLAMA_PARALLEL"
  --threads "$LLAMA_THREADS"
  --threads-batch "$LLAMA_THREADS_BATCH"
  --batch-size "$LLAMA_BATCH_SIZE"
  --ubatch-size "$LLAMA_UBATCH_SIZE"
  --n-gpu-layers "$LLAMA_GPU_LAYERS"
  --temp "$LLAMA_TEMP"
  --top-p "$LLAMA_TOP_P"
  --top-k "$LLAMA_TOP_K"
  --min-p "$LLAMA_MIN_P"
  --repeat-penalty "$LLAMA_REPEAT_PENALTY"
  --presence-penalty "$LLAMA_PRESENCE_PENALTY"
)

if has_flag "--jinja"; then
  ARGS+=(--jinja)
fi

if is_truthy "$LLAMA_ENABLE_THINKING"; then
  if has_flag "--reasoning "; then
    ARGS+=(--reasoning on)
  fi
  if has_flag "--chat-template-kwargs"; then
    ARGS+=(--chat-template-kwargs '{"enable_thinking":true}')
  fi
  if has_flag "--reasoning-budget" && [[ "$LLAMA_REASONING_BUDGET" =~ ^-?[0-9]+$ ]]; then
    ARGS+=(--reasoning-budget "$LLAMA_REASONING_BUDGET")
  fi
else
  # Matikan reasoning secara tegas di level server agar Qwen3.5-2B tidak berpikir ribuan token
  # untuk sapaan singkat seperti "halo" (menjawab langsung < 1 detik!).
  if has_flag "--reasoning "; then
    ARGS+=(--reasoning off)
  fi
  if has_flag "--reasoning-budget"; then
    ARGS+=(--reasoning-budget 0)
  fi
  if has_flag "--chat-template-kwargs"; then
    ARGS+=(--chat-template-kwargs '{"enable_thinking":false}')
  fi
fi

case "${LLAMA_FLASH_ATTN,,}" in
  on|off|auto) ;;
  *) die "LLAMA_FLASH_ATTN ($LLAMA_FLASH_ATTN) harus bernilai on, off, atau auto." ;;
esac

if [[ "${LLAMA_FLASH_ATTN,,}" == "off" && "${LLAMA_CACHE_TYPE_V,,}" != "f16" ]]; then
  log "PERINGATAN: LLAMA_FLASH_ATTN=off tidak mendukung quantized V-cache ($LLAMA_CACHE_TYPE_V); otomatis fallback ke f16."
  LLAMA_CACHE_TYPE_V="f16"
fi

if has_flag "--flash-attn" && [[ -n "$LLAMA_FLASH_ATTN" ]]; then
  ARGS+=(--flash-attn "${LLAMA_FLASH_ATTN,,}")
fi

if has_flag "--cache-type-k" && [[ -n "$LLAMA_CACHE_TYPE_K" ]]; then
  ARGS+=(--cache-type-k "$LLAMA_CACHE_TYPE_K")
fi
if has_flag "--cache-type-v" && [[ -n "$LLAMA_CACHE_TYPE_V" ]]; then
  ARGS+=(--cache-type-v "$LLAMA_CACHE_TYPE_V")
fi

if has_flag "--cache-reuse" && [[ "$LLAMA_CACHE_REUSE" =~ ^[0-9]+$ && "$LLAMA_CACHE_REUSE" -gt 0 ]]; then
  ARGS+=(--cache-reuse "$LLAMA_CACHE_REUSE")
fi

if has_flag "--slot-prompt-similarity" && [[ -n "$LLAMA_SLOT_PROMPT_SIMILARITY" ]]; then
  ARGS+=(--slot-prompt-similarity "$LLAMA_SLOT_PROMPT_SIMILARITY")
fi

if ! is_truthy "$LLAMA_ENABLE_WEBUI" && has_flag "--no-webui"; then
  ARGS+=(--no-webui)
fi

if [[ -n "$LLAMA_API_KEY" ]] && has_flag "--api-key"; then
  ARGS+=(--api-key "$LLAMA_API_KEY")
fi

if [[ -n "$LLAMA_EXTRA_ARGS" ]]; then
  # shellcheck disable=SC2206
  EXTRA_ARR=($LLAMA_EXTRA_ARGS)
  ARGS+=("${EXTRA_ARR[@]}")
fi

if [[ "$#" -gt 0 ]]; then
  ARGS+=("$@")
fi

log "Menjalankan $LLAMA_BIN (mode=${ACTIVE_MODE}, models_max=${LLAMA_MODELS_MAX}, ctx=${LLAMA_CTX_SIZE}, parallel=${LLAMA_PARALLEL}, threads=${LLAMA_THREADS}, gpu_layers=${LLAMA_GPU_LAYERS}, thinking=${LLAMA_ENABLE_THINKING}, port=${LLAMA_PORT})"

exec gosu llama "$LLAMA_BIN" "${ARGS[@]}"

# syntax=docker/dockerfile:1.7

# ==============================================================================
# illama-server — Zero-Friction Docker Wrapper di atas official llama.cpp server
# Mendukung varian CPU (`server`) dan AMD/Intel GPU Vulkan (`server-vulkan`)
# tanpa perlu kompilasi C++ (waktu build < 20 detik).
# ==============================================================================
ARG LLAMA_CPP_VARIANT=server
FROM ghcr.io/ggml-org/llama.cpp:${LLAMA_CPP_VARIANT}

USER root
WORKDIR /app

ENV DEBIAN_FRONTEND=noninteractive

# Pasang utilitas minimal untuk auto-download GGUF (resume-safe), healthcheck, & drop-privilege non-root
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      gosu \
      tzdata; \
    rm -rf /var/lib/apt/lists/*

# Buat grup & user non-root `llama` dengan UID/GID aman (tidak bentrok dengan user `ubuntu` 1000 di Ubuntu 24.04);
# docker-entrypoint.sh otomatis menyelaraskan UID/GID sesuai PUID/PGID dan grup GPU /dev/dri saat container start.
RUN set -eux; \
    getent group render >/dev/null || groupadd -r render; \
    getent group video >/dev/null || groupadd -r video; \
    getent group llama >/dev/null || groupadd -g 10001 llama; \
    id -u llama >/dev/null 2>&1 || useradd -u 10001 -g llama -G video,render -M -s /usr/sbin/nologin llama; \
    mkdir -p /models /config

COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
COPY config/system-prompt-daily.txt /config/system-prompt-daily.txt

# Normalisasi CRLF -> LF (aman saat build dari Windows) dan kunci izin eksekusi
RUN set -eux; \
    sed -i 's/\r$//' /usr/local/bin/docker-entrypoint.sh /config/system-prompt-daily.txt; \
    chown root:root /usr/local/bin/docker-entrypoint.sh; \
    chmod 0755 /usr/local/bin/docker-entrypoint.sh; \
    chmod 0644 /config/system-prompt-daily.txt

# Zero-Config Defaults — siap langsung jalan untuk Qwen3.5-2B (UD-Q4_K_XL, 32K konteks, percakapan harian)
ENV PUID=1000 \
    PGID=1000 \
    TZ=Asia/Jakarta \
    LLAMA_HOST=0.0.0.0 \
    LLAMA_PORT=8083 \
    LLAMA_ROUTER_MODE=true \
    LLAMA_MODELS_MAX=1 \
    LLAMA_MODEL_DIR=/models \
    LLAMA_MODEL_FILE=Qwen3.5-2B-UD-Q4_K_XL.gguf \
    LLAMA_MODEL_URL=https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/resolve/main/Qwen3.5-2B-UD-Q4_K_XL.gguf \
    LLAMA_MODEL_ALIAS=qwen3.5-2b \
    LLAMA_AUTO_DOWNLOAD=true \
    LLAMA_CTX_SIZE=32768 \
    LLAMA_PARALLEL=2 \
    LLAMA_THREADS=auto \
    LLAMA_THREADS_BATCH=auto \
    LLAMA_BATCH_SIZE=512 \
    LLAMA_UBATCH_SIZE=256 \
    LLAMA_GPU_LAYERS=0 \
    LLAMA_FLASH_ATTN=on \
    LLAMA_CACHE_TYPE_K=q8_0 \
    LLAMA_CACHE_TYPE_V=q8_0 \
    LLAMA_CACHE_REUSE=256 \
    LLAMA_SLOT_PROMPT_SIMILARITY=0.5 \
    LLAMA_ENABLE_THINKING=false \
    LLAMA_REASONING_BUDGET=512 \
    LLAMA_TEMP=0.7 \
    LLAMA_TOP_P=0.85 \
    LLAMA_TOP_K=20 \
    LLAMA_MIN_P=0.05 \
    LLAMA_REPEAT_PENALTY=1.05 \
    LLAMA_PRESENCE_PENALTY=0.2 \
    LLAMA_ENABLE_WEBUI=true \
    LLAMA_API_KEY= \
    LLAMA_EXTRA_ARGS=

EXPOSE 8083

# start-period 600s memberi ruang aman untuk unduhan model pertama kali (~1,34 GB);
# begitu `/health` mengembalikan 200 OK, status container langsung berubah menjadi `healthy`.
HEALTHCHECK --interval=30s --timeout=5s --start-period=600s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${LLAMA_PORT}/health" >/dev/null || exit 1

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]


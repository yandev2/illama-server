#!/usr/bin/env bash
# Smoke Test End-to-End illama-server (Ubuntu / Linux / macOS)
# Menguji: /health -> /v1/models -> percakapan multi-turn (menguji memori konteks & tanya balik)

set -euo pipefail

BASE_URL="${1:-http://127.0.0.1:8083}"
API_KEY="${LLAMA_API_KEY:-}"

AUTH_ARGS=()
if [[ -n "$API_KEY" ]]; then
  AUTH_ARGS=(-H "Authorization: Bearer ${API_KEY}")
fi

echo "1) Mengecek kesehatan server (${BASE_URL}/health)..."
HEALTH="$(curl -fsS "${BASE_URL}/health")"
echo "   OK: ${HEALTH}"

echo "2) Mengecek daftar model (${BASE_URL}/v1/models)..."
MODELS="$(curl -fsS "${AUTH_ARGS[@]}" "${BASE_URL}/v1/models")"
echo "   OK: ${MODELS}"

echo "3) Menguji percakapan sehari-hari (multi-turn context + jawaban & pertanyaan lanjutan)..."
PAYLOAD='{
  "model": "qwen3.5-2b",
  "temperature": 0.7,
  "max_tokens": 220,
  "messages": [
    {
      "role": "system",
      "content": "Kamu adalah asisten AI sehari-hari yang ramah dalam Bahasa Indonesia. Jawab jelas, ingat detail percakapan sebelumnya, dan akhiri dengan 1 pertanyaan lanjutan yang singkat."
    },
    {
      "role": "user",
      "content": "Halo! Namaku Ryan, aku baru saja memasang server rumah memakai laptop Ryzen 5 4500U."
    },
    {
      "role": "assistant",
      "content": "Halo Ryan! Keren sekali pakai laptop Ryzen 5 4500U sebagai server rumah karena hemat daya. Layanan apa saja yang sudah kamu jalankan di sana?"
    },
    {
      "role": "user",
      "content": "Siapa namaku dan CPU apa yang aku pakai? Lalu kasih 1 saran singkat perawatan server rumah dan 1 pertanyaan lanjutan."
    }
  ]
}'

RESP="$(curl -fsS -X POST "${BASE_URL}/v1/chat/completions" \
  -H "Content-Type: application/json" \
  "${AUTH_ARGS[@]}" \
  -d "$PAYLOAD")"

echo "   Respon JSON diterima:"
printf '%s\n' "$RESP"
echo ""
echo "SMOKE TEST SELESAI!"


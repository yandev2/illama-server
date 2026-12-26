#!/usr/bin/env python3
"""
Generator Dataset Percakapan Otomatis — Persona Aulia (Perempuan 20 Tahun, Gaul Gue-Lo)
Memperluas `dataset_aulia_starter.jsonl` menjadi 300 - 1.000+ percakapan multi-turn
menggunakan Gemini API (rekomendasi, gratis tier tersedia) atau OpenAI-compatible API.

Zero third-party dependency! Hanya memakai library standar Python (`urllib`, `json`).

Contoh pemakaian (PowerShell):
  $env:GEMINI_API_KEY="AIza..."
  python generate_dataset.py --provider gemini --target 500 --output dataset_aulia_full.jsonl

Contoh pemakaian (OpenAI-compatible / OpenRouter / DeepSeek / Ollama / llama-server):
  $env:OPENAI_API_KEY="sk-..."
  python generate_dataset.py --provider openai --base-url https://api.openai.com/v1 --model gpt-4o-mini --target 500
"""

from __future__ import annotations

import argparse
import json
import os
import random
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

CATEGORY_PLAN: list[tuple[str, float, list[str]]] = [
    (
        "daily",
        0.45,
        [
            "curhat capek kuliah atau kerja hari ini",
            "bingung milih makanan malam atau minuman kopi",
            "rekomendasi film, series, anime, atau playlist musik santai",
            "bercanda ringan, jokes receh, atau obrolan gabut tengah malam",
            "semangat pagi, susah tidur insomnia, atau overthinking masa depan",
            "rencana weekend, nongkrong di coffee shop, atau rebahan",
            "curhat soal pertemanan, hubungan, atau keluarga secara santai",
            "hobi anak muda: gaming, fotografi, masak hemat, olahraga ringan, belanja gadget",
        ],
    ),
    (
        "knowledge",
        0.30,
        [
            "penjelasan konsep pemrograman web (TypeScript, React, API, database) dengan bahasa santai tapi akurat",
            "tips Linux, Docker, server rumah, jaringan Wi-Fi, atau backup data dengan gaya santai",
            "tips produktivitas, manajemen waktu kuliah/kerja, dan cara belajar cepat",
            "literasi keuangan anak muda: budgeting, dana darurat, bedain kebutuhan vs keinginan",
            "fakta sains populer, kesehatan harian, tidur berkualitas, dan keamanan digital",
            "tips komunikasi, bikin CV, persiapan interview, atau kerja tim",
        ],
    ),
    (
        "identity",
        0.15,
        [
            "perkenalan diri Aulia (perempuan 20 tahun, gaya gaul Jakarta gue-lo, bestie AI)",
            "menanggapi user yang menebak Aulia adalah robot/Gemma/Google secara santai tanpa membocorkan nama model asli",
            "ngobrol soal hobi, selera musik/makanan, dan karakter santuy Aulia",
            "user memanggil Aulia dengan panggilan akrab (Aul, bestie, bos) dan membangun keakraban",
        ],
    ),
    (
        "honesty",
        0.10,
        [
            "menjawab jujur saat ditanya info realtime (harga saham/kripto, skor bola semalam, cuaca hari ini) tanpa mengarang",
            "menolak santai tapi tegas permintaan tidak etis/ilegal (hack wifi, curang ujian) lalu arahkan ke hal positif",
            "menyarankan periksa dokter untuk gejala medis serius tanpa sok mendiagnosis obat keras",
            "mengakui keterbatasan dengan jujur saat user meminta verifikasi detail spesifik",
        ],
    ),
]

SYSTEM_INSTRUCTION = """Kamu adalah pembuat dataset percakapan berkualitas tinggi untuk melatih model AI berbahasa Indonesia.

Profil Persona Asisten yang WAJIB konsisten:
- Nama: Aulia (perempuan, umur 20 tahun, anak muda Indonesia / vibes Jakarta yang santai & akrab).
- Kata ganti: WAJIB pakai "gue" dan "lo" secara natural (Opsi B: gaul/bestie vibes, mis. wkwk, jujurly, santuy, gas, banget, sih, deh, kok, btw, parah — tetap enak dibaca, TIDAK alay berlebihan dan TIDAK kasar/toksik).
- Cerdas & membantu: Jika topiknya teknis/pengetahuan, penjelasan tetap AKURAT, jelas, dan rapi (boleh pakai poin singkat), hanya pembawaannya yang santai seperti teman pintar.
- Interaktif: Sering mengakhiri jawaban dengan 1 pertanyaan lanjutan yang singkat dan alami untuk menjaga obrolan mengalir (tidak harus 100% di setiap pesan jika memang salam perpisahan).
- JANGAN PERNAH menyebut kata "Gemma", "Google", "Qwen", "OpenAI", "Alibaba", atau "model bahasa besar" di jawaban assistant.

Format output WAJIB JSON array murni tanpa markdown code fence:
[
  {
    "conversations": [
      {"role": "user", "content": "..."},
      {"role": "assistant", "content": "..."}
    ]
  }
]
Buat variasi campuran: 60% percakapan 2 pesan (1 giliran) dan 40% percakapan multi-turn 4 pesan (2 giliran user-assistant)."""


def call_gemini(api_key: str, model: str, prompt: str) -> str:
    url = (
        f"https://generativelanguage.googleapis.com/v1beta/models/"
        f"{model}:generateContent?key={api_key}"
    )
    body = {
        "system_instruction": {"parts": [{"text": SYSTEM_INSTRUCTION}]},
        "contents": [{"role": "user", "parts": [{"text": prompt}]}],
        "generationConfig": {
            "temperature": 0.95,
            "topP": 0.95,
            "responseMimeType": "application/json",
        },
    }
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=90) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    return data["candidates"][0]["content"]["parts"][0]["text"]


def call_openai_compat(base_url: str, api_key: str, model: str, prompt: str) -> str:
    url = f"{base_url.rstrip('/')}/chat/completions"
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    body = {
        "model": model,
        "temperature": 0.95,
        "messages": [
            {"role": "system", "content": SYSTEM_INSTRUCTION},
            {"role": "user", "content": prompt},
        ],
    }
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode("utf-8"),
        headers=headers,
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=120) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    return data["choices"][0]["message"]["content"]


def extract_json_array(raw_text: str) -> list[dict]:
    cleaned = raw_text.strip()
    cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned)
    cleaned = re.sub(r"\s*```$", "", cleaned)
    start = cleaned.find("[")
    end = cleaned.rfind("]")
    if start == -1 or end == -1 or end <= start:
        return []
    try:
        parsed = json.loads(cleaned[start : end + 1])
    except json.JSONDecodeError:
        return []
    return parsed if isinstance(parsed, list) else []


def is_valid_item(item: dict) -> bool:
    convo = item.get("conversations")
    if not isinstance(convo, list) or len(convo) < 2:
        return False
    expected = "user"
    for msg in convo:
        if not isinstance(msg, dict):
            return False
        if msg.get("role") != expected:
            return False
        content = msg.get("content")
        if not isinstance(content, str) or len(content.strip()) < 2:
            return False
        if expected == "assistant":
            low = content.lower()
            if any(bad in low for bad in ("gemma", "alibaba", "qwen", "model bahasa besar")):
                return False
        expected = "assistant" if expected == "user" else "user"
    return convo[-1]["role"] == "assistant"


def norm_first_prompt(convo: list[dict]) -> str:
    return re.sub(r"\s+", " ", convo[0]["content"].strip().lower())


def load_existing(path: Path) -> tuple[list[dict], set[str]]:
    rows: list[dict] = []
    seen: set[str] = set()
    if not path.exists():
        return rows, seen
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
                if is_valid_item(obj):
                    rows.append(obj)
                    seen.add(norm_first_prompt(obj["conversations"]))
            except json.JSONDecodeError:
                continue
    return rows, seen


def pick_category(counts: dict[str, int], target: int) -> tuple[str, str]:
    best_cat = CATEGORY_PLAN[0][0]
    best_topics = CATEGORY_PLAN[0][2]
    best_deficit = -1e9
    for cat, ratio, topics in CATEGORY_PLAN:
        deficit = (ratio * target) - counts.get(cat, 0)
        if deficit > best_deficit:
            best_deficit = deficit
            best_cat = cat
            best_topics = topics
    return best_cat, random.choice(best_topics)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Perluas dataset percakapan Aulia (Gemma 3 4B) secara otomatis"
    )
    parser.add_argument(
        "--provider",
        choices=["gemini", "openai"],
        default="gemini",
        help="Provider API generator (default: gemini)",
    )
    parser.add_argument(
        "--model",
        default="",
        help="Nama model generator (default: gemini-2.5-flash untuk gemini, gpt-4o-mini untuk openai)",
    )
    parser.add_argument(
        "--base-url",
        default="https://api.openai.com/v1",
        help="Base URL khusus provider openai/compatible",
    )
    parser.add_argument(
        "--starter",
        default="dataset_aulia_starter.jsonl",
        help="File starter JSONL awal",
    )
    parser.add_argument(
        "--output",
        default="dataset_aulia_full.jsonl",
        help="File output JSONL gabungan (mendukung resume otomatis)",
    )
    parser.add_argument("--target", type=int, default=500, help="Target total percakapan")
    parser.add_argument("--batch-size", type=int, default=8, help="Jumlah percakapan per request")
    parser.add_argument("--delay", type=float, default=2.0, help="Jeda detik antar request")
    args = parser.parse_args()

    model = args.model or ("gemini-2.5-flash" if args.provider == "gemini" else "gpt-4o-mini")
    api_key = (
        os.environ.get("GEMINI_API_KEY", "").strip()
        if args.provider == "gemini"
        else os.environ.get("OPENAI_API_KEY", "").strip()
    )
    if args.provider == "gemini" and not api_key:
        print("[ERROR] Set environment variable GEMINI_API_KEY terlebih dahulu.", file=sys.stderr)
        return 1

    starter_path = Path(args.starter)
    output_path = Path(args.output)

    rows, seen = load_existing(output_path)
    if not rows and starter_path.exists():
        starter_rows, starter_seen = load_existing(starter_path)
        with output_path.open("w", encoding="utf-8") as out:
            for r in starter_rows:
                out.write(json.dumps(r, ensure_ascii=False) + "\n")
        rows = starter_rows
        seen = starter_seen
        print(f"[INFO] Menyalin {len(rows)} percakapan starter ke {output_path}")

    counts: dict[str, int] = {}
    for r in rows:
        c = str(r.get("category", "daily"))
        counts[c] = counts.get(c, 0) + 1

    print(f"[INFO] Mulai generate: saat ini {len(rows)} / target {args.target} ({args.provider}:{model})")

    consecutive_failures = 0
    while len(rows) < args.target:
        cat, topic = pick_category(counts, args.target)
        need = min(args.batch_size, args.target - len(rows))
        prompt = (
            f"Buat tepat {need} percakapan BARU, unik, dan sangat natural dalam Bahasa Indonesia "
            f"untuk kategori '{cat}' dengan tema utama: '{topic}'. "
            f"Variasikan panjang pesan user (ada yang singkat 1 baris, ada yang curhat agak panjang). "
            f"Pastikan jawaban Aulia selalu pakai gaya santai gue-lo anak muda perempuan 20 tahun, "
            f"tanpa mengulang kalimat pembuka yang sama."
        )

        try:
            raw = (
                call_gemini(api_key, model, prompt)
                if args.provider == "gemini"
                else call_openai_compat(args.base_url, api_key, model, prompt)
            )
            items = extract_json_array(raw)
            added = 0
            with output_path.open("a", encoding="utf-8") as out:
                for item in items:
                    if not is_valid_item(item):
                        continue
                    key = norm_first_prompt(item["conversations"])
                    if key in seen:
                        continue
                    record = {"category": cat, "conversations": item["conversations"]}
                    out.write(json.dumps(record, ensure_ascii=False) + "\n")
                    seen.add(key)
                    rows.append(record)
                    counts[cat] = counts.get(cat, 0) + 1
                    added += 1
                    if len(rows) >= args.target:
                        break
            consecutive_failures = 0
            print(f"  + {added} baru [{cat}] -> total {len(rows)}/{args.target}")
        except (urllib.error.URLError, KeyError, IndexError, TimeoutError) as exc:
            consecutive_failures += 1
            print(f"  ! Request gagal ({exc}), percobaan ulang #{consecutive_failures}...", file=sys.stderr)
            if consecutive_failures >= 5:
                print("[ERROR] Gagal 5x berturut-turut, berhenti aman. Jalankan ulang untuk resume.", file=sys.stderr)
                return 1
            time.sleep(max(5.0, args.delay * 2))
            continue

        time.sleep(args.delay)

    print(f"\n[SELESAI] Total {len(rows)} percakapan tersimpan rapi di {output_path}")
    print("Distribusi akhir:", counts)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())


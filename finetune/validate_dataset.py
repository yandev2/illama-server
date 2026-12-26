#!/usr/bin/env python3
"""
Validator dataset JSONL untuk fine-tuning Gemma 3 4B (Persona Aulia).
Mengecek:
1. Validitas JSON per baris & struktur `conversations` / `messages`
2. Urutan peran valid (user -> assistant bergantian, tanpa teks kosong)
3. Deteksi kebocoran identitas bawaan ("Gemma", "Google", "Qwen", "model bahasa besar")
4. Deteksi duplikat pertanyaan user & statistik distribusi kategori + estimasi panjang token
"""

from __future__ import annotations

import argparse
import collections
import json
import re
import sys
from pathlib import Path

LEAK_PATTERNS = [
    re.compile(r"\bgemma\b", re.IGNORECASE),
    re.compile(r"\bgoogle\b.*\b(buat|kembang|latih|develop)", re.IGNORECASE),
    re.compile(r"\balibaba\s+cloud\b", re.IGNORECASE),
    re.compile(r"\bqwen\b", re.IGNORECASE),
    re.compile(r"\bmodel bahasa besar\b", re.IGNORECASE),
    re.compile(r"\blarge language model\b", re.IGNORECASE),
]

VALID_ROLES = {"system", "user", "assistant"}


def approx_tokens(text: str) -> int:
    # Estimasi konservatif ~3.5 karakter/token untuk Bahasa Indonesia
    return max(1, int(len(text) / 3.5))


def validate_file(path: Path) -> int:
    if not path.exists():
        print(f"[ERROR] File tidak ditemukan: {path}", file=sys.stderr)
        return 1

    errors: list[str] = []
    warnings: list[str] = []
    categories: collections.Counter[str] = collections.Counter()
    seen_first_prompts: dict[str, int] = {}
    total_rows = 0
    total_turns = 0
    max_est_tokens = 0
    over_2048 = 0

    with path.open("r", encoding="utf-8") as fh:
        for line_no, raw in enumerate(fh, start=1):
            line = raw.strip()
            if not line:
                continue
            total_rows += 1
            try:
                obj = json.loads(line)
            except json.JSONDecodeError as exc:
                errors.append(f"Baris {line_no}: JSON tidak valid ({exc})")
                continue

            if not isinstance(obj, dict):
                errors.append(f"Baris {line_no}: harus berupa objek JSON")
                continue

            convo = obj.get("conversations") or obj.get("messages")
            if not isinstance(convo, list) or len(convo) < 2:
                errors.append(
                    f"Baris {line_no}: field 'conversations' harus array minimal 2 pesan (user + assistant)"
                )
                continue

            cat = str(obj.get("category", "uncategorized"))
            categories[cat] += 1

            row_tokens = 0
            has_assistant = False
            prev_role: str | None = None
            first_user_norm: str | None = None

            for idx, msg in enumerate(convo):
                if not isinstance(msg, dict):
                    errors.append(f"Baris {line_no} pesan #{idx}: bukan objek")
                    continue
                role = msg.get("role")
                content = msg.get("content")
                if role not in VALID_ROLES:
                    errors.append(f"Baris {line_no} pesan #{idx}: role tidak valid '{role}'")
                    continue
                if not isinstance(content, str) or not content.strip():
                    errors.append(f"Baris {line_no} pesan #{idx}: content kosong")
                    continue

                if role == "system" and idx != 0:
                    errors.append(f"Baris {line_no} pesan #{idx}: role 'system' hanya boleh di indeks 0")
                if prev_role == role and role != "system":
                    warnings.append(
                        f"Baris {line_no} pesan #{idx}: role '{role}' berurutan ganda"
                    )
                prev_role = role

                if role == "user" and first_user_norm is None:
                    first_user_norm = re.sub(r"\s+", " ", content.strip().lower())
                if role == "assistant":
                    has_assistant = True
                    # Cek kebocoran identitas model bawaan di jawaban Aulia
                    if cat != "identity":
                        for pat in LEAK_PATTERNS:
                            if pat.search(content):
                                warnings.append(
                                    f"Baris {line_no} pesan #{idx}: potensi bocor identitas model ({pat.pattern})"
                                )
                                break

                row_tokens += approx_tokens(content)
                total_turns += 1

            if not has_assistant:
                errors.append(f"Baris {line_no}: tidak ada pesan role 'assistant'")

            if convo and isinstance(convo[-1], dict) and convo[-1].get("role") != "assistant":
                warnings.append(f"Baris {line_no}: percakapan tidak diakhiri oleh 'assistant'")

            if first_user_norm:
                if first_user_norm in seen_first_prompts:
                    warnings.append(
                        f"Baris {line_no}: prompt awal duplikat dengan baris {seen_first_prompts[first_user_norm]}"
                    )
                else:
                    seen_first_prompts[first_user_norm] = line_no

            max_est_tokens = max(max_est_tokens, row_tokens)
            if row_tokens > 2048:
                over_2048 += 1

    print("=" * 64)
    print(f"Ringkasan Validasi Dataset: {path.name}")
    print("=" * 64)
    print(f"Total percakapan  : {total_rows}")
    print(f"Total pesan/turn  : {total_turns}")
    print(f"Maks est. token   : ~{max_est_tokens} token (melebihi 2048: {over_2048})")
    print("Distribusi kategori:")
    for cat, count in categories.most_common():
        pct = (count / total_rows * 100.0) if total_rows else 0.0
        print(f"  - {cat:<15}: {count:>4} ({pct:5.1f}%)")

    if warnings:
        print(f"\n[PERINGATAN: {len(warnings)}]")
        for w in warnings[:20]:
            print(f"  ! {w}")
        if len(warnings) > 20:
            print(f"  ... dan {len(warnings) - 20} peringatan lainnya")

    if errors:
        print(f"\n[ERROR FATAL: {len(errors)}]")
        for e in errors[:20]:
            print(f"  x {e}")
        return 1

    if total_rows < 30:
        print("\n[TIPS] Jumlah percakapan masih sedikit (<30). Disarankan minimal 300-800 percakapan untuk hasil persona paling natural.")
    print("\nVALIDASI LULUS (0 error fatal)!")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Validasi file dataset JSONL Aulia (Gemma 3 4B)")
    parser.add_argument(
        "dataset",
        nargs="?",
        default="dataset_aulia_starter.jsonl",
        help="Path file JSONL yang akan divalidasi",
    )
    args = parser.parse_args()
    return validate_file(Path(args.dataset))


if __name__ == "__main__":
    raise SystemExit(main())


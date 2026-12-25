param(
  [string]$BaseUrl = "http://127.0.0.1:8083",
  [string]$ApiKey = $env:LLAMA_API_KEY
)

$ErrorActionPreference = "Stop"

$headers = @{ "Content-Type" = "application/json" }
if (-not [string]::IsNullOrWhiteSpace($ApiKey)) {
  $headers["Authorization"] = "Bearer $ApiKey"
}

Write-Host "1) Mengecek kesehatan server ($BaseUrl/health)..." -ForegroundColor Cyan
$health = Invoke-RestMethod -Uri "$BaseUrl/health" -Method Get
Write-Host ("   OK: " + ($health | ConvertTo-Json -Compress)) -ForegroundColor Green

Write-Host "2) Mengecek daftar model ($BaseUrl/v1/models)..." -ForegroundColor Cyan
$models = Invoke-RestMethod -Uri "$BaseUrl/v1/models" -Method Get -Headers $headers
Write-Host ("   OK: " + ($models.data | ForEach-Object { $_.id } | Out-String).Trim()) -ForegroundColor Green

Write-Host "3) Menguji percakapan sehari-hari multi-turn (konteks + jawaban & pertanyaan)..." -ForegroundColor Cyan
$payload = @{
  model       = "qwen3.5-2b"
  temperature = 0.7
  max_tokens  = 220
  messages    = @(
    @{
      role    = "system"
      content = "Kamu adalah asisten AI sehari-hari yang ramah dalam Bahasa Indonesia. Jawab jelas, ingat detail percakapan sebelumnya, dan akhiri dengan 1 pertanyaan lanjutan yang singkat."
    },
    @{
      role    = "user"
      content = "Halo! Namaku Ryan, aku baru saja memasang server rumah memakai laptop Ryzen 5 4500U."
    },
    @{
      role    = "assistant"
      content = "Halo Ryan! Keren sekali pakai laptop Ryzen 5 4500U sebagai server rumah karena hemat daya. Layanan apa saja yang sudah kamu jalankan di sana?"
    },
    @{
      role    = "user"
      content = "Siapa namaku dan CPU apa yang aku pakai? Lalu kasih 1 saran singkat perawatan server rumah dan 1 pertanyaan lanjutan."
    }
  )
} | ConvertTo-Json -Depth 6

$resp = Invoke-RestMethod -Uri "$BaseUrl/v1/chat/completions" -Method Post -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($payload))
$answer = $resp.choices[0].message.content

Write-Host "`n--- Balasan Qwen3.5-2B ---" -ForegroundColor Yellow
Write-Host $answer
Write-Host "--------------------------`n" -ForegroundColor Yellow
Write-Host "SMOKE TEST BERHASIL!" -ForegroundColor Green


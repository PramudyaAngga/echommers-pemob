<#
  SATU PERINTAH buat jalanin app + backend-nya sekaligus.

      .\dev.ps1                       # nyalain emulator (kalau belum hidup) + seed + flutter run
      .\dev.ps1 -Admin aku@gmail.com  # sekalian naikin akun itu jadi admin
      .\dev.ps1 -NoRun                # cuma siapin backend, app-nya jalanin sendiri
      .\dev.ps1 -Reset                # mulai dari nol: matiin emulator lalu nyalain lagi

  Kenapa begini: dulu ada dua terminal (emulator di satu, flutter run di
  terminal lain) plus flag --dart-define=USE_EMULATOR=true yang gampang lupa.
  Sekarang app-nya DEFAULT ke emulator (lihat lib/core/env.dart), jadi cukup
  skrip ini saja.

  Data uji (akun, pesanan, role admin) disimpan di .emulator-data dan dibaca
  lagi tiap emulator hidup. Emulator juga menyimpan saat kamu tutup pakai
  Ctrl+C di jendela "Emulator Firebase".
#>
[CmdletBinding()]
param(
  [string] $Admin = '',
  [switch] $NoRun,
  [switch] $Reset
)

Set-Location -Path $PSScriptRoot

$ProjectId = 'pemob-61501'
$DataDir   = Join-Path $PSScriptRoot '.emulator-data'
$Ports     = @(9099, 8090, 5001)          # auth, firestore, functions

function Test-PortAlive([int] $Port) {
  try {
    $client = New-Object System.Net.Sockets.TcpClient
    $client.Connect('127.0.0.1', $Port)
    $client.Close()
    return $true
  } catch {
    return $false
  }
}

function Test-EmulatorUp {
  foreach ($p in $Ports) { if (-not (Test-PortAlive $p)) { return $false } }
  return $true
}

# --- 1. Prasyarat: Java 21 (Firebase CLI butuh itu) ---------------------------
$env:FUNCTIONS_DISCOVERY_TIMEOUT = '120'
$jbr = 'C:\Program Files\Android\Android Studio\jbr'
if (Test-Path $jbr) {
  if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
    $env:JAVA_HOME = $jbr
    $env:PATH = "$jbr\bin;$env:PATH"
  }
}
if (-not (Get-Command java -ErrorAction SilentlyContinue)) {
  Write-Host "[!] Java tidak ketemu. Install JDK 21 atau Android Studio (bawa JBR)." -ForegroundColor Yellow
}

# --- 2. Emulator: matiin dulu kalau -Reset, nyalain kalau belum hidup ---------
if ($Reset) {
  Write-Host "[i] -Reset: mematikan emulator yang jalan..." -ForegroundColor Cyan
  foreach ($p in $Ports) {
    Get-NetTCPConnection -State Listen -LocalPort $p -ErrorAction SilentlyContinue |
      ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
  }
  Start-Sleep -Seconds 3
}

if (Test-EmulatorUp) {
  Write-Host "[i] Emulator sudah hidup (auth 9099, firestore 8090, functions 5001)." -ForegroundColor Green
} else {
  Write-Host "[i] Menyalakan emulator Firebase di jendela terpisah (minimized)..." -ForegroundColor Cyan
  $cmd = "firebase emulators:start --only auth,firestore,functions --project $ProjectId"
  if (Test-Path $DataDir) { $cmd += " --import='$DataDir'" }
  $cmd += " --export-on-exit='$DataDir'"
  Start-Process -FilePath 'powershell' `
    -ArgumentList @('-NoExit', '-Command', $cmd) `
    -WorkingDirectory $PSScriptRoot -WindowStyle Minimized
}

$deadline = (Get-Date).AddSeconds(240)
while (-not (Test-EmulatorUp)) {
  if ((Get-Date) -gt $deadline) {
    Write-Host "[x] Emulator tidak siap setelah 4 menit. Buka jendela 'Emulator Firebase' dan lihat errornya." -ForegroundColor Red
    exit 1
  }
  Start-Sleep -Seconds 3
  Write-Host "    ...menunggu emulator" -ForegroundColor DarkGray
}

# --- 3. Isi data katalog + config (aman diulang) ------------------------------
Write-Host "[i] Seed katalog & config..." -ForegroundColor Cyan
node tool/seed_emulator.mjs

# --- 3b. Akun demo (admin + pelanggan) biar ganti akun tinggal klik -----------
Write-Host "[i] Siapkan akun demo (admin@demo.test / pelanggan@demo.test)..." -ForegroundColor Cyan
node tool/seed_demo_accounts.mjs

# --- 4. Opsional: naikkan akun jadi admin ------------------------------------
if ($Admin -ne '') {
  Write-Host "[i] Naikkan $Admin jadi admin..." -ForegroundColor Cyan
  node tool/make_admin.mjs $Admin
}

# --- 5. Jalanin app-nya -------------------------------------------------------
if ($NoRun) {
  Write-Host "[ok] Backend siap. App-nya: flutter run -d chrome" -ForegroundColor Green
  exit 0
}

Write-Host "[i] flutter run -d chrome (tanpa flag apa pun)..." -ForegroundColor Cyan
flutter run -d chrome

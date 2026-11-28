# Jalankan app web yang nyambung ke Firebase emulator lokal.
#
# Kenapa pakai skrip ini: flag --dart-define itu COMPILE-TIME. Kalau lupa,
# app-nya nembak Firebase cloud yang Auth-nya masih mati karena billing, dan
# daftar/masuk gagal dengan pesan yang membingungkan.
#
# Pakai (PowerShell):
#   .\run_emulator.ps1
#
# Prasyarat: `firebase emulators:start --only auth,firestore,functions`
# sudah jalan di terminal lain (lihat README).

$env:FUNCTIONS_DISCOVERY_TIMEOUT = "120"
flutter run -d chrome --dart-define=USE_EMULATOR=true
# Video Booth 360

Aplikasi Flutter Android/iOS untuk operator rig 360: kamera HP, countdown dan cue remote, segmen speed, MP3, PNG transparan, render lokal, Google Drive dan QR.

Status pengujian: **[PROGRES.md](PROGRES.md)**. Keberhasilan build, uji perangkat nyata, OAuth dan iOS dilaporkan terpisah.

## Menjalankan pada laptop ini

SDK ada di `C:\dev\flutter` dan `C:\dev\android-sdk`. Dari folder proyek:

```powershell
.\scripts\flutter.ps1 devices
.\scripts\flutter.ps1 test
.\scripts\flutter.ps1 analyze
.\scripts\flutter.ps1 run --dart-define-from-file=config/google.json
.\scripts\flutter.ps1 build apk --debug --dart-define-from-file=config/google.json
```

Jika PowerShell menolak script, gunakan `powershell -ExecutionPolicy Bypass -File .\scripts\flutter.ps1 devices`. Hasil APK: `build\app\outputs\flutter-apk\app-debug.apk`.

APK terbaru versi 0.2.3: `build/app/outputs/flutter-apk/app-release.apk` (arm64, 23,2 MB, OAuth aktif, debug signing). Redmi Note 10S terakhir dipasang versi 0.2.2; versi 0.2.3 menunggu HP disambungkan. Untuk membangunnya kembali:

```powershell
.\scripts\flutter.ps1 build apk --release --target-platform android-arm64 --dart-define-from-file=config/google.json
```

Build tanpa OAuth tetap bisa digunakan offline. Untuk Google ikuti [panduan OAuth](docs/GOOGLE_OAUTH.md). Akun Drive asisten berbeda dari kredensial aplikasi mobile.

## Alur operator

Pada beberapa encoder, ukuran hasil perlu dibulatkan sesuai kemampuan hardware. Contohnya profil 1080p pada Redmi Note 10S menghasilkan 1088 × 1920. Versi 0.2.2 menerima pembulatan yang sesuai aturan encoder dan menampilkan ukuran aktual pada review; hasil yang turun resolusi tetap ditolak. Sesi lama berstatus gagal dapat dirender ulang lewat **Coba lagi**.

1. Buat event; pilih pola, durasi **sumber** per segmen, dan resolusi hasil 720p, 1080p, atau 4K. Hasil = jumlah (durasi sumber / speed).
2. Impor MP3; atur titik awal, volume, loop dan fade. Pilih PNG transparan rasio 9:16, idealnya sesuai resolusi hasil. 4K memerlukan dukungan kamera dan ruang lebih besar; jika sumber di bawah 4K, hasil diperbesar tanpa detail tambahan.
3. Hubungkan akun operator dan siapkan folder sesi. Folder event publik melalui link; pemilik link bisa melihat semua hasil event.
4. Pasang HP pada rig. Mulai countdown, tekan remote motor saat cue. Rekaman berhenti otomatis.
5. Review dan bagikan MP4 lokal. QR folder bisa dipakai sebelum upload; QR video aktif setelah ukuran/checksum cocok.
6. Biarkan aplikasi di depan hingga upload selesai. Upload dicoba ulang saat jaringan pulih, pekerjaan terputus dipulihkan saat aplikasi dibuka lagi.

Siapkan slot QR selagi online; tambah dari halaman event bila habis. Tanpa slot saat offline, video tetap tersimpan dan QR menyusul ketika online. Klip terputus bisa diekspor sebagai rekaman asli. Jangan uninstall/hapus data sebelum mengambil video lokal yang dibutuhkan.

### Efek dan identitas Arfaka (0.2.x, Android)

Di **Pengaturan event → Efek video**, aktifkan **Boomerang** untuk memutar hasil pola maju, kemudian seluruh hasil tersebut mundur sekali. Contoh hasil pola 8 detik menjadi 16 detik; durasi rekam tetap 7 detik. Urutan segmen pada bagian mundur mengikuti pembalikan hasil akhir, termasuk pola yang tidak simetris. MP3 tetap maju, diulang bila perlu, dengan fade pada awal/akhir keseluruhan video. Suara kamera hanya pada bagian maju.

Filter **Original, Warm, Cool, Vivid, Hitam putih** memiliki pengatur intensitas. Filter diterapkan sebelum PNG sehingga warna frame/logo tetap asli. Efek terlihat pada hasil render, belum di preview kamera. Pengaturan tersimpan per event dan disalin ke setiap sesi; event lama tetap Original tanpa boomerang.

Mulai 0.2.1, boomerang merender tahap maju sebagai frame mandiri (all-intra), menyusun frame maju + mundur dalam satu track MP4 tanpa decode/encode per frame, lalu mengekspor video akhir dengan kompresi normal dan musik. Ini menggantikan jalur reverse 0.2.0 yang terbukti freeze pada klip lebih panjang. Durasi reverse memakai cadence 30 fps dengan pengulangan frame bila sumber slow memiliki lebih sedikit frame unik. Metadata rotasi dipertahankan. Encoder yang tidak mendukung frame mandiri akan ditolak dengan pesan, bukan menghasilkan video rusak.

Pada Redmi, contoh 720p hasil 5 detik turun dari 20–26 detik menjadi sekitar 5,2 detik render. Sesi nyata 1080p hasil 28 detik dengan MP3/PNG/filter/audio kamera memerlukan sekitar 34,3 detik. Waktu bergantung durasi, resolusi, efek dan kondisi HP; belum dijamin real-time. Kebutuhan ruang sementara lebih besar karena all-intra. Batas hasil 180 detik sudah termasuk reverse. Android tetap harus aktif selama proses.

Untuk memperbaiki hasil lama, buka sesi → **Buat versi dengan titik awal berbeda** → biarkan titik awal semula → **Render versi baru**. Rekaman asli dipakai kembali; hasil lama tetap menjadi riwayat. Fitur ini membutuhkan sedikit durasi cadangan pada rekaman asli.

Logo di beranda dan ikon APK bersumber dari gambar pemilik, lihat [aset merek](assets/brand/README.md). Implementasi efek iOS ditunda bersama build iOS; renderer Swift menolak opsi ini secara eksplisit.

## Struktur

- `lib/domain`, `lib/data`: preset, snapshot sesi, SQLite dan media lokal.
- `lib/services`: renderer, OAuth, upload resumable dan antrean.
- `lib/ui`: layar operator.
- `android/.../BoothRenderer.kt`: Media3 Transformer.
- `ios/Runner/BoothRenderer.swift`: AVFoundation.
- `test`: durasi, penyimpanan, server Drive tiruan, alur layar.
- `integration_test`: kamera/render perangkat nyata. Ikuti [prosedur perangkat](docs/DEVICE_TEST.md).

## iOS dan distribusi

Di Mac dengan Flutter/Xcode, jalankan `flutter pub get`, isi OAuth, jalankan `dart run scripts/configure_google.dart`, pilih Signing Team di `ios/Runner.xcworkspace`, lalu `flutter run --dart-define-from-file=config/google.json`. Swift belum dikompilasi pada Windows.

Target Android API 24+ dan iOS 15+. FPS/encoder bergantung HP. Slow 0,5x dari sumber 30 fps berisi 15 frame unik/detik; tidak ada interpolasi AI. Debug APK dan release dengan debug signing saat ini untuk pengujian, belum untuk publikasi toko aplikasi.

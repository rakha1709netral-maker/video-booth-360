# Google Drive operator

OAuth Web dan Android sudah dibuat pada proyek **video booth 360** dan ID Web sudah disimpan dalam `config/google.json`. Pada 7 Oktober 2026, uji Redmi **lulus**: login akun asli, folder publik, upload/resume tanpa duplikasi, dan unduhan anonim 5.811.162 byte dengan MD5 yang cocok. Bukti: `drive-live-retry.log`. Client iOS belum tersedia.

Koneksi Gmail/Drive di asisten tidak menjadi OAuth untuk APK. Tidak ada token akun asisten di aplikasi.

**Kendala awal yang sudah teratasi:** pengguna melihat `403 access_denied` dengan pesan bahwa aplikasi masih diuji dan hanya penguji yang disetujui boleh mengakses. Menambahkan akun operator melalui **Google Auth Platform → Audience → Test users → Add users → Save** menyelesaikan kendala. Email dukungan/developer contact saja belum memberikan akses sebagai test user. Untuk akun operator tambahan selama mode Testing, lakukan langkah yang sama. Lihat [pengaturan consent screen Google](https://developers.google.com/workspace/guides/configure-oauth-consent).

## Google Cloud Console

1. Buka proyek operator di [Google Cloud Console](https://console.cloud.google.com/). Aktifkan **Google Drive API**.
2. Konfigurasikan Google Auth Platform: nama aplikasi, email dukungan, audience External untuk Gmail pribadi. Dalam mode Testing tambahkan akun operator sebagai test user.
3. Tambahkan scope `https://www.googleapis.com/auth/drive.file`. Aplikasi membuat folder event sendiri dan mengelola berkas buatannya. Menempelkan link folder Drive lama belum didukung; membutuhkan pemilihan/otorisasi folder tambahan.
4. Buat OAuth client **Web application**. Salin Client ID ke `GOOGLE_WEB_CLIENT_ID` sebagai serverClientId. Jangan memasukkan client secret atau token akses ke aplikasi.
5. Buat OAuth client **Android** pada proyek yang sama:
   - Package: `id.booth360.videobooth`
   - SHA-1 debug laptop ini: `F5:55:E3:00:D2:3E:AA:14:CD:F9:1A:76:87:F5:9B:84:FE:D4:56:77`
   - Client ID Android didaftarkan di Cloud. Konfigurasi Dart menggunakan ID **Web**.
6. Untuk iPhone buat OAuth client **iOS**, bundle ID `id.booth360.videobooth`, isi `GOOGLE_IOS_CLIENT_ID`.

Rujukan: dokumentasi resmi plugin [Android](https://pub.dev/packages/google_sign_in_android#integration), [iOS](https://pub.dev/packages/google_sign_in_ios#ios-integration), dan [scope Drive](https://developers.google.com/workspace/drive/api/guides/api-specific-auth).

## Build

Pada laptop ini `config/google.json` sudah terisi. Pada checkout baru, salin `config/google.example.json` menjadi `config/google.json`, isi ID, lalu dari root proyek:

```powershell
& C:\dev\flutter\bin\dart.bat run scripts/configure_google.dart
.\scripts\flutter.ps1 build apk --debug --dart-define-from-file=config/google.json
```

Di Mac: `dart run scripts/configure_google.dart`, kemudian `flutter run --dart-define-from-file=config/google.json`. Script membuat `ios/Flutter/Google.xcconfig` untuk URL scheme. Kedua konfigurasi lokal diabaikan Git.

Sertifikat release berbeda: daftarkan SHA-1 release/Play App Signing sebelum distribusi. Build release saat ini masih menggunakan debug signing; belum untuk toko aplikasi.

## Uji akun asli

- Login operator, siapkan folder event. Aplikasi membuat izin anyone/reader dan memverifikasinya. Larangan public sharing dari organisasi ditampilkan sebagai kegagalan.
- Scan QR folder dari HP lain tanpa login operator. Folder mungkin kosong sebelum upload.
- Rekam/render/upload. QR video aktif setelah ukuran dan checksum cocok. Unduh dan putar MP4 dari HP klien.
- Putuskan jaringan saat upload; sambungkan kembali. Tutup/buka aplikasi. Pastikan file tidak ganda.

Upload mengikuti [resumable upload Drive](https://developers.google.com/workspace/drive/api/guides/manage-uploads), memakai file ID tetap, offset dari server, dan verifikasi ukuran/MD5. Tes lokal menggunakan server tiruan; hasilnya bukan bukti upload akun nyata.

Uji langsung tersedia di `integration_test/drive_live_test.dart`. Uji ini membuat video sintetis tanpa rekaman kamera, membuat folder publik khusus pengujian, memutus respons satu chunk, melanjutkan upload tanpa menggandakan file, dan memeriksa unduhan anonim dengan MD5. Operator perlu menyelesaikan layar izin Google pada HP:

```powershell
.\scripts\flutter.ps1 test integration_test/drive_live_test.dart -d 3f6b208b0013 --no-uninstall --dart-define-from-file=config/google.json
```

Setelah integration test, bangun dan pasang kembali aplikasi normal dari `lib/main.dart`. Jangan uninstall: data rekaman lokal akan ikut terhapus.

# Uji perangkat

Catat model/OS, durasi render, performa, dan hasil video. Build APK berhasil bukan bukti kamera/renderer bekerja.

## Android

Aktifkan USB debugging, gunakan kabel data, buka kunci layar, dan terima dialog izin RSA. `adb devices -l` harus menampilkan `device`, bukan `unauthorized`.

```powershell
.\scripts\flutter.ps1 devices
.\scripts\flutter.ps1 run
# Tes kamera 12 detik dan tiga komposisi native:
.\scripts\flutter.ps1 test integration_test\device_media_test.dart -d ID_PERANGKAT --no-uninstall
```

Tes integrasi menyimpan klip/output pada direktori `device-test-*` terpisah. Jangan uninstall atau hapus data sebelum mengekspor video yang dibutuhkan.

## Penerimaan operator

1. Mulai 30 fps, countdown 5 dan cue 3. Pastikan cue remote serta auto stop benar.
2. Tiga preset default: sumber 7s -> hasil 8s; sumber 6s -> hasil 9s; sumber 10s -> hasil 14s. Ubah satu segmen dan cocokkan hitungan.
3. Periksa MP4 1080x1920, sekitar 30 fps, durasi dalam satu frame (34ms), urutan speed benar.
4. Uji MP3 pendek dengan loop, titik awal, volume, fade. Dengarkan sampai akhir tanpa ekor panjang atau hening tidak terduga. Ulangi tanpa musik dan dengan audio kamera.
5. Gunakan PNG transparan dengan tanda atas/bawah berbeda. Periksa orientasi dan overlay sepanjang video.
6. Ulangi 10 sesi; catat panas, crash, waktu render dan ruang kosong. Uji panggilan/interupsi. Rekaman yang sudah difinalisasi harus tetap tersimpan.
7. Uji 60 fps setelah 30 fps berhasil; periksa FPS sumber nyata. Tidak ada interpolasi frame AI.
8. Selesaikan [OAuth](GOOGLE_OAUTH.md); uji QR publik sebelum/sesudah upload, putus jaringan, restart, serta tidak ada file ganda. Unduh dan putar dari HP klien.

## iOS

Build di Mac/Xcode dengan Signing Team lalu lakukan prosedur sama pada iPhone. Periksa rotasi dan PNG. Render/upload berjalan saat aplikasi aktif; pekerjaan dipulihkan saat dibuka kembali.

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

## Boomerang dan filter Android (fixture sintetis)

Build/install **debug** terlebih dahulu dengan `adb install -r` supaya `run-as` tersedia. Jangan uninstall. Fixture berikut tidak mengandung rekaman pengguna; FFmpeg hanya alat tes di laptop, tidak menjadi dependensi APK.

```powershell
$ffmpeg = '.tooling/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe'
$adb = 'C:/dev/android-sdk/platform-tools/adb.exe'
& $ffmpeg -y -f lavfi -i 'testsrc2=size=720x1280:rate=30:duration=3' -f lavfi -i 'sine=frequency=440:duration=3' -c:v libx264 -preset ultrafast -crf 16 -pix_fmt yuv420p -c:a aac -shortest .tooling/effects-source.mp4
& $ffmpeg -y -f lavfi -i 'sine=frequency=660:duration=1' .tooling/effects-music.mp3
& $adb push .tooling/effects-source.mp4 /data/local/tmp/effects-source.mp4
& $adb push .tooling/effects-music.mp3 /data/local/tmp/effects-music.mp3
& $adb shell run-as id.booth360.videobooth cp /data/local/tmp/effects-source.mp4 files/effects-source.mp4
& $adb shell run-as id.booth360.videobooth cp /data/local/tmp/effects-music.mp3 files/effects-music.mp3
.\scripts\flutter.ps1 test integration_test/effects_device_test.dart -d ID_PERANGKAT --no-uninstall --dart-define-from-file=config/google.json
powershell -ExecutionPolicy Bypass -File scripts/verify_effects.ps1
```

Hasil terisolasi di `files/effects-test` pada HP dan `test-artifacts/effects` pada laptop. Verifier memeriksa urutan frame reverse terhadap render maju, mono + PNG berwarna/orientasi, serta musik/audio kamera pada bagian reverse. Integration test memeriksa durasi/resolusi 720p/4K dan cancel/recovery. 4K di tes efek menggunakan sumber sintetis 720p yang diperbesar; uji kamera 4K asli ada di `resolution_device_test.dart`.

Setelah tes, pasang kembali APK normal `lib/main.dart` dengan `adb install -r`. Jika membangun release setelah integration test, jalankan tanpa `--no-pub` untuk menyegarkan daftar plugin.

### Regresi reverse panjang (0.2.1)

Untuk laporan freeze dengan sesi yang sudah ada, `effects_device_test.dart` menerima `--dart-define=REGRESSION_JOB=ID_SESI`. Input sesi dibaca dari store operator dan disalin ke store tes; tidak ada upload/penggantian hasil operator. Output `real-forward` dan `real-boom` kemudian diperiksa lokal:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/verify_reverse_frames.ps1 -Forward PATH_FORWARD.mp4 -Boomerang PATH_BOOMERANG.mp4
.\scripts\flutter.ps1 test integration_test/reverse_playback_test.dart -d ID_PERANGKAT --no-uninstall --dart-define-from-file=config/google.json
```

Verifier membandingkan setiap frame reverse setelah normalisasi 30 fps; toleransi ±2 frame mencakup pembulatan VFR. Uji juga file lama yang dilaporkan rusak dan pastikan verifier menolaknya. Playback regression memakai hasil sesi 28 detik yang sudah ada di store tes, menguji halaman review asli dari sebelum transisi hingga akhir dengan screenshot/pixel delta. Screenshot hanya tersimpan lokal; jangan unggah media operator sebagai fixture publik.

### Encoder MediaTek / kamera depan (0.2.2)

Redmi Note 10S dapat menyesuaikan profil 1080p menjadi 1088 × 1920 mengikuti alignment encoder. Aplikasi menerima pembulatan ke atas hanya sesuai alignment encoder final yang dilaporkan Android; resolusi lebih rendah tetap ditolak. Resolusi aktual disimpan pada sesi dan ditampilkan di review.

```powershell
.\scripts\flutter.ps1 test integration_test/reported_render_test.dart -d ID_PERANGKAT --no-uninstall --dart-define-from-file=config/google.json --dart-define=REGRESSION_JOB=ID_SESI --dart-define=EXPECTED_1080_WIDTH=1088
.\scripts\flutter.ps1 test integration_test/operator_capture_test.dart -d ID_PERANGKAT --no-uninstall --dart-define-from-file=config/google.json --dart-define=TEST_FRONT=true --dart-define=TEST_BOOMERANG=true --dart-define=TEST_FPS=30 --dart-define=EXPECTED_1080_WIDTH=1088
```

Tes laporan menyalin input ke `files/reported-render-test`, menguji maju, boomerang dan 720p tanpa upload. Tes kamera memakai event lokal terisolasi dan memilih kamera depan melalui tombol aplikasi. Nilai `EXPECTED_1080_WIDTH` adalah ekspektasi perangkat yang diuji, bukan perubahan preset. Tetap periksa seluruh frame dengan verifier: metadata durasi/resolusi saja pernah lolos saat sebagian sample kosong. Renderer 0.2.2 memakai FrameworkMuxer Android; container dapat memiliki tambahan hingga 50 ms untuk padding AAC, sedangkan track video dibatasi sesuai resep.

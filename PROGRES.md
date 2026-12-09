# Progres Video Booth 360

## Migrasi storage ke server sendiri — 9 Desember 2026

- Dipilih arsitektur server utama tanpa Google login/Google Drive untuk QR client. Google Drive tidak dipakai lagi sebagai jalur playback.
- Audit server: Docker aktif, Cloudflare Tunnel aktif, Nginx tidak aktif, CasaOS gateway memakai port 80, tunnel memakai port 443. Storage `/DATA/MediaStorage` memiliki sekitar 264 GB kosong. RAM fisik sekitar 1,8 GiB dengan swap 4 GiB.
- Subdomain yang disiapkan: `booth.rakhayuda.my.id`; port lokal baru: `127.0.0.1:8090`. Route Cloudflare belum diterapkan pada sesi ini.
- Backend baru ada di `server/`: Node.js HTTP service, Dockerfile, Docker Compose, upload resumable berbasis `Content-Range`, streaming MP4 dengan HTTP Range, halaman video publik, daftar event, token acak, dan penghapusan otomatis setelah 60 hari.
- Volume produksi ditetapkan ke `/DATA/MediaStorage/video-booth`. Backend tidak melakukan transcoding; render tetap dilakukan di HP.
- Uji lokal backend lulus: pembuatan slot, upload dua chunk, respons final ready, halaman event, dan streaming `206 Partial Content`.
- Prompt deployment untuk agent server tersedia di `server/DEPLOY_PROMPT.md`. Container `video-booth-api` sudah hidup di host port 8091, health check lokal dan HTTPS publik lulus, pembuatan slot serta upload uji 16 byte juga lulus. DNS lokal server masih timeout pada `127.0.0.53`, tetapi Cloudflare DNS publik dan tunnel lulus menggunakan `curl --resolve`.
- APK Android server storage diberi versi `0.2.7+10`. Workflow `.github/workflows/android-server.yml` menjalankan `flutter analyze` dan build APK release sebelum artifact diunggah.

## HANDOFF iOS / Codemagic — 7 November 2026

- Repository GitHub proyek: `https://github.com/rakha1709netral-maker/video-booth-360`.
- Commit Android terakhir yang sudah dikirim ke GitHub: `f4bcab2`; tag: `v0.2.6`.
- Codemagic sudah terhubung ke repository tersebut. Workflow `Default Workflow` sudah disimpan dengan platform **iOS** aktif. Build belum dijalankan.
- Pendaftaran Apple Developer sedang berlangsung. Agreement Apple sudah dibuka/disetujui dan halaman berikutnya adalah `developer.apple.com/enroll/app` yang meminta melanjutkan enrollment melalui aplikasi Apple Developer di iPhone/iPad/Mac.
- Langkah pengguna berikutnya: buka aplikasi **Apple Developer** di iPhone, masuk ke tab **Account**, login dengan Apple Account yang sama, lalu lanjutkan enrollment. Jika tidak memakai aplikasi, halaman menyediakan tautan **Continue enrollment on the web**.
- Setelah membership Apple Developer aktif, tahap berikutnya adalah membuat App Store Connect API key untuk Codemagic, menghubungkan Apple Developer Portal, membuat App ID `id.booth360.videobooth`, lalu menyiapkan OAuth Google tipe iOS. Jangan menjalankan build iOS sebelum signing dan OAuth iOS disiapkan.
- Jangan menganggap login Google/GDrive yang sudah ada di iPhone menggantikan konfigurasi OAuth iOS aplikasi; aplikasi tetap memerlukan iOS Client ID dan URL scheme Google.

Diperbarui: 9 Oktober 2026 (Asia/Jakarta). Status: APK Android 0.2.6 dengan animasi loading logo transparan sudah dipasang dan diperiksa di Redmi Note 12 Pro 4G; Redmi Note 10S belum tersambung pada sesi ini.

## Loading logo transparan / 0.2.6

- Ditambahkan `assets/brand/arfaka-loading-mark.png`: mark Arfaka berupa huruf A dan garis cyan, hijau, kuning. Latar putih sumber dihilangkan menjadi transparansi tanpa mengubah aset sumber.
- Saat aplikasi dibuka, splash Android dan layar Flutter memakai latar gelap `#101718` agar tidak terjadi flash putih. Mark terungkap dari kiri ke kanan lalu berhenti dengan scale halus; tidak ada teks atau spinner tambahan.
- Bootstrap menunggu inisialisasi storage, antrean, dan autentikasi serta durasi tampilan minimum 900 ms. Setelah siap, aplikasi masuk ke halaman utama seperti biasa.
- APK arm64 release `versionName=0.2.6`, `versionCode=9` berhasil dibangun dan dipasang ulang dengan `adb install -r` di Redmi Note 12 Pro 4G tanpa menghapus data operator. Pemeriksaan screenshot startup menunjukkan mark tampil di tengah layar dan tanpa kotak putih.
- APK 24.873.056 byte, SHA-256 `4CBE3792C825420050EB6A01F88586D24E3025596C68944240FC4B0781E35648`; arsip: `.tooling/releases/v0.2.6/Arfaka-Video-Booth-360-v0.2.6.apk`.

## Kompatibilitas dua HP / 0.2.4

- Redmi Note 12 Pro 4G (`2209116AG`, `3f6b208b0013`) dan Redmi Note 10S (`M2101K7BNY`, `BQKJKJVWNNTOINPZ`) terhubung dan diuji. APK 0.2.3 sebelumnya dapat dipasang dan diluncurkan di keduanya.
- Uji rekaman pendek 0.2.3 lulus di kedua HP. Akan tetapi, render ulang sesi asli Note 10S dengan kamera depan, 1080p, MP3, dan boomerang 37 detik menghasilkan MP4 yang metadata durasinya benar tetapi sebagian frame akhir rusak (`redmi10s-v023-frames.log`). Salinan file sama persis dengan keluaran di HP menurut SHA-256; ini bukan kesalahan transfer. Hasil tersebut **tidak dianggap lulus**.
- Paket video rusak mulai muncul pada sekitar detik 34,5 dan beberapa berisi payload nol. Tahap akhir boomerang 1080p pada model Note 10S ini kini memilih encoder AVC perangkat lunak. Resolusi 720p dan perangkat lain tetap memakai pilihan encoder sebelumnya. Setelah export, setiap sampel video hasil diperiksa agar payload kosong menyebabkan render gagal sebelum sesi dapat ditandai siap/diunggah.
- Regresi sesi asli di store tes lokal terisolasi **lulus** (`redmi10s-verified-render.log`): forward 1088×1920 / 18.539 ms / 7,10 detik; boomerang 1080×1920 / 37.035 ms / 62,06 detik; 720p forward 720×1280 / 18.539 ms / 6,79 detik. Encoder perangkat lunak lebih lambat untuk boomerang panjang, tetapi hasil sekitar 18,8 MB dibanding keluaran rusak sebelumnya sekitar 35,7 MB.
- Verifikasi FFmpeg membaca seluruh video dan membandingkan **555 pasangan frame reverse**: mean selisih RGB 3,36/255; P95 3,99/255; tidak ada run frame identik (`redmi10s-verified-frames.log`). Track audio dan video terdeteksi. Pemeriksaan di aplikasi hanya mendeteksi payload kosong, sehingga verifier seluruh frame tetap dipakai untuk penerimaan rilis.
- Dengan kode 0.2.4, uji nyata di Redmi Note 12 Pro lulus: countdown, kamera 30 fps, render 8 detik, status `ready` (`redmi12-v024-capture.log`). Uji kamera depan Note 10S dengan boomerang juga lulus: sumber 7.941 ms/30 fps, hasil 16.000 ms, status `ready` (`redmi10s-v024-capture.log`). Semua 22 tes lokal lulus (`v024-unit.log`); analisis Flutter bersih (`v024-analyze.log`).
- Release APK arm64 0.2.4 (`versionCode=7`) terpasang dengan `adb install -r` di kedua HP; `MainActivity` tampil di foreground tanpa crash. Android OAuth SHA-1 tetap `F5:55:E3:00:D2:3E:AA:14:CD:F9:1A:76:87:F5:9B:84:FE:D4:56:77`.
- APK rilis 24.279.192 byte, SHA-256 `18D179D3A1DA07E2EC7B59DA2FB92C3AD50E038AB6D0089DA3A5AA8198EC5197`; arsip: `.tooling/releases/v0.2.4/Arfaka-Video-Booth-360-v0.2.4.apk` (`v024-release.log`). Penandatanganan masih Android Debug, sesuai konfigurasi OAuth pengujian; belum signing distribusi Play Store.
- Semua uji memakai salinan media lokal terpisah, tanpa upload Drive atau perubahan file sesi operator. Uji panjang 1080p membuktikan alur lokal di Note 10S; uji Drive tidak diulang.

## Penghapusan media lokal / 0.2.5

- Tombol hapus dengan konfirmasi tersedia untuk setiap sesi/video pada daftar event dan antrean. Saat menghapus event, seluruh sesi serta rekaman/render lokal ikut dibersihkan.
- File sumber yang masih dipakai sesi lain dan musik/frame yang masih dipakai event atau sesi lain dipertahankan. Penghapusan diblokir selama rekam, render, atau upload aktif agar antrean tidak kehilangan file yang sedang digunakan.
- Hapus dari aplikasi hanya membersihkan salinan di HP. Video, folder publik, dan QR yang sudah ada di Drive tidak dihapus; penjelasan ini ditampilkan saat konfirmasi.
- Lokasi lokal: `${applicationSupportDirectory}/booth360/captures/`. Android memakai `filesDir`; pada Redmi polanya `/data/user/0/id.booth360.videobooth/files/booth360/captures/`. Folder ini privat dan tidak tampil di Galeri. Layar Pengaturan menampilkan path aktual; tombol **Bagikan / simpan MP4** menyalin hasil ke lokasi yang dipilih.
- `flutter analyze` bersih (`delete-analyze-final.log`). APK arm64 0.2.5 build 8 berhasil dibuat (`delete-release.log`), 24.410.320 byte, SHA-256 `44C96B3876BF91A675B96F39696799CFFB0AC047A539DCF075D0D27E83839D56`. SHA-1 OAuth tetap `F5:55:E3:00:D2:3E:AA:14:CD:F9:1A:76:87:F5:9B:84:FE:D4:56:77`. Arsip: `.tooling/releases/v0.2.5/Arfaka-Video-Booth-360-v0.2.5.apk`.
- APK dipasang dengan `adb install -r` tanpa uninstall atau menghapus data di kedua HP. Redmi Note 12 Pro dan Redmi Note 10S (`M2101K7BNY`) melaporkan `versionName=0.2.5`, `versionCode=8`, dan `MainActivity` tampil di foreground. Data event operator tidak dihapus.

## Pengaturan event 0.2.3

- Form panjang sekarang punya pintasan 1 Pola, 2 Musik, 3 Tampilan, 4 Kamera. Ringkasan durasi rekaman dan video hasil beserta tombol Simpan selalu terlihat di bawah.
- Label bagian disederhanakan dan diuji pada layar 360 × 800. Screenshot acuan `test/goldens/event_editor.png` diperbarui setelah diperiksa visual. Tes pembuatan event dan perubahan durasi lulus; `flutter analyze` tanpa temuan.
- Musik sebagai panduan saat rekaman dan boomerang per bagian sedang dibahas sebagai langkah berikutnya; belum menjadi perilaku aplikasi 0.2.3.
- APK arm64 0.2.3 build 6 selesai dalam 355,9 detik (24.279.192 byte; `event-ui-release.log`). Seluruh 22 tes lulus tanpa mode pembaruan golden (`event-ui-test.log`). Redmi tidak terhubung pada sesi ini, sehingga APK belum dipasang di perangkat.

## Kompatibilitas Redmi Note 10S / 0.2.2

- Release arm64 dibangun dalam 339,1 detik (`note10s-release.log`), ukuran 24.278.824 byte / 23,2 MB. `adb install -r` menghasilkan `Success`, tanpa uninstall. Paket perangkat terverifikasi `versionName=0.2.2`, `versionCode=5`; peluncuran `Status: ok`, dilanjutkan pemilih akun Google. Sesi lama yang gagal dapat dicoba ulang dari tombol **Coba lagi**.
- Perangkat `M2101K7BNY` (rosemary), Android 13. Sesi gagal `e7c9ae3a-2457-4595-8717-9a1269483ca6`: sumber 17.128 ms / 30 fps, event 1080p dengan MP3 dan boomerang 37 detik. Error tersimpan: `Resolusi hasil tidak cocok dengan profil event (1088 x 1920).` Render selesai, tetapi validasi ukuran terlalu ketat.
- Renderer kini mengembalikan alignment encoder final dalam orientasi tampilan. Validasi menerima ukuran persis atau pembulatan ke atas sesuai alignment tersebut (pangkat dua, maksimum 64); tidak menerima penurunan resolusi atau toleransi piksel sembarang. Kemampuan encoder tidak diketahui tetap mengharuskan ukuran persis. Ukuran aktual disimpan di sesi dan tampil pada halaman review.
- Pemeriksaan penuh menemukan masalah tambahan pada hasil tes penulis MP4 Media3: metadata menyatakan 959 sample tetapi sebagian sample kosong/tidak terbaca. Percobaan mematikan fallback ukuran maupun memakai fallback bawaan sama-sama pernah menghasilkan kasus ini; pemaksaan ukuran tidak ditetapkan sebagai penyebab tunggal. Penulis MP4 diganti ke `FrameworkMuxer` Android, dengan batas durasi video/audio tetap diberlakukan. Batas validasi durasi container menjadi 50 ms untuk padding paket AAC; durasi track video tetap mengikuti resep.
- **Regresi final lulus** (`note10s-native-final.log`): maju 1088×1920 / 18.539 ms / 6,80 dtk render; boomerang 1088×1920 / 37.035 ms / 25,61 dtk; 720×1280 / 18.539 ms / 7,73 dtk. Selisih container 35–39 ms berasal dari audio; target video 18,5/37 detik.
- **555 pasangan frame reverse lulus** (`note10s-native-frames.log`): mean selisih RGB 0,709/255, P95 1,038/255, tidak ada run frame identik pada reverse. Percobaan sebelumnya yang hanya lolos metadata bukan bukti final: `note10s-regression.log`, `note10s-alignment.log`; verifier keduanya mendeteksi ketidaklengkapan frame.
- Input operator hanya disalin ke store tes lokal; tidak ada upload pengujian atau penggantian sesi asli. `reported_render_test.dart` dapat dipakai ulang dengan ID sesi. Tes kamera depan memilih lensDirection.front melalui UI, memakai countdown dan queue lokal terisolasi.
- **Kamera depan final lulus** (`note10s-camera-final.log`): sumber 8.141 ms, 30 fps, boomerang 16.000 ms, status `ready`. Preview lama dilepas sebelum controller ditutup saat ganti lensa, memperbaiki race `Disposed CameraController` yang tertangkap tes. Screenshot review diperiksa: ukuran aktual 1088 × 1920 terbaca dan video tampil.
- Pemeriksaan final: **22 tes lulus**, analisis Flutter tanpa temuan (`note10s-unit-release.log`, `note10s-analyze-release.log`). Backsound pada reverse detik 20–25 terdeteksi mean -17,8 dB / peak -5,8 dB. Uji antrean event panjang dan perangkat lain dengan penulis MP4 baru belum dilakukan.

## Perbaikan freeze dan performa 0.2.1

- APK release arm64 berhasil dibangun (23,2 MB, `reverse-release.log`). Instalasi `adb install -r` menghasilkan `Success`; perangkat mengonfirmasi `versionName=0.2.1`, `versionCode=4`. Peluncuran `Status: ok`, lalu menampilkan pemilih akun Google. Analisis Flutter bersih (`reverse-analyze.log`).
- Salinan hasil sesi bermasalah yang sudah diperbaiki tersedia di HP: `Download/Arfaka-Test-234638-fixed.mp4`. File sesi lama tetap dipertahankan; buat sesi/render baru untuk memakai perbaikan.
- Laporan pengguna terbukti pada MP4 asli sesi `234638-F9CD`, event Test: video 1080p/28 detik freeze mulai sekitar 18,3 detik hingga akhir (`freeze-scan.log`). Pengguna baru melihatnya di aplikasi, tetapi pemeriksaan file membuktikan masalah sudah tertanam dalam hasil render.
- Jalur lama mengambil bitmap per timestamp mundur lalu encode ulang. Diganti tahap maju all-intra, remux frame terkompresi menjadi satu track maju + reverse, dan export akhir dengan GOP normal. Reverse memakai salinan frame terkompresi, tanpa MediaMetadataRetriever decode dan upload bitmap ke GPU per frame. Metadata rotasi ikut disalin; keyframe/timestamp diperiksa sebelum menulis.
- Penggabungan sebagai **satu track** juga memperbaiki temuan klip tanpa musik terpotong 67ms saat Media3 berpindah antara dua item VFR/CFR. Kegagalan antara tercatat di `reverse-fix-device.log` / `reverse-fix-device2.log`; bukan hasil final.
- **Tes render final lulus** (`reverse-fix-device3.log`): 720p forward/filter; boomerang dengan MP3, mono/PNG, audio kamera; output 4K pendek; rekaman asli bermasalah 1080p; cancel/recovery.
- **420 pasangan frame** dibandingkan sepanjang bagian reverse. File lama gagal: P95 selisih RGB 26,53/255. Hasil baru lulus: P95 2,00/255, mean 1,97/255 (`reverse-frames-old.log`, `reverse-frames-fixed.log`). Pemindaian freeze 0,5 detik pada hasil baru tidak menemukan kejadian (`reverse-freeze-fixed.log`). Tes baru sengaja diuji terhadap file lama sebagai kontrol negatif.
- **Playback halaman ReviewPage asli lulus**, bukan hanya metadata/file: posisi 14,3 → 17,9 → 21,6 → 25,0 → 28,019 detik, gambar berubah pada setiap sampel sampai akhir (`reverse-playback-final.log`). Tes awal playback sempat salah mengharapkan posisi terus maju setelah video selesai; batas akhir tes diperbaiki tanpa perubahan pemutar aplikasi.
- Verifier PNG/mono/audio tetap PASS (`reverse-effects-verification.log`). Musik terdengar di reverse; audio kamera hanya maju. Tes lokal **21 lulus** (`reverse-unit.log`).

| Contoh pada Redmi | 0.2.0 | 0.2.1 |
|---|---:|---:|
| 720p boomerang, hasil 5 detik, MP3 | 20–26 dtk | 5,19 dtk |
| 720p mono boomerang, hasil 5 detik | 20,1 dtk | 3,60 dtk |
| 4K pendek, hasil 1 detik, sumber sintetis 720p | 9,3 dtk | 3,22 dtk |
| Sesi asli 1080p, hasil 28 detik, semua aset | Tidak diukur secara terpisah | 34,30 dtk |

Input/video asli hanya dibaca dan disalin ke direktori tes terisolasi. Tidak ada upload pengujian, perubahan hasil Drive, atau penggantian file sesi operator. Salinan lokal berada di `test-artifacts/freeze` (diabaikan Git). Pengujian belum mencakup antrean event berjam-jam/4K panjang atau HP selain Redmi.

## Pengerjaan terbaru: 0.2.0 Arfaka / boomerang / filter

- Kode Android boomerang ditambahkan: hasil pola maju diikuti reverse sekali; total durasi dua kali, MP3 maju/loop sepanjang hasil, audio kamera hanya maju. Reverse memakai MediaCodec/EGL dengan satu bitmap per langkah, lalu Media3 menggabungkan kedua bagian. Progress dibagi per tahap; cancel memiliki token agar callback sesi lama tidak menyelesaikan sesi baru; file antara dibersihkan.
- Pilihan Original, Warm, Cool, Vivid, Hitam putih + intensitas. PNG dipasang setelah filter. Model disimpan dalam snapshot sesi, kompatibel dengan event lama.
- Logo Arfaka di beranda dan ikon Android A/tiga warna/latar putih. Aset PNG beserta asal/prompt ringkas ada di `assets/brand/README.md`; ikon adaptive memiliki inset untuk mask launcher.
- **21 tes lokal lulus** tanpa update golden (`effects-unit-final.log`), termasuk pengaturan boomerang/filter melalui UI dan total durasi. Golden beranda diperiksa visual: logo terlihat, tombol Buat event terlihat pada layar 360x800.
- Build debug berhasil dan terpasang tanpa uninstall. **Uji render awal lulus di Redmi:** forward 2.500ms, boomerang + MP3 5.000ms, mono + boomerang 5.000ms, audio kamera + boomerang 5.002ms. Warm/Cool/Vivid masing-masing 2.500ms. Output 4K pendek 2.160 × 3.840 / 1.000ms. Bukti `effects-device.log`. Uji sempat menunggu compositor karena HP terkunci; tes native berikutnya tidak menunggu frame UI.
- `integration_test/effects_device_test.dart` menguji pola 2x/slow/2x, reverse, MP3, mono/PNG, audio kamera, filter warna, 4K pendek dan cancel/recovery. Fixture sintetis sudah di `files/effects-source.mp4` dan `files/effects-music.mp3` pada HP (dipindahkan setelah debug terpasang). Tidak ada upload untuk pengujian ini.
- **Verifier gambar/audio lulus** (`effects-verification.log`, `test-artifacts/effects/verification.json`): rata-rata selisih RGB frame reverse dengan pasangan maju 0,645/255, sedangkan urutan maju yang salah 3,322/255. Mono benar pada kedua bagian, PNG tetap merah di atas/biru di bawah, RMS musik pada bagian reverse 0,0648 dan audio kamera 0 (hening). Ini membuktikan isi gambar/audio, bukan hanya metadata durasi.
- **Performa awal:** hasil boomerang 5 detik pada 720p membutuhkan sekitar 20–26 detik; hasil 4K 1 detik sekitar 9 detik. Reverse masih memakai pencarian frame per timestamp, belum dioptimalkan untuk antrean booth padat. Uji 4K panjang/ketahanan panas belum dilakukan.
- Analisis Flutter bersih (`effects-analyze-final.log`). APK release arm64 0.2.0 build 3 berhasil dibangun, 24.278.824 byte (`effects-release.log`), SHA-1 tetap sesuai OAuth.
- **Tes akhir lulus seluruhnya** dalam 1 menit 42 detik (`effects-device-final.log`), termasuk cancel saat reverse, pembersihan kedua file antara dan render sesi berikutnya. Verifier gambar/audio dijalankan ulang pada hasil akhir dan tetap PASS.
- **APK normal 0.2.0 sudah dipasang pada Redmi** dengan `adb install -r` → `Success`, tanpa uninstall. `am start -W` → `Status: ok`; paket terverifikasi `versionCode=3`, `versionName=0.2.0`. HP tidak ditinggalkan dengan aplikasi khusus integration test. Event/media operator tidak dihapus.
- iOS tetap ditunda; Swift menolak efek baru secara eksplisit agar tidak menghasilkan video yang diam-diam mengabaikan pengaturan.

Cara mencoba: buka aplikasi → event → Pengaturan event → Efek video → aktifkan Boomerang/pilih filter → Simpan event → rekam sesi baru. Beranda sudah diperiksa lewat golden; tampilan launcher pada layar HP yang terkunci masih perlu dilihat operator. Uji gerakan rig/aset event sesungguhnya dan sesi beruntun tetap diperlukan untuk penerimaan operator.

## Sudah diimplementasikan

- Pilihan resolusi per event **720p (720 × 1280), 1080p (1080 × 1920), dan 4K (2160 × 3840)**, 30 fps hasil. 1080p tetap bawaan event lama/baru. Kamera meminta profil yang sesuai; pilihan 4K mengubah permintaan FPS menjadi 30 dan bisa diatur lagi jika HP mendukung 60. PNG dinormalisasi ke resolusi yang dipilih. Peringatan muncul bila resolusi sumber lebih rendah dan hasil diperbesar.
- Flutter Android/iOS, event lokal SQLite, editor tiga pola 2x/slow dan hitungan durasi langsung.
- Impor MP3, titik awal, volume, loop, fade; impor PNG transparan dan normalisasi frame portrait.
- Kamera HP, countdown/cue remote motor manual, auto stop, review dan ekspor MP4.
- Renderer Android Media3 dan kode renderer iOS AVFoundation.
- Antrean render/upload terpisah, pemulihan saat aplikasi dibuka kembali, retry upload resumable dengan ID tetap.
- Google OAuth dan folder event publik melalui link, slot QR sesi sebelum upload, QR video setelah verifikasi ukuran/MD5.
- Perlindungan klip terputus: simpan rekaman asli untuk diekspor, tanpa otomatis merender preset yang terlalu panjang.
- Panduan OAuth, pengujian perangkat, dan script menjalankan Flutter.

## Bukti pengujian

- Android debug APK berhasil dibangun dan dipasang pada **Redmi Note 12 Pro 4G / 2209116AG, Android 13, arm64**.
- Kamera nyata merekam portrait **1080x1920**, sekitar 29-30 fps pada permintaan 30 fps.
- Enam render nyata berhasil: ketiga preset dengan audio kamera, lalu ketiga preset dengan MP3 loop/fade dan PNG.

| Preset | Target | Audio kamera | MP3 loop | Waktu render |
|---|---:|---:|---:|---:|
| 2x-slow-2x | 8.000 ms | 8.009 ms | 8.021 ms | 4,5-5,4 dtk |
| 2x-slow | 9.000 ms | 9.012 ms | 9.020 ms | 3,8-4,4 dtk |
| 2x-slow-2x-slow | 14.000 ms | 14.004 ms | 14.012 ms | 6,0-6,9 dtk |

- Semua hasil 1080x1920, selisih maksimal 21ms (di bawah satu frame/34ms).
- Bug ekor audio AAC yang membuat hasil terlalu panjang telah diperbaiki: durasi track video dibatasi dan paket audio di luar akhir komposisi tidak ditulis.
- Android memakai batas maksimum 30fps dengan frame rate variabel; slow dari sumber 30fps menghasilkan rata-rata sekitar 16-19fps. Belum berupa file CFR 30fps dengan frame duplikat.
- Bukti log: `device-test.log`. MP4 hasil disalin ke `test-artifacts/files/device-test-1791304013038/captures/`.
- **19 tes lokal lulus**, termasuk antrean, penyimpanan klip terputus, upload tiruan dan alur layar. `flutter analyze` pada 7 Oktober selesai tanpa masalah, termasuk uji upload sintetis baru (`analyze.log`).
- Alur operator nyata event → countdown → kamera → render → review lulus. Permintaan 60fps menghasilkan **59fps**, sumber 8.393ms dan hasil 8.000ms. Bukti: `operator-device-test.log`.
- Pemutaran hasil di halaman review lulus. Frame pada 0,5 / 7,5 / 13,5 detik membuktikan PNG merah di atas dan biru di bawah tertanam pada MP4. Bukti: `playback-device-test.log` dan `test-artifacts/files/operator-test-1791304336744/`.
- OAuth Web sudah dikonfigurasi dari ID pengguna; Android package/SHA-1 sesuai pendaftaran pengguna. APK dengan konfigurasi Google berhasil dibangun dan dipasang. Uji langsung berhenti saat izin Drive dengan `GoogleSignInException ... Cancelled by user`, sebelum pembuatan folder/upload. Bukti: `drive-live-test.log`.
- Uji upload langsung memakai video sintetis bertuliskan TEST UPLOAD, tanpa membaca rekaman kamera. Helper generator hanya aktif pada build debug.
- Setelah akun ditambahkan ke Test users, **uji Drive nyata lulus** pada Redmi: login, folder publik, upload resumable yang kehilangan satu respons chunk, melanjutkan dengan ID file tetap, upload ulang tanpa duplikasi, serta unduhan tanpa login dengan MD5 identik (**5.811.162 byte**). Bukti: `drive-live-retry.log` (`All tests passed`, 51 detik).
- **Uji resolusi nyata lulus di Redmi:** sumber 720 × 1280 / 30 fps dirender 720 × 1280; sumber 2160 × 3840 / 29 fps dirender 2160 × 3840. Kedua hasil 1.500 ms sesuai target. Bukti: `resolution-device.log`. Uji ini lokal dan tidak mengunggah klip kamera.
- [Folder uji publik](https://drive.google.com/drive/folders/1zkuc08NhxEeiKpejT1HTo_Xp6lrc6-GT) dan [video sintetis](https://drive.google.com/file/d/1SF4Qz58eBUgakiv497Q9haC53ZsvvbV5/view). Folder khusus tes terpisah dari event operator.

## Belum selesai

- Pengujian pemilih MP3/PNG oleh operator dan penggunaan beruntun pada Redmi.
- Pemeriksaan visual/audio file hasil secara lengkap (tes durasi/resolusi sudah lulus).
- Scan QR pada HP klien dan uji beberapa sesi event dengan operator. Akses unduhan anonim sudah terbukti melalui HTTP tanpa token/cookie; pemindaian kamera HP klien belum dilakukan.
- Folder Drive lama melalui link belum bisa dipilih; versi ini membuat folder event sendiri menggunakan scope drive.file.
- Build iOS memerlukan Mac/Xcode dan iPhone. Kode Swift belum dikompilasi.
- Aplikasi harus tetap aktif untuk menyelesaikan antrean; belum memakai background service OS.
- Distribusi toko aplikasi/signing release belum disiapkan.

## Lingkungan

Flutter 3.47.6 / Dart 3.13.5 di C:\dev\flutter; Android SDK di C:\dev\android-sdk; Java 21. Emulator belum digunakan karena virtualisasi BIOS nonaktif. Redmi USB sudah terotorisasi. Repository Git lokal sudah dibuat, baseline 0.1.1 pada commit `5eafbae`; push GitHub masih menunggu autentikasi.

APK release arm64 dengan konfigurasi Google berhasil dibangun (20,7 MB), sertifikat SHA-1 cocok dengan Android OAuth. Build masih menggunakan debug signing. Optimasi R8 memakan sekitar 7 menit dan menekan RAM laptop; konfigurasi Gradle untuk build berikutnya dibatasi heap 3GB dan dua worker. Bukti: `build-google-release.log`.

**Riwayat penyerahan 0.1.1:** `build/app/outputs/flutter-apk/app-release.apk` versi **0.1.1 (build 2)** berhasil dipasang ke Redmi dengan `adb install -r` (`Success`), tanpa uninstall. Aplikasi normal `lib/main.dart` diluncurkan (`Status: ok`); Android menampilkan pemilihan akun Google. Paket di HP terverifikasi `versionCode=2` dan `versionName=0.1.1`. SHA-1 APK tetap cocok dengan Android OAuth. APK arm64 ini untuk Redmi dan perangkat arm64, belum APK universal/toko aplikasi. Bukti build: `resolution-build-release.log`.

Perubahan resolusi lolos **20 tes lokal** (`resolution-all-tests.log`), analisis Flutter tanpa masalah (`resolution-analyze.log`), serta tes kamera/render 720p dan 4K pada Redmi (`resolution-device.log`). Kode iOS tetap belum dibangun di Mac. Pada Redmi, 4K direkam sekitar 29 fps saat diminta 30 fps; pilihan 4K 60 fps belum diuji.

## Melanjutkan

1. Di aplikasi normal, hubungkan akun Google pada Pengaturan, buat event, lalu siapkan folder Drive.
2. Verifikasi MP3/PNG melalui pemilih file, audio hasil, gerakan rig, beberapa sesi beruntun dan QR pada HP klien.
3. Jika mengulang integration test, gunakan `--no-uninstall` dan konfigurasi Google; setelahnya pasang kembali APK normal. Build release jalankan tanpa `--no-pub` agar plugin integration_test tidak tertinggal dalam generated registrant.
4. Jalankan build/uji iOS pada Mac; siapkan OAuth iOS dan signing distribusi.

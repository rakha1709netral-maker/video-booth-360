# Rencana aplikasi Video Booth 360

## Tujuan

Aplikasi operator untuk merekam video booth 360 memakai kamera ponsel, mengolah pola kecepatan, menambahkan musik dan frame PNG, lalu mengunggah hasil ke folder Google Drive event. Klien mengambil hasil melalui tautan/QR yang dapat dibuka tanpa login. Istilah *360* di sini berarti kamera berputar mengelilingi tamu, bukan video panorama interaktif.

## Alur operator

1. Buat event: nama, tanggal, preset video, musik MP3, frame PNG, dan folder tujuan Google Drive.
2. Hubungkan akun Google operator. Saat event dibuat, aplikasi membuat folder event di Drive operator dan mengaturnya sebagai **Siapa saja yang memiliki link — Viewer**. Tautan/QR folder event dapat dibagikan. Jika memakai folder yang sudah ada, aplikasi memvalidasi izin unggah operator dan izin baca klien.
3. Pilih kamera, orientasi, resolusi, frame rate yang didukung, dan countdown. Aplikasi menampilkan durasi rekam yang dibutuhkan serta perkiraan durasi hasil.
4. Countdown memberi cue jelas kepada operator untuk menekan remote motor/rig. Aplikasi hanya mengendalikan kamera ponsel; tidak ada integrasi motor. Waktu cue bisa diatur agar putaran sudah stabil saat rekam dimulai. Jika perlu, operator dapat memangkas awal klip pada layar review.
5. Rekam satu klip asli. Simpan klip asli sampai render dan unggah selesai agar bisa diulang tanpa merekam lagi.
6. Tinjau hasil lokal segera setelah render, lalu masukkan MP4 ke antrean unggah. Operator dapat melihat progres, mengulang kegagalan, dan membuka file Drive setelah sukses.

## Pengambilan hasil dan QR

- **QR folder event:** tersedia sejak event dibuat. Cocok sebagai cadangan; semua pemegang link dapat melihat semua video di folder event.
- **QR sesi tanpa menunggu upload:** siapkan subfolder unik untuk setiap sesi di dalam folder event sebelum rekam. Sejumlah slot folder disiapkan saat setup event dan dapat ditambah ketika online, sehingga QR tetap siap jika internet putus saat sesi berlangsung. Setelah review, aplikasi menampilkan QR subfolder sesi. Klien boleh scan dan kembali membukanya; video akan muncul setelah upload selesai. Ini memakai Drive saja, tanpa server tambahan. Karena folder induk terbuka bagi siapa saja yang memiliki link, subfolder ini bukan pembatas privasi antarklien.
- **QR langsung ke video:** aktif hanya setelah upload sukses dan tautan file Drive diperoleh. Di layar operator tampil status `Render selesai → Mengunggah → QR video siap`; QR folder sesi tetap dapat ditampilkan sambil menunggu.
- Bila nanti diinginkan satu QR yang langsung menampilkan halaman `video sedang diproses` lalu otomatis membuka video, diperlukan halaman perantara ringan dengan ID sesi dan status unggah. Ini peningkatan setelah MVP, bukan syarat untuk merekam dan mengunggah.

## Preset kecepatan dan durasi

Preset awal: `2× → slow → 2×`, `2× → slow`, dan `2× → slow → 2× → slow`. Setiap segmen mempunyai durasi **sumber rekaman** dan kecepatan sendiri. Kecepatan slow dapat dipilih, misalnya `0,5×` atau `0,25×`, selama kualitas sumber memungkinkan. Preset dapat disimpan per event.

Rumus per segmen: `durasi_hasil = durasi_sumber / faktor_kecepatan`. Total durasi rekam adalah jumlah durasi sumber; total durasi hasil adalah jumlah durasi hasil. Contoh `2 dtk @ 2× + 3 dtk @ 0,5× + 2 dtk @ 2×` membutuhkan 7 detik rekaman dan menghasilkan 8 detik video. UI memperbarui kedua angka saat segmen diedit. Pembulatan ke frame output dilakukan saat render dan durasi aktual ditampilkan setelah file selesai.

## Musik dan frame

- Impor MP3 dari berkas lokal dan simpan salinannya dalam data event agar tetap tersedia saat operasi offline.
- Pilih titik awal lagu; potong ke durasi video hasil, beri fade in/out, atur volume musik, dan pilih apakah audio kamera dibisukan atau dicampur. Jika lagu terlalu pendek, operator memilih loop atau mengganti lagu.
- Impor PNG transparan, tampilkan pratinjau pada orientasi dan rasio output, serta beri panduan area aman untuk wajah dan logo. Frame diterapkan sepanjang video hasil. Beri peringatan jika rasio atau resolusi PNG tidak cocok.
- Default hasil: MP4 H.264/AAC, vertikal 1080 × 1920, dengan preset kualitas yang bisa disesuaikan setelah uji perangkat. Jangan menjanjikan 0,25× mulus jika kamera hanya merekam frame rate rendah.

## Arsitektur awal

- Flutter: layar event, preset, kamera, galeri, pratinjau, antrean, dan status.
- Android: Media3 Transformer untuk potong/ubah kecepatan, komposisi audio, overlay, dan ekspor.
- iOS: AVFoundation untuk komposisi waktu, audio, overlay, dan ekspor.
- Penyimpanan lokal: database SQLite untuk event, preset, aset, rekaman, hasil, dan status pekerjaan; berkas media tetap di penyimpanan aplikasi. Render dan upload berjalan sebagai pekerjaan terpisah agar kegagalan jaringan tidak mengulang render.
- Google Drive: OAuth akun operator dan izin sesempit mungkin; buat/validasi folder event dengan akses `anyone with the link` sebagai `reader`, simpan ID folder dan ID subfolder sesi; unggah dengan mekanisme resumable, verifikasi ID serta tautan file hasil, dan cegah unggahan ganda saat retry. Berkas baru mewarisi akses folder induk. Uji link dari browser yang tidak login sebelum event dimulai.
- Tidak perlu server video untuk rilis pertama bila satu perangkat operator mengelola event. Backend sinkronisasi event dapat ditambahkan ketika beberapa perangkat/operator harus berbagi konfigurasi.

## Layar minimum

1. Daftar event dan buat/edit event.
2. Editor preset: urutan segmen, kecepatan, durasi sumber, total rekam, total hasil.
3. Aset event: impor musik, impor frame, pratinjau, dan folder Drive.
4. Kamera: preview, countdown, cue remote rig, indikator rekam, retake.
5. Review hasil: preview lokal, pangkas awal jika perlu, render ulang, simpan lokal, QR folder sesi, dan status unggah.
6. Antrean: menunggu, render, mengunggah, berhasil, gagal; progres, retry, dan QR langsung ke video setelah sukses.

## Tahap pembangunan

1. **Validasi media:** prototipe kecil di satu Android dan satu iPhone nyata. Buktikan video dapat direkam, tiga preset menghasilkan durasi yang tepat, musik dan PNG melekat pada MP4, serta perangkat tidak kehabisan memori pada beberapa render beruntun.
2. **MVP offline:** event lokal, kamera, editor preset, impor MP3/PNG, preview, render, simpan hasil, dan antrean persisten. Rekaman dan render dapat selesai tanpa internet.
3. **Drive event dan QR:** login Google, buat/validasi folder event publik melalui link, siapkan subfolder sesi, tampilkan QR sesi, upload resumable, retry setelah jaringan putus, status file, QR langsung ke video setelah sukses, dan pencegahan duplikasi.
4. **Operasional event:** preset terkunci saat sesi berlangsung, indikator ruang kosong, penamaan file unik, ekspor cadangan, audit hasil, dan uji pemakaian beruntun pada perangkat target.
5. **Setelah MVP:** halaman perantara QR dengan status otomatis, sinkronisasi banyak operator, dan pengelolaan masa tayang/arsip video event.

## Kriteria penerimaan awal

- Perubahan durasi atau kecepatan langsung memperbarui total rekam dan total hasil sesuai rumus; file MP4 aktual diperiksa dengan toleransi satu frame.
- Ketiga preset berfungsi pada Android dan iOS, termasuk segmen lambat berulang.
- Musik terpotong/loop sesuai pilihan dan berakhir bersama video; frame PNG terlihat sepanjang video, tanpa tepi terpotong secara tidak sengaja.
- Render gagal atau aplikasi tertutup tidak menghapus klip asli; pekerjaan dapat diulang.
- Tanpa internet, hasil tetap tersimpan dan antrean menunggu. Setelah koneksi kembali, file masuk ke folder event yang benar tepat satu kali dan status sukses disertai ID/tautan file.
- QR folder sesi tersedia sebelum video diunggah; QR langsung ke video baru tersedia setelah upload berhasil. Keduanya diuji dari ponsel klien yang tidak login ke akun operator.
- Countdown menampilkan cue untuk remote rig, rekaman dimulai pada waktu yang dipilih, dan operator dapat memperbaiki selisih awal dengan trim.
- Uji lapangan mencakup perangkat Android kelas menengah dan iPhone target, kondisi panas, ruang penyimpanan hampir penuh, izin kamera ditolak, dan koneksi terputus saat unggah.

## Keputusan yang perlu dikunci sebelum implementasi

- **Sudah dipilih:** kamera ponsel dipasang di rig 360.
- **Sudah dipilih:** folder Drive dimiliki akun operator yang login di aplikasi.
- **Sudah dipilih:** folder event dapat dibuka siapa saja yang memiliki tautan sebagai Viewer.
- **Sudah dipilih:** operator menekan remote motor saat countdown; aplikasi tidak mengendalikan motor/rig.
- Orientasi utama, durasi hasil yang diinginkan, perangkat minimum, dan jumlah video per event.

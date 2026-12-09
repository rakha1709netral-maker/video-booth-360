# Prompt deployment untuk agent Telegram

Salin prompt berikut ke agent server setelah commit backend ini tersedia di GitHub.

```text
Siapkan layanan Video Booth 360 di server Linux ini dengan hati-hati.

Sebelum perubahan:
- baca dan pastikan Docker aktif;
- jangan mengubah container Nextcloud, Jellyfin, MariaDB, atau cloudflared selain perubahan route yang disebutkan;
- backup `/etc/cloudflared/config.yml` ke file dengan timestamp;
- pastikan folder `/DATA/MediaStorage/video-booth` tersedia; jangan gunakan `chmod 777`.

Deploy source dari repository. Gunakan folder kerja terpisah dan jangan mengubah folder website yang sudah ada:
Repository ini private. Gunakan deploy key SSH read-only yang sudah ditambahkan pada GitHub Repository Settings > Deploy keys.

Sebelum clone, uji akses berikut. Jika gagal, berhenti dan laporkan error:

ssh -o BatchMode=yes -T git@github.com
git ls-remote git@github.com:rakha1709netral-maker/video-booth-360.git HEAD

APP_DIR=/home/rakhayuda/video-booth
if [ -d "$APP_DIR/.git" ]; then
  git -C "$APP_DIR" fetch origin
  git -C "$APP_DIR" checkout main
  git -C "$APP_DIR" pull --ff-only origin main
else
  git clone --branch main git@github.com:rakha1709netral-maker/video-booth-360.git "$APP_DIR"
fi

test -f "$APP_DIR/server/docker-compose.yml"

Gunakan file `server/docker-compose.yml` dari repository. Jalankan dari folder `server`:

cd "$APP_DIR/server"

sudo install -d -m 750 /DATA/MediaStorage/video-booth
sudo docker compose build video-booth-api
sudo docker compose up -d video-booth-api

Pastikan container `video-booth-api` hidup dan uji:

curl -fsS http://127.0.0.1:8090/healthz

Tambahkan hanya satu route baru pada `/etc/cloudflared/config.yml`, sebelum fallback 404. Jangan menulis file tanpa `sudo`, dan jangan menampilkan credential tunnel:

- hostname: booth.rakhayuda.my.id
  service: http://127.0.0.1:8090

Validasi konfigurasi:

sudo cloudflared tunnel ingress validate

Jika valid, restart hanya service cloudflared:

sudo systemctl restart cloudflared

Uji dari server dan dari jaringan luar:

curl -fsS https://booth.rakhayuda.my.id/healthz

Jangan mengubah DNS, port 80/443, Nginx, CasaOS gateway, database, atau container lain.
Jangan menampilkan token tunnel, credential JSON, private key, atau password pada laporan.
Laporkan status container, hasil health check, dan hasil HTTPS.
```

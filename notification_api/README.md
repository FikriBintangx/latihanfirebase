<p align="center">
  <img src="assets/cards/hero.svg" alt="Notification API & Web Admin" width="840" />
</p>

<p align="center">
  <img src="assets/cards/howto.svg" alt="Cara Menjalankan" width="840" />
</p>

<br />

<h2 align="center">SCREENSHOT</h2>

<table>
  <tr>
    <td align="center" width="50%">
      <a href="screenshots/01-notif-banner-android.jpg">
        <img src="screenshots/01-notif-banner-android.jpg" alt="Push Notification Banner (Android)" height="380" />
      </a>
      <br />
      <sub><strong>Push Notification Banner (Android)</strong></sub>
    </td>
    <td align="center" width="50%">
      <a href="screenshots/02-notif-detail-flutter.jpg">
        <img src="screenshots/02-notif-detail-flutter.jpg" alt="Detail Notifikasi (Flutter)" height="380" />
      </a>
      <br />
      <sub><strong>Detail Notifikasi (Flutter App)</strong></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <a href="screenshots/03-web-kirim-notifikasi.png">
        <img src="screenshots/03-web-kirim-notifikasi.png" alt="Web Admin — Kirim Notifikasi" width="100%" />
      </a>
      <br />
      <sub><strong>Web Admin — Kirim Notifikasi + Gambar</strong></sub>
    </td>
    <td align="center" width="50%">
      <a href="screenshots/04-web-device-terdaftar.png">
        <img src="screenshots/04-web-device-terdaftar.png" alt="Web Admin — Tambah & Daftar Device" width="100%" />
      </a>
      <br />
      <sub><strong>Web Admin — Tambah & Daftar Device</strong></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <a href="screenshots/05-web-data-user.png">
        <img src="screenshots/05-web-data-user.png" alt="Web Admin — Data User" width="100%" />
      </a>
      <br />
      <sub><strong>Web Admin — Data User</strong></sub>
    </td>
    <td align="center" width="50%">
      <a href="screenshots/06-web-riwayat-notifikasi.png">
        <img src="screenshots/06-web-riwayat-notifikasi.png" alt="Web Admin — Riwayat Notifikasi" width="100%" />
      </a>
      <br />
      <sub><strong>Web Admin — Riwayat Notifikasi</strong></sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <a href="screenshots/07-postman-health.png">
        <img src="screenshots/07-postman-health.png" alt="Postman — GET /api/health" width="100%" />
      </a>
      <br />
      <sub><strong>Postman — <code>GET /api/health</code></strong></sub>
    </td>
    <td align="center" width="50%">
      <a href="screenshots/08-postman-users.png">
        <img src="screenshots/08-postman-users.png" alt="Postman — GET /api/users" width="100%" />
      </a>
      <br />
      <sub><strong>Postman — <code>GET /api/users</code></strong></sub>
    </td>
  </tr>
</table>

## Chat di aplikasi Android

Gunakan MySQL 8 dengan database `kampus_notif`. Untuk instalasi manual baru, jalankan `schema.sql`, lalu `schema_chat.sql`, kemudian `schema_chat_features.sql`. Docker Compose otomatis menjalankan ketiganya saat volume database pertama dibuat.

Jika tabel chat sudah ada, buat cadangan dan jalankan migrasi berikut **sekali** dari direktori `notification_api`. Pertahankan volume yang lama.

```sh
mysql -u root -p kampus_notif < schema_chat_features.sql
```

Restart API setelah kode dan migrasi diperbarui. Build untuk server sendiri dari root proyek dengan `flutter build apk --release --dart-define=API_BASE_URL=https://contoh.com/api`.

- Geser pesan ke kanan untuk membalas. Tekan lama untuk memilih reaksi. Pilih emoji yang sama untuk melepas reaksi.
- Pengirim bisa mengedit teks atau menghapus pesan untuk semua anggota. Menghapus pesan juga menghapus lampiran di database dan memperbarui kutipan. File yang sudah diunduh dan notifikasi lama bisa tetap ada di perangkat.
- Ikon pencarian mencari isi pesan dan nama file di seluruh riwayat, 30 hasil per halaman.
- Ikon klip membuka pemilih foto atau dokumen. Ketuk lampiran untuk membukanya. Gunakan mikrofon untuk merekam, lalu tekan kirim atau tempat sampah untuk batal. Rekaman berhenti sementara setelah 5 menit.
- Lampiran maksimum 5 MiB per pesan, disimpan di MySQL. Izinkan request JSON hingga 8 MiB pada reverse proxy dan gunakan `max_allowed_packet` minimal 16 MiB. Format yang diterima meliputi JPG, JPEG, PNG, WebP, PDF, DOC(X), XLS(X), PPT(X), TXT dan M4A. Validasi ekstensi tidak menjamin keamanan isi file.
- Ruang chat memeriksa pembaruan setiap 2 detik. Status mengetik berakhir setelah 5 detik tanpa pembaruan.

Untuk tes integrasi, siapkan MySQL lokal sementara dengan ketiga skema di atas. Tes memakai akun root tanpa password melalui socket khusus, memalsukan pengiriman FCM, dan melakukan rollback saat koneksi ditutup. Jalankan `CHAT_TEST_SOCKET=/path/to/test.sock python -m unittest test_chat` dari direktori ini.

### Grup chat (v1.3.0)

- Pilih Grup baru di daftar kontak, isi nama dan pilih 2–49 kontak aktif. Grup tampil langsung walau belum ada pesan.
- POST /api/me/chats/group menerima title dan user_ids. GET /api/me/chats/{id}/members hanya dapat diakses anggota.
- Foto pengirim di payload pesan (sender_photo_url), push semua anggota lain, centang baca berdasarkan seluruh anggota.
- Tidak perlu migrasi tambahan jika schema_chat.sql dan schema_chat_features.sql sudah diterapkan.

### Kehadiran dan kamera (v1.4.1)

- Aplikasi aktif memperbarui lease presence setiap 12 detik; status online kedaluwarsa setelah 35 detik tanpa heartbeat. Saat background/logout, sesi perangkat dikosongkan tanpa memengaruhi perangkat lain.
- Status dan waktu terakhir aktif diberikan oleh API kontak, daftar percakapan, dan polling ruang pesan. Status presence disimpan sementara dalam proses Flask dan akan terisi lagi setelah restart. APK v1.4.0 juga dapat memperbarui lease pendek melalui polling panggilan foreground.
- Tombol + ruang chat menawarkan kamera, galeri dan dokumen. Kamera/galeri menampilkan preview sebelum pengguna menekan Kirim; format foto JPG, PNG, WebP, maksimal 5 MiB.
- Tidak ada migrasi database tambahan.

### Voice note dan menu pesan (v1.4.2)
- Gelombang suara saat merekam berasal dari amplitudo dBFS mikrofon. Saat pesan diputar, waveform diekstrak dari file M4A di perangkat; progress dan durasi mengikuti pemutar, tap/geser gelombang untuk seek. Tidak ada waveform sintetis atau upload metadata tambahan.
- Tekan lama pesan untuk preview, reaksi, balas, salin teks, simpan audio melalui pemilih lokasi perangkat, dan edit/hapus pesan milik sendiri. Tidak ada migrasi database.

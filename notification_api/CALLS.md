# Desain panggilan suara / video (v1.4.0)

## Arsitektur
```text
Flutter HP A ── HTTPS Firebase ID token ── Flask signaling ── MySQL membership
      │                        │                       └── FCM undangan
      ├── WebRTC DTLS-SRTP ── HP B
      ├── WebRTC DTLS-SRTP ── HP C (grup)
      └── WebRTC DTLS-SRTP ── HP D (grup)
```
Media tidak melewati Flask dan tidak direkam. Signaling ephemeral dalam memori proses;
restart API mengakhiri panggilan, tidak mempengaruhi pesan. WebRTC mesh maksimal
4 peserta (6 pasangan koneksi). Grup chat masih dapat memiliki 50 anggota; saat
panggilan berjalan, maksimal empat peserta bergabung sekaligus.

- Panggilan dimulai dari ikon telepon/video di ruang pribadi atau grup.
- FCM mengirim undangan ke anggota chat; polling foreground merupakan cadangan.
  Penerima mengetuk terima sebelum kamera/mikrofon diaktifkan. Saat background
  notifikasi dapat dibuka, tetapi panggilan versi ini hanya berjalan dalam aplikasi aktif.
- Hanya anggota chat yang diundang; semua API wajib Firebase ID token. Signaling
  hanya dikirim kepada pasangan peserta yang sudah bergabung; ID join mencegah
  signal lama untuk peserta yang keluar dan masuk kembali.
- Peserta ber-ID lebih kecil membuat offer pada pasangan koneksi; jawaban dan
  ICE candidate diproses via polling. ICE sebelum SDP diantrikan.
- Mute, kamera on/off, ganti kamera, speaker, tolak, keluar. Koneksi langsung
  dapat terbatas oleh NAT/firewall; gunakan TURN untuk reliabilitas internet.
- Default STUN Google. Untuk TURN milik sendiri, konfigurasi `CALL_TURN_URL` dan
  `CALL_TURN_SECRET` (coturn REST authentication) sebagai environment server
  atau .env yang tidak dikomit. API memberi kredensial HMAC sementara 1 jam.
  TURN belum dikonfigurasi di deployment lokal ini. Jangan taruh secret dalam APK.
- Jika ingin panggilan grup besar (belasan/puluhan peserta), pindah ke SFU
  (misalnya LiveKit); bukan menambah mesh tanpa batas.

## Endpoint
- POST /api/me/chats/{id}/call: buat/temukan panggilan aktif
- GET /api/me/calls/incoming: undangan untuk pengguna
- POST /api/me/calls/{id}/join, /leave: bergabung/keluar
- GET /api/me/calls/{id}?after=0: daftar peserta, signal yang ditujukan kepada pengguna
- POST /api/me/calls/{id}/signal: offer, answer, ICE
- GET /api/me/calls/ice: STUN/TURN konfigurasi

Tidak ada migrasi SQL tambahan. Panggilan pribadi tidak diterima kedaluwarsa
60 detik; grup tanpa peserta kedua 90 detik. Peserta offline dikeluarkan setelah
35 detik tanpa heartbeat, durasi maksimal 2 jam. Media dan signal tidak disimpan
sebagai riwayat chat.

## Tes
`python -m unittest -v test_call` memeriksa otorisasi, batas peserta,
perutean signal, rejoin, decline, timeout. QA browser lokal terisolasi dengan
empat kamera/mikrofon sintetis memeriksa semua enam pasangan WebRTC dan penerimaan
RTP audio + video. Uji kamera/mikrofon dan koneksi lintas jaringan pada dua HP
fisik tetap diperlukan.

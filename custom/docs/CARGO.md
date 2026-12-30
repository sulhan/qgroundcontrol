# Cargo: perangkat lepas muatan dan winch

## 1. Perangkat lepas muatan (gripper)

Ya, pakai PWM. ArduPilot punya fungsi khusus untuk ini (`AP_Gripper`), jadi perintah lepas bisa datang dari misi, dari tombol Iteragri, dan dari remote (`RCx_OPTION = 19`), dengan nilai PWM yang sama.

| Kabel servo | Ke |
|---|---|
| Sinyal | Output kosong FC (misal output 10), `SERVO10_FUNCTION = 28` |
| + | BEC 5–7,4 V sendiri, sesuai servo. Jangan dari rel FC: servo yang macet bisa menjatuhkan tegangan |
| − | GND BEC **dan** GND FC disatukan |

1. Aircraft → Sistem cargo → pilih output → **Pasang**, reboot FC, muat ulang parameter, tekan **Pasang** sekali lagi. Atau muat `docs/params/Cargo_gripper_servo.param`.
2. Sesuaikan `GRIP_GRAB` dan `GRIP_RELEASE` dengan servo, lalu **Uji kunci** / **Uji lepas** (baling-baling dilepas).
3. Isi `GRIP_NEUTRAL` sama dengan `GRIP_GRAB`. Nilai bawaan 1500 bisa membuka kait saat FC baru menyala.

Pilih mekanisme yang **menahan beban tanpa tenaga servo** (pin geser melintang atau kait over-center). Servo hanya menarik pin, bukan menahan berat.

## 2. Usulan winch

### Yang disediakan ArduPilot

| Pilihan | Panjang tali | Sensor sentuh tanah | Catatan |
|---|---|---|---|
| `WINCH_TYPE = 1` (PWM) | Perkiraan: kecepatan yang diminta × waktu | Tidak ada | Semua winch yang menerima PWM kecepatan. Geser bila motor melambat karena beban |
| `WINCH_TYPE = 2` (Daiwa) | Encoder | Tegangan tali | Produk jadi untuk drone antar; mahal dan harus dipesan khusus |

### Usulan: winch sendiri, dengan kontroler kecil yang menutup loop kecepatan

ArduPilot tetap memakai `WINCH_TYPE = 1`. Bedanya, PWM tidak langsung ke ESC, tetapi ke mikrokontroler (STM32 / ESP32) di winch yang memutar drum **tepat** pada kecepatan yang diminta memakai encoder. Dengan begitu perkiraan panjang tali ArduPilot menjadi benar tanpa mengubah firmware FC.

```
FC output 9 (fungsi 88) ── PWM 1000-2000 ──► kontroler winch ──► driver motor ──► motor + gear cacing ──► drum
                                             ▲    ▲    ▲
                                        encoder  load cell  saklar batas atas
FC output 10 (fungsi 28) ── PWM ──► servo pengunci muatan di badan drone
FC relay / servo terpisah ─────────► pemotong tali (darurat)
kontroler ── UART (tahap 2) ──► FC: panjang, tegangan, status
```

| Bagian | Usulan | Alasan |
|---|---|---|
| Rem | Gear cacing yang mengunci sendiri, atau rem elektromagnet normally-closed | Listrik mati: muatan tetap tertahan |
| Kait ujung tali | **Kait otomatis** (terbuka sendiri saat tali kendur) + swivel | Tidak perlu kabel atau baterai di ujung tali |
| Pengunci badan | Servo gripper menahan muatan selama terbang | Winch tidak menahan beban saat manuver, muatan tidak berayun |
| Tali | Dyneema, kekuatan putus minimal 10× berat muatan | Ada sentakan saat berhenti |
| Saklar batas atas | Menghentikan gulungan saat kait masuk | Tali tidak tertarik putus |
| Pemotong tali | Kanal sendiri dari FC, tidak lewat kontroler winch | Tali tersangkut pohon atau ditarik orang: drone harus bisa lepas |

Aturan di kontroler: tidak ada PWM 0,5 detik = berhenti dan rem; PWM 1500 ± 25 = berhenti; saklar atas = hanya boleh mengulur; tegangan melebihi batas = berhenti.

**Contoh hitungan** untuk muatan 10 kg, 0,5 m/s, jari-jari drum 25 mm:
- Gaya 98 N, torsi drum 2,5 Nm, putaran 191 rpm, daya mekanik 49 W.
- Efisiensi motor + gear cacing ± 40 %, jadi motor ± 125 W. Pada baterai 12S (44 V) sekitar 3 A; siapkan driver 10 A.

Torsi dan daya sebanding dengan berat muatan.

### Urutan misi winch (sudah di Iteragri)

Hover → pengunci badan membuka → tali diulur (tinggi hover + kelebihan tali) → muatan menyentuh tanah, tali kendur, kait lepas → tunggu → tali digulung → naik.

Bila gripper dipasang di ujung tali (dengan baterai dan radio sendiri), pilih *Gripper di ujung tali*: gripper dibuka setelah tali habis terulur.

### Tahap pengerjaan

1. **Sekarang:** `WINCH_TYPE = 1` dengan ESC + motor gear, muatan ringan, di atas bangku. Ukur kecepatan tali pada PWM 2000 → `WINCH_RATE_MAX`. Muat `docs/params/Cargo_winch_pwm.param`.
2. **Kontroler loop tertutup** dengan encoder, saklar batas, dan load cell.
3. **Script Lua `iteragri_cargo.lua`:** membaca UART kontroler; menghentikan ulur saat tegangan turun (muatan sampai di tanah, berapa pun beda tinggi tanahnya); melarang RTL bergerak mendatar selama tali di luar; mengirim `CG_MASS` dan `CG_HOOK` ke Iteragri.

### Batasan yang harus diketahui sekarang

- **RTL atau failsafe saat tali masih di luar menyeret muatan.** FC tidak tahu tali sedang terulur. Sampai script tahap 3 ada: pilot siap menekan Gulung atau memotong tali.
- **`WINCH_OPTIONS` bawaan (7) mematikan PWM saat FC menyala**, sehingga winch tanpa rem bisa terulur sendiri. Pakai 6.
- **VTOL (ArduPlane) tidak mendukung winch.** Di ArduPlane 4.6.3 kode winch hanya ada di ArduCopter.

## 3. Multi-lift: beberapa drone, satu barang

### Yang harus ada di tiap drone

| Bagian | Kebutuhan |
|---|---|
| FC | ArduCopter 4.6+, scripting (`SCR_ENABLE = 1`), kartu SD |
| Script | `scripts/iteragri_multilift.lua` dan `scripts/modules/MAVLink/` (3 file). Sama di semua drone |
| Posisi | GPS biasa bisa dipakai dengan **jarak antar drone minimal 8 m** (diperiksa Iteragri) atau ukuran drone + 5 m. Geseran GPS satu drone tidak terlihat oleh siapa pun: jarak di layar tetap normal padahal drone mendekat, jadi awasi dengan mata. Yang berpengaruh hanya geseran **sejak lepas landas**, jadi terbang singkat. Dengan RTK (fixed di semua drone) boleh 4 m |
| Komunikasi | **Tidak perlu radio antar drone.** Tiap drone terhubung ke satu Iteragri, dan Iteragri meneruskan posisi antar drone (`MLT_CHAN = -1`, bawaan). Tambahan data ± 1 kB/s naik dan ± 1 kB/s turun per drone. Satu radio telemetri per drone, semuanya ke satu laptop; satu radio dipakai bersama 4 drone tidak cukup. Lihat *Radio telemetri USB* di bawah |
| Tali | Panjang sama, tiap drone satu, dengan swivel. Panjang minimal = jarak drone ke muatan ÷ 0,7; lebih baik 2×. Tabel di bawah |
| Gripper | Harus bisa membuka **saat memikul beban**, karena dipakai juga untuk lepas darurat |
| Parameter | `docs/params/Cargo_multilift.param` (failsafe tidak boleh memulangkan satu drone sendirian) dan `Cargo_gripper_servo.param` |

### Susunan tanpa RTK (jarak 8 m)

| Drone | Jarak drone ke muatan | Tali minimal | Usulan tali | Gaya tali tiap drone pada usulan, dibanding berat bagiannya |
|---|---|---|---|---|
| 2 | 4,0 m | 5,8 m | 8 m | 1,15× |
| 3 | 4,6 m | 6,6 m | 10 m | 1,13× |
| 4 (persegi) | 5,7 m | 8,1 m | 12 m | 1,14× |

Tinggi terbang di rute minimal panjang tali + 3 m.

### Radio telemetri USB (satu pasang per drone, satu laptop)

1. Tiap pasang radio (di drone dan di USB laptop) punya **`NETID` sendiri**, misalnya 25, 35, 45, 55. `NETID` sama = data drone tercampur.
2. Tiap drone punya system ID sendiri (`SYSID_THISMAV` 1, 2, 3, 4).
3. Port radio di FC: `SERIALn_PROTOCOL = 2`, `SERIALn_BAUD = 57`. Radio: `SERIAL_SPEED 57`, `AIR_SPEED 64`, `ECC 0`, `MAVLINK 1`, sama di kedua sisi.
4. Pakai port USB laptop langsung atau hub dengan catu daya sendiri. Jarakkan antena di laptop minimal 30 cm. Matikan sleep di laptop.
5. Semua drone harus muncul di Iteragri sebelum mulai.

Selama `MLT_ENABLE = 1` script mengurangi telemetri lain ke Iteragri, supaya posisi antar drone tidak terlambat. Tanpa itu radio penuh dan posisi terlambat beberapa detik (terlihat di simulasi). Sesudah *Bubarkan* telemetri normal lagi. Link yang bolak-balik lebih dari 1,2 detik ditolak saat mulai (`link Drone 2 lambat`), dan posisi yang terlalu lama dianggap link putus.

### Bila link putus

Semua drone bergantung pada Iteragri. **Aplikasi harus tetap terbuka** selama terbang (di Android jangan pindah aplikasi), dan baterai perangkat cukup.

1. Link ke salah satu drone, atau ke semuanya, putus > 1 detik: semua drone mengerem dengan cara yang sama lalu diam di udara. Link kembali: lanjut sendiri.
2. Putus > `MLT_LOST` (60 detik) dengan muatan: semua drone turun lurus bersama-sama 0,3 m/s, muatan sampai di tanah, tali kendur, lepas, lalu mendarat di sekeliling muatan. **Muatan turun di tempat itu juga, apa pun yang ada di bawahnya**, jadi rute harus di atas lahan kosong.
3. Setelah muatan dilepas: drone yang putus RTL sendiri. Latihan tanpa muatan di tali: mendarat di tempat.

### Berapa berat yang boleh

Beban tidak terbagi rata saat mengangkat, berbelok, dan kena angin. Gaya tali terbesar di simulasi (drone 45 kg, 25–30 kg muatan per drone, jarak 8 m, tanpa RTK) dibanding berat muatan: 2 drone 70 %, 3 drone 51 %, 4 drone 45 %. Jadi:

| Payload tiap drone | 2 drone | 3 drone | 4 drone |
|---|---|---|---|
| 20 kg | 28 kg | 40 kg | 40 kg |
| 30 kg | 42 kg | 60 kg | 60 kg |
| 50 kg | 70 kg | 100 kg | 100 kg |

- **Mulai dengan 3 drone.** Muatannya sama dengan 4 drone, dan tali selalu berbagi beban dengan sendirinya. Angka 4 drone sengaja dibatasi: dua drone yang berhadapan bisa sesaat memikul hampir semuanya.
- Tali, kait, dan gripper: kekuatan minimal 5× payload satu drone.
- **Tune attitude dulu dengan payload penuh** (satu drone, beban diikat mati di badan; setelah itu coba beban digantung satu drone dulu). Di simulasi drone besar dengan gain bawaan ArduPilot mulai berosilasi begitu tali tegang dan muatan terpaksa dilepas; dengan gain yang cocok lulus.
- Bila satu drone gagal, script melepas muatan. Jangan terbang di atas orang atau bangunan.
- Usahakan hover dengan beban di bawah 60 % throttle.

### Urutan kerja

1. Letakkan muatan. Susun drone melingkar, muatan di tengah, sama jauh. Jarak antar drone minimal 8 m tanpa RTK (4 m dengan RTK), atau ukuran drone termasuk baling-baling + 5 m, pilih yang besar. Di simulasi dengan GPS bergeser ± 1,5 m per arah, jarak 8 m menyempit sampai 4,3 m.
2. Rencana → pilih drone ketua → AB atau Waypoint → *Beberapa drone* → **Multi-lift** → jumlah, panjang tali, kecepatan → upload.
3. Terbang → **Kunci semua gripper**, pasang tali → tahan **Angkat bersama**.
4. Selama terbang: *Jeda*, *Turunkan di sini*, *Bawa kembali ke A*, *Lepas SEKARANG* (muatan jatuh).
5. Selesai: **Bubarkan**, supaya drone bisa terbang sendiri-sendiri lagi. Kembalikan failsafe.

### Tahap uji di lapangan

1. Dua drone, **tanpa tali**, jarak 10 m (panjang tali di rencana 8 m): cek jarak, jeda, matikan link satu drone, tutup Iteragri (tunggu 60 detik), ambil alih satu drone dengan remote (saat bertali, pilih Loiter dan gerakkan pelan: Brake membuat muatan berayun 16° di simulasi). Script berhenti sekali karena tidak ada beban di tali; tekan *Lanjut*.
2. Jarak kerja, tanpa tali.
3. Muatan ringan (10 % kapasitas), tinggi rendah, tali panjang. Coba *Lepas SEKARANG* dengan beban.
4. Naikkan berat bertahap.

### Yang diuji dan yang belum

`test/sitl/multilift_sitl.py` menghubungkan 2–4 ArduCopter 4.6.3 SITL ke satu simulasi fisika (`multilift_sim.cpp`: gaya tali elastis saling menarik, muatan berayun, angin + hembusan, tanah), dengan posisi yang diteruskan lewat GCS (terlambat, hilang, atau putus). Drone simulasi 8 kg (muatan 4 kg per drone) dan 45 kg (25–30 kg per drone), tali 6–12 m, radio dibatasi 38400 bit/detik per drone dengan telemetri QGC biasa. Termasuk 4 drone berjarak 8 m dengan GPS yang masing-masing bergeser sampai ± 1,5 m per arah.

Belum disimulasikan: angin baling-baling antar drone dan ke muatan, tali tersangkut, muatan besar yang bisa berputar (di simulasi muatan = titik), getaran, gangguan magnet. **Belum pernah diterbangkan di drone asli.**

## 4. Uji di SITL

`test/sitl/cargo_sitl.py` menerbangkan misi yang dibuat kode Iteragri di ArduCopter SITL dan memeriksa hasilnya: keempat cara antar, pulang / selesai, dua jenis kait winch, lepas dan jog winch manual, link putus saat jog, formasi 3 drone, dan 3 drone dengan misi masing-masing. Cara menjalankan ada di kepala file.

Untuk mencoba di Iteragri + SITL sendiri: muat kedua file param di atas ke SITL, reboot, lalu buat rencana di halaman Cargo.

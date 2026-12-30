# Protokol GCS ↔ FC (agri dan cargo)

Dokumen ini adalah kontrak antara Iteragri (QGroundControl custom) dan script Lua di flight controller ArduPilot.
Sumber kebenaran di sisi GCS: `src/Agri/AgriProtocol.h` (agri, bagian 1–6) dan `src/Cargo/CargoProtocol.h` (cargo, bagian 7). Kalau salah satu diubah, ubah keduanya.

Profil misi mengikuti halaman misi yang dipilih di Home (halaman Agriculture = profil Semprot).
Script FC yang sudah jadi untuk agri: `fc/scripts/iteragri_agri.lua` (bagian 8), termasuk data dummy untuk uji tampilan.

## 1. Telemetri FC → GCS

Kirim dengan `gcs:send_named_float(name, value)` (pesan MAVLink `NAMED_VALUE_FLOAT`, #251), dari komponen autopilot (compid 1).
GCS mengabaikan nama yang tidak diawali `AG_`. Jika tidak ada telemetri `AG_*` selama 3 detik, status menampilkan "Menunggu data agri" dan kolom sensor di strip data kembali ke `-`.

| Nama       | Satuan | Laju disarankan | Arti |
|------------|--------|-----------------|------|
| `AG_STATE` | enum   | 2–5 Hz          | State mesin agri (tabel 2) |
| `AG_TANK`  | L      | 2 Hz            | Sisa cairan (mis. dari fuel-flow monitor: kapasitas − terpakai) |
| `AG_TCAP`  | L      | 0.2 Hz          | Kapasitas tangki; dipakai untuk persentase |
| `AG_FLOW`  | L/menit| 2 Hz            | Debit terukur flow sensor |
| `AG_FLT`   | 0/1    | 1 Hz            | Pelampung: 1 = ada cairan, 0 = kosong |
| `AG_BKWP`  | index  | 1 Hz            | Index mission WP untuk resume; −1 = tidak ada breakpoint |
| `AG_OBST`  | m      | 2–5 Hz          | Jarak rintangan di arah gerak; −1 = aman/tidak ada |
| `AG_GND`   | m      | 2–5 Hz          | Radar bawah: tinggi di atas tanaman / tanah (rangefinder orientasi 25 = PITCH_270); −1 = tidak ada radar / di luar jangkauan. Tanpa script, GCS memakai `DISTANCE_SENSOR` orientasi 25 |
| `AG_HA`    | ha     | 0.5 Hz          | Luas yang sudah disemprot di misi ini. GCS menampilkannya terhadap luas rencana yang diunggah ke drone itu (*0,69 / 1,17 ha*) |
| `AG_ROFF`  | m      | 2–5 Hz          | Penjaga radar: jalur sedang dinaikkan sebanyak ini; 0 = tidak (bagian 8.7) |
| `AG_FLTV`  | V / 0–1| 2–5 Hz          | v1.9: input pelampung apa adanya (V di pin analog, 0/1 di GPIO, dummy 2,5 / 0,05 V). Tidak dikirim bila tidak ada input. Dipakai menu Kalibrasi (bagian 8.8) |
| `AG_VOL`   | L      | 1 Hz (4 Hz saat uji pompa) | v1.9: cairan terhitung sensor flow sejak script mulai; hanya naik (reset monitor saat refill tidak menurunkannya) |
| `AG_PUMP`  | s      | 1 Hz (4 Hz saat uji pompa) | v1.9: sisa detik uji pompa; 0 = tidak ada uji |

Nama maksimal 10 karakter (batas field MAVLink).

## 2. State (`AG_STATE`)

| Nilai | State        | Kapan |
|-------|--------------|-------|
| 0 | Siaga          | Tidak ada misi semprot berjalan |
| 1 | Menyemprot     | AUTO, pompa sesuai DO_SPRAYER |
| 2 | Berhenti (hold)| Brake/hold karena rintangan atau perintah PAUSE |
| 3 | Tangki habis   | Kosong terdeteksi (pelampung + flow), breakpoint disimpan |
| 4 | Kembali refill | Terbang ke titik refill |
| 5 | Menunggu refill| Sudah mendarat, menunggu isi ulang / ganti baterai |
| 6 | Siap lanjut    | Tangki terisi lagi; menunggu perintah RESUME dari GCS |
| 7 | Menuju titik henti | Takeoff dan terbang ke breakpoint |
| 8 | Selesai        | Misi semprot tuntas |
| 9 | Gangguan sensor| Mis. pelampung bilang ada cairan tetapi flow 0 saat pompa jalan |

Catatan GCS:
- Tombol **"Tahan: Lanjutkan semprot"** hanya muncul saat state = 6 dan telemetri hidup.
- Saat state berubah dari 1/2 ke 3/4, GCS mencatat posisi drone sebagai penanda "Henti #id" di peta. Ini hanya tampilan. Breakpoint yang sebenarnya tetap disimpan oleh FC.
- Pill status di bar atas dan kartu armada memakai warna peringatan untuk state 2, 3, 5, 6, dan 9.

## 3. Perintah GCS → FC

`COMMAND_LONG` dengan `command = MAV_CMD_USER_1 (31010)`, `param1` = aksi:

| param1 | Aksi | Perilaku yang diharapkan di FC |
|--------|------|--------------------------------|
| 1 | RESUME | Jika mendarat: arm + takeoff. Terbang ke breakpoint (Guided), lalu AUTO mulai dari `AG_BKWP` dengan sprayer kembali ON bila breakpoint ada di tengah leg semprot |
| 2 | PAUSE | Brake/hold, pompa OFF, state 2 |
| 3 | RETURN_REFILL | Simpan breakpoint sekarang, pompa OFF, pulang ke titik refill (state 4) |
| 4 | CLEAR_BREAKPOINT | Mulai dari awal: hapus breakpoint (`AG_BKWP` = −1, juga yang tersimpan), state Siaga (kecuali sedang menyemprot di AUTO), misi diatur mulai item pertama. GCS mengirimnya otomatis setelah upload rencana yang berbeda dari rencana di drone |
| 5 | PUMP_TEST (v1.9) | `param2` = detik (0 = stop, maks 120), `param3` = output % (5–100). Hanya disarm: output pompa (`SERVOx_FUNCTION 22`) di-override, lihat 8.8. Ditolak (DENIED) saat armed / terbang, tanpa output pompa (kecuali `AGR_DUMMY = 2`), dan di mode demo |

FC **wajib** membalas `COMMAND_ACK` (`MAV_RESULT_ACCEPTED`, `MAV_RESULT_DENIED`, atau `MAV_RESULT_TEMPORARILY_REJECTED`).
Tanpa ACK, QGC akan mengulang perintah lalu menampilkan error "vehicle did not respond".
Gunakan `mavlink:block_command(31010)` supaya ArduPilot sendiri tidak membalas `UNSUPPORTED`.

Keselamatan: RESUME bisa membuat drone takeoff. Di GCS tombolnya harus ditahan 1,5 detik. Di FC, tolak (DENIED) bila pre-arm gagal, tangki belum terisi, baterai di bawah batas, atau ada zona larangan yang belum dijaga FC (bagian 8.5).

## 4. Struktur misi yang dibuat GCS

Untuk setiap pola "Penyemprotan":

```
DO_CHANGE_SPEED   p1=1 (ground speed), p2=<kecepatan semprot>, p3=-1
DO_SPRAYER        p1=0                      ; pompa mati saat menuju lahan
NAV_WAYPOINT      awal lajur 1
DO_SPRAYER        p1=1                      ; dieksekusi saat WP awal lajur tercapai
NAV_WAYPOINT      akhir lajur 1
DO_SPRAYER        p1=0                      ; dieksekusi saat WP akhir lajur tercapai
NAV_WAYPOINT      (titik detour bila ada rintangan)
NAV_WAYPOINT      awal lajur 2
DO_SPRAYER        p1=1
...
```

- Frame ketinggian `MAV_FRAME_GLOBAL_RELATIVE_ALT` (relatif home) atau `MAV_FRAME_GLOBAL_TERRAIN_ALT` (terrain; pakai radar bawah dengan `WPNAV_RFND_USE=1`).
- Leg semprot = leg yang diawali `DO_SPRAYER p1=1`. Script bisa memakai pola ini untuk menentukan apakah breakpoint berada di tengah leg semprot: cari `DO_SPRAYER` terakhir sebelum index WP breakpoint.
- Pompa tetap diatur library sprayer ArduPilot (`SPRAY_ENABLE=1`, `SERVOx_FUNCTION=22/23`). Output pompa naik sebanding kecepatan dan mati di bawah `SPRAY_SPEED_MIN`.
- Zona larangan ikut dalam upload yang sama sebagai fence exclusion polygon (mission type FENCE, setelah misi), lihat 8.5.
- Acuan **Ikuti track** (lereng): semua NAV_WAYPOINT `MAV_FRAME_GLOBAL_RELATIVE_ALT`. Tinggi tiap waypoint dari sudut yang disimpan dengan Track di GCS: di sudut = tinggi drone saat disimpan (`altitudeRelative`, +3 m bila drone di darat) + tinggi semprot (default 0); di antara sudut linear (segitiga Delaunay antar sudut, lereng rata di tiap segitiga). Di dalam lajur bisa ada NAV_WAYPOINT tambahan (tanpa DO_SPRAYER di antaranya) di garis batas dua segitiga yang lerengnya berbeda, jadi satu leg semprot bisa terdiri dari beberapa waypoint. "Leg semprot" tetap = semua waypoint setelah `DO_SPRAYER p1=1` sampai `DO_SPRAYER p1=0`. Paling banyak 250 waypoint tambahan per area (lebih dari itu toleransi dinaikkan 0,25 → 0,5 → 1 … m).
- Rencana Ikuti track membawa satu item tambahan tepat setelah `DO_CHANGE_SPEED`:

```
DO_SEND_SCRIPT_MESSAGE (217)  p1=7300, p2=<batas minimal radar, m; 0 = penjaga mati>
```

  Dibaca script v1.7+ (bagian 8.7). ArduPilot 4.3+ menyimpan item ini; tanpa script item ini tidak berbuat apa-apa.

Untuk pola **"Semprot per pohon"** (sawit), semua tinggi relatif home:

```
DO_CHANGE_SPEED   p1=1, p2=<kecepatan pindah>, p3=-1
DO_SPRAYER        p1=0
-- per pohon --
NAV_WAYPOINT      pohon, tinggi = tinggi drone pohon itu (Track, atau parameter Tinggi drone)
DO_SPRAYER        p1=1                      ; dijalankan saat tiba di atas pohon
NAV_LOITER_TIME   p1=<detik semprot>, pohon, tinggi sama   ; detik = dosis / debit hover, bulat
DO_SPRAYER        p1=0                      ; dijalankan setelah hover selesai
```

- Pohon dengan dosis 0 hanya mendapat NAV_WAYPOINT.
- `NAV_LOITER_TIME` yang didahului `DO_SPRAYER p1=1` = **hover pohon**. Selama hover pohon script menyetel `SPRAY_SPEED_MIN = 0` (bagian 8.6), sehingga pompa jalan pada `SPRAY_PUMP_MIN` walau drone diam.

## 5. Multi-drone

- Setiap FC harus memiliki system ID unik (`MAV_SYSID` di ArduPilot 4.7, sebelumnya `SYSID_THISMAV`). Dua FC dengan ID yang sama dianggap satu drone oleh GCS (tidak bisa dipilih terpisah; Iteragri menampilkan peringatan bila satu ID terdengar lewat beberapa koneksi). Untuk SITL: `sim_vehicle.py --count N --auto-sysid`.
- GCS memetakan telemetri `AG_*` per kendaraan, sehingga nama yang sama dipakai di semua drone.
- Logika refill/resume berjalan di FC, jadi drone tetap aman walaupun link ke GCS putus. Atur juga failsafe GCS di FC.

## 6. Kerangka Lua (referensi plumbing MAVLink)

Kerangka ini hanya menunjukkan alur kirim dan terima. Implementasi lengkap ada di `fc/scripts/iteragri_agri.lua` (bagian 8).
Cek dokumentasi scripting untuk versi ArduPilot yang dipakai: urutan argumen `mavlink:init()` pernah berubah antar versi. Salin juga folder `libraries/AP_Scripting/modules/MAVLink` ke `APM/scripts/modules/`, dari ArduPilot **master**. Modul versi 4.6 dan sebelumnya membaca ID pesan di posisi lama, padahal firmware 4.7 / master (MAVLink 2.1, sysid 4 byte) menggeser ID pesan dari byte 10 ke 13. Modul master mengenali kedua bentuk dari panjang struct (291 / 298 byte). Periksa ID pesan dengan `decode_header()` sebelum `decode()`: `decode()` error untuk ID yang tidak ada di `msg_map`.

```lua
local mavlink_msgs = require("MAVLink/mavlink_msgs")
local COMMAND_LONG_ID = mavlink_msgs.get_msgid("COMMAND_LONG")
local COMMAND_ACK_ID  = mavlink_msgs.get_msgid("COMMAND_ACK")
local MAV_CMD_USER_1  = 31010
local MAV_RESULT_ACCEPTED, MAV_RESULT_DENIED = 0, 2

mavlink:init(1, 10)                       -- 1 msgid, antrean 10 (cek urutan argumen versi Anda)
mavlink:register_rx_msgid(COMMAND_LONG_ID)
mavlink:block_command(MAV_CMD_USER_1)     -- ArduPilot tidak lagi membalas UNSUPPORTED

local state, tank, tank_cap, flow, float_ok, bk_wp = 0, 0, 10, 0, 1, -1

local function send_telemetry()
  gcs:send_named_float("AG_STATE", state)
  gcs:send_named_float("AG_TANK",  tank)
  gcs:send_named_float("AG_TCAP",  tank_cap)
  gcs:send_named_float("AG_FLOW",  flow)
  gcs:send_named_float("AG_FLT",   float_ok)
  gcs:send_named_float("AG_BKWP",  bk_wp)
end

local function handle_action(action)
  -- 1 RESUME, 2 PAUSE, 3 RETURN_REFILL, 4 CLEAR_BREAKPOINT
  -- kembalikan true jika diterima
  return false
end

local function poll_commands()
  local msg, chan = mavlink:receive_chan()
  if not msg then return end
  -- decode() raises on a message id that is not in the map: check the header first, and never
  -- let one unreadable message stop the script (pcall)
  local ok_dec, m = pcall(function()
    local hdr = mavlink_msgs.decode_header(msg)
    if not hdr or hdr.msgid ~= COMMAND_LONG_ID then return nil end
    return mavlink_msgs.decode(msg, { [COMMAND_LONG_ID] = "COMMAND_LONG" })
  end)
  if not ok_dec or not m or m.command ~= MAV_CMD_USER_1 then return end
  local ok = handle_action(math.floor(m.param1 + 0.5))
  mavlink:send_chan(chan, mavlink_msgs.encode("COMMAND_ACK", {
    command = MAV_CMD_USER_1,
    result = ok and MAV_RESULT_ACCEPTED or MAV_RESULT_DENIED,
    progress = 0, result_param2 = 0,
    target_system = m.sysid, target_component = m.compid,
  }))
end

local function update()
  poll_commands()
  send_telemetry()
  return update, 250   -- 4 Hz
end

return update()
```


## 7. Profil Cargo

Cargo memakai fitur standar ArduCopter; **script tidak wajib**. Semua urutan misi di bawah sudah diterbangkan di SITL ArduCopter 4.6.3 (`test/sitl/cargo_sitl.py`). Pemasangan gripper dan winch: `docs/CARGO.md`.

### 7.1 Telemetri FC → GCS

| Sumber | Pesan | Isi yang dipakai |
|---|---|---|
| ArduPilot (gripper) | `STATUSTEXT` | `Gripper load grabbed` = terkunci, `grabbing` / `releasing` = bergerak, `released` = terbuka. ArduPilot tidak punya telemetri lain untuk gripper; setelah GCS baru tersambung statusnya "Belum diketahui" |
| ArduPilot (`WINCH_TYPE` ≠ 0) | `WINCH_STATUS` (#9005) | `line_length` (m), `speed` (m/s, + = mengulur), `tension` (kg), `status` (flag `MAV_WINCH_STATUS_*`). Winch PWM: panjang = perkiraan, tension selalu NaN |
| ArduPilot | `MISSION_CURRENT` | Tahap (Menuju titik antar, Mengulur tali, Muatan dilepas, ...) dan hitungan *Antar 1 / 2* dibaca dari misi di drone |
| Script Lua (opsional) | `NAMED_VALUE_FLOAT` | tabel di bawah |

| Nama       | Satuan | Laju | Arti |
|------------|--------|------|------|
| `CG_STATE` | enum   | 1–2 Hz | 0 siaga, 1 muatan terpasang, 2 menuju titik antar, 3 di titik antar, 4 menurunkan, 5 dilepas, 6 menggulung, 7 kembali, 8 selesai, 9 gangguan |
| `CG_MASS`  | kg     | 1 Hz | Berat muatan dari load cell; −1 = tidak diketahui |
| `CG_HOOK`  | 0/1    | 1 Hz | Sensor kait: 1 = muatan terpasang, 0 = kosong |

GCS hanya menerima pesan dari komponen autopilot.

### 7.2 Perintah GCS → FC

| Tombol | Perintah | Parameter |
|---|---|---|
| Lepas (konfirmasi: tahan tombol besar) | `MAV_CMD_DO_GRIPPER` (211) | p1 = 1, p2 = 0 (`GRIPPER_ACTION_RELEASE`) |
| Kunci | `MAV_CMD_DO_GRIPPER` | p1 = 1, p2 = 1 (`GRIPPER_ACTION_GRAB`) |
| Ulur / Gulung (selama ditahan, tiap 500 ms) | `MAV_CMD_DO_WINCH` (42600) | p1 = 1, p2 = 1 (panjang relatif), p3 = ±1 m. Link putus saat ditahan: tali berhenti sendiri paling jauh 1 m kemudian |
| Lepas tombol winch | `MAV_CMD_DO_WINCH` | p1 = 1, p2 = 2 (`WINCH_RATE_CONTROL`), p3 = 0, p4 = 0; dikirim 3× (0 / 200 / 600 ms) |
| Jalankan formasi / lanjut otomatis | `MAV_CMD_DO_SET_MISSION_CURRENT` (224) | p1 = item setelah `NAV_LOITER_UNLIM` tempat drone menunggu |

### 7.3 Struktur misi "Antar barang"

Rencana = `NAV_TAKEOFF` (tinggi terbang) + item di bawah. Tinggi relatif home. *tanah* = tinggi tanah titik itu terhadap tanah A.

```
DO_CHANGE_SPEED      1, kecepatan, -1            (VTOL: tipe 0 = airspeed)
[formasi]            NAV_WAYPOINT di atas A (posisi formasi), NAV_LOITER_UNLIM     ; menunggu "Jalankan formasi"
-- tiap titik --
NAV_WAYPOINT         titik, tinggi terbang        ; p1 = 2 s bila titik antar
  Lewat              -
  Lepas di waypoint  DO_GRIPPER lepas, NAV_LOITER_TIME tunggu
  Turun lalu lepas   NAV_WAYPOINT tanah + tinggi lepas (2 s), DO_GRIPPER lepas, NAV_LOITER_TIME tunggu, NAV_WAYPOINT tinggi terbang
  Mendarat           NAV_PAYLOAD_PLACE p1 = tinggi terbang - tanah + 15 m           ; lepas saat menyentuh tanah, naik lagi
                     titik terakhir + Selesai: NAV_LAND
  Winch              NAV_WAYPOINT tanah + tinggi hover (2 s)
                     [kait otomatis]        DO_GRIPPER lepas                        ; kunci badan
                     DO_WINCH 1, 1, +(tinggi hover + kelebihan tali)
                     NAV_LOITER_TIME waktu winch
                     [gripper ujung tali]   DO_GRIPPER lepas
                     NAV_LOITER_TIME tunggu
                     DO_WINCH 1, 1, -(tinggi hover + kelebihan tali)
                     NAV_LOITER_TIME waktu winch
                     NAV_WAYPOINT tinggi terbang
[formasi]            NAV_LOITER_UNLIM setelah tiap titik antar                      ; saling menunggu
-- penutup --
Pulang:              [formasi] NAV_WAYPOINT di atas A, lalu NAV_RETURN_TO_LAUNCH
Selesai:             tanpa item (drone hover di titik terakhir), atau NAV_LAND di atas
```

Perilaku ArduCopter yang menentukan urutan ini:
- **Kecepatan di `DO_WINCH` panjang relatif diabaikan.** Tali berjalan pada `WINCH_RATE_MAX` lalu melambat di ujung (`WINCH_POS_P`). Waktu winch = (L − v/P) / v + ln((v/P) / 0,05) / P + 2 s. *Kecepatan winch* di rencana harus sama dengan `WINCH_RATE_MAX`; editor memperingatkan bila beda.
- **`DO_GRIPPER` setelah `NAV_LAND` tidak pernah jalan** (FC disarm dan misi berhenti). Untuk *Mendarat + Selesai*, Iteragri mengirim perintah lepas saat drone disarm setelah mendarat dalam mode Auto, hanya di halaman Cargo. Bila link putus: tekan Lepas setelah tersambung.
- **`NAV_PAYLOAD_PLACE`** membatalkan diri bila gripper sudah terbuka saat mulai turun, dan naik lagi tanpa melepas bila sudah turun p1 meter tanpa menyentuh tanah.
- Hanya ada **satu gripper** di ArduPilot (param1 diabaikan).
- **ArduPlane 4.6.3 (QuadPlane) tidak punya kode winch.** Gripper dan `NAV_PAYLOAD_PLACE` ada, tetapi belum diuji di SITL ArduPlane.

### 7.4 Formasi (swarm)

- Tiap drone memegang misi lengkapnya sendiri: rute drone depan digeser tetap (utara / timur) ke posisinya, tinggi terbang + posisi × *beda tinggi*. Tinggi lepas, winch, dan mendarat tidak digeser. RTL dan failsafe tiap drone tetap bekerja walau link ke GCS atau drone lain putus.
- Posisi pengikut dipilih supaya jalur dari tempat lepas landas ke formasi tidak bersilangan.
- **Tempat menunggu = `NAV_LOITER_UNLIM`.** Yang pertama (di atas A) dilanjutkan pilot. Berikutnya dilanjutkan GCS otomatis bila **semua** drone sudah menunggu di item yang sama; bila ada drone yang keluar dari misi, pilot yang memutuskan. Tanpa link GCS drone menunggu di situ sampai pilot atau failsafe baterai bertindak: aktifkan `FS_GCS_ENABLE` sesuai prosedur Anda.
- `RTL_ALT` harus lebih rendah dari tinggi terbang, kalau tidak semua drone naik ke tinggi yang sama saat RTL (Iteragri memperingatkan).
- Bukan multi-lift: drone tidak bertukar posisi, jadi tidak boleh mengangkat satu muatan bersama (pakai 7.5).
- **Misi sendiri-sendiri** tidak butuh apa pun di FC: tiap drone memegang rencananya sendiri. Iteragri hanya membandingkan rute yang sedang diedit dengan misi di drone lain dan memperingatkan bila jaraknya < 10 m pada beda tinggi < 5 m (15 m di sekitar tempat lepas landas tidak dihitung; pulang dihitung pada `RTL_ALT`). Peringatan tidak memperhitungkan waktu.

### 7.5 Multi-lift: `iteragri_multilift.lua`

2–4 ArduCopter (4.6+) mengangkat **satu** barang, masing-masing dengan talinya. Satu drone menjadi ketua. Ketua menggerakkan satu *titik pusat* (tempat muatan, dilihat dari atas) sepanjang rute; tiap drone terbang di GUIDED pada pusat + geseran tetapnya sendiri, yaitu tempat ia berdiri saat mulai. Karena itu jarak antar drone di udara = jaraknya di darat (di simulasi menyempit paling banyak 0,7 m sesaat, waktu muatan terangkat).

**Antar drone**: MAVLink `TUNNEL` (385), 128 byte. Drone tidak punya link langsung; **Iteragri meneruskan** (`MLT_CHAN = -1`): paket ketua (10 Hz) ke semua drone lain, paket drone lain (5 Hz) ke ketua, tanpa diubah (pengirim = system ID paket). Tiap detik Iteragri mengirim HELLO (perintah 0 di bawah) supaya script tahu port mana yang dipakai. `MLT_CHAN` ≥ 0: radio langsung antar drone di port MAVLink itu, Iteragri tidak meneruskan.

| `payload_type` | Dari | Isi (little endian) |
|---|---|---|
| 40101 | ketua | u16 sesi, u8 tahap, u8 jumlah, u8 lepas, 2×u8 cadangan, i32 lat, lng pusat, i32 lat, lng A, f32 tinggi, vN, vE, v naik, skala jarak, tinggi takeoff, beban rata-rata, u32 jam ketua (ms). Sebelum mulai juga dikirim (tahap 0) |
| 40102 | semua | u16 sesi, u8 flag (1 armed, 2 GUIDED, 4 terbang, 8 dilepas, 16 takeoff selesai, 32 ikut sesi, 64 mendengar ketua), u8 baterai %, u8 cadangan, i32 lat, lng, f32 tinggi, jarak ke posisinya, throttle, beban, vN, vE, u32 jam ketua dari paket terakhir, u16 lama sejak paket itu (ms) |

**Umur paket**: radio telemetri yang penuh tidak membuang paket, tetapi menahannya beberapa detik. Karena itu yang dihitung umur isinya, bukan saat tibanya. Ketua mengukur waktu bolak-balik dari jam yang dikembalikan; drone lain membandingkan dengan paket tercepat sejauh ini. Terlalu lama = dianggap tidak terdengar.

**Telemetri dikurangi** selama `MLT_ENABLE = 1`: script menyetel `set_message_interval` di port Iteragri (ATTITUDE dan posisi 3 Hz, VFR_HUD 2 Hz, sensor mentah mati, lainnya 1 Hz atau lebih jarang), diulang terus karena QGC bisa meminta lajunya sendiri. `MLT_ENABLE = 0`: laju biasa kembali.

**GCS → ketua**: `COMMAND_LONG` `MAV_CMD_USER_2` (31011), param1: 1 mulai, 2 jeda, 3 lanjut, 4 turunkan di sini, 5 bawa kembali ke A, 6 lepas sekarang, 0 HELLO (ke semua drone, tidak dijawab). Dijawab `COMMAND_ACK`; alasan penolakan sebagai `STATUSTEXT` (`MLT: ditolak: ...`). *Lepas sekarang* juga dikirim Iteragri langsung ke semua drone sebagai `DO_GRIPPER`.

**FC → GCS** (`NAMED_VALUE_FLOAT`, 2 Hz): ketua `ML_PH` tahap, `ML_WHY` alasan berhenti, `ML_DM` jarak terkecil antar drone (m), `ML_N` drone terdengar, `ML_WP` titik; semua drone `ML_ER` jarak ke posisinya (m), `ML_TH` throttle 0–1.

| `ML_PH` | Tahap | Lanjut bila |
|---|---|---|
| 1 | Arming | semua armed (15 detik, selain itu batal) |
| 2 | Lepas landas, tali kendur | semua di 0,55 × tinggi tali, 3 detik |
| 3 | Mengangkat, 0,3 m/s | muatan ± 1,5 m di atas tanah; tiap tali harus ikut memikul, kalau tidak: jeda |
| 4 | Rute | titik terakhir |
| 5 | Menurunkan | tunggu 4 detik, turun; throttle semua drone kembali seperti tanpa beban = muatan di tanah; turun lagi sampai tali kendur |
| 6 | Melepas | semua gripper terbuka, 2 detik |
| 7, 8, 9 | Naik, pulang lewat rute yang sama, mendarat | |

| `ML_WHY` | Ketua menghentikan pusat karena |
|---|---|
| 1 | dijeda operator |
| 2 | ada drone tidak terdengar, atau tidak mendengar ketua, > 1 detik (radio langsung: 0,6) |
| 3 | ada drone tidak di GUIDED (misalnya pilot mengambil alih) atau disarm |
| 4 | ada drone > `MLT_ERR` dari posisinya |
| 5 | dua drone lebih dekat dari 1,3 × `MLT_MIN_D` |

Semua pulih sendiri setelah keadaan baik 1 detik. Drone yang kehilangan ketua mengerem dengan perlambatan yang sama seperti ketua saat kehilangan drone, lalu diam.

**Link putus lebih lama dari `MLT_LOST`**: kedua sisi mulai menghitung pada saat yang sama, jadi bertindak bersamaan tanpa saling mendengar. Sebelum muatan terangkat: mendarat. Dengan muatan: turun lurus 0,3 m/s; throttle sendiri kembali seperti tanpa beban 1,5 detik = muatan di tanah; turun sampai tali kendur; lepas; mendarat. Tanpa muatan: drone yang putus RTL; sisanya naik 6 m dulu, lalu pulang.

**Darurat** (`MLT_CRIT = 1`, terlihat 0,3 detik): dua drone < `MLT_MIN_D`, ada drone jatuh > 3 m di bawah posisinya, atau motor mati saat membawa muatan → **semua melepas muatan**, jarak dilebarkan 1,4×, sisanya pulang. `MLT_CRIT = 0`: muatan tidak dilepas otomatis; hanya jarak yang dilebarkan.

**4 tali**: beda tinggi beberapa cm menentukan siapa yang memikul. Tanpa koreksi, dua drone berhadapan memikul hampir semuanya (terlihat di simulasi). Script menurunkan sedikit drone yang throttle-nya di atas rata-rata (paling banyak 1,5 m, cepat bila tali kendur, karena geseran GPS tanpa RTK mengubah tinggi yang diperlukan). Dengan 2–3 tali ini tidak perlu.

**Selama `MLT_ENABLE = 1`** drone tidak bisa di-arm sendirian (`Arm: multi-lift aktif`). Misi di ketua hanya dibaca sebagai daftar titik, tidak pernah diterbangkan di AUTO.

| Parameter | Default | Arti | Diisi Iteragri |
|---|---|---|---|
| `MLT_ENABLE` | 0 | 1 = ikut multi-lift | ya |
| `MLT_LEAD`, `MLT_COUNT` | 1, 3 | system ID ketua, jumlah drone | ya |
| `MLT_ROPE` | 6 | panjang tali (m) | ya |
| `MLT_SPD` | 2 | kecepatan rute (m/s) | ya |
| `MLT_GNDB`, `MLT_END` | 0, 0 | tanah B terhadap A (m); 0 pulang, 1 mendarat di sekeliling muatan | ya |
| `MLT_ACC` | 0,4 | percepatan mendatar (m/s²); kecil = ayunan kecil | |
| `MLT_MIN_D` | 2,5 | jarak minimal antar drone (m). Di darat minimal 1,6 × ini | tanpa RTK: dinaikkan ke 5 (setelah memakai RTK, kembalikan sendiri ke 2,5) |
| `MLT_ERR` | 1,5 | geseran yang menghentikan rombongan (m) | |
| `MLT_CHAN` | −1 | −1 = diteruskan Iteragri; ≥ 0 = port MAVLink radio langsung (0 = `SERIAL0`, 1 = berikutnya, ...) | |
| `MLT_LOST` | 60 | link putus selama ini (detik): turunkan muatan di tempat. 0 = tetap diam di udara sampai baterai habis | |
| `MLT_CRIT` | 1 | lepas muatan otomatis saat darurat | |
| `MLT_BATT` | 25 | peringatan baterai (%) | |

Jangan memasang `iteragri_agri.lua` dan script ini di FC yang sama: keduanya memakai antrean pesan MAVLink scripting yang sama.

## 8. Script FC `iteragri_agri.lua`

Implementasi bagian 1–4 untuk ArduCopter (fungsi yang dipakai dicek terhadap binding scripting Copter-4.6.3).
Versi 1.9 berjalan di ArduPilot 4.3 sampai 4.7 / master (penjaga radar 8.7: 4.6+; radar CAN NRA24 / MR72: 4.5+):
- Parameter dibuat dengan `Parameter()` + `init()` (4.3+).
- Tanpa binding `mavlink` (sebelum 4.5) atau tanpa folder `modules/MAVLink`: telemetri tetap terkirim, hanya tombol GCS yang tidak dijawab.
- Tanpa `gcs:run_command_int`: sprayer tidak dinyalakan/dimatikan oleh script (tetap mengikuti DO_SPRAYER misi).
- Modul MAVLink yang disertakan adalah versi ArduPilot master: membaca struct pesan 4.6 (291 byte) dan 4.7 / master (298 byte). Dengan modul 4.6.3 (script v1.0–v1.1), firmware 4.7 / master memberi `AGR error: ...mavlink_msgs.lua:71: attempt to concatenate a nil value (field '?')` pada setiap COMMAND_LONG, sehingga siklus script terputus sebelum telemetri terkirim.
- Pesan yang tidak terbaca dilewati dan dilaporkan sekali (`AGR: pesan GCS tak terbaca: ...`); tidak pernah menghentikan logika terbang dan telemetri.
- v1.3: titik henti disimpan di parameter (bertahan saat FC restart / ganti baterai), BRAKE rintangan hanya dari rangefinder sungguhan, dan di `AGR_DUMMY = 2` isi ulang di darat juga dianggap ganti baterai (lihat 8.4).
- v1.3: rencana baru = mulai dari awal (CLEAR_BREAKPOINT dari GCS, atau misi di FC berubah saat di darat; lihat 8.4 langkah 8).
- v1.4: zona larangan (fence polygon) dijaga saat pulang refill dan saat lanjut ke titik henti (lihat 8.5).
- v1.5: telemetri `AG_GND` (radar bawah) dan semprot per pohon (8.6).
- v1.6: radar dummy mode 2 memakai database terrain FC bila ada (8.6).
- v1.7: penjaga radar bawah untuk rencana Ikuti track (8.7).
- v1.8: penjaga radar hanya di leg waypoint, kenaikan tidak menumpuk, radar dummy SITL dari selisih terrain (8.6, 8.7).
- v1.9: pelampung di input analog, radar depan dari proximity, `AG_FLTV` / `AG_VOL` / `AG_PUMP`, uji pompa (8.8). Wiring CUAV X7 Pro: `docs/WIRING_X7PRO.md`.
- Beban script: ArduPilot menghentikan script yang memakai lebih dari `SCR_VM_I_COUNT` (default 10.000) instruksi dalam satu siklus. v1.0–v1.2 membaca seluruh misi setiap 5 detik (±11.500 instruksi pada misi 5 ha / 375 item). v1.3 mencari leg semprot mundur dari waypoint yang dituju sampai `DO_SPRAYER` terakhir (paling jauh 300 item, hasil disimpan per item), dan sidik jari misi dihitung 20 item per siklus, sehingga beban per siklus paling banyak ±2.000 instruksi untuk ukuran misi berapa pun. Memori ±60 KB (heap SITL 200 KB).

### 8.1 Pemasangan

```
APM/scripts/iteragri_agri.lua
APM/scripts/modules/MAVLink/mavlink_msgs.lua
APM/scripts/modules/MAVLink/mavlink_msg_COMMAND_LONG.lua
APM/scripts/modules/MAVLink/mavlink_msg_COMMAND_ACK.lua
```

`SCR_ENABLE = 1`, reboot. Untuk SITL, folder `scripts/` berada di folder kerja SITL (`sim_vehicle.py`: folder tempat perintah dijalankan; Mission Planner SITL: `Documents\Mission Planner\sitl\scripts\`). Tanpa folder `modules/MAVLink` telemetri tetap jalan, hanya tombol GCS yang tidak dijawab (FC mengirim peringatan).

Saat start, script mengirim `AGR: script agri v1.9 jalan, AGR_DUMMY=<n>`. Parameter `AGR_*` dibuat script setelah FC menyala. Jika GCS memuat daftar parameter sebelum itu (mis. FC di-reboot saat GCS tetap terhubung), `AGR_*` belum ada di GCS: muat ulang daftar parameter (Iteragri: Aircraft → Sistem semprot → *Muat ulang parameter*). Kartu *Status script agri* di halaman yang sama menampilkan pesan FC tentang Lua/AGR untuk melacak error.

### 8.2 Parameter (tabel `AGR_`, key 117)

| Parameter | Default | Arti |
|---|---|---|
| `AGR_ENABLE` | 1 | 0 = script diam (tidak kirim telemetri) |
| `AGR_DUMMY` | 0 | 0 = sensor asli, **1 = demo tampilan** (drone tidak digerakkan), 2 = SITL dummy (mengikuti terbang) |
| `AGR_TANK_L` | 20 | Kapasitas tangki [L] (dikirim sebagai `AG_TCAP`) |
| `AGR_EMPTY_L` | 0.5 | Ambang tangki habis [L] |
| `AGR_SWATH_M` | 5 | Lebar semprot untuk menghitung luas [m] |
| `AGR_FLOW_LPM` | 3 | Debit nominal untuk data dummy / perkiraan tanpa flow sensor [L/menit] |
| `AGR_FLOW_IDX` | 0 | Nomor monitor `BATTn` bertipe fuel flow (`BATTn_MONITOR = 11`), 0 = tidak ada |
| `AGR_FLT_PIN` | −1 | Pin GPIO pelampung (high = ada cairan, dibalik dengan `AGR_FLT_INV`), −1 = tidak ada |
| `AGR_OBST_M` | 6 | Jarak rintangan untuk berhenti [m] |
| `AGR_OBST_ACT` | 0 | 0 = hanya lapor `AG_OBST`, 1 = BRAKE saat AUTO (hanya dari rangefinder depan atau radar proximity sungguhan; rintangan dummy tidak pernah menghentikan drone) |
| `AGR_RES_ALT` | 10 | Tinggi takeoff saat RESUME [m] |
| `AGR_BATT_MIN` | 30 | Baterai minimum untuk RESUME [%] |
| `AGR_REFILL_S` | 15 | Lama isi ulang bila tidak ada pelampung, juga untuk data dummy [s] |
| `AGR_BK_IDX` | −1 | *Diisi script.* Titik henti tersimpan: index WP, −1 = tidak ada |
| `AGR_BK_N` | 0 | *Diisi script.* Titik henti: meter ke utara dari home |
| `AGR_BK_E` | 0 | *Diisi script.* Titik henti: meter ke timur dari home |
| `AGR_FLT_ADC` | −1 | v1.9: pin analog pelampung (CUAV X7 ADC 6V6 = 18), −1 = tidak ada. Didahulukan dari `AGR_FLT_PIN` |
| `AGR_FLT_THR` | 1.25 | v1.9: tegangan terbaca di atas ini = ada cairan [V] (dari menu Kalibrasi) |
| `AGR_FLT_INV` | 0 | v1.9: 1 = terbalik (di bawah ambang / LOW = ada cairan) |
| `AGR_OBST_FOV` | 30 | v1.9: radar depan proximity: benda dalam ±derajat ini dari arah depan dihitung |

Fuel-flow monitor ArduPilot melaporkan arus = liter/jam dan mAh terpakai = mL. Script memakai `AG_FLOW = arus / 60` dan `AG_TANK = AGR_TANK_L − mAh/1000`, lalu me-reset monitor (`battery:reset_remaining`) setelah isi ulang.

### 8.3 Data dummy

**`AGR_DUMMY = 1` (demo tampilan)**, ± 2,5 menit per putaran, berulang (waktu dari simulasi script):

| Detik | AG_STATE | Yang terlihat di GCS |
|---|---|---|
| 0–7 | 0 Siaga | tangki penuh, debit 0 |
| 7–25 | 1 Menyemprot | debit ≈ `AGR_FLOW_LPM` ± 5 %, tangki turun (habis setelah ±40 detik semprot), luas naik, WP naik; mulai detik ±19 rintangan mendekat dari 25 m |
| 25–30 | 2 Berhenti | rintangan < `AGR_OBST_M`, berhenti 4 detik, lalu aman (−1) |
| 30–50 | 1 Menyemprot | sampai tangki habis |
| 50–53 | 3 Tangki habis | pelampung 0, `AG_BKWP` = WP henti |
| 53–63 | 4 Kembali refill | |
| 63–76 | 5 Menunggu refill | tangki terisi kembali, pelampung 1 |
| 76–106 | 6 Siap lanjut | menunggu RESUME (tombol *Lanjut semprot*); lanjut sendiri setelah 30 detik |
| +8 | 7 Menuju titik henti | |
| +20 | 1 Menyemprot | putaran kedua |
| +8 | 8 Selesai | |
| +6 | 9 Gangguan sensor | contoh gangguan (pelampung ada, debit 0) |

Perintah GCS di mode demo: PAUSE → Berhenti (sampai RESUME), RESUME (dari Berhenti / Siap lanjut), RETURN_REFILL → Kembali refill dengan titik henti, CLEAR_BREAKPOINT. Semua dijawab `COMMAND_ACK`.

**`AGR_DUMMY = 2` (SITL)**: debit hanya pada leg semprot misi AUTO (leg yang diawali `DO_SPRAYER p1=1`, bagian 4) dan sebanding kecepatan; tangki turun sesuai debit; luas = kecepatan × `AGR_SWATH_M`; rintangan dummy datang ±60 detik sekali saat terbang (jika tidak ada rangefinder), hanya untuk tampilan. Untuk uji cepat di SITL, kecilkan `AGR_TANK_L` (mis. 2 L).
- Baterai SITL: monitor baterai menghitung mAh terpakai terhadap `BATT_CAPACITY` (default 3.300 mAh) walau `SIM_BATT_CAP_AH = 0`. Tanpa ganti baterai, persen turun terus sampai RESUME ditolak di bawah `AGR_BATT_MIN`. v1.3 me-reset monitor baterai ke 100 % saat isi ulang di darat (`AGR: SITL: baterai dianggap diganti`), hanya di mode 2.

Saat data dummy aktif, FC mengirim teks "DATA DUMMY" setiap 30 detik.

### 8.4 Alur refill / resume (`AGR_DUMMY` = 0 atau 2)

1. Menyemprot di AUTO. Tangki ≤ `AGR_EMPTY_L` (atau pelampung kering 1,5 detik di leg semprot) → simpan titik henti (index WP + posisi), sprayer OFF (`MAV_CMD_DO_SPRAYER 0`), mode RTL (SmartRTL bila ada zona larangan tanpa path planner, lihat 8.5) → state 3, lalu 4.
2. Mendarat dan disarm → state 5. Isi ulang terdeteksi: pelampung basah 3 detik (jika `AGR_FLT_ADC` atau `AGR_FLT_PIN` dipasang), selain itu setelah `AGR_REFILL_S` detik → monitor fuel-flow di-reset, tangki = penuh → state 6.
   - Titik henti (WP, posisi relatif home) juga disimpan di `AGR_BK_IDX/N/E`. Jika FC restart (baterai dicabut), script yang baru jalan memulihkannya saat FC di darat, tidak armed, bukan di AUTO, dan home sudah ada → state 5 dengan pesan `titik henti WP n dipulihkan setelah restart`. Tinggi titik henti = tinggi WP itu (frame relatif / terrain), selain itu `AGR_RES_ALT`.
   - Parameter titik henti dihapus saat RESUME memakainya, saat misi selesai, dan saat CLEAR_BREAKPOINT.
3. RESUME (cek: tangki terisi, baterai ≥ `AGR_BATT_MIN`, zona larangan terjaga (8.5), arming berhasil; bila gagal `DENIED`):
   GUIDED → arm → takeoff `AGR_RES_ALT` → terbang ke posisi titik henti → `mission:set_current_cmd(WP henti)` → sprayer ON bila titik henti di tengah leg semprot → AUTO → state 1.
4. PAUSE saat terbang → BRAKE (state 2); RESUME dari state 2 → AUTO.
5. RETURN_REFILL saat terbang → simpan titik henti, sprayer OFF, RTL (atau SmartRTL, 8.5).
6. Pilot mengambil alih (mode lain) saat state 7 → state 2 (di udara) atau 6 (di darat).
7. Misi selesai (`MISSION_COMPLETE`) → state 8. Gangguan (hanya dengan flow sensor asli): pelampung ada, leg semprot, debit < 0,15 L/menit selama 4 detik → state 9 (hanya laporan).
8. Rencana baru (pilot tidak melanjutkan misi lama): CLEAR_BREAKPOINT, atau misi di FC berubah. Untuk yang kedua, script menyimpan sidik jari misi (jumlah item + hash perintah dan posisi semua item, 20 item per siklus) saat titik henti disimpan, saat dipulihkan setelah restart, dan saat misi selesai; selama drone di darat (disarmed) sidik jari dicek tiap 2 detik. Keduanya → titik henti dan `AGR_BK_*` dihapus, `mission:set_current_cmd(0)`, state 0 (`AGR: Siaga (rencana baru di drone)` / `(perintah GCS)`). Saat state 7 di udara, drone di-BRAKE dulu. Mengirim ulang misi yang sama tidak mengubah apa pun.

### 8.5 Zona larangan (fence) — v1.4

Zona larangan dari editor semprot dikirim Iteragri bersama misi sebagai **fence exclusion polygon** (`MAV_MISSION_TYPE_FENCE`, `MAV_CMD_NAV_FENCE_POLYGON_VERTEX_EXCLUSION`), bentuk asli tanpa margin. Saat drone punya zona di fence dan disarm, Iteragri menyetel:

| Parameter | Nilai |
|---|---|
| `FENCE_TYPE` | + 4 (polygon); jika fence sebelumnya mati: `(FENCE_TYPE & 1) \| 4` |
| `FENCE_ACTION` | 0 → 1 (RTL or Land), nilai lain tetap |
| `FENCE_ENABLE` | 1 |
| `AVOID_ENABLE` | + 1 (fence) |
| `GUID_OPTIONS` | + 64 (GUIDED lewat waypoint nav / path planning) |
| `OA_TYPE` | 0 → 2, 1 → 3 (Dijkstra); perlu restart FC (sebelum itu pre-arm gagal) |

Script (dibaca: `fence:present()` bit 4 = ada polygon; `OA_TYPE` dibaca sekali saat script mulai = nilai yang dipakai path planner sejak boot):
- **Pulang refill / RETURN_REFILL:** ada zona dan `OA_TYPE` saat boot bukan 2/3 → SmartRTL (menyusuri jalur yang sudah dilalui); SmartRTL ditolak → RTL + `AGR: SmartRTL ditolak, RTL lurus`. Selain itu RTL (memutari zona dengan Dijkstra).
- **RESUME:** ada zona dan polygon fence tidak aktif (`fence:get_enabled_fences()`) → `DENIED` (`lanjut ditolak: fence zona belum aktif`); path planner tidak aktif → `DENIED` (`lanjut ditolak: OA_TYPE blm aktif, restart FC`). Bila `GUID_OPTIONS` belum punya bit 6, script menambahkannya (`param:set`, tidak disimpan) sebelum GUIDED.
- Tanpa zona perilaku sama dengan v1.3.

### 8.6 Radar bawah dan semprot per pohon — v1.5 / v1.6

- **`AG_GND`**:
  - Mode 0 / 2: `rangefinder:distance_cm_orient(25)` / 100 bila `has_data_orient(25)`, −1 bila ≥ 98 % jangkauan maksimum.
  - Mode 2 tanpa radar (v1.8): tinggi di atas home − `terrain:height_terrain_difference_home(true)` bila `terrain:enabled()` dan `terrain:status() == TerrainStatusOK` (SITL dengan `SIM_TERRAIN = 1` menggeser tanahnya tepat sebesar selisih ini); selain itu tinggi di atas home (tanah SITL datar). −1 di atas 30 m. v1.6–v1.7 memakai `height_above_terrain` absolut, yang salah bila tinggi home SITL tidak sama dengan data terrain.
  - Mode 1 (demo): ±3 m saat menyemprot / berhenti, 8 m saat kembali, ±0,15 m di darat.
- **Hover pohon**:
  - Kondisi: mode AUTO, misi berjalan, item NAV saat ini `NAV_LOITER_TIME` (19), dan `DO_SPRAYER` terakhir sebelumnya p1=1.
  - Selama itu script menyimpan `SPRAY_SPEED_MIN` lalu `param:set("SPRAY_SPEED_MIN", 0)` (tidak disimpan ke EEPROM), sehingga pompa jalan pada `SPRAY_PUMP_MIN`.
  - Nilai lama dikembalikan begitu kondisi berakhir: hover selesai, ganti mode, misi berhenti.
  - Nilai 0 dibiarkan; FC restart memakai nilai tersimpan.
  - Di mode 2, debit dummy juga mengalir selama hover pohon (tangki turun).
- Tangki habis saat hover pohon: titik henti = item `NAV_LOITER_TIME` itu; setelah RESUME pohon itu disemprot penuh lagi.

### 8.7 Penjaga radar bawah — v1.7 / v1.8

- **Batas** (`radar_min`): param2 item `DO_SEND_SCRIPT_MESSAGE` dengan param1 = 7300 di 30 item pertama misi. Dibaca saat script mulai dan tiap 2 detik selama disarm; juga dari `mission_receive()` saat item itu dijalankan (misi diunggah sambil terbang). Tidak ada item / param2 = 0 → penjaga mati.
- **Aktif** saat: batas > 0, mode AUTO, armed, terbang, misi berjalan, item NAV saat ini `NAV_WAYPOINT` (16) atau `NAV_SPLINE_WAYPOINT` (82) — tidak saat `NAV_TAKEOFF` / `NAV_LAND` dsb. (v1.8) — dan binding `poscontrol:set_posvelaccel_offset` ada (ArduPilot 4.6+; di firmware lama satu kali `AGR: radar jaga perlu ArduPilot 4.6+`).
- **Kenaikan** (`AG_ROFF`, m), tiap siklus 100 ms, dari radar bawah (`AG_GND`; mode 2 tanpa rangefinder: radar dummy):
  - kenaikan tercapai (perkiraan) mengikuti kenaikan yang diminta dengan laju `WPNAV_SPEED_UP` / `WPNAV_SPEED_DN` (dibaca saat start; default 2,5 / 1,5 m/s).
  - radar < batas → kenaikan diminta = max(kenaikan diminta, tercapai + kekurangan), paling banyak 10 m (v1.8; v1.7 menambah terus selama radar kurang, sehingga menumpuk saat drone masih naik); `AGR: radar x m < y m: naik` paling sering tiap 10 detik.
  - radar > batas + 1 m → turun 0,5 m/s (tidak melewati batas + 1 m) sampai 0.
  - di luar jangkauan radar → turun 0,5 m/s; tanpa bacaan radar → kenaikan ditahan.
- Kenaikan dikirim sebagai offset posisi vertikal position controller (NED, naik = negatif), diulang tiap siklus (ArduPilot menghapus offset 3 detik tanpa pembaruan) dan dihaluskan oleh ArduPilot dalam batas `WPNAV_SPEED_UP` / `WPNAV_SPEED_DN`. Mendatar tidak diubah, jadi lajur dan sprayer berjalan terus.
- Keluar dari AUTO (RTL, refill, pilot, misi selesai) → offset 0.

Uji di PC tanpa FC: `pip install lupa` lalu `python3 fc/test/test_iteragri_agri.py` (protokol, state, perintah) dan `python3 fc/test/test_flight_sim.py` (terbang 1 ha dan 5 ha dengan model copter: refill berulang, rintangan, restart FC, jumlah instruksi Lua per siklus).

### 8.8 Kalibrasi dan sensor X7 Pro — v1.9

- **Tabel parameter** `AGR_` kini 24 slot (17–20 dipakai: `FLT_ADC`, `FLT_THR`, `FLT_INV`, `OBST_FOV`). Indeks lama tidak berubah, jadi nilai tersimpan tetap.
- **Pelampung analog** (`AGR_DUMMY = 0`): `analog:channel()` dibuat sekali, `set_pin(AGR_FLT_ADC)`, `voltage_average()` = `AG_FLTV`; ada cairan = bacaan > `AGR_FLT_THR` (dibalik oleh `AGR_FLT_INV`). Di CUAV X7, ADC 6V6 terbaca setengah tegangan sebenarnya (hwdef `SCALE(1)`), jadi sensor 5 V terbaca ±2,5 V; ambang dari kalibrasi memakai angka terbaca. Input pelampung (analog atau GPIO) juga dipakai untuk mendeteksi isi ulang di state 5 (basah 3 detik).
- **Radar depan proximity**: bila tidak ada rangefinder orientasi 0 dan `proximity:get_status()` = 2 (Good), `AG_OBST` = jarak terkecil dari `get_object_angle_and_distance(i)` dengan sudut dalam ±`AGR_OBST_FOV` (0° = depan); −1 bila tidak ada. Bacaan ini dianggap radar sungguhan, jadi `AGR_OBST_ACT = 1` mengerem di AUTO.
- **Volume** `AG_VOL`: mode 0 dengan monitor fuel-flow = jumlah kenaikan `consumed_mah`/1000 (reset monitor saat refill tidak mengurangi); dummy / tanpa sensor = integral debit.
- **Uji pompa** (perintah 5): kanal = `SRV_Channels:find_channel(22)`; PWM = `SERVOn_MIN + output × (MAX − MIN)` (terbalik bila `SERVOn_REVERSED`), seperti AC_Sprayer; `set_output_pwm_chan_timeout(kanal, pwm, 300)` diulang tiap siklus 100 ms. Berhenti saat waktunya habis, perintah stop, armed, ganti `AGR_DUMMY`, atau `AGR_ENABLE = 0`; saat berhenti output diset `MIN` 100 ms lalu dilepas ke AC_Sprayer. Safety switch harus mati (atau `BRD_SAFETY_DEFLT = 0`) agar output keluar. Selama uji, debit dummy / perkiraan = `AGR_FLOW_LPM` × output %. `AGR_DUMMY = 2` tanpa output pompa: hanya debit dummy.
- **Menu Kalibrasi GCS** (Aircraft → Kalibrasi) memakai `AG_GND`, `AG_OBST` (atau `DISTANCE_SENSOR` tanpa script), `AG_FLOW`, `AG_VOL`, `AG_PUMP`, `AG_FLTV`, `AG_FLT`, lalu menulis `RNGFNDn_GNDCLEAR` / `_GNDCLR`, `BATTn_AMP_PERVLT`, `AGR_FLT_THR`, `AGR_FLT_INV`, `AGR_OBST_*`.

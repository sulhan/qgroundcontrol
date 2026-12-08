# Protokol GCS ↔ FC (agri dan cargo)

Dokumen ini adalah kontrak antara Iteragri (QGroundControl custom) dan script Lua di flight controller ArduPilot.
Sumber kebenaran di sisi GCS: `src/Agri/AgriProtocol.h` (agri, bagian 1–6) dan `src/Cargo/CargoProtocol.h` (cargo, bagian 7). Kalau salah satu diubah, ubah keduanya.

Profil misi di Fly view dipilih otomatis per drone dari telemetri di bawah: `AG_*` → Semprot, `WINCH_STATUS` atau `CG_*` → Cargo. Operator juga bisa memilih profil tetap di laci ⋯.

## 1. Telemetri FC → GCS

Kirim dengan `gcs:send_named_float(name, value)` (pesan MAVLink `NAMED_VALUE_FLOAT`, #251), dari komponen autopilot (compid 1).
GCS mengabaikan nama yang tidak diawali `AG_`. Jika tidak ada telemetri `AG_*` selama 3 detik, status menampilkan "Menunggu data agri" dan profil Otomatis kembali ke Umum.

| Nama       | Satuan | Laju disarankan | Arti |
|------------|--------|-----------------|------|
| `AG_STATE` | enum   | 2–5 Hz          | State mesin agri (tabel 2) |
| `AG_TANK`  | L      | 2 Hz            | Sisa cairan (mis. dari fuel-flow monitor: kapasitas − terpakai) |
| `AG_TCAP`  | L      | 0.2 Hz          | Kapasitas tangki; dipakai untuk persentase |
| `AG_FLOW`  | L/menit| 2 Hz            | Debit terukur flow sensor |
| `AG_FLT`   | 0/1    | 1 Hz            | Pelampung: 1 = ada cairan, 0 = kosong |
| `AG_BKWP`  | index  | 1 Hz            | Index mission WP untuk resume; −1 = tidak ada breakpoint |
| `AG_OBST`  | m      | 2–5 Hz          | Jarak rintangan di arah gerak; −1 = aman/tidak ada |
| `AG_HA`    | ha     | 0.5 Hz          | Luas yang sudah disemprot di misi ini |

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
- Panel memberi bingkai peringatan untuk state 2, 3, 5, 6, dan 9.

## 3. Perintah GCS → FC

`COMMAND_LONG` dengan `command = MAV_CMD_USER_1 (31010)`, `param1` = aksi:

| param1 | Aksi | Perilaku yang diharapkan di FC |
|--------|------|--------------------------------|
| 1 | RESUME | Jika mendarat: arm + takeoff. Terbang ke breakpoint (Guided), lalu AUTO mulai dari `AG_BKWP` dengan sprayer kembali ON bila breakpoint ada di tengah leg semprot |
| 2 | PAUSE | Brake/hold, pompa OFF, state 2 |
| 3 | RETURN_REFILL | Simpan breakpoint sekarang, pompa OFF, pulang ke titik refill (state 4) |
| 4 | CLEAR_BREAKPOINT | Hapus breakpoint, `AG_BKWP` = −1 |

FC **wajib** membalas `COMMAND_ACK` (`MAV_RESULT_ACCEPTED`, `MAV_RESULT_DENIED`, atau `MAV_RESULT_TEMPORARILY_REJECTED`).
Tanpa ACK, QGC akan mengulang perintah lalu menampilkan error "vehicle did not respond".
Gunakan `mavlink:block_command(31010)` supaya ArduPilot sendiri tidak membalas `UNSUPPORTED`.

Keselamatan: RESUME bisa membuat drone takeoff. Di GCS tombolnya harus ditahan 1,5 detik. Di FC, tolak (DENIED) bila pre-arm gagal, tangki belum terisi, atau baterai di bawah batas.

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

## 5. Multi-drone

- Setiap FC harus memiliki system ID unik (`MAV_SYSID` di ArduPilot 4.7, sebelumnya `SYSID_THISMAV`).
- GCS memetakan telemetri `AG_*` per kendaraan, sehingga nama yang sama dipakai di semua drone.
- Logika refill/resume berjalan di FC, jadi drone tetap aman walaupun link ke GCS putus. Atur juga failsafe GCS di FC.

## 6. Kerangka Lua (referensi plumbing MAVLink)

Kerangka ini hanya menunjukkan alur kirim dan terima. Logika tangki, breakpoint, dan resume tetap ditulis di sisi FC.
Cek dokumentasi scripting untuk versi ArduPilot yang dipakai: urutan argumen `mavlink:init()` pernah berubah antar versi. Salin juga folder `libraries/AP_Scripting/modules/MAVLink` ke `APM/scripts/modules/`.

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
  local m = mavlink_msgs.decode(msg, { [COMMAND_LONG_ID] = "COMMAND_LONG" })
  if m.command ~= MAV_CMD_USER_1 then return end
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

Cargo memakai fitur standar ArduPilot. **Script tidak wajib**; script hanya menambah data load cell dan status antar.

### 7.1 Telemetri FC → GCS

| Sumber | Pesan | Isi yang dipakai |
|---|---|---|
| ArduPilot (winch aktif, `WINCH_TYPE` ≠ 0) | `WINCH_STATUS` (#9005) | `line_length` (m), `speed` (m/s, + = mengulur), `tension` (kg), `status` (flag `MAV_WINCH_STATUS_*`) |
| Script Lua (opsional) | `NAMED_VALUE_FLOAT` | tabel di bawah |

| Nama       | Satuan | Laju | Arti |
|------------|--------|------|------|
| `CG_STATE` | enum   | 1–2 Hz | 0 siaga, 1 muatan terpasang, 2 menuju titik antar, 3 di titik antar, 4 menurunkan, 5 dilepas, 6 menggulung, 7 kembali, 8 selesai, 9 gangguan |
| `CG_MASS`  | kg     | 1 Hz | Berat muatan dari load cell; −1 = tidak diketahui |
| `CG_HOOK`  | 0/1    | 1 Hz | Sensor kait: 1 = muatan terpasang, 0 = kosong |

GCS hanya menerima pesan dari komponen autopilot. Jika tidak ada data cargo selama 5 detik, status menampilkan "Cargo: menunggu data".

### 7.2 Perintah GCS → FC (tombol di Fly view)

| Tombol | Perintah | Parameter |
|---|---|---|
| Lepas muatan (tahan) | `MAV_CMD_DO_GRIPPER` (211) | p1 = 1 (gripper), p2 = 0 (`GRIPPER_ACTION_RELEASE`) |
| Kunci gripper | `MAV_CMD_DO_GRIPPER` | p1 = 1, p2 = 1 (`GRIPPER_ACTION_GRAB`) |
| Ulur tali 2 m | `MAV_CMD_DO_WINCH` (42600) | p1 = 1, p2 = 1 (`WINCH_RELATIVE_LENGTH_CONTROL`), p3 = +2, p4 = 0,5 |
| Gulung tali 2 m | `MAV_CMD_DO_WINCH` | p1 = 1, p2 = 1, p3 = −2, p4 = 0,5 |
| Stop winch | `MAV_CMD_DO_WINCH` | p1 = 1, p2 = 2 (`WINCH_RATE_CONTROL`), p3 = 0, p4 = 0 |

### 7.3 Struktur misi "Antar barang"

Semua NAV memakai posisi titik antar dan frame `MAV_FRAME_GLOBAL_RELATIVE_ALT`. Perintah DO dijalankan ArduPilot saat NAV sebelumnya selesai (drone tiba).

```
[DO_CHANGE_SPEED  tipe 1 (ground) atau 0 (airspeed untuk VTOL), kecepatan jelajah]   jika kecepatan > 0
NAV_WAYPOINT      titik antar, tinggi jelajah
[DO_VTOL_TRANSITION 3 (MC)]                                                          jika VTOL + opsi hover
-- Mendarat & lepas --
NAV_PAYLOAD_PLACE p1 = batas turun, tinggi jelajah
-- Winch --
NAV_WAYPOINT      tinggi hover
DO_WINCH          1, 1, +panjang tali, kecepatan winch
NAV_LOITER_TIME   ceil(panjang/kecepatan + 2) s, tinggi hover
DO_GRIPPER        1, 0 (lepas)
NAV_LOITER_TIME   tunggu setelah lepas
DO_WINCH          1, 1, −panjang tali, kecepatan winch
NAV_LOITER_TIME   ceil(panjang/kecepatan + 2) s
-- Lepas di udara --
NAV_WAYPOINT      tinggi lepas
DO_GRIPPER        1, 0 (lepas)
NAV_LOITER_TIME   tunggu setelah lepas
-- penutup --
NAV_WAYPOINT      titik antar, tinggi jelajah
[DO_VTOL_TRANSITION 4 (FW)]                                                          jika VTOL + opsi hover
```

Hal yang perlu dicek di SITL sebelum terbang:
- `NAV_PAYLOAD_PLACE` dan `DO_WINCH` di misi didukung ArduCopter. Untuk ArduPlane/QuadPlane, cek dukungan di versi firmware yang dipakai, termasuk `NAV_LOITER_TIME` dalam mode VTOL setelah `DO_VTOL_TRANSITION`.
- Arah tanda panjang tali (`+` = mengulur) dan kecepatan winch sesuai backend winch (`WINCH_TYPE`).

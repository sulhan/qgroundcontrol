# Wiring sensor semprot: CUAV X7 Pro

Radar depan dan radar bawah dipasang di **satu bus CAN2** dan dicatu **12 V terpisah**. Waterflow masuk **M13 (GPIO 62)** lewat penurun level. Pelampung 0/5 V masuk **port ADC 6,6 V (pin 18)**. Satu papan antarmuka kecil (7 komponen) menjaga sinyal 5 V tidak langsung masuk ke pin 3,3 V FC.

Halaman yang sama dengan tampilan lebih rapi: [`wiring/wiring_x7pro.html`](wiring/wiring_x7pro.html).
Kalibrasi setelah dipasang: Iteragri → Aircraft → **Kalibrasi** (perlu script agri v1.9).

| Sensor | Port X7 Pro | ArduPilot |
|---|---|---|
| Radar depan Nanoradar MR72 (CAN), ID sensor **1** | CAN2 | `PRX1_TYPE 17`, `PRX1_RECV_ID 1` |
| Radar bawah Nanoradar NRA24 (CAN), ID sensor **2** | CAN2 (bus yang sama) | `RNGFND1_TYPE 39`, `RNGFND1_ORIENT 25`, `RNGFND1_RECV_ID 2` |
| Waterflow Hall 3 kabel, 5 V | M13 = GPIO 62 (lewat papan antarmuka) | `SERVO13_FUNCTION -1`, `BATT2_MONITOR 11`, `BATT2_CURR_PIN 62` |
| Pelampung output 0/5 V | ADC pin 3 (ADC 6V6) = pin analog 18 | `AGR_FLT_ADC 18` (script v1.9) |

## Gambar 1. Sambungan ke X7 Pro

![Sambungan radar, waterflow dan pelampung ke CUAV X7 Pro](wiring/wiring_x7pro_sambungan.svg)

Kabel 12 V oranye, 5 V merah, GND hitam, CAN_H kuning, CAN_L hijau. Biru: pulsa waterflow, ungu: sinyal pelampung. Titik bulat berarti tersambung, persilangan tanpa titik tidak tersambung. Pin 1 tiap port JST-GH = 5V+. Urutan pin dari pinout X7 di wiki ArduPilot: cocokkan dengan label carrier board sebelum menyolder.

### Sambungan per kabel

| Dari | Ke | Fungsi | Catatan |
|---|---|---|---|
| BEC 12 V (+) | VCC MR72 dan VCC NRA24 | catu radar | MR72 menarik ±0,5 A bila dicatu 5 V: jangan ambil dari port CAN X7 |
| BEC GND | GND MR72, GND NRA24, CAN2 pin 4 | ground | ground bersama radar–FC wajib |
| CAN_H MR72 dan NRA24 | CAN2 pin 2 | CAN_H | satu bus, pilin dengan CAN_L |
| CAN_L MR72 dan NRA24 | CAN2 pin 3 | CAN_L | 500 kbit/s |
| CAN2 pin 1 (5V+) | — | — | biarkan kosong |
| ADC pin 1 (5V+) | J1 5V | catu sensor | dipakai waterflow + pelampung, ±30 mA |
| ADC pin 3 (ADC 6V6) | J1 FLT | sinyal pelampung | ArduPilot pin analog 18 |
| ADC pin 4 (GND) | J1 GND | ground | |
| M13 S | J2 SIG | pulsa waterflow | GPIO 62, `SERVO13_FUNCTION = -1` |
| M13 − | J2 GND | ground | M13 + (servo rail) kosong |
| Waterflow +5V, GND, sinyal | J3 5V, J3 GND, J3 SIG | sensor | sinyal masuk penurun level |
| Pelampung VCC, GND, OUT | J4 5V, J4 GND, J4 OUT | sensor | output 0/5 V |

Warna kabel radar berbeda antar batch dan penjual: ikuti label fungsi di kabel atau manual radar.

## Gambar 2. Papan antarmuka

![Skema papan antarmuka](wiring/wiring_x7pro_papan_antarmuka.svg)

Pin M13 dan input analog X7 bekerja di 3,3 V, sensor di 5 V.
- **Waterflow:** penurun level dengan dioda. R1 10 kΩ dan R2 20 kΩ menahan titik sinyal di 3,33 V. Saat sensor menarik ke bawah, D1 menghantar dan titik turun ke ±0,4 V. Aman untuk sensor open-collector (NPN) maupun yang mengeluarkan 5 V. R3 1 kΩ membatasi arus bila pin M13 masih output PWM sebelum `SERVO13_FUNCTION = -1` berlaku.
- **Pelampung:** langsung ke input 6,6 V, R4 1 kΩ seri sebagai pelindung, R5 47 kΩ pull-down. Pelampung NPN (open-collector): R5 diganti 10 kΩ ke +5 V.

| Komponen | Nilai | Fungsi |
|---|---|---|
| R1 | 10 kΩ ¼ W | pull-up titik sinyal waterflow |
| R2 | 20 kΩ (atau 22 kΩ) | bersama R1 menahan sinyal di 3,3 V |
| R3 | 1 kΩ | seri ke M13, pelindung pin |
| D1 | Schottky BAT54 atau 1N5819 | penurun level, katoda ke sensor |
| R4 | 1 kΩ | seri ke ADC 6V6, pelindung pin |
| R5 | 47 kΩ | pull-down pelampung (NPN: 10 kΩ ke +5 V) |
| C1 | 100 nF | peredam derau catu sensor |
| J1 | JST-GH 1,25 mm 4 pin | kabel ke port ADC X7 |
| J2 | header servo 3 pin | kabel ke M13 (S dan −) |
| J3, J4 | 3 pin (JST-XH atau sesuai sensor) | ke waterflow dan pelampung |

## Parameter ArduPilot (4.6)

File param siap muat ada di [`params/`](params/): `X7Pro_sensor_1_dasar.param` (jenis sensor, CAN2, M13, BATT2), reboot, lalu `X7Pro_sensor_2_detail.param` (RECV_ID, jangkauan, pin pulsa, AGR_*; parameter ini baru muncul setelah reboot). ArduPilot 4.7: `X7Pro_sensor_2_detail_AP47.param`. Format Mission Planner (`NAMA,NILAI`), bisa dimuat di Iteragri / QGC (Aircraft → Konfigurasi → Parameters → Tools → Load from file) dan Mission Planner.

Reboot FC setelah mengubah parameter CAN, RNGFND, PRX, BATT2 dan SERVO13. Tombol **Atur sesuai wiring** di Aircraft → Kalibrasi mengisi parameter ini. Parameter "kalibrasi" diisi dari menu yang sama.

| Parameter | Nilai | Untuk |
|---|---|---|
| `CAN_P2_DRIVER` | 2 | CAN2 memakai driver ke-2 |
| `CAN_D2_PROTOCOL` | 14 | RadarCAN (NanoRadar / Hexsoon) |
| `CAN_P2_BITRATE` | 500000 | bus radar |
| `PRX1_TYPE` | 17 | radar depan MR72 |
| `PRX1_RECV_ID` | 1 | ID sensor MR72 |
| `PRX1_ORIENT` | 0 | 1 bila radar terpasang terbalik |
| `PRX1_YAW_CORR` | 0 | koreksi arah bila radar tidak lurus ke depan |
| `AGR_OBST_M` | 6 | jarak berhenti (m) |
| `AGR_OBST_ACT` | 1 | rem (BRAKE) di AUTO saat rintangan |
| `AGR_OBST_FOV` | 30 | radar depan: sudut kiri/kanan yang dihitung (°), script v1.9 |
| `RNGFND1_TYPE` | 39 | radar bawah NRA24 CAN |
| `RNGFND1_ORIENT` | 25 | menghadap ke bawah |
| `RNGFND1_RECV_ID` | 2 | ID sensor NRA24 |
| `RNGFND1_MIN_CM` / `RNGFND1_MAX_CM` | 50 / 4000 | jangkauan dipakai |
| `RNGFND1_GNDCLEAR` | kalibrasi | tinggi radar dari tanah (cm) |
| `SERVO13_FUNCTION` | -1 | M13 jadi GPIO 62 |
| `BATT2_MONITOR` | 11 | waterflow (fuel flow) |
| `BATT2_CURR_PIN` | 62 | pin pulsa |
| `BATT2_AMP_PERVLT` | kalibrasi | mL per pulsa = 1000 / (pulsa per liter) |
| `BATT2_LOW_VOLT` / `BATT2_CRT_VOLT` | 0 / 0 | **wajib 0**: monitor fuel flow selalu melapor 1,0 V; default Copter 10,5 V membuat pre-arm gagal ("Battery 2 low voltage failsafe") |
| `AGR_FLOW_IDX` | 2 | script membaca BATT2 |
| `AGR_FLT_ADC` | 18 | pelampung di ADC 6V6, script v1.9 |
| `AGR_FLT_PIN` | -1 | tidak memakai GPIO |
| `AGR_FLT_THR` / `AGR_FLT_INV` | kalibrasi | ambang (V terbaca) dan arah |
| `SERVO9_FUNCTION` / `SERVO10_FUNCTION` | 22 / 23 | pompa / spinner (contoh, sesuaikan) |

ArduPilot 4.7 memakai meter: `RNGFND1_MIN = 0.5`, `RNGFND1_MAX = 40`, `RNGFND1_GNDCLR` (m) menggantikan `MIN_CM`, `MAX_CM` dan `GNDCLEAR` (cm). Menu Kalibrasi memilih nama yang ada di drone.

## Cek sebelum terbang

1. **Ganti ID sensor radar** dengan software Nanoradar (NSM tools + CAN box) sebelum dipasang: MR72 = 1, NRA24 = 2. Pabrik mengirim keduanya dengan ID 0. ArduPilot meneruskan semua frame radar CAN ke semua driver radar (satu daftar `MultiCAN`), jadi ID yang sama atau ID 0 (`RECV_ID 0` = terima semua) membuat bacaan tercampur: driver MR72 membaca frame status NRA24 sebagai jumlah objek, NRA24 bisa membaca frame MR72 sebagai jarak. Pastikan firmware radar versi CAN untuk ArduPilot (tanyakan ke Nanoradar).
2. **Ukur terminasi CAN** saat semua mati: CAN_H ke CAN_L ≈ 60 Ω. Jika ≈ 120 Ω, tambah resistor 120 Ω di ujung bus. Jika ≈ 40 Ω, ada terminasi berlebih.
3. **Ukur port ADC** sebelum papan antarmuka dipasang: pin 1 ke pin 4 = 5,0 V.
4. **Isi parameter** (file 1, reboot, file 2). Pesan `FuelFlow: Failed to attach to pin 62` berarti `SERVO13_FUNCTION` belum −1 atau FC belum di-reboot. Pre-arm `Battery 2 low voltage failsafe` berarti `BATT2_LOW_VOLT` belum 0.
5. **Kalibrasi** di Aircraft → Kalibrasi: radar bawah (tinggi di darat), radar depan (target pada jarak meteran, alarm palsu), waterflow (uji pompa ke gelas ukur), pelampung (kering lalu terendam).
6. Bacaan ADC 6V6 di ArduPilot X7 adalah **setengah** tegangan sebenarnya (hwdef CUAV-X7 sengaja dibiarkan `SCALE(1)` agar setup lama tidak berubah). Pelampung 5 V terbaca ±2,5 V. Kalibrasi pelampung memakai angka terbaca.

## Gambar 3. Alternatif: radar bawah lewat UART

![Radar bawah UART ke TELEM2](wiring/wiring_x7pro_radar_uart.svg)

Untuk radar bawah versi UART (NRA24 UART atau Ainstein US-D1): TX radar ke RX TELEM2 (pin 3), RX radar ke TX TELEM2 (pin 2), GND ke pin 6, catu 12 V dari BEC. `SERIAL2_PROTOCOL 9`, `SERIAL2_BAUD 115`, `RNGFND1_TYPE 11`, `RNGFND1_ORIENT 25`. CAN2 hanya berisi MR72: ID 1 tetap boleh, atau biarkan ID 0 dengan `PRX1_RECV_ID 0`.

Sumber: hwdef `CUAV-X7` dan driver NRA24, MR72, `MultiCAN` dan fuel-flow di ArduPilot 4.6.3; pinout carrier X7 dan pin ADC 18 / 4 dari wiki ArduPilot (CUAV X7 family); daya radar dari protokol MR72 Nanoradar dan manual NRA24.

# Iteragri: QGroundControl 5.1 custom untuk drone semprot ArduPilot

Overlay *custom build* resmi QGroundControl. Satu source untuk **Windows** dan **Android** (juga Linux/macOS).
Isi paket:

```
custom/                                   -> root repo QGC sebagai folder custom/
.github/workflows/iteragri-windows.yml    -> root repo QGC, folder .github/workflows/
```

## Fitur

**Branding Iteragri**
- Nama aplikasi **Iteragri**: `Iteragri.exe`, installer `Iteragri-installer-AMD64.exe`, dan package Android `com.iteragri.gcs`.
- Logo Iteragri dipakai untuk icon Windows (exe + installer), icon launcher Android (legacy + adaptive), splash Android, tombol logo di toolbar, dan ikon Settings.
- Tema biru muda sebagai default; tema gelap memakai navy yang serasi (Settings → General → Color Scheme).
- UI lebih ringkas: skala default 85% di Windows dan 75% di Android. Font, ikon, toolbar, dan menu ikut mengecil. Bisa diubah di Settings → General → *UI Scaling*.

**Plan view: pola "Penyemprotan"** (menu pola dan dialog *New Plan*)
- Batas lahan digambar dengan Polygon Tools (Basic/Trace) atau dimuat dari KML/SHP.
- Zona larangan (pohon, tiang, rumah) bisa ditambah dan diedit. Jalur semprot maupun transit selalu menjaga jarak margin dari zona ini.
- Parameter: lebar semprot, tinggi, acuan ketinggian (relatif home / terrain-radar), kecepatan, dosis L/ha, kapasitas tangki, sudut lajur (**Auto** = jumlah lajur paling sedikit), margin tepi, margin zona, dan segmen minimum.
- Rute snake per sel dengan detour otomatis di sekitar rintangan. Rute dimulai dari sudut terdekat dengan home.
- Ringkasan: luas, kebutuhan liter, jumlah isi ulang, debit pompa, dan waktu. Titik **R1, R2, …** di peta = perkiraan posisi tangki habis.
- Misi yang dihasilkan: `DO_CHANGE_SPEED`, lalu `NAV_WAYPOINT` dengan `DO_SPRAYER` on/off tepat di awal dan akhir tiap leg semprot.

**Fly view**
- Panel agri (kiri bawah, ketuk judul untuk menciutkan): state, tangki, debit, pelampung, rintangan, luas, dan titik henti. Tombol: *Tahan: Lanjutkan semprot*, *Pause*, *Pulang isi ulang*, *Hapus titik henti*.
- Panel armada (atas tengah, muncul jika lebih dari 1 drone; bisa diciutkan): baterai, tangki, dan status tiap drone; tombol *Pilih*, *Lanjut*, *Tahan: lanjutkan semua*, *Pause semua*.
- Panel **koneksi uji SITL** (atas tengah, muncul saat belum ada drone terhubung). Lihat bagian SITL di bawah.
- Penanda "Henti #id" di peta untuk posisi tiap drone saat berhenti menyemprot.

Kontrak telemetri dan perintah dengan script Lua di FC: **[docs/PROTOKOL_FC.md](docs/PROTOKOL_FC.md)**.

## Build Windows dan Android di GitHub Actions

1. Di fork `qgroundcontrol` (branch `Stable_V5.1`), salin `custom/` ke root repo dan `.github/workflows/iteragri-windows.yml` ke `.github/workflows/`. Commit dan push.
2. Di tab **Actions**:
   - **Iteragri Windows** → *Run workflow*. Hasilnya artifact `Iteragri-installer-AMD64`.
   - **Android** (workflow bawaan QGC) → *Run workflow*. Hasilnya artifact `.apk`.
   - Matikan workflow bawaan **Windows**: pilih workflow-nya → menu `…` → *Disable workflow*.

Kenapa workflow Windows bawaan selalu gagal: `QGC_APP_NAME` juga menentukan nama file executable dan installer. Workflow `windows.yml` bawaan QGC mengecek path tetap `QGroundControl.exe` dan meng-upload `QGroundControl-installer-AMD64.exe`, sehingga gagal setelah compile berhasil. `iteragri-windows.yml` menjalankan build yang sama (action, Qt, GStreamer, dan installer NSIS yang sama) dengan nama `Iteragri`. Workflow ini juga memasang installer secara silent dan memastikan `bin\Iteragri.exe` ada.

Kalau nama aplikasi diganti lagi, ubah `QGC_APP_NAME` di `cmake/CustomOverrides.cmake` **dan** `APP_NAME` di `iteragri-windows.yml`. Workflow akan berhenti dengan pesan jelas bila keduanya tidak sama.

Catatan Android: package name sekarang `com.iteragri.gcs`, sehingga terpasang sebagai aplikasi baru di samping versi lama `com.agrigcs.qgroundcontrol`. Uninstall versi lama secara manual.

## Uji dengan SITL di komputer

| Cara menjalankan SITL | Cara konek di Iteragri |
|---|---|
| `sim_vehicle.py -v ArduCopter` (dengan MAVProxy, default) | Otomatis: UDP 14550 selalu mendengarkan. Tidak perlu apa-apa |
| SITL tanpa MAVProxy (`--no-mavproxy`, `arducopter --model …`, SITL dari Mission Planner) | Panel SITL → TCP `127.0.0.1` port `5760` → **Hubungkan** |
| Iteragri di tablet Android, SITL di komputer | Panel SITL → TCP `<IP komputer>` port `5762` atau `5763`, **atau** MAVProxy `--out=udp:<IP tablet>:14550` (otomatis) |
| Output MAVProxy kedua / port custom | Panel SITL → UDP port `14551` (atau port lain) → **Dengarkan** |

- Link **SITL TCP** dan **SITL UDP** juga dibuat otomatis di Settings → Comm Links, sehingga bisa dipakai ulang dan diedit di sana.
- Windows akan meminta izin firewall saat pertama kali membuka port UDP; pilih *Allow*.
- Multi-drone SITL: jalankan beberapa instance dengan `-I 0`, `-I 1`, … dan `SYSID_THISMAV`/`MAV_SYSID` berbeda. Instance ke-n membuka TCP `5760 + 10·n`.

## Build lokal (opsional)

Butuh Qt **6.11.1**, CMake ≥ 3.25, dan Ninja. Windows: MSVC 2022 + Qt `msvc2022_64`. Android: SDK/NDK r27c, JDK 21, Qt `android_arm64_v8a`.

```bash
git clone --branch Stable_V5.1 https://github.com/mavlink/qgroundcontrol.git
cp -r custom qgroundcontrol/custom
cd qgroundcontrol
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=<Qt>/6.11.1/<arch>
cmake --build build && cmake --install build
```

Uji engine saja: `g++ -std=c++17 -Isrc/Agri test/SprayPlannerTest.cc src/Agri/SprayPlanner.cc -o spraytest && ./spraytest`.

## Struktur folder

```
custom/
├── CMakeLists.txt              # modul QML, sumber C++, overlay Android
├── cmake/CustomOverrides.cmake # nama app, package, icon Windows, ArduPilot-only
├── custom.qrc                  # override Fly view, logo toolbar, metadata JSON
├── res/branding/               # logo Iteragri (SVG vektor, ICO, sumber PNG)
├── deploy/windows/             # Iteragri.ico (16–256 px), header installer
├── android/res/                # icon launcher, adaptive icon, splash
├── res/json/AgriSpray.SettingsGroup.json
├── src/CustomPlugin.*          # plugin: pola semprot, tema, skala UI, hook MAVLink
├── src/Agri/                   # engine rute, item misi, status agri, koneksi SITL
├── src/PlanView/*.qml          # editor + visual peta
├── src/FlyView/*.qml           # panel agri, armada, SITL, overlay Fly view
├── test/SprayPlannerTest.cc    # unit test engine
└── docs/                       # protokol FC, contoh rute
```

## Setup FC minimum (ArduPilot)

- `SPRAY_ENABLE=1`, `SERVOx_FUNCTION=22` (pompa), `SERVOx_FUNCTION=23` (spinner), `SPRAY_PUMP_RATE`, `SPRAY_PUMP_MIN`, `SPRAY_SPEED_MIN`.
- Acuan ketinggian *Terrain*: radar bawah (`RNGFNDx_ORIENT=25`) + `WPNAV_RFND_USE=1`.
- Multi-drone: system ID unik (`MAV_SYSID`, atau `SYSID_THISMAV` sebelum 4.7) dan failsafe GCS aktif.
- Script Lua agri sesuai `docs/PROTOKOL_FC.md`.

## Status verifikasi

| Bagian | Cara diverifikasi | Hasil |
|--------|-------------------|-------|
| Engine rute | 3.069 pengecekan (kasus dasar + 500 lahan acak; margin, rintangan, coverage, refill, urutan DO_SPRAYER), ASan/UBSan | Lulus |
| C++ integrasi QGC | Compile `-Wall -Wextra -Wshadow` (g++ 13, clang 18) terhadap header QGC `Stable_V5.1`; output `moc` ikut di-compile | Bersih |
| QML | `qmllint` | Bersih |
| CMake | Harness: semua file ada, variabel branding benar, overlay Android menghasilkan template lengkap + icon Iteragri | Lulus |
| Build Android | GitHub Actions di fork Anda (versi sebelumnya) | Berhasil |
| Build Windows + jalan di perangkat | Belum bisa dijalankan dari lingkungan pengembangan | Jalankan *Iteragri Windows*; kirim log jika ada error |

## Batasan yang diketahui

- Zona larangan diperlakukan sebagai *convex hull*-nya (konservatif untuk bentuk cekung).
- Di lahan cekung, transit antar-sel boleh melintas di luar batas lahan (ketinggian tetap).
- Zona larangan yang saling tumpang tindih bisa membuat sebagian transit tidak bisa dibelokkan; editor menampilkan peringatan.
- Jumlah item misi ±25–30 per hektar pada lebar 5 m. Untuk lahan besar, cek kapasitas misi FC (`BRD_SD_MISSION`) atau bagi lahan.
- Belum ada preset per tanaman/pestisida, pembagian lahan otomatis untuk N drone, atau perimeter pass.

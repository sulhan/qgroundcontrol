# AgriGCS: QGroundControl 5.1 custom untuk drone semprot ArduPilot

Overlay *custom build* resmi QGroundControl. Satu source untuk **Windows** dan **Android** (juga Linux/macOS).
Folder ini cukup diletakkan sebagai `custom/` di root source QGroundControl `Stable_V5.1`; QGC mendeteksinya otomatis.

## Fitur

**Plan view: pola "Penyemprotan"** (menu pola dan dialog *New Plan*)
- Batas lahan digambar dengan Polygon Tools (Basic/Trace) atau dimuat dari KML/SHP.
- Zona larangan (pohon, tiang, rumah) bisa ditambah, diedit, dan dihapus. Jalur semprot maupun transit selalu menjaga jarak margin dari zona ini.
- Parameter: lebar semprot, tinggi, acuan ketinggian (relatif home / terrain-radar), kecepatan, dosis L/ha, kapasitas tangki, sudut lajur (tombol **Auto** = jumlah lajur paling sedikit), margin tepi, margin zona, dan segmen minimum.
- Rute snake per sel (boustrophedon) dengan detour otomatis di sekitar rintangan. Rute dimulai dari sudut terdekat dengan home.
- Ringkasan: luas, area tersemprot, kebutuhan liter, jumlah isi ulang, debit pompa (L/menit), dan waktu.
- Titik **R1, R2, …** di peta menandai perkiraan posisi tangki habis.
- Misi yang dihasilkan memakai `DO_CHANGE_SPEED`, lalu `NAV_WAYPOINT` dengan `DO_SPRAYER` on/off tepat di awal dan akhir setiap leg semprot.
- Tersimpan di file `.plan` (complex item `agriSpray`).

**Fly view**
- Panel agri (kiri bawah): state, level tangki, debit, pelampung, jarak rintangan, luas tersemprot, dan titik henti. Tombolnya: *Tahan: Lanjutkan semprot*, *Pause*, *Pulang isi ulang*, *Hapus titik henti*.
- Panel armada (atas tengah, muncul jika lebih dari 1 drone): baterai, tangki, dan status tiap drone; tombol *Pilih*, *Lanjut*, *Tahan: lanjutkan semua yang siap*, *Pause semua*.
- Penanda "Henti #id" di peta untuk posisi tiap drone saat berhenti menyemprot.
- Build hanya untuk ArduPilot; UI PX4 disembunyikan.

Kontrak telemetri dan perintah dengan script Lua di FC: lihat **[docs/PROTOKOL_FC.md](docs/PROTOKOL_FC.md)**.

## Struktur folder

```
custom/
├── CMakeLists.txt              # dibaca otomatis oleh CMake QGC
├── cmake/CustomOverrides.cmake # nama aplikasi, package Android, ArduPilot-only
├── custom.qrc                  # override FlyViewCustomLayer.qml + metadata JSON
├── res/json/AgriSpray.SettingsGroup.json   # parameter semprot (label, satuan, batas)
├── src/
│   ├── CustomPlugin.*          # plugin inti: daftar pola, plan creator, hook MAVLink
│   ├── Agri/SprayPlanner.*     # engine rute (C++17 murni, tanpa Qt)
│   ├── Agri/SprayComplexItem.* # item misi "Penyemprotan"
│   ├── Agri/SprayPlanCreator.* # New Plan: takeoff → semprot → RTL
│   ├── Agri/AgriManager.*      # status per drone, routing NAMED_VALUE_FLOAT
│   ├── Agri/AgriVehicleStatus.*# telemetri + perintah satu drone
│   ├── Agri/AgriProtocol.h     # nama telemetri, state, aksi (kontrak FC)
│   ├── PlanView/*.qml          # editor + visual peta
│   └── FlyView/*.qml           # panel agri, panel armada, overlay Fly view
├── test/SprayPlannerTest.cc    # unit test engine
└── docs/                       # protokol FC + contoh rute
```

## Build Windows (.exe installer) dan Android (.apk)

### Opsi A: GitHub Actions (disarankan, tanpa install Qt)

1. Fork `github.com/mavlink/qgroundcontrol`, lalu buat branch dari `Stable_V5.1` (atau push langsung ke branch `Stable_V5.1` di fork Anda).
2. Salin folder ini ke root repo sebagai `custom/`, lalu commit dan push.
3. Di tab **Actions** fork, aktifkan workflow. Jalankan **Windows** dan **Android** (*Run workflow*). Push ke branch `Stable*` juga memicunya otomatis.
4. Unduh artifact: installer `*-installer-AMD64.exe` dan `*.apk`.

Catatan:
- Tanpa secret keystore, APK ditandatangani dengan debug keystore (cukup untuk install manual). Untuk rilis, isi secret `ANDROID_KEYSTORE_PASSWORD` dan keystore Anda sendiri.
- Leg *emulator* Android bisa gagal karena package name berbeda dari default QGC. APK utama tetap terbentuk.
- Leg Windows ARM64 butuh runner `windows-11-arm`. Kalau tidak tersedia, abaikan; AMD64 yang dibutuhkan.
- Di repo **private**, langkah *attest* bisa gagal (artifact attestation untuk repo private butuh paket GitHub tertentu). Tambahkan `continue-on-error: true` pada langkah "Attest and Upload", atau build di fork publik.

### Opsi B: build lokal

Butuh Qt **6.11.1** (versi di `.github/build-config.json` QGC 5.1) beserta modul yang dipakai QGC, CMake ≥ 3.25, dan Ninja.
- Windows: MSVC 2022 (Desktop C++), Qt `msvc2022_64`.
- Android: Android SDK/NDK r27c, JDK 21, Qt `android_arm64_v8a` + Qt host.

```bash
git clone --branch Stable_V5.1 --recursive https://github.com/mavlink/qgroundcontrol.git
cp -r custom qgroundcontrol/custom
cd qgroundcontrol
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=<Qt>/6.11.1/<arch>
cmake --build build
cmake --install build      # Windows: menghasilkan installer
```

Untuk Android, pakai `qt-cmake` dari kit Android (`<Qt>/6.11.1/android_arm64_v8a/bin/qt-cmake`). Panduan lengkap: QGC Dev Guide → *Getting Started*.

Untuk menguji engine saja: `cmake -DAGRI_BUILD_TESTS=ON …` atau
`g++ -std=c++17 -Isrc/Agri test/SprayPlannerTest.cc src/Agri/SprayPlanner.cc -o spraytest && ./spraytest`.

## Cara pakai singkat

1. Plan, lalu *New Plan* → **Penyemprotan** (atau tambah pola "Penyemprotan" ke misi yang ada).
2. Gambar batas lahan di peta. Atur parameter, lalu tekan **Auto** untuk sudut lajur.
3. Tambahkan zona larangan di sekitar pohon/tiang. Tekan *Edit* untuk menggeser sudutnya, lalu *Selesai*.
4. Cek ringkasan dan titik R1/R2. Upload misi ke drone.
5. Fly: start mission. Saat tangki habis, FC pulang dan mendarat. Isi ulang, lalu tekan dan tahan **Lanjutkan semprot** di panel agri atau panel armada.

## Setup FC minimum (ArduPilot)

- `SPRAY_ENABLE=1`, `SERVOx_FUNCTION=22` (pompa), `SERVOx_FUNCTION=23` (spinner), `SPRAY_PUMP_RATE`, `SPRAY_PUMP_MIN`, `SPRAY_SPEED_MIN`.
- Acuan ketinggian *Terrain*: radar bawah (`RNGFNDx_ORIENT=25`) + `WPNAV_RFND_USE=1`.
- Multi-drone: `MAV_SYSID` unik per drone (`SYSID_THISMAV` sebelum 4.7) dan failsafe GCS aktif.
- Script Lua agri yang mengikuti `docs/PROTOKOL_FC.md`.

## Status verifikasi

| Bagian | Cara diverifikasi | Hasil |
|--------|-------------------|-------|
| Engine rute (`SprayPlanner`) | 3.069 pengecekan: kasus dasar + 500 lahan acak (cekung, rintangan, sudut acak); invariant margin tepi, margin rintangan (semprot & transit), coverage, refill, urutan DO_SPRAYER; juga ASan/UBSan | Lulus semua |
| Kode C++ integrasi QGC | Di-compile (`-Wall -Wextra -Wshadow`, g++ 13 dan clang 18) terhadap header asli QGC `Stable_V5.1` + header MAVLink hasil generate; output `moc` juga di-compile | Bersih |
| QML | `qmllint` (Qt 6.12) | Sintaks bersih |
| Build penuh + jalan di Windows/Android | Belum: lingkungan pengembangan tidak bisa mengunduh Qt 6.11 | Jalankan Opsi A; jika ada error build, kirim lognya |

Hal yang perlu dicek pada run pertama: panel agri muncul di Fly view (override `FlyViewCustomLayer.qml`), pola "Penyemprotan" muncul di Plan view, dan upload misi berhasil (cek isi misi di *MAVLink Inspector* atau *Mission* setelah download).

## Batasan yang diketahui

- Zona larangan diperlakukan sebagai *convex hull*-nya (konservatif untuk bentuk cekung).
- Di lahan cekung, jalur transit antar-sel boleh melintas di luar batas lahan (ketinggian tetap).
- Zona larangan yang saling tumpang tindih bisa membuat sebagian transit tidak bisa dibelokkan. Editor akan menampilkan peringatan.
- Belum ada preset per jenis tanaman/pestisida, pembagian lahan otomatis untuk N drone, atau perimeter pass (semprot keliling tepi).
- Panel armada dirancang untuk tablet; di layar ponsel kecil bisa terlalu lebar.
- Jumlah item misi sekitar 25–30 per hektar pada lebar semprot 5 m (contoh: 24,5 ha dengan 12 zona larangan = 680 item, dihitung dalam ±22 ms). Untuk lahan besar, cek kapasitas misi FC (misi di microSD: `BRD_SD_MISSION`) atau bagi lahan menjadi beberapa misi.

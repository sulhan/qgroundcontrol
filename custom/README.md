# Iteragri: QGroundControl 5.1 custom untuk drone semprot ArduPilot

Overlay *custom build* resmi QGroundControl. Satu source untuk **Windows** dan **Android** (juga Linux/macOS).
Isi paket:

```
custom/                                   -> root repo QGC sebagai folder custom/
.github/workflows/iteragri-windows.yml    -> root repo QGC, folder .github/workflows/
```

## Fitur

**Tampilan baru (tata letak gaya GCS agri)**
- **Bar atas:** logo Iteragri, tab **Terbang | Rencana**, status utama QGC, mode terbang, **pill status profil** (Menyemprot, Kembali refill, Muatan dilepas, ...), indikator QGC, dan tombol **⋯**.
  - Ketuk logo untuk membuka pemilih alat QGC (Analisis, Setup, dan lainnya).
- **Kiri:** tombol aksi QGC (Lepas landas, Mendarat, RTL, Jeda, Aksi) sebagai tombol bulat berlabel, ditambah aksi profil (agri: *Refill sekarang*, cargo: *Lepas muatan*).
- **Kanan:** tombol besar **Mulai / Jeda / Lanjut**.
  - Untuk aksi misi QGC, konfirmasinya memakai slider QGC di bar atas.
  - Untuk aksi profil (mis. *Lanjut semprot*), tombol ditahan 1,5 detik.
- **Bawah:** strip penuh berisi nilai profil (tangki/debit/luas atau muatan/tali winch), nilai telemetri QGC, lalu instrumen.
  - Nilai telemetri QGC tetap bisa diatur: klik kanan atau tekan lama.
- **Panel armada** (kiri, muncul jika ada 2 drone atau lebih): kartu per drone dengan status profil, *Lanjutkan yang siap*, dan *Jeda semua*.
  - Panel multi-vehicle bawaan QGC dimatikan secara default; bisa dinyalakan lagi di Settings → Fly View.
- **Laci ⋯** (kanan): pilihan profil misi, aksi profil, dan parameter profil. Ada juga pintasan ke Kendaraan, Parameter, Koneksi, Peta & tampilan, Aplikasi, Log & analisis, dan Tentang. Semua halaman QGC tetap sama.
- **Rencana:**
  - Tab **Misi / Pagar / Rally** pindah ke bar atas.
  - Panel kanan 1,5× lebih lebar.
  - Angka diatur dengan stepper **− / +** (tahan untuk mengulang); kolom angkanya tetap field QGC biasa.
  - Ringkasan misi QGC tetap di bawah.
- **Set ikon baru** (garis 2 px). Ikon QGC diganti lewat interceptor, file QML QGC tidak diubah.

**Profil misi (multi-misi)**
- Setiap jenis misi adalah satu *modul*. Modul yang ada: **Semprot** (agri) dan **Cargo**. Modul baru (window cleaning, dll.) bisa ditambahkan; lihat *Menambah jenis misi* di bawah.
- Pilihan di laci ⋯ → *Profil misi*:
  - **Otomatis:** dipilih per drone dari telemetri yang diterima. Script agri (`AG_*`) memilih Semprot; `WINCH_STATUS` atau `CG_*` memilih Cargo; tanpa telemetri profil, yang dipakai Umum.
  - **Semprot**, **Cargo**, atau **Umum (QGC)**.
- Pola bawaan QGC (**Survey, Corridor Scan, Structure Scan**) dan template *New Plan*-nya tetap ada, di bawah pola Iteragri.

**Branding Iteragri**
- Nama aplikasi **Iteragri**: `Iteragri.exe`, installer `Iteragri-installer-AMD64.exe`, dan package Android `com.iteragri.gcs`.
- Logo Iteragri dipakai untuk icon Windows (exe + installer), icon launcher Android (legacy + adaptive), splash Android, toolbar, dan halaman Tentang.
- Tema biru muda sebagai default; tema gelap memakai navy yang serasi (Settings → General → Color Scheme).
- UI ringkas: skala default 85% di Windows dan 75% di Android (Settings → General → *UI Scaling*).

**Pola "Penyemprotan"** (Rencana → Pola, dan template *New Plan*)
- Batas lahan digambar dengan Polygon Tools (Basic/Trace) atau dimuat dari KML/SHP. Zona larangan bisa ditambah dan diedit; jalur semprot dan transit menjaga jarak margin dari zona ini.
- Parameter (stepper): lebar semprot, tinggi, acuan ketinggian (relatif home / terrain-radar), kecepatan, dosis L/ha, kapasitas tangki, sudut lajur (**Auto** = jumlah lajur paling sedikit), dan margin.
- Rute snake per sel dengan detour otomatis di sekitar rintangan, dimulai dari sudut terdekat dengan home.
- Ringkasan: luas, liter, jumlah isi ulang, debit, waktu. Titik **R1, R2, …** di peta = perkiraan posisi tangki habis.
- Misi: `DO_CHANGE_SPEED`, lalu `NAV_WAYPOINT` dengan `DO_SPRAYER` on/off tepat di awal dan akhir tiap leg semprot.
- Fly view: penanda **"Henti #id"** di peta untuk posisi tiap drone saat berhenti menyemprot.

**Pola "Antar barang"** (cargo; Rencana → Pola, dan template *New Plan*)
- Titik antar = penanda **C** di peta (bisa diseret).
- Parameter: tinggi dan kecepatan jelajah, serta cara antar:

| Cara antar | Urutan misi (setelah `NAV_WAYPOINT` ke titik antar di tinggi jelajah) | Kebutuhan FC |
|---|---|---|
| **Mendarat & lepas** | `NAV_PAYLOAD_PLACE` (turun sampai menyentuh tanah, gripper membuka, naik lagi) | Gripper (`GRIP_*`), firmware yang mendukung payload place |
| **Turunkan dengan winch** | WP tinggi hover → `DO_WINCH` ulur → `LOITER_TIME` → `DO_GRIPPER` lepas → `LOITER_TIME` → `DO_WINCH` gulung → `LOITER_TIME` | Winch (`WINCH_*`) + gripper |
| **Lepas di udara** | WP tinggi lepas → `DO_GRIPPER` lepas → `LOITER_TIME` | Gripper |

- Setelah antar, drone naik lagi ke tinggi jelajah di atas titik antar. Template *New Plan* menambahkan takeoff dan RTL.
- **VTOL:** opsi *Hover VTOL saat antar* menyisipkan `DO_VTOL_TRANSITION` ke mode multicopter sebelum turun dan kembali ke fixed-wing setelahnya.
- Validasi: tali winch harus lebih pendek dari tinggi hover, dan tinggi hover tidak boleh melebihi tinggi jelajah. Ada peringatan jika muatan masih menggantung lebih dari 3 m saat dilepas, atau batas turun lebih kecil dari tinggi jelajah.
- **Fly view (profil Cargo):**
  - Strip bawah: Muatan (kg dari load cell, atau status kait), Tali winch, Tegangan, dan Winch.
  - Aksi: *Lepas muatan* (tahan), *Kunci gripper*, *Ulur/Gulung tali 2 m*, *Stop winch*.
  - Laci ⋯ memuat parameter `GRIP_*` dan `WINCH_*`.

Kontrak telemetri dan perintah dengan FC (agri dan cargo): **[docs/PROTOKOL_FC.md](docs/PROTOKOL_FC.md)**.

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

Uji engine saja:
```bash
g++ -std=c++17 -Isrc/Agri test/SprayPlannerTest.cc src/Agri/SprayPlanner.cc -o spraytest && ./spraytest
g++ -std=c++17 -Isrc/Cargo test/CargoPlannerTest.cc src/Cargo/CargoPlanner.cc -o cargotest && ./cargotest
```

## Struktur folder

```
custom/
├── CMakeLists.txt                  # modul QML, sumber C++, overlay Android
├── cmake/CustomOverrides.cmake     # nama app, package, icon Windows, ArduPilot-only
├── custom.qrc                      # override QML/ikon QGC, ikon Iteragri, metadata JSON
├── res/branding/ res/icons/        # logo Iteragri, set ikon (SVG putih, diwarnai QGC)
├── res/json/                       # metadata parameter pola semprot dan antar barang
├── deploy/windows/  android/res/   # icon installer/launcher, splash
├── src/CustomPlugin.*              # plugin: modul misi, tema, skala UI, hook MAVLink, interceptor
├── src/Core/                       # kerangka profil: MissionModule, MissionVehicleStatus,
│                                   #   ProfileManager, SitlConnector
├── src/Agri/                       # modul semprot: engine rute, item misi, status AG_*
├── src/Cargo/                      # modul cargo: CargoPlanner, item "Antar barang", status winch/gripper
│   └── qml/                        #   editor, visual peta, halaman parameter (Iteragri.Cargo)
├── src/UI/                         # komponen UI bersama (Iteragri.UI): tab, pill, tombol besar,
│                                   #   strip, armada, laci ⋯, stepper
├── src/Overrides/                  # salinan file QGC 5.1 yang diubah (ditandai ITERAGRI:)
│   ├── Toolbar/FlyViewToolBar.qml, PlanViewToolBar.qml
│   ├── Controls/ToolStrip.qml, ToolStripHoverButton.qml
│   └── FlyView/FlyViewBottomRightRowLayout.qml, FlyViewToolStripActionList.qml
├── src/PlanView/                   # editor + visual semprot; PlanView.qml = salinan QGC 5.1
├── src/FlyView/                    # overlay Fly view, panel SITL, halaman parameter agri
├── test/                           # unit test engine semprot dan cargo
└── docs/                           # protokol FC, contoh rute
```

**File QGC yang dioverride** (disalin dari `Stable_V5.1` commit 8229b89, setiap perubahan ditandai `ITERAGRI:`):
`PlanView/PlanView.qml`, `Toolbar/FlyViewToolBar.qml`, `Toolbar/PlanViewToolBar.qml`, `QmlControls/ToolStrip.qml`, `QmlControls/ToolStripHoverButton.qml`, `FlyView/FlyViewBottomRightRowLayout.qml`, `FlyView/FlyViewToolStripActionList.qml`, ditambah `FlyViewCustomLayer.qml` (memang disediakan QGC untuk custom build).
Saat menaikkan versi QGC: salin ulang file upstream yang sama, terapkan lagi baris `ITERAGRI:`, lalu build.

## Menambah jenis misi (mis. window cleaning)

1. **C++:**
   - Buat `src/<Misi>/<Misi>Manager` turunan `MissionModule`: `moduleId`, `name`, `iconSource`, `settingsQml`, `complexItemNames`, `createComplexItem`, `planCreators`, `handleMavlinkMessage`, `createStatus`.
   - Buat `<Misi>VehicleStatus` turunan `MissionVehicleStatus`: isi `stateText`, `stateKind`, `cells`, `actions`, `triggerAction`.
2. Jika misi punya pola rute sendiri: buat item turunan `ComplexMissionItem` (contoh paling ringkas: `CargoComplexItem`) dengan editor dan visual peta QML di modul QML-nya.
3. Daftarkan di `CustomPlugin::_createModules()`:
   ```cpp
   _profileManager->addModule(new <Misi>Manager());
   ```
4. Tambahkan file ke `CMakeLists.txt` (sumber C++ dan modul QML).

Bar atas, strip bawah, panel armada, tombol besar, tool strip, dan laci ⋯ otomatis menampilkan status dan aksi modul baru, tanpa perubahan QML lain.

## Setup FC minimum (ArduPilot)

- `SPRAY_ENABLE=1`, `SERVOx_FUNCTION=22` (pompa), `SERVOx_FUNCTION=23` (spinner), `SPRAY_PUMP_RATE`, `SPRAY_PUMP_MIN`, `SPRAY_SPEED_MIN`.
- Acuan ketinggian *Terrain*: radar bawah (`RNGFNDx_ORIENT=25`) + `WPNAV_RFND_USE=1`.
- Multi-drone: system ID unik (`MAV_SYSID`, atau `SYSID_THISMAV` sebelum 4.7) dan failsafe GCS aktif.
- Script Lua agri sesuai `docs/PROTOKOL_FC.md`.
- **Cargo:**
  - Gripper `GRIP_ENABLE=1` dan `GRIP_TYPE` (servo: `SERVOx_FUNCTION=28`).
  - Winch `WINCH_TYPE` (PWM: `SERVOx_FUNCTION=88`) dan `WINCH_RATE_MAX`.
  - Untuk *Mendarat & lepas*, pastikan firmware mendukung `NAV_PAYLOAD_PLACE`.

## Status verifikasi

| Bagian | Cara diverifikasi | Hasil |
|--------|-------------------|-------|
| Engine rute semprot | 3.069 pengecekan (500 lahan acak; margin, rintangan, coverage, refill, urutan DO_SPRAYER), ASan/UBSan | Lulus |
| Builder misi cargo | 11.359 pengecekan (3 cara antar, VTOL, validasi, sweep parameter), ASan/UBSan | Lulus |
| C++ integrasi QGC | Compile `-Wall -Wextra -Wshadow` (g++ 13, clang 18) terhadap header QGC `Stable_V5.1`; output `moc` semua kelas QObject ikut di-compile | Bersih |
| Komponen QML baru | Di-render dengan Qt 6.12 (QGC diganti stub): bar atas, tombol bulat, tombol besar, strip, armada, laci ⋯, stepper, editor semprot dan cargo | Tampil benar |
| File QGC yang dioverride | `qmllint` + review diff terhadap upstream (tidak bisa di-render tanpa QGC lengkap) | Bersih |
| CMake | Harness: semua file ada, 4 modul QML, resource qrc lengkap | Lulus |
| Build Windows/Android + jalan di perangkat | Belum; perlu dijalankan di GitHub Actions | Kirim log jika ada error |

## Batasan yang diketahui

- Zona larangan diperlakukan sebagai *convex hull*-nya (konservatif untuk bentuk cekung).
- Di lahan cekung, transit antar-sel boleh melintas di luar batas lahan (ketinggian tetap).
- Zona larangan yang saling tumpang tindih bisa membuat sebagian transit tidak bisa dibelokkan; editor menampilkan peringatan.
- Jumlah item misi ±25–30 per hektar pada lebar 5 m. Untuk lahan besar, cek kapasitas misi FC (`BRD_SD_MISSION`) atau bagi lahan.
- Belum ada preset per tanaman/pestisida, pembagian lahan otomatis untuk N drone, atau perimeter pass.
- Profil Otomatis butuh telemetri profil. Contoh: drone cargo tanpa winch dan tanpa script tetap tampil sebagai Umum; pilih *Cargo* di laci ⋯.
- Cargo untuk QuadPlane (`DO_VTOL_TRANSITION`, `NAV_LOITER_TIME` dalam mode VTOL, `NAV_PAYLOAD_PLACE`) perlu dicek di SITL ArduPlane versi yang dipakai.
- Tool strip kiri tidak tahu tinggi strip bawah. Di layar yang sangat pendek, tombol paling bawah bisa tertutup strip (tool strip bisa digulir).

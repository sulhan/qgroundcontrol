# Iteragri: QGroundControl 5.1 custom untuk drone semprot ArduPilot

Overlay *custom build* resmi QGroundControl. Satu source untuk **Windows** dan **Android** (juga Linux/macOS).
Isi paket:

```
custom/                                   -> root repo QGC sebagai folder custom/
.github/workflows/iteragri-windows.yml    -> root repo QGC, folder .github/workflows/
```

## Fitur

**Alur halaman** (dibuka oleh `src/Shell/IteragriMainWindow.qml`, dimuat lewat `CustomPlugin::createRootWindow`)

```
Login ──► Home (carousel misi) ──► Masuk ──► Halaman misi (Terbang | Rencana)
  │  ├─ Daftar                │                 └─ logo = kembali ke Home
  │  └─ Lupa kata sandi       ├─ Akun
  │                           ├─ Setting   = pengaturan aplikasi QGC (Comm Links, peta, video, ...)
  │                           ├─ Aircraft  = multi-drone: Ringkasan, Sistem semprot, Kalibrasi, Konfigurasi QGC
  │                           └─ Log       = Analyze Tools QGC (log viewer, onboard logs, MAVLink, ...)
```

- **Login:** username / email / no. telepon, kata sandi (tombol lihat), captcha gambar, *Ingat saya*, tautan *Lupa kata sandi?* dan *Daftar*. Backend belum ada: **Masuk langsung membuka Home** (captcha tidak divalidasi).
- **Daftar, Lupa kata sandi, Akun:** halaman sudah ada, isinya menyusul bersama server login.
- **Home:** logo di kiri atas, jumlah drone terhubung di kanan atas, carousel misi **Agriculture, Cargo, Window Cleaning, Corridor** (geser atau tombol **< >**, tidak auto-slide, gambar drone per misi), tombol **Masuk**, dan tombol **Akun / Setting / Aircraft / Log** di bawah.
  - Kartu misi memakai gambar panorama (1200 × 360) dan melebar mengikuti layar: di layar landscape lebar mengisi hampir seluruh lebar, di layar pendek (RC / Android) dibatasi tinggi (rasio gambar sampai 3,8 : 1, langit / tanah sedikit terpotong).
  - Tombol bawah dibuat satu baris selebar kartu + tombol < >: ikon di kiri, nama dan keterangan singkat di kanan. Di layar sempit kembali ke ikon di atas nama.
  - **Agriculture** dan **Cargo** punya halaman misi. Misi lain membuka halaman *tahap berikutnya*.
- **Setting / Aircraft / Log** punya tombol kembali. Kalau dibuka dari halaman misi (mis. *Kelola koneksi*), tombol kembali ke halaman misi.
- Semua fungsi navigasi QGC (`showSettingsTool`, `showVehicleConfig`, `showAnalyzeTool`, ...) diarahkan ke halaman di atas, jadi pesan QGC seperti "buka Vehicle Setup" tetap berfungsi.

**Halaman Agriculture (Terbang)**
- **Bar atas:** logo (ke Home), tab **Terbang | Rencana**, tombol **pilih drone** (menggantikan tulisan *Disconnected*), pill status misi, **mode terbang sebagai pill** (`⌄ GUIDED`, ketuk = daftar mode QGC), lalu indikator **GPS/RTK, Telemetri, Remote, Baterai, Pesan**: ikon + nilai tebal + keterangan kecil (mis. *RTK Fix / 22 satelit*, *Telemetri / Link 98%*, *96% / 50,1 V*). Indikator **selalu tampil**; tanpa data isinya `-`.
  - Telemetri memakai ikon **4 bar sinyal** yang terisi sesuai kualitas link (% paket diterima, atau dBm radio bila ada).
  - Angka desimal memakai koma (*50,1 V*).
  - Indikator QGC *✈ Vehicle N* (multi-vehicle selector) tidak ditampilkan: pemilihan drone lewat tombol pilih drone di kiri.
  - Tombol pilih drone membuka daftar **drone terhubung** (ketuk untuk menjadikan drone aktif) dan **koneksi terdaftar** di Setting → Comm Links (*Hubungkan* / *Putuskan*, plus drone yang terdengar di koneksi itu; ketuk koneksi untuk memilih dronenya), lalu *Status & arming* dan *Kelola koneksi*.
  - Jika satu System ID terdengar lewat beberapa koneksi (mis. beberapa SITL yang semuanya SYSID 1), muncul peringatan: QGC menganggapnya satu drone, jadi drone lain tidak bisa dipilih sampai System ID-nya dibedakan.
  - Ikon pesan (lonceng) membuka halaman status QGC: arm/disarm, health check, pesan kendaraan.
- **Strip data panjang** di bawah bar atas (dipindah dari kiri bawah): Tinggi, Jarak, Kec. H, Kec. V, Waktu terbang, Tangki, Debit, Luas, Pelampung, Rintangan, **Radar bawah**, Titik henti. Semua kolom selalu tampil.
  - **Luas** = luas tersemprot / luas rencana (mis. *0,69 / 1,17 ha*) dengan bar seperti Tangki; hijau saat selesai. Luas rencana diambil dari rencana yang diunggah ke drone itu (jumlah luas semua area semprot), selama drone masih memegang misi yang sama. Diperbarui saat unggah dan saat misi dibaca dari drone. Tanpa rencana yang dikenali: hanya luas tersemprot (ha).
  - **Radar bawah** = tinggi di atas tanaman / tanah dari rangefinder bawah (`RNGFNDx_ORIENT = 25`): dari script (`AG_GND`), atau langsung dari `DISTANCE_SENSOR` ArduPilot bila script tidak jalan. Saat terbang kuning di bawah 2 m dan merah di bawah 1 m. Saat penjaga radar menaikkan jalur (`AG_ROFF`), kolom ini kuning dengan *m, naik 1,2*. Juga tampil di Aircraft → Ringkasan.
  - Gaya DJI: **latar gelap semi transparan** di atas peta, teks putih dengan bayangan tipis; warna status (hijau / kuning / merah) versi terang supaya tetap terbaca.
- **Kiri:** tombol aksi QGC (Lepas landas, Mendarat, Pulang, Jeda, Aksi, *Refill sekarang*) bergaya DJI: bulat, **gelap semi transparan**, ikon putih. Mengetuknya hanya **memilih** aksi; konfirmasinya di tombol hijau.
- **Kanan: tombol besar bulat = satu-satunya tempat memulai dan mengonfirmasi aksi**, selalu untuk **drone yang dipilih** (single maupun multi-drone). **Tekan dan tahan** (1,5 detik; Jeda 0,8 detik). Tombol hold QGC di bar atas tidak ditampilkan lagi, begitu juga popup otomatis *Start Mission*.
  - Aksi yang dipilih di toolbar kiri atau di peta (Mendarat, Pulang, Jeda, Lepas landas, Terbang ke titik, *Refill sekarang*, ...) muncul di tombol hijau dengan judul **Konfirmasi**, nama aksi dalam bahasa Indonesia, akibatnya, dan **✕ Batal**. Ganti drone membatalkannya. Saat slider ketinggian QGC tampil di tepi kanan, tombol bergeser ke kirinya.
  - **Terbang ke titik (Go to location) dengan ketinggian:** setelah titik dipilih di peta, slider ketinggian muncul di kanan (awal = tinggi sekarang, relatif home). Tahan tombol hijau: Iteragri mengirim `MAV_CMD_DO_REPOSITION` dengan posisi **dan** tinggi itu (frame relatif home, pindah ke GUIDED). Firmware non-ArduPilot memakai Go to bawaan QGC (tinggi sekarang).
  - Tanpa aksi yang menunggu: aksi profil (**Lanjut semprot** setelah refill, **Jeda** saat menyemprot), lalu aksi misi QGC (**Mulai misi**, **Lanjut misi**, **Jeda**).
  - **Saat refill hanya ada Lanjut semprot**: selama drone punya titik henti / menunggu isi ulang / misi selesai, *Mulai misi* (dari awal) tidak pernah ditawarkan. Tombol tampil abu-abu dengan keterangan, mis. *Menunggu isi ulang tangki* atau *Misi selesai · Upload rencana baru untuk mulai lagi*.
  - Cincin tombol berwarna drone aktif; kartu di bawahnya menyebut aksi + drone (mis. *Mendarat · Drone 3*) dan lama tahan.
- **Warna per drone** (Drone 1 biru, 2 oranye, 3 magenta, 4 ungu, 5 kuning, 6 cyan, 7 merah, 8 coklat, lalu berulang): ikon drone di peta (panah + label *Drone N*, drone aktif bercincin putih), garis dan panah rencana tiap drone di peta, badge di daftar drone, panel armada, Aircraft, dan panel multi-drone. Titik waypoint hanya ditampilkan untuk drone aktif (mengetuknya mengirim "ke waypoint ini" ke drone aktif).
- **Kontrol multi-drone** (kanan atas, muncul jika 2 drone atau lebih), **tertutup secara default**. Ketuk untuk membuka: centang drone (warna, mode, armed/terbang, baterai), ketuk nama = drone aktif, lalu aksi untuk drone yang dicentang: **Mulai misi** (drone di darat: arm di Guided, lepas landas, jalankan rencana yang sudah di-upload; drone yang sudah terbang: AUTO), **Jeda**, **Pulang (RTL)**, **Arm**, **Disarm**. Setiap aksi minta konfirmasi yang menyebut drone tujuannya. Panel ini menggantikan panel multi-vehicle QGC (yang *Start*-nya hanya untuk drone yang sudah arm).
- **Panel armada** (kiri, muncul jika 2 drone atau lebih), penanda **Henti #id** di peta. Kompas / panel instrumen QGC di kanan bawah **tidak ditampilkan**.
  - Satu tombol **Mulai / lanjut (N)** (tahan 1,5 detik): drone **Siaga** (di darat, ada rencana, tanpa titik henti) memulai misinya; drone **Siap lanjut** setelah refill melanjutkan dari titik hentinya. Keterangannya menyebut berapa yang mulai dan berapa yang lanjut.
  - **Jeda semua** (tahan 0,8 detik).
- **Tidak ada form "Flight Plan complete"** (pilihan *Remove plan from vehicle / Leave plan on vehicle*) setelah drone mendarat. Rencana **selalu tetap di drone**.
  - Misi semprot yang belum selesai dilanjutkan dari titik henti: tombol besar **Lanjut semprot** (script Lua, tahan 1,5 detik).
  - Misi lain yang terhenti (drone tanpa script agri): tombol besar **Lanjut misi** (tahan 1,5 detik). QGC mengatur ulang rencana di drone mulai dari waypoint terakhir, lalu tahan lagi untuk **Mulai misi**.
- **Rencana baru = mulai dari awal.** Pilot yang tidak melanjutkan misi (sedang refill, ada titik henti, atau misi selesai) cukup meng-upload rencana baru ke drone itu. Begitu drone melaporkan upload berhasil dan rencananya berbeda dari yang lama, Iteragri mengirim *CLEAR_BREAKPOINT*:
  - titik henti (juga `AGR_BK_*` di FC) dihapus, penanda *Henti #id* hilang, state kembali **Siaga**, dan misi diatur mulai dari item pertama;
  - mengirim ulang rencana yang **sama** tidak menghapus apa pun.
  - Script v1.3 juga mengenali misi baru sendiri (sidik jari seluruh misi, dicek tiap 2 detik saat drone di darat), jadi upload dari GCS lain pun mereset titik henti.
  - Menyimpan ke file tidak mengubah apa pun di drone.
- Tidak ada lagi tombol setting ⋯ dan form *Koneksi uji (SITL)*: setting ada di halaman Setting, koneksi di tombol pilih drone / Comm Links.

**Halaman Agriculture (Rencana)**
- Bar atas juga punya tombol **pilih drone**: rencana di-upload ke / di-download dari drone aktif.
- **Ganti drone tanpa pertanyaan** (di Rencana, Terbang, Aircraft, panel armada): begitu Drone 2 diketuk, editor langsung berisi rencana Drone 2. Form QGC *Vehicle Changed* tidak ada lagi. Urutannya:
  1. Perubahan di drone sebelumnya yang belum di-upload disimpan sebagai **draf** drone itu, dan kembali saat drone itu dipilih lagi.
  2. Drone baru mendapat drafnya, atau **rencana yang ada di drone itu dalam bentuk yang bisa diedit** (salinan upload terakhir dari Iteragri, lengkap dengan area semprot dan parameternya), atau titik-titik yang dibaca dari drone.
  3. Rencana yang dibuat saat belum ada drone terhubung tetap di editor untuk drone pertama yang tersambung.
  - Salinan dipakai hanya selama drone masih memegang misi yang sama: daftar item di drone dicocokkan dengan daftar saat upload (perintah, posisi ±1 m, tinggi ±0,5 m, on/off sprayer). Jika misi di drone diganti dari GCS lain, yang tampil adalah titik-titik dari drone.
  - Draf dan salinan disimpan di folder data aplikasi (`.../plans/drone<N>.plan`), bukan di folder rencana Anda. Jika isinya sama dengan file rencana Anda yang belum diubah, file Anda yang dibuka.
- Panel kanan QGC yang selalu terbuka diganti menu **Penyemprotan** (tombol di bar atas). Menu ini muncul dari kanan dan juga terbuka sendiri saat rencana baru dibuat atau item dipilih di peta. Tab-nya:
  - **Misi:** rencana kosong hanya menampilkan tombol **Buat rencana baru** (lepas landas → area semprot 0,3 ha → mendarat). Setelah itu tampil ringkasan (luas, jalur, cairan, isi ulang, jarak, waktu), ketinggian lepas landas, dan editor semprot: **data lahan, parameter semprot, zona larangan**. Area semprot otomatis menjadi item aktif sehingga titik sudut lahan bisa langsung digeser di peta. Jika ada lebih dari satu area: pilih *Area 1, Area 2, …*.
    - **Seluruh tab Misi satu halaman yang bisa di-scroll**, sampai *Ringkasan rencana* paling bawah. (Sebelumnya editor semprot tidak ikut terhitung tingginya, jadi bagian bawahnya tertutup.)
    - Rencana tersimpan diedit dengan **Buka** di kanan atas: area semprot, parameter, dan zona larangannya kembali bisa diedit.
  - **Geofence:** hanya editor geofence QGC.
  - **Rally:** hanya editor rally point QGC.
  - Panel QGC *Plan Info, Defaults, Mission info / daftar item, Transform* tidak ditampilkan lagi.
  - Bawah (semua tab): **hanya status** (*Rencana masih kosong / Belum disimpan ke file / Tersimpan di file*, *Belum di-upload / Sama dengan rencana di Drone N*). Tombolnya ada di kanan atas.
  - Menu ini **1,5× lebih lebar** (maks. 67,5 lebar huruf, sebelumnya 45) dan kolom angka stepper 1,5× lebih lebar, supaya angka + satuan tidak terpotong.
  - Rencana yang dibuka dari drone tertulis *Rencana di Drone N* dengan status *✓ Sama dengan rencana di Drone N*. **Simpan** untuknya meminta nama file (salinan aplikasi tidak pernah ditimpa).
- Tombol di kanan atas (*Buka, Simpan, Upload, Kosongkan*, menu ⋯: *Simpan sebagai…, Simpan sebagai KML, Tampilkan rencana di drone*) berbahasa Indonesia; ini satu-satunya tempat tombol file / upload. **Kosongkan** mengosongkan peta: rencana di drone tidak terhapus, tetapi tidak muncul lagi dengan sendirinya (juga garis rencana drone lain disembunyikan) sampai *Tampilkan rencana di drone* dipilih atau rencana baru di-upload.
- Toolbar kiri Rencana tanpa tombol *Takeoff, Pattern, Waypoint, Return*: rencana dibuat dengan *Buat rencana baru*. Yang tersisa *ROI* (hanya untuk drone yang mendukung) dan *Grafik*.
- **Rencana di drone lain:** rencana yang sudah ada di drone lain yang terhubung tampil di peta (hanya-lihat) dengan warna drone itu: garis rute, area yang disemprot (diarsir; dihitung dari waypoint di antara `DO_SPRAYER` on dan off, jadi jalur transit dan refill tidak ikut), dan label *Rencana Drone N*. Legenda di kiri atas (*Sembunyikan / Tampilkan*). Dipakai untuk menentukan batas area drone yang sedang direncanakan supaya tidak tumpang tindih.
- Grafik tinggi (*Height AMSL*) dan statistik misi di bawah peta **tertutup secara default**; buka dengan tombol **Grafik** di toolbar kiri.
- Saat menu tertutup, peta tampil penuh. Angka diatur dengan stepper **− / +**.
- Template rencana di halaman Agriculture hanya **Penyemprotan** + pola QGC (Survey, Corridor Scan, Structure Scan).

**Aircraft (multi-drone)**
- Kiri: daftar drone terhubung (ketuk = drone aktif, isi kanan ikut berganti) dan koneksi terdaftar (Hubungkan / Putuskan; ketuk koneksi untuk memilih dronenya).
- Kanan, per drone:
  - **Ringkasan:** firmware, koneksi, SYSID, mode, arming, baterai, GPS, tinggi, kecepatan, dan sensor semprot.
  - **Sistem semprot:** status script agri (lihat di bawah), parameter `SPRAY_*` dan parameter script Lua `AGR_*`. Parameter yang belum ada di daftar QGC bisa dimuat ulang dengan *Muat ulang dari FC*.
  - **Kalibrasi:** kalibrasi sensor semprot drone ini, untuk wiring CUAV X7 Pro di [docs/WIRING_X7PRO.md](docs/WIRING_X7PRO.md). Empat sensor, masing-masing dengan bacaan langsung, daftar parameter (✓ sesuai wiring / nilai wiring), tombol **Atur sesuai wiring** (menampilkan perubahan dulu, parameter yang baru muncul setelah reboot ditandai untuk ditekan lagi) dan **Reboot FC**:
    - **Radar bawah** (NRA24, `RNGFNDn` ORIENT 25): ukur 5 detik di darat → simpan `RNGFNDn_GNDCLEAR` (cm, 4.6) atau `_GNDCLR` (m, 4.7); radar yang tidak membaca sedekat itu → isi tinggi radar dengan meteran. Uji pada jarak meteran (batas ±max(0,10 m, 3 %)). Jangkauan MIN / MAX.
    - **Radar depan** (MR72 sebagai proximity `PRX1`, atau rangefinder ORIENT 0): target datar pada jarak meteran (batas ±max(0,30 m, 5 %)), 10 detik tanpa target (tidak boleh ada bacaan di bawah jarak berhenti), `AGR_OBST_M` / `_ACT` / `_FOV`.
    - **Waterflow** (`BATTn` fuel flow, M13 = GPIO 62): nilai awal dari pulsa per liter datasheet; **uji pompa** dari GCS (output %, lama, *Pakai SPRAY_PUMP_MIN*) ke wadah takar; volume terhitung sensor vs isi wadah → `BATTn_AMP_PERVLT` baru; debit pompa pada output itu (untuk *Debit saat hover* semprot per pohon).
    - **Pelampung** (ADC 6V6 pin 18, atau GPIO): ukur kering dan terendam → `AGR_FLT_THR` (tengah) dan `AGR_FLT_INV`.
    - Bacaan dari script agri (`AG_*`); radar juga dari `DISTANCE_SENSOR` ArduPilot tanpa script. Uji pompa, volume terhitung dan pelampung perlu script **v1.9**. Hanya di darat: drone armed → tombol nonaktif, FC menolak uji pompa.
  - **Konfigurasi:** Vehicle Setup QGC (kalibrasi, radio, flight mode, parameter, ...).

**Profil misi (multi-misi)**
- Setiap jenis misi adalah satu *modul* C++ (`MissionModule`). Modul yang ada: **Semprot** (agri) dan **Cargo** (antar barang).
- Halaman misi menentukan profilnya; halaman Agriculture = profil Semprot.

**Branding Iteragri**
- Nama aplikasi **Iteragri** (bukan lagi "Iteragri Daily"): `Iteragri.exe`, installer `Iteragri-installer-AMD64.exe`, dan package Android `com.iteragri.gcs`.
  - Build ditandai rilis (`QGC_STABLE_BUILD=ON`). Akibatnya folder setting berpindah dari "Iteragri Daily" ke "Iteragri": koneksi di Comm Links perlu dibuat ulang sekali. Cek versi baru ke server QGC dimatikan.
- Logo Iteragri dipakai untuk icon Windows (exe + installer), icon launcher Android (legacy + adaptive), splash Android, login, Home, dan toolbar.
- Tema biru muda sebagai default; tema gelap memakai navy yang serasi (Settings → General → Color Scheme).
- Skala UI default **100% di Windows** dan **55% di Android** (Settings → General → *UI Scaling*). Nilai yang sudah pernah diubah sendiri di Settings tetap dipakai; kembalikan ke default di Settings bila perlu.

**Pola "Penyemprotan"** (Rencana → Pola, dan template *New Plan*)
- **Batas lahan** diatur dengan tombol di atas peta:
  - **Polygon**: ketuk tiap sudut lahan di peta, lalu *Selesai*.
  - **Square**: persegi **0,3 ha** (±54,8 × 54,8 m) di tengah peta, lalu geser titik sudutnya. Area semprot baru (template / Pola) juga dimulai dengan persegi 0,3 ha ini.
  - **Track**: bawa drone ke tiap sudut lahan, tekan *Tambah titik* (posisi drone aktif), *Hapus terakhir* untuk membatalkan satu titik, *Selesai* setelah 3 titik atau lebih. Tombol aktif jika drone punya posisi GPS.
    - Track juga **menyimpan tinggi drone di tiap sudut** (relatif home) saat *Tambah titik* ditekan. **Hanya sudut yang disimpan** yang dipakai: terbang di antara sudut tidak direkam. Toolbar menampilkannya langsung, di depan: *4 titik tinggi · tinggi 20,0 m, tanpa radar*. Bila tinggi drone tidak terbaca, toolbar menulis *Tinggi drone belum terbaca*. Sudut yang berjarak < 1,5 m (tombol ditekan dua kali) dirata-rata.
    - *Selesai* menyimpan titik ke rencana, mengganti acuan ketinggian menjadi **Ikuti track** dan tinggi semprot menjadi **0** (lihat di bawah). Hasilnya tertulis di toolbar (*4 titik ketinggian disimpan*, atau alasan bila tidak ada). Selama Track berjalan, editor menulis *Sedang merekam: N titik ketinggian*: titik baru tersimpan setelah *Selesai*.
  - Tombol *Circular* dan impor KML/SHP dari toolbar peta dihapus.
- Zona larangan bisa ditambah dan diedit (tombol yang sama, Square = 10 × 10 m); jalur semprot dan transit menjaga jarak margin dari zona ini.
- Zona larangan **berlaku di semua mode terbang** (lihat *Zona larangan di FC* di bawah): zona ikut ke drone sebagai geofence exclusion polygon setiap upload, dan Iteragri menyetel parameter FC agar RTL, SmartRTL, GUIDED, LOITER dan mode manual juga tidak masuk zona.
- Parameter (stepper): lebar semprot, tinggi semprot (**default 3 m**; **0 m saat memilih Ikuti track**, kembali 3 m saat pindah ke acuan lain; minimal 0,5 m kecuali Ikuti track), acuan ketinggian (relatif home / terrain-radar / **ikuti track**), kecepatan, dosis L/ha, kapasitas tangki, sudut lajur (**Auto** = jumlah lajur paling sedikit), dan margin.
- **Acuan "Ikuti track" (kebun di lereng):**
  - **Tinggi terbang di tiap sudut = tinggi drone saat sudut disimpan + tinggi semprot** (default 0, jadi persis sama). Sudut yang disimpan saat drone di darat (dibawa jalan): 3 m di atas tanah di situ (+ tinggi semprot); editor memberi peringatan.
  - **Di antara sudut tinggi berubah lurus (multibidang).** Sudut-sudut dihubungkan menjadi segitiga (Delaunay); di dalam tiap segitiga lereng rata. Contoh: 2 sudut bawah 3 m dan 2 sudut atas 20 m → satu bidang, lajur naik lurus tanpa waypoint tambahan. Sudut tidak satu bidang (mis. 3 / 30 / 30 / 8 m) → dua segitiga; lajur yang melintasi garis batasnya mendapat satu waypoint di situ sehingga jalur mengikuti kedua bidang (selisih ≤ 0,25 m). Paling banyak 250 waypoint tambahan per area; lebih dari itu selisih dinaikkan (0,5 / 1 / 2 m) dan editor menuliskannya.
  - **Kecepatan di lereng (disimulasikan dengan kode S-curve ArduCopter 4.6.3):**
    - Di bagian yang curam kecepatan dibatasi `WPNAV_SPEED_UP` (default 2,5 m/s) dan `WPNAV_SPEED_DN` (default 1,5 m/s). Contoh lereng1 (turun 57 m dalam 60 m): setelah waypoint di garis batas drone hanya 1,6 m/s mendatar, terlihat seperti berhenti. Dengan `WPNAV_SPEED_DN = 300` menjadi 3,2 m/s.
    - Di waypoint tempat kemiringan berubah tajam (mis. naik 26° lalu turun 10°), drone melambat ke 2,5 m/s karena `WPNAV_ACCEL_Z` (default 100 cm/s²). Dengan `WPNAV_ACCEL_Z = 200` tetap 4,8 m/s. `WPNAV_RADIUS` tidak berpengaruh.
    - Lereng landai (≤ 10°) tidak melambat dengan nilai default.
  - Ujung lajur / titik belok di luar sudut terluar: lereng diteruskan bila naik, tinggi tepi dipertahankan bila turun.
  - Waypoint relatif home (`MAV_FRAME_GLOBAL_RELATIVE_ALT`).
  - **Penjaga radar bawah** (centang *Pakai radar bawah (jaga tinggi minimal)*, **default nyala**, *Batas minimal radar* default 2,0 m): misi membawa `DO_SEND_SCRIPT_MESSAGE` (217, id 7300, param2 = batas). Selama AUTO **di leg waypoint** (tidak saat lepas landas / mendarat), bila radar bawah membaca kurang dari batas, script FC menaikkan jalur (offset position controller) sebanyak yang kurang, dihitung dari kenaikan yang sudah tercapai (tidak menumpuk saat drone masih naik); setelah radar membaca batas + 1 m, jalur turun pelan (0,5 m/s) kembali ke rencana. Tanpa bacaan radar, kenaikan ditahan. Paling banyak +10 m. Butuh script FC **v1.8 atau lebih baru** dan ArduPilot **4.6+**; di firmware lebih lama FC mengirim *radar jaga perlu ArduPilot 4.6+*.
  - Dosis tetap saat drone melambat di lereng, karena pompa mengikuti kecepatan.
  - Editor menampilkan jumlah titik, kemiringan, dan tinggi terbang terendah–tertinggi di titik. Di peta muncul label coklat *20,0 m* (tinggi terbang di sudut itu, relatif home).
  - **Tinggi relatif home saat Track.** Editor memberi peringatan merah bila home drone sekarang lebih dari 15 m atau lebih dari 3 m tinggi dari home saat Track: lepas landas dari titik yang sama. *Hapus titik ketinggian* kembali ke Relatif home.
- Ketinggian lepas landas template = tinggi semprot (3 m), bukan 50 m bawaan QGC.
- Rute snake per sel dengan detour otomatis di sekitar rintangan, dimulai dari sudut terdekat dengan home.
- Ringkasan: luas, liter, jumlah isi ulang, debit, waktu. Titik **R1, R2, …** di peta = perkiraan posisi tangki habis.
- Misi: `DO_CHANGE_SPEED`, lalu `NAV_WAYPOINT` dengan `DO_SPRAYER` on/off tepat di awal dan akhir tiap leg semprot.
- Fly view: penanda **"Henti #id"** di peta untuk posisi tiap drone saat berhenti menyemprot.

**Pola "Semprot per pohon"** (sawit; menu Penyemprotan → **Buat rencana per pohon**)
- Rencana: lepas landas (*Tinggi drone*, default 10,5 m) → pohon-pohon → RTL.
- Menambah pohon (toolbar di atas peta saat pola dipilih):
  - **Ketuk peta**: aktif/nonaktif, tiap ketukan = 1 pohon. Peta tetap bisa digeser.
  - **Track: tambah pohon**: terbangkan drone ke atas pohon pada tinggi semprot yang diinginkan. Posisi dan tinggi drone saat itu disimpan untuk pohon tersebut. Toolbar menampilkan tinggi drone langsung.
  - **Hapus terakhir**, **Urutkan rute** (rute terpendek dari home: nearest neighbour + 2-opt).
  - Pohon terpilih (kuning) bisa digeser di peta.
- Satu ukuran tinggi saja: **tinggi drone** saat menyemprot pohon (relatif home). Tidak ada lagi tinggi kanopi dan tinggi pohon.
  - Track terbang: tinggi drone saat *Track: tambah pohon* ditekan (asal *track*).
  - Track di darat (drone dibawa ke batang): tinggi darat + *Tinggi drone* (asal *darat*).
  - Ketuk peta: ikut *Tinggi drone*; berubah bila parameter itu diubah (asal *peta*).
  - Bisa diubah per pohon di daftar (asal *diubah*).
- Parameter: **Tinggi drone** (10,5 m), dosis per pohon (0,25 L), **debit saat hover** (2,0 L/menit), kecepatan pindah (4 m/s), kapasitas tangki.
- Daftar pohon: nomor, **dosis (L)** dan **tinggi (m)** bisa diubah per pohon, lama semprot dan asal tinggi, hapus. Tombol: *Dosis default ke semua*, *Urutkan rute*, *Hapus semua*.
- Rencana lama (tinggi di atas kanopi + tinggi pohon) tetap bisa dibuka: tinggi drone tiap pohon = kanopi + tinggi di atas kanopi, parameter *Tinggi drone* = tinggi pohon + tinggi di atas kanopi.
- Misi per pohon: `NAV_WAYPOINT` (tinggi drone pohon itu), `DO_SPRAYER 1`, `NAV_LOITER_TIME` (dosis / debit hover detik, dibulatkan ke detik penuh karena ArduPilot menyimpan detik bulat), `DO_SPRAYER 0`. Pohon dengan dosis 0 hanya dilewati.
- Ringkasan: jumlah pohon, dosis rata-rata, cairan, isi ulang, jarak, waktu. Pohon bernomor / bertepi ungu = tangki diperkirakan habis di situ.
- **Di FC:** pompa ArduPilot berhenti di bawah `SPRAY_SPEED_MIN`. Script v1.5+ menyetel `SPRAY_SPEED_MIN = 0` (tidak disimpan) selama hover di atas pohon dengan sprayer menyala, lalu mengembalikannya. Debit saat hover = `SPRAY_PUMP_MIN` pompa: kalibrasi (tampung 1 menit) dan isi *Debit saat hover* dengan hasilnya.
- Jika tangki habis saat hover di atas pohon, setelah refill drone kembali ke pohon itu dan menyemprotnya penuh lagi. Pohon itu jadi mendapat sedikit lebih banyak cairan.

**Halaman Cargo** (perangkat dan winch: **[docs/CARGO.md](docs/CARGO.md)**)
- **Mode** dipilih dari tombol di bar atas (Terbang dan Rencana):
  - **Manual:** terbang sendiri; muatan dan winch dari panel cargo. *Mulai misi* tidak ditawarkan.
  - **AB:** lepas landas dari A, antar ke B. *Tukar A dan B* menyiapkan perjalanan kembali.
  - **Waypoint:** beberapa titik; tiap titik punya aksi, tinggi, dan beda tinggi tanah sendiri. Titik baru di ujung rute otomatis menjadi titik antar.
- **Aksi titik:** Lewat, Lepas di waypoint, Turun lalu lepas, Mendarat, Winch. Tinggi lepas dan winch dihitung dari tanah titik itu (*Tanah terhadap A*: diisi sendiri atau *Isi tinggi tanah dari terrain*).
- **Setelah antar:** Pulang ke A (RTL), atau Selesai (diam di udara; bila aksi terakhir Mendarat: mendarat, disarm, lalu aplikasi membuka gripper).
- **Terbang:** panel bawah *Kunci*, *Lepas* (dikonfirmasi di tombol besar, menampilkan tinggi drone), *Gulung* / *Ulur* (winch jalan selama ditahan). Strip data: Muatan, Antar 1 / 2, Tali winch, Tegangan, Winch.
- **Formasi (swarm) 2–4 drone:** rute yang sama bersebelahan, tiap drone membawa muatannya sendiri. *Mulai / lanjut* di panel armada → semua berkumpul di atas A → **Jalankan formasi** → antar → saling menunggu → pulang bersama. *Pulang semua* dan *Lepas semua* untuk seluruh formasi.
- **Misi sendiri-sendiri:** di menu *Cargo → Beberapa drone*, ketuk drone, susun misinya, upload, lalu ketuk drone berikutnya (sama seperti penyemprotan: draf tiap drone tersimpan, rute drone lain terlihat di peta). Iteragri memperingatkan bila rute dua drone berdekatan pada tinggi yang hampir sama. *Mulai / lanjut* di panel armada memulai semuanya sekaligus.
- **Multi-lift 2–4 drone:** semua drone mengangkat **satu** barang dan menjaga jarak. Iteragri meneruskan posisi antar drone, jadi tidak perlu radio antar drone; aplikasi harus tetap terbuka. Tanpa RTK jarak minimal 8 m. Butuh script `fc/scripts/iteragri_multilift.lua`: `docs/CARGO.md` bagian 3, protokol di `docs/PROTOKOL_FC.md` 7.5. Diuji di simulasi, belum di drone asli.
- **Aircraft → Sistem cargo:** pilih output servo gripper / winch (output motor ditolak), parameter, uji kunci / lepas.
- Rencana cargo versi lama (satu titik C) tidak bisa dibuka; halamannya memang belum pernah dirilis.

Kontrak telemetri dan perintah dengan FC (agri dan cargo): **[docs/PROTOKOL_FC.md](docs/PROTOKOL_FC.md)**.

### Zona larangan di FC (semua mode terbang)

Sebelumnya zona larangan hanya dipakai planner untuk membelokkan jalur semprot. FC tidak tahu zona itu, sehingga RTL (pulang refill / selesai), GUIDED ke titik henti, dan terbang manual melintas lurus. Sekarang:

1. **Zona ikut ke drone sebagai geofence.** Setiap zona di editor semprot disalin otomatis ke geofence rencana sebagai *exclusion polygon* (bentuk asli, tanpa margin), dan ikut terkirim saat upload / tersimpan di file `.plan`.
   - Zona yang digeser atau dihapus ikut diperbarui; polygon yang digambar sendiri di tab Geofence tidak disentuh.
   - Zona juga tampil di tab Geofence dan di peta Terbang (dari fence drone).
2. **Parameter FC disetel otomatis** (`NoFlyGuard`) saat drone punya zona di fence: setelah upload, atau saat tersambung ke drone yang sudah punya zona. Hanya saat drone **disarm**; jika sedang terbang, ditunda sampai mendarat. Muncul pesan berisi parameter yang diubah.

   | Parameter | Diubah jadi | Fungsi |
   |---|---|---|
   | `FENCE_TYPE` | + bit 4 (polygon). Jika fence sebelumnya mati: hanya *alt max* + polygon | Fence polygon aktif. Circle 300 m di sekitar home dibuang karena bisa memotong lahan besar (sebelumnya juga tidak aktif) |
   | `FENCE_ACTION` | 0 → 1 (*RTL or Land*); nilai lain dibiarkan | Masuk zona (mis. saat Stabilize) memicu aksi, bukan hanya laporan |
   | `FENCE_ENABLE` | 1 | Fence aktif |
   | `AVOID_ENABLE` | + bit 0 | LOITER / POSHOLD berhenti (atau menyamping) di tepi zona |
   | `GUID_OPTIONS` | + bit 6 (64) | GUIDED (*go here*, lanjut ke titik henti) memakai waypoint nav sehingga ikut path planning |
   | `OA_TYPE` | 0 → 2 (Dijkstra), 1 → 3 (Dijkstra + BendyRuler) | AUTO, RTL, SmartRTL dan GUIDED memutari zona dengan jarak `OA_MARGIN_MAX` (default 5 m) |

3. **Restart FC.** ArduPilot hanya menyalakan path planner saat boot; sebelum restart FC menolak arming (*Dijkstra OA requires reboot*). Halaman Terbang menampilkan kartu *Zona larangan: restart FC ...* dengan tombol **Restart FC** (aktif saat disarm).
4. **Script Lua v1.4** juga menjaga zona:
   - Pulang refill memakai **SmartRTL** (menyusuri jalur yang sudah dilalui, yang di luar zona) bila ada zona tetapi path planner belum aktif. Jika SmartRTL ditolak, RTL biasa dengan peringatan.
   - **Lanjut semprot ditolak** bila ada zona tetapi fence mati atau path planner belum aktif (`fence zona belum aktif` / `OA_TYPE blm aktif, restart FC`), karena kaki GUIDED ke titik henti bisa memotong zona.
   - `GUID_OPTIONS` bit 6 ditambahkan sendiri sebelum GUIDED bila belum ada.

Per mode setelah semua aktif:

| Mode | Perilaku terhadap zona |
|---|---|
| AUTO, RTL, SmartRTL, GUIDED | Jalur dihitung ulang memutari zona (Dijkstra). Jika jalur tidak ditemukan, drone berhenti di tempat |
| LOITER, POSHOLD | Berhenti / menyamping di tepi zona walau stik didorong |
| STABILIZE, ALT_HOLD, ACRO | Tidak bisa dicegah; begitu masuk zona, `FENCE_ACTION` (RTL or Land) dijalankan |
| LAND | Turun vertikal di tempat |

**Batas yang tidak bisa diatasi GCS / script:**
- Tanpa posisi GPS, fence tidak bisa dicek. ArduPilot mematikan fence saat GPS hilang, dan pada EKF failsafe drone LAND.
- Home di dalam zona membuat arming ditolak.
- Firmware tanpa `OA_TYPE` (board flash kecil) hanya bisa berhenti / RTL saat masuk zona, tidak memutari. Kartu di halaman Terbang memberi tahu.

**Efek ke penyemprotan:**
- Path planner ArduPilot menghitung ulang 1× per detik. Pada tiap waypoint baru, drone bisa mengerem sampai ±1 detik sambil menunggu hasil, sehingga lahan 1 ha dengan ±80 waypoint bisa bertambah ±1 menit.
- Ini bisa dihilangkan dengan `OA_OPTIONS` + bit 2 (*fast waypoints*: tetap jalan selama menghitung). Konsekuensinya: dokumentasi ArduPilot memperingatkan belokan S-curve di sudut fence bisa sedikit melanggar fence.
- Iteragri tidak mengubahnya; pilih setelah uji di SITL. Jalur semprot sendiri sudah di luar zona dengan margin, jadi tidak dibelokkan.

## Build Windows dan Android di GitHub Actions

1. Di fork `qgroundcontrol` (branch `Stable_V5.1`), salin `custom/` ke root repo dan `.github/workflows/iteragri-windows.yml` ke `.github/workflows/`. Commit dan push.
2. Di tab **Actions**:
   - **Iteragri Windows** → *Run workflow*. Hasilnya artifact `Iteragri-installer-AMD64`.
   - **Android** (workflow bawaan QGC) → *Run workflow*. Hasilnya artifact `.apk`.
   - Matikan workflow bawaan **Windows**: pilih workflow-nya → menu `…` → *Disable workflow*.

Kenapa workflow Windows bawaan selalu gagal: `QGC_APP_NAME` juga menentukan nama file executable dan installer. Workflow `windows.yml` bawaan QGC mengecek path tetap `QGroundControl.exe` dan meng-upload `QGroundControl-installer-AMD64.exe`, sehingga gagal setelah compile berhasil. `iteragri-windows.yml` menjalankan build yang sama (action, Qt, GStreamer, dan installer NSIS yang sama) dengan nama `Iteragri`. Workflow ini juga memasang installer secara silent dan memastikan `bin\Iteragri.exe` ada.

Kalau nama aplikasi diganti lagi, ubah `QGC_APP_NAME` di `cmake/CustomOverrides.cmake` **dan** `APP_NAME` di `iteragri-windows.yml`. Workflow akan berhenti dengan pesan jelas bila keduanya tidak sama.

Catatan Android: package name sekarang `com.iteragri.gcs`, sehingga terpasang sebagai aplikasi baru di samping versi lama `com.agrigcs.qgroundcontrol`. Uninstall versi lama secara manual.

### Versi Android yang didukung

| Android | API | Status |
|---|---|---|
| 9 – 16 | 28 – 36 | Didukung (APK dari workflow Android; target SDK 36). **Android 13 (API 33) termasuk.** |
| 7 / 7.1 | 24 / 25 | **Tidak bisa** dengan build ini |

- Alasannya Qt, bukan kode Iteragri. QGroundControl 5.1 butuh Qt ≥ 6.11 (`.github/build-config.json`), dan Qt 6.11 resmi mendukung Android 9 (API 28) sampai 16 (API 36).
- Library Qt for Android resmi dibangun untuk versi minimum itu, jadi menurunkan `min_sdk` di aplikasi tidak membuat Qt jalan di Android 7. Qt sendiri menyebut target versi lebih tua perlu *rebuild* Qt dengan perubahan build system, di luar dukungan resmi.
- Qt yang masih mendukung Android 6–7 (Qt 6.5 LTS) tidak bisa membangun QGC 5.1.
- Untuk RC Skydroid:
  - **H30** memakai Android 9 64-bit, jadi masuk batas.
  - **H12** (Snapdragon 625) memakai Android lama.
  - Jalan keluar: pakai perangkat Android 9+ sebagai GCS (RC/tablet yang lebih baru, disambung ke RC lewat USB/Wi-Fi/UDP bila RC-nya meneruskan MAVLink), atau Windows.

## Uji dengan SITL di komputer

| Cara menjalankan SITL | Cara konek di Iteragri |
|---|---|
| `sim_vehicle.py -v ArduCopter` (dengan MAVProxy, default) | Otomatis: UDP 14550 selalu mendengarkan. Tidak perlu apa-apa |
| SITL tanpa MAVProxy (`--no-mavproxy`, `arducopter --model …`, SITL dari Mission Planner) | Setting → Comm Links → *Add* → TCP `127.0.0.1` port `5760`, lalu **Hubungkan** dari tombol pilih drone |
| Iteragri di tablet Android, SITL di komputer | Comm Links → TCP `<IP komputer>` port `5762`/`5763`, **atau** MAVProxy `--out=udp:<IP tablet>:14550` (otomatis) |
| Output MAVProxy kedua / port custom | Comm Links → UDP, port `14551` (atau port lain) |

- Koneksi yang dibuat di Comm Links muncul di tombol pilih drone dan di halaman Aircraft.
- Windows akan meminta izin firewall saat pertama kali membuka port UDP; pilih *Allow*.
- **Multi-drone SITL: tiap instance wajib punya System ID berbeda.** Contoh: `sim_vehicle.py -v ArduCopter --count 3 --auto-sysid`, atau set `SYSID_THISMAV` (ArduPilot 4.6) / `MAV_SYSID` (4.7) = 1, 2, 3 di tiap instance lalu reboot. Kalau semua SYSID 1, QGC menggabungkan semuanya menjadi *Drone 1* (Iteragri menampilkan peringatan). Instance ke-n membuka TCP `5760 + 10·n`.


### Uji lahan miring (Track ketinggian) di SITL

Tidak perlu drone asli: tinggi drone di SITL sama seperti di FC asli. Langkah:

1. Rencana → **Track**. Halaman Rencana tetap terbuka (Track tetap berjalan) saat Anda pindah halaman.
2. Untuk tiap sudut: di **Terbang**, *Go to location* ke sudut itu dengan ketinggian yang diinginkan (mis. 3 m untuk dua sudut bawah, 20 m untuk dua sudut atas); kembali ke **Rencana**, tekan **Tambah titik**. Toolbar menulis *tinggi … m* sebelum titik disimpan.
3. Setelah sudut terakhir, **Selesai**. Acuan menjadi *Ikuti track*, tinggi semprot 0. Editor menulis *4 titik ketinggian, … tinggi terbang di titik 3,0 s/d 20,0 m*, dan label coklat di tiap sudut menunjukkan tinggi itu. Tiap lajur lurus dari ujung ke ujung.

Penjaga radar di SITL: dengan `AGR_DUMMY = 2` radar dummy = tinggi di atas tanah SITL = tinggi di atas home − (terrain di sini − terrain di home) bila FC punya data terrain (`TERRAIN_ENABLE = 1`, `SIM_TERRAIN = 1`), selain itu tinggi di atas home. v1.7 memakai tinggi di atas terrain absolut; bila tinggi home SITL tidak sama dengan data terrain, radar dummy terbaca terlalu rendah dan penjaga menaikkan drone. Untuk melihat penjaga bekerja, set *Batas minimal radar* lebih tinggi dari sudut terendah (mis. 5 m dengan sudut 3 m): saat lajur turun mendekati 3 m drone ditahan di ±5 m, strip menulis *Radar bawah … m, naik …*, dan FC mengirim *radar … < 5.0 m: naik*. Radar SITL asli juga bisa: `RNGFND1_TYPE = 100`, `RNGFND1_ORIENT = 25`, `RNGFND1_MAX = 30`, reboot.

## Script Lua FC + data dummy (uji tampilan sensor)

File di `custom/fc/`:

```
fc/scripts/iteragri_agri.lua                       -> script agri (tangki, debit, pelampung, rintangan, titik henti, refill/resume)
fc/scripts/modules/MAVLink/mavlink_msgs.lua         -> modul MAVLink ArduPilot (untuk tombol GCS), disalin apa adanya dari ArduPilot master (GPLv3)
fc/scripts/modules/MAVLink/mavlink_msg_COMMAND_LONG.lua
fc/scripts/modules/MAVLink/mavlink_msg_COMMAND_ACK.lua
fc/test/test_iteragri_agri.py                       -> uji script di PC (pip install lupa)
fc/test/test_flight_sim.py                          -> uji terbang: script + model copter (AUTO, RTL, refill, restart FC), lahan 1 ha
fc/test/apmock.py                                   -> mock API ArduPilot untuk kedua uji
fc/test/fixtures/mission_*ha*.json                  -> misi 1 ha dan 5 ha dari engine rute (dengan / tanpa tiang)
fc/test/fixtures/mavlink_msgs_4.6.3.lua             -> modul lama, hanya untuk uji regresi (jangan disalin ke FC)
```

Pasang:
1. Salin isi `fc/scripts/` ke folder `APM/scripts/` di SD card FC. Untuk SITL: ke folder `scripts/` di folder kerja SITL (folder tempat `sim_vehicle.py` dijalankan).
2. Set `SCR_ENABLE = 1` (disarankan `SCR_HEAP_SIZE = 200000` di SITL), lalu reboot. Lalu di Iteragri: **Aircraft → Sistem semprot → Muat ulang parameter**. Parameter `AGR_*` dibuat script setelah FC menyala; jika QGC memuat daftar parameter sebelum itu (mis. FC di-reboot saat QGC tetap terhubung), `AGR_*` belum ada di QGC (tulisan "belum ada di FC").
   - Kartu **Status script agri** di halaman itu memeriksa: data `AG_*` diterima?, `SCR_ENABLE` ada / 0 / 1?, parameter `AGR_*` sudah dimuat?, dan menampilkan pesan FC tentang Lua/AGR (error Lua muncul di sini). Tombolnya: *Aktifkan scripting*, *Muat ulang parameter*, *Reboot FC*, dan pilihan sumber data `AGR_DUMMY`.
   - Lokasi file: SD card `APM/scripts/`; SITL `sim_vehicle.py`: `scripts/` di folder tempat perintah dijalankan; Mission Planner SITL: `Documents\Mission Planner\sitl\scripts\`.
3. Pilih sumber data dengan **`AGR_DUMMY`** (Aircraft → Sistem semprot):

| AGR_DUMMY | Mode | Drone digerakkan? |
|---|---|---|
| 0 (default) | Sensor asli: debit/tangki dari fuel-flow monitor `BATTn` (`AGR_FLOW_IDX`), pelampung di input analog (`AGR_FLT_ADC`, X7 ADC 6V6 = 18) atau GPIO (`AGR_FLT_PIN`), rintangan dari rangefinder depan atau radar proximity (MR72). Sensor yang tidak ada diperkirakan | Ya: RTL saat tangki habis, RESUME = arm, takeoff, ke titik henti, AUTO |
| **1** | **Demo tampilan**: semua sensor diisi data dummy dan berputar melewati semua state (menyemprot, rintangan, tangki habis, kembali, isi ulang, siap lanjut, menuju titik henti, selesai, gangguan) ± 2,5 menit per putaran | **Tidak**. Aman dipakai di meja atau SITL, armed maupun tidak |
| 2 | SITL: sensor dummy mengikuti terbang sungguhan (leg semprot misi AUTO, kecepatan) | Ya, sama dengan mode 0 |

- Untuk cek tampilan: `AGR_DUMMY = 1`, tidak perlu terbang. Di state **Siap lanjut**, tombol besar *Lanjut semprot* (tahan 1,5 detik) langsung dijawab script. Tanpa tombol pun demo lanjut sendiri setelah 30 detik.
- Saat memakai data dummy, FC mengirim pesan "DATA DUMMY" setiap 30 detik supaya tidak tertukar dengan data asli.
- Data penerbangan (tinggi, kecepatan, GPS, baterai, mode) selalu dari FC/SITL itu sendiri.
- Detail parameter dan perilaku: [docs/PROTOKOL_FC.md](docs/PROTOKOL_FC.md) bagian 8.

**Versi firmware.** Script v1.9 jalan di ArduPilot 4.3 sampai 4.7 / master (penjaga radar: 4.6+). Radar CAN NRA24 / MR72 perlu ArduPilot 4.5+.

**Wiring CUAV X7 Pro** (radar depan + bawah di CAN2, waterflow di M13, pelampung di ADC 6V6, papan antarmuka): [docs/WIRING_X7PRO.md](docs/WIRING_X7PRO.md), gambar di `docs/wiring/`, file param di `docs/params/` (`X7Pro_sensor_1_dasar.param`, reboot, `X7Pro_sensor_2_detail.param`; 4.7: `..._AP47.param`). `BATT2_LOW_VOLT` wajib 0 untuk monitor waterflow (selalu 1,0 V), kalau tidak pre-arm gagal.

**v1.9:** untuk menu Kalibrasi dan wiring X7 Pro. Pelampung di input analog (`AGR_FLT_ADC`, `AGR_FLT_THR`, `AGR_FLT_INV`; GPIO juga bisa dibalik dengan `AGR_FLT_INV`), radar depan dari proximity (MR72: benda terdekat dalam ±`AGR_OBST_FOV`° di depan, juga bisa mengerem), telemetri `AG_FLTV` (bacaan pelampung), `AG_VOL` (volume terhitung, tidak pernah turun walau monitor di-reset saat refill), `AG_PUMP` (sisa detik uji pompa), dan perintah **uji pompa** (`MAV_CMD_USER_1` param1 5: param2 detik, 0 = stop, param3 output %; hanya disarm, maks 120 detik, output pompa `SERVOx_FUNCTION 22` di-override antara `SERVOx_MIN`–`MAX`; di SITL tanpa output pompa hanya debit dummy). Tabel parameter `AGR_` jadi 24 slot.

**v1.8:** penjaga radar hanya di leg waypoint (v1.7 juga aktif saat lepas landas, ketika radar dekat tanah < batas), kenaikan = yang sudah tercapai + kekurangan (v1.7 menambah terus selama radar kurang, sehingga menumpuk sampai +10 m), radar dummy SITL dari selisih terrain terhadap home.

**v1.7:** penjaga radar bawah untuk rencana *Ikuti track* (penanda misi `DO_SEND_SCRIPT_MESSAGE` 7300, offset vertikal `poscontrol`, telemetri `AG_ROFF`).

**v1.6:** dengan `AGR_DUMMY = 2` tanpa rangefinder, radar dummy memakai tinggi di atas terrain dari database terrain FC (SITL berbukit), bila datanya ada; tanpa data tetap tinggi di atas home.

**v1.5:** telemetri `AG_GND` (radar bawah: rangefinder orientasi 25, data dummy di mode 1/2) dan semprot per pohon (`SPRAY_SPEED_MIN` 0 selama hover pohon).
- Modul MAVLink yang disertakan adalah versi ArduPilot **master**. Modul ini membaca dua bentuk pesan yang diterima script: ArduPilot ≤ 4.6 (291 byte, sysid 1 byte) dan 4.7 / master (MAVLink 2.1, 298 byte, sysid 4 byte).
- Modul versi 4.6.3 (dipakai script v1.0–v1.1) salah membaca ID pesan di firmware 4.7 / master. Akibatnya muncul `EMERGENCY: AGR error: ./scripts/modules/MAVLink/mavlink_msgs.lua:71: attempt to concatenate a nil value (field '?')` setiap kali QGC mengirim perintah. Script tidak berhenti total, tetapi setiap siklus terputus sebelum telemetri `AG_*` terkirim dan tombol GCS tidak dijawab.
- **Perbaikan:** salin ulang **ketiga file** di `fc/scripts/modules/MAVLink/` bersama `iteragri_agri.lua`, lalu reboot FC / SITL. Pesan awal di FC: `AGR: script agri v1.9 jalan, ...`.
- Sejak v1.2, pesan yang tidak terbaca (format lain, ID pesan milik script lain, data rusak) dilewati dan dilaporkan sekali (`AGR: pesan GCS tak terbaca: ...`), tidak lagi menghentikan siklus script.

**v1.3: lahan 1 ha di SITL berhenti di tengah, refill kedua tidak kembali.** Ini **bukan batasan bahasa Lua**, tetapi ada satu batas dari ArduPilot yang ikut berperan:
- ArduPilot menghentikan script yang memakai lebih dari `SCR_VM_I_COUNT` (default 10.000) instruksi Lua dalam satu siklus (pesan seperti *exceeded time limit*), lalu script tidak jalan lagi sampai FC restart.
- v1.0–v1.2 membaca **seluruh misi** setiap 5 detik untuk mengetahui leg semprot, jadi bebannya naik sesuai ukuran misi. Hasil ukur dengan model terbang: 1 ha (82–158 item) ±3.000–5.300 instruksi, masih di bawah batas. Lahan 5 ha dengan lebar 3 m (375 item) ±11.500 instruksi, **melewati batas**.
- v1.3 hanya mencari mundur dari waypoint yang sedang dituju sampai `DO_SPRAYER` terakhir (beberapa item saja). Beban per siklus sekarang paling banyak ±2.000 instruksi (termasuk sidik jari misi, lihat di bawah) untuk lahan 1 ha maupun 5 ha; memori ±60 KB (heap SITL 200 KB).
- Penyebab lain, juga diperbaiki di v1.3:
  1. **Baterai SITL.** Monitor baterai ArduPilot menghitung mAh terpakai terhadap `BATT_CAPACITY` (3.300 mAh). Setelah beberapa refill, persen baterai rendah sehingga RESUME ditolak (*baterai rendah*): "refill kedua tidak kembali". Di FC asli baterai diganti; di SITL tidak ada yang mengganti. v1.3: dengan `AGR_DUMMY = 2`, isi ulang di darat juga dianggap ganti baterai (`AGR: SITL: baterai dianggap diganti`).
  2. **Rintangan dummy.** Dengan `AGR_OBST_ACT = 1`, rintangan palsu dari data dummy (muncul setelah ±60 detik terbang, jadi hanya di lahan besar) membuat drone BRAKE di tengah lahan. v1.3: BRAKE hanya untuk rangefinder depan yang sungguhan; rintangan dummy hanya tampilan.
  3. **Ganti baterai = FC restart.** Di drone asli, mencabut baterai mematikan FC sehingga titik henti hilang. v1.3 menyimpan titik henti di parameter `AGR_BK_IDX`, `AGR_BK_N`, `AGR_BK_E` (WP + posisi relatif home). Setelah FC menyala lagi, script kembali ke *Menunggu refill* dengan titik henti itu (`titik henti WP n dipulihkan setelah restart`). Dihapus saat misi selesai atau setelah dipakai.
  4. **Modul MAVLink lama** (error `mavlink_msgs.lua:71`, lihat di atas) membuat telemetri `AG_*` berhenti dan tombol tidak dijawab, sehingga tampilan terlihat beku. Pastikan v1.3 atau lebih baru + ketiga file modul.

**v1.3: rencana baru menghapus titik henti.** `CLEAR_BREAKPOINT` (aksi 4) sekarang berarti "mulai dari awal": titik henti dan `AGR_BK_*` dihapus, state kembali Siaga (dari menunggu refill, siap lanjut, selesai, kembali refill; saat menuju titik henti drone di-BRAKE), dan `mission:set_current_cmd(0)` sehingga AUTO berikutnya mulai dari item pertama. Iteragri mengirimnya otomatis setelah upload rencana yang berbeda. Script juga menyimpan sidik jari misi (jumlah item + hash perintah/posisi semua item, dihitung 20 item per siklus) saat titik henti disimpan atau misi selesai, lalu mengeceknya tiap 2 detik saat drone di darat: misi berubah → mulai dari awal (`AGR: Siaga (rencana baru di drone)`).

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
g++ -std=c++20 -Isrc/Cargo test/CargoPlannerTest.cc src/Cargo/CargoPlanner.cc src/Cargo/CargoFormation.cc -o cargotest && ./cargotest
```

## Struktur folder

```
custom/
├── CMakeLists.txt                  # modul QML, sumber C++, overlay Android
├── cmake/CustomOverrides.cmake     # nama app, build rilis, package, icon Windows, ArduPilot-only
├── custom.qrc                      # override QML/ikon QGC, ikon & gambar misi Iteragri, metadata JSON
├── res/branding/ res/icons/        # logo Iteragri, set ikon (SVG putih, diwarnai QGC)
├── res/missions/                   # gambar drone per misi untuk carousel Home
├── res/json/                       # metadata parameter pola semprot dan antar barang
├── deploy/windows/  android/res/   # icon installer/launcher, splash
├── fc/                             # script Lua FC + modul MAVLink + uji script
├── src/CustomPlugin.*              # plugin: root window, modul misi, tema, skala UI, hook MAVLink, interceptor
├── src/Shell/                      # Iteragri.Shell: root window, login, daftar, lupa sandi, Home,
│                                   #   Akun, Setting, Aircraft, Log
├── src/Core/                       # kerangka profil: MissionModule, MissionVehicleStatus, ProfileManager;
│                                   #   PlanStore + PlanSignature (rencana per drone: draf, salinan upload)
├── src/Agri/                       # modul semprot: engine rute, lereng (SurfaceModel), per pohon (TreePlanner,
│                                   #   TreeSprayComplexItem), item misi, status AG_*
├── src/Cargo/                      # modul cargo: CargoPlanner, item "Antar barang", status winch/gripper
│   └── qml/                        #   editor, visual peta, halaman parameter (Iteragri.Cargo)
├── src/UI/                         # komponen bersama (Iteragri.UI): tab, pilih drone, tile indikator,
│                                   #   strip data, pill, tombol besar, armada, header halaman, stepper
├── src/Overrides/                  # salinan file QGC 5.1 yang diubah (ditandai ITERAGRI:)
│   ├── Toolbar/FlyViewToolBar.qml, PlanViewToolBar.qml
│   ├── Controls/ToolStrip.qml, ToolStripHoverButton.qml
│   ├── FlyView/FlyViewBottomRightRowLayout.qml, FlyViewToolStripActionList.qml,
│   │   FlyViewTopRightPanel.qml, FlyViewMissionCompleteDialog.qml (kosong: tanpa form "Flight Plan complete")
│   ├── FlightMap/VehicleMapItem.qml, PlanMapItems.qml
│   └── PlanView/PlanToolBarIndicators.qml
├── src/PlanView/                   # editor + visual semprot, menu Penyemprotan, alat batas lahan
│                                   #   (FieldPolygonVisuals), ganti drone (DronePlanSwitcher), rencana drone lain;
│                                   #   PlanView.qml = salinan QGC 5.1
├── src/FlyView/                    # overlay Fly view, halaman parameter agri, menu Kalibrasi (AgriCal*.qml,
│                                   #   AgriCalibration.js)
├── test/                           # unit test engine semprot, lereng + per pohon, cargo, zona larangan,
│                                   #   hitungan kalibrasi (node)
└── docs/                           # protokol FC, wiring CUAV X7 Pro (WIRING_X7PRO.md, wiring/*.svg), contoh rute
```

**File QGC yang disalin dan diubah** (dari `Stable_V5.1` commit 8229b89, setiap perubahan ditandai `ITERAGRI:`):
`MainWindow/MainWindow.qml` (→ `src/Shell/IteragriMainWindow.qml`, dimuat langsung oleh plugin), `PlanView/PlanView.qml`, `PlanView/PlanToolBarIndicators.qml`, `Toolbar/FlyViewToolBar.qml`, `Toolbar/PlanViewToolBar.qml`, `QmlControls/ToolStrip.qml`, `QmlControls/ToolStripHoverButton.qml`, `FlyView/FlyViewBottomRightRowLayout.qml`, `FlyView/FlyViewToolStripActionList.qml`, `FlyView/FlyViewTopRightPanel.qml`, `FlightMap/MapItems/VehicleMapItem.qml`, `FlightMap/MapItems/PlanMapItems.qml`, `FlightMap/MapItems/QGCMapPolygonVisuals.qml` (→ `src/PlanView/FieldPolygonVisuals.qml`, hanya untuk lahan dan zona larangan semprot), ditambah `FlyViewCustomLayer.qml` (memang disediakan QGC untuk custom build) dan `FlyView/FlyViewMissionCompleteDialog.qml` (diganti item kosong).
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

Pill status, panel armada, tombol besar, dan tool strip otomatis menampilkan status dan aksi modul baru.
5. Halaman misinya: tambahkan misi di carousel `src/Shell/HomePage.qml` (`ready: true`) dan arahkan `enterMission()` di `IteragriMainWindow.qml` ke halaman misi itu (bar atas, strip data, dan menu Rencana sendiri).

**Aturan QML (penting, penyebab crash saat ganti drone):** jangan panggil `vehicle.getFact(...)` atau `getFactGroup(...)` dari QML. Fact hasil fungsi itu tidak punya pemilik, jadi garbage collector QML menghapusnya begitu QML melepas referensinya (mis. setelah ganti drone aktif), padahal Fact itu bagian dari objek `Vehicle`. Akibatnya aplikasi *not responding* lalu tertutup. Pakai property (`vehicle.altitudeRelative`, dst.), `controller.getParameterFact(...)` untuk parameter, atau `QGroundControl.corePlugin.vehicleFact(vehicle, "nama")` untuk Fact tanpa property (mis. `flightTime`). Fungsi C++ baru yang mengembalikan objek ke QML harus memberi parent atau memanggil `QQmlEngine::setObjectOwnership(obj, QQmlEngine::CppOwnership)`.

## Setup FC minimum (ArduPilot)

- `SPRAY_ENABLE=1`, `SERVOx_FUNCTION=22` (pompa), `SERVOx_FUNCTION=23` (spinner), `SPRAY_PUMP_RATE`, `SPRAY_PUMP_MIN`, `SPRAY_SPEED_MIN`.
- Radar bawah: rangefinder `RNGFNDx_ORIENT=25` (tampil di strip *Radar bawah*). Acuan ketinggian *Terrain* juga butuh `WPNAV_RFND_USE=1`.
- Semprot per pohon: `SPRAY_PUMP_MIN` = debit pompa saat hover (isi *Debit saat hover* sesuai hasil kalibrasi); script v1.5+ mengurus `SPRAY_SPEED_MIN`.
- Multi-drone: system ID unik (`MAV_SYSID`, atau `SYSID_THISMAV` sebelum 4.7) dan failsafe GCS aktif.
- Script Lua agri: `fc/scripts/` (lihat *Script Lua FC + data dummy*).
- Zona larangan: `FENCE_*`, `AVOID_ENABLE`, `GUID_OPTIONS`, `OA_TYPE` disetel otomatis oleh Iteragri (lihat *Zona larangan di FC*); setelah itu restart FC. Untuk SmartRTL sebagai cadangan: `SRTL_POINTS` > 0 (default 300).
- **Cargo:**
  - Gripper `GRIP_ENABLE=1` dan `GRIP_TYPE` (servo: `SERVOx_FUNCTION=28`).
  - Winch `WINCH_TYPE` (PWM: `SERVOx_FUNCTION=88`) dan `WINCH_RATE_MAX`.
  - Untuk *Mendarat & lepas*, pastikan firmware mendukung `NAV_PAYLOAD_PLACE`.

## Status verifikasi

| Bagian | Cara diverifikasi | Hasil |
|--------|-------------------|-------|
| Engine rute semprot | 3.090 pengecekan (500 lahan acak; margin, rintangan, coverage, refill, urutan DO_SPRAYER; area semprot dibaca kembali dari misi drone: semua titik di dalam lahan, home/transit tidak ikut), ASan/UBSan | Lulus |
| Builder misi cargo | 11.359 pengecekan (3 cara antar, VTOL, validasi, sweep parameter), ASan/UBSan | Lulus |
| C++ integrasi QGC | Compile `-Wall -Wextra -Wshadow` (g++ 13, clang 18) terhadap header QGC `Stable_V5.1`; output `moc` semua kelas QObject ikut di-compile | Bersih |
| Halaman shell + komponen QML | Di-render dengan Qt 6.12 (QGC diganti stub): login, Home + carousel (ukuran setara layar Android 55% dan Windows 100% dari screenshot: kartu 66% / 90% lebar layar, tombol bawah selebar kartu), Aircraft, bar atas + strip data (dengan dan tanpa drone), popup pilih drone, tombol gelap, menu Penyemprotan | Tampil benar |
| Navigasi root window | `IteragriMainWindow.qml` dijalankan dengan stub: login → home → misi → rencana → setting → kembali ke misi → aircraft → home → cargo (tahap berikutnya) → log → akun | Benar |
| Pilih drone, peringatan System ID sama, status script | Di-render dengan stub (2 drone, 3 koneksi; script jalan / tidak jalan) + uji `DroneUtil.activate` | Benar |
| Crash saat ganti drone | Direproduksi dengan `FlyDataStrip.qml` asli di Qt 6.12: kode lama membuat Fact waktu terbang drone 1 dihapus GC QML setelah pindah ke drone 2; versi baru (`corePlugin.vehicleFact`) Fact tetap ada. Bar atas + strip data diuji 10× ganti drone (3 drone) | Lulus |
| Script Lua | `fc/test/test_iteragri_agri.py`: script asli (v1.9) + modul MAVLink ArduPilot di Lua 5.4 dengan mock API ArduPilot (nama fungsi dicek terhadap binding Copter-4.6.3): 204 pengecekan (termasuk v1.9: pelampung analog 2,48 / 0,04 V, `AGR_FLT_INV`, ambang dari kalibrasi, satu kanal analog dipakai terus, refill dikenali pelampung analog; radar proximity: benda terdekat dalam ±30°, samping / belakang diabaikan, mengerem di 4 m, rangefinder depan didahulukan; `AG_VOL` tidak turun saat monitor di-reset; uji pompa: tanpa `SERVOx_FUNCTION 22` ditolak, 60 % = 1600 µs dari 1000–2000, terbalik 1400 µs, berhenti sendiri / perintah stop / saat armed, ditolak saat armed, maks 120 detik, SITL tanpa output → debit dummy 50 % dan tangki turun sama dengan `AG_VOL`, demo menolak; semua pesan ≤ 50 karakter; `AG_GND` dari radar bawah asli / batas jangkauan / dummy / selisih terrain SITL; penjaga radar: penanda dibaca dari misi dan dari `mission_receive`, tidak aktif saat lepas landas (puncak 3,0 m untuk takeoff 3 m), tanah naik 2 m → kenaikan 1,00 m tanpa lewat 4,6 m, drone naik lebih lambat dari `WPNAV_SPEED_UP` → paling banyak 1 m ekstra, kembali 0 saat tanah turun, ditahan tanpa bacaan radar, maks 10 m, nol saat keluar AUTO, mati bila penanda 0 / tidak ada, firmware tanpa `poscontrol` diberi tahu; dan hover pohon: `SPRAY_SPEED_MIN` 100 → 0 → 100, pulih saat ganti mode, hover tanpa sprayer tidak disentuh, tangki turun saat hover), demo, SITL refill/resume, rintangan, sensor asli, firmware lama tanpa binding mavlink, semua perintah GCS + ACK. Pesan dibangun persis seperti struct ArduPilot 4.6 (291 byte) dan 4.7 / master (298 byte); error `mavlink_msgs.lua:71 ... (field '?')` direproduksi dengan modul lama, dan pesan asing / rusak tidak menghentikan script | Lulus |
| Lua di lahan 1 ha dan 5 ha | `fc/test/test_flight_sim.py`: script v1.9 + model copter (AUTO sesuai AP_Mission, RTL, mendarat, takeoff Guided, baterai 15 A dari 3,3 Ah), 5 kasus: 1 ha, 1 ha + tiang, `AGR_OBST_ACT = 1`, restart FC saat refill, 5 ha + 2 tiang (375 item). Hitungan instruksi Lua per siklus diukur dengan hook | Lulus: 99,9–100 % coverage, 3–9 refill, maks ±2.000 instruksi per siklus termasuk sidik jari misi (v1.2: ±11.500 di 5 ha), titik henti pulih setelah restart |
| Rencana baru menghapus titik henti | `test_iteragri_agri.py` bagian 2b: CLEAR_BREAKPOINT di *Siap lanjut* → Siaga, `AG_BKWP` dan `AGR_BK_IDX` −1, `set_current_cmd(0)`, RESUME ditolak; misi sama 5 detik → tetap *Siap lanjut*; satu item misi berubah → Siaga ≤ 3,5 detik; tidak berubah selama armed, reset setelah mendarat; *Selesai* + rencana baru → Siaga | Lulus |
| Tombol hijau, panel armada | `BigActionButton.qml` asli dengan GuidedActionsController / GuidedActionConfirm tiruan: 6 keadaan (Siaga → Mulai misi, menunggu refill → abu-abu tanpa Mulai misi, Siap lanjut → Lanjut semprot, konfirmasi Mendarat, konfirmasi Refill sekarang, Selesai), aksi dijalankan seperti setelah ditahan penuh, *Start Mission* saat refill dibatalkan otomatis, ganti drone membatalkan konfirmasi. `FleetPanel` dengan tombol tahan *Mulai / lanjut (3)* | Benar |
| Header dan strip data | Bar atas Terbang dengan `FlightModeIndicator` override asli (pill `⌄ LOITER`), tile GPS / Telemetri (4 bar) / Remote / Baterai (*50,1 V*) / Pesan, strip data gelap transparan di atas peta, dirender di Qt 6.12 dan diperbesar 2× untuk cek keterbacaan | Benar |
| Menu Penyemprotan: lebar dan scroll | Lebar lama (45 huruf) vs baru (67,5) dirender; halaman Misi: tinggi konten 850 px > 417 px area, bisa di-scroll sampai *Ringkasan rencana* (sebelumnya editor terhitung 0 px) | Benar |
| Ganti drone tanpa pertanyaan | `DronePlanSwitcher.qml` asli di Qt 6.12 dengan PlanMasterController tiruan yang meniru urutan `_activeVehicleChanged` QGC: rencana tanpa drone, upload, edit lalu ganti drone (draf), kembali (draf pulih), drone yang masih mengunduh rencana, misi diganti GCS lain, file pengguna, drone terputus, salinan rencana di drone dibuka lagi (15 pengecekan) | Lulus |
| Lereng (Ikuti track) dan semprot per pohon | `test/SurfaceTreeTest.cc` (93 pengecekan, ASan/UBSan, gcc + clang): bidang miring tepat di dalam titik (galat < 1e-9 m), di luar titik tidak pernah di bawah lereng; contoh 3 m / 20 m naik lurus (11,5 m di tengah), lajur memanjang maupun melintang lereng satu garis lurus; 4 sudut tidak satu bidang = 2 segitiga, tepat di tiap sudut, satu waypoint di diagonal; titik segaris; tombol ditekan dua kali; triangulasi Delaunay sah untuk 20 set titik acak, grid 5×4 (titik sekeliling satu lingkaran), titik di tepi, koordinat jauh dari home (luas segitiga = luas hull, semua titik terpakai, tanpa pelanggaran Delaunay); status sprayer tidak berubah, rencana 1 ha di bukit; batas waypoint (+238 → +29 dengan selisih 1 m); lama semprot (0,25 L / 2 L/mnt = 8 s), urutan perintah per pohon, pohon tanpa dosis, perkiraan refill, rute 30 pohon acak jadi < ½ panjang semula. QML: Track merekam 4 sudut (tinggi, radar, terbang, home); Track 3 / 3 / 20 / 20 m dengan terbang 160 m di antaranya = tepat 4 titik (3,3,20,20); tinggi dari AMSL − home bila `altitudeRelative` kosong; tanpa tinggi: batas tetap, toolbar menjelaskan; titik dikirim sebagai angka lat/lon (konversi QML → C++ diuji di Qt 6.4); kartu *Ikuti track* dengan peringatan home; peta pohon + editor + Track terbang (tinggi drone 13,4 m disimpan apa adanya, pohon dari peta ikut *Tinggi drone* 10,5 m, tinggi diubah di daftar) di-render; sel Luas tersemprot / rencana | Lulus |
| Menu Kalibrasi | `test/agri_calibration_test.js` (node, 31 pengecekan): statistik (bacaan −1 dibuang), `GNDCLEAR` cm 5–127 / `GNDCLR` m, uji jarak dengan batas absolut / relatif, alarm palsu, `AMP_PERVLT` baru dari volume terhitung vs wadah (tanpa pulsa, wadah kecil, faktor terlalu besar ditolak), pulsa/L datasheet, debit L/mnt, ambang dan arah pelampung analog / GPIO. Halaman Aircraft → Kalibrasi dirender dengan Qt 6.12 (stub QGC): keempat sensor, setelah ukur darat 0,34 m → *Simpan RNGFND1_GNDCLEAR = 34 cm*; target 5,12 vs 5,00 m baik; 10 detik tanpa target; uji pompa 6 detik → 193 mL vs wadah 200 mL → 0,1700 → 0,1760 mL/pulsa, 2,00 L/mnt; pelampung 0,04 / 2,48 V → ambang 1,26 V; *Atur sesuai wiring* hanya mengubah parameter yang ada dan menyebut yang menunggu reboot | Lulus |
| Go to location dengan tinggi | `BigActionButton.qml` asli dengan GuidedActionsController tiruan: slider muncul saat Terbang ke titik, tahan → `gotoLocationAtAltitude(drone, titik, 12 m)`, executeAction QGC tidak dipanggil; aksi lain (Mendarat) tetap lewat QGC | Benar |
| Zona larangan di FC | `test/NoFlyRulesTest.cc` (29 pengecekan): sinkron zona → geofence (zona baru, digeser, dihapus, file lama, fence dibaca balik dari FC 1e-7°, polygon pengguna dan inclusion tidak disentuh, tidak dobel, idempoten); parameter dari default ArduCopter, fence sudah aktif, BendyRuler, sudah lengkap, firmware tanpa `OA_TYPE`. Lua bagian 2c: zona tanpa planner → SmartRTL dan lanjut ditolak, SmartRTL ditolak → RTL + peringatan, Dijkstra aktif → RTL + lanjut diterima + `GUID_OPTIONS` 8 → 72, fence mati → lanjut ditolak, tanpa zona → seperti sebelumnya. Perilaku Dijkstra / fence / simple avoidance dicek dari source ArduPilot master (`AP_OADijkstra`, `AC_WPNav_OA`, `AC_Fence`, `AC_Avoid`, `mode_rtl`, `mode_guided`). Kartu *Restart FC* di-render | Lulus |
| Pencocokan misi di drone | `test/PlanSignatureTest.cc`: misi dibaca balik dari drone (lat/lon 1e-7, tinggi cm, home asli) tetap cocok; WP bergeser 3 m, tinggi lain, sprayer lain, item kurang, perintah lain ditolak; JSON (12 pengecekan) | Lulus |
| Alat batas lahan | `FieldPolygonVisuals.qml` asli di peta QtLocation: Square = 3.000 m² (54,77 × 54,77 m), Track: tombol nonaktif tanpa posisi drone, 4 titik, hapus terakhir, Selesai, Batal mengembalikan batas lama. Menu Penyemprotan di-render (area semprot, kosong dengan *Buat rencana baru*) | Benar |
| Warna per drone, panel multi-drone, rencana drone lain, menu Penyemprotan baru | Di-render dengan Qt 6.12 + QtLocation (peta asli, stub QGC): ikon `VehicleMapItem` dan rute `PlanMapItems` (file override asli) untuk 3 drone, panel multi-drone tertutup / terbuka / konfirmasi *Mulai misi*, tombol besar, `OtherDronePlans` dengan 3 drone lain, menu Misi (berisi / kosong), Geofence, Rally | Tampil benar |
| File QGC yang dioverride | `qmllint` + review diff terhadap upstream; `VehicleMapItem`, `PlanMapItems`, `FlyViewTopRightPanel` juga di-render (lihat baris di atas) | Bersih |
| CMake | Harness: semua file ada, 5 modul QML, resource qrc lengkap (124 file), `QGC_STABLE_BUILD=ON`; tes Qt Core (`PlanSignatureTest`, `NoFlyRulesTest`) ikut `-DAGRI_BUILD_TESTS=ON` | Lulus |
| Multi-lift | `test/sitl/multilift_sitl.py`: 2, 3, 4 ArduCopter 4.6.3 SITL + satu muatan bertali dalam satu simulasi fisika. 33 skenario, posisi diteruskan lewat GCS: GCS mati, 4 drone tanpa RTK (jarak 8 m, GPS bergeser ± 1,5 m), latihan tanpa muatan, angin 8 m/s, 4 m/s, paket hilang ± 23 % + tunda 200 ms, link putus (pengikut / ketua), pilot mengambil alih, jeda + bawa kembali, turunkan di tengah rute, tinggal di B, lepas darurat, satu drone jatuh, B lebih tinggi 3 m, GPS bergeser 1 m | Lulus di simulasi; belum di drone asli |
| Misi cargo sendiri-sendiri | `test/sitl/cargo_sitl.py own`: 3 drone, 3 rute, 3 cara antar bersamaan; `CargoPlannerTest` (126 pengecekan) untuk peringatan rute berdekatan dan susunan multi-lift; menu di-render dengan stub QGC | Lulus |
| Build Windows/Android, jalan di perangkat, script di SITL/FC asli, zona larangan di SITL (RTL memutari zona setelah restart) | Belum; perlu dijalankan di GitHub Actions dan SITL Anda | Kirim log jika ada error |

## Batasan yang diketahui

- Zona larangan diperlakukan sebagai *convex hull*-nya (konservatif untuk bentuk cekung).
- Di lahan cekung, transit antar-sel boleh melintas di luar batas lahan (ketinggian tetap).
- Zona larangan yang saling tumpang tindih bisa membuat sebagian transit tidak bisa dibelokkan; editor menampilkan peringatan.
- Jumlah item misi ±25–30 per hektar pada lebar 5 m. Untuk lahan besar, cek kapasitas misi FC (`BRD_SD_MISSION`) atau bagi lahan.
- Belum ada preset per tanaman/pestisida, pembagian lahan otomatis untuk N drone, atau perimeter pass.
- Login belum memeriksa akun (belum ada server); captcha hanya tampilan.
- Indikator VTOL transition dari status utama QGC tidak tampil di bar atas (drone semprot multirotor). Arm/disarm dan health check ada di ikon lonceng.
- Cargo untuk QuadPlane (`DO_VTOL_TRANSITION`, `NAV_LOITER_TIME` dalam mode VTOL, `NAV_PAYLOAD_PLACE`) perlu dicek di SITL ArduPlane versi yang dipakai.
- Di layar yang sangat sempit, bar atas dan strip data bisa digeser ke samping (flick).
- Rencana yang di-upload dari GCS lain atau dari Iteragri sebelum versi ini hanya bisa dibaca sebagai titik-titik (drone tidak menyimpan area semprot). Buka file rencananya lewat *Rencana tersimpan* untuk mengeditnya.
- Draf dan salinan disimpan per System ID. Dua drone fisik yang bergantian memakai System ID yang sama berbagi draf; salinan upload tetap aman karena dicocokkan dengan misi di drone.
- Saat drone yang baru dipilih masih mengunduh rencananya, editor sebentar masih menampilkan rencana drone sebelumnya.

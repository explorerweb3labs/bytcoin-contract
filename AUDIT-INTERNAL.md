# Tinjauan keamanan internal — P2PEscrow v3.3

> Ini **tinjauan manual oleh pengembang** (dibantu AI) atas `p2p_escrow.tact`, **bukan audit independen**.
> Tidak menggantikan audit profesional. Tanggal: 7 Desember 2026. Commit:7d071eb

## Cakupan
Satu berkas: `p2p_escrow.tact` (279 baris). Tidak mencakup aplikasi, basis data, atau kunci dompet admin.

## Ringkasan
Tidak ditemukan jalur pencurian dana oleh pihak luar atau oleh pemilik/arbiter ke dompet sembarang. Ditemukan beberapa risiko desain yang perlu diketahui pengguna.

## Properti yang diperiksa (lolos)
| # | Properti | Hasil |
|---|---|---|
| 1 | Setiap `payout` hanya ke `d.buyer` atau `d.seller` order terkait | Lolos |
| 2 | Order dihapus dari `deals` sebelum dana dikirim (tidak bisa dibayar dua kali) | Lolos |
| 3 | `WithdrawDust` tidak menyentuh `locked` dan menyisakan 0,1 + 0,05 × `active` | Lolos |
| 4 | Arbiter di-snapshot per order; `SetArbiter` tidak mengubah order berjalan | Lolos |
| 5 | Arbiter tidak boleh penjual/pembeli | Lolos |
| 6 | Keberatan hanya 1×, hanya oleh pihak yang dirugikan; usulan ke-2 final | Lolos |
| 7 | `ExecuteResolve` baru bisa setelah 48 jam | Lolos |
| 8 | Tidak ada keadaan yang mengunci dana selamanya (ada ExpireRefund, ExpireToDispute, ReplaceArbiter, ExpireCancelRequest) | Lolos |
| 9 | Dana dikirim `bounce: false` agar tidak tersangkut di dompet yang belum aktif | Lolos |

## Temuan dan risiko desain
| ID | Tingkat | Temuan | Dampak | Mitigasi |
|---|---|---|---|---|
| F-1 | Sedang | **Titik kepercayaan arbiter.** Arbiter menentukan pemenang sengketa dan usulan kedua tidak bisa diprotes. | Kebocoran kunci arbiter memungkinkan penyerang memutuskan sengketa (ke pembeli atau penjual order itu). Tidak dapat mengambil dana di luar sengketa. | Dompet khusus arbiter, penyimpanan kunci aman, pantau getter `arbiter`; pertimbangkan multisig di versi berikutnya. |
| F-2 | Sedang | **Celah waktu pembatalan.** `Cancel` oleh penjual diizinkan selama belum `Paid`. Jika pembeli membayar fiat sebelum menekan Paid, penjual dapat membatalkan. | Pembeli kehilangan waktu/dana fiat jika penjual curang pada celah ini. | Aplikasi mewajibkan pembeli menekan Paid segera; jaminan BYT penjual dipotong bila terbukti curang; bukti disimpan di obrolan order. Opsi kontrak: pembeli melakukan "reserve" lebih dulu. |
| F-3 | Rendah | **Paid tanpa bayar (griefing).** Pembeli dapat menekan Paid tanpa membayar sehingga dana penjual masuk jalur sengketa sampai diputus. | Penjual tertahan beberapa hari; pembeli hanya membayar gas. | Jaminan BYT pembeli di aplikasi dipotong bila terbukti; batas order aktif per akun. |
| F-4 | Rendah | **Sisa gas tidak dikembalikan** pada Paid/Release; menjadi saldo kontrak (debu milik pemilik). | Biaya sedikit lebih besar bagi pengguna. | Nilai gas per panggilan dikurangi di aplikasi (default 0,025 GRAM). Opsi: `cashback` pada versi berikutnya. |
| F-5 | Rendah | Tidak ada event/log. | Pihak ketiga sulit mengindeks. | Baca getter `deal(id)` dan riwayat transaksi. |
| F-6 | Info | Kontrak hanya menangani GRAM; USDT/jetton tidak didukung. | Agunan USDT memerlukan kontrak baru. | Dirancang demikian. |
| F-7 | Info | `^1.6.0` pada versi Tact di `package.json` dapat berubah-ubah. | Hash hasil build dapat berbeda antar versi. | Kunci versi persis dan commit `package-lock.json`. |

## Yang belum dilakukan
- Audit independen oleh pihak ketiga.
- Fuzzing / pengujian properti.
- Tes sandbox berstatus hijau tercatat di CI (jalankan `npm test`, lampirkan hasil).

## Cara memeriksa sendiri
Lihat `README.md` bagian Verifikasi. Getter berguna di Tonviewer: `arbiter`, `active`, `locked`, `total`, `balance`, `deal(id)`.

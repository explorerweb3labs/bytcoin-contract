# BYTCOIN P2P Escrow (Tact, TON)

Smart contract escrow untuk perdagangan P2P di aplikasi BYTCOIN (Telegram Mini App).
Kontrak menahan GRAM milik penjual (sebagai aset atau agunan) dan hanya dapat melepasnya ke **pembeli atau penjual order itu sendiri**.

| | |
|---|---|
| Jaringan | TON Mainnet |
| Alamat | [`EQB166TjwDeaA11GJbmv3fFoVnIcfZv2twjQLZvOW8MqTsff`](https://tonviewer.com/EQB166TjwDeaA11GJbmv3fFoVnIcfZv2twjQLZvOW8MqTsff) |
| Versi | 3.3 |
| Bahasa / compiler | Tact — versi tepatnya di `deployments/mainnet.json` |
| Lisensi | MIT |

## Cara kerja singkat
1. **Fund** — penjual menyetor GRAM ke kontrak untuk satu order (`id`), menyebut alamat pembeli.
2. **Paid** — pembeli menandai sudah membayar di luar rantai. Setelah ini penjual tidak bisa menarik dana sepihak.
3. **Release** — penjual (order aset) atau pembeli (order agunan) melepas dana. Kontrak mengirim dana ke pihak yang berhak.
4. **Sengketa** — salah satu pihak membuka sengketa. Arbiter mengusulkan putusan; ada masa keberatan 48 jam, keberatan hanya 1× oleh pihak yang dirugikan, usulan kedua final.
5. **Kedaluwarsa** — sebelum Paid: dana kembali ke penjual. Sesudah Paid tanpa penyelesaian: otomatis masuk sengketa.

Daftar pesan dan opcode ada di `p2p_escrow.tact` (bagian atas berkas).

## Model kepercayaan (apa yang BISA dan TIDAK BISA dilakukan admin)
- Admin/arbiter **tidak bisa** mengirim dana order ke dompetnya sendiri atau dompet lain. Hanya ke pembeli atau penjual order tersebut.
- Pemilik hanya dapat menarik "debu" (saldo di atas total dana terkunci + cadangan gas).
- Arbiter **bisa** menentukan pemenang sengketa (ke pembeli atau penjual). Itu satu-satunya titik kepercayaan; lihat `AUDIT-INTERNAL.md`.
- Arbiter tidak boleh menjadi penjual/pembeli di order yang sama.

## Verifikasi: apakah kode di blockchain sama dengan repositori ini?
Verifikasi sumber resmi di verifier.ton.org untuk Tact saat ini tidak tersedia, jadi gunakan pencocokan hash:70aedb8cc2dda60a44d61b0408b305879160cb9088b0ae8c0446a73f83e9de54

```bash
npm ci
npm run build
npm run check-hash -- EQB166TjwDeaA11GJbmv3fFoVnIcfZv2twjQLZvOW8MqTsff output/p2p_escrow/P2PEscrow.code.boc
```
Hasil **COCOK** berarti kode on-chain identik dengan source di commit ini. Panduan lengkap: `docs/PANDUAN-VERIFIKASI-KONTRAK.md`.

## Pengembangan
```bash
npm ci
npm run build   # kompilasi
npm test        # tes sandbox
```


---
### English summary
P2P escrow for the BYTCOIN Mini App on TON, written in Tact. Funds can only be released to the buyer or seller of the order. The arbiter decides disputes (single trust point). Source verification on verifier.ton.org is unavailable for Tact, so verify by comparing the compiled code hash with the on-chain code hash (`npm run check-hash`).

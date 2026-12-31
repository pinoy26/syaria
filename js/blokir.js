/* js/blokir.js — nilai PAGU BLOKIR dari selisih RKK (pagu penuh) dan FA Detail (pagu setelah blokir)

   RKK SAKTI memuat pagu penuh termasuk blokir dan menandai item yang kena blokir dengan "*",
   tanpa nilainya. FA Detail memuat pagu setelah blokir. Maka:
     - blokir per KELOMPOK (sub komponen + akun) = jumlah RKK − jumlah pagu FA,
       hanya untuk kelompok yang memuat item bertanda * (nilai ini yang dipakai untuk total);
     - blokir per ITEM = jumlah item RKK − pagu item FA pasangannya (rincian tampilan).
   Item RKK tidak bernomor dan uraiannya berbeda tipis dari FA ("[7 KALI x 3 HARI]", spasi ganda),
   jadi item dipasangkan per kelompok menurut uraian yang dinormalkan, urut kemunculan. */
import { SB } from './api.js?v=202612310145';

export function kunciKelompok(r){ return [r.prog, r.kro, r.ro, r.sub, r.akun].join('|'); }
function normal(s){ return String(s || '').replace(/\[[^\]]*\]/g, '').replace(/\s+/g, ' ').trim().toLowerCase(); }

/* rkk: baris tabel anggaran; fa: baris realisasi (tanpa baris blokir buatan) */
export function hitungBlokir(rkk, fa){
  var faK = {}, rkK = {}, unitFa = {};
  fa.forEach(function(r){ if (r.blokir) return; unitFa[(r.kat || '') + '|' + (r.unit || '')] = 1; var k = kunciKelompok(r); (faK[k] = faK[k] || []).push(r); });
  /* hanya RKK milik unit yang ada di data realisasi pengguna: RKK unit lain (mis. tersisa dari sesi akun lain)
     tidak boleh menjadi baris "Pagu diblokir" di dasbor unit ini */
  rkk.forEach(function(r){ if (!unitFa[(r.kategori || '') + '|' + (r.unit || '')]) return; var k = kunciKelompok(r); (rkK[k] = rkK[k] || []).push(r); });
  var kelompok = {}, item = {}, total = 0;
  Object.keys(rkK).forEach(function(k){
    var rs = rkK[k];
    if (!rs.some(function(r){ return r.blokir; })) return;
    var faRs = (faK[k] || []).slice().sort(function(a, b){ return a.no < b.no ? -1 : a.no > b.no ? 1 : 0; });
    var jRkk = rs.reduce(function(a, r){ return a + r.jumlah; }, 0), jFa = faRs.reduce(function(a, r){ return a + r.pagu; }, 0);
    var nilai = jRkk - jFa;
    if (nilai <= 0) return; /* RKK lebih lama dari FA (mis. sebelum revisi): bukan blokir */
    kelompok[k] = { nilai: nilai, contoh: rs[0], rkk: jRkk, fa: jFa };
    total += nilai;
    /* rincian per item: pasangkan menurut uraian yang dinormalkan, urut kemunculan */
    var pakai = [];
    rs.slice().sort(function(a, b){ return a.urutan - b.urutan; }).forEach(function(r){
      var i = -1;
      for (var j = 0; j < faRs.length; j++) if (pakai.indexOf(j) < 0 && normal(faRs[j].item) === normal(r.uraian)){ i = j; break; }
      if (i >= 0) pakai.push(i);
      if (r.blokir) item[r.urutan] = Math.max(0, r.jumlah - (i >= 0 ? faRs[i].pagu : 0));
    });
  });
  return { kelompok: kelompok, item: item, total: total };
}

/* baris realisasi buatan "Pagu diblokir" per kelompok: ikut di semua penjumlahan (unit, sumber dana,
   jenis belanja, DIPA, laporan) sehingga pagu = pagu DIPA seperti SAKTI; realisasinya selalu 0 */
export function barisBlokir(hasil){
  return Object.keys(hasil.kelompok).map(function(k){
    var g = hasil.kelompok[k], c = g.contoh;
    var r = { prog: c.prog, keg: String(c.keg || ''), kro: c.kro, ro: c.ro, komp: String(c.komp || ''), sub: c.sub, akun: String(c.akun),
      sumber: c.sumber || '', no: '', item: 'Pagu diblokir (tidak dapat direalisasikan)', pagu: g.nilai, lock: 0, lalu: 0, ini: 0, sd: 0, sisa: g.nilai,
      kat: c.kategori, unit: c.unit, blokir: true };
    r.a2 = r.akun.slice(0, 2); r.a3 = r.akun.slice(0, 3); r.gaji = false;
    return r;
  });
}

/* versi RKK untuk satu posisi realisasi: tahun sama, posisi RKK terakhir <= posisi; bila belum ada, yang paling awal di tahun itu */
export function versiUntuk(versi, periode){
  var th = +String(periode).slice(0, 4);
  var sama = (versi || []).filter(function(v){ return v.tahun === th; });
  if (!sama.length) return null;
  var sebelum = sama.filter(function(v){ return v.posisi <= periode; });
  return sebelum.length ? sebelum[sebelum.length - 1] : sama[0];
}
/* muat RKK yang cocok untuk posisi realisasi; gagal/tidak ada → null (pagu tetap pagu FA) */
export function rkkUntuk(periode){
  return SB.anggaranVersi().then(function(vs){
    var v = versiUntuk(vs, periode);
    if (!v) return null;
    return SB.anggaranItem(v.id).then(function(rows){ return { versi: v, rows: rows }; });
  }).catch(function(){ return null; });
}

/* FA "sezaman" untuk satu versi RKK: posisi realisasi terakhir selama versi itu berlaku (dari posisinya sampai
   sebelum versi berikutnya di tahun yang sama). Versi lama TIDAK dibandingkan dengan FA terbaru — FA terbaru sudah
   mengikuti DIPA revisi berikutnya sehingga blokirnya terhitung terlalu besar. Sama dengan fungsi blokir_item. */
export function periodeSezaman(v, versi, periods){
  if (!v) return null;
  var th = v.tahun, ps = (periods || []).map(function(p){ return p.periode || p; }).filter(function(p){ return +String(p).slice(0, 4) === th; }).sort();
  if (!ps.length) return null;
  var berikut = (versi || []).filter(function(x){ return x.tahun === th && x.posisi > v.posisi; }).map(function(x){ return x.posisi; }).sort()[0] || null;
  var sebelumBerikut = ps.filter(function(p){ return !berikut || p < berikut; });
  var dalam = sebelumBerikut.filter(function(p){ return p >= v.posisi; });
  return dalam.length ? dalam[dalam.length - 1] : sebelumBerikut.length ? sebelumBerikut[sebelumBerikut.length - 1] : ps[ps.length - 1];
}
/* baris FA (bentuk sama dengan ALL di main.js) untuk satu posisi; disimpan sementara per posisi */
var CACHE_FA = {};
export function faPosisi(periode){
  if (CACHE_FA[periode]) return CACHE_FA[periode];
  return CACHE_FA[periode] = SB.data(periode).then(function(d){
    return d.items.map(function(a){ return { prog: a[0], keg: String(a[1]), kro: a[2], ro: a[3], komp: String(a[4]), sub: a[5], akun: String(a[6]), sumber: a[7], no: a[8], item: a[9], pagu: a[10], kat: a[16], unit: a[17] }; });
  }).catch(function(e){ delete CACHE_FA[periode]; throw e; });
}

/* KESELARASAN RKK ↔ FA: detail TANPA tanda blokir (*) harus berpagu sama di FA dan RKK. Bila berbeda (atau detail
   hanya ada di salah satu), FA berasal dari versi DIPA lain — mis. revisi sudah disahkan di SAKTI tetapi RKK
   revisinya belum diunggah. Perubahan blokir tidak memengaruhi pemeriksaan ini (hanya mengenai detail bertanda *).
   rkk: baris anggaran {prog,kro,ro,sub,akun,uraian,jumlah,blokir,urutan}; fa: {prog,kro,ro,sub,akun,item,pagu,no}. */
export function selisihRkkFa(rkk, fa){
  var faK = {}, rkK = {}, beda = [];
  (fa || []).forEach(function(r){ if (r.blokir) return; var k = kunciKelompok(r); (faK[k] = faK[k] || []).push(r); });
  (rkk || []).forEach(function(r){ var k = kunciKelompok(r); (rkK[k] = rkK[k] || []).push(r); });
  Object.keys(rkK).concat(Object.keys(faK)).filter(function(k, i, a){ return a.indexOf(k) === i; }).forEach(function(k){
    var rs = (rkK[k] || []).slice().sort(function(a, b){ return a.urutan - b.urutan; });
    var fs = (faK[k] || []).slice().sort(function(a, b){ return a.no < b.no ? -1 : a.no > b.no ? 1 : 0; });
    var pakai = {}, pas = {}, adaBintang = rs.some(function(r){ return r.blokir; });
    /* uraian FA kadang terpotong ("[40 ORG x" tanpa kurung tutup): buang isi kurung sampai akhir teks */
    var nm = function(t){ return String(t || '').replace(/\[[^\]]*(\]|$)/g, '').replace(/\s+/g, ' ').trim().toLowerCase(); };
    var pasang = function(uji){ rs.forEach(function(r, ri){ if (pas[ri] != null) return;
      for (var j = 0; j < fs.length; j++) if (!pakai[j] && uji(r, fs[j])){ pakai[j] = 1; pas[ri] = j; break; } }); };
    var sama = function(r, f){ return nm(f.item) === nm(r.uraian); };
    var awal = function(r, f){ var x = nm(r.uraian), y = nm(f.item); return Math.min(x.length, y.length) >= 10 && (x.indexOf(y) === 0 || y.indexOf(x) === 0); };
    var nilai = function(r, f){ return Math.abs((+f.pagu || 0) - (+r.jumlah || 0)) < 0.5; };
    /* urutan: uraian & nilai sama → uraian terpotong & nilai sama → uraian sama → uraian terpotong → sisa bernilai sama
       (uraian yang hanya beda isi kurung, mis. "Asisten Ahli [8 SKS…]" vs "[3 SKS…]", tidak tertukar) */
    pasang(function(r, f){ return sama(r, f) && nilai(r, f); });
    pasang(function(r, f){ return awal(r, f) && nilai(r, f); });
    pasang(sama); pasang(awal); pasang(nilai);
    rs.forEach(function(r, ri){
      if (r.blokir) return;                                   /* detail berblokir: selisih = blokir, wajar */
      var p = pas[ri] != null ? +fs[pas[ri]].pagu || 0 : null;
      if (p === null ? (+r.jumlah || 0) > 0.5 : Math.abs(p - (+r.jumlah || 0)) > 0.5)
        beda.push({ kode: r.sub + ' · ' + r.akun, uraian: r.uraian, rkk: +r.jumlah || 0, fa: p });
    });
    /* detail FA tanpa pasangan di RKK (baru di DIPA versi FA); di kelompok berblokir bisa pasangan yang terpotong — lewati */
    if (!adaBintang) fs.forEach(function(f, j){ if (!pakai[j] && (+f.pagu || 0) > 0.5) beda.push({ kode: f.sub + ' · ' + f.akun, uraian: f.item, rkk: null, fa: +f.pagu || 0 }); });
  });
  return { jumlah: beda.length, contoh: beda.slice(0, 8) };
}

/* blokir dari angka TETAP (versi RKK sudah ditetapkan Admin Utama): bentuk keluaran sama dengan hitungBlokir.
   tetap: { anggaran_id: nilai }. Tidak lagi bergantung pada FA, sehingga unggahan FA berikutnya tidak mengubahnya. */
export function blokirDariTetap(rkk, tetap){
  var kelompok = {}, item = {}, total = 0;
  (rkk || []).forEach(function(r){
    var n = tetap[r.id] || 0; if (!n) return;
    var k = kunciKelompok(r); item[r.urutan] = n; total += n;
    if (!kelompok[k]) kelompok[k] = { nilai: 0, contoh: r, rkk: 0, fa: 0 };
    kelompok[k].nilai += n;
  });
  return { kelompok: kelompok, item: item, total: total, tetap: true };
}
/* hitung blokir untuk satu versi RKK: angka tetap bila ditetapkan, selain itu RKK − FA */
export function blokirVersi(versiId, rkk, fa){
  return SB.penetapanBlokir().then(function(pen){
    if (!pen[versiId]) return hitungBlokir(rkk, fa);
    return SB.blokirTetap(versiId).then(function(t){ var h = blokirDariTetap(rkk, t); h.penetapan = pen[versiId]; return h; });
  }).catch(function(){ return hitungBlokir(rkk, fa); });
}

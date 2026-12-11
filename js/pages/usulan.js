/* js/pages/usulan.js — Usulan Revisi Anggaran (Monev Anggaran tahap 5–7)
   Daftar usulan, editor (pemeriksaan langsung di browser), detail + tindakan per peran,
   Matriks Usulan Revisi (PDF/Excel) dan pencocokan dengan RKK baru setelah diinput ke SAKTI.
   Aturan yang sama diperiksa ulang di database saat disimpan/diajukan/disetujui. */
import { $, esc, rp, tgl, labelVersi, toast, tanya, errMsg } from '../utils.js?v=202612111126';
import { S, DB, ALL, BOOT, FAK_ORDER, sess, isSuperAdmin, punya, punyaSalah, bolehUnitUsulan, TAHAP_DISPO, namaTahap, labelStatus, antreanSaya, bolehVerifikasi, taTutup, isPengelola } from '../state.js?v=202612111126';
import { htmlProgres, htmlAntrean, periodeAktif } from './pantau.js?v=202612111126';
import { card, openModal, closeModal } from '../ui-components.js?v=202612111126';
import { SB } from '../api.js?v=202612111126';
import { refresh, keepScroll, daftarSub } from '../nav.js?v=202612111126';
import { kunciItem } from './anggaran.js?v=202612111126';
import { muatPdfLib } from './laporan.js?v=202612111126';
import { muatNotifUsulan, tandaiUsulanDilihat } from '../berita.js?v=202612111126';

/* dipakai di dua menu: Monev Anggaran → Usulan Revisi (pengusul) dan Admin → Kelola Usulan Revisi (Admin perencanaan) */
export var HAL_USULAN = ['anggaran-usulan', 'kelola-usulan'];
function modeKelola(){ return S.page === 'kelola-usulan'; }
/* menu Pemeriksaan Revisi: semua peran selain fakultas/unit (pimpinan, Ketua Tim, operator, Admin Utama) */
function bisaKelola(){ return sess().role !== 'UNIT'; }
/* bebas periode revisi: Admin Utama & pemegang hak usulan (sama dengan fn_jaga_periode_usulan) */
function bebasPeriode(){ return isPengelola() || (sess().role !== 'UNIT' && punya('usulan')); }
var FL = { status: 'diajukan', unit: '', telaah: false };
/* dari lonceng / Monitoring: buka langsung detail usulan di menu yang sesuai peran */
document.addEventListener('buka-usulan', function(e){
  U.tab = 'pengajuan'; U.view = 'detail'; U.id = e.detail; U.detail = null; U.err = null;
  S.page = bisaKelola() ? 'kelola-usulan' : 'anggaran-usulan'; S.open = {};
  refresh(); window.scrollTo(0, 0);
});
/* dasbor Pemeriksaan Revisi */
var KT = { tab: 'progres', saring: '', data: null, alur: null, aturan: null, memuat: false, err: null, urut: [] };
var U = { form: {}, jenis: {}, kurang: {}, templat: undefined, semua: false, tab: 'histori', list: null, view: 'daftar', id: null, draft: null, detail: null, basis: null, kelompok: '', memuat: false, err: null };
/* riwayat browser: daftar ↔ detail ↔ isian usulan ikut tercatat, tombol back kembali ke tampilan sebelumnya */
daftarSub(['anggaran-usulan', 'kelola-usulan'], { ambil: function(){ return { tab: U.tab, view: U.view, id: U.id, kt: KT.tab }; }, pasang: function(x){ if (U.tab === x.tab && U.view === x.view && U.id === x.id && KT.tab === x.kt) return; U.tab = x.tab; U.view = x.view; U.id = x.id; if (x.kt) KT.tab = x.kt; U.detail = null; U.err = null; }, sejajar: function(a, b){ return !!a && !!b && a.view === b.view; } });
var ST = {
  draf: ['st-draf', 'Draf'], diajukan: ['st-info', 'Diajukan'], dikembalikan: ['st-warn', 'Dikembalikan'], disetujui: ['st-good', 'Disetujui'],
  ditolak: ['st-crit', 'Ditolak'], diinput_sakti: ['st-info', 'Diinput SAKTI'], selesai: ['st-good', 'Selesai']
};
function pillSt(s){ var x = ST[s] || ['', s]; return '<span class="pill ' + x[0] + '"><i></i>' + x[1] + '</span>'; }
/* status dengan tahap alur (di meja pimpinan / diperiksa / terverifikasi) */
function pillU(u){
  if (u.gabungan){ var g = { draf: ['st-info', 'Disusun'], dikembalikan: ['st-warn', 'Dibuka kembali'], disetujui: ['st-good', 'Dikunci'] }[u.status]; if (g) return '<span class="pill ' + g[0] + '"><i></i>' + g[1] + '</span>'; }
  var l = labelStatus(u); return l ? '<span class="pill ' + (u.tahap === 'VERIF' ? 'st-good' : 'st-info') + '"><i></i>' + esc(l) + '</span>' : pillSt(u.status); }
function bolehBuat(){ return !taTutup() && (sess().role === 'UNIT' || punya('usulan')); }
function tanda(n){ return (n > 0 ? '+' : n < 0 ? '−' : '') + rp(Math.abs(n)); }
function vol(v){ return v == null ? '' : Number(v).toLocaleString('id-ID', { maximumFractionDigits: 2 }); }
function kunciKel(r){ return [r.prog, r.kro, r.ro, r.sub, r.akun].join('|'); }
function sumberNama(s){ return s === 'PNP' ? 'PNBP' : (s || '?'); }

/* ---------- data ---------- */
function muatDaftar(){
  if (U.memuat) return; U.memuat = true; U.err = null;
  SB.usulanDaftar().then(function(l){ U.list = l; U.memuat = false; if (HAL_USULAN.indexOf(S.page) >= 0) refresh(); })
    .catch(function(e){ U.memuat = false; U.err = errMsg(e); if (HAL_USULAN.indexOf(S.page) >= 0) refresh(); });
}
/* RKK basis: versi terbaru di tahun anggaran berjalan (atau versi basis usulan yang sedang dibuka) */
function muatBasis(versiId){
  if (U.memuat) return; U.memuat = true; U.err = null;
  SB.anggaranVersi().then(function(vs){
    if (!vs.length) throw new Error('Belum ada RKK. Admin perencanaan perlu mengunggah RKK lebih dulu.');
    var v = versiId ? vs.filter(function(x){ return x.id === versiId; })[0] : null;
    if (!v){ var th = DB && DB.periode ? +DB.periode.slice(0, 4) : vs[vs.length - 1].tahun; var sama = vs.filter(function(x){ return x.tahun === th; }); v = (sama.length ? sama : vs)[(sama.length ? sama : vs).length - 1]; }
    return SB.anggaranItem(v.id).then(function(rows){ U.basis = { versi: v, rows: rows, semua: vs }; });
  }).then(function(){ U.memuat = false; if (HAL_USULAN.indexOf(S.page) >= 0) refresh(); })
    .catch(function(e){ U.memuat = false; U.err = errMsg(e); if (HAL_USULAN.indexOf(S.page) >= 0) refresh(); });
}
function muatDetail(id){
  if (U.memuat) return; U.memuat = true; U.err = null;
  SB.usulanDetail(id).then(function(d){ U.detail = d; U.memuat = false; if (HAL_USULAN.indexOf(S.page) >= 0) refresh(); })
    .catch(function(e){ U.memuat = false; U.err = errMsg(e); if (HAL_USULAN.indexOf(S.page) >= 0) refresh(); });
}
function ke(view, id){ U.view = view; U.id = id || null; U.detail = null; U.err = null; if (view === 'daftar') U.list = null; refresh(); window.scrollTo(0, 0); }

/* ---------- baris usulan: nilai semula & menjadi (rumus sama dengan fungsi database) ---------- */
function nilaiBaris(b){
  var a = b.a || {}, s = b.aksi === 'tambah' ? 0 : a.jumlah, m;
  var mv = b.m_volume === '' || b.m_volume == null ? null : +b.m_volume, mh = b.m_harga === '' || b.m_harga == null ? null : +b.m_harga;
  if (b.aksi === 'hapus') m = 0;
  else if (b.aksi === 'ubah' && mv === a.volume && mh === a.harga) m = a.jumlah;
  else m = mv == null || mh == null ? null : Math.round(mv * mh);
  return { s: s, m: m, d: m == null ? null : m - s };
}
/* pemeriksaan di browser (cerminan periksa_usulan di database) */
function periksa(baris, basisRows){
  var tolak = [], telaah = [], peran = sess().role, delta = 0, perSd = {}, kat = {}, unit = {}, kosong = false;
  if (!baris.length) tolak.push('Usulan belum berisi perubahan.');
  baris.forEach(function(b){
    var n = nilaiBaris(b), a = b.a || {};
    if (n.m == null){ kosong = true; return; }
    delta += n.d; perSd[a.sumber] = (perSd[a.sumber] || 0) + n.d;
    var k = /^53/.test(a.akun) ? '53' : /^524/.test(a.akun) ? '524' : /^52/.test(a.akun) ? '52' : 'lain';
    kat[k] = kat[k] || { n: 0, t: 0 }; if (n.d > 0) kat[k].n += n.d; else kat[k].t += n.d;
    unit[(a.kategori || '') + '|' + (a.unit || '')] = 1;
    if (peran === 'UNIT' && /^51/.test(a.akun) && tolak.indexOf('a51') < 0) tolak.push('a51');
    if (a.blokir && b.aksi !== 'tambah' && (b.aksi === 'hapus' || n.d !== 0) && tolak.indexOf('blk') < 0) tolak.push('blk');
  });
  tolak = tolak.map(function(t){ return t === 'a51' ? 'Akun 51 (Belanja Pegawai) dikunci untuk fakultas/unit.' : t === 'blk' ? 'Item yang diblokir tidak dapat diubah atau dihapus sebelum blokirnya dibuka.' : t; });
  if (kosong) tolak.push('Lengkapi volume dan harga satuan pada setiap baris.');
  if (delta !== 0) tolak.push('Usulan tidak seimbang: selisih Rp ' + tanda(delta) + '. Pagu yang dikurangi harus sama dengan yang ditambahkan.');
  if (Object.keys(perSd).some(function(s){ return perSd[s] !== 0; })) tolak.push('Pergeseran antar sumber dana (RM ↔ PNBP) tidak diperbolehkan.');
  if (Object.keys(unit).length > 1 && !punya('satker')) tolak.push('Pergeseran antar fakultas/unit hanya dapat dilakukan Admin perencanaan.');
  /* pagu kelompok tidak boleh di bawah realisasi (data realisasi tahun yang sama yang sedang dimuat) */
  if (U.basis && DB && DB.periode && +DB.periode.slice(0, 4) === U.basis.versi.tahun){
    var dK = {}, pK = {}, sdK = {};
    baris.forEach(function(b){ var n = nilaiBaris(b); if (n.d != null) dK[kunciKel(b.a)] = (dK[kunciKel(b.a)] || 0) + n.d; });
    basisRows.forEach(function(r){ var k = kunciKel(r); if (dK[k] != null) pK[k] = (pK[k] || 0) + r.jumlah; });
    ALL.forEach(function(r){ if (r.blokir) return; var k = kunciKel(r); if (dK[k] != null) sdK[k] = (sdK[k] || 0) + r.sd; });
    Object.keys(dK).forEach(function(k){ if (dK[k] < 0 && (pK[k] || 0) + dK[k] < (sdK[k] || 0)){ var p = k.split('|'); tolak.push('Pagu sub komponen ' + p[3] + ' akun ' + p[4] + ' menjadi Rp ' + rp((pK[k] || 0) + dK[k]) + ', di bawah realisasinya Rp ' + rp(sdK[k]) + '.'); } });
  }
  var g = function(k, f){ return kat[k] ? kat[k][f] : 0; };
  if (g('53', 'n') > 0 && (g('52', 't') < 0 || g('524', 't') < 0)) telaah.push('Pergeseran dari belanja barang (52) ke belanja modal (53).');
  if (g('53', 't') < 0 && (g('52', 'n') > 0 || g('524', 'n') > 0)) telaah.push('Pergeseran dari belanja modal (53) ke belanja barang (52).');
  if (g('524', 'n') > 0 && g('52', 't') < 0) telaah.push('Pergeseran dari akun 52 lainnya ke perjalanan dinas (524).');
  return { tolak: tolak, telaah: telaah, delta: delta, perSd: perSd };
}
function kotakPeriksa(h, u){
  if (!h) return '';
  var t = h.tolak || [], l = h.telaah || [], b = h.dibatasi || [], izin = u && u.izin_dibatasi;
  var li = function(a){ return '<ul class="us-list">' + a.map(function(x){ return '<li>' + esc(x) + '</li>'; }).join('') + '</ul>'; };
  var waktu = h.diperiksa ? ' <span class="note">· diperiksa ' + esc(String(h.diperiksa).slice(0, 16).replace('T', ' ')) + '</span>' : '';
  if (!t.length && !l.length && !b.length) return '<div class="status-box s-ok"><div><b>✔ Valid</b> — memenuhi semua aturan revisi.' + waktu + '</div></div>';
  return (t.length ? '<div class="status-box s-err"><div><b>✖ Tidak valid (' + t.length + ')</b>' + waktu + li(t) + '</div></div>' : (!b.length || izin ? '<div class="status-box s-ok"><div><b>✔ Valid</b>' + waktu + '</div></div>' : '')) +
    (b.length ? (izin ? '<div class="status-box s-ok"><div><b>✔ Pergeseran dibatasi — diizinkan Ketua Tim</b>' + li(b) + '<span class="note">' + esc((izin.email || '') + ' · ' + String(izin.waktu || '').slice(0, 16).replace('T', ' ')) + '</span><br>Dasar izin: ' + esc(izin.dasar || '') + '</div></div>'
                     : '<div class="status-box us-telaah"><div><b>⚠ Dibatasi — perlu izin Ketua Tim (' + b.length + ')</b>' + li(b) + '<span class="note">Usulan tetap dapat dikirim; jelaskan alasannya pada Keterangan / alasan revisi. Ketua Tim memutuskan izin saat menelaah surat.</span></div></div>') : '') +
    (l.length ? '<div class="status-box us-telaah"><div><b>Perlu telaah:</b>' + li(l) + '</div></div>' : '');
}

/* ================= halaman ================= */
export function renderUsulan(){
  /* menu unit: dua tab ala SAKTI — Status Histori (bentuk usulan) & Pengajuan Revisi (daftar/detail usulan) */
  if (!modeKelola()){
    var tabs = '<div class="seg-row noprint"><div class="seg" role="group" aria-label="Tahapan usulan revisi">' +
      '<button type="button" data-us-tab="histori" aria-pressed="' + (U.tab === 'histori') + '">Status Histori</button>' +
      '<button type="button" data-us-tab="pengajuan" aria-pressed="' + (U.tab !== 'histori') + '">Pengajuan Revisi</button></div></div>';
    if (U.tab === 'histori') return tabs + renderHistori();
    return tabs + renderPengajuan();
  }
  return renderPengajuan();
}
function renderPengajuan(){
  /* tab Pengajuan Revisi (unit): langsung buka usulan yang sedang disusun bila hanya ada satu */
  if (!modeKelola() && U.view === 'daftar' && !U.semua && !U.err){
    if (!U.list){ muatDaftar(); return '<div class="loading">Memuat pengajuan revisi…</div>'; }
    var aktif = U.list.filter(function(u){ return u.histori && AKTIF.indexOf(u.status) >= 0; });
    /* lebih dari satu (Admin Utama / cakupan beberapa unit): buka usulan unit yang dipilih di Status Histori */
    if (aktif.length > 1 && HS.unit) aktif = aktif.filter(function(u){ return kunciUnit(u.kategori, u.unit) === HS.unit; });
    if (aktif.length === 1){ U.view = 'detail'; U.id = aktif[0].id; U.detail = null; }
  }
  if (U.err) return '<div class="glass card"><h2>Usulan revisi</h2><p class="note">' + esc(U.err) + '</p><div class="tools"><button class="btn" type="button" data-us-ke="daftar">Kembali ke daftar</button></div></div>' + ikat();
  if (U.view === 'edit') return renderEdit();
  if (U.view === 'detail') return renderDetail();
  if (modeKelola()) return renderPantau();
  return renderDaftar();
}
function ikat(){ setTimeout(bind, 0); return ''; }

/* ================= dasbor Pemeriksaan Revisi (Admin) ================= */
function muatPantau(){
  if (KT.memuat) return; KT.memuat = true; KT.err = null;
  Promise.all([SB.usulanDaftar(), SB.anggaranVersi(), SB.paguUnitVersi(), SB.alurDisposisi().catch(function(){ return null; }), SB.periodeRevisi().catch(function(){ return []; })]).then(function(r){
    U.list = r[0]; KT.data = { versi: r[1], pagu: r[2] }; KT.alur = r[3]; PR.list = r[4]; KT.memuat = false; if (S.page === 'kelola-usulan') refresh();
  }).catch(function(e){ KT.memuat = false; KT.err = errMsg(e); if (S.page === 'kelola-usulan') refresh(); });
}
function urutUnit(a, b){ var ia = FAK_ORDER.indexOf(a.unit), ib = FAK_ORDER.indexOf(b.unit); if (ia >= 0 && ib >= 0) return ia - ib; if (ia >= 0) return -1; if (ib >= 0) return 1; return a.nama < b.nama ? -1 : 1; }
/* putaran revisi = usulan yang dibentuk dari DIPA terakhir; semua fakultas selalu tampil */
function dataProgres(){
  var v = versiTerakhir(KT.data.versi); if (!v) return null;
  var units = [], m = {}, us = {};
  KT.data.pagu.forEach(function(p){ if (p.versi_id !== v.id || p.kategori !== 'Fakultas') return; var k = kunciUnit(p.kategori, p.unit); if (!m[k]){ m[k] = 1; units.push({ k: k, kat: p.kategori, unit: p.unit || '', nama: p.unit || p.kategori }); } });
  U.list.filter(function(u){ return u.histori && !u.gabungan && u.versi_id === v.id; }).forEach(function(u){
    var k = kunciUnit(u.kategori, u.unit); if (!us[k] || us[k].id < u.id) us[k] = u;
    if (!m[k]){ m[k] = 1; units.push({ k: k, kat: u.kategori || '', unit: u.unit || '', nama: namaUnit(u) }); } });
  units.sort(urutUnit);
  var gab = U.list.filter(function(u){ return u.gabungan && u.versi_id === v.id; }).sort(function(a, b){ return b.id - a.id; })[0] || null;
  return { v: v, units: units, usulan: us, per: periodeAktif(KT.alur ? KT.alur.triwulan : false, PR.list), antre: antreanSaya(U.list).length, gab: gab, sa: isPengelola() };
}
function ketAntrean(){
  var s = sess();
  if (s.jabatan) return 'Usulan yang menunggu disposisi Anda sebagai ' + namaTahap(s.jabatan) + '. Buka usulan, baca surat dan drafnya, lalu centang Setuju/teruskan atau Kembalikan dengan catatan.';
  if (isPengelola()) return 'Usulan yang sudah melewati disposisi pimpinan & Ketua Tim: periksa rincian, lalu Setujui atau Un-approve. Usulan yang sudah diverifikasi operator ditandai Terverifikasi.';
  if (punya('periksa')) return 'Usulan fakultas dalam cakupan Anda yang menunggu verifikasi (izin pemeriksaan dari Super admin).';
  return '';
}
function renderPantau(){
  if (KT.err) return '<div class="glass card"><h2>Pemeriksaan revisi</h2><p class="note">' + esc(KT.err) + '</p></div>';
  if (!KT.data || !U.list){ muatPantau(); return '<div class="loading">Memuat progres revisi…</div>'; }
  var antre = antreanSaya(U.list), atur = isPengelola() || punya('periode');
  if (KT.tab === 'atur' && !atur) KT.tab = 'progres';
  var tabs = [['progres', 'Progres fakultas'], ['antrean', 'Antrean saya' + (antre.length ? ' (' + antre.length + ')' : '')], ['semua', 'Semua usulan']];
  if (atur) tabs.push(['atur', 'Pengaturan']);
  var bar = '<div class="seg-row noprint"><div class="seg" role="group" aria-label="Pemeriksaan revisi">' + tabs.map(function(t){ return '<button type="button" data-pt-tab="' + t[0] + '" aria-pressed="' + (KT.tab === t[0]) + '">' + esc(t[1]) + '</button>'; }).join('') + '</div></div>';
  if (KT.tab === 'semua') return bar + renderDaftar();
  if (KT.tab === 'atur') return bar + '<div class="page-sec grid">' + kartuPeriode() + '<p class="note">Alur disposisi, aturan revisi, dan templat surat diatur Super admin di Konsol.</p></div>' + ikat();
  if (KT.tab === 'antrean'){
    KT.urut = antre.map(function(u){ return u.id; });
    var ket = ketAntrean();
    return bar + '<div class="page-sec grid">' + card('pt-antre', 'Antrean saya', ket || 'Akun Anda memantau progres revisi. Pemeriksaan oleh operator anggaran memerlukan izin Super admin (hak Periksa di Kelola Pengguna).',
      htmlAntrean(antre, ket ? '' : 'Tidak ada tindakan untuk akun Anda.'), '') + '</div>' + ikat();
  }
  var d = dataProgres();
  if (!d) return bar + '<div class="page-sec grid">' + card('pt-progres', 'Progres revisi fakultas', '', '<div class="empty">Belum ada RKK.</div>', '') + '</div>' + ikat();
  return bar + '<div class="page-sec grid">' + card('pt-progres', 'Progres revisi fakultas', 'Usulan revisi dari ' + esc(labelVersi(d.v)) + ' — setiap fakultas dipantau sampai disetujui Admin Utama. Alur: Draf → Disposisi pimpinan → Ketua Tim → Pemeriksaan → Disetujui → SAKTI.',
    htmlProgres(d, KT.saring), '<button class="btn" type="button" data-pt-muat>Muat ulang</button>') + '</div>' + ikat();
}
/* ---------- pengaturan: jenjang disposisi & aturan revisi (Admin Utama) ---------- */
function kartuAlur(){
  var a = KT.alur; if (!a) return '';
  var atur = String(a.atur || '').split(','), pj = a.pejabat || {};
  var isi = '<p class="note">Centang jenjang yang ikut disposisi (urutan tetap: Rektor → Wakil Rektor II → Kepala Biro → Ketua Tim). Jenjang tanpa pejabat aktif otomatis dilewati. Jabatan pejabat diatur di Kelola Pengguna.</p><div class="pt-alur">' +
    TAHAP_DISPO.map(function(j){ var n = pj[j] || 0;
      return '<label class="chk"><input type="checkbox" data-pt-alur="' + j + '"' + (atur.indexOf(j) >= 0 ? ' checked' : '') + '><span><b>' + esc(namaTahap(j)) + '</b> <span class="note">' + (n ? n + ' pejabat aktif' : 'belum ada pejabat — dilewati') + '</span></span></label>'; }).join('') + '</div>' +
    '<p class="note">Berlaku sekarang: <b>' + esc((a.aktif || []).map(namaTahap).concat(['Persetujuan Admin Utama']).join(' → ')) + '</b></p>' +
    '<div class="tools" style="margin-top:10px"><button class="btn primary" type="button" data-pt-simpan-alur>Simpan pengaturan alur</button></div>';
  return card('pt-alur', 'Alur disposisi', '', isi, '');
}
function kartuAturan(){
  if (!KT.aturan){ SB.aturanRevisi().then(function(l){ KT.aturan = l; if (S.page === 'kelola-usulan' || S.page === 'konsol-revisi') keepScroll(); }).catch(function(){ KT.aturan = []; }); return card('pt-aturan', 'Aturan revisi fakultas/unit', '', '<div class="loading">Memuat aturan…</div>', ''); }
  var TK = { bebas: ['st-good', 'Bebas'], dibatasi: ['st-warn', 'Dibatasi'], dilarang: ['st-crit', 'Dilarang'] };
  var isi = '<div class="tbl"><table><thead><tr><th>Aturan</th><th>Tingkat</th></tr></thead><tbody>' + KT.aturan.map(function(a){
    return '<tr><td>' + esc(a.nama) + '</td><td>' + (a.ubah ? '<select data-pt-aturan="' + esc(a.kode) + '" aria-label="Tingkat aturan">' + ['bebas', 'dibatasi', 'dilarang'].map(function(t){ return '<option value="' + t + '"' + (t === a.tingkat ? ' selected' : '') + '>' + TK[t][1] + '</option>'; }).join('') + '</select>'
      : '<span class="pill ' + TK[a.tingkat][0] + '"><i></i>' + TK[a.tingkat][1] + ' (tetap)</span>') + '</td></tr>'; }).join('') + '</tbody></table></div>' +
    '<p class="note"><b>Bebas</b>: valid. <b>Dibatasi</b>: fakultas tetap dapat mengirim dengan alasan; Ketua Tim mencentang izin saat menelaah, atau mengembalikan. <b>Dilarang</b>: usulan tidak dapat dikirim. Aturan yang berlaku disimpan bersama usulan saat dikirim.</p>';
  return card('pt-aturan', 'Aturan revisi fakultas/unit', '', isi, '');
}

/* ---------- daftar ---------- */
function renderDaftar(){
  if (!U.list){ muatDaftar(); return '<div class="loading">Memuat usulan revisi…</div>'; }
  var daftar = U.list, saring = '';
  if (modeKelola()){
    var unitList = []; U.list.forEach(function(u){ var n = namaUnit(u); if (unitList.indexOf(n) < 0) unitList.push(n); }); unitList.sort();
    daftar = U.list.filter(function(u){ var n = namaUnit(u);
      return (!FL.status || u.status === FL.status) && (!FL.unit || n === FL.unit) && (!FL.telaah || u.perlu_telaah); });
    saring = '<div class="form noprint us-saring"><label class="f" for="usFlSt">Status<select id="usFlSt"><option value="">Semua status (' + U.list.length + ')</option>' +
      Object.keys(ST).map(function(k){ var n = U.list.filter(function(u){ return u.status === k; }).length; return '<option value="' + k + '"' + (k === FL.status ? ' selected' : '') + '>' + ST[k][1] + (k === 'diajukan' ? ' — menunggu persetujuan' : '') + ' (' + n + ')</option>'; }).join('') + '</select></label>' +
      '<label class="f" for="usFlUnit">Unit<select id="usFlUnit"><option value="">Semua unit</option>' + unitList.map(function(n){ return '<option' + (n === FL.unit ? ' selected' : '') + '>' + esc(n) + '</option>'; }).join('') + '</select></label>' +
      '<label class="chk" style="align-self:end;padding-bottom:8px"><input type="checkbox" id="usFlTelaah"' + (FL.telaah ? ' checked' : '') + '><span>Hanya yang perlu telaah</span></label></div>';
  }
  var isi = !daftar.length ? (modeKelola() && U.list.length ? '<div class="empty">Tidak ada usulan untuk saringan ini.</div>' : '<div class="empty">Belum ada usulan revisi.' + (!modeKelola() ? ' Bentuk usulan lewat tab <b>Status Histori</b>.' : bolehBuat() ? ' Klik <b>Buat usulan</b> untuk memulai.' : '') + '</div>') :
    '<div class="tbl"><table><thead><tr><th>No</th><th>Judul</th><th>Unit</th><th>Status</th><th>Diperbarui</th><th></th></tr></thead><tbody>' +
    daftar.map(function(u){ return '<tr><td class="code">' + u.id + '</td><td><b>' + esc(u.judul) + '</b>' + (u.perlu_telaah ? ' <span class="pill st-warn ag-bl"><i></i>Perlu telaah</span>' : '') + (u.no_revisi ? '<br><span class="note">No. Revisi ' + esc(u.no_revisi) + '</span>' : '') + '</td>' +
      '<td>' + esc(namaUnit(u)) + '</td><td>' + pillU(u) + '</td><td>' + esc(String(u.diubah_pada || '').slice(0, 16).replace('T', ' ')) + '<br><span class="note">' + esc(u.dibuat_email) + '</span></td>' +
      '<td><button class="btn" type="button" data-us-buka="' + u.id + '">Buka</button></td></tr>'; }).join('') + '</tbody></table></div>';
  var adaAktif = !modeKelola() && U.list.some(function(u){ return u.histori && AKTIF.indexOf(u.status) >= 0; });
  var pesanUnit = modeKelola() || adaAktif ? '' : '<div class="status-box us-telaah">Belum ada usulan revisi yang sedang disusun. Bentuk usulan lewat tab <b>Status Histori</b>, ubah rinciannya di <b>Belanja Redesain</b>, lalu kirim dari tab ini.</div>';
  return '<div class="page-sec grid">' + card('us-daftar', modeKelola() ? 'Semua usulan revisi' : 'Riwayat usulan revisi',
    (modeKelola() ? 'Seluruh usulan revisi dari fakultas/unit beserta statusnya.' : 'Usulan perubahan anggaran unit Anda: disposisi pimpinan, diperiksa, lalu disetujui Admin Utama sebelum diinput ke SAKTI.'),
    pesanUnit + saring + isi, modeKelola() && bolehBuat() ? '<button class="btn primary" type="button" data-us-baru>Buat usulan</button>' : '') + '</div>' + ikat();
}

/* ---------- editor ---------- */
function mulaiDraft(d){
  /* dari detail usulan (ubah) atau kosong (baru); baris disambungkan ke item RKK basis */
  var byId = {}; U.basis.rows.forEach(function(r){ byId[r.id] = r; });
  U.draft = { id: d ? d.u.id : null, judul: d ? d.u.judul : '', alasan: d ? d.u.alasan : '', baris: [] };
  if (d) d.baris.forEach(function(b){
    var a = b.aksi === 'tambah' ? (U.basis.rows.filter(function(r){ return kunciKel(r) === kunciKel(b); })[0] || b) : (byId[b.anggaran_id] || b);
    U.draft.baris.push({ aksi: b.aksi, anggaran_id: b.anggaran_id, a: a, uraian: b.uraian, judul: b.judul, m_volume: b.m_volume, m_satuan: b.m_satuan, m_harga: b.m_harga });
  });
}
function renderEdit(){
  var basisId = U.detail ? U.detail.u.versi_id : null;
  if (!U.basis || !U.basis.versi || (basisId && U.basis.versi.id !== basisId)){ muatBasis(basisId); return '<div class="loading">Memuat RKK basis…</div>'; }
  if (U.id && !U.detail){ muatDetail(U.id); return '<div class="loading">Memuat usulan…</div>'; }
  if (!U.draft || U.draft.id !== U.id) mulaiDraft(U.detail);
  var D = U.draft, rows = U.basis.rows;
  /* daftar kelompok (sub komponen + akun) yang terlihat oleh pengguna (RLS) */
  var kel = {}, urut = [];
  rows.forEach(function(r){ var k = kunciKel(r); if (!kel[k]){ kel[k] = { r: r, n: 0, j: 0 }; urut.push(k); } kel[k].n++; kel[k].j += r.jumlah; });
  urut.sort(function(a, b){ var x = kel[a].r, y = kel[b].r; return ((x.unit || '') + x.sub + x.akun) < ((y.unit || '') + y.sub + y.akun) ? -1 : 1; });
  if (!U.kelompok || !kel[U.kelompok]) U.kelompok = urut[0] || '';
  var pilihKel = '<label class="f" for="usKel">Kelompok anggaran (sub komponen · akun)<select id="usKel">' + urut.map(function(k){ var r = kel[k].r, p = String(r.sub).split('.');
    return '<option value="' + esc(k) + '"' + (k === U.kelompok ? ' selected' : '') + '>' + esc((r.unit || '') + ' · ' + p[p.length - 1] + ' ' + (r.sub_n || '') + ' · ' + r.akun + ' ' + (r.akun_n || '') + ' (' + sumberNama(r.sumber) + ') — Rp ' + rp(kel[k].j)) + '</option>'; }).join('') + '</select></label>';
  var dipakai = {}; D.baris.forEach(function(b){ if (b.anggaran_id) dipakai[b.anggaran_id] = 1; });
  var itemKel = rows.filter(function(r){ return kunciKel(r) === U.kelompok; });
  var tabelItem = '<div class="tbl"><table><thead><tr><th>Uraian</th><th class="n">Volume</th><th>Satuan</th><th class="n">Harga satuan</th><th class="n">Jumlah</th><th></th></tr></thead><tbody>' +
    itemKel.map(function(r){ var kunci = r.blokir ? '<span class="pill st-warn ag-bl" title="Diblokir: tidak dapat diubah"><i></i>Blokir</span>' : dipakai[r.id] ? '<span class="note">sudah di usulan</span>' :
      '<button class="btn" type="button" data-us-ubah="' + r.id + '">Ubah</button> <button class="btn" type="button" data-us-hapus-item="' + r.id + '">Hapus</button>';
      return '<tr><td>' + esc(r.uraian) + (r.judul ? '<br><span class="note">' + esc(r.judul) + '</span>' : '') + '</td><td class="n">' + vol(r.volume) + '</td><td>' + esc(r.satuan) + '</td><td class="n">' + (r.harga == null ? '' : rp(r.harga)) + '</td><td class="n">' + rp(r.jumlah) + '</td><td class="row-actions">' + kunci + '</td></tr>'; }).join('') +
    '</tbody></table></div><div class="tools" style="margin-top:8px"><button class="btn" type="button" data-us-tambah>+ Tambah item baru di kelompok ini</button></div>';
  /* daftar perubahan yang bisa diisi */
  var inp = function(i, f, v, ph, w){ return '<input type="text" inputmode="decimal" class="us-in" style="width:' + (w || 90) + 'px" data-us-i="' + i + '" data-us-f="' + f + '" value="' + esc(v == null ? '' : v) + '" placeholder="' + ph + '">'; };
  var perubahan = !D.baris.length ? '<p class="note">Belum ada perubahan. Pilih kelompok di atas, lalu klik <b>Ubah</b>, <b>Hapus</b>, atau <b>Tambah item baru</b>.</p>' :
    '<div class="tbl"><table><thead><tr><th>Aksi</th><th>Kelompok · Uraian</th><th class="n">Semula</th><th>Menjadi (volume · satuan · harga satuan)</th><th class="n">Jumlah menjadi</th><th class="n">Selisih</th><th></th></tr></thead><tbody>' +
    D.baris.map(function(b, i){ var a = b.a || {}, n = nilaiBaris(b), p = String(a.sub || '').split('.');
      var menjadi = b.aksi === 'hapus' ? '<span class="note">dihapus</span>' : inp(i, 'm_volume', b.m_volume, 'volume', 80) + ' ' + inp(i, 'm_satuan', b.m_satuan, 'satuan', 80) + ' × ' + inp(i, 'm_harga', b.m_harga, 'harga', 120);
      return '<tr><td>' + (b.aksi === 'ubah' ? 'Ubah' : b.aksi === 'hapus' ? 'Hapus' : 'Tambah') + '</td>' +
        '<td><span class="note">' + esc((a.unit || '') + ' · ' + p[p.length - 1] + ' · ' + a.akun + ' ' + sumberNama(a.sumber)) + '</span><br>' +
          (b.aksi === 'tambah' ? inp(i, 'uraian', b.uraian, 'uraian item baru', 260) : esc(a.uraian)) + '</td>' +
        '<td class="n">' + (b.aksi === 'tambah' ? '—' : vol(a.volume) + ' ' + esc(a.satuan) + ' × ' + rp(a.harga) + '<br><b>' + rp(a.jumlah) + '</b>') + '</td>' +
        '<td>' + menjadi + '</td><td class="n"><b>' + (n.m == null ? '—' : rp(n.m)) + '</b></td><td class="n' + (n.d < 0 ? ' neg' : '') + '">' + (n.d == null ? '' : tanda(n.d)) + '</td>' +
        '<td><button class="icon" type="button" data-us-buang="' + i + '" aria-label="Buang baris">✕</button></td></tr>'; }).join('') +
    '</tbody></table></div>';
  var h = periksa(D.baris, rows);
  var ringkas = '<div class="us-ring"><span>Selisih total: <b class="' + (h.delta ? 'neg' : '') + '">' + tanda(h.delta) + '</b></span>' +
    Object.keys(h.perSd).map(function(s){ return '<span>' + sumberNama(s) + ': <b>' + tanda(h.perSd[s]) + '</b></span>'; }).join('') + '</div>';
  return '<div class="page-sec grid">' +
    card('us-edit', D.id ? 'Ubah usulan revisi #' + D.id : 'Buat usulan revisi', 'Basis: RKK posisi ' + tgl(U.basis.versi.posisi) + ' · TA ' + U.basis.versi.tahun + '. Nilai semula selalu diambil dari RKK ini.',
      '<div class="form"><label class="f" for="usJudul">Judul usulan<input type="text" id="usJudul" maxlength="200" value="' + esc(D.judul) + '" placeholder="mis. Pergeseran belanja perjalanan dinas ke belanja bahan FTIK"></label></div>' +
      '<label class="f" for="usAlasan" style="margin-top:10px">Alasan / dasar usulan<textarea id="usAlasan" rows="3" maxlength="5000">' + esc(D.alasan) + '</textarea></label>',
      '<button class="btn" type="button" data-us-ke="daftar">‹ Daftar usulan</button>') +
    card('us-pilih', 'Pilih item dari RKK', 'Hanya anggaran dalam cakupan Anda yang tampil. Item yang diblokir tidak dapat diubah.', '<div class="form">' + pilihKel + '</div>' + tabelItem, '') +
    card('us-baris', 'Daftar perubahan (semula → menjadi)', 'Jumlah menjadi = volume × harga satuan. Usulan harus seimbang per sumber dana.', perubahan + ringkas + kotakPeriksa(h) +
      '<div class="tools" style="margin-top:14px"><button class="btn" type="button" id="usSimpan">Simpan draf</button><button class="btn primary" type="button" id="usAjukan"' + (h.tolak.length ? ' disabled title="Perbaiki dulu hal yang belum memenuhi aturan"' : '') + '>Simpan & ajukan</button></div>', '') +
  '</div>' + ikat();
}

/* ---------- detail ---------- */
function renderDetail(){
  if (!U.detail || U.detail.u.id !== U.id){ muatDetail(U.id); return '<div class="loading">Memuat usulan…</div>'; }
  if (U.detail.u.histori) return renderPengajuanForm();
  var d = U.detail, u = d.u, saya = sess(), pemilik = u.dibuat_email === saya.email, adminP = bisaKelola();
  if (pemilik) tandaiUsulanDilihat(u.id, u.status, u.tahap);
  var h = u.hasil_periksa || null, sel = d.baris.reduce(function(a, b){ return a + (b.m_jumlah - b.s_jumlah); }, 0);
  var info = '<div class="us-info"><div><span class="note">Status</span>' + pillSt(u.status) + (u.perlu_telaah ? ' <span class="pill st-warn ag-bl"><i></i>Perlu telaah</span>' : '') + '</div>' +
    '<div><span class="note">Unit</span><b>' + esc(namaUnit(u)) + '</b></div><div><span class="note">TA</span><b>' + u.tahun + '</b></div>' +
    '<div><span class="note">Diusulkan oleh</span><b>' + esc(u.dibuat_email) + '</b></div>' + (u.no_revisi ? '<div><span class="note">No. Revisi SAKTI</span><b>' + esc(u.no_revisi) + '</b></div>' : '') + '</div>' +
    (u.alasan ? '<p class="us-alasan"><span class="note">Alasan</span><br>' + esc(u.alasan) + '</p>' : '');
  var tabel = '<div class="tbl"><table><thead><tr><th>Aksi</th><th>Unit · Sub komponen · Akun</th><th>Uraian</th><th class="n">Semula</th><th class="n">Menjadi</th><th class="n">Selisih</th></tr></thead><tbody>' +
    d.baris.map(function(b){ var p = String(b.sub || '').split('.'), d0 = b.m_jumlah - b.s_jumlah;
      return '<tr><td>' + (b.aksi === 'ubah' ? 'Ubah' : b.aksi === 'hapus' ? 'Hapus' : 'Tambah') + '</td><td>' + esc((b.unit || '') + ' · ' + p[p.length - 1] + ' · ' + b.akun + ' ' + sumberNama(b.sumber)) + '</td><td>' + esc(b.uraian) + '</td>' +
        '<td class="n">' + (b.aksi === 'tambah' ? '—' : vol(b.s_volume) + ' ' + esc(b.s_satuan) + ' × ' + rp(b.s_harga) + '<br><b>' + rp(b.s_jumlah) + '</b>') + '</td>' +
        '<td class="n">' + (b.aksi === 'hapus' ? '—' : vol(b.m_volume) + ' ' + esc(b.m_satuan) + ' × ' + rp(b.m_harga) + '<br><b>' + rp(b.m_jumlah) + '</b>') + '</td>' +
        '<td class="n' + (d0 < 0 ? ' neg' : '') + '">' + tanda(d0) + '</td></tr>'; }).join('') +
    '<tr class="tot"><td colspan="3">Jumlah</td><td class="n">' + rp(d.baris.reduce(function(a, b){ return a + b.s_jumlah; }, 0)) + '</td><td class="n">' + rp(d.baris.reduce(function(a, b){ return a + b.m_jumlah; }, 0)) + '</td><td class="n">' + tanda(sel) + '</td></tr></tbody></table></div>';
  var log = '<ol class="us-log">' + d.log.map(function(l){ return '<li><b>' + esc(({ dibuat: 'Dibuat', diajukan: 'Diajukan', dikembalikan: 'Dikembalikan', disetujui: 'Disetujui', ditolak: 'Ditolak', diinput_sakti: 'Diinput ke SAKTI', selesai: 'Selesai' })[l.aksi] || l.aksi) + '</b> · ' +
    esc(String(l.waktu).slice(0, 16).replace('T', ' ')) + ' · ' + esc(l.email) + (l.catatan ? '<br><span class="note">' + esc(l.catatan) + '</span>' : '') + '</li>'; }).join('') + '</ol>';
  /* tindakan sesuai peran & status */
  var aksi = '';
  if ((pemilik || isPengelola()) && (u.status === 'draf' || u.status === 'dikembalikan'))
    aksi += '<div class="tools">' + (u.histori ? '<button class="btn" type="button" data-us-redesain="' + u.id + '">Edit di Belanja Redesain</button>' : '<button class="btn" type="button" data-us-edit>Ubah usulan</button>') + '<button class="btn primary" type="button" data-us-ajukan>Ajukan</button><button class="btn" type="button" data-us-hapus>Hapus</button></div>';
  if (punyaSalah(['periksa', 'setujui']) && u.status === 'diajukan')
    aksi += kotakProses();
  if (punya('setujui') && u.status === 'disetujui') aksi += kotakBatalSetuju();
  if (punya('sakti') && (u.status === 'disetujui' || u.status === 'diinput_sakti'))
    aksi += '<div class="form"><label class="f" for="usNo">No. Revisi SAKTI<input type="text" id="usNo" value="' + esc(u.no_revisi) + '" placeholder="mis. 2026.307740.015"></label></div>' +
      '<div class="tools" style="margin-top:8px"><button class="btn primary" type="button" data-us-norev>' + (u.status === 'disetujui' ? 'Catat: sudah diinput ke SAKTI' : 'Perbarui No. Revisi') + '</button></div>';
  if (punya('setujui') && u.status === 'diinput_sakti') aksi += kotakTolakDjpb();
  if (u.status === 'diinput_sakti') aksi += cocokRKK(d);
  var matriks = '<div class="tools"><button class="btn" type="button" data-us-matriks="pdf">Unduh Matriks (PDF)</button><button class="btn" type="button" data-us-matriks="xlsx">Unduh Matriks (Excel)</button></div>';
  return '<div class="page-sec grid">' +
    card('us-detail', 'Usulan revisi #' + u.id + ' — ' + esc(u.judul), 'TA ' + u.tahun, info + (h && (u.status === 'draf' || u.status === 'dikembalikan' || u.status === 'diajukan') ? kotakPeriksa(h) : '') + matriks,
      '<button class="btn" type="button" data-us-ke="daftar">‹ Daftar usulan</button>') +
    card('us-tabel', 'Semula → menjadi', 'Volume × harga satuan = jumlah.', tabel, '') +
    '<div class="two eq">' + card('us-aksi', 'Tindakan', aksi ? '' : 'Tidak ada tindakan untuk Anda pada status ini.', aksi || '', '') + card('us-riwayat', 'Riwayat', '', log, '') + '</div>' +
  '</div>' + ikat();
}

/* ---------- tahap 7: cocokkan usulan dengan RKK yang lebih baru ---------- */
function cocokRKK(d){
  var u = d.u, vs = (U.basis && U.basis.semua) || null;
  if (!vs){ SB.anggaranVersi().then(function(v){ U.basis = U.basis || {}; U.basis.semua = v; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); }); return '<p class="note">Memeriksa RKK terbaru…</p>'; }
  var basis = vs.filter(function(v){ return v.id === u.versi_id; })[0];
  var baru = vs.filter(function(v){ return v.tahun === u.tahun && (!basis || v.posisi > basis.posisi); });
  if (!baru.length) return '<div class="status-box us-telaah" style="margin-top:12px">Belum ada RKK yang lebih baru dari basis usulan. Setelah revisi ditetapkan di SAKTI, unggah RKK terbaru di Kelola Data untuk mencocokkan.</div>';
  var v = baru[baru.length - 1];
  if (!U.cocok || U.cocok.versi !== v.id){
    SB.anggaranItem(v.id).then(function(rows){ U.cocok = { versi: v.id, rows: rows }; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); });
    return '<p class="note">Mencocokkan dengan RKK ' + tgl(v.posisi) + '…</p>';
  }
  var peta = {}; U.cocok.rows.forEach(function(r){ var k = kunciItem(r); (peta[k] = peta[k] || []).push(r); });
  var hasil = d.baris.map(function(b){
    var ada = peta[kunciItem(b)] || [];
    var ok = b.aksi === 'hapus' ? !ada.some(function(r){ return r.jumlah === b.s_jumlah; }) : ada.some(function(r){ return r.jumlah === b.m_jumlah; });
    return { b: b, ok: ok };
  });
  var semua = hasil.every(function(x){ return x.ok; });
  return '<div class="us-cocok"><b>Pencocokan dengan RKK ' + tgl(v.posisi) + ':</b> ' + (semua ? '<span class="pill st-good"><i></i>Semua baris sudah sesuai</span>' : '<span class="pill st-warn"><i></i>' + hasil.filter(function(x){ return !x.ok; }).length + ' baris belum sesuai</span>') +
    '<ul class="us-list">' + hasil.map(function(x){ return '<li>' + (x.ok ? '✓ ' : '✗ ') + esc(x.b.uraian) + ' — ' + (x.b.aksi === 'hapus' ? 'dihapus' : 'Rp ' + rp(x.b.m_jumlah)) + '</li>'; }).join('') + '</ul>' +
    (punya('sakti') ? '<div class="tools"><button class="btn primary" type="button" data-us-selesai' + (semua ? '' : ' title="Tetap bisa diselesaikan bila selisihnya sudah dijelaskan"') + '>Tandai selesai</button></div>' : '') + '</div>';
}

/* ---------- Matriks Usulan Revisi (semula → menjadi) ---------- */
function barisMatriks(d){
  return d.baris.map(function(b, i){ var p = String(b.sub || '').split('.');
    return [i + 1, (b.aksi === 'ubah' ? 'Ubah' : b.aksi === 'hapus' ? 'Hapus' : 'Tambah'), (b.unit || ''), p[p.length - 1] + ' ' + b.akun + ' ' + sumberNama(b.sumber), b.uraian,
      b.aksi === 'tambah' ? '' : vol(b.s_volume) + ' ' + b.s_satuan, b.aksi === 'tambah' ? '' : b.s_harga, b.s_jumlah,
      b.aksi === 'hapus' ? '' : vol(b.m_volume) + ' ' + b.m_satuan, b.aksi === 'hapus' ? '' : b.m_harga, b.m_jumlah, b.m_jumlah - b.s_jumlah]; });
}
var KEPALA_MATRIKS = ['No', 'Aksi', 'Unit', 'Sub komp · Akun · SD', 'Uraian', 'Volume semula', 'Harga semula', 'Jumlah semula', 'Volume menjadi', 'Harga menjadi', 'Jumlah menjadi', 'Selisih'];
function unduhMatriks(jenis){
  var d = U.detail, u = d.u, data = barisMatriks(d), nama = 'Matriks-Usulan-Revisi-' + u.id;
  if (jenis === 'xlsx'){
    var aoa = [['MATRIKS USULAN REVISI ANGGARAN'], [String((BOOT && BOOT.satker) || '') + ' · TA ' + u.tahun], ['Usulan #' + u.id + ': ' + u.judul], ['Status: ' + ((ST[u.status] || [0, u.status])[1]) + (u.no_revisi ? ' · No. Revisi ' + u.no_revisi : '')], [], KEPALA_MATRIKS].concat(data);
    var ws = XLSX.utils.aoa_to_sheet(aoa); ws['!cols'] = [{ wch: 4 }, { wch: 7 }, { wch: 18 }, { wch: 22 }, { wch: 40 }, { wch: 12 }, { wch: 14 }, { wch: 16 }, { wch: 12 }, { wch: 14 }, { wch: 16 }, { wch: 16 }];
    var wb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(wb, ws, 'Matriks'); XLSX.writeFile(wb, nama + '.xlsx'); return;
  }
  muatPdfLib().then(function(){
    var doc = new window.jspdf.jsPDF({ orientation: 'landscape', unit: 'pt', format: 'a4' }), W = doc.internal.pageSize.getWidth();
    var polos = function(x){ return String(x == null ? '' : x).replace(/[–—−]/g, '-').replace(/[·•]/g, '|').replace(/[^\x20-\x7e -ÿ\n]/g, ''); };
    doc.setFont('helvetica', 'bold'); doc.setFontSize(10.5); doc.text(polos((BOOT && BOOT.satker) || '').toUpperCase(), 36, 34);
    doc.setFontSize(12); doc.text('MATRIKS USULAN REVISI ANGGARAN', W / 2, 60, { align: 'center' });
    doc.setFont('helvetica', 'normal'); doc.setFontSize(8.5);
    doc.text(polos('Usulan #' + u.id + ': ' + u.judul + '  |  TA ' + u.tahun + '  |  Status: ' + ((ST[u.status] || [0, u.status])[1]) + (u.no_revisi ? '  |  No. Revisi ' + u.no_revisi : '')), W / 2, 74, { align: 'center' });
    var abu = [232, 234, 237], fmt = function(v){ return typeof v === 'number' ? rp(v).replace(/−/g, '-') : polos(v); };
    doc.autoTable({ startY: 86, theme: 'grid', margin: { left: 36, right: 36 }, head: [KEPALA_MATRIKS], body: data.map(function(r){ return r.map(fmt); }),
      foot: [['', '', '', '', 'JUMLAH', '', '', rp(d.baris.reduce(function(a, b){ return a + b.s_jumlah; }, 0)), '', '', rp(d.baris.reduce(function(a, b){ return a + b.m_jumlah; }, 0)), fmt(d.baris.reduce(function(a, b){ return a + b.m_jumlah - b.s_jumlah; }, 0))]],
      styles: { font: 'helvetica', fontSize: 7, cellPadding: 3, lineColor: [170, 170, 170], lineWidth: .4, textColor: 20 },
      headStyles: { fillColor: abu, textColor: 20, fontStyle: 'bold', halign: 'center' }, footStyles: { fillColor: abu, textColor: 20, fontStyle: 'bold' },
      columnStyles: { 0: { halign: 'center', cellWidth: 22 }, 4: { cellWidth: 150 }, 6: { halign: 'right' }, 7: { halign: 'right' }, 9: { halign: 'right' }, 10: { halign: 'right' }, 11: { halign: 'right' } } });
    var y = doc.lastAutoTable.finalY + 18;
    if (u.alasan){ doc.setFontSize(8.5); doc.text(doc.splitTextToSize(polos('Alasan: ' + u.alasan), W - 72), 36, y); }
    doc.save(nama + '.pdf');
  }).catch(function(e){ toast(errMsg(e), 'err', 'Matriks gagal dibuat'); });
}

/* ---------- interaksi ---------- */
function bind(){
  var pg = $('page'); if (!pg) return;
  var on = function(sel, fn){ [].forEach.call(pg.querySelectorAll(sel), function(el){ el.onclick = function(){ fn(el); }; }); };
  on('[data-us-ke]', function(el){ U.semua = true; ke(el.getAttribute('data-us-ke')); });
  bindPengajuan(pg, on);
  bindPeriode(pg, on);
  if ($('usFlSt')) $('usFlSt').onchange = function(){ FL.status = this.value; keepScroll(); };
  if ($('usFlUnit')) $('usFlUnit').onchange = function(){ FL.unit = this.value; keepScroll(); };
  if ($('usFlTelaah')) $('usFlTelaah').onchange = function(){ FL.telaah = this.checked; keepScroll(); };
  on('[data-us-baru]', function(){ U.draft = null; U.detail = null; ke('edit'); });
  bindPantau(pg, on);
  on('[data-us-buka]', function(el){ U.tab = 'pengajuan'; U.semua = true; ke('detail', +el.getAttribute('data-us-buka')); });
  on('[data-us-redesain]', function(el){ document.dispatchEvent(new CustomEvent('edit-redesain', { detail: +el.getAttribute('data-us-redesain') })); });
  on('[data-us-tab]', function(el){ U.tab = el.getAttribute('data-us-tab'); if (U.tab === 'pengajuan'){ U.view = 'daftar'; U.list = null; U.semua = false; } HS.v = null; refresh(); });
  if ($('usHistUnit')) $('usHistUnit').onchange = function(){ HS.unit = this.value; keepScroll(); };
  on('[data-us-histori]', function(el){ buatHistori(el); });
  on('[data-us-batal]', function(el){ batalHistori(+el.getAttribute('data-us-batal'), el.getAttribute('data-judul')); });
  on('[data-mo-buka]', function(el){ document.dispatchEvent(new CustomEvent('buka-usulan', { detail: +el.getAttribute('data-mo-buka') })); });
  if ($('moUnit')) $('moUnit').onchange = function(){ MO.unit = this.value; keepScroll(); };
  if ($('moTahun')) $('moTahun').onchange = function(){ MO.tahun = +this.value; MO.unit = ''; keepScroll(); };
  on('[data-us-edit]', function(){ var d = U.detail; U.view = 'edit'; U.draft = null; U.detail = d; refresh(); window.scrollTo(0, 0); });
  var kel = $('usKel'); if (kel) kel.onchange = function(){ U.kelompok = this.value; keepScroll(); };
  var catat = function(){ if ($('usJudul')) U.draft.judul = $('usJudul').value; if ($('usAlasan')) U.draft.alasan = $('usAlasan').value; };
  var cari = function(id){ return U.basis.rows.filter(function(r){ return r.id === id; })[0]; };
  on('[data-us-ubah]', function(el){ catat(); var a = cari(+el.getAttribute('data-us-ubah')); U.draft.baris.push({ aksi: 'ubah', anggaran_id: a.id, a: a, m_volume: a.volume, m_satuan: a.satuan, m_harga: a.harga }); keepScroll(); });
  on('[data-us-hapus-item]', function(el){ catat(); var a = cari(+el.getAttribute('data-us-hapus-item')); U.draft.baris.push({ aksi: 'hapus', anggaran_id: a.id, a: a }); keepScroll(); });
  on('[data-us-tambah]', function(){ catat(); var a = U.basis.rows.filter(function(r){ return kunciKel(r) === U.kelompok; })[0]; if (a) U.draft.baris.push({ aksi: 'tambah', a: a, uraian: '', judul: a.judul, m_volume: '', m_satuan: '', m_harga: '' }); keepScroll(); });
  on('[data-us-buang]', function(el){ catat(); U.draft.baris.splice(+el.getAttribute('data-us-buang'), 1); keepScroll(); });
  [].forEach.call(pg.querySelectorAll('[data-us-i]'), function(el){
    el.onchange = function(){ catat(); var b = U.draft.baris[+el.getAttribute('data-us-i')], f = el.getAttribute('data-us-f'), v = el.value.trim();
      b[f] = (f === 'm_volume' || f === 'm_harga') ? (v === '' ? '' : Number(v.replace(/\./g, '').replace(',', '.'))) : v; keepScroll(); };
  });
  var kirim = function(ajukan, btn){
    catat(); var D = U.draft;
    var baris = D.baris.map(function(b){ return { aksi: b.aksi, anggaran_id: b.anggaran_id || null, prog: b.a.prog, kro: b.a.kro, ro: b.a.ro, sub: b.a.sub, akun: b.a.akun, uraian: b.uraian || '', judul: b.judul || '', m_volume: b.m_volume, m_satuan: b.m_satuan || '', m_harga: b.m_harga }; });
    btn.disabled = true;
    SB.simpanUsulan(D.id, U.basis.versi.id, D.judul, D.alasan, baris).then(function(r){
      D.id = r.id;
      return ajukan ? SB.ajukanUsulan(r.id).then(function(){ return 'Usulan #' + r.id + ' diajukan ke Admin perencanaan.'; }) : 'Draf usulan #' + r.id + ' disimpan.';
    }).then(function(pesan){ toast(pesan, 'ok', ajukan ? 'Usulan diajukan' : 'Draf disimpan'); U.draft = null; muatNotifUsulan(); ke('detail', D.id); })
      .catch(function(e){ btn.disabled = false; toast(errMsg(e), 'err', 'Usulan belum tersimpan'); });
  };
  if ($('usSimpan')) $('usSimpan').onclick = function(){ kirim(false, this); };
  if ($('usAjukan')) $('usAjukan').onclick = function(){ kirim(true, this); };
  /* setelah tindakan: di antrean Pemeriksaan Revisi langsung lanjut ke usulan berikutnya */
  var muatUlang = function(pesan, judul){
    document.dispatchEvent(new Event('usulan-berubah')); toast(pesan, 'ok', judul);
    var id = U.id, a = modeKelola() ? KT.urut || [] : [], i = a.indexOf(id), lanjut = i >= 0 ? (a[i + 1] || a[i - 1] || null) : undefined;
    U.detail = null; U.list = null; KT.data = null; muatNotifUsulan();
    if (lanjut){ toast('Lanjut ke usulan berikutnya di antrean.', 'ok', 'Antrean'); ke('detail', lanjut); }
    else if (lanjut === null){ KT.tab = 'antrean'; ke('daftar'); }
    else ke('detail', id);
  };
  on('[data-us-kunci]', function(el){
    var u = U.detail.u, lewat = anggotaGabungan(u).filter(function(x){ return !(U.alih || []).some(function(a){ return a.unit === x.unit; }) && (!x.u || (x.u.status !== 'disetujui' && x.u.status !== 'diajukan')); });
    tanya({ judul: 'Selesai & kunci ' + u.judul + '?', pesan: 'Usulan fakultas yang disetujui digabung ke DIPA Usulan, lalu DIPA Usulan dikunci dan siap diinput ke SAKTI.' +
      (lewat.length ? ' Tidak ikut (tetap DIPA asli): ' + lewat.map(function(x){ return x.unit; }).join(', ') + '.' : ''), ya: 'Selesai & Kunci' }).then(function(ya){
      if (!ya) return; el.disabled = true;
      SB.kunciDipaUsulan(u.id).then(function(r){ muatUlang(u.judul + ' dikunci: ' + r.digabung + ' usulan fakultas digabung.', 'DIPA Usulan dikunci'); })
        .catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Belum dapat dikunci'); });
    });
  });
  on('[data-gb-alih]', function(el){
    var unit = el.getAttribute('data-gb-alih'), g = U.detail.u;
    openModal('<div class="modal-hd"><div><span class="note">' + esc(g.judul) + '</span><h3>Ambil alih anggaran ' + esc(unit) + '</h3></div><button type="button" class="icon" data-modal-close aria-label="Tutup"><svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6 6 18"/></svg></button></div>' +
      '<form id="gbForm" class="rd-form" novalidate><p class="note" style="margin:0">Anggaran ' + esc(unit) + ' dapat Anda revisi langsung di lembar kerja DIPA Usulan. ' + esc(unit) + ' menerima pemberitahuan berisi alasan ini dan tidak dapat membentuk usulan revisi selama diambil alih.</p>' +
      '<label class="f" for="gbAlasan">Alasan (wajib)<textarea id="gbAlasan" rows="3" maxlength="1000" placeholder="mis. Arahan pimpinan: efisiensi belanja perjalanan dinas"></textarea></label>' +
      '<div id="gbMsg" class="status-box s-err" role="alert" hidden></div><div class="tools"><button type="submit" class="btn primary">Ambil alih</button><button type="button" class="btn" data-modal-close>Batal</button></div></form>');
    [].forEach.call(document.querySelectorAll('#modal [data-modal-close]'), function(x){ x.onclick = closeModal; });
    $('gbForm').onsubmit = function(e){
      e.preventDefault(); var a = $('gbAlasan').value.trim(), t = this.querySelector('[type=submit]');
      if (a.length < 5){ $('gbMsg').textContent = 'Tuliskan alasan (minimal 5 karakter).'; $('gbMsg').hidden = false; return; }
      t.disabled = true;
      SB.ambilAlihFakultas(g.id, unit, a).then(function(){ closeModal(); U.alihId = null; toast('Anggaran ' + unit + ' diambil alih. Revisi di Belanja Redesain (DIPA Usulan).', 'ok', 'Ambil alih'); U.detail = null; refresh(); })
        .catch(function(x){ t.disabled = false; $('gbMsg').textContent = errMsg(x); $('gbMsg').hidden = false; });
    };
  });
  on('[data-gb-lepas]', function(el){
    var unit = el.getAttribute('data-gb-lepas'), g = U.detail.u;
    tanya({ judul: 'Lepas ambil alih ' + unit + '?', pesan: 'Semua perubahan Admin Utama pada anggaran ' + unit + ' di DIPA Usulan dibuang; anggarannya kembali ke DIPA asli dan ' + unit + ' dapat mengajukan usulan lagi.', ya: 'Lepas ambil alih', bahaya: true }).then(function(ya){
      if (!ya) return; el.disabled = true;
      SB.lepasAlihFakultas(g.id, unit).then(function(){ U.alihId = null; toast('Ambil alih ' + unit + ' dilepas.', 'ok', 'Ambil alih'); U.detail = null; refresh(); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal melepas'); });
    });
  });
  on('[data-us-bukakunci]', function(el){
    var cat = $('usBukaKunci') ? $('usBukaKunci').value.trim() : '';
    if (cat.length < 3){ toast('Tuliskan alasan membuka kunci.', 'err', 'Alasan wajib diisi'); if ($('usBukaKunci')) $('usBukaKunci').focus(); return; }
    el.disabled = true;
    SB.bukaKunciDipaUsulan(U.id, cat).then(function(){ muatUlang('Kunci DIPA Usulan dibuka; lembar kerja dapat direvisi lagi.', 'Kunci dibuka'); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal membuka kunci'); });
  });
  on('[data-us-validasi]', function(el){
    el.disabled = true;
    (U.form[U.id] && U.form[U.id].kotor ? SB.simpanPengajuan(U.id, dataPj(U.form[U.id])).then(function(){ U.form[U.id].kotor = false; }) : Promise.resolve()).then(function(){ return SB.validasiUsulan(U.id); }).then(function(h){
      var t = (h.tolak || []).length, b = (h.dibatasi || []).length;
      toast(t ? t + ' hal belum memenuhi aturan revisi. Lihat daftarnya di bagian atas.' : b ? 'Valid, tetapi memuat ' + b + ' pergeseran yang dibatasi (perlu izin Ketua Tim).' : 'Usulan memenuhi semua aturan revisi.', t ? 'err' : 'ok', t ? 'Tidak valid' : 'Valid');
      segarkanPj(); window.scrollTo(0, 0);
    }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Validasi gagal'); });
  });
  on('[data-us-dispo]', function(el){
    var aksi = el.getAttribute('data-us-dispo'), cat = $('usDispo') ? $('usDispo').value.trim() : '', izin = !!($('usIzin') && $('usIzin').checked);
    if (aksi === 'kembalikan' && cat.length < 3){ toast('Tuliskan catatan untuk fakultas sebelum mengembalikan usulan.', 'err', 'Catatan wajib diisi'); if ($('usDispo')) $('usDispo').focus(); return; }
    if (aksi === 'teruskan' && $('usIzin') && !izin){ toast('Usulan memuat pergeseran yang dibatasi. Centang Izinkan (dengan dasar izin di catatan) atau kembalikan ke fakultas.', 'err', 'Perlu keputusan izin'); return; }
    if (izin && cat.length < 5){ toast('Tuliskan dasar izin pergeseran yang dibatasi pada catatan.', 'err', 'Dasar izin wajib diisi'); if ($('usDispo')) $('usDispo').focus(); return; }
    var u = U.detail.u, ke2 = tahapBerikut(u.tahap);
    tanya({ judul: aksi === 'teruskan' ? 'Setuju dan teruskan' + (ke2 ? ' ke ' + ke2 : '') + '?' : 'Kembalikan usulan ke ' + namaUnit(u) + '?',
      pesan: aksi === 'teruskan' ? 'Disposisi dan catatan Anda tercatat di lembar disposisi usulan #' + u.id + '.' : 'Usulan kembali menjadi draf fakultas dengan catatan Anda, lalu dapat diperbaiki dan dikirim ulang.',
      ya: aksi === 'teruskan' ? 'Setuju, teruskan' : 'Kembalikan', bahaya: aksi !== 'teruskan' }).then(function(ya){
      if (!ya) return; el.disabled = true;
      SB.disposisiUsulan(U.id, aksi, cat, izin).then(function(r){ muatUlang(aksi === 'teruskan' ? 'Usulan diteruskan ke ' + namaTahap(r.tahap) + '.' : 'Usulan dikembalikan ke fakultas.', 'Disposisi tersimpan'); })
        .catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Disposisi gagal'); });
    });
  });
  on('[data-us-ajukan]', function(el){ el.disabled = true; SB.ajukanUsulan(U.id).then(function(){ muatUlang('Usulan diajukan ke Admin perencanaan.', 'Usulan diajukan'); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Belum dapat diajukan'); }); });
  on('[data-us-hapus]', function(){ tanya({ judul: 'Hapus usulan #' + U.id + '?', pesan: 'Usulan dan seluruh barisnya dihapus.', ya: 'Hapus' }).then(function(ya){ if (!ya) return; SB.hapusUsulan(U.id).then(function(){ document.dispatchEvent(new Event('usulan-berubah')); toast('Usulan dihapus.', 'ok', 'Usulan dihapus'); ke('daftar'); }).catch(function(e){ toast(errMsg(e), 'err', 'Gagal menghapus'); }); }); });
  on('[data-us-proses]', function(el){
    var aksi = el.getAttribute('data-us-proses'), cat = $('usCatatan') ? $('usCatatan').value : '';
    if (aksi === 'kembalikan' && cat.trim().length < 3){ toast('Tuliskan catatan perbaikan untuk pengusul sebelum mengembalikan usulan.', 'err', 'Catatan wajib diisi'); if ($('usCatatan')) $('usCatatan').focus(); return; }
    var batal = el.hasAttribute('data-batal-setuju');
    var judul = batal ? 'Batalkan persetujuan usulan #' + U.id + '?' : { setujui: 'Setujui usulan #' + U.id + '?', verifikasi: 'Tandai usulan #' + U.id + ' terverifikasi?', kembalikan: 'Un-approve usulan #' + U.id + '?' }[aksi];
    var pesan = batal ? 'Usulan kembali berstatus Dikembalikan. Lembar kerja dapat diedit lagi, lalu dikirim dan divalidasi ulang.' : aksi === 'setujui' ? 'Usulan disetujui (satu pintu Admin Utama) dan masuk antrean input SAKTI.' : aksi === 'verifikasi' ? 'Usulan diteruskan ke Admin Utama untuk disetujui.' : 'Usulan kembali ke fakultas untuk diperbaiki dengan catatan Anda.';
    tanya({ judul: judul, pesan: pesan, ya: batal ? 'Batalkan persetujuan' : { setujui: 'Setujui', verifikasi: 'Terverifikasi', kembalikan: 'Un-approve' }[aksi] }).then(function(ya){
      if (!ya) return; el.disabled = true;
      SB.prosesUsulan(U.id, aksi, cat).then(function(r){ muatUlang(r.tahap === 'VERIF' ? 'Usulan terverifikasi, diteruskan ke Admin Utama.' : 'Status usulan: ' + ((ST[r.status] || [0, r.status])[1]) + '.', 'Usulan diproses'); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal memproses'); });
    });
  });
  on('[data-us-tolak-djpb]', function(el){
    var cat = $('usTolak') ? $('usTolak').value : '';
    if (cat.trim().length < 3){ toast('Tuliskan alasan penolakan dari Kanwil DJPb.', 'err', 'Alasan wajib diisi'); if ($('usTolak')) $('usTolak').focus(); return; }
    tanya({ judul: 'Buka kembali usulan #' + U.id + '?', pesan: 'Usulan kembali berstatus Dikembalikan karena ditolak Kanwil DJPb. Lembar kerja dapat diedit lagi, lalu dikirim dan divalidasi ulang.', ya: 'Buka kembali' }).then(function(ya){
      if (!ya) return; el.disabled = true;
      SB.bukaKembaliUsulan(U.id, cat).then(function(){ muatUlang('Usulan dibuka kembali untuk diperbaiki.', 'Dikembalikan'); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal membuka kembali'); });
    });
  });
  on('[data-us-norev]', function(el){ el.disabled = true; SB.catatNoRevisi(U.id, $('usNo').value, '').then(function(){ muatUlang('No. Revisi SAKTI dicatat.', 'Diinput ke SAKTI'); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal mencatat'); }); });
  on('[data-us-selesai]', function(el){ el.disabled = true; SB.selesaikanUsulan(U.id, 'Dicocokkan dengan RKK terbaru').then(function(){ muatUlang('Usulan selesai.', 'Usulan selesai'); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal'); }); });
  on('[data-us-matriks]', function(el){ unduhMatriks(el.getAttribute('data-us-matriks')); });
}

/* ================= tahap 11: Pengajuan Revisi (usulan berbasis histori) ================= */
var FIELD = [
  ['perihal', 'Perihal surat usulan', 'mis. Usulan revisi anggaran pergeseran belanja FTIK', 300],
  ['pimpinan_nama', 'Nama Dekan / pimpinan unit (KPA unit)', 'nama lengkap beserta gelar', 150],
  ['pimpinan_nip', 'NIP Dekan / pimpinan unit', '18 digit', 30],
  ['pengusul_nama', 'Nama pengusul', 'petugas yang menyusun usulan', 150],
  ['pengusul_nip', 'NIP pengusul (bila ada)', '18 digit', 30],
  ['pengusul_jabatan', 'Jabatan pengusul', 'mis. Operator perencanaan FTIK', 150],
  ['pengusul_hp', 'Nomor HP pengusul', 'mis. 0812 3456 7890', 30]
];
/* surat usulan wajib hanya untuk revisi dari fakultas/unit (bukan usulan Admin Utama / Admin perencanaan) */
/* nama unit usulan: usulan histori tanpa unit = seluruh satker; usulan lama lintas unit */
function namaUnit(u){ return u.gabungan ? 'Seluruh satker (DIPA Usulan)' : u.unit || u.kategori || (u.histori ? 'Seluruh satker' : u.lintas_unit ? 'Lintas unit' : '—'); }
function wajibSurat(u){ return ['SUPERADMIN', 'PERENCANAAN', 'KATIM', 'ADMIN'].indexOf(u.pembuat_peran || '') < 0; }
function bisaUbahPj(u){ return !taTutup() && (u.dibuat_email === sess().email || isPengelola()) && (u.status === 'draf' || u.status === 'dikembalikan'); }
function formPj(u){
  if (!U.form[u.id]){ var f = { kotor: false, alasan: u.alasan || '' }; FIELD.forEach(function(x){ f[x[0]] = u[x[0]] || ''; }); U.form[u.id] = f; }
  return U.form[u.id];
}
function dataPj(f){ var d = { alasan: f.alasan }; FIELD.forEach(function(x){ d[x[0]] = f[x[0]]; }); return d; }
function ukuran(n){ n = +n || 0; return n >= 1048576 ? (n / 1048576).toLocaleString('id-ID', { maximumFractionDigits: 1 }) + ' MB' : Math.max(1, Math.round(n / 1024)) + ' KB'; }
function logHtml(d){
  return '<ol class="us-log">' + d.log.map(function(l){ return '<li><b>' + esc(({ dibuat: 'Dibuat', diajukan: 'Approve & Kirim', dikembalikan: 'Dikembalikan', disposisi: 'Disposisi', diverifikasi: 'Terverifikasi (operator)', disetujui: 'Disetujui', ditolak: 'Ditolak', diinput_sakti: 'Diinput ke SAKTI', selesai: 'Selesai' })[l.aksi] || l.aksi) + '</b> · ' +
    esc(String(l.waktu).slice(0, 16).replace('T', ' ')) + ' · ' + esc(l.email) + (l.catatan ? '<br><span class="note">' + esc(l.catatan) + '</span>' : '') + '</li>'; }).join('') + '</ol>';
}
/* usulan disetujui tetapi belum diinput ke SAKTI: dapat dikembalikan bila ditemukan kesalahan saat input */
function kotakBatalSetuju(){
  return '<details class="us-batal-setuju" style="margin-top:12px"><summary>Ada yang perlu diperbaiki sebelum input SAKTI?</summary>' +
    '<p class="note">Persetujuan dibatalkan dan usulan kembali berstatus <b>Dikembalikan</b>: lembar kerja dapat diedit lagi lalu dikirim ulang, tanpa menghapus usulan.</p>' +
    '<label class="f" for="usCatatan">Catatan perbaikan (wajib)<textarea id="usCatatan" rows="3" maxlength="2000" placeholder="mis. Volume akun 524111 pada sub 052.BA disesuaikan dengan SAKTI."></textarea></label>' +
    '<div class="tools" style="margin-top:8px"><button class="btn danger" type="button" data-us-proses="kembalikan" data-batal-setuju>Batalkan persetujuan &amp; kembalikan</button></div></details>';
}
/* usulan yang sudah diinput ke SAKTI tetapi ditolak Kanwil DJPb: buka kembali untuk diperbaiki */
function kotakTolakDjpb(){
  return '<details class="us-batal-setuju" style="margin-top:12px"><summary>Ditolak Kanwil DJPb?</summary>' +
    '<p class="note">Usulan kembali berstatus <b>Dikembalikan</b>: lembar kerja (termasuk struktur anggaran) dapat diedit lagi, lalu dikirim ulang, disetujui, dan diinput ke SAKTI. Isian usulan dan riwayat tetap tersimpan.</p>' +
    '<label class="f" for="usTolak">Alasan penolakan (wajib)<textarea id="usTolak" rows="3" maxlength="2000" placeholder="mis. Ditolak Kanwil DJPb: struktur sub komponen 052 perlu disesuaikan."></textarea></label>' +
    '<div class="tools" style="margin-top:8px"><button class="btn danger" type="button" data-us-tolak-djpb>Buka kembali untuk diperbaiki</button></div></details>';
}
/* pemeriksaan: operator (izin Super admin) memverifikasi; persetujuan satu pintu oleh Admin Utama */
function kotakProses(u){
  var sa = isPengelola(), op = bolehVerifikasi(u), t = u.tahap || 'PERIKSA';
  if (!u || u.status !== 'diajukan' || TAHAP_DISPO.indexOf(t) >= 0 || (!sa && !op)) return '';
  return (t === 'VERIF' ? '<div class="status-box s-ok"><div>Sudah <b>diverifikasi</b>' + (u.diverifikasi_oleh ? ' oleh ' + esc(u.diverifikasi_oleh) : '') + '. Menunggu persetujuan Admin Utama.</div></div>' : '') +
    '<label class="f" for="usCatatan">Catatan (wajib bila Un-approve)<textarea id="usCatatan" rows="3" maxlength="2000" placeholder="mis. Volume akun 521211 pada sub 062.DA belum sesuai TOR."></textarea></label>' +
    '<div class="tools" style="margin-top:8px">' + (op ? '<button class="btn primary" type="button" data-us-proses="verifikasi">Terverifikasi</button>' : '') +
    (sa ? '<button class="btn primary" type="button" data-us-proses="setujui">Setujui</button>' : '') +
    '<button class="btn danger" type="button" data-us-proses="kembalikan">Un-approve (kembalikan ke fakultas)</button></div>';
}
/* jenjang berikutnya setelah tahap disposisi t */
function tahapBerikut(t){
  if (!KT.alur){ SB.alurDisposisi().then(function(a){ KT.alur = a; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); }).catch(function(){}); return ''; }
  var a = KT.alur.aktif || [], i = a.indexOf(t);
  return i >= 0 && i < a.length - 1 ? namaTahap(a[i + 1]) : 'Pemeriksaan Admin Utama';
}
/* disposisi pimpinan: centang setuju & teruskan + catatan, atau kembalikan; Ketua Tim memutuskan izin pergeseran dibatasi */
function kotakDispo(u){
  var t = u.tahap; if (u.status !== 'diajukan' || TAHAP_DISPO.indexOf(t) < 0) return '';
  var pemegang = sess().jabatan === t, sa = isPengelola(); if (!pemegang && !sa) return '';
  var b = (u.hasil_periksa && u.hasil_periksa.dibatasi) || [], ke = tahapBerikut(t);
  var isi = (t === 'KATIM' && b.length ? '<div class="status-box us-telaah"><div><b>Pergeseran dibatasi (' + b.length + ')</b><ul class="us-list">' + b.map(function(x){ return '<li>' + esc(x) + '</li>'; }).join('') + '</ul>' +
      '<label class="chk"><input type="checkbox" id="usIzin"><span><b>Izinkan</b> pergeseran yang dibatasi</span></label><p class="note" style="margin:4px 0 0">Tuliskan dasar izin pada catatan (mis. arahan Warek II / ketentuan Kanwil). Bila tidak diizinkan, kembalikan ke fakultas.</p></div></div>' : '') +
    '<label class="f" for="usDispo">Catatan disposisi' + (t === 'KATIM' ? ' / hasil telaah surat' : '') + '<textarea id="usDispo" rows="3" maxlength="2000" placeholder="mis. Setuju, perhatikan kesesuaian dengan TOR."></textarea></label>' +
    '<div class="tools" style="margin-top:8px"><button class="btn primary" type="button" data-us-dispo="teruskan">☑ Setuju, teruskan' + (ke ? ' ke ' + esc(ke) : '') + '</button>' +
    '<button class="btn danger" type="button" data-us-dispo="kembalikan">Kembalikan ke fakultas</button></div>';
  if (pemegang) return '<div class="dp-box"><b class="dp-t">Disposisi ' + esc(namaTahap(t)) + '</b>' + isi + '</div>';
  return '<details class="us-batal-setuju"><summary>Lanjutkan disposisi atas nama ' + esc(namaTahap(t)) + ' (bila pejabat berhalangan)</summary>' + isi + '</details>';
}
/* ================= DIPA Usulan (buku besar revisi satu periode) ================= */
function anggotaGabungan(u){
  var per = {};
  (U.list || []).forEach(function(x){ if (x.histori && !x.gabungan && x.kategori === 'Fakultas' && x.versi_id === u.versi_id && (!per[x.unit] || per[x.unit].id < x.id)) per[x.unit] = x; });
  var units = Object.keys(per);
  if (KT.data) KT.data.pagu.forEach(function(p){ if (p.versi_id === u.versi_id && p.kategori === 'Fakultas' && units.indexOf(p.unit) < 0) units.push(p.unit); });
  return units.sort(function(a, b){ return urutUnit({ unit: a, nama: a }, { unit: b, nama: b }); }).map(function(k){ return { unit: k, u: per[k] || null }; });
}
function ikutKunci(x, g){
  var u = x.u, buka = g.status === 'draf' || g.status === 'dikembalikan';
  if (!u) return '<span class="note">Belum mengajukan · tetap DIPA asli</span>';
  if (u.gabungan_id === g.id) return '<span class="pill st-good ag-bl"><i></i>Tergabung</span>';
  if (u.status === 'disetujui') return buka ? '<span class="pill st-good ag-bl"><i></i>Akan digabung</span>' : '<span class="pill st-warn ag-bl"><i></i>Disetujui setelah dikunci — buka kunci untuk menggabungkan</span>';
  if (u.status === 'diajukan') return '<span class="pill st-warn ag-bl"><i></i>Harus diselesaikan dulu</span>';
  return '<span class="note">' + esc(ST[u.status] ? ST[u.status][1] : u.status) + ' · tetap DIPA asli</span>';
}
function renderGabungan(d){
  var u = d.u, sa = isPengelola(), buka = u.status === 'draf' || u.status === 'dikembalikan';
  if (!U.list) muatDaftar();
  if (!KT.data && modeKelola() && !KT.memuat) muatPantau();
  /* fakultas yang anggarannya diambil alih Admin Utama */
  if (U.alihId !== u.id){ U.alihId = u.id; U.alih = null; SB.alihGabungan(u.id).then(function(l){ U.alih = l; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); }).catch(function(){ U.alih = []; }); }
  var alih = {}; (U.alih || []).forEach(function(a){ alih[a.unit] = a; });
  var AKTIF_F = ['draf', 'diajukan', 'dikembalikan', 'disetujui'];
  var ang = anggotaGabungan(u), tunggu = ang.filter(function(x){ return x.u && x.u.status === 'diajukan'; }), sel = (u.pagu_usulan || 0) - (u.pagu_awal || 0);
  var info = '<div class="us-info"><div><span class="note">Status</span>' + pillU(u) + '</div>' +
    '<div><span class="note">Histori awal</span><b>DIPA – Revisi ke ' + ((u.revisi_ke || 1) - 1) + '</b></div>' +
    '<div><span class="note">Pagu DIPA</span><b>Rp ' + rp(u.pagu_awal) + '</b></div>' +
    '<div><span class="note">Selisih bagian non-fakultas</span><b class="' + (sel ? 'neg' : 'pos') + '">' + (sel ? tanda(sel) : 'Rp 0 · seimbang') + '</b></div>' +
    '<div><span class="note">Baris perubahan</span><b>' + d.baris.length + '</b></div>' +
    (u.no_revisi ? '<div><span class="note">No. Revisi SAKTI</span><b>' + esc(u.no_revisi) + '</b></div>' : '') + '</div>';
  var tabel = '<div class="tbl"><table><thead><tr><th>Fakultas</th><th>Usulan</th><th>Status</th><th class="n">Pagu usulan</th><th>Penggabungan</th><th></th></tr></thead><tbody>' +
    ang.map(function(x){ var f = x.u; return '<tr><td><b>' + esc(x.unit) + '</b></td><td>' + (f ? esc(f.judul) + ' <span class="note">#' + f.id + '</span>' : '—') + '</td><td>' + (f ? pillU(f) : '—') + '</td>' +
      '<td class="n">' + (f ? rp(f.pagu_usulan) : '—') + '</td><td>' + (alih[x.unit] ? '<span class="pill st-warn ag-bl"><i></i>✏ Diambil alih Admin Utama</span><br><span class="note">' + esc(alih[x.unit].alasan) + '</span>' : ikutKunci(x, u)) + '</td>' +
      '<td class="row-actions">' + (f ? '<button class="btn" type="button" data-us-buka="' + f.id + '">Buka</button>' : '') +
        (sa && buka && U.alih ? (alih[x.unit] ? '<button class="btn" type="button" data-gb-lepas="' + esc(x.unit) + '">Lepas ambil alih</button>'
          : f && AKTIF_F.indexOf(f.status) >= 0 ? '' : '<button class="btn" type="button" data-gb-alih="' + esc(x.unit) + '">Ambil alih</button>') : '') + '</td></tr>'; }).join('') + '</tbody></table></div>' +
    (sa && buka ? '<p class="note" style="margin-top:8px"><b>Ambil alih</b>: Admin Utama merevisi langsung anggaran fakultas di DIPA Usulan (alasan wajib; fakultas diberi tahu dan tidak dapat mengajukan usulan selama diambil alih). Hanya untuk fakultas yang tidak sedang memiliki usulan; <b>Lepas</b> mengembalikan anggarannya ke DIPA asli.</p>' : '');
  var kartu1 = card('gb-info', esc(u.judul), 'Buku besar revisi seluruh satker periode ini. 🔒 Anggaran fakultas terkunci untuk Admin Utama (kecuali yang <b>diambil alih</b>): perubahan fakultas masuk dari usulan fakultas yang disetujui saat <b>Selesai &amp; Kunci</b>. Unit non-fakultas direvisi langsung di Belanja Redesain.',
    info + (u.hasil_periksa && !buka ? kotakPeriksa(u.hasil_periksa, u) : '') +
    '<div class="tools"><button class="btn' + (sa && buka ? ' primary' : '') + '" type="button" data-us-' + (sa && buka ? 'redesain' : 'lihat') + '="' + u.id + '">' + (sa && buka ? 'Revisi di Belanja Redesain' : 'Lihat di Belanja Redesain') + '</button>' +
    '<button class="btn" type="button" data-us-matriks="pdf">Matriks (PDF)</button><button class="btn" type="button" data-us-matriks="xlsx">Matriks (Excel)</button><button class="btn" type="button" data-pj-konsep>Konsep RKK menjadi (Excel)</button></div>',
    '<button class="btn" type="button" data-us-ke="daftar">‹ Pemeriksaan revisi</button>');
  var kartu2 = card('gb-fak', 'Fakultas pada periode ini', 'Draf fakultas tampil di lembar kerja DIPA Usulan sebagai baris terkunci.', tabel, '');
  var aksi = '';
  if (sa && buka){
    aksi = '<p class="note">Selesai &amp; Kunci memeriksa: tidak ada usulan fakultas yang masih di disposisi/pemeriksaan, dan pagu <b>seimbang per sumber dana</b> (RM / PNBP). Usulan fakultas yang disetujui digabung; fakultas lain tetap DIPA asli.</p>' +
      (tunggu.length ? '<div class="status-box us-telaah"><div>Masih diproses: <b>' + esc(tunggu.map(function(x){ return x.unit + ' (' + labelStatus(x.u) + ')'; }).join(', ')) + '</b>. Selesaikan lebih dulu.</div></div>' : '') +
      '<div class="tools"><button class="btn primary" type="button" data-us-kunci' + (tunggu.length ? ' disabled title="Masih ada usulan fakultas yang diproses"' : '') + '>Selesai &amp; Kunci</button></div>';
  } else if (sa && u.status === 'disetujui'){
    aksi = '<div class="form"><label class="f" for="usNo">No. Revisi SAKTI / No. surat usulan<input type="text" id="usNo" value="' + esc(u.no_revisi) + '" placeholder="mis. No-B-449/In.16/KPA/12/2026"></label></div>' +
      '<div class="tools" style="margin-top:8px"><button class="btn primary" type="button" data-us-norev>Catat: sudah diinput ke SAKTI</button></div>' +
      '<details class="us-batal-setuju" style="margin-top:12px"><summary>Perlu perbaikan sebelum input SAKTI?</summary><p class="note">Kunci dibuka: DIPA Usulan dapat direvisi lagi dan usulan fakultas yang disetujui dilepas dari penggabungan (tetap Disetujui).</p>' +
      '<label class="f" for="usBukaKunci">Alasan (wajib)<textarea id="usBukaKunci" rows="2" maxlength="2000"></textarea></label><div class="tools" style="margin-top:8px"><button class="btn danger" type="button" data-us-bukakunci>Buka kunci</button></div></details>';
  } else if (sa && u.status === 'diinput_sakti'){
    aksi = '<div class="form"><label class="f" for="usNo">No. Revisi SAKTI / No. surat usulan<input type="text" id="usNo" value="' + esc(u.no_revisi) + '"></label></div><div class="tools" style="margin-top:8px"><button class="btn" type="button" data-us-norev>Perbarui No. Revisi</button></div>' +
      kotakTolakDjpb() + cocokRKK(d);
  } else if (u.status === 'diinput_sakti') aksi = cocokRKK(d);
  return '<div class="page-sec grid">' + kartu1 + kartu2 + '<div class="two eq">' + card('us-aksi', 'Tindakan', aksi ? '' : 'Hanya dapat dilihat.', aksi, '') + card('us-riwayat', 'Riwayat', '', logHtml(d), '') + '</div></div>' + ikat();
}
/* lembar disposisi: centang & catatan setiap jenjang */
function lembarDispo(d){
  if (!d.dispo || !d.dispo.length) return '';
  return card('us-dispo', 'Lembar disposisi', 'Catatan setiap jenjang pimpinan, terbaru di bawah.', '<div class="tbl"><table><thead><tr><th>Jenjang</th><th>Disposisi</th><th>Catatan</th><th>Oleh</th><th>Waktu</th></tr></thead><tbody>' +
    d.dispo.map(function(x){ return '<tr><td><b>' + esc(namaTahap(x.tahap)) + '</b></td><td>' + (x.aksi === 'teruskan' ? '☑ Setuju → ' + esc(x.ke) : '<span class="neg">Dikembalikan ke fakultas</span>') + (x.izin ? '<br><span class="pill st-good ag-bl"><i></i>Izin pergeseran dibatasi</span>' : '') + '</td>' +
      '<td>' + esc(x.catatan || '—') + '</td><td>' + esc(x.email) + (x.atas_nama ? '<br><span class="note">atas nama (Admin Utama)</span>' : '') + '</td><td>' + esc(String(x.waktu).slice(0, 16).replace('T', ' ')) + '</td></tr>'; }).join('') + '</tbody></table></div>', '');
}
/* navigasi antrean di detail: ‹ Sebelumnya · 2 dari 5 · Berikutnya › */
function navAntrean(id){
  if (!modeKelola() || !U.list) return '';
  var a = antreanSaya(U.list).map(function(u){ return u.id; }), i = a.indexOf(id);
  if (i < 0) return '';
  KT.urut = a;
  return '<div class="pt-nav noprint"><button class="btn" type="button" data-us-buka="' + (a[i - 1] || '') + '"' + (i ? '' : ' disabled') + '>‹ Sebelumnya</button><span>Antrean <b>' + (i + 1) + '</b> dari ' + a.length + '</span>' +
    '<button class="btn" type="button" data-us-buka="' + (a[i + 1] || '') + '"' + (i < a.length - 1 ? '' : ' disabled') + '>Berikutnya ›</button></div>';
}
function lampiranHtml(u, jenis, judul, ket, accept, bisa, wajib){
  var path = u[jenis + '_path'], nama = u[jenis + '_nama'];
  return '<div class="pj-lamp"><div class="pj-lamp-t"><b>' + judul + (wajib ? ' <span class="neg" title="Wajib">*</span>' : '') + '</b><span class="note">' + ket + '</span></div><div class="pj-lamp-isi">' +
    (path ? '<button class="btn" type="button" data-pj-lihat="' + esc(path) + '" data-nama="' + esc(nama) + '">' + esc(nama || 'Lihat berkas') + ' · ' + ukuran(u[jenis + '_ukuran']) + '</button>' : '<span class="note">Belum ada berkas</span>') +
    (bisa ? '<label class="btn">' + (path ? 'Ganti' : 'Pilih berkas') + '<input type="file" class="sr-only" accept="' + accept + '" data-pj-unggah="' + jenis + '"></label>' + (path ? '<button class="btn" type="button" data-pj-buang="' + jenis + '">Hapus</button>' : '') : '') +
    '</div></div>';
}
function renderPengajuanForm(){
  if (U.detail.u.gabungan) return renderGabungan(U.detail);
  var d = U.detail, u = d.u, adminP = bisaKelola(), pemilikU = u.dibuat_email === sess().email, bisa = bisaUbahPj(u), f = formPj(u), wajib = wajibSurat(u);
  if (pemilikU) tandaiUsulanDilihat(u.id, u.status, u.tahap);
  var draf = u.status === 'draf' || u.status === 'dikembalikan';
  if (draf && !U.jenis[u.id]){ U.jenis[u.id] = 'muat'; SB.jenisUsulan(u.id).then(function(j){ U.jenis[u.id] = j; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); }).catch(function(){ U.jenis[u.id] = []; }); }
  if (U.templat === undefined){ U.templat = null; SB.templatSurat().then(function(t){ U.templat = t || false; if (HAL_USULAN.indexOf(S.page) >= 0 || S.page === 'konsol-revisi') keepScroll(); }).catch(function(){ U.templat = false; }); }
  var jenis = draf ? (Array.isArray(U.jenis[u.id]) ? U.jenis[u.id] : null) : (u.jenis_revisi || []);
  var selisih = (u.pagu_usulan || 0) - (u.pagu_awal || 0), kembali = d.log.filter(function(l){ return l.aksi === 'dikembalikan'; }).pop();
  if (modeKelola() && !U.list) muatDaftar();
  var info = '<div class="us-info"><div><span class="note">Status</span>' + pillU(u) + '</div>' +
    '<div><span class="note">Unit</span><b>' + esc(namaUnit(u)) + '</b></div>' +
    (u.status === 'diajukan' ? '<div><span class="note">Posisi sejak</span><b>' + esc(String(u.tahap_sejak || u.diajukan_pada || '').slice(0, 16).replace('T', ' ')) + '</b></div>' : '') +
    '<div><span class="note">Histori awal</span><b>DIPA – Revisi ke ' + ((u.revisi_ke || 1) - 1) + '</b></div>' +
    '<div><span class="note">Pagu DIPA unit</span><b>Rp ' + rp(u.pagu_awal) + '</b></div>' +
    '<div><span class="note">Pagu usulan</span><b>Rp ' + rp(u.pagu_usulan) + '</b></div>' +
    '<div><span class="note">Selisih</span><b class="' + (selisih ? 'neg' : 'pos') + '">' + (selisih ? tanda(selisih) : 'Rp 0 · seimbang') + '</b></div>' +
    '<div><span class="note">Baris perubahan</span><b>' + d.baris.length + '</b></div>' +
    (u.diajukan_pada ? '<div><span class="note">Dikirim</span><b>' + esc(String(u.diajukan_pada).slice(0, 16).replace('T', ' ')) + '</b></div>' : '') +
    (u.no_revisi ? '<div><span class="note">No. Revisi SAKTI</span><b>' + esc(u.no_revisi) + '</b></div>' : '') + '</div>';
  var catatanKembali = u.status === 'dikembalikan' && kembali ? '<div class="status-box s-err"><div><b>' + (String(kembali.catatan || '').indexOf('Ditolak Kanwil DJPb') === 0 ? 'Dibuka kembali untuk diperbaiki' : 'Dikembalikan untuk diperbaiki') + '</b> · ' + esc(String(kembali.waktu).slice(0, 16).replace('T', ' ')) + '<br>' + esc(kembali.catatan || '') + '</div></div>' : '';
  var perU = infoPeriode(u.tahun, u.kategori, u.unit), tutupU = !bebasPeriode() && u.status === 'draf' && perU && !perU.buka;
  var kurang = U.kurang[u.id];
  var kotakKurang = kurang && kurang.length && draf ? '<div class="status-box s-err" id="pjKurang"><div><b>Belum dapat dikirim — lengkapi dulu:</b><ul class="us-list">' + kurang.map(function(x){ return '<li>' + esc(x) + '</li>'; }).join('') + '</ul></div></div>' : '';
  var jenisHtml = '<div class="pj-jenis"><span class="note">Jenis revisi ' + (draf ? '(terdeteksi otomatis dari rincian di Belanja Redesain)' : '') + '</span>' +
    (jenis == null ? '<p class="note">Mendeteksi…</p>' : !jenis.length ? '<p class="note">Belum ada perubahan rincian.</p>' : '<ul class="us-list">' + jenis.map(function(x){ return '<li>' + esc(x) + '</li>'; }).join('') + '</ul>') + '</div>';
  var tombolRd = '<div class="tools"><button class="btn" type="button" data-us-' + (bisa ? 'redesain' : 'lihat') + '="' + u.id + '">' + (bisa ? 'Edit di Belanja Redesain' : 'Lihat di Belanja Redesain') + '</button>' +
    '<button class="btn" type="button" data-us-matriks="pdf">Matriks (PDF)</button><button class="btn" type="button" data-us-matriks="xlsx">Matriks (Excel)</button><button class="btn" type="button" data-pj-konsep>Konsep RKK menjadi (Excel)</button></div>';
  var kartu1 = navAntrean(u.id) + card('pj-info', 'Pengajuan Revisi — ' + esc(u.judul), 'TA ' + u.tahun + ' · usulan #' + u.id + '. Rincian anggaran diubah di Belanja Redesain; tab ini untuk surat usulan, lampiran, dan pengiriman.',
    catatanKembali + info + (tutupU ? kotakPeriode(perU, namaUnit(u)) : '') + kotakKurang + (u.hasil_periksa && (draf || u.status === 'diajukan') ? kotakPeriksa(u.hasil_periksa, u) : '') + jenisHtml + tombolRd,
    '<button class="btn" type="button" data-us-ke="daftar">' + (modeKelola() ? '‹ Pemeriksaan revisi' : 'Riwayat usulan') + '</button>');
  var dis = bisa ? '' : ' disabled';
  var isian = '<div class="form pj-form">' + FIELD.map(function(x){
      return '<label class="f' + (x[0] === 'perihal' ? ' pj-lebar' : '') + '" for="pj_' + x[0] + '">' + x[1] + '<input type="text" id="pj_' + x[0] + '" data-pj="' + x[0] + '" maxlength="' + x[3] + '"' + (/nip|hp/.test(x[0]) ? ' inputmode="numeric"' : '') + ' value="' + esc(f[x[0]]) + '" placeholder="' + esc(x[2]) + '"' + dis + '></label>'; }).join('') +
    '<label class="f pj-lebar" for="pj_alasan">Keterangan / alasan revisi<textarea id="pj_alasan" data-pj="alasan" rows="4" maxlength="5000" placeholder="Jelaskan latar belakang dan tujuan pergeseran anggaran."' + dis + '>' + esc(f.alasan) + '</textarea></label></div>';
  var kartu2 = card('pj-surat', 'Data surat usulan' + (wajib ? '' : ' (tidak wajib)'), wajib ? 'Isian ini tercantum pada surat usulan dan matriks. Pimpinan unit diisi manual.' :
    'Usulan ini dibentuk Admin Utama / Admin perencanaan: isian surat boleh dikosongkan. Keterangan / alasan revisi tetap wajib.', isian, '');
  var templat = U.templat ? '<div class="pj-lamp"><div class="pj-lamp-t"><b>Templat surat usulan</b><span class="note">Disediakan Admin perencanaan. Unduh, isi, tanda tangani, lalu unggah sebagai PDF.</span></div><div class="pj-lamp-isi"><button class="btn" type="button" data-pj-lihat="' + esc(U.templat.path) + '" data-nama="' + esc(U.templat.nama) + '">Unduh ' + esc(U.templat.nama) + '</button></div></div>' :
    U.templat === false ? '<div class="pj-lamp"><div class="pj-lamp-t"><b>Templat surat usulan</b><span class="note">Belum disediakan Admin perencanaan.</span></div></div>' : '';
  /* TOR/KAK wajib bila usulan memuat kegiatan baru (sub komponen baru), sama dengan pemeriksaan kirim_usulan */
  var kegBaru = (jenis || []).indexOf('Penambahan sub komponen baru') >= 0, wajibTor = wajib && kegBaru;
  var kartu3 = card('pj-lamp', 'Lampiran', (wajib ? 'Surat usulan wajib (PDF, maks. 10 MB).' : 'Surat usulan tidak wajib untuk usulan Admin Utama / Admin perencanaan.') + ' TOR/KAK wajib untuk kegiatan baru (sub komponen baru). Dokumen pendukung bila ada (PDF/ZIP, maks. 20 MB).',
    templat + lampiranHtml(u, 'surat', 'Surat usulan', wajib ? 'PDF · maks. 10 MB · ditandatangani Dekan / pimpinan unit' : 'Tidak wajib · PDF · maks. 10 MB', '.pdf,application/pdf', bisa, wajib) +
    lampiranHtml(u, 'tor', 'TOR / KAK', (wajibTor ? 'Wajib — usulan memuat kegiatan baru (sub komponen baru)' : 'Wajib bila ada kegiatan baru (sub komponen baru)') + ' · PDF · maks. 10 MB', '.pdf,application/pdf', bisa, wajibTor) +
    lampiranHtml(u, 'pendukung', 'Dokumen pendukung', 'PDF atau ZIP · maks. 20 MB · mis. RAB, rincian harga, data dukung', '.pdf,.zip,application/pdf,application/zip', bisa, false), '');
  var aksi = '';
  if (bisa) aksi = '<p class="note"><b>Validasi</b> memeriksa rincian terhadap aturan revisi. <b>Approve &amp; Kirim</b> (persetujuan Dekan dengan surat bertanda tangan) memeriksa ' + (wajib ? 'isian, surat usulan,' : 'keterangan') + ' dan aturan revisi; bila valid, usulan masuk disposisi pimpinan dan tidak dapat diubah sampai dikembalikan.</p>' +
    '<div class="tools"><button class="btn" type="button" data-us-validasi>Validasi</button><button class="btn" type="button" data-pj-simpan>' + (f.kotor ? 'Simpan isian' : 'Simpan') + '</button>' +
    '<button class="btn danger" type="button" data-us-batal="' + u.id + '" data-judul="' + esc(u.judul) + '">Batalkan usulan</button>' +
    '<button class="btn primary" type="button" data-pj-kirim' + (tutupU ? ' disabled title="Periode revisi sedang ditutup"' : '') + '>Approve &amp; Kirim</button></div>';
  else if (u.status === 'diajukan' && (kotakDispo(u) || kotakProses(u))) aksi = kotakDispo(u) + kotakProses(u);
  else if (punya('sakti') && (u.status === 'disetujui' || u.status === 'diinput_sakti'))
    aksi = '<div class="form"><label class="f" for="usNo">No. Revisi SAKTI<input type="text" id="usNo" value="' + esc(u.no_revisi) + '" placeholder="mis. 2026.307740.015"></label></div>' +
      '<div class="tools" style="margin-top:8px"><button class="btn primary" type="button" data-us-norev>' + (u.status === 'disetujui' ? 'Catat: sudah diinput ke SAKTI' : 'Perbarui No. Revisi') + '</button></div>' +
      (u.status === 'disetujui' && punya('setujui') ? kotakBatalSetuju() : '');
  else if (punya('setujui') && u.status === 'disetujui') aksi = kotakBatalSetuju();
  else if (u.status === 'diajukan') aksi = '<p class="note">Usulan sedang <b>' + esc(labelStatus(u)) + '</b>' + (u.tahap_sejak ? ' sejak ' + esc(String(u.tahap_sejak).slice(0, 16).replace('T', ' ')) : '') + '.</p>';
  if (punya('setujui') && u.status === 'diinput_sakti') aksi += kotakTolakDjpb();
  if (u.status === 'diinput_sakti') aksi += cocokRKK(d);
  return '<div class="page-sec grid' + (modeKelola() ? ' pj-kelola' : '') + '">' + kartu1 + kartu2 + kartu3 + lembarDispo(d) +
    '<div class="two eq">' + card('us-aksi', 'Tindakan', aksi ? '' : 'Tidak ada tindakan untuk Anda pada status ini.', aksi, '') + card('us-riwayat', 'Riwayat', '', logHtml(d), '') + '</div></div>' + ikat();
}
/* muat ulang setelah tindakan; isian yang belum disimpan tetap dipertahankan */
function segarkanPj(){ document.dispatchEvent(new Event('usulan-berubah')); U.detail = null; U.list = null; HS.v = null; MO.data = null; delete U.jenis[U.id]; muatNotifUsulan(); keepScroll(); }
function bindPengajuan(pg, on){
  [].forEach.call(pg.querySelectorAll('[data-pj]'), function(el){
    el.oninput = function(){ var f = U.form[U.id]; if (!f) return; f[el.getAttribute('data-pj')] = el.value; if (!f.kotor){ f.kotor = true; var b = pg.querySelector('[data-pj-simpan]'); if (b) b.textContent = 'Simpan isian'; } };
  });
  on('[data-us-lihat]', function(el){ document.dispatchEvent(new CustomEvent('lihat-redesain', { detail: +el.getAttribute('data-us-lihat') })); });
  on('[data-pj-lihat]', function(el){
    var w = window.open('', '_blank');
    SB.urlBerkas(el.getAttribute('data-pj-lihat'), el.getAttribute('data-nama')).then(function(url){ if (w) w.location = url; else location.href = url; })
      .catch(function(e){ if (w) w.close(); toast(errMsg(e), 'err', 'Berkas tidak dapat dibuka'); });
  });
  on('[data-pj-simpan]', function(el){
    var f = U.form[U.id]; el.disabled = true;
    SB.simpanPengajuan(U.id, dataPj(f)).then(function(){ f.kotor = false; toast('Isian surat usulan disimpan.', 'ok', 'Tersimpan'); segarkanPj(); })
      .catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Belum tersimpan'); });
  });
  on('[data-pj-kirim]', function(el){
    var id = U.id, f = U.form[id], judul = U.detail.u.judul;
    tanya({ judul: 'Approve & kirim ' + judul + '?', pesan: 'Pastikan surat usulan sudah ditandatangani Dekan. Isian, surat, dan aturan revisi diperiksa lebih dulu; bila valid, usulan masuk disposisi pimpinan dan tidak dapat diubah sampai dikembalikan.', ya: 'Approve & Kirim' }).then(function(ya){
      if (!ya) return; el.disabled = true;
      (f && f.kotor ? SB.simpanPengajuan(id, dataPj(f)).then(function(){ f.kotor = false; }) : Promise.resolve()).then(function(){ return SB.kirimUsulan(id); }).then(function(r){
        if (!r.ok){ U.kurang[id] = r.kurang || []; el.disabled = false; segarkanPj(); toast('Masih ada ' + U.kurang[id].length + ' hal yang perlu dilengkapi. Lihat daftarnya di bagian atas.', 'err', 'Belum dapat dikirim'); return; }
        delete U.kurang[id]; delete U.form[id]; segarkanPj(); window.scrollTo(0, 0);
        toast(judul + ' dikirim. Posisi sekarang: ' + namaTahap(r.tahap) + '.', 'ok', 'Usulan dikirim');
      }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal mengirim'); });
    });
  });
  [].forEach.call(pg.querySelectorAll('[data-pj-unggah]'), function(el){
    el.onchange = function(){
      var file = el.files && el.files[0], jenis = el.getAttribute('data-pj-unggah'); if (!file) return;
      var ext = file.name.toLowerCase().split('.').pop(), batas = jenis === 'pendukung' ? 20 : 10;
      var bolehExt = jenis === 'pendukung' ? ['pdf', 'zip'] : ['pdf'];
      el.value = '';
      if (bolehExt.indexOf(ext) < 0){ toast(({ surat: 'Surat usulan harus berformat PDF.', tor: 'TOR/KAK harus berformat PDF.' })[jenis] || 'Dokumen pendukung harus berformat PDF atau ZIP.', 'err', 'Format tidak sesuai'); return; }
      if (file.size > batas * 1048576){ toast('Ukuran ' + file.name + ' ' + ukuran(file.size) + ', melebihi batas ' + batas + ' MB.', 'err', 'Berkas terlalu besar'); return; }
      var lbl = el.parentNode; lbl.classList.add('disabled'); lbl.firstChild.textContent = 'Mengunggah…';
      SB.unggahBerkasUsulan(U.id, jenis, file).then(function(){ toast(file.name + ' terunggah.', 'ok', ({ surat: 'Surat usulan', tor: 'TOR / KAK' })[jenis] || 'Dokumen pendukung'); segarkanPj(); })
        .catch(function(e){ lbl.classList.remove('disabled'); lbl.firstChild.textContent = 'Pilih berkas'; toast(errMsg(e), 'err', 'Gagal mengunggah'); });
    };
  });
  on('[data-pj-buang]', function(el){
    var jenis = el.getAttribute('data-pj-buang');
    tanya({ judul: 'Hapus ' + (({ surat: 'surat usulan', tor: 'TOR/KAK' })[jenis] || 'dokumen pendukung') + '?', pesan: 'Berkas dihapus dari usulan ini.', ya: 'Hapus', bahaya: true }).then(function(ya){
      if (!ya) return; el.disabled = true;
      SB.hapusBerkasUsulan(U.id, jenis).then(function(){ toast('Berkas dihapus.', 'ok', 'Lampiran'); segarkanPj(); }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal menghapus'); });
    });
  });
  on('[data-pj-konsep]', function(el){ unduhKonsep(el); });
  /* templat surat (Admin perencanaan, di Kelola Usulan Revisi) */
  var tp = $('pjTemplat');
  if (tp) tp.onchange = function(){
    var file = tp.files && tp.files[0]; if (!file) return; tp.value = '';
    var ext = file.name.toLowerCase().split('.').pop();
    if (['pdf', 'doc', 'docx'].indexOf(ext) < 0){ toast('Templat harus berformat PDF, DOC, atau DOCX.', 'err', 'Format tidak sesuai'); return; }
    if (file.size > 10 * 1048576){ toast('Ukuran templat maksimal 10 MB.', 'err', 'Berkas terlalu besar'); return; }
    SB.unggahTemplat(file, U.templat && U.templat.path).then(function(t){ U.templat = t; toast(file.name + ' tersedia untuk fakultas/unit.', 'ok', 'Templat surat diunggah'); keepScroll(); })
      .catch(function(e){ toast(errMsg(e), 'err', 'Gagal mengunggah templat'); });
  };
  on('[data-pj-templat-hapus]', function(){
    tanya({ judul: 'Hapus templat surat usulan?', pesan: 'Fakultas/unit tidak lagi dapat mengunduh templat.', ya: 'Hapus', bahaya: true }).then(function(ya){
      if (!ya) return; SB.hapusTemplat(U.templat && U.templat.path).then(function(){ U.templat = false; toast('Templat dihapus.', 'ok', 'Templat surat'); keepScroll(); }).catch(function(e){ toast(errMsg(e), 'err', 'Gagal menghapus'); });
    });
  });
}
function kartuTemplat(){
  if (U.templat === undefined){ U.templat = null; SB.templatSurat().then(function(t){ U.templat = t || false; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); }).catch(function(){ U.templat = false; }); }
  var t = U.templat;
  var isi = '<div class="pj-lamp"><div class="pj-lamp-t"><b>Templat surat usulan revisi</b><span class="note">PDF/DOC/DOCX · maks. 10 MB · tampil di tab Pengajuan Revisi fakultas/unit.</span></div><div class="pj-lamp-isi">' +
    (t ? '<button class="btn" type="button" data-pj-lihat="' + esc(t.path) + '" data-nama="' + esc(t.nama) + '">' + esc(t.nama) + '</button>' : '<span class="note">' + (t === null ? 'Memuat…' : 'Belum diunggah') + '</span>') +
    '<label class="btn">' + (t ? 'Ganti' : 'Unggah templat') + '<input type="file" class="sr-only" id="pjTemplat" accept=".pdf,.doc,.docx"></label>' +
    (t ? '<button class="btn" type="button" data-pj-templat-hapus>Hapus</button>' : '') + '</div></div>';
  return card('us-templat', 'Templat surat usulan', '', isi, '');
}
/* Konsep RKK menjadi: seluruh rincian anggaran unit setelah revisi (salinan kerja usulan) */
function unduhKonsep(btn){
  var d = U.detail, u = d.u; btn.disabled = true;
  SB.salinan(u.id).then(function(rows){
    var ubah = {}; d.baris.forEach(function(b){ if (b.aksi === 'ubah' && b.anggaran_id) ubah[b.anggaran_id] = 1; });
    var tot = rows.reduce(function(a, r){ return a + r.jumlah; }, 0);
    var aoa = [['KONSEP RKK MENJADI — ' + u.judul], [String((BOOT && BOOT.satker) || '') + ' · ' + namaUnit(u) + ' · TA ' + u.tahun],
      ['Basis DIPA – Revisi ke ' + ((u.revisi_ke || 1) - 1) + ' · Pagu DIPA unit Rp ' + rp(u.pagu_awal) + ' · Pagu usulan Rp ' + rp(tot) + ' · Status ' + ((ST[u.status] || [0, u.status])[1])], [],
      ['Program', 'Kegiatan', 'KRO', 'RO', 'Komponen', 'Sub komponen', 'Uraian sub komponen', 'Akun', 'Uraian akun', 'SD', 'Header 1', 'Header 2', 'Uraian detail', 'Volume', 'Satuan', 'Harga satuan', 'Jumlah', 'Keterangan']];
    rows.forEach(function(r){ aoa.push([r.prog, r.keg, r.kro, r.ro, r.komp, r.sub, r.sub_n || '', r.akun, r.akun_n || '', sumberNama(r.sumber), r.judul || '', r.judul2 || '', r.uraian, r.volume, r.satuan, r.harga, r.jumlah, r.anggaran_id == null ? 'Baru' : ubah[r.anggaran_id] ? 'Diubah' : '']); });
    aoa.push(['', '', '', '', '', '', '', '', '', '', '', '', 'JUMLAH', '', '', '', tot, '']);
    var ws = XLSX.utils.aoa_to_sheet(aoa);
    ws['!cols'] = [{ wch: 10 }, { wch: 8 }, { wch: 6 }, { wch: 6 }, { wch: 8 }, { wch: 10 }, { wch: 30 }, { wch: 8 }, { wch: 30 }, { wch: 6 }, { wch: 24 }, { wch: 24 }, { wch: 40 }, { wch: 8 }, { wch: 10 }, { wch: 14 }, { wch: 16 }, { wch: 10 }];
    var wb = XLSX.utils.book_new(); XLSX.utils.book_append_sheet(wb, ws, 'RKK menjadi'); XLSX.writeFile(wb, 'Konsep-RKK-Menjadi-' + u.id + '.xlsx');
    btn.disabled = false;
  }).catch(function(e){ btn.disabled = false; toast(errMsg(e), 'err', 'Konsep gagal dibuat'); });
}

/* ================= periode revisi fakultas/unit ================= */
var PR = { list: undefined, units: null };
function muatPeriode(){
  if (PR.list !== undefined) return; PR.list = null;
  if (!KT.alur) SB.alurDisposisi().then(function(a){ KT.alur = a; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); }).catch(function(){});
  SB.periodeRevisi().then(function(l){ PR.list = l; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); })
    .catch(function(){ PR.list = []; if (HAL_USULAN.indexOf(S.page) >= 0) keepScroll(); });
}
function stPeriode(p){ var n = Date.now(); return p.ditutup_pada ? 'ditutup' : n < Date.parse(p.mulai) ? 'jadwal' : n >= Date.parse(p.selesai) ? 'selesai' : 'buka'; }
var ST_PR = { buka: ['st-good', 'Dibuka'], jadwal: ['st-info', 'Dijadwalkan'], selesai: ['st-draf', 'Selesai'], ditutup: ['st-draf', 'Ditutup lebih awal'] };
function untukUnit(p, kat, unit){ return p.semua || (p.cakupan || []).some(function(c){ return c.kategori === (kat || '') && (c.unit || '') === (unit || ''); }); }
function waktu(t){ return new Date(t).toLocaleString('id-ID', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' }); }
/* { buka, p (periode terbuka), next (periode terjadwal berikutnya) } untuk unit pada TA; null bila belum dimuat */
function infoPeriode(tahun, kat, unit){
  if (PR.list === undefined) muatPeriode();
  if (!PR.list) return null;
  if (taTutup()) return { buka: false, p: null, next: null, nextTw: '' };
  var milik = PR.list.filter(function(p){ return p.tahun === tahun && untukUnit(p, kat, unit); });
  var b = milik.filter(function(p){ return stPeriode(p) === 'buka'; }).sort(function(a, c){ return a.selesai < c.selesai ? 1 : -1; })[0];
  /* periode triwulan otomatis (tanggal 1–7 awal triwulan) */
  var tw = periodeAktif(KT.alur ? KT.alur.triwulan : true, []);
  if (!b && tw.buka && +tahun === new Date().getFullYear()) b = { nama: tw.nama, selesai: tw.sampai, catatan: '' };
  var j = milik.filter(function(p){ return stPeriode(p) === 'jadwal'; }).sort(function(a, c){ return a.mulai < c.mulai ? -1 : 1; })[0];
  return { buka: !!b, p: b || null, next: j || null, nextTw: tw.next || '' };
}
function kotakPeriode(per, nama){
  if (taTutup()) return '<div class="status-box us-telaah">🔒 TA ' + BOOT.ta + ' sudah ditutup (tutup buku 31 Desember ' + BOOT.ta + '). Usulan revisi tidak dapat dibuat, diubah, atau dikirim lagi — hanya dapat dilihat.</div>';
  if (bebasPeriode()) return '<p class="note pr-sa">' + (isPengelola() ? 'Admin Utama' : 'Admin perencanaan') + ' dapat membentuk, mengedit, dan mengirim usulan kapan saja, di luar periode revisi.</p>';
  if (!per) return '';
  if (per.buka) return '<div class="status-box s-ok">Periode revisi dibuka: <b>' + esc(per.p.nama) + '</b>, sampai ' + esc(waktu(per.p.selesai)) + '.' + (per.p.catatan ? ' ' + esc(per.p.catatan) : '') + '</div>';
  return '<div class="status-box us-telaah"><div>Periode revisi untuk <b>' + esc(nama || 'unit Anda') + '</b> sedang ditutup. Revisi dibuka setiap awal triwulan tanggal 1–7' + (per.nextTw ? ' (berikutnya: <b>' + esc(per.nextTw) + '</b>)' : '') + ', atau melalui periode khusus yang dibuka Admin Utama' +
    (per.next ? ': <b>' + esc(per.next.nama) + '</b>, mulai ' + esc(waktu(per.next.mulai)) + '.' : '.') + ' Usulan yang dikembalikan tetap dapat diperbaiki dan dikirim ulang.</div></div>';
}
function cakupanLabel(p){
  if (p.semua) return 'Semua fakultas & unit';
  var c = (p.cakupan || []).map(function(x){ return x.unit || x.kategori; });
  return c.length > 4 ? c.slice(0, 4).join(', ') + ' +' + (c.length - 4) + ' lainnya' : c.join(', ');
}
function kartuPeriode(){
  muatPeriode();
  if (!PR.list) return card('us-periode', 'Periode revisi fakultas/unit', '', '<div class="loading">Memuat periode revisi…</div>', '');
  var buka = PR.list.filter(function(p){ return stPeriode(p) === 'buka'; });
  var tw = periodeAktif(KT.alur ? KT.alur.triwulan : true, []);
  var ring = (tw.buka ? '<div class="status-box s-ok"><div><b>Periode triwulan dibuka otomatis:</b> ' + esc(tw.nama) + '</div></div>' : '') +
    (buka.length ? '<div class="status-box s-ok"><div><b>Periode khusus dibuka:</b> ' + buka.map(function(p){ return esc(p.nama) + ' (' + esc(cakupanLabel(p)) + ', sampai ' + esc(waktu(p.selesai)) + ')'; }).join('; ') + '</div></div>' : '') +
    (!tw.buka && !buka.length ? '<div class="status-box us-telaah">Revisi fakultas/unit sedang <b>ditutup</b>.' + (tw.next ? ' Periode triwulan berikutnya: <b>' + esc(tw.next) + '</b>.' : ' Periode triwulan otomatis dimatikan.') + ' Admin Utama dapat membuka periode khusus kapan saja dengan alasan kebijakan internal.</div>' : '');
  var tabel = !PR.list.length ? '<p class="note">Belum ada periode revisi.</p>' :
    '<div class="tbl"><table><thead><tr><th>Periode</th><th>TA</th><th>Mulai</th><th>Selesai</th><th>Cakupan</th><th>Status</th><th></th></tr></thead><tbody>' +
    PR.list.slice(0, 12).map(function(p){ var st = stPeriode(p), x = ST_PR[st];
      return '<tr><td><b>' + esc(p.nama) + '</b>' + (p.catatan ? '<br><span class="note">' + esc(p.catatan) + '</span>' : '') + '</td><td>' + p.tahun + '</td><td>' + esc(waktu(p.mulai)) + '</td><td>' + esc(waktu(p.ditutup_pada || p.selesai)) + '</td>' +
        '<td>' + esc(cakupanLabel(p)) + '</td><td><span class="pill ' + x[0] + '"><i></i>' + x[1] + '</span></td><td class="row-actions">' +
        '<button class="btn" type="button" data-pr-ubah="' + p.id + '">' + (st === 'buka' || st === 'jadwal' ? 'Ubah' : 'Buka kembali') + '</button>' +
        (st === 'buka' ? '<button class="btn danger" type="button" data-pr-tutup="' + p.id + '">Tutup sekarang</button>' : '') +
        (st === 'jadwal' ? '<button class="btn" type="button" data-pr-hapus="' + p.id + '">Hapus</button>' : '') + '</td></tr>'; }).join('') + '</tbody></table></div>';
  return card('us-periode', 'Periode revisi fakultas/unit', 'Periode normal: triwulan, tanggal 1–7 awal triwulan. Periode khusus: kapan saja karena kebijakan internal. Saat periode dibuka, <b>DIPA Usulan</b> seluruh satker langsung terbentuk.',
    ring + '<h3 class="eyebrow" style="margin:14px 0 6px">Daftar periode</h3>' + tabel,
    '<div class="tools"><button class="btn primary" type="button" data-pr-tw>Buka ' + esc(triwulanBerikut().nama) + '</button><button class="btn" type="button" data-pr-baru>Buka periode khusus</button></div>');
}
/* triwulan terdekat: yang sedang berjalan (tanggal 1–7) atau triwulan berikutnya */
function triwulanBerikut(){
  var k = new Date(), m = k.getMonth(), y = k.getFullYear(), q = m % 3 === 0 && k.getDate() <= 7 ? m / 3 : Math.floor(m / 3) + 1;
  if (q > 3){ q = 0; y++; }
  var R4 = ['I', 'II', 'III', 'IV'], B = ['Januari', 'April', 'Juli', 'Oktober'];
  return { nama: 'Revisi Triwulan ' + R4[q] + ' TA ' + y, tahun: y, mulai: new Date(y, q * 3, 1, 0, 0), selesai: new Date(y, q * 3, 7, 23, 59), catatan: 'Revisi rutin triwulan ' + R4[q] + ' (1–7 ' + B[q] + ' ' + y + ').' };
}
function nilaiLokal(t){ var d = new Date(t), z = function(n){ return (n < 10 ? '0' : '') + n; }; return d.getFullYear() + '-' + z(d.getMonth() + 1) + '-' + z(d.getDate()) + 'T' + z(d.getHours()) + ':' + z(d.getMinutes()); }
function formPeriode(p, tw){
  if (!PR.units){
    SB.paguUnitVersi().then(function(l){ var m = {}; PR.units = []; l.forEach(function(x){ var k = (x.kategori || '') + '|' + (x.unit || ''); if (!m[k]){ m[k] = 1; PR.units.push({ kategori: x.kategori || '', unit: x.unit || '' }); } });
      PR.units.sort(function(a, b){ return (a.kategori + a.unit) < (b.kategori + b.unit) ? -1 : 1; }); formPeriode(p, tw); }).catch(function(e){ toast(errMsg(e), 'err', 'Daftar unit gagal dimuat'); });
    return;
  }
  var kini = new Date(), th = p ? p.tahun : tw ? tw.tahun : kini.getFullYear();
  var akhir = tw ? tw.selesai : new Date(kini.getTime() + 14 * 864e5); if (!tw) akhir.setHours(23, 59, 0, 0);
  if (tw) kini = tw.mulai;
  var cak = {}; (p && !p.semua ? p.cakupan : []).forEach(function(c){ cak[c.kategori + '|' + (c.unit || '')] = 1; });
  var kel = {}; PR.units.forEach(function(x){ (kel[x.kategori] = kel[x.kategori] || []).push(x); });
  var daftar = Object.keys(kel).map(function(k){ return '<fieldset class="pr-kel"><legend>' + esc(k || '—') + '</legend>' + kel[k].map(function(x){ var key = x.kategori + '|' + x.unit;
    return '<label class="chk"><input type="checkbox" data-pr-unit="' + esc(key) + '"' + (cak[key] ? ' checked' : '') + '><span>' + esc(x.unit || x.kategori) + '</span></label>'; }).join('') + '</fieldset>'; }).join('');
  var semua = !p || p.semua;
  openModal('<div class="modal-hd"><div><span class="note">Periode revisi fakultas/unit</span><h3>' + (p ? 'Ubah periode revisi' : tw ? 'Buka ' + esc(tw.nama) : 'Buka periode khusus') + '</h3></div><button type="button" class="icon" data-modal-close aria-label="Tutup"><svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6 6 18"/></svg></button></div>' +
    '<form id="prForm" class="rd-form pr-form" novalidate><div class="form">' +
    '<label class="f pj-lebar" for="prNama">Nama periode<input type="text" id="prNama" maxlength="120" value="' + esc(p ? p.nama : tw ? tw.nama : 'Revisi khusus TA ' + th) + '" placeholder="mis. Revisi Triwulan II TA 2026 / Revisi mendesak FTIK"></label>' +
    '<label class="f" for="prTahun">Tahun anggaran<input type="number" id="prTahun" min="2000" max="2100" value="' + th + '"></label>' +
    '<label class="f" for="prMulai">Mulai<input type="datetime-local" id="prMulai" value="' + nilaiLokal(p ? p.mulai : kini) + '"></label>' +
    '<label class="f" for="prSelesai">Selesai<input type="datetime-local" id="prSelesai" value="' + nilaiLokal(p && (stPeriode(p) === 'buka' || stPeriode(p) === 'jadwal') ? p.selesai : akhir) + '"></label></div>' +
    '<div class="pr-cak"><label class="chk"><input type="radio" name="prSemua" value="1"' + (semua ? ' checked' : '') + '><span>Semua fakultas &amp; unit (revisi terjadwal)</span></label>' +
    '<label class="chk"><input type="radio" name="prSemua" value="0"' + (semua ? '' : ' checked') + '><span>Fakultas/unit tertentu</span></label></div>' +
    '<div id="prDaftar" class="pr-daftar"' + (semua ? ' hidden' : '') + '>' + daftar + '</div>' +
    '<label class="f" for="prCatatan">Alasan dibuka (wajib, tampil di fakultas/unit)<textarea id="prCatatan" rows="2" maxlength="1000" placeholder="mis. Kebijakan internal: penyesuaian kegiatan wisuda.">' + esc(p ? p.catatan : tw ? tw.catatan : '') + '</textarea></label>' +
    '<div id="prMsg" class="status-box s-err" role="alert" hidden></div><div class="tools"><button type="submit" class="btn primary">' + (p ? 'Simpan' : 'Buka periode') + '</button><button type="button" class="btn" data-modal-close>Batal</button></div></form>');
  [].forEach.call(document.querySelectorAll('#modal [data-modal-close]'), function(x){ x.onclick = closeModal; });
  [].forEach.call(document.querySelectorAll('#modal [name=prSemua]'), function(r){ r.onchange = function(){ $('prDaftar').hidden = this.value === '1'; }; });
  $('prForm').onsubmit = function(e){
    e.preventDefault();
    var salah = function(m){ $('prMsg').textContent = m; $('prMsg').hidden = false; };
    var sm = document.querySelector('#modal [name=prSemua]:checked').value === '1';
    var pilih = [].map.call(document.querySelectorAll('#modal [data-pr-unit]:checked'), function(c){ var k = c.getAttribute('data-pr-unit').split('|'); return { kategori: k[0], unit: k[1] }; });
    var mulai = $('prMulai').value, selesai = $('prSelesai').value;
    if (!mulai || !selesai) return salah('Isi tanggal mulai dan selesai.');
    if (new Date(selesai) <= new Date(mulai)) return salah('Tanggal selesai harus sesudah tanggal mulai.');
    if (!sm && !pilih.length) return salah('Pilih minimal satu fakultas/unit.');
    if ($('prCatatan').value.trim().length < 5) return salah('Tuliskan alasan dibukanya periode khusus.');
    var tombol = this.querySelector('[type=submit]'); tombol.disabled = true;
    SB.aturPeriode(p ? p.id : null, { nama: $('prNama').value, tahun: +$('prTahun').value, mulai: new Date(mulai).toISOString(), selesai: new Date(selesai).toISOString(), semua: sm, cakupan: pilih, catatan: $('prCatatan').value })
      .then(function(r){ closeModal(); PR.list = undefined; KT.data = null; U.list = null; toast(p ? 'Periode revisi disimpan.' : 'Periode dibuka. ' + (r && r.judul ? r.judul + ' terbentuk dari DIPA terakhir.' : ''), 'ok', 'Periode revisi'); refresh(); })
      .catch(function(x){ tombol.disabled = false; salah(errMsg(x)); });
  };
}
function bindPeriode(pg, on){
  var cari = function(id){ return (PR.list || []).filter(function(p){ return p.id === id; })[0]; };
  on('[data-pr-baru]', function(){ formPeriode(null); });
  on('[data-pr-tw]', function(){ formPeriode(null, triwulanBerikut()); });
  on('[data-pr-ubah]', function(el){ formPeriode(cari(+el.getAttribute('data-pr-ubah'))); });
  on('[data-pr-tutup]', function(el){
    var p = cari(+el.getAttribute('data-pr-tutup'));
    tanya({ judul: 'Tutup ' + p.nama + ' sekarang?', pesan: 'Fakultas/unit tidak lagi dapat membentuk, mengubah, atau mengirim usulan draf. Usulan yang sudah dikirim tetap diproses; usulan yang dikembalikan tetap dapat diperbaiki.', ya: 'Tutup periode', bahaya: true }).then(function(ya){
      if (!ya) return; SB.tutupPeriode(p.id).then(function(){ PR.list = undefined; toast(p.nama + ' ditutup.', 'ok', 'Periode revisi'); keepScroll(); }).catch(function(e){ toast(errMsg(e), 'err', 'Gagal menutup'); });
    });
  });
  on('[data-pr-hapus]', function(el){
    var p = cari(+el.getAttribute('data-pr-hapus'));
    tanya({ judul: 'Hapus ' + p.nama + '?', pesan: 'Periode yang belum dimulai ini dihapus dari jadwal.', ya: 'Hapus', bahaya: true }).then(function(ya){
      if (!ya) return; SB.hapusPeriodeRevisi(p.id).then(function(){ PR.list = undefined; toast('Periode dihapus.', 'ok', 'Periode revisi'); keepScroll(); }).catch(function(e){ toast(errMsg(e), 'err', 'Gagal menghapus'); });
    });
  });
}
export function renderKelolaUsulan(){ return renderUsulan(); }
/* Konsol Super admin → Pengaturan Revisi: alur disposisi, aturan revisi, templat surat */
export function renderPengaturanRevisi(){
  if (!KT.alur){
    if (!KT.alurMuat){ KT.alurMuat = true; SB.alurDisposisi().then(function(a){ KT.alur = a || { atur: '', aktif: [], pejabat: {} }; }).catch(function(){ KT.alur = { atur: '', aktif: [], pejabat: {} }; })
      .then(function(){ KT.alurMuat = false; if (S.page === 'konsol-revisi') refresh(); }); }
    return '<div class="loading">Memuat pengaturan revisi…</div>';
  }
  return '<div class="page-sec grid">' + kartuAlur() + kartuAturan() + kartuTemplat() + '</div>' + ikat();
}
function bindPantau(pg, on){
  on('[data-pt-tab]', function(el){ KT.tab = el.getAttribute('data-pt-tab'); U.view = 'daftar'; U.id = null; refresh(); window.scrollTo(0, 0); });
  on('[data-pt-saring]', function(el){ KT.saring = el.getAttribute('data-pt-saring'); keepScroll(); });
  on('[data-pt-muat]', function(){ KT.data = null; U.list = null; refresh(); });
  [].forEach.call(pg.querySelectorAll('[data-pt-aturan]'), function(el){ el.onchange = function(){
    var kode = el.getAttribute('data-pt-aturan'), t = el.value; el.disabled = true;
    SB.aturAturan(kode, t).then(function(){ KT.aturan = null; toast('Aturan diperbarui. Berlaku untuk usulan yang dikirim setelah ini.', 'ok', 'Aturan revisi'); keepScroll(); })
      .catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal menyimpan aturan'); });
  }; });
  on('[data-pt-simpan-alur]', function(el){
    var pilih = [].filter.call(pg.querySelectorAll('[data-pt-alur]'), function(x){ return x.checked; }).map(function(x){ return x.getAttribute('data-pt-alur'); });
    el.disabled = true;
    SB.aturPengaturan('ALUR_DISPOSISI', pilih.join(','))
      .then(function(){ return SB.alurDisposisi(); }).then(function(a){ KT.alur = a; toast('Alur disposisi disimpan. Berlaku untuk usulan yang dikirim atau diteruskan setelah ini.', 'ok', 'Pengaturan alur'); keepScroll(); })
      .catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal menyimpan'); });
  });
}
/* dipanggil setelah salinan disimpan di Belanja Redesain: daftar, status histori & monitoring dimuat ulang */
export function lupakanUsulan(){ PR.list = undefined; U.list = null; U.detail = null; HS.v = null; MO.data = null; }

/* ================= tahap 8: Status Histori (tombol "Usulan Revisi") ================= */
var AKTIF = ['draf', 'diajukan', 'dikembalikan', 'disetujui'];
var HS = { v: null, rows: null, units: null, unit: '', memuat: false, err: null };
function kunciUnit(kat, unit){ return (kat || '') + '|' + (unit || ''); }
/* DIPA terakhir = versi RKK terbaru pada tahun anggaran terbaru */
function versiTerakhir(vs){ if (!vs.length) return null; var th = Math.max.apply(null, vs.map(function(v){ return v.tahun; })); var s = vs.filter(function(v){ return v.tahun === th; }); return s[s.length - 1]; }
function daftarUnit(rows){
  var m = {}, l = [];
  rows.forEach(function(r){ var k = kunciUnit(r.kategori, r.unit); if (!m[k]){ m[k] = { k: k, kat: r.kategori || '', unit: r.unit || '', nama: r.unit || r.kategori || '—', pagu: 0 }; l.push(m[k]); } m[k].pagu += r.jumlah; });
  return l.sort(function(a, b){ return a.nama < b.nama ? -1 : 1; });
}
function muatHistori(){
  if (HS.memuat) return; HS.memuat = true; HS.err = null;
  PR.list = undefined;   /* status periode revisi selalu terbaru saat Status Histori dibuka */
  Promise.all([SB.anggaranVersi(), SB.usulanDaftar()]).then(function(r){
    var v = versiTerakhir(r[0]); U.list = r[1];
    if (!v) throw new Error('Belum ada RKK. Admin perencanaan perlu mengunggah RKK lebih dulu.');
    return Promise.all([SB.anggaranItem(v.id), SB.statusDipaUsulan(v.tahun).catch(function(){ return null; })]).then(function(x){ var rows = x[0]; HS.gab = x[1]; HS.v = v; HS.rows = rows; HS.units = daftarUnit(rows).filter(function(x){ return sess().role === 'UNIT' || !bolehBuat() || bolehUnitUsulan(x.kat, x.unit); }); });
  }).then(function(){ HS.memuat = false; if (S.page === 'anggaran-usulan') refresh(); })
    .catch(function(e){ HS.memuat = false; HS.err = errMsg(e); if (S.page === 'anggaran-usulan') refresh(); });
}
/* masih berjalan: status aktif, atau sudah diinput ke SAKTI dari DIPA terakhir (RKK hasil revisinya belum diunggah) */
function masihBerjalan(u){ return AKTIF.indexOf(u.status) >= 0 || (u.status === 'diinput_sakti' && !!HS.v && u.versi_id === HS.v.id); }
function usulanAktif(tahun, un){
  return (U.list || []).filter(function(u){ return !u.gabungan && u.tahun === tahun && kunciUnit(u.kategori, u.unit) === un.k && masihBerjalan(u); })[0] || null;
}
function renderHistori(){
  var judulKartu = 'Memilih Status Histori';
  if (HS.err) return '<div class="page-sec grid">' + card('us-hist', judulKartu, '', '<p class="note">' + esc(HS.err) + '</p>', '') + '</div>' + ikat();
  if (!HS.v || !U.list){ muatHistori(); return '<div class="loading">Memuat status histori…</div>'; }
  var v = HS.v, units = HS.units;
  if (!units.length) return '<div class="page-sec grid">' + card('us-hist', judulKartu, labelVersi(v), '<div class="empty">Tidak ada anggaran dalam cakupan Anda pada ' + esc(labelVersi(v)) + '.</div>', '') + '</div>' + ikat();
  /* Admin Utama: pilihan "Semua" = satu usulan berisi seluruh DIPA satker (lintas unit) */
  if (punya('satker') && (!units.length || units[0].k !== '|')) units.unshift({ k: '|', kat: '', unit: '', nama: 'Semua (seluruh satker)', pagu: units.reduce(function(a, x){ return a + x.pagu; }, 0) });
  if (!units.some(function(x){ return x.k === HS.unit; })) HS.unit = units[0].k;
  var un = units.filter(function(x){ return x.k === HS.unit; })[0], aktif = usulanAktif(v.tahun, un);
  var dipa = labelVersi(v) + ' — ' + tgl(v.posisi), noBaru = (v.revisi_ke || 0) + 1;
  var per = infoPeriode(v.tahun, un.kat, un.unit), tutup = !bebasPeriode() && per && !per.buka;
  /* fakultas: usulan hanya dapat dibentuk bila DIPA Usulan periode ini sudah dibentuk & belum dikunci Admin Utama */
  var alihSaya = sess().role === 'UNIT' && HS.gab && (HS.gab.alih || []).filter(function(a){ return a.unit === un.unit; })[0];
  var gabTutup = sess().role === 'UNIT' && un.k !== '|' && !aktif && !!HS.gab && (!HS.gab.ada || HS.gab.dikunci || !!alihSaya);
  var satkerAktif = un.k !== '|' && !aktif ? usulanAktif(v.tahun, { k: '|' }) : null;
  var lainAktif = un.k === '|' && !aktif ? (U.list || []).filter(function(u){ return !u.gabungan && u.tahun === v.tahun && masihBerjalan(u); }) : [];
  var tujuan = aktif ? aktif.judul + ' (' + (ST[aktif.status] || [0, aktif.status])[1] + ')' : 'Usulan Revisi ke ' + noBaru;
  var info = '<dl class="us-hist-info"><dt>Revisi Terakhir</dt><dd>' + esc(aktif ? aktif.judul + ' · ' + (ST[aktif.status] || [0, aktif.status])[1] : dipa) + '</dd>' +
    '<dt>DIPA Terakhir</dt><dd>' + esc(dipa) + ' · TA ' + v.tahun + '</dd><dt>Pagu unit</dt><dd>Rp ' + rp(un.pagu) + '</dd></dl>';
  var form = '<div class="form us-hist-form">' +
    (units.length > 1 ? '<label class="f" for="usHistUnit">Unit<select id="usHistUnit">' + units.map(function(x){ return '<option value="' + esc(x.k) + '"' + (x.k === HS.unit ? ' selected' : '') + '>' + esc(x.nama + (x.unit && x.kat ? ' (' + x.kat + ')' : '')) + '</option>'; }).join('') + '</select></label>' : '') +
    '<label class="f" for="usHistAwal">Histori Awal<select id="usHistAwal" disabled><option>' + esc(labelVersi(v)) + '</option></select></label>' +
    '<label class="f" for="usHistTujuan">Histori Tujuan<select id="usHistTujuan" disabled><option>' + esc(tujuan) + '</option></select></label>' +
    (bolehBuat() ? '<div><button class="btn primary" type="button" data-us-histori' + (aktif ? ' disabled title="Unit ini masih memiliki usulan aktif"' : tutup ? ' disabled title="Periode revisi sedang ditutup"' : gabTutup ? ' disabled title="' + (alihSaya ? 'Anggaran unit ini diambil alih Admin Utama' : HS.gab.ada ? 'DIPA Usulan periode ini sudah dikunci' : 'DIPA Usulan belum dibentuk') + '"' : satkerAktif || lainAktif.length ? ' disabled title="Masih ada usulan aktif yang bertumpuk"' : '') + '>Usulan Revisi</button></div>' : '') + '</div>';
  var ket;
  if (!aktif && satkerAktif) ket = '<div class="status-box us-telaah"><div>Sedang ada <b>' + esc(satkerAktif.judul) + '</b> untuk seluruh satker (' + (ST[satkerAktif.status] || [0, satkerAktif.status])[1] + '). Usulan unit dapat dibentuk setelah usulan itu selesai atau dibatalkan.' +
    '<div class="tools" style="margin-top:10px"><button class="btn" type="button" data-us-buka="' + satkerAktif.id + '">Buka usulan seluruh satker</button></div></div></div>';
  else if (!aktif && lainAktif.length) ket = '<div class="status-box us-telaah"><div>Usulan seluruh satker hanya dapat dibentuk bila tidak ada usulan aktif lain. Masih aktif: ' +
    lainAktif.map(function(u){ return esc(namaUnit(u) + ' — ' + u.judul + ' (' + (ST[u.status] || [0, u.status])[1] + ')'); }).join(', ') + '. Selesaikan atau batalkan lebih dulu.</div></div>';
  else if (!aktif && un.k === '|') ket = '<div class="status-box us-telaah">Klik <b>Usulan Revisi</b> untuk membentuk <b>Usulan Revisi ke ' + noBaru + '</b> berisi <b>seluruh DIPA satker</b> (semua fakultas, unit, dan rektorat) dari ' + esc(labelVersi(v)) + '. Rincian semua unit dapat diubah lintas unit di Belanja Redesain; DIPA aslinya tidak berubah. Selama usulan ini aktif, fakultas/unit tidak dapat membentuk usulan.</div>';
  else if (!aktif) ket = '<div class="status-box us-telaah">Klik <b>Usulan Revisi</b> untuk membentuk <b>Usulan Revisi ke ' + noBaru + '</b> dari ' + esc(labelVersi(v)) + '. Seluruh rincian anggaran ' + esc(un.nama) + ' disalin sebagai bahan revisi; DIPA aslinya tidak berubah. Satu unit hanya dapat memiliki satu usulan aktif.</div>';
  else if (aktif.status === 'draf' || aktif.status === 'dikembalikan') ket = '<div class="status-box s-ok"><div><b>' + esc(aktif.judul) + '</b> sedang disusun (' + (ST[aktif.status] || [0, aktif.status])[1] + '). Ubah rincian anggarannya di menu <b>Belanja Redesain</b>, lalu ajukan lewat tab <b>Pengajuan Revisi</b>. Riwayatnya tampil di menu Monitoring Submit &amp; Approve.' +
    '<div class="tools" style="margin-top:10px"><button class="btn primary" type="button" data-us-redesain="' + aktif.id + '">Edit di Belanja Redesain</button><button class="btn" type="button" data-us-buka="' + aktif.id + '">Buka usulan</button>' +
    (aktif.dibuat_email === sess().email || isPengelola() ? '<button class="btn danger" type="button" data-us-batal="' + aktif.id + '" data-judul="' + esc(aktif.judul) + '">Batalkan usulan</button>' : '') + '</div></div></div>';
  else if (aktif.status === 'diinput_sakti') ket = '<div class="status-box us-telaah"><div><b>' + esc(aktif.judul) + '</b> sudah diinput ke SAKTI' + (aktif.no_revisi ? ' (No. Revisi ' + esc(aktif.no_revisi) + ')' : '') + '. Usulan revisi berikutnya dibentuk dari DIPA hasil revisi itu: unggah <b>RKK DIPA – Revisi ke ' + noBaru + '</b> di Kelola Data lebih dulu.' +
    '<div class="tools" style="margin-top:10px"><button class="btn" type="button" data-us-buka="' + aktif.id + '">Lihat usulan</button></div></div></div>';
  else ket = '<div class="status-box us-telaah"><div><b>' + esc(aktif.judul) + '</b> sedang diproses (' + esc(labelStatus(aktif) || (ST[aktif.status] || [0, aktif.status])[1]) + '). Usulan baru dapat dibentuk setelah usulan itu diinput ke SAKTI dan RKK hasil revisinya diunggah.' +
    '<div class="tools" style="margin-top:10px"><button class="btn" type="button" data-us-buka="' + aktif.id + '">Lihat usulan</button></div></div></div>';
  if (gabTutup && !tutup) ket = '<div class="status-box us-telaah"><div>' + (alihSaya
    ? 'Anggaran <b>' + esc(un.nama) + '</b> pada periode ini sedang direvisi langsung oleh Admin Utama. Alasan: ' + esc(alihSaya.alasan) + '. Usulan revisi tidak dapat dibentuk selama diambil alih; hubungi Admin perencanaan.'
    : HS.gab.ada
    ? '<b>' + esc(HS.gab.judul) + '</b> sudah dikunci Admin Utama untuk diinput ke SAKTI. Usulan baru dapat dibentuk pada periode revisi berikutnya.'
    : 'Periode revisi belum siap: Admin Utama belum membuka periode revisi (DIPA Usulan belum dibentuk). Tombol <b>Usulan Revisi</b> aktif setelah periode dibuka.') + '</div></div>';
  return '<div class="page-sec grid">' + card('us-hist', judulKartu, 'Bentuk usulan revisi dari DIPA terakhir, seperti menu Memilih Status History di SAKTI.', info + kotakPeriode(per, un.nama) + form + ket, '') + '</div>' + ikat();
}
function buatHistori(btn){
  var v = HS.v, un = HS.units.filter(function(x){ return x.k === HS.unit; })[0];
  tanya({ judul: 'Bentuk Usulan Revisi ke ' + ((v.revisi_ke || 0) + 1) + '?', pesan: 'Rincian anggaran ' + un.nama + ' pada ' + labelVersi(v) + ' (Rp ' + rp(un.pagu) + ') disalin menjadi bahan usulan revisi.', ya: 'Usulan Revisi' }).then(function(ya){
    if (!ya) return; btn.disabled = true;
    SB.buatHistori(v.id, un.kat, un.unit).then(function(r){
      document.dispatchEvent(new Event('usulan-berubah')); toast(r.judul + ' terbentuk untuk ' + un.nama + ': ' + rp(r.item) + ' item, pagu Rp ' + rp(r.pagu) + '.', 'ok', 'Usulan revisi aktif');
      U.list = null; HS.v = null; MO.data = null; muatNotifUsulan(); refresh();
    }).catch(function(e){ btn.disabled = false; toast(errMsg(e), 'err', 'Usulan belum terbentuk'); });
  });
}
function batalHistori(id, judul){
  tanya({ judul: 'Batalkan ' + judul + '?', pesan: 'Usulan beserta salinan rincian anggarannya dihapus. DIPA tidak berubah.', ya: 'Batalkan usulan', bahaya: true }).then(function(ya){
    if (!ya) return;
    SB.bersihkanLampiran(id).then(function(){ return SB.hapusUsulan(id); }).then(function(){ document.dispatchEvent(new Event('usulan-berubah')); toast(judul + ' dibatalkan.', 'ok', 'Usulan dibatalkan'); delete U.form[id]; U.list = null; U.detail = null; U.view = 'daftar'; U.id = null; HS.v = null; MO.data = null; muatNotifUsulan(); refresh(); })
      .catch(function(e){ toast(errMsg(e), 'err', 'Gagal membatalkan'); });
  });
}

/* ================= tahap 8: Monitoring Submit & Approve ================= */
var MO = { data: null, unit: '', tahun: 0, memuat: false, err: null };
function pemilik(u){ var st = u.status; return st === 'draf' || st === 'dikembalikan' ? 'Unit' : st === 'diajukan' ? namaTahap(u.tahap || 'PERIKSA') : st === 'disetujui' ? 'Admin Utama' : st === 'ditolak' ? '—' : 'SAKTI'; }
function muatMonitor(){
  if (MO.memuat) return; MO.memuat = true; MO.err = null;
  Promise.all([SB.anggaranVersi(), SB.paguUnitVersi(), SB.usulanDaftar()]).then(function(r){
    MO.data = { versi: r[0], pagu: r[1] }; U.list = r[2]; MO.memuat = false; if (S.page === 'anggaran-monitor') refresh();
  }).catch(function(e){ MO.memuat = false; MO.err = errMsg(e); if (S.page === 'anggaran-monitor') refresh(); });
}
export function renderMonitor(){
  var judul = 'Monitoring Submit & Approve';
  if (MO.err) return '<div class="page-sec grid">' + card('mo', judul, '', '<p class="note">' + esc(MO.err) + '</p>', '') + '</div>' + ikat();
  if (!MO.data || !U.list){ muatMonitor(); return '<div class="loading">Memuat riwayat usulan…</div>'; }
  var vs = MO.data.versi;
  if (!vs.length) return '<div class="page-sec grid">' + card('mo', judul, '', '<div class="empty">Belum ada RKK. Admin perencanaan perlu mengunggah RKK lebih dulu.</div>', '') + '</div>' + ikat();
  var thn = []; vs.forEach(function(v){ if (thn.indexOf(v.tahun) < 0) thn.push(v.tahun); }); thn.sort();
  if (thn.indexOf(MO.tahun) < 0) MO.tahun = thn[thn.length - 1];
  var vTh = vs.filter(function(v){ return v.tahun === MO.tahun; }), idTh = vTh.map(function(v){ return v.id; });
  /* unit yang terlihat (RLS): dari pagu per versi tahun itu */
  var um = {}, units = [];
  MO.data.pagu.forEach(function(p){ if (idTh.indexOf(p.versi_id) < 0) return; var k = kunciUnit(p.kategori, p.unit); if (!um[k]){ um[k] = { k: k, kat: p.kategori || '', unit: p.unit || '', nama: p.unit || p.kategori || '—' }; units.push(um[k]); } });
  units.sort(function(a, b){ return a.nama < b.nama ? -1 : 1; });
  if (!units.length) return '<div class="page-sec grid">' + card('mo', judul, '', '<div class="empty">Tidak ada anggaran dalam cakupan Anda pada TA ' + MO.tahun + '.</div>', '') + '</div>' + ikat();
  if (sess().all){ um['|'] = { k: '|', kat: '', unit: '', nama: 'Seluruh satker' }; units.unshift(um['|']); }
  if (!um[MO.unit]) MO.unit = units[0].k;
  var paguV = {}; MO.data.pagu.forEach(function(p){ if (MO.unit === '|' || kunciUnit(p.kategori, p.unit) === MO.unit) paguV[p.versi_id] = (paguV[p.versi_id] || 0) + p.pagu; });
  var baris = vTh.map(function(v){ return { t: v.posisi, h: labelVersi(v), asal: v.revisi_ke ? 'DIPA – Revisi ke ' + (v.revisi_ke - 1) : '', o: 'SAKTI', pagu: paguV[v.id] || 0, st: '<span class="pill st-good"><i></i>DIPA</span>', id: null }; });
  U.list.filter(function(u){ return u.tahun === MO.tahun && kunciUnit(u.kategori, u.unit) === MO.unit; }).forEach(function(u){
    baris.push({ t: String(u.diubah_pada || u.dibuat_pada || '').slice(0, 10), w: String(u.diubah_pada || '').slice(11, 16), h: u.judul, asal: u.revisi_ke ? 'DIPA – Revisi ke ' + (u.revisi_ke - 1) : '',
      o: pemilik(u), pagu: u.histori ? u.pagu_usulan : null, st: pillU(u) + (u.perlu_telaah ? ' <span class="pill st-warn ag-bl"><i></i>Perlu telaah</span>' : '') + (u.no_revisi ? '<br><span class="note">No. Revisi ' + esc(u.no_revisi) + '</span>' : ''), id: u.id });
  });
  baris.sort(function(a, b){ return a.t < b.t ? 1 : a.t > b.t ? -1 : (a.id ? -1 : 1); });
  var saring = '<div class="form noprint us-saring">' +
    (thn.length > 1 ? '<label class="f" for="moTahun">Tahun anggaran<select id="moTahun">' + thn.map(function(t){ return '<option value="' + t + '"' + (t === MO.tahun ? ' selected' : '') + '>TA ' + t + '</option>'; }).join('') + '</select></label>' : '') +
    (units.length > 1 ? '<label class="f" for="moUnit">Unit<select id="moUnit">' + units.map(function(x){ return '<option value="' + esc(x.k) + '"' + (x.k === MO.unit ? ' selected' : '') + '>' + esc(x.nama + (x.unit && x.kat ? ' (' + x.kat + ')' : '')) + '</option>'; }).join('') + '</select></label>' : '') + '</div>';
  var tabel = '<div class="tbl pt-tbl pt-kartu"><table><thead><tr><th>Status-History</th><th>Sumber</th><th>Owner</th><th>Tanggal</th><th class="n">Pagu unit</th><th>Status</th><th></th></tr></thead><tbody>' +
    baris.map(function(b){ return '<tr><td class="pk-judul"><b>' + esc(b.h) + '</b></td><td data-l="Sumber">' + esc(b.asal) + '</td><td data-l="Owner">' + esc(b.o) + '</td><td data-l="Tanggal"><span>' + tgl(b.t) + (b.w ? ' <span class="note">' + esc(b.w) + '</span>' : '') + '</span></td>' +
      '<td class="n" data-l="Pagu unit">' + (b.pagu == null ? '—' : rp(b.pagu)) + '</td><td data-l="Status">' + b.st + '</td><td class="pk-aksi">' + (b.id ? '<button class="btn" type="button" data-mo-buka="' + b.id + '">Buka</button>' : '') + '</td></tr>'; }).join('') + '</tbody></table></div>';
  return '<div class="page-sec grid">' + card('mo', judul, 'Riwayat DIPA dan usulan revisi unit, terbaru di atas. Owner = pihak yang sedang memegang usulan.', saring + tabel, '') + '</div>' + ikat();
}

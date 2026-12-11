/* js/pages/konsol.js — halaman Konsol Super admin:
   Beranda (ringkasan & daftar periksa), Tahun Anggaran (persiapan per TA + tutup buku),
   Pengaturan Umum (identitas satker, durasi berita), Catatan Audit (perubahan pengaturan). */
import { $, esc, toast, errMsg } from '../utils.js?v=202612112201';
import { S, BOOT, NAMA_PERAN, simpanTA, tahunKini, urutTahun } from '../state.js?v=202612112201';
import { card } from '../ui-components.js?v=202612112201';
import { SB } from '../api.js?v=202612112201';
import { refresh } from '../nav.js?v=202612112201';
import { tutupBukuTA, ikatTA } from './fitur.js?v=202612112201';

var K = { data: null, muat: false, err: '', audit: null, auditMuat: false, filter: '' };
var HAL_KONSOL = ['konsol-beranda', 'konsol-ta', 'konsol-umum', 'konsol-audit'];
function muatUlangHalaman(){ if (HAL_KONSOL.indexOf(S.page) >= 0) refresh(); }
function muat(){
  if (K.muat) return; K.muat = true; K.err = '';
  SB.dataKonsol().then(function(d){ K.data = d; K.muat = false; muatUlangHalaman(); })
    .catch(function(e){ K.muat = false; K.err = errMsg(e); muatUlangHalaman(); });
}
function muatAudit(){
  if (K.auditMuat) return; K.auditMuat = true;
  SB.auditPengaturan(200).then(function(l){ K.audit = l; K.auditMuat = false; muatUlangHalaman(); })
    .catch(function(e){ K.audit = []; K.auditMuat = false; K.err = errMsg(e); muatUlangHalaman(); });
}
function lupakan(){ K.data = null; K.audit = null; }
function waktu(t){ return new Date(t).toLocaleString('id-ID', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Jayapura' }); }
function belumSiap(){ if (!K.data){ if (!K.err) muat(); return '<div class="loading">' + (K.err ? esc(K.err) : 'Memuat konsol…') + '</div>'; } return ''; }

/* ---------- ringkasan per tahun anggaran ---------- */
function warisan(rows, y){
  var ys = []; rows.forEach(function(x){ if (ys.indexOf(x.tahun) < 0) ys.push(x.tahun); });
  if (ys.indexOf(y) >= 0) return { sendiri: true, dari: y };
  var le = ys.filter(function(t){ return t < y; });
  return { sendiri: false, dari: le.length ? Math.max.apply(null, le) : (ys.length ? Math.min.apply(null, ys) : null) };
}
function daftarTahun(d){
  var kini = tahunKini(), l = [kini, kini + 1];
  d.rkk.forEach(function(x){ if (l.indexOf(x.tahun) < 0) l.push(x.tahun); });
  d.periode.forEach(function(x){ var y = +String(x.periode).slice(0, 4); if (l.indexOf(y) < 0) l.push(y); });
  return urutTahun(l);
}
function infoTahun(d, y){
  var rkk = d.rkk.filter(function(x){ return x.tahun === y; }).sort(function(a, b){ return a.posisi < b.posisi ? -1 : 1; });
  var fa = d.periode.filter(function(x){ return +String(x.periode).slice(0, 4) === y; }).length;
  var un = warisan(d.unit, y), md = warisan(d.modul, y);
  var berlaku = rkk.length || fa || y >= tahunKini();
  var masalah = [];
  if (berlaku && !un.sendiri) masalah.push('aturan unit kerja masih mewarisi TA ' + (un.dari || '—'));
  if (berlaku && !md.sendiri) masalah.push('Kelola Fitur & Akses masih mewarisi TA ' + (md.dari || '—'));
  if (y >= tahunKini() && !rkk.length) masalah.push('RKK belum diunggah (oleh Admin Utama)');
  return { y: y, rkk: rkk, akhir: rkk[rkk.length - 1] || null, fa: fa, un: un, md: md, masalah: masalah };
}

/* ---------- Beranda ---------- */
export function renderBerandaKonsol(){
  var t = belumSiap(); if (t) return t;
  if (K.audit === null) muatAudit();
  var d = K.data, per = {};
  d.pengguna.forEach(function(p){ var k = p.peran; per[k] = per[k] || { aktif: 0, non: 0 }; per[k][p.aktif ? 'aktif' : 'non']++; });
  var urut = ['UTAMA', 'KATIM', 'PERENCANAAN', 'ADMIN', 'PIMPINAN', 'UNIT', 'SUPERADMIN'];
  var tabelPengguna = '<div class="tbl"><table><thead><tr><th>Peran</th><th class="n">Aktif</th><th class="n">Nonaktif</th></tr></thead><tbody>' +
    urut.filter(function(k){ return per[k]; }).map(function(k){ return '<tr><td>' + esc(NAMA_PERAN[k] || k) + '</td><td class="n">' + per[k].aktif + '</td><td class="n">' + (per[k].non || '–') + '</td></tr>'; }).join('') +
    '</tbody></table></div>' + (per.UTAMA && per.UTAMA.aktif ? '' : '<div class="status-box s-err" style="margin-top:8px">Belum ada Admin Utama aktif — pekerjaan anggaran tidak dapat dilakukan siapa pun.</div>');
  var th = daftarTahun(d).map(function(y){ return infoTahun(d, y); });
  var periksa = '<ul class="kn-cek">' + th.map(function(i){
    return '<li><b>TA ' + i.y + '</b> ' + (i.masalah.length ? '<span class="pill st-warn"><i></i>' + i.masalah.length + ' perlu disiapkan</span><br><span class="note">' + esc(i.masalah.join(' · ')) + '</span>'
      : '<span class="pill st-good"><i></i>Siap</span>') + '</li>'; }).join('') + '</ul>' +
    '<div class="tools"><button class="btn" type="button" data-kn-ke="konsol-ta">Buka Tahun Anggaran</button></div>';
  var akhir = K.audit === null ? '<div class="loading">Memuat…</div>' : !K.audit.length ? '<div class="empty">Belum ada perubahan pengaturan yang tercatat.</div>' :
    '<div class="tbl"><table><thead><tr><th>Waktu</th><th>Oleh</th><th>Perubahan</th></tr></thead><tbody>' + K.audit.slice(0, 8).map(function(a){
      return '<tr><td class="nowrap">' + esc(waktu(a.waktu)) + '</td><td>' + esc(a.email) + '</td><td>' + esc(NAMA_OBJEK[a.objek] || a.objek) + ' · ' + esc(a.aksi) + '<br><span class="note">' + esc(a.kunci) + '</span></td></tr>'; }).join('') +
    '</tbody></table></div><div class="tools"><button class="btn" type="button" data-kn-ke="konsol-audit">Semua catatan audit</button></div>';
  setTimeout(ikatKe, 0);
  return '<div class="page-sec grid">' +
    card('kn-ta', 'Konsol Super admin · TA ' + BOOT.ta, 'Pengaturan sistem LANTERA. Pekerjaan anggaran dilakukan Admin Utama di aplikasi utama.',
      '<p class="note" style="margin:0">Pengaturan per tahun (Kelola Fitur &amp; Akses, Aturan Unit Kerja) saat ini untuk <b>TA ' + BOOT.ta + '</b>. Ganti tahun lewat tombol TA di kanan atas. Sesi Konsol berakhir otomatis setelah 30 menit tidak aktif.</p>', '') +
    '<div class="two eq">' + card('kn-user', 'Pengguna', 'Jumlah akun per peran.', tabelPengguna + '<div class="tools"><button class="btn" type="button" data-kn-ke="kelola-user">Kelola Pengguna</button></div>', '') +
      card('kn-cek', 'Daftar periksa tahun anggaran', 'Kesiapan pengaturan setiap TA.', periksa, '') + '</div>' +
    card('kn-audit', 'Perubahan terakhir', 'Catatan audit pengaturan.', akhir, '') + '</div>';
}

/* tombol pindah halaman di dalam konsol */
function ikatKe(){ [].forEach.call(document.querySelectorAll('#page [data-kn-ke]'), function(b){ b.onclick = function(){ S.page = b.getAttribute('data-kn-ke'); refresh(); window.scrollTo(0, 0); }; }); }

/* ---------- Tahun Anggaran ---------- */
export function renderTahunKonsol(){
  var t = belumSiap(); if (t) return t;
  var d = K.data, kini = tahunKini();
  var baris = daftarTahun(d).map(function(y){
    var i = infoTahun(d, y), tb = tutupBukuTA(y);
    var data = (i.akhir ? 'RKK: ' + i.rkk.length + ' versi, terakhir Revisi ke ' + (i.akhir.revisi_ke == null ? '?' : i.akhir.revisi_ke) : 'RKK: belum ada') + '<br>' + (i.fa ? 'Realisasi: ' + i.fa + ' posisi' : 'Realisasi: belum ada');
    var unit = i.un.sendiri ? '<span class="pill st-good"><i></i>Sendiri</span>'
      : '<span class="pill st-warn"><i></i>Mewarisi TA ' + (i.un.dari || '—') + '</span>' + (i.un.dari ? '<br><button class="btn" type="button" data-kt-unit="' + y + '" data-dari="' + i.un.dari + '">Salin dari TA ' + i.un.dari + '</button>' : '');
    var modul = i.md.sendiri ? '<span class="pill st-good"><i></i>Sendiri</span>'
      : '<span class="pill st-warn"><i></i>Mewarisi TA ' + (i.md.dari || '—') + '</span>' + (i.md.dari ? '<br><button class="btn" type="button" data-kt-modul="' + y + '">Buat dari TA ' + i.md.dari + '</button>' : '');
    return '<tr' + (y === BOOT.ta ? ' class="kn-aktif"' : '') + '><td><b>TA ' + y + '</b>' + (y === kini ? '<br><span class="note">tahun berjalan</span>' : '') + (y === BOOT.ta ? '<br><span class="note">sedang diatur</span>' : '') + '</td>' +
      '<td class="note">' + data + '</td><td>' + unit + '</td><td>' + modul + '</td><td>' + tb.st + (tb.aksi ? '<div style="margin-top:6px">' + tb.aksi + '</div>' : '') + '</td>' +
      '<td>' + (y === BOOT.ta ? '' : '<button class="btn" type="button" data-kt-buka="' + y + '">Atur TA ' + y + '</button>') + '</td></tr>';
  }).join('');
  setTimeout(ikatTahun, 0);
  return '<div class="page-sec grid">' + card('kn-tahun', 'Tahun anggaran', 'Persiapan pengaturan setiap TA dan tutup buku.',
    '<p class="note">TA yang belum punya pengaturan sendiri memakai pengaturan tahun sebelumnya. Salin/buat pengaturan sendiri sebelum TA itu dipakai, lalu sesuaikan lewat <b>Atur TA</b> (membuka Kelola Fitur &amp; Akses dan Aturan Unit Kerja untuk tahun itu). ' +
    'Mulai 1 Januari pukul 00.00 WIT, TA sebelumnya otomatis ditutup (hanya dapat dilihat); buka sementara paling lama 90 hari dengan alasan.</p>' +
    '<div class="tbl"><table><thead><tr><th>Tahun</th><th>Data</th><th>Aturan unit kerja</th><th>Fitur &amp; Akses</th><th>Tutup buku</th><th></th></tr></thead><tbody>' + baris + '</tbody></table></div>', '') + '</div>';
}
function ikatTahun(){
  var pg = $('page'); if (!pg || !pg.querySelector('#kn-tahun')) return;
  ikatTA(pg);
  [].forEach.call(pg.querySelectorAll('[data-kt-unit]'), function(b){ b.onclick = function(){
    var y = +b.getAttribute('data-kt-unit'), dari = +b.getAttribute('data-dari'); b.disabled = true;
    SB.salinAturanUnit(dari, y).then(function(r){ toast(r.pesan, 'ok', 'Aturan unit kerja TA ' + y); S.admin = null; lupakan(); refresh(); })
      .catch(function(e){ b.disabled = false; toast(errMsg(e), 'err', 'Gagal menyalin'); });
  }; });
  [].forEach.call(pg.querySelectorAll('[data-kt-modul]'), function(b){ b.onclick = function(){
    var y = +b.getAttribute('data-kt-modul'); b.disabled = true;
    SB.buatModulAksesTahun(y).then(function(){
      toast('Kelola Fitur & Akses TA ' + y + ' dibuat (salinan pengaturan warisan).', 'ok', 'Fitur & akses');
      if (y === BOOT.ta) setTimeout(function(){ location.reload(); }, 700); else { lupakan(); refresh(); }
    }).catch(function(e){ b.disabled = false; toast(errMsg(e), 'err', 'Gagal membuat'); });
  }; });
  [].forEach.call(pg.querySelectorAll('[data-kt-buka]'), function(b){ b.onclick = function(){ simpanTA(+b.getAttribute('data-kt-buka')); location.reload(); }; });
}

/* ---------- Pengaturan Umum ---------- */
export function renderUmumKonsol(){
  var t = belumSiap(); if (t) return t;
  var set = {}; K.data.set.forEach(function(x){ set[x.kunci] = x.nilai; });
  setTimeout(ikatUmum, 0);
  return '<div class="page-sec grid">' + card('kn-umum', 'Pengaturan umum', 'Berlaku untuk semua tahun anggaran.',
    '<div class="form">' +
      '<label class="f" for="knNama">Nama satker<input type="text" id="knNama" maxlength="160" value="' + esc(set.NAMA_SATKER || '') + '"></label>' +
      '<label class="f" for="knKode">Kode satker<input type="text" id="knKode" maxlength="20" value="' + esc(set.KODE_SATKER || '') + '" placeholder="mis. 307740"></label>' +
      '<label class="f" for="knDurasi">Durasi slide berita (detik)<input type="number" id="knDurasi" min="3" max="60" step="1" value="' + esc(set.BERITA_DURASI || '6') + '"></label>' +
    '</div><p class="note">Nama dan kode satker tampil di navbar dan laporan. Durasi slide berita: 3–60 detik.</p>' +
    '<div class="tools"><button class="btn primary" type="button" id="knSimpan">Simpan pengaturan umum</button></div>', '') + '</div>';
}
function ikatUmum(){
  var b = $('knSimpan'); if (!b) return;
  b.onclick = function(){
    var nama = $('knNama').value.trim(), kode = $('knKode').value.trim(), dur = parseInt($('knDurasi').value, 10);
    if (nama.length < 3){ toast('Nama satker wajib diisi.', 'err', 'Pengaturan umum'); return; }
    if (!(dur >= 3 && dur <= 60)){ toast('Durasi slide berita harus 3–60 detik.', 'err', 'Pengaturan umum'); return; }
    var lama = {}; K.data.set.forEach(function(x){ lama[x.kunci] = x.nilai; });
    var ubah = [['NAMA_SATKER', nama], ['KODE_SATKER', kode], ['BERITA_DURASI', String(dur)]].filter(function(x){ return String(lama[x[0]] || '') !== x[1]; });
    if (!ubah.length){ toast('Tidak ada perubahan.', 'ok', 'Pengaturan umum'); return; }
    b.disabled = true;
    ubah.reduce(function(p, x){ return p.then(function(){ return SB.aturPengaturan(x[0], x[1]); }); }, Promise.resolve())
      .then(function(){ toast('Pengaturan umum disimpan. Halaman dimuat ulang.', 'ok', 'Pengaturan umum'); setTimeout(function(){ location.reload(); }, 800); })
      .catch(function(e){ b.disabled = false; toast(errMsg(e), 'err', 'Gagal menyimpan'); });
  };
}

/* ---------- Catatan Audit ---------- */
var NAMA_OBJEK = { pengguna: 'Pengguna', pengguna_cakupan: 'Cakupan pengguna', modul_akses: 'Fitur & Akses', ref_unit: 'Aturan unit kerja', aturan_revisi: 'Aturan revisi', pengaturan: 'Pengaturan', ta_buka: 'Tutup buku' };
var ABAIKAN = ['id', 'diubah_pada', 'diubah_oleh', 'dibuat_pada', 'waktu', 'user_id', 'oleh'];
function nilai(v){ if (v == null || v === '') return '—'; var s = typeof v === 'string' ? v : JSON.stringify(v); return s.length > 80 ? s.slice(0, 77) + '…' : s; }
function rincian(a){
  if (a.aksi === 'ubah'){
    var l = a.lama || {}, b = a.baru || {};
    return Object.keys(b).filter(function(k){ return ABAIKAN.indexOf(k) < 0 && JSON.stringify(l[k]) !== JSON.stringify(b[k]); })
      .map(function(k){ return '<b>' + esc(k) + '</b>: ' + esc(nilai(l[k])) + ' → ' + esc(nilai(b[k])); }).join('<br>') || '<span class="note">—</span>';
  }
  var r = a.baru || a.lama || {};
  return Object.keys(r).filter(function(k){ return ABAIKAN.indexOf(k) < 0 && r[k] != null && r[k] !== ''; }).slice(0, 6)
    .map(function(k){ return esc(k) + ': ' + esc(nilai(r[k])); }).join('<br>');
}
export function renderAuditKonsol(){
  if (K.audit === null){ muatAudit(); return '<div class="loading">Memuat catatan audit…</div>'; }
  var l = K.audit.filter(function(a){ return !K.filter || a.objek === K.filter; });
  setTimeout(function(){ var f = $('knFilter'); if (f) f.onchange = function(){ K.filter = this.value; refresh(); }; var m = $('knMuat'); if (m) m.onclick = function(){ K.audit = null; refresh(); }; }, 0);
  return '<div class="page-sec grid">' + card('kn-audit-all', 'Catatan audit pengaturan', '200 perubahan terakhir · siapa, kapan, nilai lama → baru. Catatan tidak dapat diubah atau dihapus.',
    '<div class="tools" style="margin-bottom:10px"><label class="f" for="knFilter">Objek<select id="knFilter"><option value="">Semua</option>' +
      Object.keys(NAMA_OBJEK).map(function(k){ return '<option value="' + k + '"' + (K.filter === k ? ' selected' : '') + '>' + esc(NAMA_OBJEK[k]) + '</option>'; }).join('') + '</select></label>' +
      '<button class="btn" type="button" id="knMuat">Muat ulang</button></div>' +
    (!l.length ? '<div class="empty">Belum ada catatan.</div>' :
      '<div class="tbl"><table><thead><tr><th>Waktu (WIT)</th><th>Oleh</th><th>Objek</th><th>Aksi</th><th>Perubahan</th></tr></thead><tbody>' + l.map(function(a){
        return '<tr><td class="nowrap">' + esc(waktu(a.waktu)) + '</td><td>' + esc(a.email) + '</td><td>' + esc(NAMA_OBJEK[a.objek] || a.objek) + '<br><span class="note">' + esc(a.kunci) + '</span></td><td>' + esc(a.aksi) + '</td><td class="kn-rinci">' + rincian(a) + '</td></tr>'; }).join('') +
      '</tbody></table></div>'), '') + '</div>';
}

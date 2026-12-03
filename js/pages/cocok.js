/* js/pages/cocok.js — Monev Anggaran → Pencocokan DIPA
   Membandingkan DIPA LANTERA (hasil usulan revisi yang sudah disetujui / diinput SAKTI / selesai: usulan seluruh satker =
   isi usulan; usulan satu unit = DIPA basis unit lain + isi usulan unit itu) dengan DIPA SAKTI (RKK yang diunggah,
   lebih baru dari basis usulan). Hanya temuan yang BERBEDA yang ditampilkan. Halaman ini hanya membaca: tidak ada data
   yang diubah — DIPA resmi berikutnya tetap RKK dari SAKTI. Detail dikenali dari kelompok (program, KRO, RO, sub komponen,
   akun), header, dan uraian; rincian dalam kurung [..], huruf besar/kecil, dan spasi ganda diabaikan. */
import { esc, rp, tgl, labelVersi, errMsg } from '../utils.js?v=202612031220';
import { S } from '../state.js?v=202612031220';
import { card } from '../ui-components.js?v=202612031220';
import { SB } from '../api.js?v=202612031220';
import { refresh, daftarSub } from '../nav.js?v=202612031220';
import { bandingRKK } from './anggaran.js?v=202612031220';

var C = { daftar: null, vs: null, memuat: false, err: null, u: null, v: null, saring: 'semua', data: null, memuatB: false, errB: null };
/* riwayat browser: pilihan usulan / RKK / saringan setara (tidak menambah tingkat) */
daftarSub(['anggaran-cocok'], {
  ambil: function(){ return { u: C.u, v: C.v, s: C.saring }; },
  pasang: function(x){ C.u = x.u; C.v = x.v; C.saring = x.s || 'semua'; },
  sejajar: function(){ return true; }
});
var ST_USULAN = ['disetujui', 'diinput_sakti', 'selesai'];
var NAMA_ST = { disetujui: 'Disetujui', diinput_sakti: 'Diinput SAKTI', selesai: 'Selesai' };
var JENIS = {
  beda:   ['Berbeda', 'st-warn', 'Detail ada di kedua DIPA, tetapi volume / satuan / harga / jumlah / tanda blokir (*) berbeda'],
  tulis:  ['Berbeda penulisan', 'st-good', 'Detail yang sama (RO, sub komponen, dan jumlah rupiah sama) tetapi akun / header / uraian / satuan ditulis berbeda di SAKTI'],
  lantera:['Hanya di LANTERA', 'st-crit', 'Detail ada di DIPA LANTERA (hasil usulan) tetapi tidak ditemukan di RKK SAKTI — dihapus di SAKTI atau uraiannya diketik berbeda'],
  sakti:  ['Hanya di SAKTI', 'st-info', 'Detail ada di RKK SAKTI tetapi tidak ada di DIPA LANTERA — ditambahkan di SAKTI atau uraiannya diketik berbeda']
};
function ulang(){ if (S.page === 'anggaran-cocok') refresh(); }
function muat(){
  if (C.memuat) return; C.memuat = true; C.err = null;
  Promise.all([SB.usulanDaftar(), SB.anggaranVersi()]).then(function(r){
    C.daftar = (r[0] || []).filter(function(u){ return u.histori && ST_USULAN.indexOf(u.status) >= 0; }).sort(function(a, b){ return b.id - a.id; });
    C.vs = r[1] || []; C.memuat = false; ulang();
  }).catch(function(e){ C.memuat = false; C.err = errMsg(e); ulang(); });
}
function basisDari(u){ return C.vs.filter(function(v){ return v.id === u.versi_id; })[0] || null; }
/* RKK SAKTI yang dapat dibandingkan: tahun sama, lebih baru dari basis usulan (terbaru lebih dulu) */
function rkkUntuk(u){ var b = basisDari(u); return C.vs.filter(function(v){ return v.tahun === u.tahun && (!b || v.posisi > b.posisi); }).slice().reverse(); }
function bulat(x){ return x == null ? '' : (+x).toLocaleString('id-ID', { maximumFractionDigits: 2 }); }
function muatBanding(u, v){
  var key = u.id + '|' + v.id;
  if ((C.data && C.data.key === key) || C.memuatB) return;
  C.memuatB = true; C.errB = null;
  Promise.all([SB.salinan(u.id), SB.anggaranItem(u.versi_id), SB.anggaranItem(v.id)]).then(function(r){
    var milik = function(b){ return u.kategori == null || (b.kategori === u.kategori && (b.unit || '') === (u.unit || '')); };
    var proyeksi = r[1].filter(function(b){ return !milik(b); }).concat(r[0]);
    var h = bandingRKK(proyeksi, r[2]), temuan = [];
    h.item.forEach(function(it){
      var gantiBl = it.st.indexOf('blokir+') >= 0 || it.st.indexOf('blokir-') >= 0;
      var j = it.st.indexOf('baru') >= 0 ? 'sakti' : it.st.indexOf('hapus') >= 0 ? 'lantera' : (it.st.indexOf('ubah') >= 0 || gantiBl) ? 'beda' : null;
      if (!j) return;
      var a = it.a, b = it.b, beda = [];
      if (j === 'beda'){
        if (a.volume !== b.volume) beda.push('volume'); if ((a.satuan || '') !== (b.satuan || '')) beda.push('satuan');
        if (a.harga !== b.harga) beda.push('harga'); if (a.jumlah !== b.jumlah) beda.push('jumlah');
        if (!!a.blokir !== !!b.blokir) beda.push('blokir');   /* tanda blokir (*) berbeda */
      }
      temuan.push({ j: j, a: a, b: b, r: b || a, beda: beda, selisih: (b ? b.jumlah : 0) - (a ? a.jumlah : 0) });
    });
    /* pasangkan "Hanya di LANTERA" dengan "Hanya di SAKTI" di RO & sub komponen yang sama dengan jumlah rupiah sama:
       detail yang sama tetapi ditulis berbeda (header, uraian, satuan, akun) → satu temuan "Berbeda penulisan".
       Prioritas pasangan: akun sama & uraian mirip, lalu akun sama, lalu sisanya. */
    var sub = function(r){ return [r.prog, r.kro, r.ro, r.sub].join('|'); };
    var nU = function(s){ return String(s || '').replace(/\[[^\]]*\]/g, '').replace(/\s+/g, ' ').trim().toLowerCase(); };
    var kiri = temuan.filter(function(t){ return t.j === 'lantera'; }), kanan = temuan.filter(function(t){ return t.j === 'sakti'; }), pakai = [];
    [function(a, b){ return a.akun === b.akun && (nU(a.uraian) === nU(b.uraian) || nU(b.uraian).indexOf(nU(a.uraian)) === 0 || nU(a.uraian).indexOf(nU(b.uraian)) === 0); },
     function(a, b){ return a.akun === b.akun; }, function(){ return true; }].forEach(function(cocokkan){
      kiri.forEach(function(L){
        if (L.pasang) return;
        var S2 = kanan.filter(function(K){ return !K.pasang && sub(K.b) === sub(L.a) && K.b.jumlah === L.a.jumlah && cocokkan(L.a, K.b); })[0];
        if (!S2) return;
        L.pasang = S2.pasang = true;
        var a = L.a, b = S2.b, beda = [];
        if (!!a.blokir !== !!b.blokir) beda.push('blokir');
        [['akun', 'akun'], ['judul', 'Header 1'], ['judul2', 'Header 2'], ['uraian', 'uraian'], ['satuan', 'satuan'], ['volume', 'volume'], ['harga', 'harga']].forEach(function(f){
          var x = a[f[0]], y = b[f[0]];
          if (f[0] === 'uraian' || f[0] === 'judul' || f[0] === 'judul2' ? String(x || '').replace(/\s+/g, ' ').trim() !== String(y || '').replace(/\s+/g, ' ').trim() : String(x == null ? '' : x) !== String(y == null ? '' : y)) beda.push(f[0]);
        });
        pakai.push({ j: 'tulis', a: a, b: b, r: b, beda: beda, selisih: 0 });
      });
    });
    temuan = temuan.filter(function(t){ return !t.pasang; }).concat(pakai);
    var kunci = function(t){ var r = t.r; return [r.prog, r.kro, r.ro, r.komp, r.sub, r.akun, r.judul || '', r.judul2 || '', r.uraian].join('|'); };
    temuan.sort(function(x, y){ return kunci(x) < kunci(y) ? -1 : kunci(x) > kunci(y) ? 1 : 0; });
    C.data = { key: key, nP: proyeksi.length, nR: r[2].length, totP: h.totalLama, totR: h.totalBaru, temuan: temuan };
    C.memuatB = false; ulang();
  }).catch(function(e){ C.memuatB = false; C.errB = errMsg(e); ulang(); });
}

export function renderCocok(){
  var judul = 'Pencocokan DIPA';
  var sub = '';   /* keterangan di bawah judul ditiadakan agar ruang kerja lebih luas */
  if (C.err) return '<div class="page-sec grid">' + card('cc', judul, sub, '<p class="note">' + esc(C.err) + '</p>') + '</div>';
  if (!C.daftar){ muat(); return '<div class="loading">Memuat data pencocokan…</div>'; }
  if (!C.daftar.length) return '<div class="page-sec grid">' + card('cc', judul, sub, '<div class="empty">Belum ada usulan revisi berstatus Disetujui, Diinput SAKTI, atau Selesai untuk dicocokkan.</div>') + '</div>';
  var u = C.daftar.filter(function(x){ return x.id === C.u; })[0] || C.daftar[0]; C.u = u.id;
  var basis = basisDari(u), rkk = rkkUntuk(u);
  var v = rkk.filter(function(x){ return x.id === C.v; })[0] || rkk[0] || null; C.v = v ? v.id : null;
  var labelU = function(x){ return 'DIPA – Revisi ke ' + (x.revisi_ke || '?') + ' (LANTERA) · ' + x.judul + ' · ' + (x.unit || x.kategori || 'Seluruh satker') + ' · ' + (NAMA_ST[x.status] || x.status); };
  var pilih = '<div class="form cc-pilih">' +
    '<label class="f" for="ccU"><span class="sr-only">DIPA LANTERA (hasil usulan revisi)</span><select id="ccU">' + C.daftar.map(function(x){ return '<option value="' + x.id + '"' + (x.id === u.id ? ' selected' : '') + '>' + esc(labelU(x)) + '</option>'; }).join('') + '</select></label>' +
    '<label class="f" for="ccV"><span class="sr-only">DIPA SAKTI (RKK yang diunggah)</span><select id="ccV"' + (rkk.length ? '' : ' disabled') + '>' +
      (rkk.length ? rkk.map(function(x){ return '<option value="' + x.id + '"' + (v && x.id === v.id ? ' selected' : '') + '>' + esc(labelVersi(x) + ' (SAKTI) · posisi ' + tgl(x.posisi)) + '</option>'; }).join('') : '<option>Belum ada RKK yang lebih baru</option>') + '</select></label></div>';
  var info = '';   /* baris basis usulan ditiadakan agar kepala tidak sesak (basis tetap disebut bila RKK belum ada) */
  var kepala = function(isi){ return '<div class="cc-kepala">' + pilih + info + (isi || '') + '</div>'; };
  if (!v) return '<div class="page-sec grid">' + card('cc', judul, sub, kepala() +
    '<div class="status-box us-telaah">Belum ada RKK SAKTI yang lebih baru dari ' + esc(basis ? labelVersi(basis) : 'basis usulan') + '. Setelah revisi ditetapkan di SAKTI, unggah <b>RKK DIPA – Revisi ke ' + (u.revisi_ke || '?') + '</b> di <b>Kelola Data</b>, lalu kembali ke halaman ini.</div>') + '</div>' + ikat();
  if (C.errB) return '<div class="page-sec grid">' + card('cc', judul, sub, kepala() + '<p class="note">Pencocokan gagal: ' + esc(C.errB) + '</p>') + '</div>' + ikat();
  if (!C.data || C.data.key !== u.id + '|' + v.id){ muatBanding(u, v); return '<div class="page-sec grid">' + card('cc', judul, sub, kepala() + '<div class="loading">Mencocokkan DIPA LANTERA dengan RKK SAKTI…</div>') + '</div>' + ikat(); }

  var d = C.data, n = { beda: 0, tulis: 0, lantera: 0, sakti: 0 };
  d.temuan.forEach(function(t){ n[t.j]++; });
  var cocok = d.nP - n.beda - n.tulis - n.lantera, selisih = d.totR - d.totP, semua = !d.temuan.length;
  var kotak = function(lbl, nilai, kls, ket){ return '<div class="cc-kotak' + (kls ? ' ' + kls : '') + '"><span class="note">' + lbl + '</span><b>' + nilai + '</b>' + (ket ? '<small>' + ket + '</small>' : '') + '</div>'; };
  var ringkas = '<div class="cc-ringkas">' +
    kotak('LANTERA', 'Rp ' + rp(d.totP), '', '') +
    kotak('SAKTI', 'Rp ' + rp(d.totR), '', '') +
    kotak('Selisih', selisih ? (selisih > 0 ? '+' : '−') + 'Rp ' + rp(Math.abs(selisih)) : 'Rp 0', selisih ? 'neg' : 'pos', '') +
    kotak('Detail cocok', rp(cocok) + ' / ' + rp(d.nP), 'pos', '') + '</div>';
  if (semua) return '<div class="page-sec grid">' + card('cc', judul, sub, kepala(ringkas) +
    '<div class="status-box s-ok"><b>Semua detail cocok.</b>&nbsp;DIPA LANTERA hasil ' + esc(u.judul) + ' sama dengan RKK SAKTI ' + esc(labelVersi(v)) + '.</div>') + '</div>' + ikat();

  var saring = C.saring in n || C.saring === 'semua' ? C.saring : 'semua';
  var seg = '<div class="seg cc-seg" role="group" aria-label="Saring temuan">' +
    '<button type="button" data-cc-saring="semua" aria-pressed="' + (saring === 'semua') + '">Semua temuan (' + d.temuan.length + ')</button>' +
    ['beda', 'tulis', 'lantera', 'sakti'].map(function(k){ return '<button type="button" data-cc-saring="' + k + '" aria-pressed="' + (saring === k) + '"' + (n[k] ? '' : ' disabled') + '>' + JENIS[k][0] + ' (' + n[k] + ')</button>'; }).join('') + '</div>';
  var sel = function(r, f, isi, beda){ return '<td class="' + (f === 'n' ? 'n' : '') + (beda ? ' cc-sorot' : '') + '">' + isi + '</td>'; };
  var sisi = function(r, t, fl){
    if (!r) return '<td class="cc-kosong" colspan="4">— tidak ada —</td>';
    var b = function(k){ return t.beda.indexOf(k) >= 0; };
    return sel(r, 'n', bulat(r.volume), b('volume')) + sel(r, '', esc(r.satuan || ''), b('satuan')) + sel(r, 'n', r.harga == null ? '' : rp(r.harga), b('harga')) + sel(r, 'n', rp(r.jumlah), b('jumlah'));
  };
  var baris = d.temuan.filter(function(t){ return saring === 'semua' || t.j === saring; }).map(function(t, i){
    var r = t.r, kode = String(r.sub || '').split('.').pop();
    var ur = function(x){ return x ? esc(x.uraian) : ''; };
    var uraian = ur(t.r);
    var rapat = function(x){ return String(x || '').replace(/\s+/g, ' ').trim(); };
    if (t.a && t.b && rapat(t.a.uraian) !== rapat(t.b.uraian)) uraian = '<span class="cc-u-l">LANTERA: ' + ur(t.a) + '</span><span class="cc-u-s">SAKTI: ' + ur(t.b) + '</span>';
    /* berbeda penulisan: akun & header yang berbeda ditampilkan LANTERA → SAKTI */
    var rinci = (t.beda.indexOf('blokir') >= 0 ? '<span class="cc-rinci cc-akun">Blokir (*): <s>' + (t.a.blokir ? 'ya' : 'tidak') + '</s> → <b>' + (t.b.blokir ? 'ya' : 'tidak') + '</b></span>' : '') +
      (t.j === 'tulis' ? t.beda.filter(function(k){ return k === 'akun' || k === 'judul' || k === 'judul2'; }).map(function(k){
      var nm = k === 'akun' ? 'Akun' : k === 'judul' ? 'Header 1' : 'Header 2', x = t.a[k] || '(kosong)', y = t.b[k] || '(kosong)';
      return '<span class="cc-rinci' + (k === 'akun' ? ' cc-akun' : '') + '">' + nm + ': <s>' + esc(x) + '</s> → <b>' + esc(y) + '</b></span>'; }).join('') : '');
    uraian += rinci;
    return '<tr class="cc-' + t.j + '"><td class="n">' + (i + 1) + '</td>' +
      '<td class="cc-lok"><b class="code">' + esc(r.ro + ' · ' + kode + ' · ' + r.akun) + '</b><small class="cc-subn" title="' + esc(r.sub_n || '') + '">' + esc(r.sub_n || '') + '</small></td>' +
      '<td class="cc-ur">' + uraian + '</td>' + sisi(t.a, t, 'a') + sisi(t.b, t, 'b') +
      '<td class="n ' + (t.selisih > 0 ? 'pos' : t.selisih < 0 ? 'neg' : '') + '">' + (t.selisih ? (t.selisih > 0 ? '+' : '−') + rp(Math.abs(t.selisih)) : '0') + '</td>' +
      '<td><span class="pill ' + JENIS[t.j][1] + '" title="' + esc(JENIS[t.j][2]) + '"><i></i>' + JENIS[t.j][0] + '</span>' + (t.beda.length ? '<small class="cc-apa">beda: ' + t.beda.map(function(k){ return k === 'judul' ? 'header 1' : k === 'judul2' ? 'header 2' : k; }).join(', ') + '</small>' : '') + '</td></tr>';
  }).join('');
  var tabel = '<div class="tbl cc-tbl"><table><thead>' +
    '<tr><th rowspan="2" class="n">No</th><th rowspan="2">RO · Sub · Akun</th><th rowspan="2">Uraian</th><th colspan="4" class="cc-th-l">DIPA LANTERA (hasil usulan)</th><th colspan="4" class="cc-th-s">DIPA SAKTI (RKK)</th><th rowspan="2" class="n">Selisih<br><small>SAKTI − LANTERA</small></th><th rowspan="2">Temuan</th></tr>' +
    '<tr><th class="n">Vol</th><th>Sat</th><th class="n">Harga</th><th class="n">Jumlah</th><th class="n">Vol</th><th>Sat</th><th class="n">Harga</th><th class="n">Jumlah</th></tr></thead><tbody>' + baris + '</tbody></table></div>';
  var catatan = '<p class="note cc-ket">Detail dikenali dari program, KRO, RO, sub komponen, akun, header, dan uraian; rincian dalam kurung [..], huruf besar/kecil, dan spasi ganda diabaikan. ' +
    'Detail yang sama tetapi ditulis berbeda di SAKTI (RO, sub komponen, dan jumlah rupiah sama) digabung sebagai <b>Berbeda penulisan</b>; selebihnya muncul sebagai <b>Hanya di LANTERA</b> / <b>Hanya di SAKTI</b>. Halaman ini hanya membaca — DIPA resmi berikutnya tetap RKK dari SAKTI.</p>';
  return '<div class="page-sec grid">' + card('cc', judul, sub, kepala(ringkas) + seg + tabel + catatan) + '</div>' + ikat();
}
function ikat(){ setTimeout(bind, 0); return ''; }
function bind(){
  var u = document.getElementById('ccU'), v = document.getElementById('ccV');
  if (u) u.onchange = function(){ C.u = +this.value; C.v = null; C.saring = 'semua'; refresh(); };
  if (v) v.onchange = function(){ C.v = +this.value; C.saring = 'semua'; refresh(); };
  [].forEach.call(document.querySelectorAll('[data-cc-saring]'), function(b){ b.onclick = function(){ C.saring = b.getAttribute('data-cc-saring'); refresh(); }; });
}

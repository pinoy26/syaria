/* js/pages/kinerja.js — Laporan Kinerja Anggaran per Fakultas (pimpinan & perencanaan).
   Pergerakan pagu dari versi RKK paling awal (pagu awal) ke versi terakhir (pagu akhir) dalam TA sesi,
   realisasi FA terakhir, blokir, seri bulanan, pos berdeviasi besar, pos tidak terealisasi, temuan otomatis,
   rekomendasi perencanaan tahun berikutnya; unduh Word & cetak/PDF.
   Data: fungsi database laporan_kinerja(tahun). Pagu awal otomatis mundur bila RKK revisi lama diunggah. */
import { $, esc, rp, tgl, toast, errMsg } from '../utils.js?v=202612310225';
import { S, BOOT, FAK_ORDER } from '../state.js?v=202612310225';
import { card } from '../ui-components.js?v=202612310225';
import { SB } from '../api.js?v=202612310225';
import { refresh, daftarSub } from '../nav.js?v=202612310225';
import { printCard } from '../export.js?v=202612310225';

var K = { data: null, muat: false, err: '', ta: null, unit: '', ambRev: 50, ambSerap: 50, bag: 'ikhtisar', ikh: 'ringkas', buka: {}, rinci: {} };
/* bagian yang dipilih ikut riwayat browser (pindah bagian = setara, tidak menambah tingkat Back) */
daftarSub(['kinerja'], { ambil: function(){ return { bag: K.bag, ikh: K.ikh }; }, pasang: function(x){ if (x && x.bag) K.bag = x.bag; if (x && x.ikh) K.ikh = x.ikh; }, sejajar: function(){ return true; } });
function muat(){
  if (K.muat) return; K.muat = true; K.err = '';
  SB.laporanKinerja(BOOT.ta).then(function(d){ K.data = d; K.rinci = {}; K.buka = {}; K.ta = BOOT.ta; K.muat = false; if (S.page === 'kinerja') refresh(); })
    .catch(function(e){ K.muat = false; K.err = errMsg(e); if (S.page === 'kinerja') refresh(); });
}
function pc(n, d){ return d ? Math.round(1000 * n / d) / 10 : null; }
function fpc(v){ return v == null ? '–' : (v > 0 ? '+' : '') + String(v).replace('.', ',') + '%'; }
function fpc0(v){ return v == null ? '–' : String(v).replace('.', ',') + '%'; }
function urutUnit(a, b){ var ia = FAK_ORDER.indexOf(a), ib = FAK_ORDER.indexOf(b); return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib) || String(a).localeCompare(b); }

/* ---------- volume di uraian: "Penguji Proposal Skripsi PAI [2 ORG x 111 JDL]" ---------- */
function faktor(u){
  var m = String(u || '').match(/\[([^\]]*)\]?\s*$/); if (!m) return [];
  return m[1].split(/\s+x\s+/i).map(function(p){ var q = p.trim().match(/^([\d.,]+)\s*(.*)$/); return q ? { n: +q[1].replace(/\.(?=\d{3})/g, '').replace(',', '.'), sat: (q[2] || '').trim().toUpperCase() } : null; }).filter(Boolean);
}
function dasarUraian(u){ return String(u || '').replace(/\s*\[[^\]]*\]?\s*$/, '').trim(); }
function angka(n){ return Number(n).toLocaleString('id-ID', { maximumFractionDigits: 2 }); }
/* faktor volume yang berubah: [{sat, a, b}] */
function bedaFaktor(x){
  var m = {}, ur = [];
  faktor(x.u0).forEach(function(f){ if (!m[f.sat]){ m[f.sat] = {}; ur.push(f.sat); } m[f.sat].a = f.n; });
  faktor(x.u1).forEach(function(f){ if (!m[f.sat]){ m[f.sat] = {}; ur.push(f.sat); } m[f.sat].b = f.n; });
  return ur.filter(function(k){ return m[k].a !== m[k].b; }).map(function(k){ return { sat: k, a: m[k].a, b: m[k].b }; });
}
/* uraian perubahan satu detail: "JDL 111 → 80 (−28%)", atau volume/harga bila tanpa kurung */
function teksPerubahan(x){
  if (!x.u0) return 'detail baru';
  if (!x.u1) return 'dihapus';
  var f = bedaFaktor(x), t = f.map(function(z){ return (z.sat || 'vol') + ' ' + (z.a == null ? '–' : angka(z.a)) + ' → ' + (z.b == null ? '–' : angka(z.b)) + (z.a && z.b != null ? ' (' + fpc(pc(z.b - z.a, z.a)) + ')' : ''); });
  if (!t.length && x.v0 !== x.v1) t.push('volume ' + angka(x.v0) + ' ' + (x.s0 || '') + ' → ' + angka(x.v1) + ' ' + (x.s1 || ''));
  if (x.h0 != null && x.h1 != null && Math.round(x.h0) !== Math.round(x.h1)) t.push('harga satuan Rp ' + rp(x.h0) + ' → Rp ' + rp(x.h1));
  return t.join(' · ') || 'nilai berubah';
}
/* ringkasan volume satu kegiatan: jumlah per satuan (selain ORG/OJ/DOSEN) awal → akhir */
function ringkasVolume(dd){
  var m = {}; dd.forEach(function(x){ var a = faktor(x.u0), b = faktor(x.u1); if (!a.length || !b.length) return;
    a.forEach(function(f){ var g = b.filter(function(h){ return h.sat === f.sat; })[0]; if (!g || /^(ORG|OJ|OK|DOSEN|ORANG)$/.test(f.sat)) return;
      var z = m[f.sat] = m[f.sat] || { a: 0, b: 0 }; z.a += f.n; z.b += g.n; }); });
  return Object.keys(m).filter(function(k){ return m[k].a !== m[k].b; }).sort(function(p, q){ return Math.abs(m[q].b - m[q].a) - Math.abs(m[p].b - m[p].a); }).slice(0, 2)
    .map(function(k){ return k + ' ' + angka(m[k].a) + ' → ' + angka(m[k].b) + ' (' + fpc(pc(m[k].b - m[k].a, m[k].a)) + ')'; }).join(', ');
}

/* ---------- olah data ---------- */
function olah(d){
  var vs = d.versi || [], ids = vs.map(function(v){ return String(v.id); });
  var awal = String(d.awal), akhir = String(d.akhir);
  var rl = {}, bl = {};
  (d.real || []).forEach(function(x){ rl[x.unit + '|' + x.sub] = x; });
  (d.blokir || []).forEach(function(x){ bl[x.unit + '|' + x.sub] = +x.blokir || 0; });
  var subs = (d.sub || []).map(function(s){
    var p0 = +(s.pagu[awal] || 0), p1 = +(s.pagu[akhir] || 0), r = rl[s.unit + '|' + s.sub] || {}, b = bl[s.unit + '|' + s.sub] || 0;
    var kali = 0; for (var i = 1; i < ids.length; i++) if (Math.round(+(s.pagu[ids[i]] || 0)) !== Math.round(+(s.pagu[ids[i - 1]] || 0))) kali++;
    var sd = +r.sd || 0, ef = p1 - b, fa0 = +r.pagu0 || 0;
    return { unit: s.unit, sub: s.sub, nama: s.nama || s.sub, p0: p0, p1: p1, d: p1 - p0, dp: pc(p1 - p0, p0), kali: kali, blokir: b, sd: sd,
             serap: ef > 0 ? pc(sd, ef) : null, fa0: fa0, dfa: null };
  });
  /* perubahan terhadap pagu FA paling awal (pagu FA = setelah blokir; dibandingkan dengan pagu akhir − blokir) */
  subs.forEach(function(s){ s.dfa = s.fa0 ? pc((s.p1 - s.blokir) - s.fa0, s.fa0) : null; });
  var units = {}; subs.forEach(function(s){
    var u = units[s.unit] = units[s.unit] || { unit: s.unit, p0: 0, p1: 0, blokir: 0, sd: 0, fa0: 0, kegiatan: 0, berubah: 0 };
    u.p0 += s.p0; u.p1 += s.p1; u.blokir += s.blokir; u.sd += s.sd; u.fa0 += s.fa0; u.kegiatan++; if (s.kali) u.berubah++;
  });
  var daftar = Object.keys(units).sort(urutUnit).map(function(k){ var u = units[k]; u.d = u.p1 - u.p0; u.dp = pc(u.d, u.p0); u.serap = pc(u.sd, u.p1 - u.blokir); u.dfa = u.fa0 ? pc((u.p1 - u.blokir) - u.fa0, u.fa0) : null; return u; });
  var vAwal = vs.filter(function(v){ return String(v.id) === awal; })[0], vAkhir = vs.filter(function(v){ return String(v.id) === akhir; })[0];
  return { subs: subs, units: daftar, vAwal: vAwal, vAkhir: vAkhir, versi: vs, detail: d.detail || [], seri: d.seri || [], fa: d.fa, fa0: d.fa_awal };
}
function labelV(v){ return v ? 'DIPA – Revisi ke ' + (v.revisi == null ? '?' : v.revisi) + ' (' + tgl(v.posisi) + ')' : '–'; }
/* kegiatan yang perlu dicatat: revisi besar (terhadap pagu awal atau FA paling awal) */
function besar(s){ return (s.dp != null && Math.abs(s.dp) >= K.ambRev && Math.abs(s.d) >= 1000000) || (s.dfa != null && Math.abs(s.dfa) >= K.ambRev && s.fa0 >= 1000000); }
function rendah(s){ return s.p1 - s.blokir >= 1000000 && s.serap != null && s.serap < K.ambSerap; }

/* ---------- grafik pagu (FA, setelah blokir) & realisasi per posisi ---------- */
function grafik(o, mode){
  var pg = mode === 'pagu', per = pg ? paguPerVersi(o) : perPosisi(o), k = pg ? 'pagu' : 'sd', warna = pg ? '#2563eb' : '#16a34a';
  var ps = Object.keys(per).sort(); if (ps.length < 2) return '<div class="empty">Data belum cukup untuk grafik.</div>';
  if (pg && o.fa && o.fa > ps[ps.length - 1]){ per[o.fa] = per[ps[ps.length - 1]]; ps.push(o.fa); }   /* garis pagu sampai posisi data terakhir */
  var W = 760, H = 230, L = 70, R = 16, T = 40, B = 34, mx = 0; ps.forEach(function(p){ mx = Math.max(mx, per[p][k]); }); mx = mx * 1.08 || 1;
  var t0 = Date.parse(ps[0]), t1 = Date.parse(ps[ps.length - 1]) || t0 + 1;
  var X = function(p){ return L + (W - L - R) * (Date.parse(p) - t0) / ((t1 - t0) || 1); }, Y = function(v){ return T + (H - T - B) * (1 - v / mx); };
  var titik = []; ps.forEach(function(p, i){ if (pg && i) titik.push(X(p).toFixed(1) + ',' + Y(per[ps[i - 1]][k]).toFixed(1)); titik.push(X(p).toFixed(1) + ',' + Y(per[p][k]).toFixed(1)); });
  var luas = '<polygon fill="' + warna + '" fill-opacity=".08" points="' + X(ps[0]).toFixed(1) + ',' + Y(0) + ' ' + titik.join(' ') + ' ' + X(ps[ps.length - 1]).toFixed(1) + ',' + Y(0) + '"/>';
  var garis = '<polyline fill="none" stroke="' + warna + '" stroke-width="2.4" points="' + titik.join(' ') + '"/>';
  var sumbu = [0, 0.25, 0.5, 0.75, 1].map(function(f){ var v = mx * f; return '<line x1="' + L + '" x2="' + (W - R) + '" y1="' + Y(v) + '" y2="' + Y(v) + '" stroke="#e4e7ee"/><text x="' + (L - 6) + '" y="' + (Y(v) + 4) + '" text-anchor="end" font-size="10" fill="#667085">' + (v >= 1e9 ? (v / 1e9).toFixed(2).replace('.', ',') + ' M' : Math.round(v / 1e6) + ' jt') + '</text>'; }).join('');
  var rev = o.versi.filter(function(v){ return v.posisi >= ps[0] && v.posisi <= ps[ps.length - 1]; }).map(function(v, i){ var x = X(v.posisi); return '<line x1="' + x + '" x2="' + x + '" y1="' + T + '" y2="' + (H - B) + '" stroke="#f59e0b" stroke-dasharray="3 3"/><text x="' + (x + 3) + '" y="' + (10 + 11 * (i % 3)) + '" font-size="10" fill="#b45309">Rev ' + (v.revisi == null ? '?' : v.revisi) + '</text>'; }).join('');
  /* label sumbu: awal tiap bulan dalam rentang (Jan, Feb, …) */
  var lab = '', d0 = new Date(ps[0]), d1 = new Date(ps[ps.length - 1]);
  for (var y = d0.getFullYear(), m = d0.getMonth() + 1; new Date(y, m, 1) <= d1; m++){ if (m > 11){ m = 0; y++; }
    var pm = y + '-' + String(m + 1).padStart(2, '0') + '-01'; if (pm <= ps[0]) continue;
    lab += '<line x1="' + X(pm) + '" x2="' + X(pm) + '" y1="' + (H - B) + '" y2="' + (H - B + 4) + '" stroke="#98a2b3"/><text x="' + X(pm) + '" y="' + (H - 12) + '" text-anchor="middle" font-size="10" fill="#667085">' + BLN[m].slice(0, 3) + '</text>'; }
  return '<svg viewBox="0 0 ' + W + ' ' + H + '" class="lk-grafik" role="img" aria-label="Grafik ' + (pg ? 'pagu per revisi' : 'realisasi') + '">' + sumbu + rev + luas + garis + lab + '</svg>' +
    '<p class="note" style="margin:4px 0 0"><span style="color:' + warna + '">━</span> ' + (pg ? 'Pagu menurut RKK setiap revisi DIPA' : 'Realisasi kumulatif (s.d.)') + ' · <span style="color:#b45309">┆</span> revisi DIPA</p>';
}
/* pagu fakultas terpilih menurut setiap versi RKK: { posisi: { pagu, v, berubah } } */
function paguPerVersi(o){
  var per = {}, sub = (K.data.sub || []).filter(function(s){ return !K.unit || s.unit === K.unit; });
  o.versi.forEach(function(v, i){ var id = String(v.id), prev = i ? String(o.versi[i - 1].id) : null, t = 0, n = 0;
    sub.forEach(function(s){ var a = +(s.pagu[id] || 0); t += a; if (prev != null && Math.round(a) !== Math.round(+(s.pagu[prev] || 0))) n++; });
    per[v.posisi] = { pagu: t, v: v, berubah: n }; });
  return per;
}
/* pagu & realisasi per posisi (fakultas terpilih); asal 'rkk' = realisasi bulanan sebelum FA pertama */
function perPosisi(o){
  var per = {}; o.seri.forEach(function(x){ if (K.unit && x.unit !== K.unit) return; var p = per[x.periode] = per[x.periode] || { pagu: 0, sd: 0, asal: x.asal || 'fa' }; p.pagu += +x.pagu || 0; p.sd += +x.sd || 0; });
  return per;
}
function ada(o, asal){ return o.seri.some(function(x){ return x.asal === asal; }); }
function akhirRkk(o){ return o.seri.filter(function(x){ return x.asal === 'rkk'; }).map(function(x){ return x.periode; }).sort().pop(); }
/* posisi terakhir tiap bulan: pagu, realisasi s.d., serapan, realisasi bulan itu */
var BLN = ['Januari','Februari','Maret','April','Mei','Juni','Juli','Agustus','September','Oktober','November','Desember'];
var IK_MATA = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/></svg>';
function mata(kunci, buka, label){ return '<button type="button" class="lk-mata' + (buka ? ' on' : '') + '" data-lkbuka="' + esc(kunci) + '" aria-expanded="' + (buka ? 'true' : 'false') + '" aria-label="' + esc(label) + '" title="' + esc(label) + '">' + IK_MATA + '</button>'; }
/* rincian dimuat sekali per kunci + fakultas */
function rinci(kunci, ambil){
  var k = kunci + '|' + (K.unit || ''), r = K.rinci[k];
  if (r === undefined){ K.rinci[k] = null; ambil().then(function(d){ K.rinci[k] = { d: d }; if (S.page === 'kinerja') refresh(); }, function(e){ K.rinci[k] = { err: errMsg(e) }; if (S.page === 'kinerja') refresh(); }); return null; }
  return r;
}
function selisihSel(a, b){ var d = b - a; return '<td class="n ' + (d < 0 ? 'lk-min' : d > 0 ? 'lk-plus' : '') + '">' + (d > 0 ? '+' : '') + rp(d) + '</td>'; }

/* ---------- riwayat pagu per revisi DIPA ---------- */
function riwayatPagu(o){
  var per = paguPerVersi(o), ps = Object.keys(per).sort(), kol = 8;
  var baris = ps.map(function(p, i){
    var x = per[p], v = x.v, prev = i ? per[ps[i - 1]].pagu : null, kunci = 'v' + v.id, buka = !!K.buka[kunci];
    var tr = '<tr class="' + (buka ? 'lk-terbuka' : '') + '"><td class="c">' + (v.revisi == null ? '?' : v.revisi) + '</td><td>' + (i ? 'DIPA – Revisi ke ' + v.revisi : 'DIPA awal (Revisi 0)') + '</td><td>' + tgl(v.posisi) + '</td>' +
      '<td class="n">' + rp(x.pagu) + '</td>' + (prev == null ? '<td class="n">–</td><td class="n">–</td>' : selisihSel(prev, x.pagu) + '<td class="n">' + (prev ? fpc(pc(x.pagu - prev, prev)) : '–') + '</td>') +
      '<td class="c">' + (i ? (x.berubah ? x.berubah : '–') : '–') + '</td><td class="c noprint">' + (i && x.berubah ? mata(kunci, buka, 'Lihat anggaran yang direvisi pada Revisi ' + v.revisi) : '') + '</td></tr>';
    if (buka) tr += '<tr class="lk-rinci"><td colspan="' + kol + '">' + rinciRevisi(v) + '</td></tr>';
    return tr; }).join('');
  return grafik(o, 'pagu') + '<div class="tbl"><table class="lk-tb"><thead><tr><th class="c">Rev</th><th>Revisi DIPA</th><th>Tanggal</th><th class="n">Pagu</th><th class="n">Perubahan (Rp)</th><th class="n">%</th><th class="c">Kegiatan berubah</th><th class="c noprint">Lihat</th></tr></thead><tbody>' + baris + '</tbody></table></div>' +
    '<p class="note">Pagu ' + (K.unit ? esc(K.unit) : 'seluruh fakultas') + ' menurut RKK setiap revisi (termasuk anggaran yang diblokir). Tekan ikon mata untuk melihat detail anggaran yang direvisi.</p>';
}
function rinciRevisi(v){
  var r = rinci('v' + v.id, function(){ return SB.laporanRevisiDetail(v.id, K.unit || null); });
  if (!r) return '<div class="loading">Memuat detail Revisi ' + v.revisi + '…</div>';
  if (r.err) return '<div class="empty">' + esc(r.err) + '</div>';
  var dd = r.d.detail || []; if (!dd.length) return '<div class="empty">Tidak ada detail fakultas yang berubah.</div>';
  var grup = [], g = null; dd.forEach(function(x){ var kk = x.unit + '|' + x.sub; if (!g || g.k !== kk){ g = { k: kk, x: x, isi: [], a: 0, b: 0 }; grup.push(g); } g.isi.push(x); g.a += +x.awal; g.b += +x.akhir; });
  var ta = 0, tb = 0, no = 0, batas = 300, tampil = 0;
  var isi = grup.map(function(g){ ta += g.a; tb += g.b; if (tampil >= batas) return '';
    return '<tr class="lk-grup"><td colspan="6">' + (K.unit ? '' : esc(g.x.unit) + ' · ') + esc(g.x.sub) + ' ' + esc(g.x.nama || '') + '</td><td class="n">' + rp(g.a) + '</td><td class="n">' + rp(g.b) + '</td>' + selisihSel(g.a, g.b) + '</tr>' +
      g.isi.map(function(x){ if (tampil++ >= batas) return ''; var va = faktor(x.u0), vb = faktor(x.u1), tv = function(f, vv, sa){ return f.length ? f.map(function(z){ return angka(z.n) + ' ' + z.sat; }).join(' × ') : (vv == null ? '–' : angka(vv) + ' ' + (sa || '')); };
        return '<tr><td class="c">' + (++no) + '</td><td>' + esc(dasarUraian(x.u1 || x.u0)) + '</td><td class="c">' + esc(x.akun) + '</td><td>' + esc(x.u0 ? tv(va, x.v0, x.s0) : '–') + '</td><td>' + esc(x.u1 ? tv(vb, x.v1, x.s1) : '–') + '</td><td>' + esc(teksPerubahan(x)) + '</td>' +
          '<td class="n">' + rp(x.awal) + '</td><td class="n">' + rp(x.akhir) + '</td>' + selisihSel(+x.awal, +x.akhir) + '</tr>'; }).join(''); }).join('');
  return '<div class="lk-rinci-k"><b>Detail anggaran yang direvisi pada Revisi ' + v.revisi + '</b> (' + tgl(v.posisi) + ') · ' + dd.length + ' detail</div>' +
    '<div class="tbl"><table class="lk-tb lk-tb-s"><thead><tr><th class="c">No</th><th>Uraian detail</th><th class="c">Akun</th><th>Volume sebelum</th><th>Volume sesudah</th><th>Yang berubah</th><th class="n">Sebelum</th><th class="n">Sesudah</th><th class="n">Selisih</th></tr></thead><tbody>' + isi +
    '<tr class="lk-total"><td colspan="6">Jumlah</td><td class="n">' + rp(ta) + '</td><td class="n">' + rp(tb) + '</td>' + selisihSel(ta, tb) + '</tr></tbody></table></div>' +
    (tampil > batas ? '<p class="note">Ditampilkan ' + batas + ' dari ' + dd.length + ' detail.</p>' : '');
}

/* ---------- riwayat realisasi per bulan ---------- */
var BLN = ['Januari','Februari','Maret','April','Mei','Juni','Juli','Agustus','September','Oktober','November','Desember'];
function riwayatRealisasi(o){
  var per = perPosisi(o), akhir = {}; Object.keys(per).sort().forEach(function(p){ akhir[p.slice(0, 7)] = p; });
  var bl = Object.keys(akhir).sort(); if (!bl.length) return '<div class="empty">Belum ada data realisasi.</div>';
  var lalu = 0, lp = null, kol = 7;
  var baris = bl.map(function(b){ var p = akhir[b], x = per[p], ini = x.sd - lalu, sebelum = lp, kunci = 'b' + p, buka = !!K.buka[kunci]; lalu = x.sd; lp = p;
    var tr = '<tr class="' + (buka ? 'lk-terbuka' : '') + '"><td>' + BLN[+b.slice(5, 7) - 1] + '</td><td>' + tgl(p) + (x.asal === 'rkk' ? ' <span class="lk-tag">pagu RKK</span>' : '') + '</td><td class="n">' + rp(x.pagu) + '</td>' +
      '<td class="n">' + rp(ini) + '</td><td class="n">' + rp(x.sd) + '</td><td class="n">' + fpc0(pc(x.sd, x.pagu)) + '</td><td class="c noprint">' + mata(kunci, buka, 'Lihat realisasi ' + BLN[+b.slice(5, 7) - 1]) + '</td></tr>';
    if (buka) tr += '<tr class="lk-rinci"><td colspan="' + kol + '">' + rinciBulan(p, sebelum, BLN[+b.slice(5, 7) - 1]) + '</td></tr>';
    return tr; }).join('');
  return grafik(o, 'sd') + '<div class="tbl"><table class="lk-tb"><thead><tr><th>Bulan</th><th>Posisi data</th><th class="n">Pagu</th><th class="n">Realisasi bulan ini</th><th class="n">Realisasi s.d.</th><th class="n">Serapan</th><th class="c noprint">Lihat</th></tr></thead><tbody>' + baris + '</tbody></table></div>' +
    '<p class="note">Posisi data terakhir setiap bulan. ' + (ada(o, 'rkk') ? 'Sampai ' + tgl(akhirRkk(o)) + ' pagu memakai RKK yang berlaku (termasuk blokir); sesudahnya pagu FA (setelah blokir). ' : '') + 'Tekan ikon mata untuk melihat realisasi per kegiatan.</p>';
}
function rinciBulan(p, sebelum, nama){
  var r = rinci('b' + p, function(){ return SB.laporanRealisasiBulan(K.ta, p, sebelum, K.unit || null); });
  if (!r) return '<div class="loading">Memuat realisasi ' + nama + '…</div>';
  if (r.err) return '<div class="empty">' + esc(r.err) + '</div>';
  var dd = (r.d || []).filter(function(x){ return +x.sd || +x.sd0; }), nol = (r.d || []).length - dd.length;
  dd.sort(function(a, b){ return (a.unit < b.unit ? -1 : a.unit > b.unit ? 1 : 0) || ((b.sd - b.sd0) - (a.sd - a.sd0)); });
  var t = { pagu: 0, sd0: 0, ini: 0, sd: 0 }; (r.d || []).forEach(function(x){ t.pagu += +x.pagu; t.sd0 += +x.sd0; t.sd += +x.sd; }); t.ini = t.sd - t.sd0;
  var no = 0;
  return '<div class="lk-rinci-k"><b>Realisasi per kegiatan · ' + nama + '</b> (posisi ' + tgl(p) + ')</div>' +
    (!dd.length ? '<div class="empty">Belum ada realisasi sampai bulan ini.</div>' :
    '<div class="tbl"><table class="lk-tb lk-tb-s"><thead><tr><th class="c">No</th><th>Kegiatan</th><th class="n">Pagu</th><th class="n">S.d. bulan lalu</th><th class="n">Bulan ini</th><th class="n">S.d. bulan ini</th><th class="n">Serapan</th></tr></thead><tbody>' +
    dd.map(function(x){ var ini = x.sd - x.sd0; return '<tr' + (ini ? '' : ' class="lk-redup"') + '><td class="c">' + (++no) + '</td><td>' + (K.unit ? '' : '<b>' + esc(x.unit) + '</b> · ') + esc(x.sub) + ' ' + esc(x.nama || '') + '</td><td class="n">' + rp(x.pagu) + '</td><td class="n">' + rp(x.sd0) + '</td>' +
      '<td class="n ' + (ini < 0 ? 'lk-min' : ini > 0 ? 'lk-plus' : '') + '">' + rp(ini) + '</td><td class="n">' + rp(x.sd) + '</td><td class="n">' + fpc0(pc(+x.sd, +x.pagu)) + '</td></tr>'; }).join('') +
    '<tr class="lk-total"><td colspan="2">Jumlah</td><td class="n">' + rp(t.pagu) + '</td><td class="n">' + rp(t.sd0) + '</td><td class="n">' + rp(t.ini) + '</td><td class="n">' + rp(t.sd) + '</td><td class="n">' + fpc0(pc(t.sd, t.pagu)) + '</td></tr></tbody></table></div>') +
    (nol ? '<p class="note">' + nol + ' kegiatan belum ada realisasi sampai bulan ini (tidak ditampilkan).</p>' : '');
}

/* ---------- sorotan: kartu ringkas per fakultas + kegiatan dengan revisi besar ---------- */
function sorotan(o){
  var us = o.units.filter(function(u){ return !K.unit || u.unit === K.unit; });
  var kartuUnit = us.map(function(u){ var sr = u.serap == null ? 0 : Math.max(0, Math.min(100, u.serap));
    return '<div class="lk-sk lk-sk-u"><div class="lk-sk-h"><b>' + esc(u.unit) + '</b><span class="lk-chip ' + (u.d < 0 ? 'turun' : u.d > 0 ? 'naik' : '') + '">' + (u.d ? (u.d < 0 ? '▼ ' : '▲ ') + fpc(u.dp) : 'tetap') + '</span></div>' +
      '<dl class="lk-dl"><dt>Pagu awal</dt><dd>Rp ' + rp(u.p0) + '</dd><dt>Pagu akhir</dt><dd>Rp ' + rp(u.p1) + '</dd>' + (u.blokir ? '<dt>Blokir</dt><dd>Rp ' + rp(u.blokir) + '</dd>' : '') + '<dt>Realisasi</dt><dd>Rp ' + rp(u.sd) + '</dd></dl>' +
      '<div class="lk-sk-bar"><div class="lk-bar"><i style="width:' + sr + '%"></i></div><span>Serapan <b>' + fpc0(u.serap) + '</b> · ' + u.berubah + ' dari ' + u.kegiatan + ' kegiatan direvisi</span></div></div>'; }).join('');
  var sb = o.subs.filter(function(s){ return (!K.unit || s.unit === K.unit) && besar(s); })
    .sort(function(a, b){ return Math.abs(Math.min(a.d, (a.p1 - a.blokir) - a.fa0)) < Math.abs(Math.min(b.d, (b.p1 - b.blokir) - b.fa0)) ? 1 : -1; }).slice(0, 8);
  var kartuKeg = sb.map(function(s){
    var keFa = s.dfa != null && Math.abs(s.dfa) >= Math.abs(s.dp || 0), awal = keFa ? s.fa0 : s.p0, ubah = keFa ? s.dfa : s.dp;
    var rv = ringkasVolume(o.detail.filter(function(x){ return x.unit === s.unit && x.sub === s.sub; }));
    var simpul = s.serap != null && s.serap >= 85 ? ['ok', 'Serapan tinggi setelah dipotong — rencana awal di atas kebutuhan riil'] : s.serap != null && s.serap < K.ambSerap ? ['crit', 'Sudah dipotong, tetapi tetap kurang terserap'] : s.p1 === 0 ? ['warn', 'Kegiatan dihapus seluruhnya'] : null;
    return '<div class="lk-sk"><div class="lk-sk-h"><span>' + (K.unit ? '' : '<b>' + esc(s.unit) + '</b> · ') + '<span class="note">' + esc(s.sub) + '</span></span><span class="lk-chip ' + (ubah < 0 ? 'turun' : 'naik') + '">' + fpc(ubah) + '</span></div>' +
      '<div class="lk-sk-t">' + esc(s.nama) + '</div>' +
      '<dl class="lk-dl"><dt>Direncanakan</dt><dd>Rp ' + rp(awal) + ' <span class="note">(' + (keFa ? 'pagu FA ' + tgl(o.fa0) : 'Revisi ' + (o.vAwal ? o.vAwal.revisi : 0)) + ')</span></dd>' +
      '<dt>Pagu akhir</dt><dd>Rp ' + rp(s.p1) + (s.blokir ? ' <span class="note">(blokir Rp ' + rp(s.blokir) + ')</span>' : '') + '</dd>' +
      '<dt>Realisasi</dt><dd>Rp ' + rp(s.sd) + (s.serap != null ? ' <span class="note">(' + fpc0(s.serap) + ')</span>' : '') + '</dd>' +
      (rv ? '<dt>Volume</dt><dd>' + esc(rv) + '</dd>' : '') + '<dt>Direvisi</dt><dd>' + s.kali + ' kali</dd></dl>' +
      (simpul ? '<div class="lk-simpul ' + simpul[0] + '">' + simpul[1] + '</div>' : '') + '</div>'; }).join('');
  return '<h3 class="lk-sh">Kondisi ' + (K.unit ? esc(K.unit) : 'per fakultas') + '</h3><div class="lk-sg">' + kartuUnit + '</div>' +
    '<h3 class="lk-sh">Kegiatan dengan revisi besar <span class="note">(≥ ' + K.ambRev + '%, ' + sb.length + ' teratas)</span></h3>' +
    (kartuKeg ? '<div class="lk-sg">' + kartuKeg + '</div>' : '<div class="empty">Tidak ada kegiatan dengan revisi ≥ ' + K.ambRev + '%.</div>') +
    '<p class="note noprint"><button type="button" class="lk-tautan" data-lkbag="temuan">Lihat semua temuan & rekomendasi →</button></p>';
}

/* ---------- temuan & rekomendasi (kalimat) ---------- */
function temuan(o){
  var t = [], us = o.units.filter(function(u){ return !K.unit || u.unit === K.unit; });
  var bp = (K.data && K.data.blokir_periode) || [];
  if (bp.length) t.push('<b>Blokir anggaran TA ' + K.ta + '</b> (seluruh satker): ' + bp.map(function(b){ return 'Rp ' + rp(b.nilai) + ' (' + (b.jenis === 'TERPUSAT' ? 'terpusat' : 'mandiri') + ', ' + tgl(b.mulai) + (b.selesai ? ' – dibuka ' + tgl(b.selesai) : ' – masih berlaku') + ')'; }).join('; ') +
    '. Selama diblokir, anggaran tersebut tidak dapat direalisasikan sehingga memengaruhi serapan & jadwal kegiatan fakultas.');
  us.forEach(function(u){
    t.push('<b>' + esc(u.unit) + '</b>: pagu ' + (u.d < 0 ? 'turun' : u.d > 0 ? 'naik' : 'tetap') + ' dari Rp ' + rp(u.p0) + ' (' + labelV(o.vAwal) + ') menjadi Rp ' + rp(u.p1) + ' (' + labelV(o.vAkhir) + ')' + (u.d ? ', ' + fpc(u.dp) : '') +
      (u.dfa != null && Math.abs(u.dfa) >= 5 ? '; dibanding pagu FA ' + tgl(o.fa0) + ' ' + fpc(u.dfa) : '') + '. Realisasi Rp ' + rp(u.sd) + ' (' + fpc0(u.serap) + ' dari pagu efektif).');
  });
  var sb = o.subs.filter(function(s){ return (!K.unit || s.unit === K.unit) && besar(s); }).sort(function(a, b){ return Math.abs(Math.min(a.d, (a.p1 - a.blokir) - a.fa0)) < Math.abs(Math.min(b.d, (b.p1 - b.blokir) - b.fa0)) ? 1 : -1; });
  sb.slice(0, 8).forEach(function(s){
    var awal = s.dfa != null && Math.abs(s.dfa) >= Math.abs(s.dp || 0) ? s.fa0 : s.p0, ket = awal === s.fa0 && s.fa0 ? 'pagu FA ' + tgl(o.fa0) : labelV(o.vAwal);
    var keFa = awal === s.fa0;   /* pembanding pagu FA (setelah blokir) → bandingkan dengan pagu efektif */
    t.push('<b>' + esc(s.unit) + ' · ' + esc(s.nama) + '</b>: direncanakan Rp ' + rp(awal) + ' (' + esc(ket) + '), direvisi menjadi Rp ' + rp(s.p1) +
      (s.blokir ? ' (diblokir Rp ' + rp(s.blokir) + ', efektif Rp ' + rp(s.p1 - s.blokir) + ')' : '') + ' — ' + fpc(keFa ? s.dfa : s.dp) + (keFa ? ' pagu efektif' : '') +
      ', terealisasi Rp ' + rp(s.sd) + (s.serap != null ? ' (' + fpc0(s.serap) + ')' : '') + '. ' +
      (function(){ var rv = ringkasVolume(o.detail.filter(function(x){ return x.unit === s.unit && x.sub === s.sub; })); return rv ? 'Volume yang direvisi: ' + esc(rv) + '. ' : ''; })() +
      (s.serap != null && s.serap >= 85 ? 'Serapan tinggi setelah dipotong: <i>rencana awal jauh di atas kebutuhan riil</i>.' : s.serap != null && s.serap < K.ambSerap ? 'Sudah dipotong, tetapi tetap kurang terserap.' : ''));
  });
  var sr = o.subs.filter(function(s){ return (!K.unit || s.unit === K.unit) && rendah(s) && !s.kali; }).sort(function(a, b){ return (b.p1 - b.blokir - b.sd) - (a.p1 - a.blokir - a.sd); });
  if (sr.length) t.push('<b>Pos tidak/kurang terealisasi tanpa revisi</b> (' + sr.length + ' kegiatan, sisa Rp ' + rp(sr.reduce(function(a, s){ return a + (s.p1 - s.blokir - s.sd); }, 0)) + '): ' +
    sr.slice(0, 6).map(function(s){ return esc(s.unit) + ' · ' + esc(s.nama) + ' (' + fpc0(s.serap) + ')'; }).join('; ') + (sr.length > 6 ? '; …' : '') + '. Anggaran mengendap hingga akhir tahun sementara pos lain dipotong.');
  var rek = [];
  if (sb.length) rek.push('Pagu ' + sb.slice(0, 5).map(function(s){ return esc(s.nama.toLowerCase()); }).join(', ') + ' TA ' + (K.ta + 1) + ' disusun berbasis realisasi TA ' + K.ta + ' (bukan rencana awal), dengan volume yang dapat dipertanggungjawabkan (jumlah mahasiswa/ujian/SKS riil).');
  if (sr.length) rek.push('Kegiatan dengan serapan di bawah ' + K.ambSerap + '% pada TA ' + K.ta + ' wajib disertai justifikasi & jadwal pelaksanaan sebelum dianggarkan kembali; bila tidak terlaksana sampai triwulan III, segera direvisi ke kebutuhan prioritas.');
  rek.push('Fakultas diminta melakukan reviu kebutuhan setiap awal triwulan (periode revisi 1–7), agar penyesuaian tidak menumpuk di akhir tahun.');
  return { temuan: t, rekomendasi: rek };
}

/* ---------- tampilan ---------- */
export function renderKinerja(){
  if (K.ta !== BOOT.ta){ K.data = null; }
  if (!K.data){ if (!K.err) muat(); return '<div class="loading">' + (K.err ? esc(K.err) : 'Menyusun laporan kinerja anggaran…') + '</div>'; }
  if (K.data.kosong) return '<div class="glass card"><h2>Laporan Kinerja Anggaran</h2><p class="note">Belum ada RKK TA ' + BOOT.ta + '.</p></div>';
  var o = olah(K.data), us = o.units.map(function(u){ return u.unit; }), tm = temuan(o);
  var pil = '<div class="form noprint lk-pilih"><label class="f" for="lkUnit">Fakultas<select id="lkUnit"><option value="">Semua fakultas</option>' + us.map(function(u){ return '<option value="' + esc(u) + '"' + (u === K.unit ? ' selected' : '') + '>' + esc(u) + '</option>'; }).join('') + '</select></label>' +
    '<label class="f" for="lkRev">Ambang revisi (%)<input type="number" id="lkRev" min="5" max="100" step="5" value="' + K.ambRev + '"></label>' +
    '<label class="f" for="lkSerap">Ambang serapan (%)<input type="number" id="lkSerap" min="5" max="100" step="5" value="' + K.ambSerap + '"></label>' +
    '<div class="tools"><button class="btn primary" type="button" id="lkWord">Unduh Word</button><button class="btn" type="button" id="lkPdf">Cetak / PDF</button></div></div>';
  var dasar = '<p class="note">Pagu awal: <b>' + esc(labelV(o.vAwal)) + '</b> · pagu akhir: <b>' + esc(labelV(o.vAkhir)) + '</b> · realisasi: FA ' + tgl(o.fa) + (o.fa0 ? ' · pembanding awal: pagu FA ' + tgl(o.fa0) : '') +
    '. Pagu awal otomatis mundur bila RKK revisi lebih lama (mis. DIPA awal) diunggah di Kelola Data.</p>';
  var ringkas = '<div class="tbl"><table class="lk-tb"><thead><tr><th>Fakultas</th><th class="n">Pagu awal</th><th class="n">Pagu akhir</th><th class="n">Perubahan</th><th class="n">% vs FA ' + tgl(o.fa0) + '</th><th class="n">Blokir</th><th class="n">Realisasi</th><th class="n">Serapan</th><th class="n">Kegiatan direvisi</th></tr></thead><tbody>' +
    o.units.filter(function(u){ return !K.unit || u.unit === K.unit; }).concat(K.unit ? [] : [jumlahUnit(o.units)]).map(function(u){ return '<tr' + (u.jumlah ? ' class="lk-jumlah"' : '') + '><td><b>' + esc(u.unit) + '</b></td><td class="n">' + rp(u.p0) + '</td><td class="n">' + rp(u.p1) + '</td><td class="n">' + (u.d ? rp(u.d) + '<br><span class="note">' + fpc(u.dp) + '</span>' : '–') + '</td><td class="n">' + fpc(u.dfa) + '</td><td class="n">' + (u.blokir ? rp(u.blokir) : '–') + '</td><td class="n">' + rp(u.sd) + '</td><td class="n">' + fpc0(u.serap) + '</td><td class="n">' + u.berubah + ' / ' + u.kegiatan + '</td></tr>'; }).join('') +
    '</tbody></table></div>';
  var pilih = function(f){ return o.subs.filter(function(s){ return (!K.unit || s.unit === K.unit) && f(s); }); };
  var dev = pilih(function(s){ return s.d !== 0 || besar(s); }).sort(function(a, b){ return Math.abs(b.d) - Math.abs(a.d); });
  var det = {}; o.detail.forEach(function(x){ (det[x.unit + '|' + x.sub] = det[x.unit + '|' + x.sub] || []).push(x); });
  var tabelDev = !dev.length ? '<div class="empty">Tidak ada kegiatan yang berubah antara pagu awal dan pagu akhir.</div>' :
    '<div class="tbl"><table class="lk-tb"><thead><tr><th>Kegiatan</th><th class="n">Pagu awal</th><th class="n">Pagu akhir</th><th class="n">Perubahan</th><th class="n">vs FA ' + tgl(o.fa0) + '</th><th class="n">Realisasi</th><th class="n">Serapan</th><th class="n">Kali direvisi</th></tr></thead><tbody>' +
    dev.slice(0, 30).map(function(s){ var dd = (det[s.unit + '|' + s.sub] || []).sort(function(a, b){ return Math.abs(b.akhir - b.awal) - Math.abs(a.akhir - a.awal); });
      return '<tr class="' + (besar(s) ? 'lk-merah' : '') + '"><td>' + (K.unit ? '' : '<b>' + esc(s.unit) + '</b> · ') + esc(s.sub) + ' ' + esc(s.nama) + (besar(s) ? ' <span class="pill st-crit ag-bl"><i></i>revisi ≥ ' + K.ambRev + '%</span>' : '') +
        (dd.length ? '<details class="lk-det"><summary>' + dd.length + ' detail berubah</summary><ul>' + dd.slice(0, 15).map(function(x){ return '<li><b>' + esc(dasarUraian(x.u1 || x.u0)) + '</b> <span class="note">(' + esc(x.akun) + ')</span>: ' + esc(teksPerubahan(x)) + ' · Rp ' + rp(x.awal) + ' → Rp ' + rp(x.akhir) + '</li>'; }).join('') + '</ul></details>' : '') + '</td>' +
        '<td class="n">' + rp(s.p0) + '</td><td class="n">' + rp(s.p1) + '</td><td class="n">' + (s.d ? fpc(s.dp) : '–') + '</td><td class="n">' + fpc(s.dfa) + '</td><td class="n">' + rp(s.sd) + '</td><td class="n">' + fpc0(s.serap) + '</td><td class="n">' + s.kali + '</td></tr>'; }).join('') +
    '</tbody></table></div>' + (dev.length > 30 ? '<p class="note">… dan ' + (dev.length - 30) + ' kegiatan lain.</p>' : '');
  var low = pilih(rendah).sort(function(a, b){ return (b.p1 - b.blokir - b.sd) - (a.p1 - a.blokir - a.sd); });
  var tabelLow = !low.length ? '<div class="empty">Tidak ada kegiatan dengan serapan di bawah ' + K.ambSerap + '%.</div>' :
    '<div class="tbl"><table class="lk-tb"><thead><tr><th>Kegiatan</th><th class="n">Pagu efektif</th><th class="n">Realisasi</th><th class="n">Sisa</th><th class="n">Serapan</th><th>Direvisi?</th></tr></thead><tbody>' +
    low.map(function(s){ return '<tr><td>' + (K.unit ? '' : '<b>' + esc(s.unit) + '</b> · ') + esc(s.sub) + ' ' + esc(s.nama) + '</td><td class="n">' + rp(s.p1 - s.blokir) + '</td><td class="n">' + rp(s.sd) + '</td><td class="n">' + rp(s.p1 - s.blokir - s.sd) + '</td><td class="n">' + fpc0(s.serap) + '</td><td>' + (s.kali ? s.kali + ' kali' : '<b>tidak</b>') + '</td></tr>'; }).join('') +
    '</tbody></table></div>';
  var dv = o.detail.filter(function(x){ return !K.unit || x.unit === K.unit; }).sort(function(a, b){ return Math.abs(b.akhir - b.awal) - Math.abs(a.akhir - a.awal); });
  var namaSub = {}; o.subs.forEach(function(s){ namaSub[s.unit + '|' + s.sub] = s.nama; });
  var tabelVol = !dv.length ? '<div class="empty">Tidak ada detail yang berubah.</div>' :
    '<div class="tbl"><table class="lk-tb"><thead><tr><th>Detail</th><th>Volume awal</th><th>Volume akhir</th><th>Yang berubah</th><th class="n">Jumlah awal</th><th class="n">Jumlah akhir</th><th class="n">%</th></tr></thead><tbody>' +
    dv.slice(0, 40).map(function(x){ var va = faktor(x.u0), vb = faktor(x.u1), tv = function(f, v, sa){ return f.length ? f.map(function(z){ return angka(z.n) + ' ' + z.sat; }).join(' × ') : (v == null ? '–' : angka(v) + ' ' + (sa || '')); };
      return '<tr><td>' + (K.unit ? '' : '<b>' + esc(x.unit) + '</b> · ') + esc(dasarUraian(x.u1 || x.u0)) + '<br><span class="note">' + esc(x.sub + ' ' + (namaSub[x.unit + '|' + x.sub] || '') + ' · ' + x.akun) + '</span></td>' +
        '<td>' + esc(x.u0 ? tv(va, x.v0, x.s0) : '–') + '</td><td>' + esc(x.u1 ? tv(vb, x.v1, x.s1) : '–') + '</td><td>' + esc(teksPerubahan(x)) + '</td>' +
        '<td class="n">' + rp(x.awal) + '</td><td class="n">' + rp(x.akhir) + '</td><td class="n">' + (x.awal ? fpc(pc(x.akhir - x.awal, x.awal)) : '–') + '</td></tr>'; }).join('') +
    '</tbody></table></div>' + (dv.length > 40 ? '<p class="note">… dan ' + (dv.length - 40) + ' detail lain (lihat rincian per kegiatan di atas).</p>' : '');
  var blokirTab = (function(){ var bp = K.data.blokir_periode || []; if (!bp.length) return '<div class="empty">Belum ada riwayat blokir yang dicatat untuk TA ' + K.ta + '.</div>';
    return '<div class="tbl"><table class="lk-tb"><thead><tr><th>Mulai</th><th>Dibuka</th><th class="n">Nilai</th><th>Jenis</th><th>Keterangan</th></tr></thead><tbody>' +
      bp.map(function(b){ return '<tr><td>' + tgl(b.mulai) + '</td><td>' + (b.selesai ? tgl(b.selesai) : '<b>masih berlaku</b>') + '</td><td class="n">' + rp(b.nilai) + '</td><td>' + (b.jenis === 'TERPUSAT' ? 'Terpusat' : 'Mandiri') + '</td><td>' + esc(b.keterangan) + '</td></tr>'; }).join('') +
      '</tbody></table></div>'; })();
  var temuanIsi = '<ol class="lk-list">' + tm.temuan.map(function(x){ return '<li>' + x + '</li>'; }).join('') + '</ol><h3 class="at-h">Rekomendasi perencanaan TA ' + (K.ta + 1) + '</h3><ol class="lk-list">' + tm.rekomendasi.map(function(x){ return '<li>' + x + '</li>'; }).join('') + '</ol>';
  var sorotIsi = sorotan(o);
  var segIkh = '<div class="seg-row noprint"><div class="seg" role="group" aria-label="Tampilan ikhtisar">' +
    [['ringkas', 'Ringkasan per fakultas'], ['sorot', 'Sorotan']].map(function(x){ return '<button type="button" data-lkikh="' + x[0] + '" aria-pressed="' + (K.ikh === x[0]) + '">' + x[1] + '</button>'; }).join('') + '</div></div>';
  var ikhtisar = segIkh + (K.ikh === 'sorot' ? sorotIsi : ringkas);
  var ikhtisarCetak = ringkas + '<h3 class="at-h">Sorotan</h3>' + sorotIsi;
  var nBesar = dev.filter(besar).length;
  /* bagian laporan: dipilih dari menu kiri; cetak & Word memuat semuanya */
  var BAG = [
    { id: 'ikhtisar', cetak: ikhtisarCetak, ik: '▦', t: 'Ikhtisar', sub: 'Pagu awal → akhir ' + (K.unit ? esc(K.unit) : 'per fakultas') + '; serapan terhadap pagu efektif (pagu akhir − blokir).', isi: ikhtisar },
    { id: 'pagu', ik: '↗', t: 'Riwayat pagu', sub: 'Pagu setiap revisi DIPA; ikon mata menampilkan detail anggaran yang direvisi.', isi: riwayatPagu(o), n: Object.keys(paguPerVersi(o)).filter(function(p, i){ return i && paguPerVersi(o)[p].berubah; }).length },
    { id: 'realisasi', ik: '◷', t: 'Riwayat realisasi', sub: 'Realisasi setiap bulan; ikon mata menampilkan realisasi per kegiatan.', isi: riwayatRealisasi(o) },
    { id: 'blokir', ik: '⊘', t: 'Riwayat blokir', sub: 'Blokir seluruh satker (nilai dicatat Admin Utama).', isi: blokirTab, n: (K.data.blokir_periode || []).length },
    { id: 'temuan', ik: '✎', t: 'Temuan & rekomendasi', sub: 'Disusun otomatis dari data; periksa sebelum dipaparkan.', isi: temuanIsi, n: tm.temuan.length },
    { id: 'revisi', ik: '⇅', t: 'Kegiatan direvisi', sub: 'Diurutkan menurut besar perubahan; merah = perubahan ≥ ' + K.ambRev + '% (terhadap pagu awal atau pagu FA ' + tgl(o.fa0) + ').', isi: tabelDev, n: dev.length, merah: nBesar },
    { id: 'volume', ik: '#', t: 'Perubahan volume', sub: 'Dibaca dari uraian RKK, mis. [2 ORG x 111 JDL] → [2 ORG x 80 JDL].', isi: tabelVol, n: dv.length },
    { id: 'serapan', ik: '◔', t: 'Serapan rendah', sub: 'Kegiatan dengan serapan di bawah ' + K.ambSerap + '% dari pagu efektif.', isi: tabelLow, n: low.length, merah: low.length }
  ];
  if (!BAG.some(function(b){ return b.id === K.bag; })) K.bag = 'ikhtisar';
  var aktif = BAG.filter(function(b){ return b.id === K.bag; })[0];
  /* angka utama (fakultas terpilih atau seluruh fakultas) */
  var us2 = o.units.filter(function(u){ return !K.unit || u.unit === K.unit; }), T = { p0: 0, p1: 0, bl: 0, sd: 0, keg: 0, ber: 0 };
  us2.forEach(function(u){ T.p0 += u.p0; T.p1 += u.p1; T.bl += u.blokir; T.sd += u.sd; T.keg += u.kegiatan; T.ber += u.berubah; });
  var ef = T.p1 - T.bl, serap = pc(T.sd, ef);
  var kpi = '<div class="lk-kpi">' +
    ubin('Pagu awal', 'Rp ' + rp(T.p0), labelV(o.vAwal)) +
    ubin('Pagu akhir', 'Rp ' + rp(T.p1), (T.p1 - T.p0 ? '<b class="' + (T.p1 < T.p0 ? 'lk-turun' : 'lk-naik') + '">' + (T.p1 < T.p0 ? '▼ ' : '▲ ') + fpc(pc(T.p1 - T.p0, T.p0)) + '</b> · Rp ' + rp(T.p1 - T.p0) : 'tetap') + '<br>' + esc(labelV(o.vAkhir)), true) +
    ubin('Blokir berlaku', T.bl ? 'Rp ' + rp(T.bl) : '–', 'pagu efektif Rp ' + rp(ef)) +
    ubin('Realisasi', 'Rp ' + rp(T.sd), 'posisi FA ' + tgl(o.fa)) +
    '<div class="lk-ubin"><span class="lk-ul">Serapan</span><b class="lk-uv">' + fpc0(serap) + '</b><div class="lk-bar"><i style="width:' + Math.max(0, Math.min(100, serap || 0)) + '%"></i></div><span class="lk-uk">dari pagu efektif</span></div>' +
    ubin('Kegiatan direvisi', T.ber + ' / ' + T.keg, nBesar ? nBesar + ' kegiatan berubah ≥ ' + K.ambRev + '%' : 'tidak ada perubahan besar') +
  '</div>';
  var menu = '<nav class="lk-nav noprint" aria-label="Bagian laporan">' + BAG.map(function(b){
    return '<button type="button" data-lkbag="' + b.id + '"' + (b.id === K.bag ? ' aria-current="page" class="on"' : '') + '><span class="lk-ik" aria-hidden="true">' + b.ik + '</span><span class="lk-nt">' + b.t + '</span>' +
      (b.n ? '<span class="lk-nb' + (b.merah ? ' merah' : '') + '">' + (b.merah && b.merah !== b.n ? b.merah + '/' + b.n : b.n) + '</span>' : '') + '</button>'; }).join('') + '</nav>';
  setTimeout(ikat, 0);
  var judul = 'Laporan Kinerja Anggaran ' + (K.unit || 'Fakultas') + ' TA ' + K.ta;
  return '<div class="page-sec grid" id="lkSemua">' +
    '<section class="glass card lk-kepala"><div class="lk-judul"><div><span class="lk-crumb">Laporan · Kinerja Anggaran</span><h2>' + esc(judul) + '</h2></div></div>' + pil + dasar + '</section>' +
    kpi +
    '<div class="lk-badan">' + menu +
      '<section class="glass card lk-isi" id="lk-' + aktif.id + '"><div class="card-h"><div><h2>' + aktif.t + '</h2><p>' + aktif.sub + '</p></div></div>' + aktif.isi + '</section>' +
    '</div>' +
    /* naskah lengkap untuk cetak/PDF & Word (tidak tampil di layar) */
    '<div class="lk-cetak" id="lkCetak"><h1>' + esc(judul) + '</h1><p class="note">' + dasar.replace(/^<p class="note">|<\/p>$/g, '') + '</p>' +
      '<table class="lk-ctab"><tbody><tr><th>Pagu awal</th><td class="n">Rp ' + rp(T.p0) + '</td><th>Blokir berlaku</th><td class="n">' + (T.bl ? 'Rp ' + rp(T.bl) : '–') + '</td><th>Serapan</th><td class="n">' + fpc0(serap) + '</td></tr>' +
      '<tr><th>Pagu akhir</th><td class="n">Rp ' + rp(T.p1) + ' (' + fpc(pc(T.p1 - T.p0, T.p0)) + ')</td><th>Realisasi</th><td class="n">Rp ' + rp(T.sd) + '</td><th>Kegiatan direvisi</th><td class="n">' + T.ber + ' / ' + T.keg + '</td></tr></tbody></table>' +
      BAG.map(function(b){ return '<div class="lk-cbag"><h2>' + b.t + '</h2><p class="note">' + b.sub + '</p>' + b.isi + '</div>'; }).join('') + '</div>' +
  '</div>';
}
/* baris Jumlah seluruh fakultas (hanya saat "Semua fakultas") */
function jumlahUnit(us){
  var j = { unit: 'Jumlah', jumlah: true, p0: 0, p1: 0, blokir: 0, sd: 0, fa0: 0, kegiatan: 0, berubah: 0 };
  us.forEach(function(u){ j.p0 += u.p0; j.p1 += u.p1; j.blokir += u.blokir; j.sd += u.sd; j.fa0 += u.fa0; j.kegiatan += u.kegiatan; j.berubah += u.berubah; });
  j.d = j.p1 - j.p0; j.dp = pc(j.d, j.p0); j.serap = pc(j.sd, j.p1 - j.blokir); j.dfa = j.fa0 ? pc((j.p1 - j.blokir) - j.fa0, j.fa0) : null;
  return j;
}
function ubin(l, v, k, lebar){ return '<div class="lk-ubin' + (lebar ? ' lebar' : '') + '"><span class="lk-ul">' + l + '</span><b class="lk-uv">' + v + '</b><span class="lk-uk">' + k + '</span></div>'; }
function ikat(){
  var u = $('lkUnit'); if (!u) return;
  u.onchange = function(){ K.unit = this.value; refresh(); };
  var a = $('lkRev'), b = $('lkSerap');
  a.onchange = function(){ var v = +this.value; if (v >= 5 && v <= 100){ K.ambRev = v; refresh(); } };
  b.onchange = function(){ var v = +this.value; if (v >= 5 && v <= 100){ K.ambSerap = v; refresh(); } };
  [].forEach.call(document.querySelectorAll('[data-lkikh]'), function(b){ b.onclick = function(){ K.ikh = this.getAttribute('data-lkikh'); refresh(); }; });
  [].forEach.call(document.querySelectorAll('[data-lkbuka]'), function(b){ b.onclick = function(){ var k = this.getAttribute('data-lkbuka'); if (K.buka[k]) delete K.buka[k]; else K.buka[k] = true; refresh(); }; });
  [].forEach.call(document.querySelectorAll('[data-lkbag]'), function(b){ b.onclick = function(){ K.bag = this.getAttribute('data-lkbag'); refresh(); var el = $('lkSemua'); if (el && innerWidth < 900) { var n = document.querySelector('.lk-isi'); if (n) n.scrollIntoView({ block: 'start', behavior: 'smooth' }); } }; });
  $('lkPdf').onclick = function(){ toast('Laporan lengkap (semua bagian) akan dicetak. Pada jendela cetak, pilih tujuan "Simpan sebagai PDF".', 'info', 'Cetak / PDF', function(){ setTimeout(function(){ printCard('lkCetak'); }, 250); }); };
  $('lkWord').onclick = unduhWord;
}
/* dokumen Word (HTML yang dibuka Word) berisi seluruh isi laporan tanpa tombol */
function unduhWord(){
  var el = $('lkCetak'); if (!el) return;
  var c = el.cloneNode(true);
  var h1 = c.querySelector('h1'); if (h1) h1.remove();
  [].forEach.call(c.querySelectorAll('.noprint,button,select,input,svg'), function(x){ x.remove(); });
  [].forEach.call(c.querySelectorAll('details'), function(x){ x.setAttribute('open', ''); });
  var html = '<html><head><meta charset="utf-8"><title>Laporan Kinerja Anggaran</title><style>body{font-family:Arial,sans-serif;font-size:10.5pt} table{border-collapse:collapse;width:100%;margin:6pt 0} th,td{border:1px solid #999;padding:3pt 5pt;vertical-align:top} th{background:#285ea6;color:#fff} td.n,th.n{text-align:right} h2{font-size:13pt;margin:12pt 0 4pt} h3{font-size:11pt} .note{color:#555;font-size:9pt}</style></head><body>' +
    '<h1 style="font-size:15pt">Laporan Kinerja Anggaran ' + esc(K.unit || 'Fakultas') + ' TA ' + K.ta + '</h1><p class="note">Disusun dari LANTERA · ' + esc(new Date().toLocaleDateString('id-ID', { dateStyle: 'long' })) + '</p>' + c.innerHTML + '</body></html>';
  var blob = new Blob(['\ufeff', html], { type: 'application/msword' }), a = document.createElement('a');
  a.href = URL.createObjectURL(blob); a.download = 'Laporan_Kinerja_Anggaran_TA' + K.ta + (K.unit ? '_' + K.unit.replace(/\W+/g, '') : '') + '.doc';
  document.body.appendChild(a); a.click(); setTimeout(function(){ URL.revokeObjectURL(a.href); a.remove(); }, 500);
  toast('Laporan Word diunduh. Grafik tidak ikut — tempel dari halaman bila perlu.', 'ok', 'Unduh Word');
}

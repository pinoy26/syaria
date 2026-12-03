/* js/pages/fitur.js — Admin → Kelola Fitur & Akses (khusus Super admin)
   Per modul: peran yang boleh melihat, peran yang melihatnya dalam keadaan dikunci, dan catatan kunci.
   Disimpan di tabel modul_akses; tanpa baris = aturan bawaan (lihatBawaan/kunciBawaan di nav.js). */
import { $, esc, toast, errMsg } from '../utils.js?v=202612031220';
import { BOOT } from '../state.js?v=202612031220';
import { card } from '../ui-components.js?v=202612031220';
import { SB } from '../api.js?v=202612031220';
import { PAGES, PERAN_MODUL, MODUL_TETAP, lihatBawaan, kunciBawaan, aturanModul, refresh, renderNav } from '../nav.js?v=202612031220';

var F = { draf: null, kotor: false, simpan: false };
var HAK_NAMA = { unggah: 'Kelola Data', berita: 'Berita', periksa: 'Periksa', setujui: 'Setujui', sakti: 'SAKTI', periode: 'Periode', usulan: 'Usulan' };

/* isian awal: pengaturan tersimpan, atau aturan bawaan aplikasi */
function siapkan(){
  F.draf = {};
  PAGES.forEach(function(p){
    if (MODUL_TETAP.indexOf(p.id) >= 0) return;
    var a = aturanModul(p.id);
    F.draf[p.id] = {
      peran: a ? (a.peran || []).slice() : PERAN_MODUL.filter(function(x){ return lihatBawaan(p, x[0]); }).map(function(x){ return x[0]; }),
      kunci: a ? (a.kunci || []).slice() : PERAN_MODUL.filter(function(x){ return lihatBawaan(p, x[0]) && kunciBawaan(p, x[0]); }).map(function(x){ return x[0]; }),
      catatan: a ? a.catatan || '' : (PERAN_MODUL.some(function(x){ return lihatBawaan(p, x[0]) && kunciBawaan(p, x[0]); }) ? 'Fitur ini sedang dalam pengembangan.' : ''),
      tersimpan: !!a
    };
  });
}

export function renderKelolaFitur(){
  if (!F.draf) siapkan();
  var grup = [], gm = {};
  PAGES.forEach(function(p){ if (MODUL_TETAP.indexOf(p.id) >= 0) return; if (!gm[p.g]){ gm[p.g] = []; grup.push(p.g); } gm[p.g].push(p); });
  var kepala = '<tr><th rowspan="2">Modul</th><th colspan="' + PERAN_MODUL.length + '" class="ft-grp">Boleh melihat</th><th colspan="' + PERAN_MODUL.length + '" class="ft-grp ft-kunci">🔒 Dikunci untuk</th><th rowspan="2">Catatan kunci</th></tr><tr>' +
    PERAN_MODUL.map(function(x){ return '<th class="ft-c">' + esc(x[1]) + '</th>'; }).join('') + PERAN_MODUL.map(function(x){ return '<th class="ft-c ft-kunci">' + esc(x[1]) + '</th>'; }).join('') + '</tr>';
  var isi = grup.map(function(g){
    return '<tr class="ft-g"><td colspan="' + (PERAN_MODUL.length * 2 + 2) + '">' + esc(g) + '</td></tr>' + gm[g].map(function(p){
      var d = F.draf[p.id], adaKunci = d.kunci.some(function(r){ return d.peran.indexOf(r) >= 0; });
      return '<tr class="' + (adaKunci ? 'ft-terkunci' : '') + '"><td><b>' + esc(p.t) + '</b>' + (p.hak ? '<br><span class="note">perlu hak ' + esc(p.hak.map(function(h){ return HAK_NAMA[h] || h; }).join(' / ')) + '</span>' : '') + '</td>' +
        PERAN_MODUL.map(function(x){ return '<td class="ft-c"><input type="checkbox" data-ft-lihat="' + p.id + '|' + x[0] + '"' + (d.peran.indexOf(x[0]) >= 0 ? ' checked' : '') + ' aria-label="' + esc(p.t + ': ' + x[1] + ' boleh melihat') + '"></td>'; }).join('') +
        PERAN_MODUL.map(function(x){ var bisa = d.peran.indexOf(x[0]) >= 0;
          return '<td class="ft-c ft-kunci"><input type="checkbox" data-ft-kunci="' + p.id + '|' + x[0] + '"' + (bisa && d.kunci.indexOf(x[0]) >= 0 ? ' checked' : '') + (bisa ? '' : ' disabled title="Peran ini tidak melihat modul"') + ' aria-label="' + esc(p.t + ': dikunci untuk ' + x[1]) + '"></td>'; }).join('') +
        '<td><input type="text" class="ft-cat" data-ft-cat="' + p.id + '" maxlength="500" value="' + esc(d.catatan) + '" placeholder="' + (adaKunci ? 'Fitur ini sedang dalam pengembangan.' : 'Diisi saat dikunci') + '"' + (adaKunci ? '' : ' disabled') + '></td></tr>';
    }).join('');
  }).join('');
  var tabel = '<div class="tbl ft-tbl"><table><thead>' + kepala + '</thead><tbody>' + isi + '</tbody></table></div>';
  var ket = '<p class="note"><b>Boleh melihat</b>: menu tampil untuk peran itu (hak tindakan seperti Kelola Data atau Berita tetap mengikuti centang di Kelola Pengguna). ' +
    '<b>Dikunci</b>: menu tetap tampil dengan 🔒, isinya diganti catatan kunci; perubahan data pada modul itu juga ditolak database. ' +
    'Super admin selalu dapat membuka semua modul. Ringkasan, Kelola Pengguna, dan Kelola Fitur &amp; Akses tidak dapat dikunci.</p>';
  var tombol = '<div class="tools ft-tools"><button class="btn" type="button" data-ft-batal' + (F.kotor ? '' : ' disabled') + '>Batalkan perubahan</button>' +
    '<button class="btn primary" type="button" data-ft-simpan' + (F.kotor && !F.simpan ? '' : ' disabled') + '>' + (F.simpan ? 'Menyimpan…' : 'Simpan pengaturan') + '</button></div>';
  setTimeout(ikat, 0);
  return '<div class="page-sec grid">' + card('ft', 'Kelola Fitur & Akses', 'Atur modul yang dapat dilihat setiap peran, dan kunci modul dengan catatan untuk peran tertentu.', ket + tabel + tombol, '') + '</div>';
}

function tandaiKotor(){ if (!F.kotor){ F.kotor = true; var b = document.querySelector('[data-ft-simpan]'), c = document.querySelector('[data-ft-batal]'); if (b) b.disabled = false; if (c) c.disabled = false; } }
function ikat(){
  var pg = $('page'); if (!pg || !pg.querySelector('.ft-tbl')) return;
  [].forEach.call(pg.querySelectorAll('[data-ft-lihat]'), function(el){ el.onchange = function(){
    var k = el.getAttribute('data-ft-lihat').split('|'), d = F.draf[k[0]];
    d.peran = d.peran.filter(function(r){ return r !== k[1]; }); if (el.checked) d.peran.push(k[1]); else d.kunci = d.kunci.filter(function(r){ return r !== k[1]; });
    F.kotor = true; var y = window.scrollY; refresh(); window.scrollTo(0, y);
  }; });
  [].forEach.call(pg.querySelectorAll('[data-ft-kunci]'), function(el){ el.onchange = function(){
    var k = el.getAttribute('data-ft-kunci').split('|'), d = F.draf[k[0]];
    d.kunci = d.kunci.filter(function(r){ return r !== k[1]; }); if (el.checked) d.kunci.push(k[1]);
    F.kotor = true; var y = window.scrollY; refresh(); window.scrollTo(0, y);
  }; });
  [].forEach.call(pg.querySelectorAll('[data-ft-cat]'), function(el){ el.oninput = function(){ F.draf[el.getAttribute('data-ft-cat')].catatan = el.value; tandaiKotor(); }; });
  var batal = pg.querySelector('[data-ft-batal]'); if (batal) batal.onclick = function(){ F.draf = null; F.kotor = false; refresh(); };
  var simpan = pg.querySelector('[data-ft-simpan]'); if (simpan) simpan.onclick = function(){
    var rows = PAGES.filter(function(p){ return F.draf[p.id]; }).map(function(p){ var d = F.draf[p.id];
      return { modul: p.id, nama: p.t, peran: d.peran, kunci: d.kunci.filter(function(r){ return d.peran.indexOf(r) >= 0; }), catatan: d.catatan }; });
    F.simpan = true; refresh();
    SB.simpanModulAkses(rows).then(function(){ return SB.modulAkses(); }).then(function(l){
      var m = {}; l.forEach(function(x){ m[x.modul] = x; }); BOOT.modul = m;
      F.simpan = false; F.kotor = false; F.draf = null; renderNav(); refresh();
      toast('Pengaturan fitur & akses disimpan. Berlaku untuk pengguna lain saat mereka memuat ulang halaman.', 'ok', 'Fitur & akses');
    }).catch(function(e){
      F.simpan = false; refresh();
      var pesan = errMsg(e); if (/modul_akses|simpan_modul_akses/.test(pesan)) pesan = 'Tabel pengaturan belum tersedia di database: migrasi Kelola Fitur & Akses belum dijalankan.';
      toast(pesan, 'err', 'Belum tersimpan');
    });
  };
}

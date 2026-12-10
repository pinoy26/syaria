/* js/pages/fitur.js — Admin → Kelola Fitur & Akses (khusus Super admin)
   Satu kotak centang per peran: dicentang = modul dapat diakses, tidak dicentang = tidak dapat diakses.
   Catatan per modul: bila diisi, peran yang tidak dicentang tetap melihat menunya dengan 🔒 dan catatan ini;
   bila kosong, menu disembunyikan. Disimpan di tabel modul_akses sebagai peran (melihat menu) & kunci
   (melihat dalam keadaan dikunci); tanpa baris = aturan bawaan (lihatBawaan/kunciBawaan di nav.js). */
import { $, esc, toast, errMsg } from '../utils.js?v=202612100858';
import { BOOT } from '../state.js?v=202612100858';
import { card } from '../ui-components.js?v=202612100858';
import { SB } from '../api.js?v=202612100858';
import { PAGES, PERAN_MODUL, MODUL_TETAP, lihatBawaan, kunciBawaan, aturanModul, refresh, renderNav } from '../nav.js?v=202612100858';

var F = { draf: null, kotor: false, simpan: false };
var HAK_NAMA = { unggah: 'Kelola Data', berita: 'Berita', periksa: 'Periksa', setujui: 'Setujui', sakti: 'SAKTI', periode: 'Periode', usulan: 'Usulan' };

/* isian awal: akses = peran yang melihat modul tanpa kunci (pengaturan tersimpan atau aturan bawaan) */
function siapkan(){
  F.draf = {};
  PAGES.forEach(function(p){
    if (MODUL_TETAP.indexOf(p.id) >= 0) return;
    var a = aturanModul(p.id), akses, kunciAda;
    if (a){
      akses = (a.peran || []).filter(function(r){ return (a.kunci || []).indexOf(r) < 0; });
      kunciAda = (a.kunci || []).length > 0;
    } else {
      akses = PERAN_MODUL.filter(function(x){ return lihatBawaan(p, x[0]) && !kunciBawaan(p, x[0]); }).map(function(x){ return x[0]; });
      kunciAda = PERAN_MODUL.some(function(x){ return lihatBawaan(p, x[0]) && kunciBawaan(p, x[0]); });
    }
    F.draf[p.id] = { akses: akses, catatan: a ? (kunciAda ? a.catatan || '' : '') : (kunciAda ? 'Fitur ini sedang dalam pengembangan.' : '') };
  });
}
/* bentuk simpanan: dengan catatan → peran tanpa akses melihat menu terkunci; tanpa catatan → menu disembunyikan */
function barisSimpan(p){
  var d = F.draf[p.id], cat = d.catatan.trim(), tanpa = PERAN_MODUL.map(function(x){ return x[0]; }).filter(function(r){ return d.akses.indexOf(r) < 0; });
  return { modul: p.id, nama: p.t, peran: cat ? d.akses.concat(tanpa) : d.akses.slice(), kunci: cat ? tanpa : [], catatan: cat };
}

export function renderKelolaFitur(){
  if (!F.draf) siapkan();
  var grup = [], gm = {};
  PAGES.forEach(function(p){ if (MODUL_TETAP.indexOf(p.id) >= 0) return; if (!gm[p.g]){ gm[p.g] = []; grup.push(p.g); } gm[p.g].push(p); });
  var kepala = '<tr><th>Modul</th>' + PERAN_MODUL.map(function(x){ return '<th class="ft-c">' + esc(x[1]) + '</th>'; }).join('') +
    '<th>Catatan untuk peran yang tidak dicentang <span class="note">(kosong = menu disembunyikan)</span></th></tr>';
  var isi = grup.map(function(g){
    return '<tr class="ft-g"><td colspan="' + (PERAN_MODUL.length + 2) + '">' + esc(g) + '</td></tr>' + gm[g].map(function(p){
      var d = F.draf[p.id], tutup = PERAN_MODUL.length - d.akses.length;
      return '<tr class="' + (tutup ? 'ft-terkunci' : '') + '"><td><b>' + esc(p.t) + '</b>' + (p.hak ? '<br><span class="note">perlu hak ' + esc(p.hak.map(function(h){ return HAK_NAMA[h] || h; }).join(' / ')) + '</span>' : '') + '</td>' +
        PERAN_MODUL.map(function(x){ return '<td class="ft-c"><input type="checkbox" data-ft-akses="' + p.id + '|' + x[0] + '"' + (d.akses.indexOf(x[0]) >= 0 ? ' checked' : '') + ' aria-label="' + esc(p.t + ': akses ' + x[1]) + '"></td>'; }).join('') +
        '<td><input type="text" class="ft-cat" data-ft-cat="' + p.id + '" maxlength="500" value="' + esc(d.catatan) + '" placeholder="' + (tutup ? 'mis. Fitur ini sedang dalam pengembangan.' : 'Semua peran dapat mengakses') + '"' + (tutup ? '' : ' disabled') + '></td></tr>';
    }).join('');
  }).join('');
  var tabel = '<div class="tbl ft-tbl"><table><thead>' + kepala + '</thead><tbody>' + isi + '</tbody></table></div>';
  var ket = '<p class="note"><b>Dicentang</b> = peran itu dapat mengakses modul. <b>Tidak dicentang</b> = tidak dapat mengakses: bila catatan diisi, menunya tetap tampil dengan 🔒 dan catatan itu; bila catatan kosong, menunya disembunyikan. ' +
    'Perubahan data pada modul yang tidak dapat diakses juga ditolak database. Hak tindakan (mis. Kelola Data, Berita) tetap mengikuti centang di Kelola Pengguna. ' +
    'Super admin selalu dapat membuka semua modul; Ringkasan, Kelola Pengguna, dan Kelola Fitur &amp; Akses tidak dapat dikunci.</p>';
  var tombol = '<div class="tools ft-tools"><button class="btn" type="button" data-ft-batal' + (F.kotor ? '' : ' disabled') + '>Batalkan perubahan</button>' +
    '<button class="btn primary" type="button" data-ft-simpan' + ((F.kotor || (BOOT.modulTahun != null && BOOT.modulTahun !== BOOT.ta)) && !F.simpan ? '' : ' disabled') + '>' + (F.simpan ? 'Menyimpan…' : 'Simpan pengaturan') + '</button></div>';
  setTimeout(ikat, 0);
  var warisan = BOOT.modulTahun != null && BOOT.modulTahun !== BOOT.ta;
  var infoTA = '<div class="status-box ' + (warisan ? 'us-telaah' : 's-ok') + '" style="margin-bottom:10px"><div>Pengaturan ini berlaku untuk <b>TA ' + BOOT.ta + '</b> saja; TA lain tidak berubah.' +
    (warisan ? ' TA ' + BOOT.ta + ' belum punya pengaturan sendiri — sementara memakai pengaturan TA ' + BOOT.modulTahun + '. Klik Simpan untuk menjadikannya pengaturan TA ' + BOOT.ta + '.' : '') + '</div></div>';
  return '<div class="page-sec grid">' + card('ft', 'Kelola Fitur & Akses TA ' + BOOT.ta, 'Centang peran yang dapat mengakses setiap modul pada tahun anggaran ini.', infoTA + ket + tabel + tombol, '') +
    card('ftTa', 'Tutup buku TA ' + BOOT.ta, 'Mulai 1 Januari pukul 00.00 WIT, TA sebelumnya otomatis ditutup. TA lain diatur lewat sesi tahun itu (Ganti tahun anggaran).', kartuTA(), '') + '</div>';
}

/* ---------- tutup buku TA: status per tahun & buka sementara (khusus Super admin) ---------- */
function hariWIT(){ return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Jayapura' }).format(new Date()); }
function waktuWIT(t){ return new Date(t).toLocaleString('id-ID', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Jayapura' }) + ' WIT'; }
function kartuTA(){
  var kini = hariWIT(), th = [BOOT.ta];   /* hanya TA sesi; TA lain diatur lewat sesi tahun itu */
  var baris = th.map(function(y){
    var lewat = kini > y + '-12-31', b = (BOOT.taBuka || []).filter(function(x){ return x.tahun === y; })[0];
    var st = !lewat ? '<span class="pill st-good"><i></i>Berjalan</span><br><span class="note">ditutup otomatis 1 Jan ' + (y + 1) + ' 00.00 WIT</span>'
      : b ? '<span class="pill st-warn"><i></i>Dibuka sementara</span><br><span class="note">sampai ' + esc(waktuWIT(b.sampai)) + ' · ' + esc(b.alasan) + ' · ' + esc(b.oleh) + '</span>'
      : '<span class="pill st-crit"><i></i>Ditutup</span><br><span class="note">hanya dapat dilihat</span>';
    var aksi = !lewat ? '' : b ? '<button class="btn" type="button" data-ta-tutup="' + y + '">Tutup kembali sekarang</button>'
      : '<div class="ta-buka-f"><label class="f">Buka sampai<input type="date" data-ta-sampai="' + y + '" min="' + kini + '"></label>' +
        '<label class="f">Alasan<input type="text" data-ta-alasan="' + y + '" maxlength="300" placeholder="mis. revisi DIPA disahkan 30 Des, input SAKTI terlambat"></label>' +
        '<button class="btn" type="button" data-ta-buka="' + y + '">Buka sementara</button></div>';
    return '<tr><td><b>TA ' + y + '</b></td><td>' + st + '</td><td>' + aksi + '</td></tr>';
  }).join('');
  return '<p class="note">TA yang sudah ditutup hanya dapat dilihat oleh semua peran: usulan revisi, Belanja Redesain, disposisi, periode revisi/DIPA Usulan, dan ambil alih tidak dapat dibuat atau diubah (dijaga database). ' +
    'Unggah/hapus data realisasi dan RKK TA itu tetap dapat dilakukan Super admin. Buka sementara paling lama 90 hari; setelah tanggalnya lewat, TA otomatis tertutup lagi.</p>' +
    '<div class="tbl"><table><thead><tr><th>Tahun</th><th>Status</th><th>Tindakan</th></tr></thead><tbody>' + baris + '</tbody></table></div>';
}
function ikatTA(pg){
  [].forEach.call(pg.querySelectorAll('[data-ta-buka]'), function(el){ el.onclick = function(){
    var y = el.getAttribute('data-ta-buka'), tg = pg.querySelector('[data-ta-sampai="' + y + '"]').value, al = pg.querySelector('[data-ta-alasan="' + y + '"]').value.trim();
    if (!tg){ toast('Isi tanggal batas buka sementara.', 'err', 'TA ' + y); return; }
    if (!al){ toast('Isi alasan membuka TA ' + y + '.', 'err', 'TA ' + y); return; }
    el.disabled = true;
    SB.aturBukaTA(y, new Date(tg + 'T23:59:59+09:00').toISOString(), al).then(function(){
      toast('TA ' + y + ' dibuka sementara sampai ' + tg + ' 23.59 WIT. Halaman dimuat ulang.', 'ok', 'Tutup buku');
      setTimeout(function(){ location.reload(); }, 900);
    }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Belum dibuka'); });
  }; });
  [].forEach.call(pg.querySelectorAll('[data-ta-tutup]'), function(el){ el.onclick = function(){
    var y = el.getAttribute('data-ta-tutup'); el.disabled = true;
    SB.aturBukaTA(y, null, '').then(function(){
      toast('TA ' + y + ' ditutup kembali. Halaman dimuat ulang.', 'ok', 'Tutup buku');
      setTimeout(function(){ location.reload(); }, 900);
    }).catch(function(e){ el.disabled = false; toast(errMsg(e), 'err', 'Gagal menutup'); });
  }; });
}
function tandaiKotor(){ if (!F.kotor){ F.kotor = true; var b = document.querySelector('[data-ft-simpan]'), c = document.querySelector('[data-ft-batal]'); if (b) b.disabled = false; if (c) c.disabled = false; } }
function ikat(){
  var pg = $('page'); if (!pg || !pg.querySelector('.ft-tbl')) return;
  ikatTA(pg);
  [].forEach.call(pg.querySelectorAll('[data-ft-akses]'), function(el){ el.onchange = function(){
    var k = el.getAttribute('data-ft-akses').split('|'), d = F.draf[k[0]];
    d.akses = d.akses.filter(function(r){ return r !== k[1]; }); if (el.checked) d.akses.push(k[1]);
    if (d.akses.length === PERAN_MODUL.length) d.catatan = '';
    F.kotor = true; var y = window.scrollY; refresh(); window.scrollTo(0, y);
  }; });
  [].forEach.call(pg.querySelectorAll('[data-ft-cat]'), function(el){ el.oninput = function(){ F.draf[el.getAttribute('data-ft-cat')].catatan = el.value; tandaiKotor(); }; });
  var batal = pg.querySelector('[data-ft-batal]'); if (batal) batal.onclick = function(){ F.draf = null; F.kotor = false; refresh(); };
  var simpan = pg.querySelector('[data-ft-simpan]'); if (simpan) simpan.onclick = function(){
    var rows = PAGES.filter(function(p){ return F.draf[p.id]; }).map(barisSimpan);
    F.simpan = true; refresh();
    SB.simpanModulAkses(rows).then(function(){ return SB.modulAkses(); }).then(function(l){
      var m = {}; l.forEach(function(x){ m[x.modul] = x; }); BOOT.modul = m;
      F.simpan = false; F.kotor = false; F.draf = null; renderNav(); refresh();
      toast('Pengaturan fitur & akses TA ' + BOOT.ta + ' disimpan. Berlaku untuk pengguna lain (sesi TA ' + BOOT.ta + ') saat mereka memuat ulang halaman.', 'ok', 'Fitur & akses');
    }).catch(function(e){ F.simpan = false; refresh(); toast(errMsg(e), 'err', 'Belum tersimpan'); });
  };
}

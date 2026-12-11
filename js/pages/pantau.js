/* js/pages/pantau.js — Pemeriksaan Revisi (Admin): progres usulan revisi semua fakultas/unit dan antrean tindakan.
   Hanya menyusun HTML; data, tab, dan tombol (data-us-buka, data-pt-*) diatur js/pages/usulan.js. */
import { esc, rp } from '../utils.js?v=202612110300';
import { TAHAP_DISPO, labelStatus, namaTahap, taTutup, BOOT } from '../state.js?v=202612110300';

var LANGKAH = ['Draf', 'Disposisi', 'Ketua Tim', 'Pemeriksaan', 'Disetujui', 'SAKTI'];
var NAMA_ST = { draf: 'Draf (belum dikirim)', dikembalikan: 'Dikembalikan ke fakultas', disetujui: 'Disetujui Admin Utama', diinput_sakti: 'Diinput SAKTI', selesai: 'Selesai', ditolak: 'Ditolak' };

/* posisi usulan pada jalur langkah (−1 = belum membuat usulan) */
export function langkahKe(u){
  if (!u) return -1;
  if (u.status === 'draf' || u.status === 'dikembalikan') return 0;
  if (u.status === 'diajukan'){ var t = u.tahap || 'PERIKSA'; return TAHAP_DISPO.indexOf(t) >= 0 ? (t === 'KATIM' ? 2 : 1) : 3; }
  if (u.status === 'disetujui') return 4;
  if (u.status === 'diinput_sakti' || u.status === 'selesai') return 5;
  return 0;
}
export function teksStatus(u){ return !u ? 'Belum membuat usulan' : (labelStatus(u) || NAMA_ST[u.status] || u.status); }
function hari(t){ if (!t) return null; return Math.max(0, Math.floor((Date.now() - Date.parse(t)) / 864e5)); }
function lama(t){ var h = hari(t); return h == null ? '—' : h === 0 ? 'hari ini' : h + ' hari'; }
function tglJam(t){ return t ? new Date(t).toLocaleString('id-ID', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) : '—'; }

function jalur(u){
  var k = langkahKe(u), merah = u && u.status === 'dikembalikan';
  return '<ol class="pt-step" aria-label="Tahap: ' + esc(teksStatus(u)) + '">' + LANGKAH.map(function(n, i){
    var c = i < k ? 'ok' : i === k ? (merah ? 'err' : (u && (u.status === 'selesai' || (i === 5 && u.status === 'diinput_sakti')) ? 'ok' : 'now')) : '';
    return '<li class="' + c + '" title="' + esc(n) + '"><i></i><span>' + esc(n) + '</span></li>'; }).join('') + '</ol>';
}
function penanda(u){
  if (!u || !u.hasil_periksa) return '';
  var h = u.hasil_periksa, b = (h.dibatasi || []).length, o = [];
  if ((h.tolak || []).length && (u.status === 'draf' || u.status === 'dikembalikan')) o.push('<span class="pill st-crit ag-bl"><i></i>Tidak valid</span>');
  if (b) o.push(u.izin_dibatasi ? '<span class="pill st-good ag-bl"><i></i>Dibatasi · diizinkan</span>' : '<span class="pill st-warn ag-bl"><i></i>Dibatasi · perlu izin</span>');
  return o.join(' ');
}

/* kotak periode aktif di kepala dasbor */
function kepalaPeriode(per){
  if (!per) return '';
  if (per.buka) return '<div class="pt-per buka"><b>' + esc(per.nama) + '</b><span>sampai ' + esc(tglJam(per.sampai)) + '</span><span class="pt-sisa">' + (per.sisa <= 0 ? 'berakhir hari ini' : 'sisa ' + per.sisa + ' hari') + '</span></div>';
  return '<div class="pt-per"><b>Periode revisi ditutup</b><span>' + (per.tutup ? esc(per.ket) : per.next ? 'berikutnya: ' + esc(per.next) : 'fakultas belum dapat mengirim usulan baru') + '</span></div>';
}

/* d = { units:[{k,nama,kat,unit}], usulan:{k:u}, per, antre:n } */
export function htmlProgres(d, saring){
  var rows = d.units.map(function(x){ return { x: x, u: d.usulan[x.k] || null }; });
  var hit = { belum: 0, draf: 0, dispo: 0, periksa: 0, setuju: 0, kembali: 0, sakti: 0 };
  rows.forEach(function(r){ var u = r.u, k = langkahKe(u);
    if (!u) hit.belum++; else if (u.status === 'dikembalikan') hit.kembali++; else if (k === 0) hit.draf++; else if (k <= 2) hit.dispo++; else if (k === 3) hit.periksa++; else if (k === 4) hit.setuju++; else hit.sakti++; });
  var n = rows.length, selesai = hit.setuju + hit.sakti, pct = n ? Math.round(selesai / n * 100) : 0;
  var CH = [['', 'Semua', n], ['belum', 'Belum mulai', hit.belum], ['draf', 'Draf', hit.draf], ['kembali', 'Dikembalikan', hit.kembali], ['dispo', 'Disposisi', hit.dispo], ['periksa', 'Pemeriksaan', hit.periksa], ['setuju', 'Disetujui', hit.setuju], ['sakti', 'SAKTI', hit.sakti]];
  var cocok = function(r){ var u = r.u, k = langkahKe(u);
    switch (saring){ case 'belum': return !u; case 'draf': return !!u && k === 0 && u.status !== 'dikembalikan'; case 'kembali': return !!u && u.status === 'dikembalikan';
      case 'dispo': return k === 1 || k === 2; case 'periksa': return k === 3; case 'setuju': return k === 4; case 'sakti': return k === 5; default: return true; } };
  var chip = '<div class="pt-chips" role="group" aria-label="Saring tahap">' + CH.map(function(c){
    return '<button type="button" data-pt-saring="' + c[0] + '" aria-pressed="' + ((saring || '') === c[0]) + '">' + esc(c[1]) + ' <b>' + c[2] + '</b></button>'; }).join('') + '</div>';
  var bar = '<div class="pt-bar"><div class="pt-bar-t"><span>Unit disetujui</span><b>' + selesai + ' dari ' + n + ' · ' + pct + '%</b></div><div class="pt-bar-g"><i style="width:' + pct + '%"></i></div></div>';
  var tutup = d.per && !d.per.buka;
  var isi = rows.filter(cocok).map(function(r){
    var u = r.u, k = langkahKe(u), peringat = '';
    if (k <= 0 && d.per){
      if (tutup) peringat = '<span class="pill st-crit ag-bl"><i></i>' + (u ? 'Belum dikirim · periode ditutup' : 'Belum mulai · periode ditutup') + '</span>';
      else if (d.per.sisa <= 2) peringat = '<span class="pill st-crit ag-bl"><i></i>' + (d.per.sisa <= 0 ? 'Batas hari ini' : d.per.sisa + ' hari lagi') + '</span>';
      else peringat = '<span class="pill st-warn ag-bl"><i></i>' + d.per.sisa + ' hari lagi</span>';
    }
    var sejak = u && u.status === 'diajukan' ? lama(u.tahap_sejak || u.diajukan_pada) : '—';
    return '<tr><td class="pk-judul"><b>' + esc(r.x.nama) + '</b>' + (u ? '<br><span class="note">' + esc(u.judul) + '</span>' : '') + '</td>' +
      '<td class="pk-jalur">' + jalur(u) + '</td><td class="pk-status" data-l="Status">' + esc(teksStatus(u)) + (u && u.no_revisi ? '<br><span class="note">No. ' + esc(u.no_revisi) + '</span>' : '') + '</td>' +
      '<td data-l="Dikirim">' + (u && u.diajukan_pada ? esc(tglJam(u.diajukan_pada)) : '—') + '</td><td data-l="Di tahap ini">' + esc(sejak) + '</td>' +
      '<td class="n" data-l="Pagu usulan">' + (u ? rp(u.pagu_usulan) : '—') + '</td><td class="pk-catatan">' + penanda(u) + peringat + '</td>' +
      '<td class="pk-aksi">' + (u ? '<button class="btn" type="button" data-us-buka="' + u.id + '">Buka</button>' : '') + '</td></tr>'; }).join('');
  var tabel = '<div class="tbl pt-tbl pt-kartu"><table><thead><tr><th>Unit</th><th>Tahap</th><th>Status</th><th>Dikirim</th><th>Di tahap ini</th><th class="n">Pagu usulan</th><th>Catatan</th><th></th></tr></thead><tbody>' +
    (isi || '<tr><td colspan="8"><div class="empty">Tidak ada unit pada saringan ini.</div></td></tr>') + '</tbody></table></div>';
  var gb = d.gab ? '<div class="pt-dipa"><div class="pt-dipa-t"><b>' + esc(d.gab.judul) + '</b> · ' + esc({ draf: 'disusun', dikembalikan: 'dibuka kembali', disetujui: 'dikunci', diinput_sakti: 'diinput SAKTI', selesai: 'selesai' }[d.gab.status] || d.gab.status) +
      '<br><span class="note">Buku besar revisi seluruh satker · selisih bagian non-fakultas ' + ((d.gab.pagu_usulan - d.gab.pagu_awal) ? 'Rp ' + rp(d.gab.pagu_usulan - d.gab.pagu_awal) : 'Rp 0') + '</span></div>' +
      '<button class="btn primary" type="button" data-us-buka="' + d.gab.id + '">Buka DIPA Usulan</button></div>'
    : '<div class="pt-dipa kosong"><div class="pt-dipa-t"><b>Belum ada DIPA Usulan</b><br><span class="note">DIPA Usulan terbentuk saat Admin Utama membuka periode revisi; fakultas baru dapat mengajukan setelahnya.</span></div>' + (d.sa ? '<button class="btn primary" type="button" data-pt-tab="atur">Buka periode revisi</button>' : '') + '</div>';
  return kepalaPeriode(d.per) + gb + '<div class="pt-kepala">' + bar + (d.antre ? '<button class="btn primary" type="button" data-pt-tab="antrean">Antrean saya · ' + d.antre + '</button>' : '') + '</div>' + chip + tabel;
}

/* antrean tindakan pengguna (urut paling lama menunggu) */
export function htmlAntrean(list, keterangan){
  if (!list.length) return '<div class="empty">Tidak ada usulan yang menunggu tindakan Anda.' + (keterangan ? '<br><span class="note">' + esc(keterangan) + '</span>' : '') + '</div>';
  return '<div class="tbl pt-tbl pt-kartu"><table><thead><tr><th>#</th><th>Unit</th><th>Usulan</th><th>Tahap</th><th>Sejak</th><th>Menunggu</th><th>Catatan</th><th></th></tr></thead><tbody>' +
    list.map(function(u, i){ var nm = u.unit || u.kategori || 'Seluruh satker';
      return '<tr><td class="pk-no">' + (i + 1) + '</td><td class="pk-judul"><b>' + esc(nm) + '</b></td><td class="pk-sub">' + esc(u.judul) + '<br><span class="note">Pagu usulan Rp ' + rp(u.pagu_usulan) + '</span></td>' +
        '<td data-l="Tahap">' + esc(namaTahap(u.tahap || 'PERIKSA')) + '</td><td data-l="Sejak">' + esc(tglJam(u.tahap_sejak || u.diajukan_pada)) + '</td><td data-l="Menunggu"><b>' + esc(lama(u.tahap_sejak || u.diajukan_pada)) + '</b></td>' +
        '<td class="pk-catatan">' + penanda(u) + '</td><td class="pk-aksi"><button class="btn primary" type="button" data-us-buka="' + u.id + '" data-antre>Periksa</button></td></tr>'; }).join('') + '</tbody></table></div>';
}

/* periode aktif: triwulan otomatis (1–7 Jan/Apr/Jul/Okt) atau periode khusus untuk semua unit */
var ROMAWI = ['I', 'II', 'III', 'IV'], BULAN = ['Januari', 'April', 'Juli', 'Oktober'];
export function periodeAktif(triwulan, daftar){
  if (taTutup()) return { buka: false, tutup: true, next: '' , ket: 'TA ' + BOOT.ta + ' sudah ditutup (tutup buku)' };
  var now = new Date(), m = now.getMonth(), y = now.getFullYear();
  var sisa = function(t){ return Math.ceil((Date.parse(t) - Date.now()) / 864e5) - 1; };
  if (triwulan && m % 3 === 0 && now.getDate() <= 7){
    var akhir = new Date(y, m, 7, 23, 59, 59);
    return { buka: true, nama: 'Revisi Triwulan ' + ROMAWI[m / 3] + ' TA ' + y + ' (1–7 ' + BULAN[m / 3] + ')', sampai: akhir.toISOString(), sisa: sisa(akhir.toISOString()) + 1 };
  }
  var b = (daftar || []).filter(function(p){ return !p.ditutup_pada && Date.now() >= Date.parse(p.mulai) && Date.now() < Date.parse(p.selesai) && p.semua; })
    .sort(function(a, c){ return a.selesai < c.selesai ? 1 : -1; })[0];
  if (b) return { buka: true, nama: b.nama + ' (periode khusus)', sampai: b.selesai, sisa: sisa(b.selesai) + 1 };
  var q = Math.floor(m / 3) + 1, ny = y; if (q > 3){ q = 0; ny = y + 1; }
  if (m % 3 === 0 && now.getDate() <= 7){ q = m / 3; ny = y; }
  return { buka: false, next: 'Revisi Triwulan ' + ROMAWI[q] + ', 1–7 ' + BULAN[q] + ' ' + ny };
}

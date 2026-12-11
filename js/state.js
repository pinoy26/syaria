/* js/state.js — state aplikasi, cakupan/filter pengguna, konstanta domain */

/* ================= konstanta ================= */
export var SRC = {RM:'Rupiah Murni', PNP:'PNBP'};
export var FAK_ORDER = ['FTIK','FEBI','FASYA','FUAD','Pascasarjana'];
export var FAK_FULL = {FTIK:'Fakultas Tarbiyah dan Ilmu Keguruan',FEBI:'Fakultas Ekonomi dan Bisnis Islam',FASYA:'Fakultas Syariah',FUAD:'Fakultas Ushuluddin, Adab dan Dakwah',Pascasarjana:'Pascasarjana'};
export var FLABEL = {prog:'Program',keg:'Kegiatan',kro:'KRO',ro:'RO',komp:'Komponen',sub:'Sub Komponen'};
export var CHAIN=['prog','keg','kro','ro','komp','sub'];
/* kode K/L.unit eselon I untuk kode program (seperti SAKTI: 025.04.DK) */
export var KODE_KL='025.04';
/* susunan kolom Kode ala SAKTI: kode menjorok per tingkat, uraian rata kiri */
export var KODE_IND={prog:4,keg:16,kro:16,ro:16,komp:44,sub:58,akun:30};

/* ================= state boot/data (diisi dari main.js) ================= */
/* konsol.html: halaman khusus Super admin untuk pengaturan sistem */
export var KONSOL=typeof window!=='undefined' && !!window.LANTERA_KONSOL;
export var BOOT=null, DB=null, ALL=[], D=null, WAKTU=0, AK={};
export function setBoot(b){ BOOT=b; }
/* Tahun Anggaran sesi (dipilih saat masuk, seperti SAKTI): semua menu hanya menampilkan data tahun ini */
var TA_KUNCI='lantera-ta';
export function taTersimpan(){ try{ return +localStorage.getItem(TA_KUNCI)||0; }catch(e){ return 0; } }
export function simpanTA(y){ try{ localStorage.setItem(TA_KUNCI,String(y)); }catch(e){} }
/* Tutup buku: TA yang sudah lewat 31 Desember (WIT) hanya dapat dilihat, kecuali dibuka sementara oleh Super admin */
export function taTutup(){ return !!(BOOT && BOOT.taTutup); }
/* tahun berjalan menurut WIT */
export function tahunKini(){ return +new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Jayapura', year: 'numeric' }).format(new Date()); }
/* urutan pilihan TA: tahun berjalan paling atas, lalu tahun berikutnya, lalu tahun-tahun lalu (terbaru dulu) */
export function urutTahun(l){
  var k = tahunKini();
  return l.slice().sort(function(a, b){ var ga = a === k ? 0 : a > k ? 1 : 2, gb = b === k ? 0 : b > k ? 1 : 2; return ga - gb || (ga === 1 ? a - b : b - a); });
}
export function taAktif(){ return (BOOT && BOOT.ta) || taTersimpan() || new Date().getFullYear(); }
export function setDB(d){ DB=d; }
export function setALL(a){ ALL=a; }
export function setD(d){ D=d; }
export function setWAKTU(w){ WAKTU=w; }
export function setAK(a){ AK=a; }

export function A2(k){ return AK[k]||('Akun '+k); }
export function A3(k){ return AK[k]||''; }
export function subName(r){ return D.sub[r.ro+'|'+r.sub]||''; }
export function status(p,w){ if(p>1.0001) return ['st-crit','Melebihi pagu']; var d=p-w; if(d>=-0.05) return ['st-good','Sesuai jadwal']; if(d>=-0.20) return ['st-warn','Perlu percepatan']; return ['st-crit','Tertinggal jauh']; }
export function pill(p){ var s=status(p,WAKTU); return '<span class="pill '+s[0]+'"><i></i>'+s[1]+'</span>'; }

/* ================= filter & cakupan pengguna ================= */
export var EMPTY_F = function(){ return {prog:'',keg:'',kro:'',ro:'',komp:'',sub:'',unit:'',sumber:'',a2:'',a3:'',noGaji:false}; };
export var S = { page:'ringkasan', open:{}, q:'', pg:0, f:EMPTY_F(), trend:{}, cmp:null, cmpKey:'', admin:null };
/* setiap kali sistem dibuka, mulai dari halaman utama (Ringkasan) — halaman terakhir tidak lagi diingat */
try { localStorage.removeItem('dasbor-v2'); } catch(e){}
export function persist(){}
export function sess(){ return BOOT.session; }
export function isAdmin(){ return sess().role==='ADMIN'||sess().role==='SUPERADMIN'||sess().role==='UTAMA'; }
/* pengelola pekerjaan anggaran: Admin Utama (dan Super admin selama masa peralihan) */
export function isPengelola(){ var r=sess().role; return r==='SUPERADMIN'||r==='UTAMA'; }
/* hak akses per pengguna (Super admin punya semua; Admin perencanaan/keuangan sesuai centang di Kelola Pengguna) */
export var HAK=[
  ['usulan','Membuat & mengedit usulan revisi'],
  ['satker','Usulan seluruh satker & lintas unit'],
  ['periksa','Memeriksa usulan fakultas (izin Super admin; sesuai cakupan unit)'],
  ['sakti','Mencatat No. Revisi SAKTI & menyelesaikan usulan'],
  ['periode','Mengatur periode revisi'],
  ['blokir','Mengatur blokir manual'],
  ['unggah','Kelola Data: unggah RKK/realisasi & pemetaan unit'],
  ['berita','Mengelola berita']
];
export var HAK_AWAL={PERENCANAAN:[],KATIM:[],ADMIN:[]};
export var NAMA_PERAN={SUPERADMIN:'Super admin',UTAMA:'Admin Utama',PERENCANAAN:'Admin perencanaan',KATIM:'Ketua Tim Perencanaan',ADMIN:'Admin keuangan',PIMPINAN:'Pimpinan',UNIT:'Admin fakultas/unit'};
/* peran staf yang haknya diatur per centang di Kelola Pengguna */
export function perenStaf(r){ return r==='PERENCANAAN'||r==='KATIM'||r==='ADMIN'; }
export function punya(h){ var s=sess(); return !!s && (s.role==='SUPERADMIN' || s.role==='UTAMA' || (perenStaf(s.role) && (s.hak||[]).indexOf(h)>=0)); }
export function punyaSalah(l){ return l.some(punya); }
/* unit yang boleh dibuatkan usulan revisi oleh pengguna ini (sama dengan fn_unit_usulan di database) */
export function bolehUnitUsulan(kat, unit){
  var s=sess(); if (!s) return false;
  if (s.role==='UNIT') return true;           /* data unit sudah dibatasi server */
  if (punya('satker')) return true;
  if (!punya('usulan')) return false;
  var c=s.cakUsulan||[]; if (!c.length) return true;
  return c.some(function(x){ return x.kat===kat && (!x.unit || x.unit===(unit||'')); });
}
/* ---------- alur usulan revisi fakultas: disposisi pimpinan → pemeriksaan → persetujuan Super admin ---------- */
export var JABATAN=[['REKTOR','Rektor'],['WAREK2','Wakil Rektor II'],['KARO','Kepala Biro'],['KATIM','Ketua Tim Perencanaan']];
export var TAHAP_DISPO=['REKTOR','WAREK2','KARO','KATIM'];
export function namaTahap(t){ var j=JABATAN.filter(function(x){ return x[0]===t; })[0]; return j?j[1]:t==='PERIKSA'?'Pemeriksaan':t==='VERIF'?'Persetujuan Admin Utama':(t||''); }
/* status tampil: usulan Diajukan dirinci menurut tahapnya */
export function labelStatus(u){
  if (u.status!=='diajukan') return null;
  var t=u.tahap||'PERIKSA';
  return TAHAP_DISPO.indexOf(t)>=0 ? 'Di meja '+namaTahap(t) : t==='VERIF' ? 'Terverifikasi · menunggu persetujuan' : 'Diperiksa';
}
/* cakupan pemeriksaan operator: tanpa cakupan = semua unit */
function cakupPeriksa(kat, unit){ var c=sess().cakUsulan||[]; return !c.length || c.some(function(x){ return x.kat===kat && (!x.unit || x.unit===(unit||'')); }); }
/* usulan yang menunggu tindakan pengguna ini */
export function perluTindakan(u){
  var s=sess(); if (!s || u.status!=='diajukan') return false;
  var t=u.tahap||'PERIKSA';
  if (TAHAP_DISPO.indexOf(t)>=0) return !!s.jabatan && s.jabatan===t;
  if (s.role==='SUPERADMIN'||s.role==='UTAMA') return true;
  return t==='PERIKSA' && punya('periksa') && cakupPeriksa(u.kategori, u.unit);
}
export function bolehVerifikasi(u){ return !taTutup() && u.status==='diajukan' && (u.tahap||'PERIKSA')==='PERIKSA' && !isPengelola() && punya('periksa') && cakupPeriksa(u.kategori, u.unit); }
/* antrean: yang paling lama menunggu di depan */
export function antreanSaya(list){ return (list||[]).filter(perluTindakan).sort(function(a,b){ return String(a.tahap_sejak||a.diajukan_pada||'') < String(b.tahap_sejak||b.diajukan_pada||'') ? -1 : 1; }); }
export function isSuperAdmin(){ return sess().role==='SUPERADMIN'; }
export function isUnitUser(){ return !sess().all; }
export function scopeLabel(s){ return s.unit || ('Seluruh '+s.kat); }
export function scoped(){ return ALL; } // data sudah disaring server sesuai hak akses
export function applyF(rows, upto){
  var f=S.f;
  return rows.filter(function(r){
    for (var i=0;i<CHAIN.length;i++){ if (upto!=null && i>=upto) break; var k=CHAIN[i]; if (f[k] && r[k]!==f[k]) return false; }
    if (f.unit){ var u=f.unit.split('|'); if (r.kat!==u[0]) return false; if (u[1] && r.unit!==u[1]) return false; }
    if (upto!=null) return true;
    if (f.sumber && r.sumber!==f.sumber) return false;
    if (f.a2 && r.a2!==f.a2) return false;
    if (f.a3 && r.a3!==f.a3) return false;
    if (f.noGaji && r.gaji) return false;
    return true;
  });
}
export function rows(){ return applyF(scoped()); }
export function unitCaption(){
  if (S.f.unit){ var u=S.f.unit.split('|'); return u[1]||('Semua '+u[0]); }
  if (isUnitUser()) return sess().scopes.map(scopeLabel).join(', ');
  return 'seluruh satker';
}
export function activeFilterCount(){
  var f=S.f, n=0;
  CHAIN.concat(['unit','sumber','a2','a3']).forEach(function(k){ if(f[k]) n++; });
  if (f.noGaji) n++;
  return n;
}
export function scopeText(){
  var f=S.f, parts=[unitCaption()];
  CHAIN.forEach(function(k){ if(f[k]) parts.push(FLABEL[k]+' '+f[k]); });
  if (f.sumber) parts.push(SRC[f.sumber]); if (f.a2) parts.push('Akun '+f.a2); if (f.a3) parts.push('Akun '+f.a3);
  if (f.noGaji) parts.push('tanpa gaji & operasional kantor');
  return parts.join(' · ');
}

/* js/main.js — titik masuk: memuat data, mengikat event top-level, boot aplikasi */
import { $, tgl, blnTahun, esc, errMsg, toast, yearFrac } from './utils.js?v=202612100902';
import { S, setDB, setD, setWAKTU, setALL, setBoot, setAK, BOOT, ALL, EMPTY_F, simpanTA, urutTahun, tahunKini } from './state.js?v=202612100902';
import { SB, SBC, sbInit, pasangTASesi } from './api.js?v=202612100902';
import { closeModal } from './ui-components.js?v=202612100902';
import { refresh, pulihkanDariAlamat, openSheet, closeSheet, sheetOpen, openFilterDrawer, closeFilterDrawer, filterDrawerOpen } from './nav.js?v=202612100902';
import { tampilMasuk } from './auth.js?v=202612100902';
import { bukaUbahSandi } from './akun.js?v=202612100902';
import { rkkUntuk, hitungBlokir, barisBlokir } from './blokir.js?v=202612100902';
import { muatBeritaDasbor, bukaBeritaDasbor, bukaDariUrl } from './berita.js?v=202612100902';
import { periksaAwal, pantauAktivitas, pesanKeluar } from './sesi.js?v=202612100902';

export function setData(d){
  setDB(d); setD(d.dims); setWAKTU(yearFrac(d.periode));
  setALL(d.items.map(function(a){
    var r={prog:a[0],keg:String(a[1]),kro:a[2],ro:a[3],komp:String(a[4]),sub:a[5],akun:String(a[6]),sumber:a[7],no:a[8],item:a[9],pagu:a[10],lock:a[11],lalu:a[12],ini:a[13],sd:a[14],sisa:a[15],kat:a[16],unit:a[17]};
    r.a2=r.akun.slice(0,2); r.a3=r.akun.slice(0,3); r.gaji=r.ro==='EBA.994'&&(r.komp==='001'||r.komp==='002');
    return r;
  }));
}
export function loadData(periode){
  $('page').innerHTML='<div class="loading">Memuat data posisi '+tgl(periode)+'…</div>';
  return Promise.all([SB.data(periode), rkkUntuk(periode)]).then(function(x){
    var d=x[0], rkk=x[1];
    setData(d);
    /* pagu blokir: RKK (pagu penuh) − FA Detail (pagu setelah blokir), sebagai baris "Pagu diblokir" */
    d.blokir=null;
    if (rkk && rkk.rows.length){
      var h=hitungBlokir(rkk.rows, ALL);
      d.blokir={ total:h.total, versi:rkk.versi, kelompok:Object.keys(h.kelompok).length };
      if (h.total>0) setALL(ALL.concat(barisBlokir(h)));
    }
    S.open={}; refresh();
  }).catch(function(e){ $('page').innerHTML='<div class="glass card">'+esc(errMsg(e))+'</div>'; });
}
/* pemilih Tahun Anggaran + Posisi data: daftar posisi hanya berisi tanggal di tahun anggaran terpilih,
   berlabel tanggal lengkap agar beberapa unggahan dalam satu bulan bisa dibedakan */
function tahunDari(p){ return String(p||'').slice(0,4); }
export function fillPeriods(sel){
  /* Tahun Anggaran dikunci per sesi (dipilih saat masuk): pemilih TA disembunyikan, posisi data hanya tahun itu */
  var lbl=$('selTahun').closest('label'); if (lbl) lbl.hidden=true;
  var ps=BOOT.periods, th=String(BOOT.ta||(sel?tahunDari(sel):(ps.length?tahunDari(ps[ps.length-1].periode):'')));
  var tahun=[]; ps.forEach(function(p){ var y=tahunDari(p.periode); if(tahun.indexOf(y)<0) tahun.push(y); });
  tahun.sort().reverse();
  $('selTahun').innerHTML=tahun.length?tahun.map(function(y){ return '<option value="'+y+'"'+(y===th?' selected':'')+'>TA '+y+'</option>'; }).join(''):'<option>—</option>';
  var dalam=ps.filter(function(p){ return tahunDari(p.periode)===th; });
  $('selPeriode').innerHTML=dalam.length?dalam.slice().reverse().map(function(p){ return '<option value="'+p.periode+'"'+(p.periode===sel?' selected':'')+'>'+tgl(p.periode)+'</option>'; }).join(''):'<option>—</option>';
}
export function reboot(periode, keepPage){
  return SB.boot().then(function(b){
    setBoot(b); pasangTASesi(b.ta); setAK(b.akunNames||{});
    var ps=b.periods, target=periode && ps.some(function(p){return p.periode===periode;}) ? periode : (ps.length?ps[ps.length-1].periode:null);
    fillPeriods(target);
    if (!target){ setDB(null); refresh(); return; }
    return loadData(target);
  });
}
$('selPeriode').onchange=function(){ S.cmp=null; loadData(this.value); };
/* ganti tahun anggaran: langsung buka posisi terbaru di tahun itu */
$('selTahun').onchange=function(){
  var y=this.value, dalam=BOOT.periods.filter(function(p){ return tahunDari(p.periode)===y; });
  if (!dalam.length) return;
  var p=dalam[dalam.length-1].periode; S.cmp=null; S.cmpP1=null; fillPeriods(p); loadData(p);
};
$('btnFilterToggle').onclick=function(){ if (filterDrawerOpen()) closeFilterDrawer(); else openFilterDrawer(); };
$('filtersBd').addEventListener('click',closeFilterDrawer);
$('filters').addEventListener('click',function(e){ if (e.target.closest('[data-filter-close]')) closeFilterDrawer(); });
$('modalBd').addEventListener('click',closeModal);
$('modal').addEventListener('click',function(e){
  if (e.target.closest('[data-modal-close]')) { closeModal(); return; }
  var g=e.target.closest('[data-goto-rincian]');
  if (g){
    var key=g.getAttribute('data-goto-rincian'), parts=key.split('|');
    S.f.unit=key; S.f.a2=''; S.f.a3=''; S.cmp=null;
    closeModal();
    S.page='unit-rincian'; S.open={}; S.unitView='unit';
    S.open['t-unit/'+parts[0]]=true; S.open['t-unit/'+parts[0]+'/'+parts[1]]=true;
    refresh(); window.scrollTo(0,0);
  }
});
function gotoTab(id){ S.page=id; S.f=EMPTY_F(); S.open={}; S.pg=0; S.cmp=null; refresh(); window.scrollTo(0,0); }
$('nav').addEventListener('click',function(e){ var b=e.target.closest('[data-page]'); if(!b) return; gotoTab(b.getAttribute('data-page')); });
$('bottomnav').addEventListener('click',function(e){
  if (e.target.closest('[data-more]')){ if(sheetOpen()) closeSheet(); else openSheet(); return; }
  var b=e.target.closest('[data-page]'); if(!b) return;
  gotoTab(b.getAttribute('data-page'));
});
$('moreSheet').addEventListener('click',function(e){
  var b=e.target.closest('[data-page]'); if(!b) return;
  closeSheet(); gotoTab(b.getAttribute('data-page'));
});
$('sheetBd').addEventListener('click',closeSheet);
$('btnBerita').onclick=bukaBeritaDasbor;
document.addEventListener('click',function(e){
  if (e.target.closest('[data-out]')) { SB.keluar(); return; }
  if (e.target.closest('[data-pw]')) { if (sheetOpen()) closeSheet(); bukaUbahSandi(); }
  if (e.target.closest('[data-ganti-ta]')) { if (sheetOpen()) closeSheet(); bukaGantiTA(); }
});
/* Ganti tahun anggaran: pilih tahun lalu halaman dimuat ulang di tahun itu (data tahun lain tidak ikut tampil) */
function bukaGantiTA(){
  var l=(BOOT.tahunAda||[]).slice(), kini=tahunKini(), s=BOOT.session||{};
  if (l.indexOf(kini)<0) l.push(kini);
  var adminData=s.role==='SUPERADMIN'||((s.role==='PERENCANAAN'||s.role==='KATIM'||s.role==='ADMIN')&&(s.hak||[]).indexOf('unggah')>=0);
  if (adminData && l.indexOf(kini+1)<0) l.push(kini+1);   /* tahun berikutnya dihitung dari tahun berjalan */
  /* tahun sebelum TA sesi tidak ditawarkan (sesi TA 2027 hanya menampilkan 2027 ke atas);
     kembali ke tahun lama lewat Keluar → pilih tahun di halaman Masuk */
  l=urutTahun(l.filter(function(y){ return y>=BOOT.ta; }));
  var m=$('modal');
  m.innerHTML='<div class="modal-hd"><div><span class="note">Tahun anggaran sesi</span><h3>Ganti tahun anggaran</h3></div><button type="button" class="icon" data-modal-close aria-label="Tutup"><svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6 6 18"/></svg></button></div>'+
    '<div class="rd-form"><p class="note" style="margin:0">Semua menu hanya menampilkan data tahun anggaran yang dipilih.'+(l.length<2?' Tidak ada tahun lain yang dapat dibuka dari sesi ini.':'')+' Untuk membuka tahun anggaran sebelumnya, keluar lalu pilih tahunnya di halaman Masuk.</p>'+
    '<label class="f" for="gtTa">Tahun anggaran<select id="gtTa">'+l.map(function(y){ var ada=(BOOT.tahunAda||[]).indexOf(y)>=0; return '<option value="'+y+'"'+(y===BOOT.ta?' selected':'')+'>TA '+y+(ada?'':' (belum ada data)')+'</option>'; }).join('')+'</select></label>'+
    '<div class="tools"><button type="button" class="btn primary" id="gtOk">Buka tahun ini</button><button type="button" class="btn" data-modal-close>Batal</button></div></div>';
  m.hidden=false; $('modalBd').hidden=false; requestAnimationFrame(function(){ m.classList.add('open'); $('modalBd').classList.add('open'); });
  $('gtOk').onclick=function(){ var y=+$('gtTa').value; if (y===BOOT.ta){ closeModal(); return; } simpanTA(y); location.reload(); };
}
/* Escape menutup jendela (modal) yang sedang terbuka */
document.addEventListener('keydown',function(e){ if (e.key==='Escape' && !$('modal').hidden) closeModal(); });

/* ---------- mulai ---------- */
/* id pengguna yang datanya sedang dimuat di halaman ini. Data & cache modul (RKK, usulan, lembar kerja)
   milik pengguna sebelumnya tidak boleh terbawa ke akun lain, jadi ganti akun selalu memuat ulang halaman. */
var DIMUAT_UNTUK = null;
export function perluMuatUlang(){ return DIMUAT_UNTUK !== null; }
export function mulai(){
  SB.boot().then(function(b){
    $('boot').hidden = true;
    setBoot(b); pasangTASesi(b.ta);
    if (!b.session.allowed){
      if (!b.session.email) { tampilMasuk(pesanKeluar()); bukaDariUrl(); return; }
      tampilMasuk(b.session.tanpaCakupan
        ? 'Akun ' + b.session.email + ' sudah aktif tetapi belum diberi cakupan unit. Hubungi admin keuangan.'
        : 'Akun ' + b.session.email + ' belum diaktifkan admin keuangan.');
      SBC.auth.signOut();
      return;
    }
    DIMUAT_UNTUK = b.session.uid;
    setAK(b.akunNames || {});
    $('gate').hidden = true; $('app').hidden = false;
    $('brandSub').textContent = 'Layanan Perencanaan Anggaran Terintegrasi';
    muatBeritaDasbor().then(bukaDariUrl);
    var ps = b.periods;
    pulihkanDariAlamat();   /* F5: tetap di menu yang sedang dibuka */
    fillPeriods(ps.length ? ps[ps.length - 1].periode : null);
    if (!ps.length) { setDB(null); refresh(); return; }
    loadData(ps[ps.length - 1].periode);
  }).catch(function(e){
    $('boot').hidden = false;
    $('boot').innerHTML = '<span class="neg">Dasbor gagal dimuat: ' + esc(errMsg(e)) + '</span>';
  });
}

if (sbInit()){
  /* sesi berakhir/gagal diperpanjang saat dasbor terbuka: kembali ke halaman login alih-alih
     diam-diam mengirim permintaan sebagai pengunjung anonim */
  SBC.auth.onAuthStateChange(function(ev, sesi){
    if (ev === 'SIGNED_OUT' && !$('app').hidden){ closeModal(); $('page').innerHTML = ''; tampilMasuk(pesanKeluar() || 'Sesi Anda sudah berakhir. Silakan masuk kembali.'); }
    /* akun lain masuk di tab lain (sesi dipakai bersama semua tab): jangan tampilkan data akun lama dengan sesi akun baru */
    if (ev === 'SIGNED_IN' && DIMUAT_UNTUK && sesi && sesi.user && sesi.user.id !== DIMUAT_UNTUK) location.reload();
  });
  /* B+C: keluar otomatis bila lama tidak aktif / browser sudah ditutup, baru dasbor dimuat */
  pantauAktivitas();
  periksaAwal().then(mulai);
}

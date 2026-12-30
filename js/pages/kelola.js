/* js/pages/kelola.js — Kelola Data & Kelola Pengguna (admin) */
import { $, esc, rp, pc, tgl, toast, tanya, notifHtml, errMsg } from '../utils.js?v=202612300942';
import { S, FAK_ORDER, DB, BOOT, sess, isSuperAdmin, isPengelola, HAK, HAK_AWAL, NAMA_PERAN, JABATAN, namaTahap } from '../state.js?v=202612300942';
import { card, openModal, closeModal } from '../ui-components.js?v=202612300942';
import { SB } from '../api.js?v=202612300942';
import { refresh } from '../nav.js?v=202612300942';
import { reboot, loadData } from '../main.js?v=202612300942';
import { IC_EYE, IC_EYE_OFF } from '../akun.js?v=202612300942';
import { periodeSezaman, selisihRkkFa, faPosisi } from '../blokir.js?v=202612300942';
import { lupakanAnggaran } from './anggaran.js?v=202612300942';

/* ================= data admin bersama (dipakai Kelola Data & Kelola Pengguna) ================= */
function ensureAdmin(){
  if (S.admin) return S.admin;
  SB.adminInfo().then(function(x){ S.admin=x; if(S.page==='kelola'||S.page==='kelola-user'||S.page==='konsol-unit') refresh(); })
    .catch(function(e){ $('page').innerHTML='<div class="glass card">'+esc(errMsg(e))+'</div>'; });
  return null;
}

/* ================= Kelola Data: unggah, riwayat, aturan unit kerja ================= */
export function renderKelola(){
  var A0=ensureAdmin(); if (!A0) return '<div class="loading">Memuat data admin…</div>';
  /* hanya data Tahun Anggaran sesi: posisi realisasi & versi RKK tahun lain tidak ditampilkan */
  var A=Object.assign({},A0,{ periods:A0.periods.filter(function(p){ return +String(p.periode).slice(0,4)===BOOT.ta; }), rkk:(A0.rkk||[]).filter(function(v){ return v.tahun===BOOT.ta; }) });
  var thAktif=String(BOOT.ta);
  var up='<div class="form"><label class="f" for="upJenis">Jenis file<select id="upJenis"><option value="REALISASI">Laporan Ketersediaan Dana Detail</option><option value="RKK">Rincian Kertas Kerja Satker (anggaran lengkap &amp; sumber dana)</option></select></label>'+
    '<label class="f" for="upTgl" id="upTglWrap">Tanggal posisi (tanggal unduh dari SAKTI)<input type="date" id="upTgl"></label>'+
    '<label class="f" for="upTahun" id="upTahunWrap" hidden>Tahun anggaran RKK<input type="number" id="upTahun" min="2000" max="2100" step="1" inputmode="numeric"></label>'+
    '<label class="f" for="upTotal" id="upTotalWrap" hidden>Total pagu di SAKTI (Rp)<input type="text" id="upTotal" inputmode="numeric" placeholder="mis. 49.385.981.000" autocomplete="off"></label>'+
    '<label class="f" for="upRevisi" id="upRevisiWrap" hidden>DIPA – Revisi ke (kosongkan = otomatis)<input type="number" id="upRevisi" min="0" max="999" step="1" inputmode="numeric" placeholder="otomatis"></label>'+
    '<label class="f" for="upFile">File Excel (.xlsx / .xls)<input type="file" id="upFile" accept=".xlsx,.xls"></label>'+
    '<div><button class="btn primary" type="button" id="btnUp">Unggah &amp; proses</button></div></div><div id="upMsg" class="status-box" role="status" aria-live="polite" hidden></div>'+
    '<p class="note">Setelah revisi DIPA/POK: unggah RKK terlebih dahulu, lalu Laporan Ketersediaan Dana. Mengunggah ulang tanggal yang sama akan menggantikan data tanggal tersebut. <b>Awal tahun anggaran baru:</b> unggah RKK dengan tahun anggaran baru sebelum data realisasi pertama tahun itu; RKK tahun lain tidak ikut berubah.</p>';
  var log='<div class="tbl"><table><thead><tr><th>Posisi</th><th>Diunggah</th><th>File</th><th class="n">Detail</th><th class="n">Pagu</th><th class="n">Realisasi</th><th class="n">%</th><th>Cek</th><th></th></tr></thead><tbody>'+
    A.periods.slice().reverse().map(function(p){ var ok=Number(p.cekPagu)===0&&Number(p.cekReal)===0&&p.cekPagu!==''; return '<tr><td><b>'+tgl(p.periode)+'</b></td><td>'+esc(p.diunggah)+'<br><span class="note">'+esc(p.pengunggah)+'</span></td><td>'+esc(p.file)+'</td><td class="n">'+rp(p.jumlah)+'</td><td class="n">'+rp(p.pagu)+'</td><td class="n">'+rp(p.sd)+'</td><td class="n">'+pc(p.persen)+'</td><td><span class="pill '+(ok?'st-good':'st-crit')+'"><i></i>'+(ok?'Cocok':'Periksa')+'</span></td><td><button class="btn" type="button" data-delp="'+p.periode+'">Hapus</button></td></tr>'; }).join('')+'</tbody></table></div>';
  setTimeout(bindKelolaData,0);
  return '<div class="page-sec grid">'+card('k-up','Unggah laporan SAKTI','File dibaca di browser, dicocokkan dengan baris JUMLAH SELURUHNYA, lalu disimpan per tanggal posisi.',up)+
    card('k-log','Riwayat unggahan','Cek harus "Cocok": total detail sama dengan baris JUMLAH SELURUHNYA pada laporan.',log)+
    card('k-rkk','Versi RKK (Monev Anggaran)','Setiap unggahan RKK disimpan utuh sebagai satu versi per tanggal posisi; unggah ulang tanggal yang sama menggantikan versinya. Nomor revisi menjadi label "DIPA – Revisi ke N" yang dilihat unit di Status Histori — samakan dengan nomor revisi di SAKTI.',rkkHtml(A))+
    card('k-arsip','Arsip tahun anggaran','Tahun anggaran yang sudah selesai cukup menyimpan satu posisi per bulan untuk menghemat ruang database.',arsipHtml(A,thAktif))+
    '<p class="note">Aturan unit kerja (pemetaan sub komponen ke fakultas/unit) diatur Super admin di Konsol.</p></div>';
}
/* ================= Aturan unit kerja per TA (Super admin mengubah; peran lain melihat) =================
   Urutan pemakaian sama dengan fn_unit di database: kode lengkap → huruf pertama → komponen → selain itu "Lainnya".
   Pratinjau dihitung di browser terhadap RKK terbaru TA sesi sebelum aturan disimpan. */
var AT={ th:null, draf:null, kotor:false, simpan:false, rkk:null, versi:null, muat:false, galat:'' };
var JENIS_AT=[['KODE_LENGKAP','Kode lengkap (2 huruf)'],['HURUF_PERTAMA','Huruf pertama'],['KOMPONEN','Seluruh komponen']];
var URUT_AT={ KODE_LENGKAP:1, HURUF_PERTAMA:2, KOMPONEN:3 };
function aturanTahun(A,th){ return A.rules.filter(function(r){ return +r[7]===th; }).map(function(r){ return { kro:r[0]||'*', komponen:r[1]||'', jenis_aturan:r[2]||'HURUF_PERTAMA', kode:r[3]||'', kategori:r[4]||'Rektorat', unit:r[5]||'', keterangan:r[6]||'' }; }); }
function tahunPemetaan(A,th){ var ys=[]; A.rules.forEach(function(r){ var y=+r[7]; if(ys.indexOf(y)<0) ys.push(y); }); var le=ys.filter(function(y){ return y<=th; }); return le.length?Math.max.apply(null,le):(ys.length?Math.min.apply(null,ys):null); }
export function petakanUnit(rules,kro,komp,sub){
  var kode=String(String(sub||'').split('.')[1]||'').toUpperCase(), huruf=kode.charAt(0), k=('000'+(komp||'')).slice(-3);
  var c=rules.map(function(r,i){ return { r:r, i:i }; }).filter(function(x){ return x.r.komponen===k && (x.r.kro==='*'||x.r.kro===kro); })
    .sort(function(a,b){ return (URUT_AT[a.r.jenis_aturan]||9)-(URUT_AT[b.r.jenis_aturan]||9)||a.i-b.i; });
  for (var i=0;i<c.length;i++){ var r=c[i].r;
    if (r.jenis_aturan==='KODE_LENGKAP' && String(r.kode).toUpperCase()===kode) return r;
    if (r.jenis_aturan==='HURUF_PERTAMA' && String(r.kode).toUpperCase()===huruf) return r;
    if (r.jenis_aturan==='KOMPONEN') return r; }
  return { kategori:'Rektorat', unit:'Lainnya' };
}
function cekAturan(d){
  var salah=[], kunci={};
  d.forEach(function(r,i){ var n='Baris '+(i+1)+': ';
    var kro=String(r.kro||'*').toUpperCase(), kode=String(r.kode||'').toUpperCase();
    if (kro!=='*' && !/^[A-Z0-9]{3}$/.test(kro)) salah.push(n+'KRO 3 huruf/angka atau *.');
    if (!/^\d{3}$/.test(r.komponen)) salah.push(n+'komponen 3 angka (mis. 062).');
    if (r.jenis_aturan==='KODE_LENGKAP' && !/^[A-Z0-9]{2}$/.test(kode)) salah.push(n+'kode lengkap 2 huruf (mis. AA).');
    if (r.jenis_aturan==='HURUF_PERTAMA' && !/^[A-Z]$/.test(kode)) salah.push(n+'huruf pertama 1 huruf (mis. A).');
    if (!String(r.unit||'').trim() || /^lainnya$/i.test(String(r.unit).trim())) salah.push(n+'nama unit wajib diisi.');
    var k=kro+'|'+r.komponen+'|'+r.jenis_aturan+'|'+(r.jenis_aturan==='KOMPONEN'?'*':kode);
    if (kunci[k]) salah.push(n+'sama dengan baris '+kunci[k]+'.'); else kunci[k]=i+1;
  });
  return salah;
}
function muatRkkAturan(){
  if (AT.muat) return; AT.muat=true;
  SB.anggaranVersi().then(function(v){
    var akhir=v.length?v[v.length-1]:null; AT.versi=akhir;
    return akhir?SB.anggaranItem(akhir.id):[];
  }).then(function(rows){ AT.rkk=rows; AT.muat=false; pratinjauUlang(); })
    .catch(function(e){ AT.muat=false; AT.rkk=[]; AT.galat=errMsg(e); pratinjauUlang(); });
}
function pratinjauHtml(){
  if (AT.rkk===null){ muatRkkAturan(); return '<div class="loading">Memuat RKK TA '+AT.th+' untuk pratinjau…</div>'; }
  if (!AT.rkk.length) return '<div class="empty">'+(AT.galat?esc(AT.galat):'Belum ada RKK TA '+AT.th+'. Pratinjau tampil setelah RKK diunggah.')+'</div>';
  var d=AT.draf||[], kini={}, baru={}, lain={}, format={}, hurufKomp={};
  d.forEach(function(r){ if(r.jenis_aturan==='HURUF_PERTAMA') hurufKomp[r.komponen]=1; });
  AT.rkk.forEach(function(x){
    var kU=(x.kategori||'')+'|'+(x.unit||'');
    var m=petakanUnit(d,x.kro,x.komp,x.sub), bU=m.kategori+'|'+m.unit;
    kini[kU]=(kini[kU]||0)+x.jumlah; baru[bU]=(baru[bU]||0)+x.jumlah;
    if (m.unit==='Lainnya'){ var l=lain[x.sub]=lain[x.sub]||{ n:x.sub_n||'', s:0, c:0 }; l.s+=x.jumlah; l.c++; }
    var kd=String(String(x.sub||'').split('.')[1]||''); if (hurufKomp[('000'+x.komp).slice(-3)] && !/^[A-Z]{2}$/.test(kd)) format[x.sub]=x.sub_n||'';
  });
  var semua=Object.keys(kini).concat(Object.keys(baru)).filter(function(k,i,a){ return a.indexOf(k)===i; })
    .sort(function(a,b){ var fa=a.split('|'), fb=b.split('|'); var oa=FAK_ORDER.indexOf(fa[1]), ob=FAK_ORDER.indexOf(fb[1]);
      return (fa[0]===fb[0]?0:fa[0]==='Fakultas'?-1:1) || ((oa<0?99:oa)-(ob<0?99:ob)) || fa[1].localeCompare(fb[1]); });
  var adaUbah=false;
  var tbl='<div class="tbl"><table><thead><tr><th>Unit</th><th class="n">Pagu sekarang</th><th class="n">Dengan aturan ini</th><th class="n">Selisih</th></tr></thead><tbody>'+
    semua.map(function(k){ var a=kini[k]||0, b=baru[k]||0, f=k.split('|'); if (Math.round(a)!==Math.round(b)) adaUbah=true;
      return '<tr'+(f[1]==='Lainnya'?' class="at-lain"':'')+'><td>'+esc(f[0])+' · <b>'+esc(f[1])+'</b></td><td class="n">'+rp(a)+'</td><td class="n">'+rp(b)+'</td><td class="n'+(Math.round(a)!==Math.round(b)?' at-beda':'')+'">'+(Math.round(a)===Math.round(b)?'—':(b>a?'+':'−')+rp(Math.abs(b-a)))+'</td></tr>'; }).join('')+'</tbody></table></div>';
  var kl=Object.keys(lain), kf=Object.keys(format);
  var status=(kl.length?'<div class="status-box s-err"><div><b>'+kl.length+' sub komponen belum punya unit</b> (masuk "Lainnya") — unggahan RKK akan ditolak sampai aturannya ditambahkan:<ul>'+
      kl.map(function(k){ return '<li><b>'+esc(k)+'</b> '+esc(lain[k].n)+' · '+lain[k].c+' item · Rp '+rp(lain[k].s)+'</li>'; }).join('')+'</ul></div></div>':
      '<div class="status-box s-ok">Semua anggaran RKK TA '+AT.th+' punya unit kerja.</div>')+
    (kf.length?'<div class="status-box s-err"><div><b>Kode sub komponen bukan 2 huruf</b> pada komponen alokasi fakultas/unit — unggahan RKK akan ditolak:<ul>'+kf.map(function(k){ return '<li><b>'+esc(k)+'</b> '+esc(format[k])+'</li>'; }).join('')+'</ul></div></div>':'');
  return '<p class="note" style="margin:0 0 8px">Pratinjau terhadap RKK '+esc(AT.versi?('Revisi ke '+(AT.versi.revisi_ke==null?'?':AT.versi.revisi_ke)+' posisi '+tgl(AT.versi.posisi)):'')+' ('+AT.rkk.length+' item)'+(adaUbah?' — <b>ada perubahan pagu unit</b>; klik "Terapkan ke RKK" setelah aturan disimpan.':'.')+'</p>'+status+tbl;
}
function pratinjauUlang(){ var el=$('atPrev'); if (el) el.innerHTML=pratinjauHtml(); }
function aturanHtml(A,thAktif){
  var th=BOOT.ta, sa=isSuperAdmin();
  if (AT.th!==th){ AT.th=th; AT.draf=null; AT.kotor=false; AT.rkk=null; AT.versi=null; AT.galat=''; }
  var milik=aturanTahun(A,th), dari=tahunPemetaan(A,th);
  if (!AT.draf || !AT.kotor) AT.draf=milik.map(function(r){ return Object.assign({},r); });
  var units=[]; A.rules.forEach(function(r){ if (r[5] && units.indexOf(r[5])<0) units.push(r[5]); });
  var dl='<datalist id="atUnitList">'+units.sort().map(function(u){ return '<option value="'+esc(u)+'">'; }).join('')+'</datalist>';
  var tombolRemap='<button class="btn" type="button" id="btnRemap">Terapkan ke realisasi posisi terbaru</button><button class="btn" type="button" id="btnRemapAll">Terapkan ke semua realisasi TA '+th+'</button>';
  if (!milik.length){
    var fb=dari!=null?aturanTahun(A,dari):[];
    return '<div class="status-box s-err" style="margin-bottom:12px">TA '+th+' belum punya aturan unit kerja sendiri'+(dari!=null?' — pemetaan sementara memakai aturan TA '+dari+'.':'.')+(sa&&dari!=null?' Salin aturan TA '+dari+' agar bisa disesuaikan untuk TA '+th+'.':'')+'</div>'+
      tabelAturan(fb,false)+'<div class="tools" style="margin-top:12px">'+(sa&&dari!=null?'<button class="btn primary" type="button" id="btnSalinAturan" data-dari="'+dari+'" data-ke="'+th+'">Salin aturan TA '+dari+' ke TA '+th+'</button>':'')+tombolRemap+'</div><div id="mapMsg" class="note"></div>';
  }
  var salah=cekAturan(AT.draf);
  return '<p class="note">Urutan: <b>kode lengkap</b> (mis. 067 KO) → <b>huruf pertama</b> (mis. 062 C = semua sub CA, CB, …) → <b>seluruh komponen</b> → selain itu "Lainnya" (ditolak saat unggah RKK). Aturan hanya berlaku untuk TA '+th+'; aturan TA lain tidak berubah.'+(sa?'':' Hanya Super admin yang dapat mengubah aturan.')+'</p>'+
    tabelAturan(AT.draf,sa)+dl+
    (sa?'<div class="tools" style="margin-top:10px"><button class="btn" type="button" id="atTambah">+ Tambah aturan</button>'+
      '<button class="btn" type="button" id="atBatal"'+(AT.kotor?'':' disabled')+'>Batalkan perubahan</button>'+
      '<button class="btn primary" type="button" id="atSimpan"'+(AT.kotor&&!salah.length&&!AT.simpan?'':' disabled')+'>'+(AT.simpan?'Menyimpan…':'Simpan aturan TA '+th)+'</button></div>'+
      '<div id="atSalah" class="status-box s-err"'+(salah.length?'':' hidden')+'>'+salah.map(esc).join('<br>')+'</div>':'')+
    '<h3 class="at-h">Pratinjau pemetaan</h3><div id="atPrev">'+pratinjauHtml()+'</div>'+
    '<div class="tools" style="margin-top:12px">'+(sa||(sess().hak||[]).indexOf('unggah')>=0?'<button class="btn" type="button" id="atTerapkan"'+(AT.kotor?' disabled title="Simpan aturan terlebih dahulu"':'')+'>Terapkan ke RKK TA '+th+'</button>':'')+tombolRemap+'</div><div id="mapMsg" class="note"></div>';
}
function tabelAturan(d,ubah){
  var sel=function(nama,i,nilai,opsi){ return '<select data-at="'+nama+'" data-i="'+i+'">'+opsi.map(function(o){ return '<option value="'+o[0]+'"'+(o[0]===nilai?' selected':'')+'>'+esc(o[1])+'</option>'; }).join('')+'</select>'; };
  var inp=function(nama,i,nilai,extra){ return '<input type="text" data-at="'+nama+'" data-i="'+i+'" value="'+esc(nilai)+'"'+(extra||'')+'>'; };
  return '<div class="tbl at-tbl"><table><thead><tr><th>KRO</th><th>Komponen</th><th>Jenis aturan</th><th>Kode</th><th>Kategori</th><th>Unit</th><th>Keterangan</th>'+(ubah?'<th></th>':'')+'</tr></thead><tbody>'+
    d.map(function(r,i){
      if (!ubah) return '<tr><td>'+esc(r.kro)+'</td><td>'+esc(r.komponen)+'</td><td>'+esc((JENIS_AT.filter(function(j){ return j[0]===r.jenis_aturan; })[0]||[0,r.jenis_aturan])[1])+'</td><td class="code">'+esc(r.kode)+'</td><td>'+esc(r.kategori)+'</td><td><b>'+esc(r.unit)+'</b></td><td>'+esc(r.keterangan)+'</td></tr>';
      return '<tr><td>'+inp('kro',i,r.kro,' maxlength="3" style="width:56px;text-transform:uppercase"')+'</td><td>'+inp('komponen',i,r.komponen,' maxlength="3" inputmode="numeric" style="width:60px"')+'</td><td>'+sel('jenis_aturan',i,r.jenis_aturan,JENIS_AT)+'</td>'+
        '<td>'+(r.jenis_aturan==='KOMPONEN'?'<span class="note">semua</span>':inp('kode',i,r.kode,' maxlength="'+(r.jenis_aturan==='KODE_LENGKAP'?2:1)+'" style="width:48px;text-transform:uppercase"'))+'</td>'+
        '<td>'+sel('kategori',i,r.kategori,[['Fakultas','Fakultas'],['Rektorat','Rektorat']])+'</td><td>'+inp('unit',i,r.unit,' list="atUnitList" style="min-width:150px"')+'</td><td>'+inp('keterangan',i,r.keterangan,' style="min-width:160px"')+'</td>'+
        '<td><button class="btn" type="button" data-at-hapus="'+i+'" aria-label="Hapus aturan baris '+(i+1)+'">Hapus</button></td></tr>';
    }).join('')+'</tbody></table></div>';
}
function kotorAturan(){
  AT.kotor=true; var salah=cekAturan(AT.draf), box=$('atSalah'), sv=$('atSimpan'), bt=$('atBatal'), tr=$('atTerapkan');
  if (box){ box.hidden=!salah.length; box.innerHTML=salah.map(esc).join('<br>'); }
  if (sv) sv.disabled=!!salah.length||AT.simpan; if (bt) bt.disabled=false; if (tr){ tr.disabled=true; tr.title='Simpan aturan terlebih dahulu'; }
}
function ikatAturan(){
  var pg=$('page'); if (!pg) return;
  var y=function(){ var s=window.scrollY; refresh(); window.scrollTo(0,s); };
  [].forEach.call(pg.querySelectorAll('[data-at]'),function(el){
    var f=el.getAttribute('data-at'), i=+el.getAttribute('data-i');
    var tulis=function(){ var v=el.value; if (f==='kro'||f==='kode') v=v.toUpperCase(); AT.draf[i][f]=v.trim(); };
    el.oninput=function(){ tulis(); kotorAturan(); };
    el.onchange=function(){ tulis(); kotorAturan(); if (f==='jenis_aturan'){ if (el.value==='KOMPONEN') AT.draf[i].kode='*'; else if (AT.draf[i].kode==='*') AT.draf[i].kode=''; y(); } else pratinjauUlang(); };
  });
  [].forEach.call(pg.querySelectorAll('[data-at-hapus]'),function(b){ b.onclick=function(){ AT.draf.splice(+b.getAttribute('data-at-hapus'),1); AT.kotor=true; y(); }; });
  if ($('atTambah')) $('atTambah').onclick=function(){ AT.draf.push({ kro:'*', komponen:'', jenis_aturan:'KODE_LENGKAP', kode:'', kategori:'Rektorat', unit:'', keterangan:'' }); AT.kotor=true; y(); };
  if ($('atBatal')) $('atBatal').onclick=function(){ AT.draf=null; AT.kotor=false; y(); };
  if ($('atSimpan')) $('atSimpan').onclick=function(){
    var salah=cekAturan(AT.draf); if (salah.length) return;
    AT.simpan=true; this.disabled=true; this.textContent='Menyimpan…';
    SB.simpanAturanUnit(AT.th, AT.draf.map(function(r){ return { kro:(r.kro||'*').toUpperCase(), komponen:r.komponen, jenis_aturan:r.jenis_aturan, kode:r.jenis_aturan==='KOMPONEN'?'*':String(r.kode).toUpperCase(), kategori:r.kategori, unit:String(r.unit).trim(), keterangan:r.keterangan||'' }; }))
      .then(function(){ AT.simpan=false; AT.kotor=false; AT.draf=null; S.admin=null; toast('Aturan unit kerja TA '+AT.th+' disimpan. Klik "Terapkan ke RKK" agar Monev Anggaran memakai aturan baru.','ok','Aturan unit kerja'); refresh(); })
      .catch(function(e){ AT.simpan=false; toast(errMsg(e),'err','Aturan belum tersimpan'); y(); });
  };
  if ($('atTerapkan')) $('atTerapkan').onclick=function(){
    var b=this; b.disabled=true;
    SB.terapkanAturanRKK(AT.th).then(function(r){ AT.rkk=null; lupakanAnggaran(); toast('Pemetaan RKK TA '+AT.th+' diperbarui: '+r.baris+' item berubah unit'+(r.lainnya?'; '+r.lainnya+' item masih tanpa unit':'')+'.', r.lainnya?'err':'ok','Aturan unit kerja'); y(); })
      .catch(function(e){ b.disabled=false; toast(errMsg(e),'err','Gagal menerapkan aturan'); });
  };
}
/* ---------- Cek blokir per versi RKK: blokir hitungan LANTERA harus = pagu RKK − pagu FA sezaman (selisih itu = blokir SAKTI).
   Mendeteksi FA yang sudah mengikuti revisi berikutnya, versi tanpa FA selama berlaku, atau pasangan item yang meleset. */
var CB={};
var CBP=null, CBP_MUAT=false, CBT={}, CBJ={};   /* penetapan blokir per versi; CBT = detail perlu ditinjau */
function segarkanBlokir(){ CBP=null; CB={}; SB.lupakanPenetapan(); lupakanAnggaran(); S.admin=null; refresh(); }
/* tombol di kolom Cek blokir (sel dirender ulang secara asinkron → delegasi klik) */
document.addEventListener('click',function(e){
  var t=e.target.closest('[data-bl-tetap]');
  if (t){
    var id=+t.getAttribute('data-bl-tetap'), rev=t.getAttribute('data-rev'), tot=+t.getAttribute('data-total'), fa=t.getAttribute('data-fa'), sel=+t.getAttribute('data-selaras');
    tanya({ judul:'Kunci blokir TA (mulai DIPA – Revisi ke '+rev+')?', bahaya:false, ya:'Kunci blokir',
      pesan:(sel?'⚠ '+sel+' detail tanpa blokir berbeda pagu dengan FA '+tgl(fa)+' — pastikan FA ini memang dari versi DIPA yang sama. ':'')+
        'Blokir Rp '+rp(tot)+' (hasil RKK − FA '+tgl(fa)+') dikunci per detail sebagai blokir mandiri dan dibawa ke semua revisi berikutnya. Unggahan FA tidak mengubahnya; pasang/buka blokir hanya lewat Admin Utama (Belanja Redesain → Blokir, dengan dasar surat).' })
    .then(function(ya){ if (!ya) return; t.disabled=true;
      SB.tetapkanBlokir(id,'').then(function(r){ toast('Blokir dikunci: Rp '+rp(r.total)+' pada '+r.detail+' detail (ikut '+(r.dibawa_ke||0)+' revisi berikutnya).','ok','Blokir dikunci'); segarkanBlokir(); })
        .catch(function(x){ t.disabled=false; toast(errMsg(x),'err','Belum ditetapkan'); }); });
    return;
  }
  var b=e.target.closest('[data-bl-batal]');
  if (b){
    var vid=+b.getAttribute('data-bl-batal'), rv=b.getAttribute('data-rev');
    openModal('<div class="modal-hd"><div><span class="note">Penetapan blokir</span><h3>Batalkan penetapan Revisi ke '+esc(rv)+'?</h3></div><button type="button" class="icon" data-modal-close aria-label="Tutup">✕</button></div>'+
      '<div class="rd-form"><p class="note" style="margin:0">Blokir versi ini kembali dihitung dari RKK − FA (dan bisa berubah saat FA baru diunggah). DIPA Usulan berbasis versi ini tidak dapat dikunci sampai ditetapkan lagi.</p>'+
      '<label class="f" for="blAlasan">Alasan (wajib)<textarea id="blAlasan" rows="2" maxlength="500"></textarea></label>'+
      '<div class="tools"><button type="button" class="btn danger" id="blBatalOk">Batalkan penetapan</button><button type="button" class="btn" data-modal-close>Tutup</button></div></div>');
    document.getElementById('blBatalOk').onclick=function(){ var al=document.getElementById('blAlasan').value.trim(); if (!al){ toast('Isi alasan pembatalan.','err','Penetapan blokir'); return; }
      this.disabled=true; SB.batalPenetapanBlokir(vid, al).then(function(){ closeModal(); toast('Penetapan blokir Revisi ke '+rv+' dibatalkan.','ok','Penetapan blokir'); segarkanBlokir(); })
        .catch(function(x){ toast(errMsg(x),'err','Gagal membatalkan'); }); };
  }
});
function cekBlokirHtml(A,x){
  if (CBP===null){ if (!CBP_MUAT){ CBP_MUAT=true; Promise.all([SB.penetapanBlokir(), SB.tinjauBlokir(), SB.blokirPerJenis()]).then(function(rr){ var m=rr[0]; CBT=rr[1]||{}; CBJ=rr[2]||{}; CBP=m||{}; CBP_MUAT=false; [].forEach.call(document.querySelectorAll('[data-cekbl]'),function(el){ var y=(A.rkk||[]).filter(function(r){ return String(r.id)===el.getAttribute('data-cekbl'); })[0]; if (y) el.innerHTML=cekBlokirHtml(A,y); }); }); } return '<span class="note">memuat…</span>'; }
  var pen=CBP[x.id];
  var tj=CBT[x.id]||[], NJ={ baru:'bertanda * baru, blokir Rp 0', hilang:'tidak ada di revisi ini', turun:'jumlah di bawah blokir lama' };
  var jj=CBJ[x.id]||{ MANDIRI:0, TERPUSAT:0 };
  if (pen) return '<span class="pill st-good"><i></i>🔒 Blokir terkunci</span><br><span class="note">Rp '+rp(pen.total)+' · mandiri Rp '+rp(jj.MANDIRI)+(jj.TERPUSAT?' · terpusat Rp '+rp(jj.TERPUSAT):'')+'</span>'+
    (tj.length?'<br><span class="note cb-msl">'+tj.length+' detail perlu ditinjau: '+esc(tj.slice(0,3).map(function(t){ return t.uraian+' ('+NJ[t.jenis]+(t.nilai?' Rp '+rp(t.nilai):'')+')'; }).join('; '))+(tj.length>3?'; …':'')+'</span>':'');
  /* TA ini sudah punya blokir terkunci di versi lain: versi ini akan ikut terkunci saat RKK-nya disimpan ulang */
  var taKunci=(A.rkk||[]).some(function(r){ return r.tahun===x.tahun && CBP[r.id]; });
  var vs=(A.rkk||[]).map(function(v){ return { id:v.id, tahun:v.tahun, posisi:v.posisi }; }), v=vs.filter(function(y){ return y.id===x.id; })[0];
  var p=periodeSezaman(v, vs, A.periods);
  if (!p) return '<span class="note">belum ada FA TA '+x.tahun+'</span>';
  var fa=A.periods.filter(function(q){ return q.periode===p; })[0], paguFa=fa?+fa.pagu:0, harap=(+x.pagu||0)-paguFa;
  var kc=x.id+'|'+p+'|'+paguFa+'|'+x.pagu, c=CB[kc];   /* dihitung ulang bila FA sezaman / pagu berubah */
  if (c===undefined){ CB[kc]=null; SB.blokirItem(x.id).then(function(m){ CB[kc]=Object.keys(m).reduce(function(a,k){ return a+(m[k].blokir||0); },0); var el=document.querySelector('[data-cekbl="'+x.id+'"]'); if (el) el.innerHTML=cekBlokirHtml(A,x); }).catch(function(){ CB[kc]=-1; var el=document.querySelector('[data-cekbl="'+x.id+'"]'); if (el) el.innerHTML=cekBlokirHtml(A,x); }); }
  if (c==null) return '<span class="note">menghitung…</span>';
  if (c<0) return '<span class="note">gagal dihitung</span>';
  var ks=CB['s|'+kc];   /* keselarasan detail tanpa blokir: RKK versi ini vs FA sezaman */
  if (ks===undefined){ CB['s|'+kc]=null; Promise.all([SB.anggaranItem(x.id), faPosisi(p)]).then(function(r){ CB['s|'+kc]=selisihRkkFa(r[0], r[1]).jumlah; var el=document.querySelector('[data-cekbl="'+x.id+'"]'); if (el) el.innerHTML=cekBlokirHtml(A,x); }).catch(function(){ CB['s|'+kc]=-1; }); }
  var masalah=p<x.posisi?'tidak ada FA selama versi ini berlaku (memakai FA '+tgl(p)+')':harap<0?'pagu FA '+tgl(p)+' lebih besar dari pagu RKK — FA sudah mengikuti revisi berikutnya':Math.abs(c-harap)>=1?'blokir Rp '+rp(c)+' ≠ RKK − FA Rp '+rp(harap):
    ks>0?ks+' detail tanpa blokir berbeda pagu dengan FA '+tgl(p)+' — FA kemungkinan dari revisi DIPA lain (unggah RKK revisinya)':'';
  var tombolTetap=isPengelola() && !taKunci && c!=null && c>=0 && !(p<x.posisi) && !(harap<0) && Math.abs(c-harap)<1
    ? '<br><button class="btn primary" type="button" data-bl-tetap="'+x.id+'" data-rev="'+(x.revisi==null?'?':x.revisi)+'" data-total="'+c+'" data-fa="'+p+'" data-selaras="'+(ks>0?ks:0)+'">Kunci blokir</button>' : '';
  return '<span class="pill '+(masalah?'st-warn':'st-good')+'"><i></i>'+(masalah?'Periksa':'Cocok')+' · belum dikunci</span>'+tombolTetap+'<br><span class="note">Rp '+rp(c)+' · FA '+tgl(p)+'</span>'+(masalah?'<br><span class="note cb-msl">'+esc(masalah)+'</span>':'');
}
/* sebelum menyimpan FA: pagu berubah dibanding FA sebelumnya tanpa RKK revisi baru di antaranya → tanya dulu */
function periksaUrutanFA(tg){
  return function(paguBaru, faDetail){
    var th=+String(tg).slice(0,4), ps=(BOOT.periods||[]).filter(function(p){ return +String(p.periode).slice(0,4)===th && p.periode<tg; });
    var lalu=ps.length?ps[ps.length-1]:null;
    return SB.anggaranVersi().then(function(vs){
      vs=vs.filter(function(v){ return v.tahun===th && v.posisi<=tg; });
      var rkk=vs.length?vs[vs.length-1]:null;
      var rkkBaru=lalu && vs.some(function(v){ return v.posisi>lalu.periode; });
      var alasan='';
      if (rkk && paguBaru>(+rkk.pagu||0)+0.5) alasan='Pagu FA ini (Rp '+rp(paguBaru)+') lebih besar dari pagu RKK yang berlaku (DIPA – Revisi ke '+(rkk.revisi_ke==null?'?':rkk.revisi_ke)+', Rp '+rp(rkk.pagu)+').';
      else if (lalu && Math.abs(paguBaru-(+lalu.pagu||0))>0.5 && !rkkBaru) alasan='Pagu FA berubah dari Rp '+rp(lalu.pagu)+' (posisi '+tgl(lalu.periode)+') menjadi Rp '+rp(paguBaru)+', padahal belum ada RKK revisi baru sejak tanggal itu.';
      if (alasan) return tanya({ judul:'DIPA tampaknya sudah direvisi', pesan:alasan+' Unggah dulu RKK revisi terbaru dengan tanggal posisi paling lambat '+tgl(tg)+', lalu unggah FA ini. Bila perubahan ini hanya buka/tambah blokir tanpa revisi DIPA, lanjutkan.', ya:'Tetap unggah FA', bahaya:false });
      /* total sama belum tentu versi DIPA sama: revisi bisa hanya menggeser antardetail — bandingkan per detail tanpa blokir */
      if (!rkk || !faDetail || !faDetail.length) return true;
      return Promise.all([SB.anggaranItem(rkk.id), SB.penetapanBlokir()]).then(function(rr){
        var rows=rr[0], pen=(rr[1]||{})[rkk.id];
        var h=selisihRkkFa(rows, faDetail); if (!h.jumlah) return pen ? awasiBlokirTetap(rkk, rows, faDetail) : true;
        var contoh=h.contoh.slice(0,5).map(function(c){ return c.kode+' '+c.uraian.slice(0,40)+': RKK '+(c.rkk==null?'—':'Rp '+rp(c.rkk))+', FA '+(c.fa==null?'—':'Rp '+rp(c.fa)); }).join('; ');
        return tanya({ judul:'FA ini tidak cocok dengan RKK yang berlaku', pesan:h.jumlah+' detail tanpa blokir berbeda pagu antara FA ini dan RKK DIPA – Revisi ke '+(rkk.revisi_ke==null?'?':rkk.revisi_ke)+' (mis. '+contoh+'). Kemungkinan DIPA sudah direvisi di SAKTI tetapi RKK revisinya belum diunggah — blokir per detail akan terhitung keliru. Unggah dulu RKK revisi terbaru (tanggal posisi = tanggal pengesahan, paling lambat '+tgl(tg)+'), lalu unggah FA ini.', ya:'Tetap unggah FA', bahaya:false });
      });
    }).catch(function(){ return true; });
  };
}
/* tombol di kartu aturan unit kerja: salin aturan TA lain & terapkan ke realisasi */
function ikatTombolAturan(){
  if ($('btnSalinAturan')) $('btnSalinAturan').onclick=function(){
    var b=this, dari=+b.dataset.dari, ke=+b.dataset.ke;
    tanya({ judul:'Salin aturan unit kerja ke TA '+ke+'?', pesan:'Semua aturan unit kerja TA '+dari+' disalin menjadi aturan TA '+ke+'. Setelah itu aturan TA '+ke+' bisa diubah tanpa memengaruhi data TA '+dari+'.', ya:'Salin', bahaya:false }).then(function(ya){
      if(!ya) return; b.disabled=true;
      SB.salinAturanUnit(dari,ke).then(function(r){ toast(r.pesan,'ok','Aturan unit kerja disalin'); S.admin=null; refresh(); })
        .catch(function(e){ b.disabled=false; toast(errMsg(e),'err','Gagal menyalin aturan'); });
    });
  };
  /* hasil ditampilkan lewat notifikasi: loadData memuat ulang halaman sehingga #mapMsg ikut hilang */
  var remap=function(scope,btn){ btn.disabled=true; $('mapMsg').textContent='Memproses…'; SB.terapkanUlang(scope,function(i,n,per){ if($('mapMsg')) $('mapMsg').textContent='Memproses posisi '+i+' dari '+n+' ('+tgl(per)+')…'; }).then(function(r){ toast(r.pesan||'Aturan unit kerja berhasil diterapkan.','ok','Aturan unit kerja diterapkan'); S.trend={}; S.cmp=null; if (DB && DB.periode) loadData(DB.periode); else if ($('mapMsg')) $('mapMsg').textContent=r.pesan||''; }).catch(function(e){ btn.disabled=false; $('mapMsg').textContent=errMsg(e); toast(errMsg(e),'err','Gagal menerapkan aturan'); }); };
  if ($('btnRemap')) $('btnRemap').onclick=function(){ remap('terbaru',this); };
  if ($('btnRemapAll')) $('btnRemapAll').onclick=function(){ var btn=this; var th=(BOOT.periods.length?BOOT.periods[BOOT.periods.length-1].periode:'').slice(0,4); tanya({ judul:'Terapkan ke semua posisi TA '+th+'?', pesan:'Aturan terbaru akan diterapkan ke semua posisi data tahun anggaran '+th+'. Data tahun anggaran sebelumnya tidak ikut diubah.', ya:'Terapkan', bahaya:false }).then(function(ya){ if(ya) remap('semua',btn); }); };
}
/* Konsol Super admin → Aturan Unit Kerja (TA dipilih di konsol) */
export function renderAturanUnit(){
  var A0=ensureAdmin(); if (!A0) return '<div class="loading">Memuat aturan unit kerja…</div>';
  var A=Object.assign({},A0,{ periods:A0.periods.filter(function(p){ return +String(p.periode).slice(0,4)===BOOT.ta; }), rkk:(A0.rkk||[]).filter(function(v){ return v.tahun===BOOT.ta; }) });
  setTimeout(function(){ ikatAturan(); ikatTombolAturan(); },0);
  return '<div class="page-sec grid">'+card('k-rule','Aturan unit kerja TA '+BOOT.ta,'Menentukan Fakultas/unit Rektorat setiap sub komponen. Unggah RKK ditolak bila ada anggaran yang tidak punya unit.',aturanHtml(A,String(BOOT.ta)))+'</div>';
}
/* versi berblokir TETAP: pagu FA per kelompok berblokir harus = RKK − blokir tetap; beda = blokir di SAKTI berubah
   (buka/tambah blokir). Angka tetap TIDAK diubah otomatis — Admin Utama meninjau & mengoreksi di Belanja Redesain. */
function awasiBlokirTetap(rkk, rows, fa){
  return SB.blokirTetap(rkk.id).then(function(t){
    var g={}, k=function(r){ return [r.prog,r.kro,r.ro,r.sub,r.akun].join('|'); };
    rows.forEach(function(r){ var x=g[k(r)]=g[k(r)]||{ rkk:0, bl:0, fa:0, bintang:false, nama:r.sub+' · '+r.akun }; x.rkk+=+r.jumlah||0; x.bl+=t[r.id]||0; if (r.blokir||t[r.id]) x.bintang=true; });
    fa.forEach(function(f){ var x=g[k(f)]; if (x) x.fa+=+f.pagu||0; });
    var beda=Object.keys(g).map(function(key){ return g[key]; }).filter(function(x){ return x.bintang && Math.abs((x.rkk-x.bl)-x.fa)>0.5; });
    if (!beda.length) return true;
    return tanya({ judul:'Blokir di SAKTI tampaknya berubah', bahaya:false, ya:'Lanjutkan unggah FA',
      pesan:beda.length+' kelompok berblokir punya pagu FA berbeda dari "RKK − blokir tetap" (mis. '+beda.slice(0,4).map(function(x){ return x.nama+': FA Rp '+rp(x.fa)+', seharusnya Rp '+rp(x.rkk-x.bl); }).join('; ')+
        '). Angka blokir TETAP tidak diubah otomatis. Bila di SAKTI ada buka/tambah blokir, koreksi di Belanja Redesain (tampilan DIPA, pilih detail → Blokir) dengan alasan.' });
  }).catch(function(){ return true; });
}
/* daftar versi RKK yang tersimpan */
function rkkHtml(A){
  var v=(A.rkk||[]).slice().reverse();
  if (!v.length) return '<div class="empty">Belum ada RKK lengkap yang tersimpan. Unggah file "Rincian Kertas Kerja Satker" dari SAKTI lewat formulir di atas.</div>';
  return '<div class="tbl"><table><thead><tr><th>Revisi DIPA</th><th>Posisi</th><th>TA</th><th>Diunggah</th><th>File</th><th class="n">Item</th><th class="n">Pagu (termasuk blokir)</th><th class="n">Item blokir</th><th>Blokir</th><th></th></tr></thead><tbody>'+
    v.map(function(x){ return '<tr><td class="nowrap">Revisi ke <input type="number" class="us-in" style="width:64px" min="0" max="999" step="1" inputmode="numeric" value="'+(x.revisi==null?'':x.revisi)+'" data-revrkk="'+x.id+'" aria-label="Nomor revisi DIPA posisi '+tgl(x.posisi)+'"></td><td><b>'+tgl(x.posisi)+'</b></td><td>'+x.tahun+'</td><td>'+esc(x.diunggah)+'<br><span class="note">'+esc(x.pengunggah)+'</span></td><td>'+esc(x.file)+'</td><td class="n">'+rp(x.item)+'</td><td class="n">'+rp(x.pagu)+'</td><td class="n">'+rp(x.blokir)+'</td><td class="cb-cell" data-cekbl="'+x.id+'">'+cekBlokirHtml(A,x)+'</td><td><button class="btn" type="button" data-delrkk="'+x.posisi+'" data-th="'+x.tahun+'">Hapus</button></td></tr>'; }).join('')+
    '</tbody></table></div>';
}
/* pratinjau rapikan arsip per tahun anggaran lama (sebelum tahun data terbaru) */
var KB_PER_BARIS=0.65; /* ukuran rata-rata satu baris realisasi beserta indeksnya (terukur ±0,65 KB) */
function arsipHtml(A,thAktif){
  /* hanya TA sesi; dapat dirapikan setelah TA itu berakhir (lewat 31 Desember WIT) */
  var th=+thAktif, ps=A.periods.slice();
  var catatan='<p class="note">Untuk tahun anggaran yang sudah selesai, posisi terakhir di setiap bulan (termasuk posisi akhir Desember) disisakan; posisi lain di tahun itu dihapus permanen. Rapikan TA lama lewat sesi tahun itu (pilih tahun di halaman Masuk).</p>';
  if (!BOOT.taLewat) return '<div class="empty">TA '+th+' masih berjalan. Arsip TA '+th+' dapat dirapikan setelah tahun anggaran berakhir (mulai 1 Januari '+(th+1)+').</div>'+catatan;
  if (!ps.length) return '<div class="empty">Belum ada data realisasi TA '+th+'.</div>'+catatan;
  var akhir={};
  ps.forEach(function(p){ var m=String(p.periode).slice(0,7); if(!akhir[m]||p.periode>akhir[m]) akhir[m]=p.periode; });
  var sisa=Object.keys(akhir).length, hapus=ps.filter(function(p){ return akhir[String(p.periode).slice(0,7)]!==p.periode; });
  var baris=hapus.reduce(function(a,p){ return a+(+p.jumlah||0); },0), mb=baris*KB_PER_BARIS/1024;
  return '<div class="tbl"><table><thead><tr><th>Tahun anggaran</th><th class="n">Posisi tersimpan</th><th class="n">Disisakan (akhir bulan)</th><th class="n">Akan dihapus</th><th class="n">Perkiraan ruang dihemat</th><th></th></tr></thead><tbody>'+
    '<tr><td><b>TA '+th+'</b></td><td class="n">'+ps.length+'</td><td class="n">'+sisa+'</td><td class="n">'+hapus.length+' posisi · '+rp(baris)+' baris</td><td class="n">± '+mb.toLocaleString('id-ID',{maximumFractionDigits:1})+' MB</td><td>'+
      (hapus.length?'<button class="btn" type="button" data-arsip="'+th+'" data-n="'+hapus.length+'" data-sisa="'+sisa+'">Rapikan TA '+th+'</button>':'<span class="note">Sudah rapi</span>')+'</td></tr>'+
    '</tbody></table></div>'+catatan;
}
function bindKelolaData(){
  ikatAturan();
  if (!$('btnUp')) return;
  [].forEach.call(document.querySelectorAll('[data-revrkk]'),function(el){ el.onchange=function(){
    var n=el.value.trim();
    if (!/^\d{1,3}$/.test(n)){ toast('Nomor revisi harus angka 0–999.','err','Belum tersimpan'); return; }
    el.disabled=true;
    SB.aturRevisiVersi(+el.dataset.revrkk,+n).then(function(){ el.disabled=false; S.admin=null; lupakanAnggaran(); toast('Label versi menjadi "DIPA – Revisi ke '+n+'".','ok','Nomor revisi disimpan'); })
      .catch(function(e){ el.disabled=false; toast(errMsg(e),'err','Gagal menyimpan nomor revisi'); });
  }; });
  [].forEach.call(document.querySelectorAll('[data-delrkk]'),function(b){ b.onclick=function(){
    tanya({ judul:'Hapus RKK TA '+b.dataset.th+' posisi '+tgl(b.dataset.delrkk)+'?', pesan:'Versi RKK ini dihapus dari Monev Anggaran. Pemetaan sumber dana tidak ikut berubah.', ya:'Hapus' }).then(function(ya){
      if(!ya) return; b.disabled=true;
      SB.hapusRKK(b.dataset.delrkk, b.dataset.th).then(function(r){ toast(r.pesan,'ok','RKK dihapus'); S.admin=null; lupakanAnggaran(); refresh(); }).catch(function(e){ b.disabled=false; toast(errMsg(e),'err','Gagal menghapus RKK'); });
    });
  }; });
  [].forEach.call(document.querySelectorAll('[data-arsip]'),function(b){ b.onclick=function(){
    var y=+b.dataset.arsip;
    tanya({ judul:'Rapikan arsip TA '+y+'?', pesan:b.dataset.n+' posisi data TA '+y+' akan dihapus permanen. Yang disisakan: '+b.dataset.sisa+' posisi akhir bulan. Tindakan ini tidak bisa dibatalkan.', ya:'Rapikan arsip' }).then(function(ya){
      if(!ya) return; b.disabled=true;
      SB.rapikanArsip(y).then(function(r){ toast(r.pesan,'ok','Arsip dirapikan'); S.admin=null; S.trend={}; S.cmp=null; reboot(); })
        .catch(function(e){ b.disabled=false; toast(errMsg(e),'err','Gagal merapikan arsip'); });
    });
  }; });
  var today=new Date(Date.now()-new Date().getTimezoneOffset()*6e4).toISOString().slice(0,10);
  $('upTgl').value=today;
  $('upTahun').value=BOOT.ta||new Date().getFullYear();
  $('upJenis').onchange=function(){ var rkk=this.value==='RKK'; $('upTahunWrap').hidden=!rkk; $('upRevisiWrap').hidden=!rkk; $('upTotalWrap').hidden=!rkk; };
  $('upTotal').oninput=function(){ var d=this.value.replace(/\D/g,''); this.value=d?new Intl.NumberFormat('id-ID').format(+d):''; };

  $('btnUp').onclick=doUpload;
  [].forEach.call(document.querySelectorAll('[data-delp]'),function(b){ b.onclick=function(){
    tanya({ judul:'Hapus data posisi '+tgl(b.dataset.delp)+'?', pesan:'Seluruh data realisasi pada tanggal posisi ini akan dihapus. Tindakan ini tidak bisa dibatalkan.', ya:'Hapus' }).then(function(ya){
      if(!ya) return;
      b.disabled=true; SB.hapusPeriode(b.dataset.delp).then(function(r){ toast(r.pesan,'ok','Data posisi dihapus'); reboot(); }).catch(function(e){ b.disabled=false; toast(errMsg(e),'err','Gagal menghapus data posisi'); });
    });
  }; });

}
/* kotak status di bawah formulir unggah: 'busy' (sedang diproses), 'ok', 'err' */
function upStatus(type,text){
  var m=$('upMsg'); if(!m) return;
  m.className='status-box s-'+type; m.hidden=false;
  m.innerHTML=(type==='busy'?'<span class="spin" aria-hidden="true"></span>':'')+'<span></span>';
  m.lastChild.textContent=text;
}
function upButton(busy){
  var b=$('btnUp'); if(!b) return;
  b.disabled=busy; b.innerHTML=busy?'<span class="spin" aria-hidden="true"></span>Memproses…':'Unggah &amp; proses';
}
function upGagal(text){
  upButton(false); upStatus('err',text);
  toast(String(text).split('\n')[0],'err','Unggahan gagal');
}
/* hasil sukses ditampilkan di jendela tersendiri: halaman Kelola Data dimuat ulang setelah unggah sehingga kotak status ikut hilang */
function upBerhasil(r, namaFile){
  var daftar=function(judul,isi){ return isi&&isi.length?'<div class="done-list"><b>'+esc(judul)+' ('+isi.length+')</b><ul>'+isi.map(function(x){return '<li>'+esc(x)+'</li>';}).join('')+'</ul></div>':''; };
  /* tetap berhasil tersimpan, tetapi ada selisih total / catatan yang perlu dicek admin */
  var perluCek=(r.peringatan&&r.peringatan.length) || /PERHATIAN|belum punya sumber dana/.test(r.pesan||'');
  openModal(notifHtml(perluCek?'warn':'ok', perluCek?'Unggahan tersimpan — mohon diperiksa':'Unggahan berhasil', r.pesan||'File berhasil diproses.',
    '<p class="note" style="margin:0">'+esc(namaFile)+'</p>'+daftar('Sub komponen baru dibanding posisi sebelumnya',r.subBaru)+daftar('Catatan pembacaan',r.peringatan)));
}
function doUpload(){
  var f=$('upFile').files[0], jenis=$('upJenis').value, tg=$('upTgl').value, tahun=parseInt($('upTahun').value,10), revisi=$('upRevisi')?$('upRevisi').value.trim():'';
  if (!f){ upStatus('err','Pilih file Excel terlebih dahulu.'); return; }
  if (!tg){ upStatus('err', jenis==='RKK'?'Isi tanggal posisi RKK (tanggal RKK diunduh dari SAKTI).':'Isi tanggal posisi data.'); return; }
  if (jenis==='RKK' && !(tahun>=2000 && tahun<=2100)){ upStatus('err','Isi tahun anggaran RKK, misalnya '+new Date().getFullYear()+'.'); return; }
  /* Tahun Anggaran sesi: unggahan harus untuk tahun yang sedang dibuka agar data antar tahun tidak tercampur */
  var thData=jenis==='RKK'?tahun:parseInt(String(tg).slice(0,4),10);
  if (BOOT.ta && thData!==BOOT.ta){ upStatus('err','Sesi ini dibuka untuk TA '+BOOT.ta+', sedangkan data yang diunggah TA '+thData+'. Keluar lalu pilih TA '+thData+' di halaman Masuk, kemudian unggah lagi.'); return; }
  if (BOOT.taTutup && !isPengelola()){ upStatus('err','TA '+BOOT.ta+' sudah ditutup (tutup buku 31 Desember '+BOOT.ta+'). Hanya Admin Utama yang dapat mengunggah data TA yang sudah ditutup.'); return; }
  var totalSakti=jenis==='RKK'?$('upTotal').value.replace(/\D/g,''):'';
  if (jenis==='RKK' && !totalSakti){ upStatus('err','Isi total pagu RKK sesuai layar SAKTI (mis. 49.385.981.000). Unggahan hanya diterima bila total file sama persis.'); return; }
  if (jenis==='RKK' && revisi!=='' && !(/^\d{1,3}$/.test(revisi))){ upStatus('err','Nomor revisi DIPA harus angka 0–999, atau kosongkan agar dihitung otomatis.'); return; }
  if (typeof XLSX==='undefined'){ upGagal('Pembaca Excel gagal dimuat. Periksa koneksi internet lalu muat ulang halaman.'); return; }
  upButton(true); upStatus('busy','Memeriksa usulan revisi yang sedang berjalan…');
  cekUsulanBerjalan(jenis, jenis==='RKK'?tahun:parseInt(String(tg).slice(0,4),10)).then(function(lanjut){
    if (!lanjut){ upButton(false); var m=$('upMsg'); if(m) m.hidden=true; return; }
    bacaDanUnggah(f, jenis, tg, tahun, revisi, totalSakti?+totalSakti:null);
  });
}
/* Peringatan sebelum unggah: RKK baru membuat usulan draf/diajukan/dikembalikan tidak dapat dikirim
   atau disetujui (basis DIPA berubah); realisasi baru diperiksa ulang saat usulan diajukan disetujui. */
var ST_USULAN={draf:'Draf',diajukan:'Diajukan',dikembalikan:'Dikembalikan'};
function cekUsulanBerjalan(jenis, tahun){
  var st=jenis==='RKK'?['draf','diajukan','dikembalikan']:['diajukan'];
  return SB.usulanDaftar().then(function(l){
    var ada=l.filter(function(u){ return u.histori && u.tahun===tahun && st.indexOf(u.status)>=0; });
    if (!ada.length) return true;
    var daftar=ada.map(function(u){ return '#'+u.id+' '+(u.judul||'')+' ('+(u.unit||u.kategori||'Seluruh satker')+') — '+ST_USULAN[u.status]; }).join('; ');
    var pesan=jenis==='RKK'
      ? 'Masih ada usulan revisi TA '+tahun+' yang berjalan: '+daftar+'. Setelah RKK baru diunggah, usulan tersebut tidak dapat dikirim atau disetujui karena basis DIPA berubah dan harus dibentuk ulang dari Status Histori. Lanjutkan bila RKK ini memang hasil revisi yang sudah ditetapkan di SAKTI.'
      : 'Masih ada usulan revisi yang sedang diperiksa: '+daftar+'. Data realisasi baru ikut diperiksa saat usulan disetujui; detail yang realisasinya naik melebihi nilai usulan akan membuat persetujuan ditolak dan usulan harus dikembalikan. Sebaiknya validasi usulan lebih dulu.';
    return tanya({ judul:'Ada usulan revisi yang berjalan', pesan:pesan, ya:'Tetap unggah' });
  }).catch(function(){ return true; });
}
function bacaDanUnggah(f, jenis, tg, tahun, revisi, totalSakti){
  upStatus('busy','Membaca file '+f.name+'…');
  var rd=new FileReader();
  rd.onerror=function(){ upGagal('File tidak bisa dibaca dari perangkat.'); };
  rd.onload=function(e){
    try{
      var wb=XLSX.read(new Uint8Array(e.target.result),{type:'array'});
      var rowsX=XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]],{header:1,raw:true,defval:''}).map(function(r){ var k=r.length; while(k>0&&r[k-1]==='') k--; return r.slice(0,k); });
      upStatus('busy','Memproses '+rp(rowsX.length)+' baris di server… Mohon tunggu, jangan tutup halaman ini.');
      SB.unggah(jenis,tg,f.name,rowsX,tahun,jenis==='RKK'?revisi:null,totalSakti,jenis==='RKK'?null:periksaUrutanFA(tg)).then(function(r){
        if (r && r.batal){ upButton(false); upStatus('err','Unggahan FA dibatalkan. Unggah RKK revisi terbaru terlebih dahulu, lalu unggah FA ini.'); return; }
        upButton(false); upStatus('ok',r.pesan||'File berhasil diproses.');
        var inp=$('upFile'); if(inp) inp.value='';
        upBerhasil(r, f.name);
        S.admin=null; S.trend={}; S.cmp=null;
        if (jenis==='RKK'){ lupakanAnggaran(); refresh(); } else reboot(r.periode, true);
      }).catch(function(x){ upGagal('Gagal mengunggah: '+errMsg(x)); });
    } catch(ex){ upGagal('File tidak bisa dibaca: '+ex.message+'. Pastikan file adalah ekspor Excel dari SAKTI.'); }
  };
  rd.readAsArrayBuffer(f);
}

/* ================= Kelola Pengguna: daftar & hak akses (khusus super admin) ================= */
export function renderKelolaUser(){
  var A=ensureAdmin(); if (!A) return '<div class="loading">Memuat data admin…</div>';
  var units={Fakultas:{},Rektorat:{}}; A.rules.forEach(function(r){ if(r[4]) (units[r[4]]=units[r[4]]||{})[r[5]]=1; });
  var peranName=NAMA_PERAN, HAK_PENDEK={usulan:'Usulan',satker:'Seluruh satker',periksa:'Periksa usulan',setujui:'Setujui',sakti:'SAKTI',periode:'Periode',blokir:'Blokir',unggah:'Kelola Data',berita:'Berita'};
  var cakupanUser=function(u){ var p=String(u[1]).toUpperCase(), hak=u[8]||[];
    if (p==='UNIT') return u[2]?esc(u[2])+(u[3]?' › '+esc(u[3]):' (semua)'):'—';
    if (p==='SUPERADMIN'||p==='UTAMA') return 'Seluruh satker';
    if (hak.indexOf('satker')>=0) return 'Seluruh satker<br><span class="note">usulan: semua unit</span>';
    if (hak.indexOf('usulan')>=0||hak.indexOf('periksa')>=0) return 'Seluruh satker<br><span class="note">'+(hak.indexOf('usulan')>=0?'usulan':'periksa')+': '+(u[2]?esc(u[2])+(u[3]?' › '+esc(u[3]):' (semua)'):'semua unit')+'</span>';
    return 'Seluruh satker <span class="note">(baca)</span>'; };
  var hakUser=function(u){ var p=String(u[1]).toUpperCase(), hak=u[8]||[];
    if (u[9]) return '<br><span class="pill st-info ag-bl"><i></i>Disposisi: '+esc(namaTahap(u[9]))+'</span>'+((p==='PERENCANAAN'||p==='KATIM')&&hak.length?'<br><span class="note">'+hak.map(function(h){ return HAK_PENDEK[h]||h; }).join(' · ')+'</span>':'');
    if (p==='SUPERADMIN') return '<br><span class="note">Pengaturan sistem</span>';
    if (p==='UTAMA') return '<br><span class="note">Semua fitur anggaran · persetujuan usulan</span>';
    if (p!=='PERENCANAAN'&&p!=='KATIM'&&p!=='ADMIN') return p==='PIMPINAN'?'<br><span class="note">Baca saja</span>':'';
    return '<br><span class="note">'+(hak.length?hak.map(function(h){ return HAK_PENDEK[h]||h; }).join(' · '):'Baca saja')+'</span>'; };
  var emailSaya=sess().email;
  var users='<div class="tbl"><table><thead><tr><th>Email / nama pengguna</th><th>Peran</th><th>Cakupan</th><th>Masuk dengan</th><th>Status</th><th>Keterangan</th><th></th></tr></thead><tbody>'+
    A.users.map(function(u){ var aktif=/^(YA|Y|TRUE|AKTIF|1)$/i.test(u[4]), sendiri=u[0]===emailSaya;
      /* akun sendiri tidak diubah di sini (peran/status dijaga database); sandi sendiri lewat menu akun → Ubah sandi */
      var aksi=sendiri?'<td class="row-actions"><span class="pill st-info"><i></i>Akun Anda</span></td>':
        '<td class="row-actions"><button class="btn" type="button" data-edit="'+u[6]+'">Ubah</button><button class="btn" type="button" data-act="'+u[6]+'" data-on="'+(aktif?0:1)+'">'+(aktif?'Nonaktifkan':'Aktifkan')+'</button><button class="btn" type="button" data-del="'+u[6]+'" data-email="'+esc(u[0])+'">Hapus</button></td>';
      return '<tr><td>'+esc(u[0])+'</td><td><b>'+esc(peranName[String(u[1]).toUpperCase()]||u[1])+'</b>'+hakUser(u)+'</td><td>'+cakupanUser(u)+'</td><td>'+loginWay(u)+'</td><td><span class="pill '+(aktif?'st-good':'st-crit')+'"><i></i>'+(aktif?'Aktif':'Nonaktif')+'</span></td><td>'+esc(u[5])+'</td>'+aksi+'</tr>'; }).join('')+'</tbody></table></div>';
  var form='<h3 class="eyebrow" style="margin:18px 0 8px" id="uFormTitle">Tambah pengguna</h3><div class="form"><input type="hidden" id="uRow">'+
    '<label class="f" for="uEmail">Email pengguna<input type="text" id="uEmail" placeholder="nama@kampus.ac.id"></label>'+
    '<label class="f" for="uPassword" id="uPasswordWrap"><span id="uPwLabel">Kata sandi awal</span><span class="pw-wrap"><input type="password" id="uPassword" placeholder="Minimal 8 karakter" autocomplete="new-password">'+
      '<button type="button" class="icon pw-eye" id="uPwEye" aria-label="Tampilkan kata sandi" aria-pressed="false" title="Tampilkan kata sandi">'+IC_EYE+'</button></span></label>'+
    '<label class="f" for="uPeran">Peran<select id="uPeran"><option value="UNIT">Admin fakultas/unit</option><option value="PERENCANAAN">Admin perencanaan</option><option value="KATIM">Ketua Tim Perencanaan</option><option value="UTAMA">Admin Utama</option><option value="ADMIN">Admin keuangan</option><option value="PIMPINAN">Pimpinan</option></select></label>'+
    '<label class="f" for="uJab" id="uJabWrap">Jabatan disposisi<select id="uJab"><option value="">— tidak ikut disposisi —</option>'+JABATAN.map(function(j){ return '<option value="'+j[0]+'">'+esc(j[1])+'</option>'; }).join('')+'</select></label>'+
    '<label class="f" for="uKat"><span id="uKatLbl">Kategori</span><select id="uKat"><option value="" id="uKatSemua">Semua unit</option><option value="Fakultas">Fakultas</option><option value="Rektorat">Rektorat</option></select></label>'+
    '<label class="f" for="uUnit">Unit<select id="uUnit"></select></label>'+
    '<fieldset class="u-hak" id="uHakWrap" style="grid-column:1/-1"><legend>Hak akses <span class="note">— tanpa centang = baca saja</span></legend>'+
      HAK.map(function(h){ return '<label class="u-hak-i"><input type="checkbox" data-hak="'+h[0]+'"> '+esc(h[1])+'</label>'; }).join('')+
      '<p class="note" style="margin:6px 0 0">Cakupan (Kategori/Unit di atas) berlaku untuk hak <b>Membuat usulan</b> dan <b>Memeriksa usulan fakultas</b>: operator hanya menerima usulan dari unit dalam cakupannya (kosong = semua unit). Persetujuan usulan hanya oleh Super admin.</p></fieldset>'+
    '<label class="f" for="uKet">Keterangan<input type="text" id="uKet" placeholder="Jabatan / catatan"></label>'+
    '<p class="note" style="grid-column:1/-1;margin:0" id="uPwNote">Saat mengubah pengguna (tombol <b>Ubah</b>), isi kolom kata sandi hanya bila ingin menggantinya — kosongkan untuk mempertahankan kata sandi lama. Sampaikan kata sandi baru langsung kepada pengguna.</p>'+
    '<div class="tools"><button class="btn primary" type="button" id="btnSaveUser">Buat pengguna baru</button><button class="btn" type="button" id="btnClearUser">Kosongkan</button></div></div><div id="userMsg" class="note" style="margin-top:8px"></div>';
  setTimeout(function(){ bindKelolaUser(units); },0);
  return '<div class="page-sec grid">'+card('k-user','Pengguna & hak akses','Admin perencanaan, Ketua Tim Perencanaan, Admin keuangan, dan Pimpinan membaca seluruh satker; Ketua Tim otomatis memegang tahap disposisi Ketua Tim; menambah/mengubah data hanya sesuai hak yang dicentang. Admin fakultas/unit hanya melihat dan merevisi unitnya.',users+form)+'</div>';
}
function bindKelolaUser(units){
  if (!$('uPeran')) return;
  [].forEach.call(document.querySelectorAll('[data-del]'),function(b){ b.onclick=function(){
    tanya({ judul:'Hapus akun '+b.dataset.email+'?', pesan:'Pengguna ini tidak akan bisa masuk lagi. Tindakan ini tidak bisa dibatalkan.', ya:'Hapus akun' }).then(function(ya){
      if(!ya) return;
      b.disabled=true; SB.hapusPengguna(b.dataset.del).then(function(r){ toast(r.pesan,'ok','Akun dihapus'); S.admin=null; refresh(); }).catch(function(e){ b.disabled=false; toast(errMsg(e),'err','Gagal menghapus akun'); });
    });
  }; });
  var fillUnits=function(sel){ var k=$('uKat').value; if (!k){ $('uUnit').innerHTML='<option value="">—</option>'; return; } $('uUnit').innerHTML='<option value="">Semua '+k+'</option>'+Object.keys(units[k]||{}).sort(function(a,b){var ia=FAK_ORDER.indexOf(a),ib=FAK_ORDER.indexOf(b);if(ia>=0&&ib>=0)return ia-ib;return a<b?-1:1;}).map(function(u){return '<option'+(u===sel?' selected':'')+'>'+esc(u)+'</option>';}).join(''); };
  var hakCentang=function(){ return [].filter.call(document.querySelectorAll('[data-hak]'),function(x){ return x.checked; }).map(function(x){ return x.dataset.hak; }); };
  var aturHak=function(l){ [].forEach.call(document.querySelectorAll('[data-hak]'),function(x){ x.checked=l.indexOf(x.dataset.hak)>=0; }); };
  /* UNIT: kategori/unit = cakupan data; Admin perencanaan/keuangan: hak + cakupan usulan; Pimpinan: baca saja */
  var peranChange=function(){
    var p=$('uPeran').value, unit=p==='UNIT', staf=p==='PERENCANAAN'||p==='KATIM'||p==='ADMIN', hak=hakCentang();
    var cakUsulan=staf && (hak.indexOf('usulan')>=0||hak.indexOf('periksa')>=0) && hak.indexOf('satker')<0;
    $('uHakWrap').hidden=!staf;
    $('uJabWrap').hidden=!(p==='PIMPINAN'||p==='PERENCANAAN'); if ($('uJabWrap').hidden) $('uJab').value=p==='KATIM'?'KATIM':'';   /* Ketua Tim: tahap disposisi Ketua Tim otomatis */
    $('uKatSemua').hidden=unit; $('uKatSemua').disabled=unit;
    if (unit && !$('uKat').value){ $('uKat').value='Fakultas'; fillUnits(''); }
    $('uKatLbl').textContent=unit?'Kategori':'Cakupan usulan';
    $('uKat').disabled=!(unit||cakUsulan); $('uUnit').disabled=!(unit||cakUsulan)||!$('uKat').value;
  };
  [].forEach.call(document.querySelectorAll('[data-hak]'),function(x){ x.onchange=function(){
    if (x.dataset.hak==='satker' && x.checked) aturHak(hakCentang().concat('usulan'));
    if (x.dataset.hak==='usulan' && !x.checked) aturHak(hakCentang().filter(function(h){ return h!=='satker'; }));
    peranChange(); }; });
  $('uKat').onchange=function(){ fillUnits(''); peranChange(); };
  $('uPeran').onchange=function(){ if (!$('uRow').value){ var p=$('uPeran').value; aturHak(HAK_AWAL[p]||[]); if ((p==='PERENCANAAN'||p==='KATIM'||p==='ADMIN')){ $('uKat').value=''; fillUnits(''); } } peranChange(); };
  fillUnits(''); peranChange();
  var lihatSandi=function(on){
    var b=$('uPwEye'); $('uPassword').type=on?'text':'password';
    b.innerHTML=on?IC_EYE_OFF:IC_EYE; b.setAttribute('aria-pressed',on?'true':'false');
    b.setAttribute('aria-label',on?'Sembunyikan kata sandi':'Tampilkan kata sandi'); b.title=b.getAttribute('aria-label');
  };
  $('uPwEye').onclick=function(){ lihatSandi($('uPassword').type==='password'); };
  var mode=function(){
    var edit=!!$('uRow').value, sendiri=edit && $('uEmail').value===sess().email;
    $('uEmail').readOnly=edit; $('uPassword').value=''; lihatSandi(false);
    /* akun sendiri diganti lewat menu Ubah sandi (perlu sesi pemiliknya) */
    $('uPasswordWrap').hidden=sendiri;
    $('uPwLabel').textContent=edit?'Kata sandi baru (opsional)':'Kata sandi awal';
    $('uPassword').placeholder=edit?'Kosongkan bila tidak diganti':'Minimal 8 karakter';
    $('btnSaveUser').textContent=edit?'Simpan perubahan':'Buat pengguna baru';
  };
  var clear=function(){ $('uRow').value=''; $('uEmail').value=''; $('uPassword').value=''; $('uKet').value=''; $('uJab').value=''; $('uPeran').value='UNIT'; $('uKat').value='Fakultas'; aturHak([]); fillUnits(''); peranChange(); mode(); $('uFormTitle').textContent='Tambah pengguna'; };
  $('btnClearUser').onclick=clear;
  mode();
  [].forEach.call(document.querySelectorAll('[data-edit]'),function(b){ b.onclick=function(){
    var u=S.admin.users.filter(function(x){return String(x[6])===b.dataset.edit;})[0]; if(!u) return;
    $('uRow').value=u[6]; $('uEmail').value=u[0]; $('uPeran').value=String(u[1]).toUpperCase(); $('uKat').value=u[2]||(String(u[1]).toUpperCase()==='UNIT'?'Fakultas':''); fillUnits(u[3]); $('uKet').value=u[5]; $('uJab').value=u[9]||''; aturHak(u[8]||[]); peranChange(); mode();
    $('uFormTitle').textContent='Ubah pengguna '+u[0];
  }; });
  [].forEach.call(document.querySelectorAll('[data-act]'),function(b){ b.onclick=function(){
    b.disabled=true; SB.aktifkan(b.dataset.act, b.dataset.on==='1').then(function(r){ toast(r.pesan,'ok'); S.admin=null; refresh(); }).catch(function(e){ b.disabled=false; toast(errMsg(e),'err'); });
  }; });
  /* nilai yang dikirim: kategori kosong = semua unit; hak hanya untuk Admin perencanaan/keuangan */
  var kat=function(){ return $('uKat').disabled?'':$('uKat').value; };
  var hakSimpan=function(){ var p=$('uPeran').value; return p==='PERENCANAAN'||p==='KATIM'||p==='ADMIN'?hakCentang():[]; };
  $('btnSaveUser').onclick=function(){
    var btn=this, edit=!!$('uRow').value;
    btn.disabled=true; $('userMsg').textContent=edit?'Menyimpan…':'Membuat akun…';
    var selesai=function(r){ toast(r.pesan,'ok'); S.admin=null; refresh(); };
    var gagal=function(e){ btn.disabled=false; $('userMsg').textContent=errMsg(e); toast(errMsg(e),'err'); };
    if (edit){
      var id=$('uRow').value, sandiBaru=$('uPasswordWrap').hidden?'':$('uPassword').value;
      if (sandiBaru && sandiBaru.length<8){ gagal(new Error('Kata sandi baru minimal 8 karakter, atau kosongkan bila tidak diganti.')); return; }
      SB.simpanPengguna(id,$('uPeran').value,kat(),$('uUnit').value,$('uKet').value,hakSimpan(),$('uJab').value).then(function(r){
        if (!sandiBaru) return r;
        $('userMsg').textContent='Mengganti kata sandi…';
        return SB.aturSandi(id,sandiBaru).then(function(){ return { ok:true, pesan:'Pengguna disimpan dan kata sandinya diganti.' }; });
      }).then(selesai).catch(gagal);
      return;
    }
    var email=$('uEmail').value.trim(), pass=$('uPassword').value;
    if (!email){ gagal(new Error('Isi email pengguna.')); return; }
    if (pass.length<8){ gagal(new Error('Kata sandi minimal 8 karakter.')); return; }
    SB.buatPengguna(email,pass,$('uPeran').value,kat(),$('uUnit').value,$('uKet').value,hakSimpan(),$('uJab').value).then(function(r){ clear(); selesai(r); }).catch(gagal);
  };
}
function loginWay(u){
  var dom=(S.admin&&S.admin.domain||'').toLowerCase(), kampus=dom && u[0].slice(-(dom.length+1))==='@'+dom;
  var parts=[]; if(kampus) parts.push('Google kampus'); if(u[7]) parts.push('Kata sandi');
  return parts.length?esc(parts.join(' + ')):'<span class="neg">Belum bisa masuk — beri kata sandi</span>';
}

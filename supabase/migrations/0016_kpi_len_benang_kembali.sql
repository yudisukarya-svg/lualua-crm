-- KPI Len: tambah "Benang kembali & boros ≤10%" (Des 2026).
-- (1) Setiap benang yang dibawa tukang harus ditutup final (sisa benang kembali) ≤1 hari kerja setelah SO dikirim.
-- (2) Penutupan akhir: pemborosan (yarn_pengembalian.persen) maksimal 10%.
-- Bagian "setoran sebelum kirim" dipindah dari KPI Distribusi ke KPI baru ini.
-- Patch dijalankan di atas 0014 (mengganti blok di kpi_items & menambah keterangan di kpi_auto).
do $$
declare d text; a int; b int; blk text;
begin
  select pg_get_functiondef('public.kpi_items(date)'::regprocedure) into d;
  a := strpos(d, $m$select 'Len', 'Distribusi & setoran benang tercatat', 'setoran_sebelum_kirim',$m$);
  b := strpos(d, $m$select 'Len', 'Cek fisik benang mingguan', 'Cek fisik benang mingguan',$m$);
  if a = 0 or b = 0 or b < a then raise exception 'marker tidak ketemu'; end if;
  blk := $blk$select 'Len', 'Benang kembali & boros ≤10%', 'benang_kembali',
    x.so || ' · ' || coalesce(d.tukang, '') || ' #' || d.id,
    exists (select 1 from yarn_pengembalian p where p.dist_id = d.id and p.is_final
            and (p.created_at at time zone 'Asia/Makassar')::date <= kpi_tambah_hk(x.fs, 1)),
    'Benang ' || coalesce(l.nama, '') || ' ' || coalesce(l.warna, '') || ' di ' || coalesce(d.tukang, '') || ' · SO dikirim ' || to_char(x.fs, 'DD Mon')
      || ' · penutupan akhir (sisa benang kembali) belum dicatat'
  from (
    select p.so, (select min(tgl) from ship where ship.so like p.so || '%') fs
    from po_so_orders p where p.jenis_order = 'Produksi'
  ) x
  join yarn_lots l on l.so like x.so || '%'
  join yarn_distribusi d on d.lot_id = l.id, b
  where x.fs >= greatest(b.d0, b.mulai) and x.fs < b.d1 and kpi_tambah_hk(x.fs, 1) < b.today
  union all
  select 'Len', 'Benang kembali & boros ≤10%', 'boros',
    'Penutupan #' || p.id || ' · ' || coalesce(d.tukang, '') || ' · ' || coalesce(l.so, ''),
    coalesce(p.persen, 0) <= 10,
    coalesce(l.nama, '') || ' ' || coalesce(l.warna, '') || ' · diambil ' || round(coalesce(d.qty,0), 2)
      || ' · boros ' || replace(round(coalesce(p.persen,0), 1)::text, '.', ',') || '% (maks 10%)'
  from yarn_pengembalian p
  join yarn_distribusi d on d.id = p.dist_id
  join yarn_lots l on l.id = d.lot_id, b
  where p.is_final and coalesce(p.is_primary, true)
    and p.tanggal >= greatest(b.d0, b.mulai) and p.tanggal < b.d1

  union all
  $blk$;
  d := left(d, a - 1) || blk || substr(d, b);
  execute d;

  select pg_get_functiondef('public.kpi_auto(date)'::regprocedure) into d;
  d := replace(d, $r$    when 'Cek fisik benang mingguan' then$r$,
    $r$    when 'Benang kembali & boros ≤10%' then g.n || '/' || g.d || ' benang tukang sudah ditutup (sisa kembali) setelah SO dikirim & boros ≤10%'
    when 'Cek fisik benang mingguan' then$r$);
  execute d;
end $$;

update kpi_definisi set bobot = 0.20 where karyawan='Len' and aktif and nama='Kedatangan benang dicatat tepat waktu';
update kpi_definisi set bobot = 0.25, cara_ukur = '(1) Distribusi & setoran diinput di hari yang sama; (2) setiap PO Rajut punya catatan benang keluar ke tukang itu ≤1 hari kerja. Di bawah 85% = bonus hangus.' where karyawan='Len' and aktif and nama='Distribusi & setoran benang tercatat';
update kpi_definisi set bobot = 0.30, urutan = 4 where karyawan='Len' and aktif and nama='Cek fisik benang mingguan';
insert into kpi_definisi (karyawan, nama, target, bobot, sumber, cara_ukur, urutan, aktif, mode)
values ('Len','Benang kembali & boros ≤10%',1,0.25,'auto','Tidak boleh ada kasus: (1) setiap benang yang dibawa tukang harus ditutup (penutupan akhir, sisa benang kembali) paling lambat 1 hari kerja setelah SO dikirim; (2) pemborosan di penutupan akhir maksimal 10% dari benang yang diambil. Setiap kasus menurunkan nilai.',3,true,'rasio');

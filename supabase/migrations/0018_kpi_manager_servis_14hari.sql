-- KPI Manager Produksi: "Servisan selesai ≤2 minggu" (Des 2026).
-- Retur customer (Dispatch dr_returns) harus berstatus "Selesai servis" (dr_services) paling lambat 14 hari
-- setelah retur diterima. Dinilai di bulan jatuh temponya. Bobot Manager: tepat waktu 40%, kualitas 30%, servis 30%.
do $$
declare d text; a int; blk text;
begin
  select pg_get_functiondef('public.kpi_items(date)'::regprocedure) into d;
  a := strpos(d, $m$select 'Arik', 'Tidak ambil sample di luar kapasitas', 'Tidak ambil sample di luar kapasitas',$m$);
  if a = 0 then raise exception 'marker tidak ketemu'; end if;
  blk := $blk$select 'Manager Produksi', 'Servisan selesai ≤2 minggu', 'servis_14',
    r.nomor || ' · ' || r.so,
    exists (select 1 from dr_data sv, jsonb_array_elements(sv.data) x
            where sv.key = 'dr_services' and x->>'returnId' = r.id
              and coalesce(x->>'status','') = 'Selesai servis'
              and kpi_tgl(x->>'tglSelesai') <= r.tgl + 14),
    coalesce(r.customer, '') || ' · retur ' || to_char(r.tgl, 'DD Mon') || ' · batas ' || to_char(r.tgl + 14, 'DD Mon') || ' · ' || r.qty || ' pcs · '
      || coalesce((select 'servis ' || coalesce(x->>'status','') || coalesce(' ' || to_char(kpi_tgl(x->>'tglSelesai'), 'DD Mon'), '')
                   from dr_data sv, jsonb_array_elements(sv.data) x
                   where sv.key = 'dr_services' and x->>'returnId' = r.id limit 1), 'belum masuk servis')
  from (
    select x->>'id' id, x->>'nomor' nomor, x->>'so' so, x->>'customer' customer, (x->>'tanggal')::date tgl, x->>'totalQty' qty
    from dr_data, jsonb_array_elements(data) x
    where key = 'dr_returns' and x->>'tanggal' ~ '^\d{4}-\d{2}-\d{2}$'
  ) r, b
  where r.tgl + 14 >= b.d0 and r.tgl + 14 < b.d1 and r.tgl + 14 < b.today

  union all
  $blk$;
  d := left(d, a - 1) || blk || substr(d, a);
  execute d;

  select pg_get_functiondef('public.kpi_auto(date)'::regprocedure) into d;
  d := replace(d, $r$    when 'Cek fisik benang mingguan' then$r$,
    $r$    when 'Servisan selesai ≤2 minggu' then g.n || '/' || g.d || ' retur customer selesai diservis ≤14 hari setelah diterima'
    when 'Cek fisik benang mingguan' then$r$);
  execute d;
end $$;

update kpi_definisi set bobot = 0.40 where karyawan='Manager Produksi' and aktif and nama='Order produksi dikirim tepat waktu';
update kpi_definisi set bobot = 0.30 where karyawan='Manager Produksi' and aktif and nama='Kualitas: tanpa retur dari customer';
insert into kpi_definisi (karyawan, nama, target, bobot, sumber, cara_ukur, urutan, aktif, mode)
values ('Manager Produksi','Servisan selesai ≤2 minggu',0.95,0.30,'auto','% retur customer (Dispatch) yang servisnya sudah "Selesai servis" paling lambat 14 hari setelah retur diterima. Retur yang belum masuk servis atau belum selesai saat batas 14 hari lewat = gagal. Dinilai di bulan jatuh temponya. Bisa dikecualikan owner.',3,true,'rasio');

-- KPI "Lunas sebelum dikirim" untuk Tata (pengiriman produksi) dan Arik (sample), Des 2026.
-- Semua invoice Zoho (bk_v_invoices, tidak batal/draft) untuk SO tsb harus lunas (bk_payments.tanggal <= tanggal kirim).
create or replace function public.kpi_so_lunas(p_so text, p_tgl date)
returns boolean language sql stable set search_path = public as $$
  with inv as (
    select distinct v.id, coalesce(v.total_bersih, v.total, 0) total
    from bk_v_invoices v
    where (v.so_number = p_so or v.id in (select m.invoice_id from bk_v_invoice_so m where m.so_number = p_so))
      and coalesce(v.status,'') not in ('batal','draft','void') and v.batal_at is null
  )
  select exists (select 1 from inv)
     and not exists (
       select 1 from inv
       where inv.total - coalesce((select sum(p.amount) from bk_payments p where p.invoice_id = inv.id and p.tanggal <= p_tgl), 0) > 1);
$$;
-- Bobot baru: Tata 25/10/15/15/10/10/15 (lunas), Arik 20/20/15/10/20/15 (lunas).

do $$
declare d text; a int; blk text;
begin
  select pg_get_functiondef('public.kpi_items(date)'::regprocedure) into d;
  a := strpos(d, $m$select 'Arik', 'Tidak ambil sample di luar kapasitas', 'Tidak ambil sample di luar kapasitas',$m$);
  if a = 0 then raise exception 'marker tidak ketemu'; end if;
  blk := $blk$select 'Tata', 'Lunas sebelum barang dikirim', 'lunas_produksi',
    coalesce(nullif(sh.nomor,''), 'Kirim #' || sh.id) || ' · ' || sh.so,
    kpi_so_lunas(split_part(sh.so, ' ', 1), sh.tgl),
    coalesce(sh.customer, '') || ' · dikirim ' || to_char(sh.tgl, 'DD Mon') || ' · ' ||
      coalesce((select 'invoice ' || string_agg(v.invoice_number || ' sisa ' || to_char(greatest(0, coalesce(v.total_bersih, v.total, 0)
               - coalesce((select sum(p.amount) from bk_payments p where p.invoice_id = v.id and p.tanggal <= sh.tgl), 0)), 'FM999G999G999'), ', ')
               from bk_v_invoices v
               where (v.so_number = split_part(sh.so, ' ', 1) or v.id in (select m.invoice_id from bk_v_invoice_so m where m.so_number = split_part(sh.so, ' ', 1)))
                 and coalesce(v.status,'') not in ('batal','draft','void') and v.batal_at is null), 'belum ada invoice')
  from (
    select x->>'id' id, x->>'nomor' nomor, x->>'so' so, x->>'customer' customer, (x->>'tanggal')::date tgl
    from dr_data, jsonb_array_elements(data) x
    where key = 'dr_shipments' and x->>'tanggal' ~ '^\d{4}-\d{2}-\d{2}$'
  ) sh, b
  where sh.tgl >= greatest(b.d0, b.mulai) and sh.tgl < b.d1
    and exists (select 1 from po_so_orders p where p.jenis_order = 'Produksi' and sh.so like p.so || '%')

  union all
  select 'Arik', 'Lunas sebelum sample dikirim', 'lunas_sample', s.so,
    coalesce(s.kode, '') ~ '^SO-' and kpi_so_lunas(s.kode, s.fin),
    coalesce(s.customer, '') || ' · ' || coalesce(nullif(s.kode,''), 'tanpa SO Zoho') || ' · dikirim ' || to_char(s.fin, 'DD Mon') || ' · ' ||
      coalesce((select 'invoice ' || string_agg(v.invoice_number || ' sisa ' || to_char(greatest(0, coalesce(v.total_bersih, v.total, 0)
               - coalesce((select sum(p.amount) from bk_payments p where p.invoice_id = v.id and p.tanggal <= s.fin), 0)), 'FM999G999G999'), ', ')
               from bk_v_invoices v
               where (v.so_number = s.kode or v.id in (select m.invoice_id from bk_v_invoice_so m where m.so_number = s.kode))
                 and coalesce(v.status,'') not in ('batal','draft','void') and v.batal_at is null), 'belum ada invoice')
  from smx s, b
  where s.selesai and s.fin >= greatest(b.d0, b.mulai) and s.fin < b.d1

  union all
  $blk$;
  d := left(d, a - 1) || blk || substr(d, a);
  execute d;

  select pg_get_functiondef('public.kpi_auto(date)'::regprocedure) into d;
  d := replace(d, $r$    when 'Cek fisik benang mingguan' then$r$,
    $r$    when 'Lunas sebelum barang dikirim' then g.n || '/' || g.d || ' pengiriman produksi yang invoice SO-nya sudah lunas saat dikirim'
    when 'Lunas sebelum sample dikirim' then g.n || '/' || g.d || ' sample yang invoice SO Zoho-nya sudah lunas saat dikirim'
    when 'Cek fisik benang mingguan' then$r$);
  execute d;
end $$;

update kpi_definisi set bobot = case nama
  when 'Order dikirim tepat waktu' then 0.25 when 'SO masuk PO Tukang ≤2 hari kerja' then 0.10
  when 'Kebutuhan benang dihitung ≤1 hari kerja' then 0.15 when 'Rijek customer diproses ≤3 hari kerja' then 0.15
  when 'Customer produksi di-update tiap minggu' then 0.10 when 'Data PO Tukang & Arsip Customer lengkap' then 0.10 else bobot end
where karyawan = 'Tata' and aktif;
update kpi_definisi set bobot = case nama
  when 'Tidak ambil sample di luar kapasitas' then 0.20 when 'Sample selesai sesuai janji ke customer' then 0.20
  when 'Update status ke customer tiap 3 hari' then 0.15 when 'Benang sample dicek/diajukan ≤1 hari kerja' then 0.10
  when 'Dokumen sample lengkap (spek, harga, foto)' then 0.20 else bobot end
where karyawan = 'Arik' and aktif;
insert into kpi_definisi (karyawan, nama, target, bobot, sumber, cara_ukur, urutan, aktif, mode) values
 ('Tata','Lunas sebelum barang dikirim',1,0.15,'auto','Setiap pengiriman produksi di Dispatch: semua invoice Zoho untuk SO itu harus sudah lunas (pembayaran tercatat di Zoho) pada tanggal kirim. Belum ada invoice = gagal. Customer dengan kesepakatan khusus bisa dikecualikan owner.',7,true,'rasio'),
 ('Arik','Lunas sebelum sample dikirim',1,0.15,'auto','Setiap sample yang ditandai terkirim: semua invoice Zoho untuk SO sample itu (kolom Kode = SO Zoho) harus sudah lunas pada tanggal kirim. Belum ada invoice = gagal. Bisa dikecualikan owner.',6,true,'rasio');

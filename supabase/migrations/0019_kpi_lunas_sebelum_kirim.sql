-- KPI "Lunas sebelum dikirim" untuk Tata (pengiriman produksi) dan Arik (sample), Des 2026.
-- Semua invoice Zoho (bk_v_invoices, tidak batal/draft) untuk SO tsb harus lunas (bk_payments.tanggal <= tanggal kirim).
-- Diterapkan langsung di database dengan blok DO yang menyisipkan item ke kpi_items + keterangan di kpi_auto;
-- isi lengkapnya sama dengan yang dijalankan pada 3 Des 2026 (lihat riwayat chat / pg_get_functiondef).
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

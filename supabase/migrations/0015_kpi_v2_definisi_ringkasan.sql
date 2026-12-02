-- KPI v2: definisi baru, aturan gerbang, evaluasi skor < 60, RPC rincian / pengecualian /
-- persetujuan kapasitas sample / cek fisik benang mingguan.

-- ---------- 1. Definisi KPI ----------
-- KPI lama tidak dihapus, hanya dinonaktifkan (bisa dikembalikan).
update public.kpi_definisi set aktif = false where karyawan in ('Tata','Arik','Len');

insert into public.kpi_definisi (karyawan, nama, target, bobot, sumber, cara_ukur, urutan, aktif, gerbang_min, potong_min, mode) values
 ('Tata','Order dikirim tepat waktu',0.90,0.30,'auto','% SO produksi dengan deadline PO Tukang di bulan itu yang sudah dikirim (Dispatch) ≤ deadline. Deadline hanya bisa diubah owner. SO yang telat karena hal di luar kendali bisa dikecualikan owner.',1,true,null,null,'rasio'),
 ('Tata','SO masuk PO Tukang ≤2 hari kerja',0.90,0.15,'auto','% SO Order/Reorder dari Zoho yang sudah masuk PO Tukang lengkap dengan deadline paling lambat 2 hari kerja setelah SO masuk.',2,true,null,null,'rasio'),
 ('Tata','Kebutuhan benang dihitung ≤1 hari kerja',0.95,0.15,'auto','% SO Order/Reorder dari Zoho yang kebutuhan benangnya sudah dihitung di Kalkulator (Stock Benang) paling lambat 1 hari kerja setelah SO masuk. Benang dari supplier butuh 3–4 hari, jadi harus segera dihitung.',3,true,null,null,'rasio'),
 ('Tata','Rijek customer diproses ≤3 hari kerja',0.90,0.15,'auto','% retur customer (Dispatch) yang sudah masuk servis atau dibuatkan PO Tukang paling lambat 3 hari kerja setelah retur diterima.',4,true,null,null,'rasio'),
 ('Tata','Customer produksi di-update tiap minggu',0.90,0.15,'auto','Per minggu (Sen–Sab): % SO produksi yang belum dikirim dan customernya dikabari min. 1× lewat Kabari Customer di Lualua CRM (atau WA otomatis).',5,true,null,null,'rasio'),
 ('Tata','Data PO Tukang & Arsip Customer lengkap',0.95,0.10,'auto','Rata-rata dari: (1) akurasi nota PO Tukang (tidak di-void karena salah input / koreksi nama tukang) dan (2) % SO produksi terkirim yang customernya punya spek sheet / label & packing di Arsip Customer ≤7 hari setelah kirim.',6,true,null,null,'rasio'),

 ('Arik','Tidak ambil sample di luar kapasitas',1,0.20,'auto','Kapasitas 2 pcs mulai per hari. Sample yang diambil melebihi kapasitas tanpa persetujuan owner = 1 kejadian. 0 kejadian = 100; 1 kejadian = bonus dipotong 50%; 2 kejadian atau lebih = bonus hangus.',1,true,0.5,1,'kejadian'),
 ('Arik','Sample selesai sesuai janji ke customer',0.90,0.25,'auto','% sample yang selesai dikirim bulan itu pada atau sebelum tanggal janji ke customer (Sample Management). Bisa dikecualikan owner.',2,true,null,null,'rasio'),
 ('Arik','Update status ke customer tiap 3 hari',0.90,0.15,'auto','Dicek setiap hari kerja: % sample aktif yang customernya sudah dikabari dalam 3 hari terakhir lewat menu Update Customer di Sample Management.',3,true,null,null,'rasio'),
 ('Arik','Benang sample dicek/diajukan ≤1 hari kerja',0.95,0.15,'auto','% sample baru yang status benangnya sudah diisi di Sample Management (ada di stok / sudah diajukan ke purchaser) paling lambat 1 hari kerja setelah sample diterima.',4,true,null,null,'rasio'),
 ('Arik','Dokumen sample lengkap (spek, harga, foto)',0.95,0.25,'auto','% sample selesai yang sudah punya spek sheet, harga jual dan foto (Arsip Customer) paling lambat 1 hari kerja setelah selesai. Di bawah 80% = bonus hangus.',5,true,0.8,null,'rasio'),

 ('Len','Kedatangan benang dicatat tepat waktu',0.95,0.30,'auto','(1) Order benang yang sudah ditandai "Sudah Dikirim ke Supplier" di Kalkulator harus dicatat datang paling lambat 5 hari setelah order (ekspedisi 3–4 hari); (2) lot benang diinput di hari yang sama dengan tanggal datang.',1,true,null,null,'rasio'),
 ('Len','Distribusi & setoran benang tercatat',0.95,0.35,'auto','(1) Distribusi & setoran diinput di hari yang sama; (2) setiap PO Rajut punya catatan benang keluar ke tukang itu ≤1 hari kerja; (3) sisa benang tiap tukang sudah disetor & dicatat ≤1 hari kerja setelah SO dikirim. Di bawah 85% = bonus hangus.',2,true,0.85,null,'rasio'),
 ('Len','Cek fisik benang mingguan',0.90,0.35,'auto','Tiap minggu sistem memilih 10 lot benang acak. Len menimbang & mengisi qty fisik di Lualua CRM, lalu Tata/owner memverifikasi. Lot lulus jika selisih ≤2% dari sistem. Minggu yang tidak dicek = 0. Di bawah 80% = bonus hangus.',3,true,0.8,null,'rasio');

-- ---------- 2. kpi_hasil (tambah info gerbang) ----------
drop function if exists public.kpi_ringkasan(date);
drop function if exists public.kpi_hasil(date);

create function public.kpi_hasil(p_bulan date)
returns table(karyawan text, fokus text, urutan_karyawan integer, kpi_id bigint, nama text, sumber text,
              target numeric, bobot numeric, aktual numeric, nilai numeric, skor numeric, keterangan text,
              cara_ukur text, urutan integer, gerbang_min numeric, potong_min numeric, mode text,
              gerbang_gagal boolean, potong_kena boolean)
language sql stable security definer set search_path = public as $fn$
  with a as (select * from public.kpi_auto(date_trunc('month', p_bulan)::date)),
  m as (select * from public.kpi_manual where bulan = date_trunc('month', p_bulan)::date),
  base as (
    select k.karyawan, k.fokus, k.urutan uk, d.id, d.nama, d.sumber, d.target, d.bobot, d.cara_ukur, d.urutan,
      d.gerbang_min, d.potong_min, coalesce(d.mode,'rasio') mode,
      case when d.sumber = 'auto' then a.aktual else m.aktual end aktual,
      case when d.sumber = 'auto' then a.keterangan else m.catatan end keterangan
    from public.kpi_definisi d
    join public.kpi_karyawan k on k.karyawan = d.karyawan
    left join a on a.karyawan = d.karyawan and a.kpi = d.nama
    left join m on m.karyawan = d.karyawan and m.nama = d.nama
    where d.aktif and (public.kpi_is_owner() or k.user_id = auth.uid() or auth.uid() = any(k.viewer_ids))
  )
  select karyawan, fokus, uk, id, nama, sumber, target, bobot, aktual,
    case when aktual is null then null else round(100 * least(1, aktual / target), 1) end,
    case when aktual is null then null else round(100 * least(1, aktual / target) * bobot, 2) end,
    keterangan, cara_ukur, urutan, gerbang_min, potong_min, mode,
    coalesce(aktual < gerbang_min, false),
    coalesce(aktual < potong_min, false)
  from base order by uk, urutan;
$fn$;

-- ---------- 3. kpi_ringkasan (skor dinormalisasi, gerbang, evaluasi < 60) ----------
create function public.kpi_ringkasan(p_bulan date)
returns table(karyawan text, fokus text, skor numeric, kpi_terisi integer, kpi_total integer, fatal boolean,
              bonus_pct numeric, bonus_rp numeric, uji_coba boolean, bonus_max numeric,
              gerbang_gagal text[], potong text[], evaluasi boolean)
language sql stable security definer set search_path = public as $fn$
  with h as (select * from public.kpi_hasil(p_bulan)),
  s as (select * from public.kpi_settings where id = 1),
  g as (
    select h.karyawan, max(h.fokus) fokus, min(h.urutan_karyawan) uk,
      case when count(h.aktual) = 0 then null
           else round(100 * sum(h.skor) / nullif(100 * sum(h.bobot) filter (where h.aktual is not null), 0), 1) end skor,
      count(h.aktual)::int terisi, count(*)::int total,
      array_remove(array_agg(case when h.gerbang_gagal then h.nama end), null) gg,
      array_remove(array_agg(case when h.potong_kena and not h.gerbang_gagal then h.nama end), null) pk
    from h group by h.karyawan
  ),
  t as (
    select g.*, coalesce(f.fatal, false) fatal,
      case when g.skor is null then null
           else (case when g.skor >= 90 then 1 when g.skor >= 80 then 0.75 when g.skor >= 70 then 0.5 else 0 end)
                * (case when coalesce(f.fatal,false) then 0.5 else 1 end)
                * (case when cardinality(g.pk) > 0 then 0.5 else 1 end)
                * (case when cardinality(g.gg) > 0 then 0 else 1 end) end pct
    from g left join public.kpi_fatal f on f.karyawan = g.karyawan and f.bulan = date_trunc('month', p_bulan)::date
  )
  select t.karyawan, t.fokus, t.skor, t.terisi, t.total, t.fatal, t.pct,
    case when public.kpi_is_owner() and t.pct is not null then t.pct * s.bonus_max end,
    date_trunc('month', p_bulan)::date <= coalesce(s.bulan_uji_coba, '1900-01-01'::date),
    case when public.kpi_is_owner() then s.bonus_max end,
    t.gg, t.pk,
    coalesce(t.skor < 60, false)
  from t left join s on true
  order by t.uk;
$fn$;

grant execute on function public.kpi_hasil(date) to authenticated;
grant execute on function public.kpi_ringkasan(date) to authenticated;
revoke execute on function public.kpi_hasil(date) from anon;
revoke execute on function public.kpi_ringkasan(date) from anon;

-- ---------- 4. Rincian item per karyawan (yang gagal + yang dikecualikan) ----------
create or replace function public.kpi_rincian(p_bulan date, p_karyawan text)
returns table(kpi text, grup text, ref text, ok boolean, info text, dikecualikan boolean, alasan text)
language sql stable security definer set search_path = public as $fn$
  select i.kpi, i.grup, i.ref, i.ok, i.info, i.dikecualikan,
    (select e.alasan from kpi_pengecualian e where e.kpi = i.grup and e.ref = i.ref)
  from public.kpi_items(p_bulan) i
  where i.karyawan = p_karyawan and public.kpi_can_view(p_karyawan)
    and (not i.ok or i.dikecualikan)
  order by i.kpi, i.ref;
$fn$;
grant execute on function public.kpi_rincian(date, text) to authenticated;
revoke execute on function public.kpi_rincian(date, text) from anon;

-- ---------- 5. Persetujuan owner untuk sample di luar kapasitas ----------
create or replace function public.kpi_sample_izin()
returns table(id text, so text, customer text, style text, qty integer, tgl_mulai text, pcs_hari_itu numeric,
              kapasitas int, diterima date, pending boolean, ok_owner_at timestamptz, ok_owner_note text)
language sql stable security definer set search_path = public as $fn$
  with cap as (select coalesce((select nullif(value,'')::int from sm_config where key = 'sm_kapasitas_harian'), 2) c),
  x as (
    select s.*, sum(coalesce(s.qty,1)) over (partition by kpi_tgl(s.tgl_masuk) order by s.created_at, s.id) run_qty
    from sm_samples s
    where kpi_tgl(s.tgl_masuk) is not null
      and (not coalesce(s.pending,false) or s.pending_reason = 'Menunggu persetujuan owner (kapasitas penuh)')
      and not coalesce(s.archived,false)
  )
  select x.id, x.so, x.customer, x.style, x.qty, x.tgl_masuk, x.run_qty, cap.c,
    (x.created_at at time zone 'Asia/Makassar')::date, coalesce(x.pending,false), x.ok_owner_at, x.ok_owner_note
  from x, cap
  where public.kpi_is_owner()
    and (x.over_kapasitas or x.run_qty > cap.c)
    and (x.created_at at time zone 'Asia/Makassar')::date >= '2026-12-03'
  order by x.ok_owner_at nulls first, x.created_at desc;
$fn$;
grant execute on function public.kpi_sample_izin() to authenticated;
revoke execute on function public.kpi_sample_izin() from anon;

create or replace function public.kpi_sample_setujui(p_id text, p_setuju boolean, p_catatan text default null)
returns void language plpgsql security definer set search_path = public as $fn$
begin
  if not public.kpi_is_owner() then raise exception 'Hanya owner yang bisa menyetujui'; end if;
  update sm_samples set
    ok_owner_at = case when p_setuju then now() else null end,
    ok_owner_note = nullif(trim(coalesce(p_catatan,'')), '')
  where id = p_id;
end $fn$;
grant execute on function public.kpi_sample_setujui(text, boolean, text) to authenticated;
revoke execute on function public.kpi_sample_setujui(text, boolean, text) from anon;

-- ---------- 6. Cek fisik benang mingguan ----------
-- Saldo sistem saat ini untuk satu baris cek fisik (sama dengan rumus app Stock Benang)
create or replace function public.kpi_cf_saldo(p_sumber text, p_ref bigint)
returns numeric language sql stable set search_path = public as $fn$
  select case when p_sumber = 'stock' then (select qty from yarn_stock where id = p_ref)
  else (
    select (case when coalesce(l.catatan,'') like 'Dari stock umum%' then coalesce(dd.dist,0) else l.qty end)
           + coalesce(l.adj_qty,0) - coalesce(l.qty_out,0) - coalesce(dd.dist,0) + coalesce(rr.ret,0)
    from yarn_lots l
    left join lateral (select sum(d.qty) dist from yarn_distribusi d where d.lot_id = l.id) dd on true
    left join lateral (select sum(p.qty_kembali) ret from yarn_pengembalian p join yarn_distribusi d on d.id = p.dist_id where d.lot_id = l.id) rr on true
    where l.id = p_ref)
  end;
$fn$;

-- Ambil (atau buat) daftar 10 lot acak untuk minggu ini
create or replace function public.kpi_cf_minggu(p_minggu date default null)
returns setof public.kpi_cek_fisik
language plpgsql security definer set search_path = public as $fn$
declare w date := date_trunc('week', coalesce(p_minggu, (now() at time zone 'Asia/Makassar')::date))::date;
begin
  if not (public.kpi_is_owner() or public.kpi_can_view('Len') or public.kpi_my_karyawan() = 'Tata') then
    raise exception 'Tidak punya akses cek fisik';
  end if;
  if w = date_trunc('week', (now() at time zone 'Asia/Makassar')::date)::date
     and not exists (select 1 from kpi_cek_fisik where minggu = w) then
    insert into kpi_cek_fisik (minggu, sumber, ref_id, so, nama, warna, lot_number, satuan)
    select w, c.sumber, c.id, c.so, c.nama, c.warna, c.lot_number, c.satuan from (
      select 'stock' sumber, s.id, null::text so, s.nama, s.warna, s.lot_number, coalesce(s.satuan,'kg') satuan
      from yarn_stock s where s.qty > 0.0005
      union all
      select 'lot', l.id, l.so, l.nama, l.warna, l.lot_number, coalesce(l.satuan,'kg')
      from yarn_lots l where l.status <> 'done' and abs(coalesce(public.kpi_cf_saldo('lot', l.id),0)) > 0.0005
    ) c order by random() limit 10
    on conflict do nothing;
  end if;
  return query select * from kpi_cek_fisik where minggu = w order by id;
end $fn$;
grant execute on function public.kpi_cf_minggu(date) to authenticated;
revoke execute on function public.kpi_cf_minggu(date) from anon;

-- Len mengisi qty fisik (saldo sistem dibekukan saat itu)
create or replace function public.kpi_cf_isi(p_id bigint, p_qty numeric, p_catatan text default null)
returns void language plpgsql security definer set search_path = public as $fn$
declare r kpi_cek_fisik;
begin
  select * into r from kpi_cek_fisik where id = p_id;
  if r.id is null then raise exception 'Baris tidak ditemukan'; end if;
  if not (public.kpi_is_owner() or public.kpi_my_karyawan() = 'Len') then raise exception 'Hanya Len / owner yang mengisi cek fisik'; end if;
  if r.diverifikasi_oleh is not null then raise exception 'Sudah diverifikasi, tidak bisa diubah'; end if;
  if r.minggu <> date_trunc('week', (now() at time zone 'Asia/Makassar')::date)::date then raise exception 'Hanya bisa mengisi cek fisik minggu berjalan'; end if;
  update kpi_cek_fisik set qty_fisik = p_qty, qty_sistem = coalesce(public.kpi_cf_saldo(sumber, ref_id), 0),
    dicek_oleh = auth.uid(), dicek_at = now(), catatan = nullif(trim(coalesce(p_catatan,'')), '')
  where id = p_id;
end $fn$;
grant execute on function public.kpi_cf_isi(bigint, numeric, text) to authenticated;
revoke execute on function public.kpi_cf_isi(bigint, numeric, text) from anon;

-- Tata / owner memverifikasi (tidak boleh orang yang sama dengan yang mengecek)
create or replace function public.kpi_cf_verifikasi(p_id bigint)
returns void language plpgsql security definer set search_path = public as $fn$
declare r kpi_cek_fisik;
begin
  select * into r from kpi_cek_fisik where id = p_id;
  if r.id is null then raise exception 'Baris tidak ditemukan'; end if;
  if not (public.kpi_is_owner() or public.kpi_my_karyawan() = 'Tata') then raise exception 'Hanya Tata / owner yang memverifikasi'; end if;
  if r.qty_fisik is null then raise exception 'Qty fisik belum diisi'; end if;
  if r.dicek_oleh = auth.uid() then raise exception 'Verifikasi harus oleh orang lain, bukan yang mengecek'; end if;
  update kpi_cek_fisik set diverifikasi_oleh = auth.uid(), diverifikasi_at = now() where id = p_id;
end $fn$;
grant execute on function public.kpi_cf_verifikasi(bigint) to authenticated;
revoke execute on function public.kpi_cf_verifikasi(bigint) from anon;

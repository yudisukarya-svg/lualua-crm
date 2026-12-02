-- KPI v2 (Des 2026): rincian per item untuk Tata, Arik (sample), Len (benang) dan Manager Produksi.
-- kpi_items  = satu baris per hal yang dinilai (SO, sample, nota, lot, ...) dengan ok true/false.
-- kpi_auto   = ringkasan per KPI dari kpi_items (dipakai kpi_hasil).
-- Pengecualian (kpi_pengecualian) hanya bisa diisi owner; item yang dikecualikan tidak dihitung.
-- KPI baru hanya menilai data mulai 2026-12-03 (tanggal aturan baru berlaku).

create or replace function public.kpi_items(p_bulan date)
returns table(karyawan text, kpi text, grup text, ref text, ok boolean, info text, dikecualikan boolean)
language sql stable set search_path = public as $fn$
with b as (
  select date_trunc('month', p_bulan)::date d0,
         (date_trunc('month', p_bulan) + interval '1 month')::date d1,
         (now() at time zone 'Asia/Makassar')::date today,
         '2026-12-03'::date mulai,
         coalesce((select nullif(value,'')::int from sm_config where key = 'sm_kapasitas_harian'), 2) cap
),
-- ================= DATA BERSAMA =================
ship as (
  select x->>'so' so, (x->>'tanggal')::date tgl, x->>'id' id
  from dr_data, jsonb_array_elements(data) x
  where key = 'dr_shipments' and x->>'tanggal' ~ '^\d{4}-\d{2}-\d{2}$'
),
zso as (
  select z.so_number so, greatest(z.so_date, (z.created_at at time zone 'Asia/Makassar')::date) masuk
  from bk_sales_orders z, b
  where z.sumber = 'zoho' and z.order_type in ('Order','Reorder') and coalesce(z.status,'') <> 'void'
    and z.so_date >= b.d0 and z.so_date < b.d1
    and exists (select 1 from bk_so_lines l where l.so_id = z.id
                and coalesce(l.item_name,'') !~* '(catalog|katalog|ongkir|shipping|ongkos kirim)')
),
smx as (
  select s.*,
    (s.created_at at time zone 'Asia/Makassar')::date terima,
    coalesce(kpi_tgl(s.schedule->'pengiriman'->>'actualEnd'), s.archived_at) fin,
    coalesce(kpi_tgl(s.janji_kirim), kpi_tgl(s.deadline)) janji,
    coalesce(s.archived, false) and coalesce(s.schedule->'pengiriman'->>'status','') = 'done' selesai
  from sm_samples s
),
-- ================= ITEMS =================
items as (
  -- ---------- TATA & MANAGER: order dikirim tepat waktu ----------
  select k.karyawan, k.kpi, 'ontime_so' grup, p.so ref,
    exists (select 1 from ship where ship.so like p.so || '%' and ship.tgl <= p.deadline) ok,
    'Deadline ' || to_char(p.deadline, 'DD Mon') || coalesce(' · kirim pertama ' || to_char((select min(tgl) from ship where ship.so like p.so || '%'), 'DD Mon'), ' · belum dikirim') info
  from po_so_orders p, b,
    (values ('Tata','Order dikirim tepat waktu'), ('Manager Produksi','Order produksi dikirim tepat waktu')) k(karyawan, kpi)
  where p.jenis_order = 'Produksi' and p.deadline >= b.d0 and p.deadline < b.d1 and p.deadline < b.today

  -- ---------- TATA: SO masuk PO Tukang <= 2 hari kerja ----------
  union all
  select 'Tata', 'SO masuk PO Tukang ≤2 hari kerja', 'SO masuk PO Tukang ≤2 hari kerja', zso.so,
    exists (select 1 from po_so_orders p where p.so = zso.so and p.deadline is not null
            and (p.created_at at time zone 'Asia/Makassar')::date <= kpi_tambah_hk(zso.masuk, 2)),
    'SO masuk ' || to_char(zso.masuk, 'DD Mon') || coalesce(' · di PO Tukang ' ||
      to_char((select min((p.created_at at time zone 'Asia/Makassar')::date) from po_so_orders p where p.so = zso.so), 'DD Mon'), ' · belum ada di PO Tukang')
  from zso, b where kpi_tambah_hk(zso.masuk, 2) < b.today

  -- ---------- TATA: kebutuhan benang dihitung <= 1 hari kerja ----------
  union all
  select 'Tata', 'Kebutuhan benang dihitung ≤1 hari kerja', 'Kebutuhan benang dihitung ≤1 hari kerja', zso.so,
    exists (select 1 from yarn_orders y where y.so like zso.so || '%'
            and (y.created_at at time zone 'Asia/Makassar')::date <= kpi_tambah_hk(zso.masuk, 1)),
    'SO masuk ' || to_char(zso.masuk, 'DD Mon') || coalesce(' · kalkulator ' ||
      to_char((select min((y.created_at at time zone 'Asia/Makassar')::date) from yarn_orders y where y.so like zso.so || '%'), 'DD Mon'), ' · belum dihitung di Kalkulator')
  from zso, b where kpi_tambah_hk(zso.masuk, 1) < b.today

  -- ---------- TATA: rijek customer diproses <= 3 hari kerja ----------
  union all
  select 'Tata', 'Rijek customer diproses ≤3 hari kerja', 'Rijek customer diproses ≤3 hari kerja',
    r.nomor || ' · ' || r.so,
    exists (select 1 from dr_data sv, jsonb_array_elements(sv.data) x
            where sv.key = 'dr_services' and x->>'returnId' = r.id
              and kpi_tgl(x->>'tglMulai') <= kpi_tambah_hk(r.tgl, 3))
    or exists (select 1 from po_history h where h.so = r.so and not coalesce(h.voided, false)
               and (h.created_at at time zone 'Asia/Makassar')::date between r.tgl and kpi_tambah_hk(r.tgl, 3)),
    'Retur ' || to_char(r.tgl, 'DD Mon') || ' · ' || coalesce(r.alasan, '') || ' · ' || r.qty || ' pcs'
  from (
    select x->>'id' id, x->>'nomor' nomor, x->>'so' so, (x->>'tanggal')::date tgl, x->>'alasan' alasan, x->>'totalQty' qty
    from dr_data, jsonb_array_elements(data) x
    where key = 'dr_returns' and x->>'tanggal' ~ '^\d{4}-\d{2}-\d{2}$'
  ) r, b
  where r.tgl >= b.d0 and r.tgl < b.d1 and kpi_tambah_hk(r.tgl, 3) < b.today

  -- ---------- TATA: customer produksi di-update tiap minggu ----------
  union all
  select 'Tata', 'Customer produksi di-update tiap minggu', 'Customer produksi di-update tiap minggu',
    p.so || ' · minggu ' || to_char(wk.ws, 'DD Mon'),
    exists (select 1 from so_customer_updates u where u.so = p.so
            and (u.created_at at time zone 'Asia/Makassar')::date between wk.ws and wk.we)
    or exists (select 1 from wa_notification_log w where w.so = p.so and coalesce(w.status,'') <> 'failed'
            and (w.sent_at at time zone 'Asia/Makassar')::date between wk.ws and wk.we),
    coalesce(p.customer, '')
  from po_so_orders p, b,
    lateral (
      select g::date ws, (g + interval '5 day')::date we
      from generate_series(date_trunc('week', b.d0), b.d1 - 1, interval '1 week') g
      where (g + interval '5 day')::date >= b.d0 and (g + interval '5 day')::date < b.d1
        and (g + interval '5 day')::date < b.today and g::date >= b.mulai - 3
    ) wk
  where p.jenis_order = 'Produksi'
    and coalesce(p.tgl_so, (p.created_at at time zone 'Asia/Makassar')::date) <= wk.ws
    and coalesce((select min(tgl) from ship where ship.so like p.so || '%'), '2999-01-01'::date) > wk.ws
    and (not coalesce(p.selesai, false) or exists (select 1 from ship where ship.so like p.so || '%'))

  -- ---------- TATA: data PO Tukang akurat (bagian dari KPI data lengkap) ----------
  union all
  select 'Tata', 'Data PO Tukang & Arsip Customer lengkap', 'akurasi_po', h.nota_number,
    not (coalesce(h.voided, false) and lower(coalesce(h.void_reason,'')) in
      ('salah nama','salah harga','kelebihan angka','salah style','salah nota','double nota','kurang qty','revisi nota')),
    'Akurasi nota · ' || coalesce(h.so, '') || ' · ' || coalesce(h.tukang_name, '') || coalesce(' · void: ' || h.void_reason, '')
  from po_history h, b
  where (h.created_at at time zone 'Asia/Makassar')::date >= b.d0 and (h.created_at at time zone 'Asia/Makassar')::date < b.d1
  union all
  select 'Tata', 'Data PO Tukang & Arsip Customer lengkap', 'akurasi_po', 'Koreksi nama tukang #' || l.id, false,
    'Akurasi nota · koreksi nama tukang'
  from po_activity_log l, b
  where l.action_type = 'koreksi_nama_tukang'
    and (l.created_at at time zone 'Asia/Makassar')::date >= b.d0 and (l.created_at at time zone 'Asia/Makassar')::date < b.d1

  -- ---------- TATA: arsip customer (bagian dari KPI data lengkap) ----------
  union all
  select 'Tata', 'Data PO Tukang & Arsip Customer lengkap', 'arsip_customer', x.so,
    exists (
      select 1 from customers c join archive_media am on am.customer_id = c.id
      where lower(trim(coalesce(x.customer,''))) in (lower(trim(coalesce(c.customer_name,''))), lower(trim(coalesce(c.company_name,''))))
        and am.section in ('spec_sheet','label_packing')
        and (am.created_at at time zone 'Asia/Makassar')::date <= x.first_ship + 7),
    'Arsip Customer · ' || coalesce(x.customer, '') || ' · kirim pertama ' || to_char(x.first_ship, 'DD Mon')
  from (
    select p.so, p.customer, (select min(tgl) from ship where ship.so like p.so || '%') first_ship
    from po_so_orders p where p.jenis_order = 'Produksi'
  ) x, b
  where x.first_ship >= b.d0 and x.first_ship < b.d1 and x.first_ship + 7 < b.today

  -- ---------- ARIK: tidak ambil sample di luar kapasitas ----------
  union all
  select 'Arik', 'Tidak ambil sample di luar kapasitas', 'Tidak ambil sample di luar kapasitas', c.so,
    not (c.run_qty > c.cap and c.ok_owner_at is null),
    'Mulai ' || to_char(c.tgl_mulai, 'DD Mon') || ' · ' || c.run_qty || ' pcs di tanggal itu (kapasitas ' || c.cap || ')'
      || case when c.ok_owner_at is not null then ' · disetujui owner' else '' end
  from (
    select s.so, s.terima, s.ok_owner_at, b.cap, kpi_tgl(s.tgl_masuk) tgl_mulai,
      sum(coalesce(s.qty, 1)) over (partition by kpi_tgl(s.tgl_masuk) order by s.created_at, s.id) run_qty
    from smx s, b
    where not coalesce(s.pending, false) and kpi_tgl(s.tgl_masuk) is not null
  ) c, b
  where c.terima >= greatest(b.d0, b.mulai) and c.terima < b.d1

  -- ---------- ARIK: sample selesai sesuai janji ke customer ----------
  union all
  select 'Arik', 'Sample selesai sesuai janji ke customer', 'sample_janji', s.so, s.fin <= s.janji,
    coalesce(s.customer, '') || ' · janji ' || coalesce(to_char(s.janji, 'DD Mon'), '-') || ' · selesai ' || to_char(s.fin, 'DD Mon')
  from smx s, b where s.selesai and s.fin >= b.d0 and s.fin < b.d1

  -- ---------- ARIK: update status ke customer tiap 3 hari ----------
  union all
  select 'Arik', 'Update status ke customer tiap 3 hari', 'Update status ke customer tiap 3 hari',
    s.so || ' · ' || to_char(d.d, 'DD Mon'),
    exists (select 1 from jsonb_array_elements(case when jsonb_typeof(s.cust_updates) = 'array' then s.cust_updates else '[]'::jsonb end) e
            where kpi_tgl(e->>'d') > d.d - 3 and kpi_tgl(e->>'d') <= d.d),
    coalesce(s.customer, '') || ' · tidak ada kabar 3 hari terakhir'
  from smx s, b,
    lateral (select g::date d from generate_series(greatest(b.d0, b.mulai, s.terima + 3), least(b.d1 - 1, b.today - 1), interval '1 day') g
             where extract(dow from g) <> 0) d
  where not coalesce(s.pending, false)
    and (not coalesce(s.archived, false) or s.fin > d.d)

  -- ---------- ARIK: benang sample dicek / diajukan <= 1 hari kerja ----------
  union all
  select 'Arik', 'Benang sample dicek/diajukan ≤1 hari kerja', 'Benang sample dicek/diajukan ≤1 hari kerja', s.so,
    s.benang_status in ('stok','diajukan') and kpi_tgl(s.benang_tgl) <= kpi_tambah_hk(s.terima, 1),
    coalesce(s.customer, '') || ' · diterima ' || to_char(s.terima, 'DD Mon') ||
      case when s.benang_status = 'stok' then ' · benang ada di stok ' || coalesce(to_char(kpi_tgl(s.benang_tgl), 'DD Mon'), '')
           when s.benang_status = 'diajukan' then ' · diajukan ' || coalesce(to_char(kpi_tgl(s.benang_tgl), 'DD Mon'), '')
           else ' · benang belum dicek/diajukan' end
  from smx s, b
  where s.terima >= greatest(b.d0, b.mulai) and s.terima < b.d1 and kpi_tambah_hk(s.terima, 1) < b.today

  -- ---------- ARIK: dokumen sample lengkap (spek, harga, foto) <= 1 hari kerja ----------
  union all
  select 'Arik', 'Dokumen sample lengkap (spek, harga, foto)', 'Dokumen sample lengkap (spek, harga, foto)', q.so,
    q.spek and q.harga and q.foto,
    coalesce(q.customer, '') || ' · selesai ' || to_char(q.fin, 'DD Mon') ||
      case when q.spek and q.harga and q.foto then ' · lengkap'
           else ' · kurang:' || case when not q.spek then ' spek' else '' end || case when not q.harga then ' harga' else '' end || case when not q.foto then ' foto' else '' end end
  from (
    select s.so, s.customer, s.fin,
      exists (select 1 from sm_spec_sheets ss where ss.sample_id = s.id
              and (ss.created_at at time zone 'Asia/Makassar')::date <= kpi_tambah_hk(s.fin, 1)) spek,
      coalesce(s.harga, 0) > 0 harga,
      jsonb_array_length(coalesce(s.photos,'[]'::jsonb)) + jsonb_array_length(coalesce(s.photos_bjadi,'[]'::jsonb)) > 0
      or exists (
        select 1 from customers c join archive_media m on m.customer_id = c.id
        left join production_styles ps on ps.id = m.style_id
        where lower(trim(s.customer)) in (lower(trim(coalesce(c.customer_name,''))), lower(trim(coalesce(c.company_name,''))))
          and coalesce(m.mime_type,'') like 'image/%'
          and (m.created_at at time zone 'Asia/Makassar')::date <= kpi_tambah_hk(s.fin, 1)
          and ( (ps.id is not null and lower(trim(ps.name)) = lower(trim(coalesce(s.style,''))))
                or (m.created_at at time zone 'Asia/Makassar')::date >= s.fin - 30 )) foto
    from smx s, b
    where s.selesai and s.fin >= greatest(b.d0, b.mulai) and s.fin < b.d1 and kpi_tambah_hk(s.fin, 1) < b.today
  ) q

  -- ---------- LEN: kedatangan benang dicatat tepat waktu ----------
  union all
  select 'Len', 'Kedatangan benang dicatat tepat waktu', 'benang_datang',
    coalesce(y.so, '-') || ' · order ' || to_char(y.order_date, 'DD Mon'),
    (y.arrived_at at time zone 'Asia/Makassar')::date <= y.order_date + 5,
    coalesce(y.customer, '') || ' · order ke supplier ' || to_char(y.order_date, 'DD Mon') || ' (estimasi datang 3–4 hari)'
      || coalesce(' · dicatat datang ' || to_char((y.arrived_at at time zone 'Asia/Makassar')::date, 'DD Mon'), ' · belum dicatat datang')
  from yarn_orders y, b
  where y.order_date is not null and y.order_date + 5 >= b.d0 and y.order_date + 5 < b.d1 and y.order_date + 5 < b.today
  union all
  select 'Len', 'Kedatangan benang dicatat tepat waktu', 'lot_hari_sama',
    'Lot ' || coalesce(nullif(l.lot_number,''), l.id::text) || ' · ' || coalesce(l.so, ''),
    (l.created_at at time zone 'Asia/Makassar')::date <= l.tanggal,
    coalesce(l.nama, '') || ' ' || coalesce(l.warna, '') || ' · datang ' || to_char(l.tanggal, 'DD Mon') || ' · diinput ' || to_char((l.created_at at time zone 'Asia/Makassar')::date, 'DD Mon')
  from yarn_lots l, b where l.tanggal >= b.d0 and l.tanggal < b.d1

  -- ---------- LEN: distribusi & setoran benang tercatat ----------
  union all
  select 'Len', 'Distribusi & setoran benang tercatat', 'input_hari_sama',
    u.jenis || ' #' || u.id,
    (u.created_at at time zone 'Asia/Makassar')::date <= u.tanggal,
    u.jenis || ' ' || to_char(u.tanggal, 'DD Mon') || ' · diinput ' || to_char((u.created_at at time zone 'Asia/Makassar')::date, 'DD Mon')
  from (
    select 'Distribusi' jenis, id, tanggal, created_at from yarn_distribusi
    union all select 'Setoran', id, tanggal, created_at from yarn_pengembalian
  ) u, b where u.tanggal >= b.d0 and u.tanggal < b.d1
  union all
  select 'Len', 'Distribusi & setoran benang tercatat', 'po_rajut_ada_distribusi',
    h.nota_number || ' · ' || coalesce(h.so, ''),
    exists (select 1 from yarn_distribusi d join yarn_lots l on l.id = d.lot_id
            where l.so like split_part(h.so, ' ', 1) || '%' and lower(trim(d.tukang)) = lower(trim(h.tukang_name))
              and d.tanggal <= kpi_tambah_hk((h.created_at at time zone 'Asia/Makassar')::date, 1)),
    'PO Rajut ' || coalesce(h.tukang_name, '') || ' · ' || to_char((h.created_at at time zone 'Asia/Makassar')::date, 'DD Mon') || ' · harus ada catatan benang keluar'
  from po_history h, b
  where h.tipe = 'Rajut' and h.jenis_order = 'Produksi' and not coalesce(h.voided, false)
    and (h.created_at at time zone 'Asia/Makassar')::date >= greatest(b.d0, b.mulai)
    and (h.created_at at time zone 'Asia/Makassar')::date < b.d1
    and kpi_tambah_hk((h.created_at at time zone 'Asia/Makassar')::date, 1) < b.today
  union all
  select 'Len', 'Distribusi & setoran benang tercatat', 'setoran_sebelum_kirim',
    x.so || ' · ' || coalesce(d.tukang, '') || ' #' || d.id,
    exists (select 1 from yarn_pengembalian p where p.dist_id = d.id
            and (p.created_at at time zone 'Asia/Makassar')::date <= kpi_tambah_hk(x.fs, 1)),
    'Sisa benang ' || coalesce(d.tukang, '') || ' · SO dikirim ' || to_char(x.fs, 'DD Mon') || ' · setoran belum dicatat'
  from (
    select p.so, (select min(tgl) from ship where ship.so like p.so || '%') fs
    from po_so_orders p where p.jenis_order = 'Produksi'
  ) x
  join yarn_lots l on l.so like x.so || '%'
  join yarn_distribusi d on d.lot_id = l.id, b
  where x.fs >= greatest(b.d0, b.mulai) and x.fs < b.d1 and kpi_tambah_hk(x.fs, 1) < b.today

  -- ---------- LEN: cek fisik benang mingguan (10 lot acak, diverifikasi orang lain) ----------
  union all
  select 'Len', 'Cek fisik benang mingguan', 'Cek fisik benang mingguan',
    'Minggu ' || to_char(wk.ws, 'DD Mon') || ' · ' || coalesce(c.nama, '') || ' ' || coalesce(c.warna, '') || coalesce(' · lot ' || nullif(c.lot_number,''), ''),
    c.qty_fisik is not null and c.diverifikasi_oleh is not null and c.diverifikasi_oleh <> c.dicek_oleh
      and abs(c.qty_fisik - coalesce(c.qty_sistem, 0)) <= greatest(0.02 * abs(coalesce(c.qty_sistem, 0)), 0.001),
    case when c.qty_fisik is null then 'belum dicek'
         when c.diverifikasi_oleh is null then 'belum diverifikasi'
         else 'sistem ' || round(coalesce(c.qty_sistem,0), 2) || ' · fisik ' || round(c.qty_fisik, 2) || ' ' || coalesce(c.satuan, '') end
  from b,
    lateral (select g::date ws from generate_series(date_trunc('week', b.d0), b.d1 - 1, interval '1 week') g
             where (g + interval '5 day')::date >= b.d0 and (g + interval '5 day')::date < b.d1
               and (g + interval '5 day')::date < b.today and g::date >= b.mulai - 3) wk
    join kpi_cek_fisik c on c.minggu = wk.ws
  union all
  -- minggu yang lotnya kurang dari 10 (tidak dibuka / tidak dicek) = sisa slot dihitung gagal
  select 'Len', 'Cek fisik benang mingguan', 'Cek fisik benang mingguan',
    'Minggu ' || to_char(wk.ws, 'DD Mon') || ' · slot ' || n, false, 'cek fisik minggu ini tidak dilakukan'
  from b,
    lateral (select g::date ws from generate_series(date_trunc('week', b.d0), b.d1 - 1, interval '1 week') g
             where (g + interval '5 day')::date >= b.d0 and (g + interval '5 day')::date < b.d1
               and (g + interval '5 day')::date < b.today and g::date >= b.mulai - 3) wk,
    generate_series(1, 10) n
  where n > (select count(*) from kpi_cek_fisik c where c.minggu = wk.ws)
)
select i.karyawan, i.kpi, i.grup, i.ref, i.ok, i.info,
  exists (select 1 from kpi_pengecualian e where e.kpi = i.grup and e.ref = i.ref) dikecualikan
from items i;
$fn$;

revoke all on function public.kpi_items(date) from public, anon, authenticated;

-- Ringkasan per KPI
create or replace function public.kpi_auto(p_bulan date)
returns table(karyawan text, kpi text, aktual numeric, pembilang bigint, penyebut bigint, keterangan text)
language sql stable set search_path = public as $fn$
with i as (select * from public.kpi_items(p_bulan) where not dikecualikan),
g as (
  select i.karyawan, i.kpi, count(*) filter (where ok) n, count(*) d,
    count(*) filter (where ok and grup = 'akurasi_po') n_acc, count(*) filter (where grup = 'akurasi_po') d_acc,
    count(*) filter (where ok and grup = 'arsip_customer') n_ars, count(*) filter (where grup = 'arsip_customer') d_ars
  from i group by 1, 2
),
mp as (
  select 'Manager Produksi' karyawan, 'Kualitas: tanpa retur dari customer' kpi, e, d from (
    select
      coalesce((select sum((x->>'totalQty')::numeric) from dr_data, jsonb_array_elements(data) x
        where key = 'dr_returns' and x->>'tanggal' ~ '^\d{4}-\d{2}-\d{2}$'
          and (x->>'tanggal')::date >= date_trunc('month', p_bulan) and (x->>'tanggal')::date < date_trunc('month', p_bulan) + interval '1 month'
          and coalesce(x->>'alasan','') in ('Cacat produksi','Ukuran tidak sesuai')), 0)::bigint e,
      coalesce((select sum((x->>'totalQty')::numeric) from dr_data, jsonb_array_elements(data) x
        where key = 'dr_shipments' and x->>'tanggal' ~ '^\d{4}-\d{2}-\d{2}$'
          and (x->>'tanggal')::date >= date_trunc('month', p_bulan) and (x->>'tanggal')::date < date_trunc('month', p_bulan) + interval '1 month'), 0)::bigint d
  ) q
),
kap as (select coalesce((select nullif(value,'')::int from sm_config where key = 'sm_kapasitas_harian'), 2) cap)
select g.karyawan, g.kpi,
  case
    when g.kpi = 'Tidak ambil sample di luar kapasitas' then
      case when g.d - g.n = 0 then 1 when g.d - g.n = 1 then 0.5 else 0 end
    when g.kpi = 'Data PO Tukang & Arsip Customer lengkap' then
      round(( case when g.d_acc > 0 then g.n_acc::numeric / g.d_acc else 1 end
            + case when g.d_ars > 0 then g.n_ars::numeric / g.d_ars else 1 end) / 2, 4)
    when g.d > 0 then round(g.n::numeric / g.d, 4)
  end,
  g.n, g.d,
  case g.kpi
    when 'Order dikirim tepat waktu' then g.n || '/' || g.d || ' SO produksi dikirim ≤ deadline PO Tukang'
    when 'Order produksi dikirim tepat waktu' then g.n || '/' || g.d || ' SO produksi dikirim ≤ deadline PO Tukang'
    when 'SO masuk PO Tukang ≤2 hari kerja' then g.n || '/' || g.d || ' SO Zoho masuk PO Tukang (+deadline) ≤2 hari kerja'
    when 'Kebutuhan benang dihitung ≤1 hari kerja' then g.n || '/' || g.d || ' SO Zoho sudah dihitung di Kalkulator benang ≤1 hari kerja'
    when 'Rijek customer diproses ≤3 hari kerja' then g.n || '/' || g.d || ' retur sudah masuk servis / PO Tukang ≤3 hari kerja'
    when 'Customer produksi di-update tiap minggu' then g.n || '/' || g.d || ' SO-minggu ada kabar ke customer (Kabari Customer / WA otomatis)'
    when 'Data PO Tukang & Arsip Customer lengkap' then
      'Akurasi nota ' || g.n_acc || '/' || g.d_acc || ' · Arsip Customer ' || g.n_ars || '/' || g.d_ars || ' SO (nilai = rata-rata keduanya)'
    when 'Tidak ambil sample di luar kapasitas' then
      (g.d - g.n) || ' sample diambil melebihi kapasitas ' || (select cap from kap) || ' pcs/hari tanpa persetujuan owner (dari ' || g.d || ' sample masuk)'
    when 'Sample selesai sesuai janji ke customer' then g.n || '/' || g.d || ' sample selesai ≤ tanggal janji ke customer'
    when 'Update status ke customer tiap 3 hari' then g.n || '/' || g.d || ' sample-hari ada kabar ke customer dalam 3 hari terakhir'
    when 'Benang sample dicek/diajukan ≤1 hari kerja' then g.n || '/' || g.d || ' sample benangnya dicek stok / diajukan ≤1 hari kerja'
    when 'Dokumen sample lengkap (spek, harga, foto)' then g.n || '/' || g.d || ' sample selesai punya spek, harga & foto ≤1 hari kerja'
    when 'Kedatangan benang dicatat tepat waktu' then g.n || '/' || g.d || ' order/lot benang dicatat datang tepat waktu'
    when 'Distribusi & setoran benang tercatat' then g.n || '/' || g.d || ' catatan benang keluar/setoran lengkap & tepat waktu'
    when 'Cek fisik benang mingguan' then g.n || '/' || g.d || ' lot cek fisik selisih ≤2% & diverifikasi (10 lot/minggu)'
    else g.n || '/' || g.d
  end
from g
union all
select mp.karyawan, mp.kpi,
  case when mp.d > 0 then round(greatest(0, 1 - 10 * greatest(0, mp.e::numeric / mp.d - 0.02)), 4) end,
  mp.e, mp.d,
  mp.e || ' pcs diretur (cacat produksi / ukuran tidak sesuai) dari ' || mp.d || ' pcs terkirim = retur '
    || case when mp.d > 0 then replace(round(100.0 * mp.e / mp.d, 1)::text, '.', ',') else '0' end || '% (batas 2%, tiap 1% di atasnya −10 poin)'
from mp
union all
-- KPI kejadian tanpa sample masuk = tetap 100
select 'Arik', 'Tidak ambil sample di luar kapasitas', 1, 0, 0, 'Belum ada sample masuk bulan ini'
where not exists (select 1 from g where g.karyawan = 'Arik' and g.kpi = 'Tidak ambil sample di luar kapasitas')
  and date_trunc('month', p_bulan)::date >= '2026-12-01'
  and date_trunc('month', p_bulan)::date <= (now() at time zone 'Asia/Makassar')::date;
$fn$;

revoke all on function public.kpi_auto(date) from public, anon, authenticated;

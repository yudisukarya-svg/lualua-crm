-- Skor KPI: KPI tanpa data dihitung 0 selama bulan berjalan; setelah bulan tutup dianggap tercapai (tidak ada kejadian).
do $$
declare d text;
begin
  select pg_get_functiondef('public.kpi_ringkasan(date)'::regprocedure) into d;
  d := replace(d, $a$      case when count(h.aktual) = 0 then null
           else round(100 * sum(h.skor) / nullif(100 * sum(h.bobot) filter (where h.aktual is not null), 0), 1) end skor,$a$,
  $a$      -- KPI tanpa data: bulan berjalan = 0 (belum didapat); bulan sudah tutup = dianggap tercapai (tidak ada kejadian)
      case when count(h.aktual) = 0 and date_trunc('month', p_bulan) >= date_trunc('month', now() at time zone 'Asia/Makassar') then null
           else round(sum(coalesce(h.skor,
             case when date_trunc('month', p_bulan) < date_trunc('month', now() at time zone 'Asia/Makassar') then 100 * h.bobot else 0 end)), 1) end skor,$a$);
  if strpos(d, 'KPI tanpa data') = 0 then raise exception 'pola tidak ketemu'; end if;
  execute d;
end $$;

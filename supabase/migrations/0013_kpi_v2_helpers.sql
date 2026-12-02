-- KPI v2 (Des 2026): helper hari kerja, kolom baru Sample Management, tabel pengecualian & cek fisik.
create or replace function public.kpi_tambah_hk(p_tgl date, p_n int)
returns date language plpgsql stable set search_path = public as $$
declare c date := p_tgl; k int := 0; g int := 0;
begin
  if p_tgl is null then return null; end if;
  while k < coalesce(p_n,0) and g < 400 loop
    c := c + 1; g := g + 1;
    if extract(dow from c) <> 0 and not exists (select 1 from planning_holidays h where h.date = c) then k := k + 1; end if;
  end loop;
  return c;
end $$;

create or replace function public.kpi_tgl(p text)
returns date language sql immutable as $$
  select case when left(coalesce(p,''),10) ~ '^\d{4}-\d{2}-\d{2}$' then left(p,10)::date end;
$$;

alter table public.sm_samples
  add column if not exists benang_status text,
  add column if not exists benang_tgl text,
  add column if not exists over_kapasitas boolean default false,
  add column if not exists ok_owner_at timestamptz,
  add column if not exists ok_owner_note text;

insert into public.sm_config(key, value) values ('sm_kapasitas_harian','2') on conflict (key) do nothing;

alter table public.kpi_definisi
  add column if not exists gerbang_min numeric,
  add column if not exists potong_min numeric,
  add column if not exists mode text default 'rasio';

create table if not exists public.kpi_pengecualian (
  id bigserial primary key, kpi text not null, ref text not null, alasan text not null,
  created_by uuid default auth.uid(), created_at timestamptz default now(), unique (kpi, ref));
alter table public.kpi_pengecualian enable row level security;
drop policy if exists kpi_pengecualian_read on public.kpi_pengecualian;
create policy kpi_pengecualian_read on public.kpi_pengecualian for select to authenticated using (true);
drop policy if exists kpi_pengecualian_owner on public.kpi_pengecualian;
create policy kpi_pengecualian_owner on public.kpi_pengecualian for all to authenticated
  using (public.kpi_is_owner()) with check (public.kpi_is_owner());

create table if not exists public.kpi_cek_fisik (
  id bigserial primary key, minggu date not null, sumber text not null, ref_id bigint not null,
  so text, nama text, warna text, lot_number text, satuan text,
  qty_sistem numeric, qty_fisik numeric, dicek_oleh uuid, dicek_at timestamptz,
  diverifikasi_oleh uuid, diverifikasi_at timestamptz, catatan text,
  unique (minggu, sumber, ref_id));
alter table public.kpi_cek_fisik enable row level security;
drop policy if exists kpi_cek_fisik_read on public.kpi_cek_fisik;
create policy kpi_cek_fisik_read on public.kpi_cek_fisik for select to authenticated using (true);

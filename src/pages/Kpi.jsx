import { useCallback, useEffect, useMemo, useState } from "react";
import { ChevronLeft, ChevronRight, Loader2, RefreshCw, Save, AlertTriangle, ChevronDown, ChevronUp, Ban, Check, X, Scale } from "lucide-react";
import PageHeader from "@/components/PageHeader";
import EmptyState from "@/components/EmptyState";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/use-toast";
import { supabase } from "@/lib/supabase";
import { cn } from "@/lib/utils";

// ---------- helpers ----------
const firstOfMonth = (d) => new Date(d.getFullYear(), d.getMonth(), 1);
const addMonths = (d, n) => new Date(d.getFullYear(), d.getMonth() + n, 1);
const iso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-01`;
const monthLabel = (d) => new Intl.DateTimeFormat("id-ID", { month: "long", year: "numeric" }).format(d);
const pct = (v, digits = 0) => (v == null ? "–" : `${(Number(v) * 100).toFixed(digits).replace(".", ",")}%`);
const num1 = (v) => (v == null ? "–" : Number(v).toFixed(1).replace(".", ","));
const rp = (v) => (v == null ? "–" : `Rp ${Math.round(Number(v)).toLocaleString("id-ID")}`);

function tierLabel(skor) {
  if (skor == null) return "Belum ada data";
  if (skor >= 90) return "Tier 100%";
  if (skor >= 80) return "Tier 75%";
  if (skor >= 70) return "Tier 50%";
  return "Di bawah 70";
}
function skorColor(skor) {
  if (skor == null) return "text-muted-foreground";
  if (skor >= 90) return "text-green-700";
  if (skor >= 80) return "text-emerald-700";
  if (skor >= 70) return "text-amber-700";
  return "text-red-700";
}
function barColor(nilai) {
  if (nilai == null) return "bg-muted";
  if (nilai >= 100) return "bg-green-600";
  if (nilai >= 80) return "bg-emerald-500";
  if (nilai >= 60) return "bg-amber-500";
  return "bg-red-500";
}

// ---------- page ----------
export default function Kpi() {
  const { toast } = useToast();
  const [month, setMonth] = useState(() => firstOfMonth(new Date()));
  const [isOwner, setIsOwner] = useState(false);
  const [rows, setRows] = useState(null);
  const [summary, setSummary] = useState([]);
  const [err, setErr] = useState(null);
  const [selected, setSelected] = useState(null);
  const [drafts, setDrafts] = useState({}); // key -> {aktual, catatan}
  const [saving, setSaving] = useState(null);
  const [bonusMax, setBonusMax] = useState("");
  const [myKaryawan, setMyKaryawan] = useState(null);
  const [rincian, setRincian] = useState({}); // karyawan -> rows | "loading"
  const [openDetail, setOpenDetail] = useState({}); // kpi nama -> bool

  const bulan = iso(month);
  const isCurrent = iso(firstOfMonth(new Date())) === bulan;

  const load = useCallback(async () => {
    setRows(null);
    setErr(null);
    try {
      const [own, hasil, ring, me] = await Promise.all([
        supabase.rpc("kpi_is_owner"),
        supabase.rpc("kpi_hasil", { p_bulan: bulan }),
        supabase.rpc("kpi_ringkasan", { p_bulan: bulan }),
        supabase.rpc("kpi_my_karyawan"),
      ]);
      setMyKaryawan(me.data ?? null);
      setRincian({});
      if (hasil.error) throw hasil.error;
      if (ring.error) throw ring.error;
      setIsOwner(!!own.data);
      setRows(hasil.data ?? []);
      setSummary(ring.data ?? []);
      const max = ring.data?.find((r) => r.bonus_max != null)?.bonus_max;
      if (max != null) setBonusMax(String(Math.round(max)));
      setDrafts({});
    } catch (e) {
      setErr(e.message ?? String(e));
    }
  }, [bulan]);

  useEffect(() => { load(); }, [load]);

  useEffect(() => {
    if (summary.length && !summary.find((s) => s.karyawan === selected)) setSelected(summary[0].karyawan);
  }, [summary, selected]);

  const byKaryawan = useMemo(() => {
    const m = {};
    for (const r of rows ?? []) (m[r.karyawan] ||= []).push(r);
    return m;
  }, [rows]);

  const keyOf = (r) => `${r.karyawan}|${r.nama}`;

  async function saveManual(r) {
    const d = drafts[keyOf(r)] ?? {};
    const raw = d.aktual ?? (r.aktual == null ? "" : String(+(r.aktual * 100).toFixed(2)));
    const catatan = d.catatan ?? (r.keterangan ?? "");
    setSaving(keyOf(r));
    try {
      if (String(raw).trim() === "") {
        const { error } = await supabase.from("kpi_manual").delete().match({ bulan, karyawan: r.karyawan, nama: r.nama });
        if (error) throw error;
      } else {
        const v = Number(String(raw).replace(",", "."));
        if (!Number.isFinite(v) || v < 0 || v > 150) throw new Error("Isi angka 0–150 (dalam %).");
        const { error } = await supabase.from("kpi_manual").upsert(
          { bulan, karyawan: r.karyawan, nama: r.nama, aktual: v / 100, catatan: catatan || null, updated_at: new Date().toISOString() },
          { onConflict: "bulan,karyawan,nama" }
        );
        if (error) throw error;
      }
      toast({ title: "Tersimpan", description: `${r.karyawan} · ${r.nama}` });
      await load();
    } catch (e) {
      toast({ title: "Gagal menyimpan", description: e.message, variant: "destructive" });
    } finally {
      setSaving(null);
    }
  }

  async function toggleFatal(s) {
    const next = !s.fatal;
    const { error } = await supabase.from("kpi_fatal").upsert(
      { bulan, karyawan: s.karyawan, fatal: next, updated_at: new Date().toISOString() },
      { onConflict: "bulan,karyawan" }
    );
    if (error) return toast({ title: "Gagal menyimpan", description: error.message, variant: "destructive" });
    toast({ title: next ? "Kesalahan fatal dicatat" : "Kesalahan fatal dihapus", description: `${s.karyawan} · bonus ${next ? "dipotong 50%" : "normal"}` });
    load();
  }

  async function loadRincian(karyawan) {
    setRincian((x) => ({ ...x, [karyawan]: "loading" }));
    const { data, error } = await supabase.rpc("kpi_rincian", { p_bulan: bulan, p_karyawan: karyawan });
    if (error) {
      toast({ title: "Gagal memuat rincian", description: error.message, variant: "destructive" });
      setRincian((x) => ({ ...x, [karyawan]: undefined }));
      return;
    }
    setRincian((x) => ({ ...x, [karyawan]: data ?? [] }));
  }

  function toggleDetail(karyawan, nama) {
    const k = `${karyawan}|${nama}`;
    setOpenDetail((x) => ({ ...x, [k]: !x[k] }));
    if (rincian[karyawan] === undefined) loadRincian(karyawan);
  }

  async function kecualikan(it, karyawan) {
    if (it.dikecualikan) {
      if (!window.confirm(`Batalkan pengecualian ${it.ref}? Item ini akan dihitung lagi.`)) return;
      const { error } = await supabase.from("kpi_pengecualian").delete().match({ kpi: it.grup, ref: it.ref });
      if (error) return toast({ title: "Gagal", description: error.message, variant: "destructive" });
    } else {
      const alasan = window.prompt(`Kecualikan "${it.ref}" dari KPI?\nTulis alasannya (mis. mesin rusak, customer ganti desain):`, "");
      if (alasan == null) return;
      if (!alasan.trim()) return toast({ title: "Alasan wajib diisi", variant: "destructive" });
      const { error } = await supabase.from("kpi_pengecualian").insert({ kpi: it.grup, ref: it.ref, alasan: alasan.trim() });
      if (error) return toast({ title: "Gagal", description: error.message, variant: "destructive" });
    }
    toast({ title: it.dikecualikan ? "Pengecualian dibatalkan" : "Dikecualikan", description: it.ref });
    await load();
    loadRincian(karyawan);
  }

  async function saveBonusMax() {
    const v = Number(String(bonusMax).replace(/\./g, ""));
    if (!Number.isFinite(v) || v < 0) return toast({ title: "Angka tidak valid", variant: "destructive" });
    const { error } = await supabase.from("kpi_settings").upsert({ id: 1, bonus_max: v, updated_at: new Date().toISOString() });
    if (error) return toast({ title: "Gagal menyimpan", description: error.message, variant: "destructive" });
    toast({ title: "Bonus maksimal disimpan", description: rp(v) });
    load();
  }

  const header = (
    <PageHeader
      title={isOwner ? "KPI & Bonus" : "KPI Saya"}
      subtitle={isOwner
        ? "Skor KPI bulanan Arik, Tata, Len dan Manager Produksi — dihitung otomatis dari Sample Management, PO Tukang, Dispatch, Zoho dan Stock Benang. Klik \"Lihat yang gagal\" untuk rincian dan pengecualian."
        : "Skor KPI bulanan Anda. Sebagian besar dihitung otomatis dari data aplikasi yang Anda isi setiap hari."}
    >
      <Button variant="outline" onClick={load} disabled={!rows}><RefreshCw className="h-4 w-4" /> Muat ulang</Button>
    </PageHeader>
  );

  const monthBar = (
    <div className="mb-5 flex flex-wrap items-center gap-2">
      <Button variant="outline" size="icon" onClick={() => setMonth((m) => addMonths(m, -1))} aria-label="Bulan sebelumnya"><ChevronLeft className="h-4 w-4" /></Button>
      <div className="min-w-[10rem] text-center text-lg font-semibold capitalize">{monthLabel(month)}</div>
      <Button variant="outline" size="icon" onClick={() => setMonth((m) => addMonths(m, 1))} disabled={isCurrent} aria-label="Bulan berikutnya"><ChevronRight className="h-4 w-4" /></Button>
      {isCurrent && <span className="rounded-full bg-blue-100 px-2.5 py-0.5 text-xs font-medium text-blue-900">Sementara · bulan berjalan</span>}
      {summary[0]?.uji_coba && <span className="rounded-full bg-amber-100 px-2.5 py-0.5 text-xs font-medium text-amber-900">Uji coba · bonus tidak dibayar</span>}
    </div>
  );

  if (err) return <>{header}<EmptyState title="Gagal memuat KPI" description={err} /></>;
  if (!rows) return <>{header}{monthBar}<p className="flex items-center justify-center gap-2 py-12 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" /> Menghitung KPI…</p></>;
  if (!rows.length) return <>{header}<EmptyState title="Tidak ada KPI untuk akun ini" description="KPI hanya tersedia untuk karyawan yang terdaftar di sistem bonus." /></>;

  const multi = summary.length > 1;
  const shown = selected ?? summary[0]?.karyawan;
  const list = byKaryawan[shown] ?? [];

  return (
    <>
      {header}
      {monthBar}

      {/* Summary cards */}
      <div className={cn("mb-5 grid gap-3", multi ? "grid-cols-1 sm:grid-cols-2 xl:grid-cols-4" : "grid-cols-1 sm:max-w-sm")}>
        {summary.map((s) => {
          const active = s.karyawan === shown;
          return (
            <Card key={s.karyawan}
              onClick={() => multi && setSelected(s.karyawan)}
              className={cn("p-4 transition-colors", multi && "cursor-pointer", active && multi ? "border-primary ring-1 ring-primary" : multi && "hover:bg-muted/40")}>
              <div className="flex items-start justify-between gap-2">
                <div>
                  <p className="font-semibold">{s.karyawan}</p>
                  <p className="text-xs text-muted-foreground">{s.fokus}</p>
                </div>
                <div className="text-right">
                  <p className={cn("text-3xl font-bold leading-none", skorColor(s.skor))}>{num1(s.skor)}</p>
                  <p className="mt-1 text-xs text-muted-foreground">{tierLabel(s.skor)}</p>
                </div>
              </div>
              <p className={cn("mt-3 text-xs", s.kpi_terisi < s.kpi_total ? "font-medium text-amber-800" : "text-muted-foreground")}>
                {s.kpi_terisi}/{s.kpi_total} KPI sudah ada nilai
                {s.kpi_terisi < s.kpi_total && " — KPI yang belum ada datanya dihitung 0, jadi skor & bonus belum final"}
              </p>
              {s.evaluasi && (
                <p className="mt-2 rounded bg-red-100 px-2 py-1 text-xs font-medium text-red-900">Perlu evaluasi — skor di bawah 60{isCurrent ? " (sementara)" : ""}</p>
              )}
              {s.gerbang_gagal?.length > 0 && (
                <p className="mt-2 flex items-start gap-1 text-xs text-red-700"><Ban className="mt-0.5 h-3.5 w-3.5 shrink-0" /> Bonus hangus: {s.gerbang_gagal.join(", ")}</p>
              )}
              {s.potong?.length > 0 && (
                <p className="mt-2 flex items-start gap-1 text-xs text-amber-800"><AlertTriangle className="mt-0.5 h-3.5 w-3.5 shrink-0" /> Bonus −50%: {s.potong.join(", ")}</p>
              )}
              {isOwner && (
                <div className="mt-3 flex items-center justify-between gap-2 border-t pt-3">
                  <div>
                    <p className="text-xs text-muted-foreground">Bonus{s.fatal ? " (−50% fatal)" : ""}</p>
                    <p className="font-semibold">{rp(s.bonus_rp)}</p>
                  </div>
                  <label className="flex items-center gap-2 text-xs" onClick={(e) => e.stopPropagation()}>
                    <input type="checkbox" checked={!!s.fatal} onChange={() => toggleFatal(s)} className="h-4 w-4" />
                    Kesalahan fatal
                  </label>
                </div>
              )}
              {!isOwner && s.fatal && (
                <p className="mt-3 flex items-center gap-1 text-xs text-red-700"><AlertTriangle className="h-3.5 w-3.5" /> Ada kesalahan fatal bulan ini</p>
              )}
            </Card>
          );
        })}
      </div>

      {/* KPI detail */}
      <h2 className="mb-3 font-semibold">KPI {shown}</h2>
      <div className="space-y-3">
        {list.map((r) => {
          const k = keyOf(r);
          const editable = isOwner && r.sumber === "manual";
          const d = drafts[k] ?? {};
          return (
            <Card key={k} className="p-4">
              <div className="flex flex-wrap items-start justify-between gap-2">
                <div className="min-w-0 flex-1">
                  <p className="font-medium">{r.nama}</p>
                  <p className="mt-0.5 text-xs text-muted-foreground">{r.cara_ukur}</p>
                </div>
                <div className="flex flex-wrap items-center gap-1">
                  {r.gerbang_min != null && (
                    <span className={cn("rounded-full px-2 py-0.5 text-xs font-medium", r.gerbang_gagal ? "bg-red-600 text-white" : "bg-red-50 text-red-800")}>
                      Gerbang {pct(r.gerbang_min)}{r.gerbang_gagal ? " · GAGAL" : ""}
                    </span>
                  )}
                  <span className={cn("rounded-full px-2 py-0.5 text-xs font-medium",
                    r.sumber === "auto" ? "bg-slate-100 text-slate-800" : "bg-yellow-100 text-yellow-900")}>
                    {r.sumber === "auto" ? "Otomatis" : "Manual"}
                  </span>
                </div>
              </div>

              <div className="mt-3 grid grid-cols-3 gap-2 text-sm">
                <div><p className="text-xs text-muted-foreground">Aktual</p><p className="font-semibold">{pct(r.aktual, 1)}</p></div>
                <div><p className="text-xs text-muted-foreground">Target</p><p>{pct(r.target)}</p></div>
                <div><p className="text-xs text-muted-foreground">Bobot</p><p>{pct(r.bobot)}</p></div>
              </div>

              <div className="mt-2 flex items-center gap-2">
                <div className="h-2 flex-1 overflow-hidden rounded-full bg-muted">
                  <div className={cn("h-full rounded-full", barColor(r.nilai))} style={{ width: `${Math.min(100, r.nilai ?? 0)}%` }} />
                </div>
                <span className="w-24 text-right text-xs text-muted-foreground">nilai {num1(r.nilai)} · +{num1(r.skor)}</span>
              </div>

              {r.sumber === "auto" && r.keterangan && <p className="mt-2 text-xs text-muted-foreground">{r.keterangan}</p>}
              {r.sumber === "auto" && (
                <RincianKpi
                  open={!!openDetail[`${r.karyawan}|${r.nama}`]}
                  onToggle={() => toggleDetail(r.karyawan, r.nama)}
                  rows={rincian[r.karyawan]}
                  nama={r.nama}
                  isOwner={isOwner}
                  onKecualikan={(it) => kecualikan(it, r.karyawan)}
                />
              )}
              {r.sumber === "manual" && !editable && (
                <p className="mt-2 text-xs text-muted-foreground">{r.aktual == null ? "Belum diisi oleh owner." : r.keterangan}</p>
              )}

              {editable && (
                <div className="mt-3 flex flex-wrap items-center gap-2 border-t pt-3">
                  <div className="flex items-center gap-1">
                    <Input inputMode="decimal" className="w-20" placeholder="%"
                      value={d.aktual ?? (r.aktual == null ? "" : String(+(r.aktual * 100).toFixed(2)))}
                      onChange={(e) => setDrafts((x) => ({ ...x, [k]: { ...x[k], aktual: e.target.value } }))} />
                    <span className="text-sm text-muted-foreground">%</span>
                  </div>
                  <Input className="min-w-[10rem] flex-1" placeholder="Catatan (opsional)"
                    value={d.catatan ?? (r.keterangan ?? "")}
                    onChange={(e) => setDrafts((x) => ({ ...x, [k]: { ...x[k], catatan: e.target.value } }))} />
                  <Button size="sm" onClick={() => saveManual(r)} disabled={saving === k}>
                    {saving === k ? <Loader2 className="h-4 w-4 animate-spin" /> : <Save className="h-4 w-4" />} Simpan
                  </Button>
                </div>
              )}
            </Card>
          );
        })}
      </div>

      {isOwner && <IzinKapasitas onChanged={load} />}
      {(isOwner || myKaryawan === "Len" || myKaryawan === "Tata") && (
        <CekFisik myKaryawan={myKaryawan} isOwner={isOwner} onChanged={load} />
      )}

      {/* Rules + owner settings */}
      <Card className="mt-6 p-4 text-sm">
        <p className="font-semibold">Cara penilaian</p>
        <ul className="mt-2 list-disc space-y-1 pl-5 text-muted-foreground">
          <li>Nilai tiap KPI = aktual ÷ target × 100 (maksimal 100). Skor = jumlah nilai × bobot. Selama bulan berjalan, KPI yang belum ada datanya dihitung 0. Setelah bulan tutup, KPI yang memang tidak ada kejadiannya (mis. tidak ada retur) dianggap tercapai.</li>
          <li>Skor ≥90 = bonus 100% · 80–89 = 75% · 70–79 = 50% · di bawah 70 = tidak ada bonus.</li>
          <li><strong>Skor di bawah 60 = SOP tidak dijalankan → perlu evaluasi</strong> dengan owner.</li>
          <li><strong>KPI gerbang</strong>: kalau aktualnya di bawah batas gerbang, bonus bulan itu hangus walaupun skor total tinggi.</li>
          <li>Sample di luar kapasitas tanpa izin owner: 1 kejadian = bonus −50%, 2 kejadian = bonus hangus.</li>
          <li>Kesalahan fatal di bulan itu memotong bonus 50%.</li>
          <li>Hal di luar kendali (mesin rusak, customer ganti desain, ekspedisi telat) hanya bisa dikecualikan oleh owner, dengan alasan tercatat.</li>
          <li>KPI baru berlaku untuk data mulai 3 Desember 2026. Skor bulan berjalan masih sementara.</li>
        </ul>
        {isOwner && (
          <div className="mt-4 flex flex-wrap items-center gap-2 border-t pt-4">
            <span className="text-sm">Bonus maksimal per orang</span>
            <Input inputMode="numeric" className="w-36" value={bonusMax} onChange={(e) => setBonusMax(e.target.value)} />
            <Button size="sm" variant="outline" onClick={saveBonusMax}><Save className="h-4 w-4" /> Simpan</Button>
          </div>
        )}
      </Card>
    </>
  );
}

// ---------- Rincian item yang gagal / dikecualikan ----------
function RincianKpi({ open, onToggle, rows, nama, isOwner, onKecualikan }) {
  const list = Array.isArray(rows) ? rows.filter((x) => x.kpi === nama) : [];
  const gagal = list.filter((x) => !x.dikecualikan);
  const kecuali = list.filter((x) => x.dikecualikan);
  return (
    <div className="mt-2">
      <button type="button" onClick={onToggle} className="flex items-center gap-1 text-xs font-medium text-primary hover:underline">
        {open ? <ChevronUp className="h-3.5 w-3.5" /> : <ChevronDown className="h-3.5 w-3.5" />} Lihat yang gagal{Array.isArray(rows) ? ` (${gagal.length})` : ""}
      </button>
      {open && (
        <div className="mt-2 max-h-80 overflow-y-auto rounded border bg-muted/30 p-2 text-xs">
          {rows === "loading" || rows === undefined ? (
            <p className="flex items-center gap-2 text-muted-foreground"><Loader2 className="h-3.5 w-3.5 animate-spin" /> Memuat…</p>
          ) : !list.length ? (
            <p className="text-muted-foreground">Tidak ada item yang gagal. 👍</p>
          ) : (
            <ul className="space-y-1">
              {[...gagal, ...kecuali].map((it) => (
                <li key={it.grup + it.ref} className={cn("flex items-start gap-2 rounded px-1 py-1", it.dikecualikan && "opacity-60")}>
                  <div className="min-w-0 flex-1">
                    <p className="font-medium">{it.ref}</p>
                    <p className="text-muted-foreground">{it.info}</p>
                    {it.dikecualikan && <p className="text-emerald-700">Dikecualikan: {it.alasan}</p>}
                  </div>
                  {isOwner && (
                    <Button size="sm" variant="outline" className="h-7 shrink-0 px-2 text-xs" onClick={() => onKecualikan(it)}>
                      {it.dikecualikan ? "Batalkan" : "Kecualikan"}
                    </Button>
                  )}
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  );
}

// ---------- Owner: sample di luar kapasitas ----------
function IzinKapasitas({ onChanged }) {
  const { toast } = useToast();
  const [rows, setRows] = useState(null);
  const load = useCallback(async () => {
    const { data, error } = await supabase.rpc("kpi_sample_izin");
    if (error) { setRows([]); return; }
    setRows(data ?? []);
  }, []);
  useEffect(() => { load(); }, [load]);

  async function putus(r, setuju) {
    const catatan = setuju ? window.prompt(`Setujui ${r.so} (${r.customer}) di luar kapasitas?\nCatatan (opsional):`, "") : "";
    if (setuju && catatan == null) return;
    if (!setuju && !window.confirm(`Tarik persetujuan untuk ${r.so}?`)) return;
    const { error } = await supabase.rpc("kpi_sample_setujui", { p_id: r.id, p_setuju: setuju, p_catatan: catatan || null });
    if (error) return toast({ title: "Gagal", description: error.message, variant: "destructive" });
    toast({ title: setuju ? "Disetujui" : "Persetujuan ditarik", description: `${r.so} — sample aktif lagi saat app Sample dibuka` });
    load(); onChanged?.();
  }

  if (!rows || !rows.length) return null;
  return (
    <Card className="mt-6 p-4">
      <p className="font-semibold">Sample di luar kapasitas</p>
      <p className="mt-0.5 text-xs text-muted-foreground">Sample yang diambil saat kapasitas harian penuh. Tanpa persetujuan Anda dihitung sebagai pelanggaran di KPI Arik.</p>
      <ul className="mt-3 space-y-2 text-sm">
        {rows.map((r) => (
          <li key={r.id} className="flex flex-wrap items-center gap-2 rounded border p-2">
            <div className="min-w-0 flex-1">
              <p className="font-medium">{r.so} · {r.customer}</p>
              <p className="text-xs text-muted-foreground">
                {r.style} · {r.qty} pcs · mulai {r.tgl_mulai} ({r.pcs_hari_itu} pcs, kapasitas {r.kapasitas}) · diterima {r.diterima}
                {r.pending && !r.ok_owner_at ? " · PENDING menunggu Anda" : ""}
              </p>
              {r.ok_owner_at && <p className="text-xs text-emerald-700">Disetujui{r.ok_owner_note ? ` — ${r.ok_owner_note}` : ""}</p>}
            </div>
            {r.ok_owner_at ? (
              <Button size="sm" variant="outline" onClick={() => putus(r, false)}><X className="h-4 w-4" /> Tarik</Button>
            ) : (
              <Button size="sm" onClick={() => putus(r, true)}><Check className="h-4 w-4" /> Setujui</Button>
            )}
          </li>
        ))}
      </ul>
    </Card>
  );
}

// ---------- Cek fisik benang mingguan ----------
function CekFisik({ myKaryawan, isOwner, onChanged }) {
  const { toast } = useToast();
  const [rows, setRows] = useState(null);
  const [draft, setDraft] = useState({});
  const [busy, setBusy] = useState(null);
  const bisaIsi = isOwner || myKaryawan === "Len";
  const bisaVerif = isOwner || myKaryawan === "Tata";

  const load = useCallback(async () => {
    const { data, error } = await supabase.rpc("kpi_cf_minggu");
    if (error) { toast({ title: "Gagal memuat cek fisik", description: error.message, variant: "destructive" }); setRows([]); return; }
    setRows(data ?? []);
  }, [toast]);
  useEffect(() => { load(); }, [load]);

  async function isi(r) {
    const raw = draft[r.id];
    const v = Number(String(raw ?? "").replace(",", "."));
    if (raw == null || String(raw).trim() === "" || !Number.isFinite(v) || v < 0) return toast({ title: "Isi qty fisik (angka)", variant: "destructive" });
    setBusy(r.id);
    const { error } = await supabase.rpc("kpi_cf_isi", { p_id: r.id, p_qty: v, p_catatan: null });
    setBusy(null);
    if (error) return toast({ title: "Gagal", description: error.message, variant: "destructive" });
    load(); onChanged?.();
  }
  async function verif(r) {
    setBusy(r.id);
    const { error } = await supabase.rpc("kpi_cf_verifikasi", { p_id: r.id });
    setBusy(null);
    if (error) return toast({ title: "Gagal", description: error.message, variant: "destructive" });
    load(); onChanged?.();
  }

  const fmt = (v) => (v == null ? "–" : Number(v).toLocaleString("id-ID", { maximumFractionDigits: 3 }));
  const selisihOk = (r) => r.qty_fisik != null && Math.abs(r.qty_fisik - (r.qty_sistem ?? 0)) <= Math.max(0.02 * Math.abs(r.qty_sistem ?? 0), 0.001);
  const done = (rows ?? []).filter((r) => r.diverifikasi_oleh).length;

  return (
    <Card className="mt-6 p-4">
      <p className="flex items-center gap-2 font-semibold"><Scale className="h-4 w-4" /> Cek fisik benang minggu ini</p>
      <p className="mt-0.5 text-xs text-muted-foreground">
        Sistem memilih 10 lot acak tiap Senin. Len menimbang dan mengisi qty fisik (angka sistem disembunyikan sampai diisi), lalu Tata/owner memverifikasi.
        Lulus jika selisih ≤2%. Harus selesai sebelum Sabtu. {rows ? `${done}/${rows.length} sudah diverifikasi.` : ""}
      </p>
      {!rows ? (
        <p className="mt-3 flex items-center gap-2 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" /> Memuat…</p>
      ) : !rows.length ? (
        <p className="mt-3 text-sm text-muted-foreground">Belum ada lot benang untuk dicek.</p>
      ) : (
        <ul className="mt-3 space-y-2 text-sm">
          {rows.map((r) => (
            <li key={r.id} className="flex flex-wrap items-center gap-2 rounded border p-2">
              <div className="min-w-0 flex-1">
                <p className="font-medium">{r.nama} {r.warna}</p>
                <p className="text-xs text-muted-foreground">
                  {r.sumber === "stock" ? "Stok umum" : `SO ${r.so ?? "-"}`}{r.lot_number ? ` · lot ${r.lot_number}` : ""} · {r.satuan}
                </p>
                {r.qty_fisik != null && (
                  <p className={cn("text-xs", selisihOk(r) ? "text-emerald-700" : "text-red-700")}>
                    Fisik {fmt(r.qty_fisik)} · sistem {fmt(r.qty_sistem)} · {selisihOk(r) ? "lulus" : "selisih > 2%"}
                    {r.diverifikasi_oleh ? " · ✓ diverifikasi" : " · menunggu verifikasi"}
                  </p>
                )}
              </div>
              {r.qty_fisik == null && bisaIsi && (
                <div className="flex items-center gap-1">
                  <Input inputMode="decimal" className="w-24" placeholder={r.satuan}
                    value={draft[r.id] ?? ""} onChange={(e) => setDraft((x) => ({ ...x, [r.id]: e.target.value }))} />
                  <Button size="sm" onClick={() => isi(r)} disabled={busy === r.id}>Simpan</Button>
                </div>
              )}
              {r.qty_fisik != null && !r.diverifikasi_oleh && bisaVerif && (
                <Button size="sm" variant="outline" onClick={() => verif(r)} disabled={busy === r.id}><Check className="h-4 w-4" /> Verifikasi</Button>
              )}
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}

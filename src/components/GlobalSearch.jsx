import { useState, useEffect, useRef, useMemo } from "react";
import { useNavigate } from "react-router-dom";
import { Search, Users, Package, Loader2, FileText, Shapes, FlaskConical, ExternalLink } from "lucide-react";
import { supabase } from "@/lib/supabase";
import { Input } from "@/components/ui/input";
import { cn } from "@/lib/utils";

// Pencarian satu kotak: SO, customer, style, sample (fungsi Supabase cari_global) + projects CRM.
const ICON = { SO: FileText, Customer: Users, Style: Shapes, Sample: FlaskConical, Project: Package };
const BADGE = {
  "Lewat deadline": "bg-red-100 text-red-900",
  "Terkirim telat": "bg-amber-100 text-amber-900",
  Terkirim: "bg-green-100 text-green-900",
};

export default function GlobalSearch() {
  const [term, setTerm] = useState("");
  const [rows, setRows] = useState([]);
  const [open, setOpen] = useState(false);
  const [loading, setLoading] = useState(false);
  const [active, setActive] = useState(0);
  const boxRef = useRef(null);
  const inputRef = useRef(null);
  const navigate = useNavigate();

  // Ctrl+K / Cmd+K membuka pencarian dari halaman mana pun
  useEffect(() => {
    const onKey = (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") { e.preventDefault(); inputRef.current?.focus(); setOpen(true); }
    };
    const onClick = (e) => { if (boxRef.current && !boxRef.current.contains(e.target)) setOpen(false); };
    window.addEventListener("keydown", onKey);
    document.addEventListener("mousedown", onClick);
    return () => { window.removeEventListener("keydown", onKey); document.removeEventListener("mousedown", onClick); };
  }, []);

  useEffect(() => {
    const q = term.trim();
    if (q.length < 2) { setRows([]); return undefined; }
    let alive = true;
    const t = setTimeout(async () => {
      setLoading(true);
      const like = `%${q}%`;
      const [g, proj] = await Promise.all([
        supabase.rpc("cari_global", { q }),
        supabase.from("projects").select("id, project_number, project_name, customers(customer_name)")
          .or(`project_name.ilike.${like},project_number.ilike.${like}`).limit(4),
      ]);
      if (!alive) return;
      const projects = (proj.data ?? []).map((p) => ({
        tipe: "Project", urut: 5, judul: `${p.project_number ?? ""} ${p.project_name ?? ""}`.trim(),
        sub: p.customers?.customer_name ?? "", link: `/projects/${p.id}`,
      }));
      setRows([...(g.data ?? []), ...projects]);
      setActive(0);
      setLoading(false);
      setOpen(true);
    }, 250);
    return () => { alive = false; clearTimeout(t); };
  }, [term]);

  const go = (r) => {
    setOpen(false); setTerm("");
    if (r.link?.startsWith("/")) navigate(r.link); else window.open(r.link, "_blank", "noopener");
  };
  const onKeyDown = (e) => {
    if (!rows.length) return;
    if (e.key === "ArrowDown") { e.preventDefault(); setActive((a) => Math.min(a + 1, rows.length - 1)); }
    if (e.key === "ArrowUp") { e.preventDefault(); setActive((a) => Math.max(a - 1, 0)); }
    if (e.key === "Enter") { e.preventDefault(); go(rows[active]); }
    if (e.key === "Escape") setOpen(false);
  };

  const groups = useMemo(() => {
    const m = new Map();
    rows.forEach((r, i) => { if (!m.has(r.tipe)) m.set(r.tipe, []); m.get(r.tipe).push({ ...r, i }); });
    return [...m.entries()];
  }, [rows]);

  return (
    <div ref={boxRef} className="relative w-full max-w-xl">
      <div className="relative">
        <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
        <Input
          ref={inputRef}
          value={term}
          onChange={(e) => setTerm(e.target.value)}
          onFocus={() => term.trim().length >= 2 && setOpen(true)}
          onKeyDown={onKeyDown}
          placeholder="Cari SO, customer, style, atau sample…  (Ctrl + K)"
          className="pl-9"
          aria-label="Pencarian"
        />
        {loading && <Loader2 className="absolute right-3 top-1/2 h-4 w-4 -translate-y-1/2 animate-spin text-muted-foreground" />}
      </div>

      {open && term.trim().length >= 2 && (
        <div className="absolute z-50 mt-2 max-h-[75vh] w-full min-w-[min(640px,92vw)] overflow-y-auto rounded-lg border bg-popover shadow-lg">
          {!rows.length && !loading && (
            <p className="px-4 py-6 text-center text-sm text-muted-foreground">Tidak ada hasil untuk “{term}”.</p>
          )}
          {groups.map(([tipe, items]) => (
            <div key={tipe} className="border-b py-1 last:border-0">
              <p className="px-3 py-1.5 text-xs font-semibold uppercase tracking-wide text-muted-foreground">{tipe}</p>
              {items.map((r) => {
                const Icon = ICON[r.tipe] ?? FileText;
                const isActive = r.i === active;
                return (
                  <button key={`${r.tipe}-${r.i}`} onClick={() => go(r)} onMouseEnter={() => setActive(r.i)}
                    className={cn("flex w-full flex-col gap-1.5 px-3 py-2 text-left text-sm", isActive ? "bg-accent" : "hover:bg-accent")}>
                    <span className="flex w-full items-center gap-2">
                      <Icon className="h-4 w-4 shrink-0 text-muted-foreground" />
                      <span className="font-medium">{r.judul}</span>
                      <span className="min-w-0 flex-1 truncate text-muted-foreground">{r.sub}</span>
                      {r.badge && <span className={cn("rounded px-1.5 py-0.5 text-[11px] font-semibold", BADGE[r.badge] ?? "bg-muted")}>{r.badge}</span>}
                      {!r.link?.startsWith("/") && <ExternalLink className="h-3.5 w-3.5 text-muted-foreground" />}
                    </span>
                    {r.tipe === "SO" && (
                      <span className="grid grid-cols-2 gap-1.5 pl-6 text-xs sm:grid-cols-4">
                        <span><span className="text-muted-foreground">Produksi: </span>{r.produksi}</span>
                        <span><span className="text-muted-foreground">Kirim: </span>{r.kirim}</span>
                        <span><span className="text-muted-foreground">Invoice: </span>{r.invoice}</span>
                        <span><span className="text-muted-foreground">Arsip: </span>{r.arsip}</span>
                      </span>
                    )}
                    {r.tipe !== "SO" && r.arsip && <span className="pl-6 text-xs text-muted-foreground">Arsip: {r.arsip}</span>}
                  </button>
                );
              })}
            </div>
          ))}
          <p className="bg-muted/40 px-3 py-2 text-[11px] text-muted-foreground">↑ ↓ pilih · Enter buka · Esc tutup · mencari di CRM, PO Tukang, Dispatch, Books, Sample</p>
        </div>
      )}
    </div>
  );
}

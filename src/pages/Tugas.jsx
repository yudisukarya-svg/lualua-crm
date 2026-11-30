import { useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { Loader2, RefreshCw, ExternalLink, ChevronDown } from "lucide-react";
import PageHeader from "@/components/PageHeader";
import EmptyState from "@/components/EmptyState";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { useMyTasks } from "@/hooks/useMyTasks";
import { cn } from "@/lib/utils";

const PRIO = {
  1: { label: "Hari ini", cls: "bg-red-100 text-red-900" },
  2: { label: "Segera", cls: "bg-amber-100 text-amber-900" },
  3: { label: "Rutin", cls: "bg-blue-100 text-blue-900" },
};
const SHOW = 5;

function TaskLink({ t }) {
  const cls = "inline-flex shrink-0 items-center gap-1 rounded-md border px-3 py-1.5 text-sm font-medium text-primary hover:bg-primary/5";
  if (t.link?.startsWith("/")) return <Link to={t.link} className={cls}>{t.aksi}</Link>;
  return (
    <a href={t.link} target="_blank" rel="noreferrer" className={cls}>
      {t.aksi} <ExternalLink className="h-3.5 w-3.5" />
    </a>
  );
}

function Group({ g }) {
  const [all, setAll] = useState(false);
  const p = PRIO[g.prioritas] ?? PRIO[3];
  const rows = all ? g.items : g.items.slice(0, SHOW);
  return (
    <Card className="overflow-hidden">
      <div className="flex flex-wrap items-center gap-2 border-b px-4 py-3">
        <span className={cn("rounded px-2 py-0.5 text-xs font-bold", p.cls)}>{p.label}</span>
        <h3 className="font-semibold">{g.grup}</h3>
        <span className="text-sm text-muted-foreground">· KPI {g.kpi} · {g.items.length}</span>
      </div>
      {rows.map((t, i) => (
        <div key={i} className="flex flex-wrap items-center gap-3 border-b px-4 py-3 last:border-0">
          <div className="min-w-0 flex-1">
            <p className="font-medium">{t.judul}</p>
            <p className="mt-0.5 text-sm text-muted-foreground">{t.detail}</p>
          </div>
          <TaskLink t={t} />
        </div>
      ))}
      {g.items.length > SHOW && (
        <button type="button" onClick={() => setAll((v) => !v)} className="flex w-full items-center justify-center gap-1 py-2 text-sm text-primary hover:bg-muted/50">
          {all ? "Tampilkan lebih sedikit" : `Lihat semua (${g.items.length})`}
          <ChevronDown className={cn("h-4 w-4", all && "rotate-180")} />
        </button>
      )}
    </Card>
  );
}

export default function Tugas() {
  const { tasks, error, reload } = useMyTasks();
  const [who, setWho] = useState(null);

  const people = useMemo(() => [...new Set((tasks ?? []).map((t) => t.karyawan))], [tasks]);
  const current = who && people.includes(who) ? who : people[0];
  const groups = useMemo(() => {
    const m = new Map();
    for (const t of (tasks ?? []).filter((x) => x.karyawan === current)) {
      const k = t.grup;
      if (!m.has(k)) m.set(k, { grup: t.grup, kpi: t.kpi, prioritas: t.prioritas, items: [] });
      m.get(k).items.push(t);
    }
    return [...m.values()].sort((a, b) => a.prioritas - b.prioritas);
  }, [tasks, current]);

  const today = new Intl.DateTimeFormat("id-ID", { weekday: "long", day: "numeric", month: "long", year: "numeric" }).format(new Date());
  const total = groups.reduce((s, g) => s + g.items.length, 0);

  return (
    <>
      <PageHeader
        title={current ? `Tugas ${current} hari ini` : "Tugas Saya"}
        subtitle={`${today}. Dibuat otomatis dari data aplikasi — tugas hilang sendiri begitu datanya sudah beres.`}
      >
        <Button variant="outline" onClick={reload} disabled={!tasks}><RefreshCw className="h-4 w-4" /> Muat ulang</Button>
      </PageHeader>

      {people.length > 1 && (
        <div className="mb-4 flex flex-wrap items-center gap-2 text-sm text-muted-foreground">
          Lihat sebagai
          {people.map((p) => (
            <Button key={p} size="sm" variant={p === current ? "default" : "outline"} onClick={() => setWho(p)}>{p}</Button>
          ))}
        </div>
      )}

      {error && <EmptyState title="Gagal memuat tugas" description={error} />}
      {!tasks && !error && (
        <p className="flex items-center justify-center gap-2 py-12 text-sm text-muted-foreground"><Loader2 className="h-4 w-4 animate-spin" /> Menyusun tugas…</p>
      )}
      {tasks && !error && total === 0 && (
        <EmptyState title="Tidak ada tugas terbuka" description="Semua data sudah beres. Mantap!" />
      )}
      {total > 0 && (
        <div className="space-y-4">
          <p className="text-sm text-muted-foreground"><b className="text-foreground">{total}</b> tugas terbuka</p>
          {groups.map((g) => <Group key={g.grup} g={g} />)}
        </div>
      )}
    </>
  );
}

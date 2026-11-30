import { useEffect, useState } from "react";
import { NavLink } from "react-router-dom";
import {
  LayoutDashboard, Users, Package, BarChart3, X, ChevronDown,
  ClipboardList, Gauge, Shapes, Factory, CalendarDays, UsersRound, Cpu, Boxes, LayoutGrid, CalendarCheck, FolderArchive, History, BellRing, Trophy, ListChecks,
} from "lucide-react";
import { cn } from "@/lib/utils";
import { useAuth } from "@/context/AuthContext";
import { useMyTaskCount } from "@/hooks/useMyTasks";
import logoUrl from "@/assets/logo.png";

// Semua menu tetap tampil untuk semua akun; hanya dikelompokkan.
const GROUPS = [
  {
    id: "utama",
    label: null, // tanpa judul, selalu terbuka
    items: [
      { to: "/tugas", label: "Tugas Saya", icon: ListChecks, badge: "tasks" },
      { to: "/", label: "Dashboard", icon: LayoutDashboard, end: true },
      { to: "/perhatian", label: "Perlu Perhatian", icon: BellRing },
    ],
  },
  {
    id: "customer",
    label: "Customer & Order",
    items: [
      { to: "/customers", label: "Customers", icon: Users },
      { to: "/archive", label: "Arsip Customer", icon: FolderArchive },
      { to: "/timeline", label: "Timeline SO", icon: History },
      { to: "/projects", label: "Projects", icon: Package },
    ],
  },
  {
    id: "produksi",
    label: "Produksi & Planning",
    items: [
      { to: "/planning", label: "Planning", icon: ClipboardList, end: true },
      { to: "/planning/quote", label: "Order Quote", icon: CalendarCheck },
      { to: "/planning/capacity", label: "Capacity", icon: Gauge },
      { to: "/planning/workers", label: "Worker Loading", icon: UsersRound },
      { to: "/planning/knitting", label: "Knitting Planning", icon: Cpu },
      { to: "/planning/board", label: "Machine Board", icon: LayoutGrid },
      { to: "/planning/calendar", label: "Calendar", icon: CalendarDays },
    ],
  },
  {
    id: "master",
    label: "Data Master",
    items: [
      { to: "/planning/styles", label: "Styles", icon: Shapes },
      { to: "/planning/yarns", label: "Yarns", icon: Boxes },
      { to: "/planning/materials", label: "Yarn Requirements", icon: Package },
      { to: "/planning/resources", label: "Resources", icon: Factory },
    ],
  },
  {
    id: "laporan",
    label: "Laporan",
    items: [
      { to: "/reports", label: "Reports", icon: BarChart3 },
      { to: "/kpi", label: "KPI & Bonus", icon: Trophy },
    ],
  },
];

function Brand() {
  return (
    <div className="px-5 py-5">
      <img src={logoUrl} alt="Lualua Crochet & Knitting" className="h-10 w-auto" />
    </div>
  );
}

// Kelompok yang dilipat diingat per akun di browser ini.
function useCollapsed(userId) {
  const key = `crm_nav_collapsed_${userId || "anon"}`;
  const [collapsed, setCollapsed] = useState({});
  useEffect(() => {
    try { setCollapsed(JSON.parse(localStorage.getItem(key) || "{}")); } catch { setCollapsed({}); }
  }, [key]);
  const toggle = (id) =>
    setCollapsed((c) => {
      const next = { ...c, [id]: !c[id] };
      try { localStorage.setItem(key, JSON.stringify(next)); } catch { /* ignore */ }
      return next;
    });
  return [collapsed, toggle];
}

export default function Sidebar({ mobileOpen, onClose }) {
  const { user } = useAuth();
  const [collapsed, toggle] = useCollapsed(user?.id);
  const taskCount = useMyTaskCount();

  const linkClass = ({ isActive }) =>
    cn(
      "flex items-center gap-3 rounded-md px-3 py-2 text-sm font-medium transition-colors",
      isActive ? "bg-primary/10 text-primary" : "text-muted-foreground hover:bg-accent hover:text-foreground"
    );

  const content = (
    <div className="flex h-full flex-col">
      <div className="flex items-center justify-between">
        <Brand />
        <button onClick={onClose} className="mr-4 lg:hidden" aria-label="Tutup menu"><X className="h-5 w-5" /></button>
      </div>
      <nav className="flex-1 space-y-3 overflow-y-auto px-3 pb-4" aria-label="Menu utama">
        {GROUPS.map((g) => {
          const isCollapsed = g.label && collapsed[g.id];
          return (
            <div key={g.id} className="space-y-1">
              {g.label && (
                <button
                  type="button"
                  onClick={() => toggle(g.id)}
                  aria-expanded={!isCollapsed}
                  className="flex w-full items-center justify-between rounded-md px-3 pb-1 pt-2 text-xs font-semibold uppercase tracking-wide text-muted-foreground/80 hover:text-foreground"
                >
                  {g.label}
                  <ChevronDown className={cn("h-3.5 w-3.5 transition-transform", isCollapsed && "-rotate-90")} />
                </button>
              )}
              {!isCollapsed &&
                g.items.map((item) => (
                  <NavLink key={item.to} to={item.to} end={item.end ?? false} className={linkClass} onClick={onClose}>
                    <item.icon className="h-4 w-4" />
                    {item.label}
                    {item.badge === "tasks" && taskCount > 0 && (
                      <span className="ml-auto rounded-full bg-primary px-2 py-0.5 text-[11px] font-semibold text-primary-foreground">{taskCount}</span>
                    )}
                  </NavLink>
                ))}
            </div>
          );
        })}
      </nav>
      <p className="px-5 py-4 text-xs text-muted-foreground">Production CRM · v1.1</p>
    </div>
  );

  return (
    <>
      {/* Desktop */}
      <aside className="hidden w-60 shrink-0 border-r bg-card lg:block">{content}</aside>
      {/* Mobile drawer */}
      {mobileOpen && (
        <div className="fixed inset-0 z-50 lg:hidden">
          <div className="absolute inset-0 bg-black/50" onClick={onClose} />
          <aside className="absolute left-0 top-0 h-full w-64 bg-card shadow-xl">{content}</aside>
        </div>
      )}
    </>
  );
}

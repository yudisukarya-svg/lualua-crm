import { useEffect, useMemo, useState } from "react";
import { MessageCircle, Copy, Check } from "lucide-react";
import { supabase } from "@/lib/supabase";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from "@/components/ui/dialog";
import { useToast } from "@/components/ui/use-toast";
import { cn } from "@/lib/utils";

// Kabari customer (order produksi): pesan progres dalam bahasa Inggris disusun dari PO Tukang,
// disalin ke WhatsApp, dan dicatat di tabel so_customer_updates.
const STAGE_EN = [
  ["Rajut", "Knitting"], ["Linking", "Linking"], ["Finishing", "Finishing"], ["Steam", "Steaming"],
  ["Jahit", "Sewing"], ["Labelling", "Labelling"], ["QC Final", "Final QC"],
];
const TYPES = [
  { id: "progress", label: "Update progres" },
  { id: "ready", label: "Siap kirim" },
  { id: "late", label: "Terlambat" },
  { id: "shipped", label: "Sudah dikirim + resi" },
];
const fmtEn = (d) => (d ? new Date(`${d}T00:00:00Z`).toLocaleDateString("en-GB", { day: "numeric", month: "long", timeZone: "UTC" }) : "[date]");
const fmtId = (d) => new Date(d).toLocaleDateString("id-ID", { day: "numeric", month: "short", timeZone: "Asia/Makassar" });

function buildMessage(type, { so, customer, styles, qty, stages, deadline, lastShip, shippedPcs, newDate, reason, resi }) {
  const head = `Hi ${customer || "[name]"},\n\n`;
  const what = `your order ${so}${styles ? ` (${styles}${qty ? `, ${qty} pcs` : ""})` : qty ? ` (${qty} pcs)` : ""}`;
  const foot = "\n\nThank you!\nLualua Bali";
  if (type === "progress") {
    const lines = stages.map((s) => `• ${s.en}: ${s.status}`).join("\n");
    return `${head}Quick update on ${what}:\n\n${lines}\n\nWe are on track to ship by ${fmtEn(deadline)}. We will send photos once finishing is complete.${foot}`;
  }
  if (type === "ready") return `${head}Good news: ${what} is finished, checked and packed. It is ready to ship.\n\nPlease confirm the shipping address and courier, and we will send it right away.${foot}`;
  if (type === "late") return `${head}We are sorry to let you know that ${what} will be delayed.\n\nReason: ${reason || "[reason]"}\nNew estimated ship date: ${fmtEn(newDate)}\n\nWe are doing our best to finish it as soon as possible and will keep you updated.${foot}`;
  return `${head}${what.charAt(0).toUpperCase()}${what.slice(1)} has been shipped on ${fmtEn(lastShip)}${shippedPcs ? ` (${shippedPcs} pcs)` : ""}.\n\nTracking number: ${resi || "[tracking number]"}${foot}`;
}

export default function KabariCustomer({ t, production }) {
  const { toast } = useToast();
  const [open, setOpen] = useState(false);
  const [qty, setQty] = useState(null);
  const [type, setType] = useState("progress");
  const [newDate, setNewDate] = useState("");
  const [reason, setReason] = useState("");
  const [resi, setResi] = useState("");
  const [text, setText] = useState("");
  const [edited, setEdited] = useState(false);
  const [last, setLast] = useState(null);
  const [saving, setSaving] = useState(false);

  const loadLast = async () => {
    const { data } = await supabase.from("so_customer_updates").select("created_at,msg_type").eq("so", t.so).order("created_at", { ascending: false }).limit(1);
    setLast(data?.[0] ?? null);
  };
  useEffect(() => { loadLast(); /* eslint-disable-next-line react-hooks/exhaustive-deps */ }, [t.so]);
  useEffect(() => {
    if (!open || qty !== null) return;
    supabase.rpc("so_order_qty", { p_so: t.so }).then(({ data }) => setQty(Number(data) || 0));
  }, [open, qty, t.so]);

  const info = useMemo(() => {
    const byStage = {};
    (production ?? []).forEach((r) => { byStage[r.stage] = (byStage[r.stage] || 0) + (Number(r.pcs) || 0); });
    const styles = [...new Set((production ?? []).map((r) => r.style).filter(Boolean))].slice(0, 3).join(", ");
    const ref = qty || byStage.Rajut || 0;
    const stages = STAGE_EN.filter(([id]) => byStage[id] || ["Rajut", "Linking", "Finishing"].includes(id)).map(([id, en]) => {
      const done = byStage[id] || 0;
      const status = !done ? "not started yet" : ref && done >= ref ? `done (${done}/${ref})` : `in progress (${done}${ref ? `/${ref}` : ""})`;
      return { en, status };
    });
    return {
      so: t.so, customer: t.customer, styles, qty: qty || null, stages,
      deadline: t.customer_deadline || t.ship_target, lastShip: t.last_ship, shippedPcs: t.shipped_pcs,
    };
  }, [production, qty, t]);

  useEffect(() => {
    if (!edited) setText(buildMessage(type, { ...info, newDate, reason, resi }));
  }, [type, info, newDate, reason, resi, edited]);

  const pickType = (id) => { setType(id); setEdited(false); };

  async function record(via) {
    setSaving(true);
    const { data: u } = await supabase.auth.getUser();
    const { error } = await supabase.from("so_customer_updates").insert({ so: t.so, msg_type: type, message: text, via, created_by: u?.user?.id });
    setSaving(false);
    if (error) { toast({ title: "Gagal mencatat", description: error.message, variant: "destructive" }); return false; }
    await loadLast();
    return true;
  }
  async function copyAndOpen() {
    // buka WhatsApp dulu (harus langsung dari klik), lalu salin teks
    window.open(`https://wa.me/?text=${encodeURIComponent(text)}`, "_blank", "noopener");
    try { await navigator.clipboard.writeText(text); } catch { /* clipboard bisa ditolak browser; WA tetap terisi */ }
    if (await record("wa")) { toast({ title: "Pesan tersalin & tercatat", description: "Pilih chat customer di WhatsApp, lalu kirim." }); setOpen(false); }
  }
  async function markSent() {
    if (await record("manual")) { toast({ title: "Tercatat: customer sudah dikabari" }); setOpen(false); }
  }

  return (
    <>
      <div className="flex flex-wrap items-center gap-2">
        <Button size="sm" onClick={() => setOpen(true)}><MessageCircle className="h-4 w-4" /> Kabari customer</Button>
        <span className="text-xs text-muted-foreground">
          {last ? <>Kabar terakhir ke customer: <b className="text-foreground">{fmtId(last.created_at)}</b></> : "Belum pernah dikabari lewat CRM"}
        </span>
      </div>

      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent className="max-w-xl">
          <DialogHeader>
            <DialogTitle>Kabari customer · {t.so}</DialogTitle>
            <DialogDescription>Pesan disusun otomatis dari progres PO Tukang. Bisa diubah sebelum dikirim.</DialogDescription>
          </DialogHeader>
          <div className="space-y-3">
            <div className="flex flex-wrap gap-1.5">
              {TYPES.map((x) => (
                <button key={x.id} type="button" onClick={() => pickType(x.id)}
                  className={cn("rounded-full px-3 py-1 text-xs font-medium", type === x.id ? "bg-primary text-primary-foreground" : "bg-muted text-foreground hover:bg-accent")}>
                  {x.label}
                </button>
              ))}
            </div>
            {type === "late" && (
              <div className="grid gap-2 sm:grid-cols-2">
                <label className="text-xs font-medium">Tanggal kirim baru<Input type="date" value={newDate} onChange={(e) => { setNewDate(e.target.value); setEdited(false); }} className="mt-1" /></label>
                <label className="text-xs font-medium">Alasan (bahasa Inggris)<Input value={reason} onChange={(e) => { setReason(e.target.value); setEdited(false); }} placeholder="e.g. yarn arrived late" className="mt-1" /></label>
              </div>
            )}
            {type === "shipped" && (
              <label className="block text-xs font-medium">No. resi<Input value={resi} onChange={(e) => { setResi(e.target.value); setEdited(false); }} className="mt-1" /></label>
            )}
            <label className="block text-xs font-medium" htmlFor="kabar-msg">Pesan</label>
            <Textarea id="kabar-msg" rows={12} value={text} onChange={(e) => { setText(e.target.value); setEdited(true); }} />
            <div className="flex flex-wrap gap-2">
              <Button onClick={copyAndOpen} disabled={saving}><Copy className="h-4 w-4" /> Salin &amp; buka WhatsApp</Button>
              <Button variant="outline" onClick={markSent} disabled={saving}><Check className="h-4 w-4" /> Tandai sudah dikirim</Button>
            </div>
            <p className="text-xs text-muted-foreground">Setiap pesan tercatat di riwayat SO.</p>
          </div>
        </DialogContent>
      </Dialog>
    </>
  );
}

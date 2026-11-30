import { useCallback, useEffect, useState } from "react";
import { supabase } from "@/lib/supabase";
import { useAuth } from "@/context/AuthContext";

// Daftar tugas otomatis dari fungsi Supabase kpi_tugas().
// Owner melihat tugas semua admin; admin hanya tugasnya sendiri.
export function useMyTasks() {
  const { user } = useAuth();
  const [tasks, setTasks] = useState(null);
  const [error, setError] = useState(null);

  const load = useCallback(async () => {
    if (!user) return;
    setError(null);
    const { data, error: e } = await supabase.rpc("kpi_tugas");
    if (e) { setError(e.message); setTasks([]); return; }
    setTasks(data ?? []);
  }, [user]);

  useEffect(() => { load(); }, [load]);
  return { tasks, error, reload: load };
}

// Jumlah tugas untuk badge di menu (diperbarui tiap 10 menit).
export function useMyTaskCount() {
  const { user } = useAuth();
  const [count, setCount] = useState(0);
  useEffect(() => {
    if (!user) return undefined;
    let alive = true;
    const run = async () => {
      const { data } = await supabase.rpc("kpi_tugas");
      if (!alive || !data) return;
      setCount(data.length);
    };
    run();
    const t = setInterval(run, 10 * 60 * 1000);
    return () => { alive = false; clearInterval(t); };
  }, [user]);
  return count;
}

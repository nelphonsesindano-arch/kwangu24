// Stockage des réglages et du journal des appels (sans le contenu des demandes : seulement tâche, fournisseur, statut, durée, jetons).
export function aiStore(rest) {
  return {
    async getSettings() { const rows = await rest.select('ai_settings', 'select=key,value'); return Object.fromEntries(rows.map((r) => [r.key, r.value])); },
    async setSetting(key, value, by) { await rest.upsert('ai_settings', { key, value, updated_by: by, updated_at: new Date().toISOString() }); },
    async log(row) { await rest.insert('ai_calls', row); },
    async count({ user_id, provider, since }) { const q = [`select=id`, `created_at=gte.${since}`, `limit=1000`]; if (user_id) q.push(`user_id=eq.${user_id}`); if (provider) q.push(`provider=eq.${provider}`); return (await rest.select('ai_calls', q.join('&'))).length; },
    async recent(n = 50) { return rest.select('ai_calls', `select=task,provider,model,status,error_code,latency_ms,input_tokens,output_tokens,created_at&order=created_at.desc&limit=${n}`); },
  };
}

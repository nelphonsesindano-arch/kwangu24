// Tâche planifiée côté serveur (indépendante des visites) : publie les pages CMS programmées
// et envoie les notifications programmées. Toutes les 10 minutes.
import { cmsPublishDue } from './lib/kw2.mjs';
export default async () => {
  const r = await cmsPublishDue(process.env, fetch);
  console.log('kw2-cron', JSON.stringify(r));
  return new Response(JSON.stringify(r), { headers: { 'content-type': 'application/json' } });
};
export const config = { schedule: '*/10 * * * *' };

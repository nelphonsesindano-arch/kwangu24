// Fournisseurs d'IA. Gemini est le seul gratuit ; OpenAI et Anthropic restent désactivés tant que ZERO_COST_MODE est actif.
// Gemini est le seul fournisseur gratuit par défaut. Les autres sont désactivés tant que l'administrateur ne les active pas ET que leurs accès sont configurés.
// DeepSeek, Qwen, Kimi et GLM utilisent une API compatible « chat completions » : l'adresse (AI_<NOM>_URL), la clé et le modèle viennent de l'environnement,
// jamais du code. Un fournisseur n'est traité comme gratuit que si AI_<NOM>_FREE=true (à déclarer seulement après vérification de ses conditions).
const compat = (n) => ({ free: false, envKey: n + '_API_KEY', urlEnv: 'AI_' + n + '_URL', freeEnv: 'AI_' + n + '_FREE', images: false });
export const PROVIDERS = { gemini: { free: true, envKey: 'GEMINI_API_KEY', images: true }, openai: { free: false, envKey: 'OPENAI_API_KEY', images: false }, anthropic: { free: false, envKey: 'ANTHROPIC_API_KEY', images: false }, deepseek: compat('DEEPSEEK'), qwen: compat('QWEN'), kimi: compat('KIMI'), glm: compat('GLM') };
export class AiError extends Error { constructor(code, retryable = false) { super(code); this.code = code; this.retryable = retryable; } }
const mapStatus = (s) => (s === 429 ? new AiError('PROVIDER_QUOTA', true) : s === 401 || s === 403 ? new AiError('PROVIDER_AUTH') : s >= 500 ? new AiError('PROVIDER_DOWN', true) : new AiError('PROVIDER_REJECTED'));
export async function callGemini({ key, model, system, user, images = [], maxOutputTokens = 500 }, f = fetch) {
  if (!key) throw new AiError('NOT_CONFIGURED');
  const parts = [{ text: user }, ...images.map((im) => ({ inlineData: { mimeType: im.mime, data: im.b64 } }))];
  const r = await f(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, { method: 'POST', headers: { 'content-type': 'application/json', 'x-goog-api-key': key }, body: JSON.stringify({ systemInstruction: { parts: [{ text: system }] }, contents: [{ role: 'user', parts }], generationConfig: { responseMimeType: 'application/json', maxOutputTokens, temperature: 0.2 } }) });
  if (!r.ok) throw mapStatus(r.status);
  const j = await r.json(); const text = (((j.candidates || [])[0] || {}).content || {}).parts?.map((p) => p.text || '').join('') || '';
  const u = j.usageMetadata || {};
  return { text, usage: { input: u.promptTokenCount || 0, output: u.candidatesTokenCount || 0 } };
}
export async function callOpenAI({ key, model, system, user, maxOutputTokens = 500 }, f = fetch) {
  if (!key) throw new AiError('NOT_CONFIGURED');
  const r = await f('https://api.openai.com/v1/chat/completions', { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + key }, body: JSON.stringify({ model, max_completion_tokens: maxOutputTokens, response_format: { type: 'json_object' }, messages: [{ role: 'system', content: system }, { role: 'user', content: user }] }) });
  if (!r.ok) throw mapStatus(r.status); const j = await r.json(); const u = j.usage || {};
  return { text: j.choices?.[0]?.message?.content || '', usage: { input: u.prompt_tokens || 0, output: u.completion_tokens || 0 } };
}
export async function callAnthropic({ key, model, system, user, maxOutputTokens = 500 }, f = fetch) {
  if (!key) throw new AiError('NOT_CONFIGURED');
  const r = await f('https://api.anthropic.com/v1/messages', { method: 'POST', headers: { 'content-type': 'application/json', 'x-api-key': key, 'anthropic-version': '2023-06-01' }, body: JSON.stringify({ model, max_tokens: maxOutputTokens, system, messages: [{ role: 'user', content: user }] }) });
  if (!r.ok) throw mapStatus(r.status); const j = await r.json(); const u = j.usage || {};
  return { text: (j.content || []).map((c) => c.text || '').join(''), usage: { input: u.input_tokens || 0, output: u.output_tokens || 0 } };
}
/** Fournisseur à API « chat completions » compatible : adresse https fournie par l'environnement (jamais par l'utilisateur). */
export async function callCompat({ key, model, system, user, maxOutputTokens = 500, url }, f = fetch) {
  if (!key || !url || !/^https:\/\/[A-Za-z0-9.-]+(:\d{2,5})?\/[A-Za-z0-9_\-./]*$/.test(url)) throw new AiError('NOT_CONFIGURED');
  const r = await f(url, { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + key }, body: JSON.stringify({ model, max_tokens: maxOutputTokens, messages: [{ role: 'system', content: system }, { role: 'user', content: user }] }) });
  if (!r.ok) throw mapStatus(r.status); const j = await r.json(); const u = j.usage || {};
  return { text: j.choices?.[0]?.message?.content || '', usage: { input: u.prompt_tokens || 0, output: u.completion_tokens || 0 } };
}
export const CALLERS = { gemini: callGemini, openai: callOpenAI, anthropic: callAnthropic, deepseek: callCompat, qwen: callCompat, kimi: callCompat, glm: callCompat };

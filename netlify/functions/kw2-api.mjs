import { handle } from './lib/kw2.mjs';
export default async (req) => handle(req, process.env, fetch);
export const config = { path: '/api/kw2/*' };
